import Foundation

/// Bounded CSS supports programs. An unverified capability remains unknown under NOT.
public enum CssSupports {
    public enum Truth: Equatable, Sendable {
        case yes, no, unknown
        public var not: Truth { self == .yes ? .no : self == .no ? .yes : .unknown }
        public func and(_ b: Truth) -> Truth { self == .no || b == .no ? .no : self == .yes && b == .yes ? .yes : .unknown }
        public func or(_ b: Truth) -> Truth { self == .yes || b == .yes ? .yes : self == .no && b == .no ? .no : .unknown }
    }
    public struct Instruction: Equatable, Sendable {
        public let opcode: Int
        public let property: String
        public let value: String
        public init(_ opcode: Int, _ property: String = "", _ value: String = "") { self.opcode = opcode; self.property = property; self.value = value }
        public var description: String { opcode == 1 ? "(\(property): \(value))" : property }
    }
    public struct Program: Equatable, Sendable {
        public static let empty = try! Program([])
        public let instructions: [Instruction]
        public init(_ code: [Instruction]) throws {
            guard code.count <= 256 else { throw InvalidProgram() }
            var depth = 0
            for i in code {
                switch i.opcode {
                case 1, 5, 6: guard !i.property.isEmpty else { throw InvalidProgram() }; depth += 1
                case 2: guard depth >= 1 else { throw InvalidProgram() }
                case 3, 4: guard depth >= 2 else { throw InvalidProgram() }; depth -= 1
                default: throw InvalidProgram()
                }
                guard depth <= 64 else { throw InvalidProgram() }
            }
            guard code.isEmpty || depth == 1 else { throw InvalidProgram() }
            instructions = code
        }
        public func evaluate() -> Truth {
            if instructions.isEmpty { return .yes }
            var stack: [Truth] = []
            for i in instructions {
                switch i.opcode {
                case 1: stack.append(declaration(i.property, i.value))
                case 5: stack.append(.unknown)
                case 6: stack.append(.no)
                case 2: stack[stack.count - 1] = stack.last!.not
                case 3, 4:
                    let b = stack.removeLast(), a = stack.removeLast()
                    stack.append(i.opcode == 3 ? a.and(b) : a.or(b))
                default: preconditionFailure("validated supports opcode")
                }
            }
            return stack[0]
        }
        public var unknownQueries: Set<String> {
            Set(instructions.filter { $0.opcode == 5 || ($0.opcode == 1 && declaration($0.property, $0.value) == .unknown) }.map(\.description))
        }
        public func and(_ other: Program) throws -> Program {
            if instructions.isEmpty { return other }
            if other.instructions.isEmpty { return self }
            return try Program(instructions + other.instructions + [Instruction(3)])
        }
    }
    public struct InvalidProgram: Error {}
    private static func oneOf(_ value: String, _ list: String) -> Bool { list.split(separator: " ").contains(Substring(value)) }
    /// Explicit capability catalogue. A dispatch name alone does not prove value/effect support.
    public static func declaration(_ property: String, _ raw: String) -> Truth {
        guard let normalized=stripPriority(raw), validValue(normalized) else { return .no }
        var p = CssParse.lower(CssParse.trim(property))
        let v = CssParse.lower(CssParse.trim(normalized))
        if p.hasPrefix("--") && p.count > 2 { return .yes }
        if v.isEmpty { return .no }
        let physical = CssProperties.physical(p)
        if CssProperties.isIgnored(p) || (physical == nil && !CssProperties.isShorthand(p)) { return .no }
        if let physical { p = physical }
        if v.contains("var(") { return .unknown }
        if p == "color" || p == "background-color" || p == "outline-color" || (p.hasPrefix("border-") && p.hasSuffix("-color")) {
            if oneOf(v, "inherit initial unset revert revert-layer") { return .yes }
            if oneOf(v,"canvas canvastext linktext visitedtext activetext buttonface buttontext buttonborder field fieldtext highlight highlighttext selecteditem selecteditemtext mark marktext graytext accentcolor accentcolortext") { return .unknown }
            let color=CssColor.parse(v,currentColor:0xff000000)
            if color != CssColor.INVALID { return .yes }
            if v.contains("\\") { return .unknown }
            if let fn=CssParse.functionName(v), !oneOf(fn,"rgb rgba hsl hsla hwb lab lch oklab oklch color color-mix") || v.contains("from ") || v.range(of:"\\bnone\\b",options:.regularExpression) != nil || fn == "color" || fn == "color-mix" { return .unknown }
            return .no
        }
        if p == "appearance" { return oneOf(v,"auto none inherit initial unset revert revert-layer") ? .unknown : .no }
        let keywords: String?
        switch p {
        case "display": keywords = "none contents block inline inline-block flex inline-flex grid inline-grid"
        case "position": keywords = "static relative absolute fixed sticky"
        case "box-sizing": keywords = "border-box content-box"
        case "visibility": keywords = "visible hidden"
        case "overflow-x", "overflow-y": keywords = "visible hidden clip scroll auto"
        case "text-align": keywords = "left right center start end"
        case "text-transform": keywords = "none uppercase lowercase capitalize"
        case "font-style": keywords = "normal italic"
        case "flex-direction": keywords = "row row-reverse column column-reverse"
        case "white-space": keywords = "normal nowrap pre pre-wrap pre-line"
        case "flex-wrap": keywords = "nowrap wrap wrap-reverse"
        default: keywords = nil
        }
        if p == "display" && oneOf(v,"table inline-table table-row table-cell table-row-group table-header-group table-footer-group table-column table-column-group table-caption list-item flow-root ruby ruby-base ruby-text ruby-base-container ruby-text-container run-in block-flow flow -webkit-box -webkit-inline-box") { return .unknown }
        if (p == "visibility" && v == "collapse") || (p == "font-style" && v.hasPrefix("oblique")) || (p == "text-align" && v == "justify") { return .unknown }
        if let keywords { return oneOf(v, keywords + " inherit initial unset revert revert-layer") ? .yes : .no }
        if p == "pointer-events" { return oneOf(v,"auto none inherit initial unset revert revert-layer") ? .yes : .no }
        if p == "line-height" {
            if oneOf(v,"normal inherit initial unset revert revert-layer") { return .yes }
            let n=CssMathEvaluator.evaluateNumber(v)
            if n.isFinite { return n>=0 ? .yes : .no }
            return !v.hasPrefix("-") && CssParse.length(v,.NEUTRAL,allowPercent:true,allowNegative:false) != nil ? .yes : .no
        }
        if p == "font-weight" {
            if oneOf(v,"normal bold inherit initial unset revert revert-layer") { return .yes }
            let n=CssParse.number(v); return n.isFinite && n>=1 && n<=1000 ? .yes : .no
        }
        if p == "opacity" || p == "flex-grow" || p == "flex-shrink" {
            if oneOf(v, "inherit initial unset revert revert-layer") { return .yes }
            let n = p == "opacity" && v.hasSuffix("%") ? CssParse.number(String(v.dropLast()))/100 : CssMathEvaluator.evaluateNumber(v)
            return n.isFinite && (p == "opacity" || n >= 0) ? .yes : .no
        }
        if oneOf(p,"width height min-width min-height max-width max-height margin-top margin-right margin-bottom margin-left padding-top padding-right padding-bottom padding-left top right bottom left font-size row-gap column-gap flex-basis letter-spacing word-spacing") {
            if oneOf(v,"inherit initial unset revert revert-layer") { return .yes }
            if v == "auto" && oneOf(p,"width height min-width min-height top right bottom left flex-basis margin-top margin-right margin-bottom margin-left") { return .yes }
            if v == "none" && (p == "max-width" || p == "max-height") { return .yes }
            if v == "normal" && oneOf(p,"letter-spacing word-spacing") { return .yes }
            if v.range(of:"^[+-]?(?:[0-9]+(?:\\.[0-9]*)?|\\.[0-9]+)(?:cqw|cqh|cqi|cqb|cqmin|cqmax|dvh|dvw|svh|svw|lvh|lvw)$",options:.regularExpression) != nil { return .unknown }
            let negativeAllowed=p.hasPrefix("margin-") || oneOf(p,"top right bottom left letter-spacing word-spacing")
            if !negativeAllowed && v.hasPrefix("-") { return .no }
            return CssParse.length(v,.NEUTRAL,allowPercent:true,allowNegative:true) != nil ? .yes : .no
        }
        return .unknown
    }
    private static func stripPriority(_ s: String) -> String? {
        let b=Array(s.utf8);var depth=0,quote:UInt8=0,escape=false
        for (i,c) in b.enumerated() {
            if escape { escape=false;continue };if c==92 { escape=true;continue }
            if quote != 0 { if c==quote { quote=0 };continue };if c==39 || c==34 { quote=c;continue }
            if c==40 || c==91 || c==123 { depth += 1 };if c==41 || c==93 || c==125 { depth -= 1 }
            if c==33 && depth==0 {
                return CssParse.lower(CssParse.trim(String(decoding:b[(i+1)...],as:UTF8.self)))=="important" ? String(decoding:b[..<i],as:UTF8.self) : nil
            }
        }
        return s
    }
    private static func startsNot(_ s: String) -> Bool {
        let b=Array(CssParse.lower(s).utf8)
        return b.count>3 && b[0]==110 && b[1]==111 && b[2]==116 && [UInt8(32),9,10,13,12].contains(b[3])
    }
    private static func validValue(_ s: String) -> Bool {
        let b=Array(s.utf8);var stack:[UInt8]=[],quote:UInt8=0,escape=false
        for (i,c) in b.enumerated() {
            if escape { escape=false;continue };if c==92 { escape=true;continue }
            if quote != 0 { if c==quote { quote=0 } else if c==10 || c==13 || c==12 { return false };continue }
            if c==39 || c==34 { quote=c;continue }
            if c==40 || c==91 || c==123 { stack.append(c) }
            if c==41 || c==93 || c==125 {
                guard let open=stack.popLast(),(c==41 && open==40)||(c==93 && open==91)||(c==125 && open==123) else { return false }
            }
            if stack.isEmpty && c==59 { return false }
            if stack.isEmpty && c==33 && CssParse.lower(CssParse.trim(String(decoding:b[(i+1)...],as:UTF8.self)))=="important" { return false }
        }
        return stack.isEmpty && quote==0 && !escape
    }
    public static func parse(_ raw: String) -> Program? {
        guard raw.utf8.count <= 65536, let code = parseCondition(CssParse.trim(raw), nesting: 0) else { return nil }
        return try? Program(code)
    }
    private static func parseCondition(_ s: String, nesting: Int) -> [Instruction]? {
        if nesting > 64 || s.isEmpty { return nil }
        let b = Array(s.utf8)
        func string(_ a: Int, _ z: Int) -> String { CssParse.trim(String(decoding: b[a..<z], as: UTF8.self)) }
        func ws(_ c: UInt8) -> Bool { c == 32 || c == 9 || c == 10 || c == 13 || c == 12 }
        var parts: [String] = [], ops: [Int] = [], depth = 0, quote: UInt8 = 0, escape = false, start = 0, i = 0
        while i < b.count {
            let c=b[i]
            if escape { escape=false; i += 1; continue }
            if c == 92 { escape=true; i += 1; continue }
            if quote != 0 { if c == quote { quote=0 }; i += 1; continue }
            if c == 39 || c == 34 { quote=c; i += 1; continue }
            if c == 40 { depth += 1 }; if c == 41 { depth -= 1; if depth < 0 { return nil } }
            if depth == 0 && (ws(c) || c==41) {
                var k=c==41 ? i+1 : i; while k < b.count && ws(b[k]) { k += 1 }
                var end=k; while end < b.count && ((b[end]>=65 && b[end]<=90) || (b[end]>=97 && b[end]<=122)) { end += 1 }
                let word=CssParse.lower(string(k,end))
                if (word == "and" || word == "or") && end < b.count && ws(b[end]) {
                    parts.append(string(start,c==41 ? i+1 : i)); ops.append(word == "and" ? 3 : 4); start=end; i=end-1
                }
            }
            i += 1
        }
        if depth != 0 || quote != 0 || escape { return nil }
        if !ops.isEmpty {
            parts.append(string(start,b.count)); var out: [Instruction] = []
            for (i,part) in parts.enumerated() {
                if i > 0 && ops[i-1] != ops[0] { return nil }
                if startsNot(part) { return nil }
                guard let child=parseCondition(part,nesting:nesting+1) else { return nil }
                out += child; if i > 0 { out.append(Instruction(ops[0])) }
            }
            return out
        }
        let lower=CssParse.lower(s)
        if lower.hasPrefix("not") && b.count>3 && ws(b[3]) {
            let rest=string(3,b.count)
            if startsNot(rest) { return nil }
            guard var child=parseCondition(rest,nesting:nesting+1) else { return nil }
            child.append(Instruction(2)); return child
        }
        if b.first == 40 && b.last == 41 {
            var d=0, colon: Int?; quote=0; escape=false
            for (i,c) in b.enumerated() {
                if escape { escape=false; continue }; if c == 92 { escape=true; continue }
                if quote != 0 { if c == quote { quote=0 }; continue }
                if c == 39 || c == 34 { quote=c; continue }
                if c == 40 { d += 1 }; if c == 41 { d -= 1; if d == 0 && i != b.count-1 { return nil } }
                if c == 58 && d == 1 && colon == nil { colon=i }
            }
            if let colon {
                let prop=string(1,colon), value=string(colon+1,b.count-1)
                guard prop.range(of:"^(?:--[a-zA-Z0-9_-]+|-?[a-zA-Z][a-zA-Z0-9_-]*)$",options:.regularExpression) != nil else { return nil }
                return [Instruction(1,prop,value)]
            }
            let inner=string(1,b.count-1)
            if inner.hasPrefix("(") || startsNot(inner) || inner.range(of:"^[a-zA-Z_-][a-zA-Z0-9_-]*\\(",options:.regularExpression) != nil { return parseCondition(inner,nesting:nesting+1) }
            if inner.isEmpty { return nil }
            return [Instruction(6,s)]
        }
        if let open=b.firstIndex(of:40), open>0, b.last==41 {
            var d=0,q:UInt8=0,escaped=false
            for k in open..<b.count {
                let c=b[k];if escaped { escaped=false;continue };if c==92 { escaped=true;continue }
                if q != 0 { if c==q { q=0 };continue };if c==39 || c==34 { q=c;continue }
                if c==40 { d += 1 };if c==41 { d -= 1;if d==0 && k != b.count-1 { return nil } }
            }
            let fn=CssParse.lower(string(0,open))
            guard fn.range(of:"^[a-zA-Z_-][a-zA-Z0-9_-]*$",options:.regularExpression) != nil else { return nil }
            return [Instruction(oneOf(fn,"selector font-tech font-format") ? 5 : 6,s)]
        }
        return nil
    }

}
