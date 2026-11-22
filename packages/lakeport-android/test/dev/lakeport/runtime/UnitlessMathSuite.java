package dev.lakeport.runtime;
import dev.lakeport.runtime.css.*;

final class UnitlessMathSuite {
    private UnitlessMathSuite() {}
    static void run(TestSupport t) {
        String[] valid={"calc(2 / 1.5)","min(2, 1.5)","max(1, calc(2 / 1.5))","clamp(1, 2, 1.5)","calc((1 + 2) * 2 / 3)","calc(0)"};
        double[] expected={4.0/3,1.5,4.0/3,1.5,2,0};
        for(int i=0;i<valid.length;i++) t.near("typed scalar "+valid[i],expected[i],CssMathEvaluator.evaluateNumber(valid[i]));
        for(String raw:new String[]{"calc(1px)","calc(0px)","calc(1px - 1px)","calc(50%)","calc(1 + 1px)","calc(1 / 0)","calc(1e308 * 1e308)","calc(1e39)","min(1, 1px)","2 / 1.5","clamp(1, 2)"})
            t.check("reject non-number/invalid scalar "+raw,Double.isNaN(CssMathEvaluator.evaluateNumber(raw)));
        t.check("number math not reinterpreted as length",OracleCssParse.length("calc(2 / 1.5)",OracleCssParse.UnitContext.NEUTRAL,true,true)==null);
        String css=".parent{font-size:24px;--ratio:calc(2 / 1.5);line-height:var(--ratio);opacity:calc(1 / 2);flex-grow:max(1, 2);flex-shrink:clamp(0, 3, 2);scale:calc(2 / 1.5)} .child{font-size:30px} .length{line-height:calc(1px)} .invalid{line-height:calc(1 / 0);opacity:calc(1px);flex-grow:calc(1px);scale:calc(1px)} .negative{line-height:calc(-1)} .overflow{line-height:calc(1e39px);opacity:calc(1e39);scale:calc(1e39)}";
        CssCascadeResolver resolver=new CssCascadeResolver(LpCssStylesheet.compileCss(css));
        ViewportContext vp=new ViewportContext(640,640,1,false);
        TestNode parent=TestNode.doc().child(TagKind.DIV,"parent");
        ComputedStyle p=CascadeSuite.cs(resolver,parent,vp),c=CascadeSuite.cs(resolver,parent.child(TagKind.DIV,"child"),vp);
        t.eq("unitless line-height number kind",ComputedStyle.LH_NUMBER,p.lineHeightKind);
        t.near("parent unitless line-height",32,p.lineHeightPx(p.fontSize));
        t.near("number multiplier inherited against child font",40,c.lineHeightPx(c.fontSize));
        t.near("unitless opacity math",.5,p.opacity);t.near("unitless flex grow",2,p.flexGrow);t.near("unitless flex shrink",2,p.flexShrink);
        t.near("unitless individual scale math",4.0/3,p.transform.resolve(100,100)[2]);
        ComputedStyle length=CascadeSuite.cs(resolver,parent.child(TagKind.DIV,"length"),vp);
        t.eq("dimensional line-height remains length",ComputedStyle.LH_PX,length.lineHeightKind);t.near("dimensional line-height pixel value",1,length.lineHeightPx(length.fontSize));
        ComputedStyle bad=CascadeSuite.cs(resolver,parent.child(TagKind.DIV,"invalid"),vp);
        t.near("invalid line-height inherits",32,bad.lineHeightPx(bad.fontSize));t.near("dimensional opacity rejected",1,bad.opacity);t.near("dimensional grow rejected",0,bad.flexGrow);
        t.check("dimensional scale rejected",bad.transform.isIdentity());
        ComputedStyle negative=CascadeSuite.cs(resolver,parent.child(TagKind.DIV,"negative"),vp);
        t.near("negative line-height expression rejected",32,negative.lineHeightPx(negative.fontSize));
        ComputedStyle overflow=CascadeSuite.cs(resolver,parent.child(TagKind.DIV,"overflow"),vp);
        t.near("overflowing length line-height rejected",32,overflow.lineHeightPx(overflow.fontSize));
        t.near("nonfinite opacity expression rejected",1,overflow.opacity);t.check("nonfinite scale rejected",overflow.transform.isIdentity());
    }
    static void emitted(TestSupport t,String path) throws Exception {
        CssCascadeResolver resolver=new CssCascadeResolver(LpCssStylesheet.parse(TestSupport.read(path)));
        TestNode doc=TestNode.doc(),main=doc.child(TagKind.MAIN,"min-h-screen","bg-stone-100","p-8");
        TestNode section=main.child(TagKind.SECTION,"flex","flex-col","gap-6","rounded-xl","bg-white","p-6","shadow-md","dark:bg-stone-900");
        TestNode heading=section.child(TagKind.H1,"text-2xl","font-semibold","text-teal-700");
        ComputedStyle style=CascadeSuite.cs(resolver,heading,new ViewportContext(640,640,1,false));
        t.near("emitted Tailwind heading font",24,style.fontSize);
        t.eq("emitted Tailwind line-height number kind",ComputedStyle.LH_NUMBER,style.lineHeightKind);
        t.near("emitted Tailwind calc line-height 32px",32,style.lineHeightPx(style.fontSize));
    }
}
