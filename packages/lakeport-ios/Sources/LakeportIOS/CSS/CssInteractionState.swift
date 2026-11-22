import Foundation

/// Counts direct hover/active sources on semantic ancestors. Focus stays element-local.
public final class CssInteractionState {
    public static let actions=PseudoBits.HOVER|PseudoBits.ACTIVE
    private struct Counts { var hover=0;var active=0 }
    private var counts:[ObjectIdentifier:Counts]=[:]
    public init(){}
    public func clear(){counts.removeAll()}
    public func flags(_ node:StyledNode)->Int{
        guard let c=counts[ObjectIdentifier(node)] else{return 0}
        return (c.hover>0 ? PseudoBits.HOVER : 0)|(c.active>0 ? PseudoBits.ACTIVE : 0)
    }
    /// Supply direct event bits, rather than already derived pseudoState().
    public func changed(_ source:StyledNode,before:Int,after:Int){
        let changed=(before^after)&Self.actions;if changed==0{return}
        let hover=changed&PseudoBits.HOVER==0 ? 0 : after&PseudoBits.HOVER != 0 ? 1 : -1
        let active=changed&PseudoBits.ACTIVE==0 ? 0 : after&PseudoBits.ACTIVE != 0 ? 1 : -1
        var current:StyledNode?=source,seen:Set<ObjectIdentifier>=[]
        while let node=current,seen.insert(ObjectIdentifier(node)).inserted{
            current=node.styleParent()
            if node.tagKind()==TagKind.RAW_TEXT || node.tagKind()==TagKind.DOCUMENT || node.pseudoState()&PseudoBits.ELEMENT_MASK != 0{continue}
            let id=ObjectIdentifier(node);var c=counts[id] ?? Counts();c.hover=max(0,c.hover+hover);c.active=max(0,c.active+active)
            if c.hover==0 && c.active==0{counts.removeValue(forKey:id)}else{counts[id]=c}
        }
    }
}
