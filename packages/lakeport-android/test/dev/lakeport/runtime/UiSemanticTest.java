package dev.lakeport.runtime;

import dev.lakeport.runtime.plugin.NativeProperties;
import dev.lakeport.runtime.ui.SemanticElement;
import dev.lakeport.runtime.ui.SemanticEvents;
import dev.lakeport.runtime.ui.StyledDocument;
import dev.lakeport.runtime.css.*;
import dev.lakeport.runtime.layout.LayoutNode;
import java.math.BigInteger;


/** Normalized DTO -> production UI/property adapter integration (no second wire parser). */
public final class UiSemanticTest {
    private static void check(boolean value) { if(!value)throw new AssertionError(); }
    public static void main(String[] args) {
        ViewMirror mirror=new ViewMirror();
        Wire2.Op op=new Wire2.Op();op.element=dev.lakeport.runtime.MirrorFixture.props(12);op.type="createElement";op.id=1;op.label="Accessible button";op.enabled=true;
        op.element=new Object[]{new Object[]{1L},"Accessible button",true,java.util.stream.LongStream.range(0,27).boxed().toArray(),new Object[]{"/inbox",true},new Object[]{"row",BigInteger.valueOf(125),4L},new Object[]{"",new Object[0],new Object[0]},null,null,null};
        dev.lakeport.runtime.MirrorFixture.apply(mirror,op);
        Wire2.Op text=new Wire2.Op();text.type="createText";text.id=2;text.value="Child text";dev.lakeport.runtime.MirrorFixture.apply(mirror,text);
        // Test-only property-adapter specimen below; canonical wire admission is covered by NativeSemanticFrameTest.
        Wire2.Op place=new Wire2.Op();place.type="place";place.id=2;place.parent=1L;MirrorFixture.apply(mirror,place);
        mirror.get(1).element=op.element;
        StyledDocument doc=new StyledDocument(mirror,new CssCascadeResolver(LpCssStylesheet.empty()));doc.rebuild();
        StyledDocument.Element button=doc.element(1);
        check(button.layout.kind==LayoutNode.BOX && button.domChildren().size()==1);
        check(SemanticEvents.KINDS.length==27);
        for(String kind:SemanticEvents.KINDS)check(SemanticElement.allows(button,kind));
        check(SemanticElement.router(button)[0].equals("/inbox"));check(SemanticElement.flip(button)[1].equals("125"));
        Object[] disabled=op.element.clone();disabled[2]=false;mirror.get(1).element=disabled;doc.rebuild();
        for(String kind:SemanticEvents.KINDS)check(!SemanticElement.allows(doc.element(1),kind));
        NativeProperties props=new NativeProperties(new Object[]{new Object[]{"integer",new Object[]{2L,new BigInteger("123456789012345678901234567890")}},new Object[]{"label",new Object[]{3L,"A\u0000😀"}},new Object[]{"nested",new Object[]{5L,new Object[]{new Object[]{"enabled",new Object[]{1L,true}}}}}});
        check(props.opt("integer").equals(new BigInteger("123456789012345678901234567890")));
        check(props.getString("label").equals("A\u0000😀"));check(props.optString("missing","fallback").equals("fallback"));
        try { props.values().put("bad",true);throw new AssertionError(); }catch(UnsupportedOperationException expected){}
        NativeWire.Event scroll=SemanticEvents.scroll(1.25f,-2.5f,0.125f,-0.5f);
        check(scroll.kind==9 && scroll.x==1250 && scroll.y==-2500 && scroll.deltaX==125 && scroll.deltaY==-500);
        // Scoped plugin registry isolation: fallback lookup without leaking local registrations into parent.
        dev.lakeport.runtime.plugin.LakeportPluginRegistry parentReg=new dev.lakeport.runtime.plugin.LakeportPluginRegistry();
        dev.lakeport.runtime.plugin.LakeportPlugin sharedPlugin=new dev.lakeport.runtime.plugin.LakeportPlugin() {
            @Override public String pluginId() { return "shared"; }
            @Override public void invoke(android.content.Context ctx, String m, String p, dev.lakeport.runtime.plugin.LakeportPluginCallback cb) { cb.resolve("parent:"+m); }
        };
        dev.lakeport.runtime.plugin.LakeportPlugin localPlugin=new dev.lakeport.runtime.plugin.LakeportPlugin() {
            @Override public String pluginId() { return "local"; }
            @Override public void invoke(android.content.Context ctx, String m, String p, dev.lakeport.runtime.plugin.LakeportPluginCallback cb) { cb.resolve("a:"+m); }
        };
        parentReg.registerPlugin(sharedPlugin);
        dev.lakeport.runtime.plugin.LakeportPluginRegistry childA=new dev.lakeport.runtime.plugin.LakeportPluginRegistry(parentReg);
        dev.lakeport.runtime.plugin.LakeportPluginRegistry childB=new dev.lakeport.runtime.plugin.LakeportPluginRegistry(parentReg);
        childA.registerPlugin(localPlugin);
        check(childA.getPlugin("shared")==sharedPlugin);
        check(childA.getPlugin("local")==localPlugin);
        check(childB.getPlugin("local")==null);
        check(parentReg.getPlugin("local")==null);
        childA.unregisterPlugin("local");
        check(childA.getPlugin("local")==null);
        check(dev.lakeport.runtime.plugin.LakeportPluginRegistry.scoped().getPlugin("nonexistent")==null);
        System.out.println("PASS typed UI: child-bearing button, all 27 admissions/disabled, router/FLIP, exact portable values, scroll projection, scoped plugin registry");
    }
}
