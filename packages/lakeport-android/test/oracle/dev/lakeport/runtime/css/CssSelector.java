package dev.lakeport.runtime.css;

import java.util.ArrayList;
import java.util.Collections;
import java.util.IdentityHashMap;
import java.util.List;
import java.util.Set;
import static dev.lakeport.runtime.css.CssSupports.Truth;

/** Selector queries retain unavailable semantic context under every boolean composition. */
public final class CssSelector {
    private CssSelector() {}
    private static Truth truth(boolean value) { return value ? Truth.TRUE : Truth.FALSE; }
    public static String asciiLower(String value) {
        StringBuilder out=new StringBuilder(value.length());
        for(int i=0;i<value.length();i++){char c=value.charAt(i);out.append(c>='A' && c<='Z' ? (char)(c+32) : c);}return out.toString();
    }
    private static boolean ws(char c) { return c==' ' || c=='\t' || c=='\n' || c=='\r' || c=='\f'; }
    public static boolean attributeValue(LpCssStylesheet.AttrMatcher attr,String value) {
        if(attr.op==0)return true;
        String needle=attr.value==null?"":attr.value;
        if(attr.flags==1){value=asciiLower(value);needle=asciiLower(needle);}
        switch(attr.op){
            case 1:return value.equals(needle);
            case 2:
                if(needle.isEmpty())return false;
                for(int i=0;i<needle.length();i++)if(ws(needle.charAt(i)))return false;
                for(int start=0;start<value.length();) {while(start<value.length() && ws(value.charAt(start)))start++;int end=start;while(end<value.length() && !ws(value.charAt(end)))end++;if(value.substring(start,end).equals(needle))return true;start=end;}return false;
            case 3:return value.equals(needle) || value.startsWith(needle+"-");
            case 4:return !needle.isEmpty() && value.startsWith(needle);
            case 5:return !needle.isEmpty() && value.endsWith(needle);
            case 6:return !needle.isEmpty() && value.contains(needle);
            default:return false;
        }
    }
    /** Also bound supplemental-text trees; wire decoding independently validates before construction. */
    public static boolean validMetadata(LpCssStylesheet.Compound[] chain) {return valid(chain,new int[]{0},0,false);}
    private static boolean valid(LpCssStylesheet.Compound[] chain,int[] budget,int depth,boolean inHas) {
        if(chain.length==0 || chain.length>255)return false;
        for(LpCssStylesheet.Compound c:chain){
            if(++budget[0]>4096 || c.pseudoFuncs.length>32 || c.pseudoFuncs.length>0 && depth>=16)return false;
            for(LpCssStylesheet.PseudoFunc f:c.pseudoFuncs){
                if(f.kind==4){
                    if(inHas || f.relBranches==null || f.relBranches.length==0 || f.relBranches.length>64)return false;
                    for(LpCssStylesheet.RelativeSelector r:f.relBranches){for(LpCssStylesheet.Compound cc:r.compounds)if((cc.pseudoFlags&0x70)!=0)return false;if(!valid(r.compounds,budget,depth+1,true))return false;}
                } else {
                    if(f.kind<1 || f.kind>3 || f.branches==null || f.branches.length>64 || f.kind==3 && f.branches.length==0)return false;
                    for(LpCssStylesheet.Compound[] branch:f.branches){for(LpCssStylesheet.Compound cc:branch)if((cc.pseudoFlags&0x70)!=0)return false;if(!valid(branch,budget,depth+1,inHas))return false;}
                }
            }
        }return true;
    }
    public static boolean boundedText(String s){
        int depth=0,bracket=0,quote=0;boolean escape=false;
        for(int i=0;i<s.length();i++){char c=s.charAt(i);if(escape){escape=false;continue;}if(c=='\\'){escape=true;continue;}if(quote!=0){if(c==quote)quote=0;continue;}if(c=='\''||c=='"'){quote=c;continue;}if(c=='[')bracket++;if(c==']')bracket--;if(bracket==0){if(c=='(' && ++depth>16)return false;if(c==')')depth--;}}
        return true;
    }
    private static final class Context {
        final Set<String> unavailable; int remaining=65536;
        Context(Set<String> unavailable){this.unavailable=unavailable;}
        Truth unknown(String reason){unavailable.add(reason);return Truth.UNKNOWN;}
        boolean tick(){return --remaining>=0;}
        Context branch(){return new Context(unavailable);}
    }
    private static boolean element(StyledNode n){return n!=null && n.tagKind()!=TagKind.RAW_TEXT && n.tagKind()!=TagKind.DOCUMENT && (n.pseudoState()&StyledNode.PSEUDO_ELEMENT_MASK)==0;}
    private static boolean childContext(StyledNode n) {
        List<? extends StyledNode> raw=n.styleChildren();if(raw==null)return false;
        for(StyledNode k:raw)if(k==null)return false;return true;
    }
    private static List<StyledNode> children(StyledNode n,Context ctx){
        List<StyledNode> out=new ArrayList<StyledNode>();List<? extends StyledNode> raw=n.styleChildren();
        if(raw==null){ctx.unknown("ordered child context");return out;}
        for(StyledNode k:raw)if(k==null)ctx.unknown("ordered child context");else if(element(k))out.add(k);return out;
    }
    private static List<StyledNode> siblings(StyledNode n,Context ctx){return n.styleParent()==null?Collections.singletonList(n):children(n.styleParent(),ctx);}
    private static int identityIndex(List<StyledNode> nodes,StyledNode n){for(int i=0;i<nodes.size();i++)if(nodes.get(i)==n)return i;return -1;}
    private static boolean membership(StyledNode n,Context ctx){return element(n) && identityIndex(siblings(n,ctx),n)>=0;}
    private static boolean siblingContext(StyledNode n){return n.styleParent()==null || childContext(n.styleParent());}
    private static Truth attribute(LpCssStylesheet.AttrMatcher a,StyledNode n,Context ctx){
        String name=asciiLower(a.name),value;
        if(a.namespace==0)value=n.dataAttr(name);
        else {StyledNode.AttributeValue v=n.standardAttribute(name);if(v==null || !v.available)return ctx.unknown("standard attribute: "+name);value=v.value;}
        return value==null?Truth.FALSE:truth(attributeValue(a,value));
    }
    private static Truth structural(LpCssStylesheet.StructuralTest t,StyledNode n,Context ctx){
        if(!element(n) || !membership(n,ctx) || !siblingContext(n))return ctx.unknown("structural sibling context");
        long index=0,total=0;
        for(StyledNode k:siblings(n,ctx)){if(t.kind>=4 && k.tagKind()!=n.tagKind())continue;total++;if(k==n)index=total;}
        if(index==0)return ctx.unknown("structural sibling context");
        long pos=t.kind==2 || t.kind==5?total-index+1:index,diff=pos-(long)t.b;
        boolean matches=t.kind==3 || t.kind==6?total==1:t.a==0?diff==0:diff%(long)t.a==0 && diff/(long)t.a>=0;
        return truth(t.negated?!matches:matches);
    }
    public static Truth evaluate(LpCssStylesheet.Rule rule,StyledNode node,Set<String> unavailable){return chain(rule.chain,node,new Context(unavailable));}
    public static Truth evaluateCompound(LpCssStylesheet.Compound c,StyledNode n,Set<String> unavailable){return compound(c,n,new Context(unavailable));}
    private static Truth compound(LpCssStylesheet.Compound c,StyledNode target,Context ctx){
        if(!ctx.tick())return ctx.unknown("selector traversal budget");
        if(target==null || target.tagKind()==TagKind.RAW_TEXT)return Truth.FALSE;
        int pseudo=target.pseudoState()&StyledNode.PSEUDO_ELEMENT_MASK;
        if((c.pseudoFlags&StyledNode.PSEUDO_ELEMENT_MASK)!=pseudo)return Truth.FALSE;
        StyledNode n=target.selectorOrigin();
        if(n==null || pseudo!=0 && n==target)return ctx.unknown("originating element context");
        int tag=n.tagKind();Truth result=Truth.TRUE;
        if(c.tagMatch==TagKind.MATCH_ROOT)result=truth(tag==TagKind.DOCUMENT);
        else if(c.tagMatch==TagKind.BODY){
            if(tag==TagKind.BODY)result=Truth.TRUE;
            else if(tag!=TagKind.DOCUMENT)result=Truth.FALSE;
            else {boolean bodyChild=false;for(StyledNode k:children(n,ctx))if(k.tagKind()==TagKind.BODY)bodyChild=true;result=bodyChild?Truth.FALSE:childContext(n)?Truth.TRUE:ctx.unknown("body surrogate context");}
        }
        else if(c.tagMatch!=TagKind.MATCH_ANY)result=truth(c.tagMatch==tag);
        int required=c.pseudoFlags&StyledNode.PSEUDO_CLASS_MASK;result=result.and(truth((n.pseudoState()&required)==required));
        if(c.id!=null)result=result.and(attribute(new LpCssStylesheet.AttrMatcher("id",1,c.id,0,1),n,ctx));
        for(String name:c.classes)result=result.and(truth(n.hasClass(name)));
        for(LpCssStylesheet.AttrMatcher a:c.attrs)result=result.and(attribute(a,n,ctx));
        for(LpCssStylesheet.StructuralTest test:c.structuralTests)result=result.and(structural(test,n,ctx));
        for(LpCssStylesheet.PseudoFunc fn:c.pseudoFuncs){
            Truth branches=Truth.FALSE;
            if(fn.kind==4){if(!element(n))branches=ctx.unknown("relational element context");else for(LpCssStylesheet.RelativeSelector rel:fn.relBranches)branches=branches.or(relative(rel,0,n,ctx.branch(),0));}
            else for(LpCssStylesheet.Compound[] branch:fn.branches)branches=branches.or(chain(branch,n,ctx.branch()));
            result=result.and(fn.kind==3?branches.not():branches);
        }
        return result;
    }
    private static Truth chain(LpCssStylesheet.Compound[] chain,StyledNode n,Context ctx){
        if(chain.length==0)return Truth.FALSE;
        Truth head=compound(chain[0],n,ctx);StyledNode origin=n.selectorOrigin();
        if(origin==null || (n.pseudoState()&StyledNode.PSEUDO_ELEMENT_MASK)!=0 && origin==n)return head.and(ctx.unknown("originating element context"));
        return head.and(from(chain,1,origin,ctx));
    }
    private static Truth from(LpCssStylesheet.Compound[] chain,int step,StyledNode n,Context ctx){
        if(step==chain.length)return Truth.TRUE;
        if(!ctx.tick())return ctx.unknown("selector traversal budget");
        LpCssStylesheet.Compound c=chain[step];Truth result=Truth.FALSE;
        if(c.combinatorToRight==2){StyledNode p=n.styleParent();return p==null?Truth.FALSE:compound(c,p,ctx).and(from(chain,step+1,p,ctx));}
        if(c.combinatorToRight==3 || c.combinatorToRight==4){
            if(!membership(n,ctx))return ctx.unknown("sibling membership context");
            if(!siblingContext(n)){if(c.combinatorToRight==3)return ctx.unknown("sibling slot context");result=ctx.unknown("sibling slot context");}
            List<StyledNode> sibs=siblings(n,ctx);int index=identityIndex(sibs,n);
            for(int i=index-1;i>=0;i--){StyledNode k=sibs.get(i);result=result.or(compound(c,k,ctx).and(from(chain,step+1,k,ctx)));if(c.combinatorToRight==3)break;}return result;
        }
        Set<StyledNode> seen=Collections.newSetFromMap(new IdentityHashMap<StyledNode,Boolean>());
        for(StyledNode p=n.styleParent();p!=null;p=p.styleParent()){
            if(!seen.add(p))return result.or(ctx.unknown("cyclic ancestor context"));
            result=result.or(compound(c,p,ctx).and(from(chain,step+1,p,ctx)));
        }return result;
    }
    private static Truth relative(LpCssStylesheet.RelativeSelector rel,int step,StyledNode n,Context ctx,int depth){
        if(step==rel.compounds.length)return Truth.TRUE;
        if(depth>512 || !ctx.tick())return ctx.unknown("selector traversal budget");
        int comb=rel.combinators[step];Truth result=Truth.FALSE;
        if(comb==1 || comb==2){
            if(!childContext(n))result=ctx.unknown("ordered child context");
            for(StyledNode k:children(n,ctx)){
                Truth edge=k.styleParent()==n?Truth.TRUE:ctx.unknown("child parent context");
                Truth here=compound(rel.compounds[step],k,ctx).and(relative(rel,step+1,k,ctx,depth+1));
                result=result.or(edge.and(here));
                if(comb==1)result=result.or(edge.and(relative(rel,step,k,ctx,depth+1)));
            }return result;
        }
        if(!membership(n,ctx))return ctx.unknown("sibling membership context");
        if(!siblingContext(n)){if(comb==3)return ctx.unknown("sibling slot context");result=ctx.unknown("sibling slot context");}
        List<StyledNode> sibs=siblings(n,ctx);int index=identityIndex(sibs,n);
        for(int i=index+1;i<sibs.size();i++){StyledNode k=sibs.get(i);result=result.or(compound(rel.compounds[step],k,ctx).and(relative(rel,step+1,k,ctx,depth+1)));if(comb==3)break;}
        return result;
    }
}
