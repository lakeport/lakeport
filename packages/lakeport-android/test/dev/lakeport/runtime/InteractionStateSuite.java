package dev.lakeport.runtime;
import dev.lakeport.runtime.css.*;
import dev.lakeport.runtime.ui.StyledDocument;

import java.util.*;

/** Actual document/state/cascade transitions, using real projected model objects without wire admission. */
public final class InteractionStateSuite {
    private InteractionStateSuite(){}
    private static void state(TestSupport t,StyledDocument.Element e,int flag,boolean expected,String label){t.eq(label,expected,(e.pseudoState()&flag)!=0);}
    @SuppressWarnings("unchecked")
    static TestSupport run()throws Exception{
        TestSupport t=new TestSupport("interaction-state");ViewMirror mirror=new ViewMirror();
        java.lang.reflect.Field field=ViewMirror.class.getDeclaredField("nodes");field.setAccessible(true);Map<Long,ViewMirror.Node> nodes=(Map<Long,ViewMirror.Node>)field.get(mirror);
        ViewMirror.Node root=new ViewMirror.Node(1,"group"),left=new ViewMirror.Node(2,"group"),text=new ViewMirror.Node(3,"text"),right=new ViewMirror.Node(4,"group"),otherText=new ViewMirror.Node(5,"text");
        root.children.addAll(Arrays.asList(2L,4L));left.parent=1L;right.parent=1L;left.children.add(3L);text.parent=2L;right.children.add(5L);otherText.parent=4L;text.value="left";otherText.value="right";
        for(ViewMirror.Node n:new ViewMirror.Node[]{root,left,text,right,otherText})nodes.put(n.id,n);
        for(int id:new int[]{1,2,4})PresentationFixture.set(mirror,id,TagKind.DIV,id==1?"group":"child","",Collections.emptyList(),Collections.emptyList());
        java.lang.reflect.Field roots=ViewMirror.class.getDeclaredField("orderedRoots");roots.setAccessible(true);((List<ViewMirror.Node>)roots.get(mirror)).add(root);
        String css=".group:hover .child{color:red}.group:active .child{opacity:.5}.group:not(:hover){--out:yes}.group:focus{--parent-focus:bad}.child:focus{--self-focus:yes}@media(hover:hover){.group:hover{--capability:yes}}";
        CssCascadeResolver resolver=new CssCascadeResolver(LpCssStylesheet.compileCss(css));StyledDocument doc=new StyledDocument(mirror,resolver);doc.rebuild();ViewportContext vp=new ViewportContext(640,640,1,false,1,true);
        StyledDocument.Element g=doc.element(1),a=doc.element(2),b=doc.element(4),raw=doc.element(3);
        t.check("raw hover source changes",doc.setPseudo(3,StyledNode.HOVER,true));t.check("duplicate source is no change",!doc.setPseudo(3,StyledNode.HOVER,true));
        state(t,g,StyledNode.HOVER,true,"raw source marks group");state(t,a,StyledNode.HOVER,true,"raw source marks owning element");state(t,b,StyledNode.HOVER,false,"unrelated sibling unhovered");state(t,raw,StyledNode.HOVER,false,"raw text is not hovered element");state(t,doc.document,StyledNode.HOVER,false,"document surrogate unmarked");
        doc.restyle(vp);t.color("group hover actual cascade descendant",0xffff0000,b.computed.color);t.eq("hover negative selector disabled",null,g.computed.custom.get("--out"));t.eq("explicit hover media true","yes",g.computed.custom.get("--capability"));
        doc.restyle(new ViewportContext(640,640,1,false,1,false));t.eq("hover state does not invent input capability",null,g.computed.custom.get("--capability"));
        doc.setPseudo(5,StyledNode.HOVER,true);doc.setPseudo(3,StyledNode.HOVER,false);state(t,g,StyledNode.HOVER,true,"other descendant keeps ancestor hovered");state(t,a,StyledNode.HOVER,false,"leaving first subtree clears it");state(t,b,StyledNode.HOVER,true,"second subtree remains hovered");doc.setPseudo(5,StyledNode.HOVER,false);state(t,g,StyledNode.HOVER,false,"leaving both subtrees clears ancestor");
        doc.setPseudo(1,StyledNode.HOVER,true);doc.setPseudo(3,StyledNode.HOVER,true);doc.setPseudo(3,StyledNode.HOVER,false);state(t,g,StyledNode.HOVER,true,"direct ancestor source preserved");doc.setPseudo(1,StyledNode.HOVER,false);state(t,g,StyledNode.HOVER,false,"direct ancestor exit clears final source");
        doc.setPseudo(3,StyledNode.ACTIVE,true);state(t,g,StyledNode.ACTIVE,true,"active raw source marks ancestors");doc.restyle(vp);t.near("group active actual cascade",.5,b.computed.opacity);doc.setPseudo(3,StyledNode.ACTIVE,false);state(t,g,StyledNode.ACTIVE,false,"active cancel clears ancestors");
        doc.setPseudo(2,StyledNode.FOCUS,true);state(t,a,StyledNode.FOCUS,true,"focus remains own node");state(t,g,StyledNode.FOCUS,false,"focus does not become focus-within");doc.restyle(vp);t.eq("self focus cascade","yes",a.computed.custom.get("--self-focus"));t.eq("ancestor focus never inferred",null,g.computed.custom.get("--parent-focus"));doc.setPseudo(2,StyledNode.FOCUS,false);
        doc.setPseudo(3,StyledNode.HOVER,true);left.children.remove(3L);right.children.add(3L);text.parent=4L;doc.rebuild();state(t,doc.element(2),StyledNode.HOVER,false,"reparent clears old ancestry");state(t,doc.element(4),StyledNode.HOVER,true,"reparent recomputes new ancestry");state(t,doc.element(1),StyledNode.HOVER,true,"reparent retains common ancestor");
        right.children.remove(3L);nodes.remove(3L);doc.rebuild();state(t,doc.element(4),StyledNode.HOVER,false,"removed source clears old ancestor");state(t,doc.element(1),StyledNode.HOVER,false,"removed source clears group");t.check("removed source cannot be toggled",!doc.setPseudo(3,StyledNode.HOVER,false));
        t.check("element bit cannot be injected",!doc.setPseudo(2,StyledNode.BEFORE,true));
        return t;
    }
    public static void main(String[] args)throws Exception{TestSupport t=run();TestSupport.write(args[0],TestSupport.json(t.toMap()));System.out.println("Interaction "+t.checks+" checks "+t.failures.size()+" failures");if(!t.ok())System.exit(1);}
}
