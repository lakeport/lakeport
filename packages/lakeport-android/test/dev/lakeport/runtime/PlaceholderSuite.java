package dev.lakeport.runtime;
import dev.lakeport.runtime.css.*;
import java.util.*;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;

final class PlaceholderSuite {
    private PlaceholderSuite() {}
    static TestSupport run(String fixture)throws Exception {
        TestSupport t=new TestSupport("placeholder");run(t,fixture);invalidComputedAndDocument(t,fixture);return t;
    }
    static byte[] binary(int flags,int pseudo,boolean ancestor) {
        ByteBuffer b=ByteBuffer.allocate(128).order(ByteOrder.LITTLE_ENDIAN);
        b.putInt(0x5343504c).putShort((short)1).putShort((short)flags).putInt(0).putInt(1).putInt(0).putInt(0);
        b.putShort((short)0xffff).putInt(0).putInt(0).put((byte)0).putFloat(0).putFloat(0).put((byte)(ancestor?2:1));
        for(int i=0;i<(ancestor?2:1);i++) {
            b.put(new byte[]{(byte)(i==0?0:2),(byte)255,(byte)(ancestor?(i==1?pseudo:0):pseudo),0,0});if((flags&4)!=0)b.put((byte)0);
        }
        b.putShort((short)0);if((flags&2)!=0)b.putInt(0);return Arrays.copyOf(b.array(),b.position());
    }
    static void run(TestSupport t,String fixture)throws Exception {
        LpCssStylesheet sheet=LpCssStylesheet.parse(TestSupport.read(fixture));t.eq("placeholder emitted rules",8,sheet.rules.size());
        CssCascadeResolver r=new CssCascadeResolver(sheet);ViewportContext vp=new ViewportContext(640,640,1,false);
        TestNode doc=TestNode.doc(),parent=doc.child(TagKind.DIV,"parent"),input=parent.child(TagKind.INPUT,"hint").var("--hint","red");
        ComputedStyle owner=CascadeSuite.cs(r,input,vp),ph=r.computePlaceholder(input,owner,vp);
        t.eq("placeholder owner color unaffected",0xff111111,owner.color);t.near("owner font unaffected",16,owner.fontSize);
        t.eq("registered noninherit hint resets on pseudo","oklch(0.7 0.15 180)",ph.custom.get("--hint"));
        t.check("pseudo uses registration initial color",ph.color!=(int)CssColor.parse("red"));
        t.near("placeholder author opacity",.75,ph.opacity);t.check("placeholder italic",ph.italic);t.eq("placeholder weight",600,ph.fontWeight);
        t.near("origin first-child placeholder spacing",1,ph.letterSpacing);t.check("author placeholder color recorded",ph.placeholderColorSpecified);
        t.eq("query inserts no semantic child",1,parent.children.size());
        input.state(StyledNode.FOCUS);owner=CascadeSuite.cs(r,input,vp);ph=r.computePlaceholder(input,owner,vp);
        t.color("focus+parent origin placeholder mix",0xff8c53a2,ph.color);t.color("opacity only affects hint alpha",0xbf8c53a2,ph.placeholderTextColor(0x66778899));
        input.state(0);ViewportContext print=new ViewportContext(640,640,1,false,1,true,false,false,0,false,0);
        t.color("placeholder media vector",0xff123456,r.computePlaceholder(input,CascadeSuite.cs(r,input,print),print).color);
        TestNode area=parent.child(TagKind.TEXTAREA);ComputedStyle areaOwner=CascadeSuite.cs(r,area,vp),areaPh=r.computePlaceholder(area,areaOwner,vp);
        t.color("textarea placeholder own color",0xffabcdef,areaPh.color);t.color("textarea placeholder effective alpha",0x80abcdef,areaPh.placeholderTextColor(0xff000000));
        CssCascadeResolver defaults=new CssCascadeResolver(LpCssStylesheet.compileCss("input{color:#123456;font-size:19px}.inherit::placeholder{color:inherit}.current::placeholder{color:currentColor}"));
        for(String cl:new String[]{"plain","inherit","current"}) {
            TestNode n=TestNode.doc().child(TagKind.INPUT,cl);ComputedStyle own=CascadeSuite.cs(defaults,n,vp),hint=defaults.computePlaceholder(n,own,vp);
            t.near("hint inherits owner font "+cl,19,hint.fontSize);
            t.color("default or explicit author color "+cl,cl.equals("plain")?0x6699aabb:0xff123456,hint.placeholderTextColor(0x6699aabb));
        }
        for(int flag:new int[]{8,9,10,12,15})t.eq("flag8 adds no bytes independent extensions "+flag,1,LpCssStylesheet.parse(binary(flag,64,false)).rules.size());
        CascadeSuite.negative(t,"placeholder requires extension",binary(0,64,false));CascadeSuite.negative(t,"invalid pseudo bit128",binary(8,128,false));
        CascadeSuite.negative(t,"conflicting placeholder before",binary(8,80,false));CascadeSuite.negative(t,"placeholder ancestor forbidden",binary(8,64,true));
        t.eq("text input placeholder parser",1,LpCssStylesheet.compileCss("input::placeholder{color:red}").rules.size());
        t.eq("single colon placeholder invalid",0,LpCssStylesheet.compileCss("input:placeholder{color:red}").rules.size());
        t.eq("multiple pseudo elements invalid",0,LpCssStylesheet.compileCss("input::placeholder::before{color:red}").rules.size());
    }
    static void invalidComputedAndDocument(TestSupport t,String fixture)throws Exception {
        String[] values={"color:var(--missing)","--bad:20px;color:var(--bad)","color:blue;color:var(--missing)","color:bogus","color:blue;color:bogus","color:var(--missing,blue)","--bad:20px;color:var(--bad,blue)"};
        int[] expected={0xff123456,0xff123456,0xff123456,0xff757575,0xff0000ff,0xff0000ff,0xff123456};
        ViewportContext vp=new ViewportContext(640,640,1,false);
        for(int i=0;i<values.length;i++) {
            CssCascadeResolver r=new CssCascadeResolver(LpCssStylesheet.compileCss("input{color:#123456}input::placeholder{"+values[i]+"}"));
            TestNode node=TestNode.doc().child(TagKind.INPUT);ComputedStyle owner=CascadeSuite.cs(r,node,vp),hint=r.computePlaceholder(node,owner,vp);
            t.color("IACVT/native-UA distinction "+values[i],expected[i],hint.placeholderTextColor(0xff757575));
            t.color("IACVT never changes entered style",0xff123456,owner.color);
        }
        ViewMirror mirror=new ViewMirror();Wire2.Op create=new Wire2.Op();create.element=dev.lakeport.runtime.MirrorFixture.props(13);create.type="createElement";create.id=1;create.enabled=true;create.value="Entered value";
        Wire2.Op place=new Wire2.Op();place.type="place";place.id=1;place.parent=null;place.index=0;dev.lakeport.runtime.MirrorFixture.apply(mirror,create);dev.lakeport.runtime.MirrorFixture.apply(mirror,place);
        PresentationFixture.set(mirror,1,TagKind.INPUT,"hint","Hint text",Collections.emptyList(),Collections.emptyList());
        dev.lakeport.runtime.ui.StyledDocument doc=new dev.lakeport.runtime.ui.StyledDocument(mirror,new CssCascadeResolver(LpCssStylesheet.parse(TestSupport.read(fixture))));
        doc.rebuild();doc.restyle(vp);dev.lakeport.runtime.ui.StyledDocument.Element input=doc.element(1);
        t.check("production document computes placeholder",input.computed.placeholderStyle!=null);
        t.eq("production entered value preserved","Entered value",input.layout.text);
        t.eq("production placeholder text preserved","Hint text",input.layout.placeholder);
        t.eq("placeholder creates no child layout",0,input.children().size());
        t.color("production actual input color preserved",0xff111111,input.computed.color);
    }
    static void broad(TestSupport t,String path)throws Exception {
        CssCascadeResolver r=new CssCascadeResolver(LpCssStylesheet.parse(TestSupport.read(path)));ViewportContext vp=new ViewportContext(640,640,1,false);
        TestNode doc=TestNode.doc(),input=doc.child(TagKind.INPUT,"placeholder:text-gray-500");
        ComputedStyle owner=r.computeWithStyleAttribute(input,"color:#123456",r.compute(doc,null,vp),vp),hint=r.computePlaceholder(input,owner,vp);
        t.color("real Tailwind placeholder utility",0xff6a7282,hint.color);t.color("Tailwind placeholder never styles owner",0xff123456,owner.color);
    }
    @SuppressWarnings("unchecked")
    static void census(TestSupport t,String binary,String reference,String report)throws Exception {
        CssCascadeResolver r=new CssCascadeResolver(LpCssStylesheet.parse(TestSupport.read(binary)));
        Map<String,Object> ref=(Map<String,Object>)TestSupport.parseJson(new String(TestSupport.read(reference),java.nio.charset.StandardCharsets.UTF_8));
        List<Object> rows=(List<Object>)ref.get("rows"),mismatches=new ArrayList<Object>();
        ViewportContext vp=new ViewportContext(640,640,1,false);
        for(Object value:rows) {
            Map<String,Object> row=(Map<String,Object>)value;
            String candidate=(String)row.get("candidate"),tag=(String)row.get("tag");
            TestNode doc=TestNode.doc(),node=doc.child(tag.equals("input")?TagKind.INPUT:TagKind.TEXTAREA,candidate);
            ComputedStyle root=r.compute(doc,null,vp),owner=r.computeWithStyleAttribute(node,"color:#123456",root,vp),hint=r.computePlaceholder(node,owner,vp);
            int argb=hint.placeholderTextColor(0xff123456);int[] actual={(argb>>>16)&255,(argb>>>8)&255,argb&255,argb>>>24};
            List<Object> expected=(List<Object>)row.get("effectiveRgba");int maxError=0;
            for(int c=0;c<4;c++)maxError=Math.max(maxError,Math.abs(actual[c]-((Double)expected.get(c)).intValue()));
            t.check("browser independent color "+candidate+" "+tag,maxError<=1);
            if(maxError>1) {Map<String,Object> mismatch=new LinkedHashMap<String,Object>();mismatch.put("candidate",candidate);mismatch.put("tag",tag);mismatch.put("expected",expected);mismatch.put("actual",actual);mismatch.put("maxChannelError",maxError);mismatches.add(mismatch);}
        }
        Map<String,Object> result=new LinkedHashMap<String,Object>();result.put("rows",rows.size());result.put("tolerance",1);result.put("mismatches",mismatches);result.put("scope","numeric RGBA only, not glyph paint parity");TestSupport.write(report,TestSupport.json(result));
    }
}
