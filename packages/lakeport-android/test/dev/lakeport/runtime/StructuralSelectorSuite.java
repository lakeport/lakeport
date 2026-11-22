package dev.lakeport.runtime;
import dev.lakeport.runtime.css.*;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.util.Arrays;

final class StructuralSelectorSuite {
    private StructuralSelectorSuite() {}
    static byte[] binary(int kind,int negated,int a,int b) {
        ByteBuffer out=ByteBuffer.allocate(128).order(ByteOrder.LITTLE_ENDIAN);
        out.putInt(0x5343504c).putShort((short)1).putShort((short)4).putInt(0).putInt(1).putInt(0).putInt(0);
        out.putShort((short)0xffff).putInt(0).putInt(0).put((byte)0).putFloat(0).putFloat(0);
        out.put(new byte[]{1,0,(byte)255,0,0,0,1,(byte)kind,(byte)negated}).putInt(a).putInt(b).putShort((short)0);
        return Arrays.copyOf(out.array(),out.position());
    }
    static byte[] siblingBinary(int combinator,boolean extended) {
        ByteBuffer out=ByteBuffer.allocate(128).order(ByteOrder.LITTLE_ENDIAN);
        out.putInt(0x5343504c).putShort((short)1).putShort((short)(extended?4:0)).putInt(0).putInt(1).putInt(0).putInt(0);
        out.putShort((short)0xffff).putInt(0).putInt(0).put((byte)0).putFloat(0).putFloat(0).put((byte)2);
        for(int c:new int[]{0,combinator}) {out.put(new byte[]{(byte)c,(byte)255,0,0,0});if(extended)out.put((byte)0);}
        out.putShort((short)0);return Arrays.copyOf(out.array(),out.position());
    }
    static void run(TestSupport t)throws Exception {
        TestNode parent=TestNode.doc().child(TagKind.DIV,"group");
        parent.child(TagKind.RAW_TEXT); parent.child(TagKind.DOCUMENT);
        TestNode a=parent.child(TagKind.DIV,"item","a");
        parent.child(TagKind.RAW_TEXT);parent.child(TagKind.DIV).state(StyledNode.BEFORE);
        TestNode b=parent.child(TagKind.DIV,"item","b"),c=parent.child(TagKind.SPAN,"item","c"),d=parent.child(TagKind.DIV,"item","d");
        TestNode[] nodes={a,b,c,d};
        String[] selectors={".item:first-child",".item:last-child",".item:nth-child(odd)",".item:nth-child(-n + 2)",".item:nth-last-child(2)",".item:nth-of-type(2)",".item:nth-last-of-type(2)",".item:only-child",".item:only-of-type",".item:not(:nth-child(odd))",".item:is(:first-child,:last-child)",".item:where(:nth-of-type(2))",".a + .item",".a ~ .item",".item:nth-child(-2147483648n+1)"};
        int[] masks={1,8,5,3,4,2,2,0,4,10,9,2,2,14,1};
        ViewportContext vp=new ViewportContext(640,640,1,false);
        for(int i=0;i<selectors.length;i++) {
            LpCssStylesheet sheet=LpCssStylesheet.compileCss(".b{display:none}.c{display:contents}"+selectors[i]+"{--match:yes}");
            t.eq("text structural rule retained "+selectors[i],3,sheet.rules.size());
            CssCascadeResolver resolver=new CssCascadeResolver(sheet);
            for(int j=0;j<nodes.length;j++)t.eq("semantic sibling text "+selectors[i]+" child"+j,(masks[i]&(1<<j))!=0?"yes":null,CascadeSuite.cs(resolver,nodes[j],vp).custom.get("--match"));
        }
        CssCascadeResolver specificity=new CssCascadeResolver(LpCssStylesheet.compileCss(".item:nth-child(2){--specific:nth}.item:where(:nth-child(2)){--zero:where}.item{--specific:base;--zero:base}"));
        t.eq("nth specificity retained","nth",CascadeSuite.cs(specificity,b,vp).custom.get("--specific"));
        t.eq("where specificity remains zero","base",CascadeSuite.cs(specificity,b,vp).custom.get("--zero"));
        for(int kind=1;kind<=6;kind++) {
            int bb=(kind==3||kind==6)?0:1;LpCssStylesheet sheet=LpCssStylesheet.parse(binary(kind,0,0,bb));
            t.check("parentless singleton kind"+kind,CssCascadeResolver.matches(sheet.rules.get(0),new TestNode(TagKind.DIV)));
        }
        t.check("signed minimum a handled",CssCascadeResolver.matches(LpCssStylesheet.parse(binary(1,0,Integer.MIN_VALUE,1)).rules.get(0),a));
        t.check("negation applies once",!CssCascadeResolver.matches(LpCssStylesheet.parse(binary(1,1,0,1)).rules.get(0),a));
        TestNode absent=new TestNode(TagKind.DIV);absent.parent=parent;
        t.check("missing membership rejects negation",!CssCascadeResolver.matches(LpCssStylesheet.parse(binary(1,1,0,1)).rules.get(0),absent));
        t.check("document excluded",!CssCascadeResolver.matches(LpCssStylesheet.parse(binary(1,1,0,1)).rules.get(0),parent.children.get(1)));
        t.check("generated pseudo excluded",!CssCascadeResolver.matches(LpCssStylesheet.parse(binary(1,1,0,1)).rules.get(0),parent.children.get(4)));
        for(int comb:new int[]{3,4}) {
            LpCssStylesheet sheet=LpCssStylesheet.parse(siblingBinary(comb,true));
            t.check("binary sibling combinator "+comb,CssCascadeResolver.matches(sheet.rules.get(0),b));
            t.check("binary sibling rejects missing membership "+comb,!CssCascadeResolver.matches(sheet.rules.get(0),absent));
            CascadeSuite.negative(t,"legacy rejects sibling combinator "+comb,siblingBinary(comb,false));
        }
        CascadeSuite.negative(t,"unknown structural kind",binary(7,0,0,1));CascadeSuite.negative(t,"structural negation byte",binary(1,2,0,1));
        CascadeSuite.negative(t,"only structural coefficients",binary(3,0,1,0));
        byte[] valid=binary(1,0,2,1);CascadeSuite.negative(t,"truncated structural coefficient",Arrays.copyOf(valid,valid.length-5));
        for(String unsupported:new String[]{".item:nth-child(2n of .a)",".item:nth-child(2147483648n)",".item:nth-child(2 n+1)"})
            t.eq("invalid/unsupported structural syntax "+unsupported,0,LpCssStylesheet.compileCss(unsupported+"{--x:yes}").rules.size());
    }
    static void emitted(TestSupport t,String path)throws Exception {
        LpCssStylesheet sheet=LpCssStylesheet.parse(TestSupport.read(path));t.eq("emitted structural rules",19,sheet.rules.size());
        TestNode parent=TestNode.doc().child(TagKind.DIV,"parent");
        TestNode a=parent.child(TagKind.DIV,"item","before");parent.child(TagKind.RAW_TEXT);parent.child(TagKind.DOCUMENT);
        parent.child(TagKind.DIV).state(StyledNode.BEFORE);
        TestNode b=parent.child(TagKind.DIV,"item"),c=parent.child(TagKind.SPAN,"item"),d=parent.child(TagKind.DIV,"item");
        TestNode[] nodes={a,b,c,d};
        String[] markers={"--first","--last","--only","--odd","--even","--first-three","--reverse-odd","--first-type","--last-type","--only-type","--second-type","--reverse-second-type","--not-last","--middle","--space","--adjacent","--general","--printed-second"};
        int[] masks={1,8,0,5,10,7,10,5,12,4,2,2,7,6,7,2,14,0};
        CssCascadeResolver resolver=new CssCascadeResolver(sheet);ViewportContext screen=new ViewportContext(640,640,1,false);
        for(int i=0;i<nodes.length;i++) {
            ComputedStyle cs=CascadeSuite.cs(resolver,nodes[i],screen);
            t.eq("emitted registration survives structural vector","retained",cs.custom.get("--registered"));
            for(int j=0;j<markers.length;j++)t.eq("emitted semantic sibling "+i+markers[j],(masks[j]&(1<<i))!=0?"yes":null,cs.custom.get(markers[j]));
        }
        ViewportContext print=new ViewportContext(640,640,1,false,1,true,false,false,0,false,0);
        t.eq("structural+media vector coexist","yes",CascadeSuite.cs(resolver,b,print).custom.get("--printed-second"));
        TestNode absent=new TestNode(TagKind.DIV);absent.parent=parent;
        LpCssStylesheet text=LpCssStylesheet.compileCss(":not(:nth-child(1)){--x:yes}");
        t.check("text negation cannot invent membership",!CssCascadeResolver.matches(text.rules.get(0),absent));
        parent.children.remove(a);parent.children.add(a);
        t.eq("reordered semantic first child updates","yes",CascadeSuite.cs(resolver,b,screen).custom.get("--first"));
        t.eq("reordered previous first child clears",null,CascadeSuite.cs(resolver,a,screen).custom.get("--first"));
    }

    static void tailwind(TestSupport t,String path)throws Exception {
        CssCascadeResolver resolver=new CssCascadeResolver(LpCssStylesheet.parse(TestSupport.read(path)));
        TestNode parent=TestNode.doc().child(TagKind.DIV,"space-x-4","divide-x-2");
        TestNode first=parent.child(TagKind.DIV),last=parent.child(TagKind.DIV);
        ViewportContext vp=new ViewportContext(640,640,1,false);
        ComputedStyle a=CascadeSuite.cs(resolver,first,vp),b=CascadeSuite.cs(resolver,last,vp);
        t.near("real Tailwind space-x first right margin",16,a.marginRight.resolve(640));
        t.near("real Tailwind divide-x first right border",2,a.borderRight);
        t.near("real Tailwind space-x last no margin",0,b.marginRight.resolve(640));
        t.near("real Tailwind divide-x last no border",0,b.borderRight);
    }

    private static TestNode pseudo(TestNode owner,int state) {
        TestNode n=new TestNode(owner.tag);n.parent=owner.parent;n.pseudo=state;n.selectorOriginNode=owner;n.classes.addAll(owner.classes);return n;
    }
    static void pseudoEmitted(TestSupport t,String path)throws Exception {
        LpCssStylesheet sheet=LpCssStylesheet.parse(TestSupport.read(path));t.eq("emitted pseudo rules",3,sheet.rules.size());
        CssCascadeResolver resolver=new CssCascadeResolver(sheet);ViewportContext vp=new ViewportContext(640,640,1,false);
        TestNode parent=TestNode.doc().child(TagKind.DIV,"parent");TestNode a=parent.child(TagKind.DIV,"item","before"),b=parent.child(TagKind.DIV,"item"),c=parent.child(TagKind.DIV,"item");
        ComputedStyle beforeA=resolver.compute(pseudo(a,StyledNode.BEFORE),CascadeSuite.cs(resolver,a,vp),vp);
        ComputedStyle beforeB=resolver.compute(pseudo(b,StyledNode.BEFORE),CascadeSuite.cs(resolver,b,vp),vp);
        ComputedStyle afterB=resolver.compute(pseudo(b,StyledNode.AFTER),CascadeSuite.cs(resolver,b,vp),vp);
        ComputedStyle afterC=resolver.compute(pseudo(c,StyledNode.AFTER),CascadeSuite.cs(resolver,c,vp),vp);
        t.eq("origin structural+child before","yes",beforeA.custom.get("--pseudo-first"));
        t.eq("origin structural second before rejects",null,beforeB.custom.get("--pseudo-first"));
        t.eq("origin adjacent after","yes",afterB.custom.get("--pseudo-adjacent"));
        t.eq("origin negated last after","yes",afterB.custom.get("--pseudo-not-last"));
        t.eq("origin last after rejects",null,afterC.custom.get("--pseudo-not-last"));
        TestNode grandchild=b.child(TagKind.DIV,"item");
        t.eq("origin direct-child excludes deeper descendant",null,resolver.compute(pseudo(grandchild,StyledNode.BEFORE),CascadeSuite.cs(resolver,grandchild,vp),vp).custom.get("--pseudo-first"));
        TestNode unknown=new TestNode(TagKind.DIV);unknown.parent=parent;unknown.pseudo=StyledNode.BEFORE;unknown.classes.add("item");
        t.eq("missing explicit pseudo owner does not guess",null,resolver.compute(unknown,null,vp).custom.get("--pseudo-first"));
    }

}
