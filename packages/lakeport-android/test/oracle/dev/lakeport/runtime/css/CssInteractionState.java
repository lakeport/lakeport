package dev.lakeport.runtime.css;

import java.util.Collections;
import java.util.IdentityHashMap;
import java.util.Set;

/** Counts direct hover/active sources along semantic ancestry. Focus remains element-local. */
public final class CssInteractionState {
    public static final int ACTIONS=StyledNode.HOVER|StyledNode.ACTIVE;
    private static final class Counts { int hover,active; }
    private final IdentityHashMap<StyledNode,Counts> counts=new IdentityHashMap<StyledNode,Counts>();
    public void clear(){counts.clear();}
    public int flags(StyledNode node){Counts c=counts.get(node);return c==null?0:(c.hover>0?StyledNode.HOVER:0)|(c.active>0?StyledNode.ACTIVE:0);}
    /** Caller supplies its direct state before and after the event, never its derived pseudoState(). */
    public void changed(StyledNode source,int before,int after){
        int changed=(before^after)&ACTIONS;if(changed==0)return;
        int hover=(changed&StyledNode.HOVER)==0?0:(after&StyledNode.HOVER)!=0?1:-1;
        int active=(changed&StyledNode.ACTIVE)==0?0:(after&StyledNode.ACTIVE)!=0?1:-1;
        Set<StyledNode> seen=Collections.newSetFromMap(new IdentityHashMap<StyledNode,Boolean>());
        for(StyledNode node=source;node!=null && seen.add(node);node=node.styleParent()){
            if(node.tagKind()==TagKind.RAW_TEXT || node.tagKind()==TagKind.DOCUMENT || (node.pseudoState()&StyledNode.PSEUDO_ELEMENT_MASK)!=0)continue;
            Counts c=counts.get(node);if(c==null){c=new Counts();counts.put(node,c);}
            c.hover=Math.max(0,c.hover+hover);c.active=Math.max(0,c.active+active);
            if(c.hover==0 && c.active==0)counts.remove(node);
        }
    }
}
