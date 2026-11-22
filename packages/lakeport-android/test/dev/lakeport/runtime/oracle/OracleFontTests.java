package dev.lakeport.runtime.oracle;

import dev.lakeport.runtime.TestSupport;
import dev.lakeport.runtime.css.ComputedStyle;
import java.awt.Font;
import java.awt.font.FontRenderContext;
import java.io.File;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.util.Map;

/** Host-only pinned-font admission and relocation checks. No JNI or native UI required. */
public final class OracleFontTests {
    private OracleFontTests() {}
    interface Checked { void run() throws Exception; }
    private static void fails(TestSupport t, String name, String message, Checked action) throws Exception {
        try { action.run(); t.check(name + " must fail", false); }
        catch (java.io.IOException | IllegalStateException e) {
            t.check(name + " explains failure", e.getMessage().contains(message));
        }
    }
    @SuppressWarnings("unchecked")
    public static void main(String[] args) throws Exception {
        Path repo = new File(args[0]).getCanonicalFile().toPath();
        Path work = new File(args[1]).getCanonicalFile().toPath();
        Files.createDirectories(work);
        Path pinned = repo.resolve("packages/lakeport-style/fonts");
        Path relocated = Files.createDirectories(work.resolve("relocated/fonts"));
        for (String face : new String[] {"Ahem.ttf", "Inter-Regular.ttf", "Inter-Bold.ttf", "LakeportSans-Regular.ttf", "LakeportSans-Bold.ttf"})
            Files.copy(pinned.resolve(face), relocated.resolve(face), StandardCopyOption.REPLACE_EXISTING);
        TestSupport t = new TestSupport("oracle-pinned-fonts");
        t.eq("repository discovery from cwd", pinned.toFile().getCanonicalFile(),
                LayoutOracleMain.resolveFontsDirectory(repo.toFile(), null));
        t.eq("repository discovery from nested base", pinned.toFile().getCanonicalFile(),
                LayoutOracleMain.resolveFontsDirectory(repo.resolve("packages/lakeport-android").toFile(), null));
        t.eq("relocated relative directory", relocated.toFile().getCanonicalFile(),
                LayoutOracleMain.resolveFontsDirectory(relocated.getParent().toFile(), "fonts"));
        String batch = "{\"fontsDir\":\"fonts\",\"cases\":[{\"id\":\"text\",\"css\":\"div{font-family:Ahem;font-size:16px}\",\"root\":{\"id\":\"root\",\"tag\":\"div\",\"text\":\"XXXX\"}}]}";
        Map<String,Object> result = (Map<String,Object>) TestSupport.parseJson(
                LayoutOracleMain.runBatchJson(batch, null, relocated.getParent().toFile()));
        String output = TestSupport.json(result);
        t.check("batch binds used canonical font path", output.contains(relocated.toString()));
        t.check("batch binds SHA-256", output.contains("sha256") && output.contains("Ahem.ttf"));
        byte[] digest = java.security.MessageDigest.getInstance("SHA-256").digest(Files.readAllBytes(pinned.resolve("Ahem.ttf")));
        StringBuilder hex = new StringBuilder();
        for (byte b : digest) hex.append(String.format(java.util.Locale.ROOT, "%02x", b & 255));
        t.check("bound hash matches actual Ahem bytes", output.contains(hex.toString()));
        t.check("CLI override precedes invalid batch path", LayoutOracleMain.runBatchJson("{\"fontsDir\":\"missing\",\"cases\":[]}", relocated.toString(), repo.toFile()).contains("android-java"));
        fails(t,"invalid explicit path never discovers repo", "Unreadable fonts directory", () -> LayoutOracleMain.runBatchJson("{\"fontsDir\":\"missing\",\"cases\":[]}", null, repo.toFile()));
        fails(t,"invalid batch path type", "path string", () -> LayoutOracleMain.runBatchJson("{\"fontsDir\":42,\"cases\":[]}", null, repo.toFile()));
        Files.write(work.resolve("relocated/batch.json"), batch.getBytes(StandardCharsets.UTF_8));
        LayoutOracleMain.main(new String[] {"--batch", work.resolve("relocated/batch.json").toString(), "--out", work.resolve("relocated/output.json").toString()});
        t.check("CLI batch relative base", Files.readString(work.resolve("relocated/output.json")).contains(relocated.toString()));
        fails(t,"explicit missing directory", "Unreadable fonts directory", () -> LayoutOracleMain.runBatchJson(batch, "missing", relocated.getParent().toFile()));
        fails(t,"explicit empty directory argument", "empty", () -> LayoutOracleMain.runBatchJson(batch, "", repo.toFile()));
        Path empty = Files.createDirectories(work.resolve("empty"));
        fails(t,"empty directory", "no .ttf", () -> new LayoutOracleMain.OracleFontMeasurer(empty.toFile()));
        Path invalid = work.resolve("not-directory"); Files.write(invalid, new byte[] {1});
        fails(t,"file as directory", "Unreadable fonts directory", () -> new LayoutOracleMain.OracleFontMeasurer(invalid.toFile()));
        fails(t,"no implicit repo from unrelated base", "provide --fonts-dir", () -> LayoutOracleMain.runBatchJson("{\"cases\":[]}", null, work.toFile()));
        ComputedStyle style = new ComputedStyle(); style.fontSize=16; style.fontFamily="Ahem";
        LayoutOracleMain.OracleFontMeasurer measurer = new LayoutOracleMain.OracleFontMeasurer(relocated.toFile());
        t.near("actual Ahem four glyphs",64,measurer.measureRun("XXXX",style),1e-6);
        t.near("actual Ahem ascent",12.8,measurer.fontAscent(style),1e-6);
        t.near("actual Ahem descent",3.2,measurer.fontDescent(style),1e-6);
        t.near("actual Ahem normal line height",16,measurer.lineHeight(style),1e-6);
        style.fontFamily="Inter";
        FontRenderContext frc = new FontRenderContext(null,true,true);
        for (int weight : new int[] {400,700}) {
            style.fontWeight=weight;
            String name=weight==400?"Inter-Regular.ttf":"Inter-Bold.ttf";
            Font reference=Font.createFont(Font.TRUETYPE_FONT,relocated.resolve(name).toFile()).deriveFont(16f);
            t.near("actual Inter " + weight + " Hello vs independent file-backed AWT", reference.getStringBounds("Hello",frc).getWidth(),measurer.measureRun("Hello",style),1e-5);
            t.near("actual Inter " + weight + " ascent",11.6484375,measurer.fontAscent(style),1e-6);
            t.near("actual Inter " + weight + " descent",3.3671875,measurer.fontDescent(style),1e-6);
        }
        style.fontFamily="DefinitelyMissing, Ahem";
        t.near("explicit declared family fallback",64,measurer.measureRun("XXXX",style),1e-6);
        style.fontFamily="DefinitelyMissing";
        fails(t,"no ambient logical fallback", "No pinned oracle font", () -> measurer.measureRun("XXXX",style));
        Files.delete(relocated.resolve("Ahem.ttf")); style.fontFamily="Ahem, Inter";
        LayoutOracleMain.OracleFontMeasurer missing=new LayoutOracleMain.OracleFontMeasurer(relocated.toFile());
        fails(t,"missing requested pinned face never falls through", "Ahem.ttf", () -> missing.measureRun("X",style));
        Files.write(relocated.resolve("Ahem.ttf"),new byte[] {0,1,0,0});
        LayoutOracleMain.OracleFontMeasurer corrupt=new LayoutOracleMain.OracleFontMeasurer(relocated.toFile());
        fails(t,"corrupt pinned face", "Expected TrueType", () -> corrupt.measureRun("X",style));
        byte[] broken = Files.readAllBytes(pinned.resolve("Ahem.ttf"));
        java.nio.ByteBuffer b = java.nio.ByteBuffer.wrap(broken).order(java.nio.ByteOrder.BIG_ENDIAN);
        int count = b.getShort(4) & 65535;
        for (int i = 0; i < count; i++) if (b.getInt(12 + i * 16) == 0x686d7478) b.putInt(24 + i * 16, 0);
        Files.write(relocated.resolve("Ahem.ttf"), broken);
        LayoutOracleMain.OracleFontMeasurer truncated=new LayoutOracleMain.OracleFontMeasurer(relocated.toFile());
        fails(t,"corrupt required metrics table", "font table", () -> truncated.measureRun("X",style));
        byte[] corruptBytes = Files.readAllBytes(pinned.resolve("Ahem.ttf"));
        java.nio.ByteBuffer fontBytes = java.nio.ByteBuffer.wrap(corruptBytes).order(java.nio.ByteOrder.BIG_ENDIAN);
        for (int i = 0; i < count; i++) if (fontBytes.getInt(12 + i * 16) == 0x676c7966)
            corruptBytes[fontBytes.getInt(20 + i * 16)] ^= 1;
        Files.write(relocated.resolve("Ahem.ttf"), corruptBytes);
        LayoutOracleMain.OracleFontMeasurer checksumBad=new LayoutOracleMain.OracleFontMeasurer(relocated.toFile());
        fails(t,"corrupt glyph bytes caught by table checksum", "checksum", () -> checksumBad.measureRun("X",style));
        Files.delete(relocated.resolve("Inter-Bold.ttf")); style.fontFamily="Inter"; style.fontWeight=700;
        LayoutOracleMain.OracleFontMeasurer boldMissing=new LayoutOracleMain.OracleFontMeasurer(relocated.toFile());
        fails(t,"missing bold face does not silently use regular", "Inter-Bold.ttf", () -> boldMissing.measureRun("X",style));
        t.facts.put("measurement", "cmap/hmtx; independent AWT references only in host test");
        TestSupport.write(work.resolve("font-tests.json").toString(), TestSupport.json(t.toMap()));
        System.out.println("Oracle font checks: " + t.checks + ", failures: " + t.failures.size());
        if(!t.ok())throw new AssertionError(t.failures.toString());
    }
}
