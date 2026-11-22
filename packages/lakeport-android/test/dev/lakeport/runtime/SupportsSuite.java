package dev.lakeport.runtime;

import dev.lakeport.runtime.css.*;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.charset.StandardCharsets;
import java.util.Arrays;

/** Independent manually encoded supports programs; does not invoke the Lean producer. */
public final class SupportsSuite {
    private SupportsSuite() {}
    static byte[] instruction(int op, int... indices) {
        ByteBuffer b=ByteBuffer.allocate(1+4*indices.length).order(ByteOrder.LITTLE_ENDIAN);b.put((byte)op);
        for(int i:indices)b.putInt(i);return b.array();
    }
    static byte[] concat(byte[]... parts) { int n=0;for(byte[] b:parts)n+=b.length;byte[] out=new byte[n];int off=0;for(byte[] b:parts){System.arraycopy(b,0,out,off,b.length);off+=b.length;}return out; }
    static byte[] binary(int flags,int count,byte[] program) {
        ByteBuffer b=ByteBuffer.allocate(4096).order(ByteOrder.LITTLE_ENDIAN);
        b.putInt(0x5343504c).putShort((short)1).putShort((short)flags).putInt(7).putInt(1).putInt(0).putInt((flags&1)!=0?1:0);
        for(String s:new String[]{"color","red","selector(:has(*))","--registered","*","retained",""}) {byte[] bs=s.getBytes(StandardCharsets.UTF_8);b.putShort((short)bs.length).put(bs);}
        b.putShort((short)0xffff).putInt(0).putInt(0).put((byte)0).putFloat(0).putFloat(0);
        b.put(new byte[]{1,0,(byte)255,0,0,0});if((flags&4)!=0)b.put((byte)0);
        b.putShort((short)1).putInt(0).putInt(1).put((byte)0);
        if((flags&1)!=0)b.putInt(3).putInt(4).put((byte)0).putInt(5);
        if((flags&2)!=0)b.putInt(1);
        if((flags&16)!=0)b.putShort((short)count).put(program);
        return Arrays.copyOf(b.array(),b.position());
    }
    private static void reject(TestSupport t,String name,byte[] bytes) {
        try { LpCssStylesheet.parse(bytes);t.check(name,false); }catch(LpCssStylesheet.FormatException ex){t.check(name,true);}
    }
    public static TestSupport run() throws Exception {
        TestSupport t=new TestSupport("supports");ViewportContext vp=new ViewportContext(640,640,1,false);
        byte[] decl=instruction(1,0,1),opaque=instruction(5,2),future=instruction(6,2);
        for(int flags:new int[]{16,17,18,20,24,31}) {
            LpCssStylesheet sheet=LpCssStylesheet.parse(binary(flags,1,decl));
            t.eq("extension order flags"+flags,CssSupports.Truth.TRUE,sheet.rules.get(0).supports.evaluate());
            t.check("matching true flags"+flags,sheet.rules.get(0).mediaMatches(vp));
            if((flags&1)!=0)t.eq("registration survives supports","retained",sheet.properties.get("--registered").initialValue);
        }
        t.check("legacy unconditional",LpCssStylesheet.parse(binary(0,0,new byte[0])).rules.get(0).mediaMatches(vp));
        t.check("empty program unconditional",LpCssStylesheet.parse(binary(16,0,new byte[0])).rules.get(0).mediaMatches(vp));
        byte[][] codes={opaque,concat(opaque,instruction(2)),future,concat(future,instruction(2)),concat(opaque,decl,instruction(4)),concat(opaque,decl,instruction(3)),concat(opaque,future,instruction(3)),concat(opaque,future,instruction(4))};
        CssSupports.Truth[] truths={CssSupports.Truth.UNKNOWN,CssSupports.Truth.UNKNOWN,CssSupports.Truth.FALSE,CssSupports.Truth.TRUE,CssSupports.Truth.TRUE,CssSupports.Truth.UNKNOWN,CssSupports.Truth.FALSE,CssSupports.Truth.UNKNOWN};
        int[] counts={1,2,1,2,3,3,3,3};
        for(int i=0;i<codes.length;i++) {
            LpCssStylesheet sheet=LpCssStylesheet.parse(binary(31,counts[i],codes[i]));
            t.eq("Kleene "+i,truths[i],sheet.rules.get(0).supports.evaluate());
            t.eq("only true applies "+i,truths[i]==CssSupports.Truth.TRUE,sheet.rules.get(0).mediaMatches(vp));
        }
        CssCascadeResolver unknown=new CssCascadeResolver(LpCssStylesheet.parse(binary(16,2,concat(opaque,instruction(2)))));
        t.check("opaque query inventoried",unknown.unsupportedSupportsConditions().contains("selector(:has(*))"));
        TestNode node=new TestNode(TagKind.DIV);
        t.eq("unknown absent from ruleInfo",0,unknown.matchedRules(node,vp).size());
        t.check("unknown does not paint red",CascadeSuite.cs(unknown,node,vp).color!=0xffff0000);
        for(byte[] invalid:new byte[][]{instruction(0),instruction(7),instruction(2),instruction(3),instruction(4),instruction(1,99,1),instruction(1,0,99),instruction(5,99),instruction(6,99),instruction(1,6,1),instruction(5,6),instruction(6,6)})reject(t,"malformed instruction "+Arrays.toString(invalid),binary(16,1,invalid));
        reject(t,"final depth2",binary(16,2,concat(decl,decl)));
        reject(t,"missing table",Arrays.copyOf(binary(16,1,decl),binary(16,1,decl).length-11));
        byte[] valid=binary(31,1,decl);for(int n=1;n<=11;n++)reject(t,"supports truncation "+n,Arrays.copyOf(valid,valid.length-n));
        byte[][] stack=new byte[65][];Arrays.fill(stack,future);reject(t,"stack65",binary(16,65,concat(stack)));
        byte[][] max=new byte[256][];max[0]=decl;for(int i=1;i<256;i++)max[i]=instruction(2);
        t.eq("256 instructions allowed",CssSupports.Truth.FALSE,LpCssStylesheet.parse(binary(16,256,concat(max))).rules.get(0).supports.evaluate());
        reject(t,"257 count",binary(16,257,new byte[0]));reject(t,"unknown header32",binary(32,0,new byte[0]));
        reject(t,"legacy trailing program",concat(binary(0,0,new byte[0]),new byte[]{0,0}));
        grammar(t);
        colors(t);
        return t;
    }
    static void grammar(TestSupport t) {
        String[] qs={"(color: red)","not (color: nonsense)","(display: flex) and (color:red)","(selector(:has(*)))","selector(:has(*))","not selector(:has(*))","future(foo)","not future(foo)","(--empty:)","(width:20zz)","(opacity:calc(.25 * 2))","((color:red) or (color:blue)) and (display:flex)","not (background-image:linear-gradient(in lab,red,red))"};
        CssSupports.Truth[] expected={CssSupports.Truth.TRUE,CssSupports.Truth.TRUE,CssSupports.Truth.TRUE,CssSupports.Truth.UNKNOWN,CssSupports.Truth.UNKNOWN,CssSupports.Truth.UNKNOWN,CssSupports.Truth.FALSE,CssSupports.Truth.TRUE,CssSupports.Truth.TRUE,CssSupports.Truth.FALSE,CssSupports.Truth.TRUE,CssSupports.Truth.TRUE,CssSupports.Truth.UNKNOWN};
        for(int i=0;i<qs.length;i++){CssSupports.Program p=CssSupports.parse(qs[i]);t.check("parse supports "+qs[i],p!=null);if(p!=null)t.eq("evaluate "+qs[i],expected[i],p.evaluate());}
        for(String q:new String[]{"(color:red) and (display:flex) or (width:1px)","(color:red", "not not (color:red)","(color:red) (display:flex)"})t.eq("reject grammar "+q,null,CssSupports.parse(q));
        String[] edgeQueries={"(display:none contents)","(color:)","not (color:)","(color:red !important)","(display:flex)and (color:red)","(width:85px)","(width:-1px)","(width:20cqw)","(color:not-a-color)","(display:invented)","(display:table)","not (color:Canvas)","not (color:light-dark(red,blue))","(opacity:50%)","(line-height:calc(2 / 1.5))","(line-height:-1)","(pointer-events:none)","(--x:[)","(--x:red;blue)","(--x:\"!important\")","not (not\nselector(:has(*)))"};
        CssSupports.Truth[] edges={CssSupports.Truth.FALSE,CssSupports.Truth.FALSE,CssSupports.Truth.TRUE,CssSupports.Truth.TRUE,CssSupports.Truth.TRUE,CssSupports.Truth.TRUE,CssSupports.Truth.FALSE,CssSupports.Truth.UNKNOWN,CssSupports.Truth.FALSE,CssSupports.Truth.FALSE,CssSupports.Truth.UNKNOWN,CssSupports.Truth.UNKNOWN,CssSupports.Truth.UNKNOWN,CssSupports.Truth.TRUE,CssSupports.Truth.TRUE,CssSupports.Truth.FALSE,CssSupports.Truth.TRUE,CssSupports.Truth.FALSE,CssSupports.Truth.FALSE,CssSupports.Truth.TRUE,CssSupports.Truth.UNKNOWN};
        for(int i=0;i<edgeQueries.length;i++){CssSupports.Program p=CssSupports.parse(edgeQueries[i]);t.check("edge grammar "+edgeQueries[i],p!=null);if(p!=null)t.eq("edge value "+edgeQueries[i],edges[i],p.evaluate());}
        for(String invalid:new String[]{"future(foo) future(bar)","not future(foo)future(bar)"})t.eq("whole function query required",null,CssSupports.parse(invalid));
        String css="div{--base:yes}@supports (display:flex){div{--yes:yes}@supports not (color:red){div{--no:bad}}}@supports not selector(:has(*)){div{--unknown:bad}}@supports future(foo){div{--future:bad}}@supports (color:red){@media print{div{--print:yes}}@property --bad{syntax:'*';inherits:true;initial-value:bad}@keyframes bad{to{opacity:0}}@layer bad{div{--layer:bad}}}";
        LpCssStylesheet sheet=LpCssStylesheet.compileCss(css);CssCascadeResolver resolver=new CssCascadeResolver(sheet);TestNode node=new TestNode(TagKind.DIV);ViewportContext vp=new ViewportContext(640,640,1,false);ComputedStyle cs=CascadeSuite.cs(resolver,node,vp);
        t.eq("direct true group","yes",cs.custom.get("--yes"));for(String name:new String[]{"--no","--unknown","--future","--print","--layer"})t.eq("direct guard retains "+name,null,cs.custom.get(name));
        t.eq("conditional registrations not hoisted",0,sheet.properties.size());t.eq("conditional keyframes not hoisted",0,sheet.keyframes.size());
    }
    static void colors(TestSupport t) {
        // Independent Chrome156 Canvas sRGB references captured before implementation. Fixed tolerance1/channel.
        String[] values={"color-mix(in lab, red, blue)","color-mix(in lab, red 25%, blue)","color-mix(in lab, red 40%, blue 40%)","color-mix(in lab, rgb(255 0 0 / .25), blue)","color-mix(in lab, red 25%, transparent)","color-mix(in lab, currentColor, blue)","color-mix(in lch, red, blue)","color-mix(in lch shorter hue, red, blue)","color-mix(in lch longer hue, red, blue)","color-mix(in lch increasing hue, red, blue)","color-mix(in lch decreasing hue, red, blue)","color-mix(in lch, black, white)"};
        int[][] expected={{193,0,136,255},{145,0,194,255},{192,0,136,204},{132,0,207,159},{255,0,0,64},{34,43,167,255},{245,0,134,255},{245,0,134,255},{0,130,64,255},{0,130,64,255},{245,0,134,255},{119,119,119,255}};
        for(int i=0;i<values.length;i++) {
            long parsed=CssColor.parse(values[i],0xff123456);t.check("Lab/LCH parsed "+values[i],parsed!=CssColor.INVALID);
            int v=CssColor.argb(parsed);int[] rgba={(v>>>16)&255,(v>>>8)&255,v&255,(v>>>24)&255};
            for(int c=0;c<4;c++)t.near("browser mix "+i+" channel"+c,expected[i][c],rgba[c],1);
            t.eq("Lab/LCH supports true "+i,CssSupports.Truth.TRUE,CssSupports.declaration("color",values[i]));
            CssCascadeResolver resolver=new CssCascadeResolver(LpCssStylesheet.compileCss(".owner{color:#123456}.mix{color:"+values[i]+"}"));
            TestNode owner=TestNode.doc().child(TagKind.DIV,"owner"),node=owner.child(TagKind.DIV,"mix");
            t.color("actual cascade foreground mix "+i,v,CascadeSuite.cs(resolver,node,new ViewportContext(640,640,1,false)).color);
        }
        for(String value:new String[]{"color-mix(in lab longer hue,red,blue)","color-mix(in lch invented hue,red,blue)","color-mix(in lab,red -1%,blue)","color-mix(in lab,red 0%,blue 0%)"})t.eq("invalid Lab/LCH mix",CssColor.INVALID,CssColor.parse(value));
    }
    static void emitted(TestSupport t,String path) throws Exception {
        LpCssStylesheet sheet=LpCssStylesheet.parse(TestSupport.read(path));t.eq("actual Lean supports rules",18,sheet.rules.size());t.eq("all capabilities flag31",31,sheet.flags);
        CssCascadeResolver resolver=new CssCascadeResolver(sheet);
        t.eq("actual opaque inventory",java.util.Collections.singleton("selector(.probe)"),resolver.unsupportedSupportsConditions());
        for(int tag:new int[]{TagKind.DIV,TagKind.INPUT}) {
            TestNode doc=TestNode.doc(),node=doc.child(tag,"probe");
            ViewportContext screen=new ViewportContext(640,640,1,false),print=new ViewportContext(640,640,1,false,1,true,false,false,0,false,0),hover=new ViewportContext(640,640,1,false,1,true);
            ComputedStyle cs=CascadeSuite.cs(resolver,node,screen);
            t.color("actual owner color",0xff123456,cs.color);t.near("actual width85",85,cs.width.resolve(640));
            t.color("actual Lab background",0xffc10088,cs.backgroundColor);
            for(String k:new String[]{"baseline","oklch","lab","and","not","or","nested","empty-custom","not-future","true-or-opaque"})t.eq("actual positive "+tag+k,"yes",cs.custom.get("--"+k));
            for(String k:new String[]{"invalid-color","invalid-width","future","opaque","not-opaque","false-and-opaque","print"})t.eq("actual negative "+tag+k,null,cs.custom.get("--"+k));
            t.eq("actual print only","yes",CascadeSuite.cs(resolver,node,print).custom.get("--print"));
            if(tag==TagKind.INPUT) {
                node.var("--registered","red").state(StyledNode.HOVER);
                ComputedStyle owner=CascadeSuite.cs(resolver,node,hover),hint=resolver.computePlaceholder(node,owner,hover);
                t.color("supports/media/structural/placeholder registration",CssColor.argb(CssColor.parse("oklch(62.3% .214 259.815)")),hint.color);
                t.eq("pseudo noninherit registration initial","oklch(62.3% .214 259.815)",hint.custom.get("--registered"));
            }
        }
    }
    static void broad(TestSupport t,String path) throws Exception {
        LpCssStylesheet sheet=LpCssStylesheet.parse(TestSupport.read(path));t.eq("actual TW108 rules",108,sheet.rules.size());
        int guarded=0,yes=0,no=0,unknown=0;
        for(LpCssStylesheet.Rule rule:sheet.rules)if(!rule.supports.instructions.isEmpty()){
            guarded++;switch(rule.supports.evaluate()){case TRUE:yes++;break;case FALSE:no++;break;case UNKNOWN:unknown++;break;default:throw new AssertionError();}
        }
        t.eq("TW7 guarded rules",7,guarded);t.eq("TW3 proven guards",3,yes);t.eq("TW3 false guards",3,no);t.eq("TW gradient unknown",1,unknown);
        CssCascadeResolver resolver=new CssCascadeResolver(sheet);
        t.check("TW Lab gradient gate retained",resolver.unsupportedSupportsConditions().contains("(background-image: linear-gradient(in lab, red, red))"));
        t.check("TW relative color gate retained",resolver.unsupportedSupportsConditions().contains("(color: rgb(from red r g b))"));
        TestNode doc=TestNode.doc(),ring=doc.child(TagKind.DIV,"ring-1","focus:ring-2","ring-teal-600/20");
        for(int focus=0;focus<2;focus++) {
            ring.state(focus==0?0:StyledNode.FOCUS);ComputedStyle cs=CascadeSuite.cs(resolver,ring,new ViewportContext(640,640,1,false));
            CssShadow found=null;for(CssShadow shadow:cs.boxShadow)if(!shadow.inset && shadow.spread==(focus==0?1:2) && (CssColor.argb(shadow.color)>>>24)>0)found=shadow;
            t.check("actual Tailwind ring layer focus"+focus,found!=null);
            if(found!=null) {int color=CssColor.argb(found.color);int[] rgba={(color>>>16)&255,(color>>>8)&255,color&255,(color>>>24)&255};int[] expected={0,150,137,51};for(int c=0;c<4;c++)t.near("actual Tailwind ring palette focus"+focus+" channel"+c,expected[c],rgba[c],1);}
        }

    }
    static void grammarEdges(TestSupport t,String path) throws Exception {
        CssCascadeResolver resolver=new CssCascadeResolver(LpCssStylesheet.parse(TestSupport.read(path)));
        String[] names={"empty-color","important","invalid-width"};int[] colors={0xffff0000,0xff0000ff,0xff008000};
        for(int i=0;i<names.length;i++)t.color("actual Lean grammar edge "+names[i],colors[i],CascadeSuite.cs(resolver,TestNode.doc().child(TagKind.DIV,names[i]),new ViewportContext(640,640,1,false)).color);
    }
    public static void main(String[] args)throws Exception {TestSupport t=run();if(args.length>1)PlaceholderSuite.run(t,args[1]);if(args.length>2)emitted(t,args[2]);for(int i=3;i<Math.min(5,args.length);i++)broad(t,args[i]);if(args.length>5)grammarEdges(t,args[5]);TestSupport.write(args[0],TestSupport.json(t.toMap()));System.out.println("Supports "+t.checks+" checks "+t.failures.size()+" failures");if(!t.ok())System.exit(1);}
}
