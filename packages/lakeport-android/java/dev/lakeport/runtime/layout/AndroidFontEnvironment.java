package dev.lakeport.runtime.layout;

import android.content.res.AssetManager;
import android.graphics.Typeface;
import android.os.Build;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

/** Font resources owned by one engine environment; also used by its platform painter. */
public final class AndroidFontEnvironment {
    public static final class FontFaceEntry {
        public final String family;
        public final String familyLower;
        public final float weightMin, weightMax;
        public final int styleKind; /* 0=normal, 1=italic, 2=oblique */
        public final boolean styleAuto;
        public final float obliqueMin, obliqueMax;
        public final float stretchMin, stretchMax;
        public final float sizeAdjust;
        public final boolean hasAscentOverride, hasDescentOverride, hasLineGapOverride;
        public final float ascentOverride, descentOverride, lineGapOverride;
        public final int[] unicodeRanges; /* pairs [start, end] */
        public final String features;     /* formatted OpenType font-feature-settings, or null */
        public final String variations;   /* formatted OpenType font-variation-settings, or null */
        public final Typeface typeface;
        public final byte[] rawSfnt;      /* original SFNT bytes for CPAL palette patching, or null */
        public final long rawSfntHash;

        FontFaceEntry(String family, float weightMin, float weightMax, int styleKind, boolean styleAuto,
                      float obliqueMin, float obliqueMax, float stretchMin, float stretchMax,
                      float sizeAdjust, boolean hasAsc, float asc, boolean hasDsc, float dsc,
                      boolean hasGap, float gap, int[] unicodeRanges, String features, String variations,
                      Typeface typeface, byte[] rawSfnt, long rawSfntHash) {
            this.family = family;
            this.familyLower = family.toLowerCase(Locale.ROOT);
            this.weightMin = weightMin;
            this.weightMax = weightMax;
            this.styleKind = styleKind;
            this.styleAuto = styleAuto;
            this.obliqueMin = obliqueMin;
            this.obliqueMax = obliqueMax;
            this.stretchMin = stretchMin;
            this.stretchMax = stretchMax;
            this.sizeAdjust = sizeAdjust > 0f && Float.isFinite(sizeAdjust) ? sizeAdjust : 1.0f;
            this.hasAscentOverride = hasAsc;
            this.ascentOverride = asc;
            this.hasDescentOverride = hasDsc;
            this.descentOverride = dsc;
            this.hasLineGapOverride = hasGap;
            this.lineGapOverride = gap;
            this.unicodeRanges = unicodeRanges;
            this.features = features;
            this.variations = variations;
            this.typeface = typeface;
            this.rawSfnt = rawSfnt;
            this.rawSfntHash = rawSfntHash;
        }

        public boolean hasMetricOverrides() {
            return hasAscentOverride || hasDescentOverride || hasLineGapOverride;
        }

        public boolean coversCodepoint(int cp) {
            if (unicodeRanges == null || unicodeRanges.length == 0) return true;
            for (int i = 0; i + 1 < unicodeRanges.length; i += 2) {
                if (cp >= unicodeRanges[i] && cp <= unicodeRanges[i + 1]) return true;
            }
            return false;
        }
    }

    public static final class ResolvedFont {
        public final Typeface typeface;
        public final FontFaceEntry face;
        public final boolean hasUnicodeRange;

        public ResolvedFont(Typeface typeface, FontFaceEntry face, boolean hasUnicodeRange) {
            this.typeface = typeface;
            this.face = face;
            this.hasUnicodeRange = hasUnicodeRange;
        }
    }

    private final AssetManager assetManager;
    private final File fontsDir;
    private final Map<String, Typeface> customFontCache = new HashMap<>();
    private final Map<String, Boolean> missingFontCache = new HashMap<>();
    private final Map<String, Typeface> resolvedFontCache = new HashMap<>();
    private final Map<Long, Typeface> dataFontCache = new HashMap<>();
    private final Map<String, Typeface> paletteFontCache = new HashMap<>();
    private final List<FontFaceEntry> fontFaces = new ArrayList<>();
    private long lastFontFaceBlobHash = 0L;
    private boolean hasFontFaceBlob = false;

    public AndroidFontEnvironment(AssetManager assets, File directory) {
        if (directory != null && !directory.isDirectory()) throw new IllegalArgumentException("font directory");
        assetManager = assets;
        fontsDir = directory;
    }

    public synchronized void registerFontFaces(byte[] lpffBlob) {
        if (lpffBlob == null || lpffBlob.length < 8) {
            if (!fontFaces.isEmpty()) {
                fontFaces.clear();
                resolvedFontCache.clear();
            }
            hasFontFaceBlob = false;
            lastFontFaceBlobHash = 0L;
            return;
        }
        long h = fnv1a64(lpffBlob, 0, lpffBlob.length);
        if (hasFontFaceBlob && h == lastFontFaceBlobHash) return;

        fontFaces.clear();
        resolvedFontCache.clear();
        hasFontFaceBlob = true;
        lastFontFaceBlobHash = h;

        if (lpffBlob[0] != 'L' || lpffBlob[1] != 'P' || lpffBlob[2] != 'F' || lpffBlob[3] != 'F') return;
        ByteBuffer bb = ByteBuffer.wrap(lpffBlob).order(ByteOrder.LITTLE_ENDIAN);
        bb.position(4);
        int count = bb.getInt();
        if (count <= 0 || count > 4096) return;

        for (int i = 0; i < count; i++) {
            if (bb.remaining() < 4) break;
            int flen = bb.getInt();
            if (flen < 0 || flen > bb.remaining()) break;
            byte[] fbytes = new byte[flen];
            bb.get(fbytes);
            String family = new String(fbytes, StandardCharsets.UTF_8);

            if (bb.remaining() < 4 * 2 + 2 + 4 * 5 + 1 + 4 * 3 + 1) break;
            float wMin = bb.getFloat();
            float wMax = bb.getFloat();
            int styleKind = bb.get() & 0xFF;
            boolean styleAuto = (bb.get() & 0xFF) != 0;
            float oblMin = bb.getFloat();
            float oblMax = bb.getFloat();
            float strMin = bb.getFloat();
            float strMax = bb.getFloat();
            float sizeAdj = bb.getFloat();
            int ov = bb.get() & 0xFF;
            float ascOv = bb.getFloat();
            float dscOv = bb.getFloat();
            float gapOv = bb.getFloat();

            int urCount = bb.get() & 0xFF;
            if (bb.remaining() < urCount * 8 + 1) break;
            int[] ranges = urCount > 0 ? new int[urCount * 2] : null;
            for (int u = 0; u < urCount; u++) {
                ranges[u * 2] = bb.getInt();
                ranges[u * 2 + 1] = bb.getInt();
            }

            int featCount = bb.get() & 0xFF;
            if (bb.remaining() < featCount * 8 + 1) break;
            StringBuilder featSb = featCount > 0 ? new StringBuilder() : null;
            for (int f = 0; f < featCount; f++) {
                byte[] tag = new byte[4];
                bb.get(tag);
                int val = bb.getInt();
                if (featSb.length() > 0) featSb.append(", ");
                featSb.append('\'').append(new String(tag, StandardCharsets.US_ASCII)).append("' ").append(val);
            }

            int varCount = bb.get() & 0xFF;
            if (bb.remaining() < varCount * 8 + 1) break;
            StringBuilder varSb = varCount > 0 ? new StringBuilder() : null;
            for (int v = 0; v < varCount; v++) {
                byte[] tag = new byte[4];
                bb.get(tag);
                float val = bb.getFloat();
                if (varSb.length() > 0) varSb.append(", ");
                varSb.append('\'').append(new String(tag, StandardCharsets.US_ASCII)).append("' ").append(val);
            }

            int candCount = bb.get() & 0xFF;
            Typeface tf = null;
            byte[] rawSfnt = null;
            long rawSfntHash = 0L;
            boolean malformed = false;
            for (int c = 0; c < candCount; c++) {
                if (bb.remaining() < 5) { malformed = true; break; }
                int srcMode = bb.get() & 0xFF;
                int srcLen = bb.getInt();
                if (srcLen < 0 || srcLen > bb.remaining()) { malformed = true; break; }
                byte[] srcData = new byte[srcLen];
                if (srcLen > 0) bb.get(srcData);
                if (tf == null) {
                    if (srcMode == 1 && srcLen > 0) {
                        tf = resolveLocalFont(new String(srcData, StandardCharsets.UTF_8));
                    } else if (srcMode == 2 && srcLen > 0) {
                        tf = loadTypefaceFromBytes(srcData);
                        if (tf != null) {
                            rawSfnt = srcData;
                            rawSfntHash = fnv1a64(srcData, 0, srcData.length);
                        }
                    }
                }
            }
            if (malformed) break;
            if (tf == null) continue;

            fontFaces.add(new FontFaceEntry(
                    family, wMin, wMax, styleKind, styleAuto, oblMin, oblMax, strMin, strMax,
                    sizeAdj, (ov & 1) != 0, ascOv, (ov & 2) != 0, dscOv, (ov & 4) != 0, gapOv,
                    ranges, featSb != null ? featSb.toString() : null,
                    varSb != null ? varSb.toString() : null, tf, rawSfnt, rawSfntHash));
        }
    }

    public synchronized Typeface getCachedPaletteTypeface(FontFaceEntry face, long paletteHash) {
        if (face == null || face.rawSfnt == null) return null;
        return paletteFontCache.get(Long.toHexString(face.rawSfntHash) + ":" + Long.toHexString(paletteHash));
    }

    public synchronized Typeface putPaletteTypeface(FontFaceEntry face, long paletteHash, byte[] patchedSfnt) {
        if (face == null || patchedSfnt == null || patchedSfnt.length < 12) return null;
        Typeface tf = loadTypefaceFromBytes(patchedSfnt);
        if (tf != null) {
            if (paletteFontCache.size() >= 64) paletteFontCache.clear();
            paletteFontCache.put(Long.toHexString(face.rawSfntHash) + ":" + Long.toHexString(paletteHash), tf);
        }
        return tf;
    }

    private Typeface resolveLocalFont(String localName) {
        String n = localName.trim().toLowerCase(Locale.ROOT);
        if (n.isEmpty()) return null;
        Typeface bundled = loadBundledFamily(n, false);
        if (bundled != null) return bundled;
        if (n.equals("roboto") || n.equals("roboto regular") || n.equals("droid sans")) return Typeface.SANS_SERIF;
        if (n.equals("roboto bold")) return Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD);
        if (n.equals("roboto italic")) return Typeface.create(Typeface.SANS_SERIF, Typeface.ITALIC);
        if (n.equals("noto serif") || n.equals("droid serif")) return Typeface.SERIF;
        if (n.equals("droid sans mono") || n.equals("cutive mono")) return Typeface.MONOSPACE;
        return null;
    }

    private Typeface loadTypefaceFromBytes(byte[] fontBytes) {
        long h = fnv1a64(fontBytes, 0, fontBytes.length);
        Typeface cached = dataFontCache.get(h);
        if (cached != null) return cached;
        File dir = new File(System.getProperty("java.io.tmpdir", "/tmp"), "lp_ff_cache");
        if (!dir.isDirectory()) {
            //noinspection ResultOfMethodCallIgnored
            dir.mkdirs();
        }
        File out = new File(dir, String.format(Locale.ROOT, "ff_%016x.ttf", h));
        if (!out.isFile() || out.length() != fontBytes.length) {
            try (FileOutputStream fos = new FileOutputStream(out)) {
                fos.write(fontBytes);
            } catch (IOException ignored) {
                return null;
            }
        }
        try {
            Typeface tf = Typeface.createFromFile(out);
            if (tf != null) {
                dataFontCache.put(h, tf);
                return tf;
            }
        } catch (RuntimeException ignored) {
        }
        return null;
    }

    private static long fnv1a64(byte[] data, int off, int len) {
        long h = 0xcbf29ce484222325L;
        for (int i = 0; i < len; i++) {
            h ^= (data[off + i] & 0xFFL);
            h *= 0x100000001b3L;
        }
        return h;
    }

    private static int styleMatchRank(FontFaceEntry e, boolean italic) {
        if (e.styleAuto) return 0;
        if (italic) {
            if (e.styleKind == 1) return 0; /* italic */
            if (e.styleKind == 2) return 1; /* oblique */
            return 2;                       /* normal */
        } else {
            if (e.styleKind == 0) return 0; /* normal */
            if (e.styleKind == 2) return 1; /* oblique */
            return 2;                       /* italic */
        }
    }

    private static float weightMatchDistance(FontFaceEntry e, float target) {
        if (target >= e.weightMin && target <= e.weightMax) return 0f;
        if (target >= 400f && target <= 500f) {
            if (e.weightMin >= target && e.weightMin <= 500f) return e.weightMin - target;
            if (e.weightMax < target) return 100f + (target - e.weightMax);
            return 200f + (e.weightMin - 500f);
        }
        if (target < 400f) {
            if (e.weightMax <= target) return target - e.weightMax;
            return 1000f + (e.weightMin - target);
        }
        if (e.weightMin >= target) return e.weightMin - target;
        return 1000f + (target - e.weightMax);
    }

    private FontFaceEntry matchFontFace(String familyLower, int weight, boolean italic, int codepoint) {
        if (fontFaces.isEmpty()) return null;
        FontFaceEntry best = null;
        int bestStyle = Integer.MAX_VALUE;
        float bestWeight = Float.MAX_VALUE;
        for (int i = 0; i < fontFaces.size(); i++) {
            FontFaceEntry e = fontFaces.get(i);
            if (!e.familyLower.equals(familyLower)) continue;
            if (codepoint != 0 && !e.coversCodepoint(codepoint)) continue;
            int sr = styleMatchRank(e, italic);
            float wd = weightMatchDistance(e, (float) Math.max(1, Math.min(1000, weight)));
            boolean better = false;
            if (best == null) better = true;
            else if (sr < bestStyle) better = true;
            else if (sr == bestStyle && wd <= bestWeight + 1e-4f) better = true; /* later in source order wins ties */
            if (better) {
                best = e;
                bestStyle = sr;
                bestWeight = wd;
            }
        }
        return best;
    }

    public synchronized boolean styleHasUnicodeRange(String fontFamily) {
        if (fontFaces.isEmpty() || fontFamily == null || fontFamily.isEmpty()) return false;
        for (String f : fontFamily.split(",")) {
            String n = stripQuotes(f);
            if (n.isEmpty()) continue;
            for (int i = 0; i < fontFaces.size(); i++) {
                FontFaceEntry e = fontFaces.get(i);
                if (e.unicodeRanges != null && e.unicodeRanges.length > 0 && e.familyLower.equals(n)) {
                    return true;
                }
            }
        }
        return false;
    }

    private static String stripQuotes(String f) {
        String n = f.trim().toLowerCase(Locale.ROOT);
        if (n.length() >= 2 && ((n.charAt(0) == '\"' && n.charAt(n.length() - 1) == '\"')
                || (n.charAt(0) == '\'' && n.charAt(n.length() - 1) == '\''))) {
            n = n.substring(1, n.length() - 1);
        }
        return n;
    }

    public synchronized ResolvedFont resolveFont(String fontFamily, int fontWeight, boolean italic, int codepoint) {
        boolean hasUR = styleHasUnicodeRange(fontFamily);
        boolean bold = fontWeight >= 600;
        Typeface family = Typeface.SANS_SERIF;
        if (fontFamily != null && !fontFamily.isEmpty()) {
            for (String f : fontFamily.split(",")) {
                String n = stripQuotes(f);
                if (n.isEmpty()) continue;
                FontFaceEntry anyFace = matchFontFace(n, fontWeight, italic, 0);
                if (anyFace != null) {
                    FontFaceEntry cpFace = (codepoint == 0) ? anyFace : matchFontFace(n, fontWeight, italic, codepoint);
                    if (cpFace != null) {
                        Typeface tf = cpFace.typeface;
                        if (Math.abs(cpFace.weightMax - cpFace.weightMin) >= 0.5f || cpFace.styleAuto) {
                            tf = weighted(tf, fontWeight, italic);
                        }
                        return new ResolvedFont(tf, cpFace, hasUR);
                    }
                    /* CSS Fonts 4 §5.2: @font-face shadows system/bundled family of the same name. */
                    continue;
                }
                Typeface custom = loadBundledFamily(n, bold);
                if (custom != null) {
                    return new ResolvedFont(weightedCustom(custom, n, fontWeight, italic), null, hasUR);
                }
                if (n.equals("serif") || n.equals("ui-serif") || n.equals("georgia") || n.contains("times")) { family = Typeface.SERIF; break; }
                if (n.equals("monospace") || n.equals("ui-monospace") || n.contains("mono") || n.equals("menlo") || n.equals("consolas")
                        || n.equals("courier new")) { family = Typeface.MONOSPACE; break; }
                if (n.equals("sans-serif") || n.equals("system-ui") || n.equals("ui-sans-serif") || n.equals("-apple-system")
                        || n.equals("roboto") || n.equals("inter")) { family = Typeface.SANS_SERIF; break; }
            }
        }
        return new ResolvedFont(weighted(family, fontWeight, italic), null, hasUR);
    }

    /** Typeface for a CSS font-family list + weight + style (@font-face first, then bundled .ttf, then system). */
    public synchronized Typeface typeface(String fontFamily, int fontWeight, boolean italic) {
        String cacheKey = fontFamily + "\u0000" + fontWeight + ":" + italic;
        Typeface cached = resolvedFontCache.get(cacheKey);
        if (cached != null) return cached;
        Typeface result = resolveFont(fontFamily, fontWeight, italic, 0x20).typeface;
        resolvedFontCache.put(cacheKey, result);
        return result;
    }

    private Typeface loadBundledFamily(String lowerFamily, boolean bold) {
        String[] candidates;
        if (lowerFamily.equals("ahem")) {
            candidates = new String[] {"Ahem.ttf", "ahem.ttf"};
        } else if (lowerFamily.equals("lakeportsans") || lowerFamily.equals("lakeport sans") || lowerFamily.equals("lakeport-sans")) {
            candidates = bold
                    ? new String[] {"LakeportSans-Bold.ttf", "LakeportSans-Regular.ttf", "LakeportSans.ttf"}
                    : new String[] {"LakeportSans-Regular.ttf", "LakeportSans.ttf"};
        } else if (lowerFamily.equals("inter")) {
            candidates = bold
                    ? new String[] {"Inter-Bold.ttf", "Inter-Regular.ttf", "Inter.ttf"}
                    : new String[] {"Inter-Regular.ttf", "Inter.ttf"};
        } else if (isGenericFamily(lowerFamily)) {
            return null;
        } else {
            String title = Character.toUpperCase(lowerFamily.charAt(0)) + lowerFamily.substring(1);
            candidates = bold
                    ? new String[] {title + "-Bold.ttf", title + "-Regular.ttf", title + ".ttf", lowerFamily + ".ttf"}
                    : new String[] {title + "-Regular.ttf", title + ".ttf", lowerFamily + ".ttf"};
        }
        for (String fileName : candidates) {
            Typeface tf = loadFontFile(fileName);
            if (tf != null) return tf;
        }
        return null;
    }

    private static boolean isGenericFamily(String n) {
        return n.equals("sans-serif") || n.equals("serif") || n.equals("monospace") || n.equals("system-ui")
                || n.equals("ui-sans-serif") || n.equals("ui-serif") || n.equals("ui-monospace")
                || n.equals("-apple-system") || n.equals("roboto") || n.equals("georgia")
                || n.equals("menlo") || n.equals("consolas") || n.equals("courier new") || n.contains("times");
    }

    private Typeface loadFontFile(String fileName) {
        Typeface cached = customFontCache.get(fileName);
        if (cached != null) return cached;
        if (missingFontCache.containsKey(fileName)) return null;
        File dir = fontsDir;
        if (dir != null) {
            File f = new File(dir, fileName);
            if (f.isFile()) {
                try {
                    Typeface tf = Typeface.createFromFile(f);
                    if (tf != null) {
                        customFontCache.put(fileName, tf);
                        return tf;
                    }
                } catch (RuntimeException ignored) {
                }
            }
        }
        AssetManager am = assetManager;
        if (am != null) {
            for (String path : new String[] {"fonts/" + fileName, fileName}) {
                try {
                    Typeface tf = Typeface.createFromAsset(am, path);
                    if (tf != null) {
                        customFontCache.put(fileName, tf);
                        return tf;
                    }
                } catch (RuntimeException ignored) {
                }
            }
        }
        missingFontCache.put(fileName, Boolean.TRUE);
        return null;
    }

    static Typeface weightedCustom(Typeface base, String lowerFamily, int weight, boolean italic) {
        if (lowerFamily.equals("ahem") && !italic) return base;
        return weighted(base, weight, italic);
    }

    static Typeface weighted(Typeface family, int weight, boolean italic) {
        if (Build.VERSION.SDK_INT >= 28) return Typeface.create(family, Math.max(1, Math.min(1000, weight)), italic);
        int style = (weight >= 600 ? Typeface.BOLD : Typeface.NORMAL) | (italic ? Typeface.ITALIC : 0);
        return Typeface.create(family, style);
    }

}
