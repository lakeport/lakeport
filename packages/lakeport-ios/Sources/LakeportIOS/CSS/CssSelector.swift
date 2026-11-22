import Foundation

/// Native selector queries preserve unavailable semantic context under all boolean operators.
public enum CssSelector {
    public typealias Truth = CssSupports.Truth
    public static func asciiLower(_ s: String) -> String {
        String(decoding:s.utf8.map { $0>=65 && $0<=90 ? $0+32 : $0 },as:UTF8.self)
    }
    private static func truth(_ value: Bool) -> Truth { value ? .yes : .no }
    private static func ws(_ c: UInt8) -> Bool { c==32 || c==9 || c==10 || c==13 || c==12 }
    private static func equal(_ a:String,_ b:String)->Bool { a.utf8.elementsEqual(b.utf8) }
    public static func attributeValue(_ attr:LpCssStylesheet.AttrMatcher,_ raw:String)->Bool {
        if attr.op==0 { return true }
        let value=Array((attr.flags==1 ? asciiLower(raw) : raw).utf8)
        let needle=Array((attr.flags==1 ? asciiLower(attr.value ?? "") : attr.value ?? "").utf8)
        switch attr.op {
        case 1:return value==needle
        case 2:
            if needle.isEmpty || needle.contains(where:ws) { return false }
            return value.split(whereSeparator:ws).contains{Array($0)==needle}
        case 3:return value==needle || value.starts(with:needle+[45])
        case 4:return !needle.isEmpty && value.starts(with:needle)
        case 5:return !needle.isEmpty && value.suffix(needle.count).elementsEqual(needle)
        case 6:
            if needle.isEmpty || needle.count>value.count { return false }
            return (0...(value.count-needle.count)).contains{value[$0...].starts(with:needle)}
        default:return false
        }
    }
    public static func validMetadata(_ chain:[LpCssStylesheet.Compound])->Bool { var budget=0;return valid(chain,&budget,0,false) }
    private static func valid(_ chain:[LpCssStylesheet.Compound],_ budget:inout Int,_ depth:Int,_ inHas:Bool)->Bool {
        if chain.isEmpty || chain.count>255 { return false }
        for c in chain {
            budget += 1;if budget>4096 || c.functionalPseudos.count>32 || (!c.functionalPseudos.isEmpty && depth>=16) { return false }
            for f in c.functionalPseudos {
                switch f {
                case .has(let branches):
                    if inHas || branches.isEmpty || branches.count>64 { return false }
                    for branch in branches { if branch.chain.contains(where:{$0.pseudoFlags&0x70 != 0}) || !valid(branch.chain,&budget,depth+1,true) { return false } }
                case .isAny(let branches),.whereAny(let branches),.not(let branches):
                    if branches.count>64 { return false };if case .not=f,branches.isEmpty { return false }
                    for branch in branches { if branch.contains(where:{$0.pseudoFlags&0x70 != 0}) || !valid(branch,&budget,depth+1,inHas) { return false } }
                }
            }
        }
        return true
    }
    public static func boundedText(_ s:String)->Bool {
        var depth=0,bracket=0,quote:UInt8=0,escape=false
        for c in s.utf8 {
            if escape { escape=false;continue };if c==92 { escape=true;continue };if quote != 0 { if c==quote { quote=0 };continue };if c==39 || c==34 { quote=c;continue }
            if c==91 { bracket += 1 };if c==93 { bracket -= 1 }
            if bracket==0 { if c==40 { depth += 1;if depth>16 { return false } };if c==41 { depth -= 1 } }
        }
        return true
    }
    private final class Context {
        var unavailable:Set<String>=[];var remaining=65536
        func unknown(_ reason:String)->Truth { unavailable.insert(reason);return .unknown }
        func tick()->Bool { remaining -= 1;return remaining>=0 }
    }
    private static func branch(_ ctx:Context,_ body:(Context)->Truth)->Truth {
        let child=Context(),result=body(child);ctx.unavailable.formUnion(child.unavailable);return result
    }
    private static func element(_ n:StyledNode)->Bool { n.tagKind() != TagKind.RAW_TEXT && n.tagKind() != TagKind.DOCUMENT && n.pseudoState()&PseudoBits.ELEMENT_MASK==0 }
    private static func children(_ n:StyledNode)->[StyledNode] { n.styleChildren().filter(element) }
    private static func siblings(_ n:StyledNode)->[StyledNode] { n.styleParent().map(children) ?? [n] }
    private static func membership(_ n:StyledNode)->Bool { element(n) && siblings(n).contains{$0 === n} }
    private static func attribute(_ a:LpCssStylesheet.AttrMatcher,_ n:StyledNode,_ ctx:Context)->Truth {
        let name=asciiLower(a.name),value:String?
        if a.namespace==0 { value=n.dataAttr(name) }
        else {
            switch n.standardAttribute(name) {
            case .unknown:return ctx.unknown("standard attribute: "+name)
            case .absent:return .no
            case .present(let v):value=v
            }
        }
        guard let value else { return .no };return truth(attributeValue(a,value))
    }
    private static func structural(_ t:LpCssStylesheet.StructuralTest,_ n:StyledNode,_ ctx:Context)->Truth {
        if !element(n) || !membership(n) { return ctx.unknown("structural sibling context") }
        let sibs=siblings(n).filter{t.kind<4 || $0.tagKind()==n.tagKind()}
        guard let index=sibs.firstIndex(where:{$0 === n}) else { return ctx.unknown("structural sibling context") }
        let total=Int64(sibs.count),position=(t.kind==2 || t.kind==5) ? total-Int64(index) : Int64(index)+1
        let diff=position-Int64(t.b),a=Int64(t.a)
        let matches=(t.kind==3 || t.kind==6) ? total==1 : a==0 ? diff==0 : diff%a==0 && diff/a>=0
        return truth(t.negated ? !matches : matches)
    }
    public static func evaluate(_ rule:LpCssStylesheet.Rule,_ node:StyledNode,unavailable:inout Set<String>)->Truth {
        let ctx=Context(),result=chain(rule.chain,node,ctx);unavailable.formUnion(ctx.unavailable);return result
    }
    public static func evaluateCompound(_ c:LpCssStylesheet.Compound,_ node:StyledNode)->Truth { compound(c,node,Context()) }
    private static func compound(_ c:LpCssStylesheet.Compound,_ target:StyledNode,_ ctx:Context)->Truth {
        if !ctx.tick() { return ctx.unknown("selector traversal budget") }
        if target.tagKind()==TagKind.RAW_TEXT { return .no }
        let pseudo=target.pseudoState()&PseudoBits.ELEMENT_MASK
        if c.pseudoFlags&PseudoBits.ELEMENT_MASK != pseudo { return .no }
        let n=target.selectorOrigin()
        if pseudo != 0 && n === target { return ctx.unknown("originating element context") }
        var result:Truth = .yes
        if c.tagMatch==TagKind.MATCH_ROOT { result=truth(n.tagKind()==TagKind.DOCUMENT) }
        else if c.tagMatch != TagKind.MATCH_ANY { result=truth(c.tagMatch==n.tagKind()) }
        let required=c.pseudoFlags&PseudoBits.CLASS_MASK
        result=result.and(truth(n.pseudoState()&required==required))
        for name in c.classes { result=result.and(truth(n.hasClass(name))) }
        for a in c.attrs { result=result.and(attribute(a,n,ctx)) }
        for test in c.structuralTests { result=result.and(structural(test,n,ctx)) }
        for fn in c.functionalPseudos {
            var branches:Truth = .no,negated=false
            switch fn {
            case .isAny(let list),.whereAny(let list),.not(let list):
                if case .not=fn { negated=true }
                for branch in list { branches=branches.or(Self.branch(ctx){chain(branch,n,$0)}) }
            case .has(let list):
                if !element(n) { branches=ctx.unknown("relational element context") }
                else { for rel in list {
                    let comps=Array(rel.chain.reversed()),combs=[rel.leadingCombinator]+rel.chain.dropFirst().reversed().map(\.combinatorToRight)
                    branches=branches.or(Self.branch(ctx){relative(comps,combs,0,n,$0,0)})
                } }
            }
            result=result.and(negated ? branches.not : branches)
        }
        return result
    }
    private static func chain(_ chain:[LpCssStylesheet.Compound],_ n:StyledNode,_ ctx:Context)->Truth {
        guard let first=chain.first else { return .no }
        let head=compound(first,n,ctx),origin=n.selectorOrigin()
        if n.pseudoState()&PseudoBits.ELEMENT_MASK != 0 && origin === n { return head.and(ctx.unknown("originating element context")) }
        return head.and(from(chain,1,origin,ctx))
    }
    private static func from(_ chain:[LpCssStylesheet.Compound],_ step:Int,_ n:StyledNode,_ ctx:Context)->Truth {
        if step==chain.count { return .yes };if !ctx.tick() { return ctx.unknown("selector traversal budget") }
        let c=chain[step];var result:Truth = .no
        if c.combinatorToRight==2 {
            guard let p=n.styleParent() else { return .no };return compound(c,p,ctx).and(from(chain,step+1,p,ctx))
        }
        if c.combinatorToRight==3 || c.combinatorToRight==4 {
            if !membership(n) { return ctx.unknown("sibling membership context") }
            let sibs=siblings(n),index=sibs.firstIndex{$0 === n}!
            for i in (0..<index).reversed() { let k=sibs[i];result=result.or(compound(c,k,ctx).and(from(chain,step+1,k,ctx)));if c.combinatorToRight==3 { break } }
            return result
        }
        var parent=n.styleParent(),seen:Set<ObjectIdentifier>=[]
        while let p=parent {
            if !seen.insert(ObjectIdentifier(p)).inserted { return result.or(ctx.unknown("cyclic ancestor context")) }
            result=result.or(compound(c,p,ctx).and(from(chain,step+1,p,ctx)));parent=p.styleParent()
        }
        return result
    }
    private static func relative(_ comps:[LpCssStylesheet.Compound],_ combs:[Int],_ step:Int,_ n:StyledNode,_ ctx:Context,_ depth:Int)->Truth {
        if step==comps.count { return .yes };if depth>512 || !ctx.tick() { return ctx.unknown("selector traversal budget") }
        let comb=combs[step];var result:Truth = .no
        if comb==1 || comb==2 {
            for k in children(n) {
                let edge:Truth=k.styleParent() === n ? .yes : ctx.unknown("child parent context")
                let here=compound(comps[step],k,ctx).and(relative(comps,combs,step+1,k,ctx,depth+1))
                result=result.or(edge.and(here))
                if comb==1 { result=result.or(edge.and(relative(comps,combs,step,k,ctx,depth+1))) }
            }
            return result
        }
        if !membership(n) { return ctx.unknown("sibling membership context") }
        let sibs=siblings(n),index=sibs.firstIndex{$0 === n}!
        for i in (index+1)..<sibs.count { let k=sibs[i];result=result.or(compound(comps[step],k,ctx).and(relative(comps,combs,step+1,k,ctx,depth+1)));if comb==3 { break } }
        return result
    }
}
