package dev.lakeport.runtime;

import dev.lakeport.runtime.css.LpCssStylesheet;
import dev.lakeport.runtime.css.ViewportContext;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.charset.StandardCharsets;
import java.util.Arrays;

final class MediaEnvironmentSuite {
    private MediaEnvironmentSuite() {}
    static byte[] binary(int mask) {
        ByteBuffer b = ByteBuffer.allocate(256).order(ByteOrder.LITTLE_ENDIAN);
        b.putInt(0x5343504c).putShort((short)1).putShort((short)3);
        b.putInt(3).putInt(1).putInt(0).putInt(1);
        for (String s : new String[]{"--x", "*", "7px"}) {
            byte[] utf8 = s.getBytes(StandardCharsets.UTF_8); b.putShort((short)utf8.length).put(utf8);
        }
        b.putShort((short)0xffff).putInt(0).putInt(0).put((byte)0).putFloat(0).putFloat(0);
        b.put((byte)1).put(new byte[]{0, (byte)255, 0, 0, 0}).putShort((short)0);
        b.putInt(0).putInt(1).put((byte)0).putInt(2); // registration precedes vector
        b.putInt(mask);
        return Arrays.copyOf(b.array(), b.position());
    }
    static void run(TestSupport t) throws Exception {
        ViewportContext touch = new ViewportContext(800,600,1,false,1,false,false,false,1,false,1);
        ViewportContext hybrid = new ViewportContext(800,600,1,false,1,false,true,true,2,true,3);
        ViewportContext print = new ViewportContext(800,600,1,false,1,true,false,false,0,false,0);
        int[] expected = {1|8|32|128|1024|4096, 1|4|16|256|512|4096|8192, 2|8|32|64|1024|2048};
        ViewportContext[] contexts = {touch, hybrid, print};
        for (int c=0;c<contexts.length;c++) for(int bit=0;bit<14;bit++) {
            LpCssStylesheet sheet = LpCssStylesheet.parse(binary(1<<bit));
            t.check("media binary bit " + bit + " environment " + c,
                    sheet.rules.get(0).mediaMatches(contexts[c]) == ((expected[c] & (1<<bit)) != 0));
            t.eq("registration remains before media vector", "7px", sheet.properties.get("--x").initialValue);
        }
        byte[] registered=binary(4), vectorOnly=new byte[registered.length-13];
        System.arraycopy(registered,0,vectorOnly,0,registered.length-17);
        System.arraycopy(registered,registered.length-4,vectorOnly,vectorOnly.length-4,4);
        vectorOnly[6]=2; vectorOnly[20]=0;
        t.check("media vector without registration extension", LpCssStylesheet.parse(vectorOnly).rules.get(0).mediaMatches(hybrid));
        byte[] unknown=registered.clone(); unknown[6]=16;
        CascadeSuite.negative(t,"unknown header extension",unknown);
        t.check("contradictory media requirements false", !LpCssStylesheet.parse(binary(3)).rules.get(0).mediaMatches(touch));
        t.check("hybrid any-pointer conjunction coarse and fine", hybrid.matchesRequirements(4096|8192));
        t.check("viewport copy preserves preferences", hybrid.withSize(640,480).withDark(true).matchesRequirements(4|16|256|512|4096|8192));
        t.check("preference changes invalidate media cache", !touch.sameMedia(hybrid));
        t.check("reduced-motion alone invalidates cache", !touch.sameMedia(new ViewportContext(800,600,1,false,1,false,true,false,1,false,1)));
        t.check("print alone invalidates cache", !touch.sameMedia(new ViewportContext(800,600,1,false,1,true,false,false,1,false,1)));
        CascadeSuite.negative(t, "unknown media requirement bit", binary(1<<14));
        byte[] valid=binary(4); CascadeSuite.negative(t, "truncated media vector", Arrays.copyOf(valid,valid.length-1));
        byte[] extra=Arrays.copyOf(valid,valid.length+4); CascadeSuite.negative(t,"extra vector entry",extra);
        String[] queries={"screen", "print", "(prefers-reduced-motion: reduce)", "(pointer: fine)", "(any-pointer: coarse) and (any-pointer: fine)", "(any-hover: none)", "not screen", "not (pointer: fine)"};
        boolean[] hybridMatches={true,false,true,true,true,false,false,false};
        boolean[] printMatches={false,true,false,false,false,true,true,true};
        for(int i=0;i<queries.length;i++) {
            String query=queries[i];
            LpCssStylesheet sheet = LpCssStylesheet.compileCss("@media " + query + " { div { --x: yes; } }");
            t.check("text media rule retained " + query, sheet.rules.size()==1);
            if(!sheet.rules.isEmpty()) {
                t.check("text media hybrid matches "+query,sheet.rules.get(0).mediaMatches(hybrid)==hybridMatches[i]);
                t.check("text media print matches "+query,sheet.rules.get(0).mediaMatches(print)==printMatches[i]);
            }
        }
        LpCssStylesheet screen=LpCssStylesheet.compileCss("@media screen { div { --x: yes; } }");
        t.check("screen excludes print in text parser", !screen.rules.get(0).mediaMatches(print));
        t.check("print matches print in text parser", LpCssStylesheet.compileCss("@media print { div { --x: yes; } }").rules.get(0).mediaMatches(print));
    }
    static void runEmitted(TestSupport t, String path) throws Exception {
        LpCssStylesheet sheet=LpCssStylesheet.parse(TestSupport.read(path));
        t.eq("Lean emitted media fixture rules",17,sheet.rules.size());
        t.eq("Lean emitted registration retained","base",sheet.properties.get("--media-marker").initialValue);
        ViewportContext touch=new ViewportContext(800,600,1,false,1,false,false,false,1,false,1);
        ViewportContext hybrid=new ViewportContext(800,600,1,false,1,false,true,true,2,true,3);
        ViewportContext print=new ViewportContext(800,600,1,false,1,true,false,false,0,false,0);
        String[][] expected={{"--screen","--motion","--touch","--coarse","--no-hover","--negated"},
                {"--screen","--reduced","--hover","--fine","--hybrid","--any-hover"},
                {"--print","--motion","--touch","--pointer-none","--no-pointers","--no-hover","--negated"},
                {"--screen","--reduced","--touch","--coarse","--no-hover","--conjunction"}};
        String[] names={"--screen","--print","--reduced","--motion","--hover","--touch","--pointer-none","--coarse","--fine","--hybrid","--no-pointers","--any-hover","--no-hover","--conjunction","--negated","--impossible"};
        ViewportContext[] contexts={touch,hybrid,print,new ViewportContext(800,600,1,false,1,false,true,false,1,false,1)};
        dev.lakeport.runtime.css.CssCascadeResolver resolver=new dev.lakeport.runtime.css.CssCascadeResolver(sheet);
        TestNode node=TestNode.doc().child(dev.lakeport.runtime.css.TagKind.DIV,"sample");
        for(int c=0;c<contexts.length;c++) {
            dev.lakeport.runtime.css.ComputedStyle style=CascadeSuite.cs(resolver,node,contexts[c]);
            for(String name:names) t.eq("Lean emitted cascade "+c+" "+name,
                    Arrays.asList(expected[c]).contains(name)?"yes":null,style.custom.get(name));
            t.eq("emitted default survives media cascade","base",style.custom.get("--media-marker"));
        }
    }

}
