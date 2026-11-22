import Foundation

/// Algebraic CSS math expression AST supporting `calc()`, `min()`, `max()`, `clamp()`,
/// arbitrary nesting, parentheses, unary `+`/`-`, and binary `+`, `-`, `*`, `/`.
public indirect enum CssMathExpr: Equatable, Hashable, Sendable, CustomStringConvertible {
    case dim(px: Double, rem: Double, em: Double, pct: Double, vw: Double, vh: Double)
    case add(CssMathExpr, CssMathExpr)
    case sub(CssMathExpr, CssMathExpr)
    case scale(CssMathExpr, Double)
    case min([CssMathExpr])
    case max([CssMathExpr])
    case clamp(CssMathExpr, CssMathExpr, CssMathExpr)

    @inline(__always)
    private static func canon(_ v: Double) -> Double {
        v == 0 ? 0 : v
    }

    public static func linear(px: Double, pct: Double) -> CssMathExpr {
        .dim(px: canon(px), rem: 0, em: 0, pct: canon(pct), vw: 0, vh: 0)
    }

    public var dependsOnPercent: Bool {
        switch self {
        case let .dim(_, _, _, pct, _, _):
            return pct != 0
        case let .add(a, b), let .sub(a, b):
            return a.dependsOnPercent || b.dependsOnPercent
        case let .scale(a, k):
            return k != 0 && a.dependsOnPercent
        case let .min(xs), let .max(xs):
            return xs.contains(where: \.dependsOnPercent)
        case let .clamp(lo, val, hi):
            return lo.dependsOnPercent || val.dependsOnPercent || hi.dependsOnPercent
        }
    }

    public var hasContextUnits: Bool {
        switch self {
        case let .dim(_, rem, em, pct, vw, vh):
            return rem != 0 || em != 0 || pct != 0 || vw != 0 || vh != 0
        case let .add(a, b), let .sub(a, b):
            return a.hasContextUnits || b.hasContextUnits
        case let .scale(a, k):
            return k != 0 && a.hasContextUnits
        case let .min(xs), let .max(xs):
            return xs.contains(where: \.hasContextUnits)
        case let .clamp(lo, val, hi):
            return lo.hasContextUnits || val.hasContextUnits || hi.hasContextUnits
        }
    }

    /// Evaluates the expression in CSS px given runtime basis/font/viewport metrics.
    /// Returns `Double.nan` if a percentage term encounters an indefinite (`NaN`) `percentBasisPx`.
    public func evaluate(
        percentBasisPx: Double,
        emPx: Double = 16.0,
        viewportWidth: Double = 0.0,
        viewportHeight: Double = 0.0,
        remPx: Double = 16.0
    ) -> Double {
        switch self {
        case let .dim(px, rem, em, pct, vw, vh):
            if pct != 0 && percentBasisPx.isNaN {
                return .nan
            }
            var out = px + rem * remPx + em * emPx
            if pct != 0 {
                out += pct * percentBasisPx / 100.0
            }
            if vw != 0 {
                out += vw * viewportWidth / 100.0
            }
            if vh != 0 {
                out += vh * viewportHeight / 100.0
            }
            return out

        case let .add(a, b):
            let va = a.evaluate(percentBasisPx: percentBasisPx, emPx: emPx, viewportWidth: viewportWidth, viewportHeight: viewportHeight, remPx: remPx)
            let vb = b.evaluate(percentBasisPx: percentBasisPx, emPx: emPx, viewportWidth: viewportWidth, viewportHeight: viewportHeight, remPx: remPx)
            return (va.isNaN || vb.isNaN) ? .nan : (va + vb)

        case let .sub(a, b):
            let va = a.evaluate(percentBasisPx: percentBasisPx, emPx: emPx, viewportWidth: viewportWidth, viewportHeight: viewportHeight, remPx: remPx)
            let vb = b.evaluate(percentBasisPx: percentBasisPx, emPx: emPx, viewportWidth: viewportWidth, viewportHeight: viewportHeight, remPx: remPx)
            return (va.isNaN || vb.isNaN) ? .nan : (va - vb)

        case let .scale(a, k):
            let va = a.evaluate(percentBasisPx: percentBasisPx, emPx: emPx, viewportWidth: viewportWidth, viewportHeight: viewportHeight, remPx: remPx)
            return va.isNaN ? .nan : (va * k)

        case let .min(xs):
            guard let first = xs.first else { return .nan }
            var best = first.evaluate(percentBasisPx: percentBasisPx, emPx: emPx, viewportWidth: viewportWidth, viewportHeight: viewportHeight, remPx: remPx)
            if best.isNaN { return .nan }
            for x in xs.dropFirst() {
                let vx = x.evaluate(percentBasisPx: percentBasisPx, emPx: emPx, viewportWidth: viewportWidth, viewportHeight: viewportHeight, remPx: remPx)
                if vx.isNaN { return .nan }
                best = Swift.min(best, vx)
            }
            return best

        case let .max(xs):
            guard let first = xs.first else { return .nan }
            var best = first.evaluate(percentBasisPx: percentBasisPx, emPx: emPx, viewportWidth: viewportWidth, viewportHeight: viewportHeight, remPx: remPx)
            if best.isNaN { return .nan }
            for x in xs.dropFirst() {
                let vx = x.evaluate(percentBasisPx: percentBasisPx, emPx: emPx, viewportWidth: viewportWidth, viewportHeight: viewportHeight, remPx: remPx)
                if vx.isNaN { return .nan }
                best = Swift.max(best, vx)
            }
            return best

        case let .clamp(lo, val, hi):
            let vlo = lo.evaluate(percentBasisPx: percentBasisPx, emPx: emPx, viewportWidth: viewportWidth, viewportHeight: viewportHeight, remPx: remPx)
            let vval = val.evaluate(percentBasisPx: percentBasisPx, emPx: emPx, viewportWidth: viewportWidth, viewportHeight: viewportHeight, remPx: remPx)
            let vhi = hi.evaluate(percentBasisPx: percentBasisPx, emPx: emPx, viewportWidth: viewportWidth, viewportHeight: viewportHeight, remPx: remPx)
            if vlo.isNaN || vval.isNaN || vhi.isNaN { return .nan }
            return Swift.max(vlo, Swift.min(vval, vhi))
        }
    }

    /// Freezes `em` terms at `emPx` (used when inheriting lengths across a font-size change).
    public func freezingEm(_ emPx: Double) -> CssMathExpr {
        switch self {
        case let .dim(px, rem, em, pct, vw, vh):
            if em == 0 { return self }
            return .dim(px: Self.canon(px + em * emPx), rem: rem, em: 0, pct: pct, vw: vw, vh: vh)
        case let .add(a, b):
            return .add(a.freezingEm(emPx), b.freezingEm(emPx))
        case let .sub(a, b):
            return .sub(a.freezingEm(emPx), b.freezingEm(emPx))
        case let .scale(a, k):
            return .scale(a.freezingEm(emPx), k)
        case let .min(xs):
            return .min(xs.map { $0.freezingEm(emPx) })
        case let .max(xs):
            return .max(xs.map { $0.freezingEm(emPx) })
        case let .clamp(lo, val, hi):
            return .clamp(lo.freezingEm(emPx), val.freezingEm(emPx), hi.freezingEm(emPx))
        }
    }

    /// Folds `rem`, `em`, `vw`, `vh` using `ctx` and simplifies linear subtrees into `(px, pct)`.
    public func folded(with ctx: CssParse.UnitContext) -> CssMathExpr {
        switch self {
        case let .dim(px, rem, em, pct, vw, vh):
            let foldedPx = px
                + rem * Double(ctx.rem)
                + em * Double(ctx.em)
                + vw * Double(ctx.vw)
                + vh * Double(ctx.vh)
            return .linear(px: foldedPx, pct: pct)

        case let .add(a, b):
            let fa = a.folded(with: ctx)
            let fb = b.folded(with: ctx)
            if case let .dim(pxA, 0, 0, pctA, 0, 0) = fa,
               case let .dim(pxB, 0, 0, pctB, 0, 0) = fb {
                return .linear(px: pxA + pxB, pct: pctA + pctB)
            }
            return .add(fa, fb)

        case let .sub(a, b):
            let fa = a.folded(with: ctx)
            let fb = b.folded(with: ctx)
            if case let .dim(pxA, 0, 0, pctA, 0, 0) = fa,
               case let .dim(pxB, 0, 0, pctB, 0, 0) = fb {
                return .linear(px: pxA - pxB, pct: pctA - pctB)
            }
            return .sub(fa, fb)

        case let .scale(a, k):
            if k == 0 { return .linear(px: 0, pct: 0) }
            let fa = a.folded(with: ctx)
            if k == 1 { return fa }
            if case let .dim(pxA, 0, 0, pctA, 0, 0) = fa {
                return .linear(px: pxA * k, pct: pctA * k)
            }
            if case let .scale(inner, k2) = fa {
                return .scale(inner, Self.canon(k * k2))
            }
            return .scale(fa, Self.canon(k))

        case let .min(xs):
            let fxs = xs.map { $0.folded(with: ctx) }
            if !fxs.contains(where: \.dependsOnPercent) {
                let v = CssMathExpr.min(fxs).evaluate(percentBasisPx: 0)
                return .linear(px: v, pct: 0)
            }
            return .min(fxs)

        case let .max(xs):
            let fxs = xs.map { $0.folded(with: ctx) }
            if !fxs.contains(where: \.dependsOnPercent) {
                let v = CssMathExpr.max(fxs).evaluate(percentBasisPx: 0)
                return .linear(px: v, pct: 0)
            }
            return .max(fxs)

        case let .clamp(lo, val, hi):
            let flo = lo.folded(with: ctx)
            let fval = val.folded(with: ctx)
            let fhi = hi.folded(with: ctx)
            if !flo.dependsOnPercent && !fval.dependsOnPercent && !fhi.dependsOnPercent {
                let v = CssMathExpr.clamp(flo, fval, fhi).evaluate(percentBasisPx: 0)
                return .linear(px: v, pct: 0)
            }
            return .clamp(flo, fval, fhi)
        }
    }

    public var linearComponents: (px: Float, pct: Float)? {
        if case let .dim(px, 0, 0, pct, 0, 0) = self {
            return (Float(px), Float(pct))
        }
        return nil
    }

    public var description: String {
        switch self {
        case let .dim(px, rem, em, pct, vw, vh):
            if rem == 0 && em == 0 && vw == 0 && vh == 0 {
                if pct == 0 { return "\(CssLength.trim(Float(px)))px" }
                if px == 0 { return "\(CssLength.trim(Float(pct)))%" }
                return "calc(\(CssLength.trim(Float(px)))px + \(CssLength.trim(Float(pct)))%)"
            }
            var parts: [String] = []
            if px != 0 { parts.append("\(CssLength.trim(Float(px)))px") }
            if rem != 0 { parts.append("\(CssLength.trim(Float(rem)))rem") }
            if em != 0 { parts.append("\(CssLength.trim(Float(em)))em") }
            if pct != 0 { parts.append("\(CssLength.trim(Float(pct)))%") }
            if vw != 0 { parts.append("\(CssLength.trim(Float(vw)))vw") }
            if vh != 0 { parts.append("\(CssLength.trim(Float(vh)))vh") }
            return parts.isEmpty ? "0px" : (parts.count == 1 ? parts[0] : "calc(\(parts.joined(separator: " + ")))")
        case let .add(a, b):
            return "calc(\(a.description) + \(b.description))"
        case let .sub(a, b):
            return "calc(\(a.description) - \(b.description))"
        case let .scale(a, k):
            return "calc(\(a.description) * \(CssLength.trim(Float(k))))"
        case let .min(xs):
            return "min(\(xs.map(\.description).joined(separator: ", ")))"
        case let .max(xs):
            return "max(\(xs.map(\.description).joined(separator: ", ")))"
        case let .clamp(lo, val, hi):
            return "clamp(\(lo.description), \(val.description), \(hi.description))"
        }
    }
}

/// Recursive-descent CSS math evaluator (`calc`, `min`, `max`, `clamp`, nested functions, parens, `+`/`-`/`*`/`/`).
public enum CssMathEvaluator {
    public static func isMathFunction(_ fn: String) -> Bool {
        fn == "calc" || fn == "min" || fn == "max" || fn == "clamp"
    }

    public static func parse(_ raw: String, context: CssParse.UnitContext = .NEUTRAL) -> CssMathExpr? {
        parseMathFunction(raw, context: context)
    }

    /// Parses a CSS math function (`calc(...)`, `min(...)`, `max(...)`, `clamp(...)`) into an unfolded `CssMathExpr`.
    public static func parseMathFunction(_ raw: String, context: CssParse.UnitContext = .NEUTRAL) -> CssMathExpr? {
        let trimmed = CssParse.trim(raw)
        guard let fn = CssParse.functionName(trimmed), isMathFunction(fn) else {
            return nil
        }
        var parser = Parser(CssParse.lower(trimmed), context: context)
        guard let node = parser.parseWhole() else { return nil }
        switch node {
        case .number(let n):
            return n == 0 ? .linear(px: 0, pct: 0) : nil
        case .length(let expr):
            return expr
        }
    }

    /// A finite unitless number literal or calc/min/max/clamp result. Dimensions remain distinct even at zero.
    public static func evaluateNumber(_ raw: String) -> Double {
        let s = CssParse.trim(raw)
        let literal = CssParse.number(s)
        if literal.isFinite && abs(literal) <= Double(Float.greatestFiniteMagnitude) { return literal }
        guard let fn = CssParse.functionName(s), isMathFunction(fn) else { return .nan }
        var parser = Parser(CssParse.lower(s), context: .NEUTRAL)
        guard let node = parser.parseWhole(), case .number(let n) = node,
              n.isFinite, abs(n) <= Double(Float.greatestFiniteMagnitude) else { return .nan }
        return n
    }

    /// Evaluates a CSS length/math expression string directly against explicit basis/font/viewport parameters.
    public static func evaluate(
        _ raw: String,
        percentBasisPx: Float,
        emPx: Float = 16.0,
        viewportWidth: Float = 0.0,
        viewportHeight: Float = 0.0,
        remPx: Float = 16.0
    ) -> Float? {
        let ctx = CssParse.UnitContext(em: emPx, rem: remPx, viewportWidth: viewportWidth, viewportHeight: viewportHeight)
        guard let len = CssLength.parse(raw, context: ctx, allowPercent: true, allowNegative: true) else {
            return nil
        }
        return len.resolve(
            percentBasisPx: percentBasisPx,
            emPx: emPx,
            viewportWidth: viewportWidth,
            viewportHeight: viewportHeight
        )
    }

    private enum ValueNode {
        case number(Double)
        case length(CssMathExpr)

        var asLengthCoercingZero: CssMathExpr? {
            switch self {
            case .length(let e): return e
            case .number(let n): return n == 0 ? .linear(px: 0, pct: 0) : nil
            }
        }
    }

    private struct Parser {
        let bytes: [UInt8]
        let ctx: CssParse.UnitContext
        var i: Int = 0

        init(_ lowerStr: String, context: CssParse.UnitContext) {
            self.bytes = Array(lowerStr.utf8)
            self.ctx = context
        }

        mutating func parseWhole() -> ValueNode? {
            let v = primary()
            skip()
            return i == bytes.count ? v : nil
        }

        mutating func skip() {
            while i < bytes.count && CssParse.isASCIIWhitespace(bytes[i]) {
                i += 1
            }
        }

        mutating func eat(_ ch: UInt8) -> Bool {
            skip()
            if i < bytes.count && bytes[i] == ch {
                i += 1
                return true
            }
            return false
        }

        mutating func sum() -> ValueNode? {
            guard var lhs = product() else { return nil }
            while true {
                skip()
                if i >= bytes.count { break }
                let ch = bytes[i]
                if ch != 0x2B && ch != 0x2D { break } // '+' or '-'
                i += 1
                guard let rhs = product(),
                      let combined = Self.combineSum(lhs, rhs, subtract: ch == 0x2D) else {
                    return nil
                }
                lhs = combined
            }
            return lhs
        }

        mutating func product() -> ValueNode? {
            guard var lhs = unary() else { return nil }
            while true {
                skip()
                if i >= bytes.count { break }
                let ch = bytes[i]
                if ch != 0x2A && ch != 0x2F { break } // '*' or '/'
                i += 1
                guard let rhs = unary(),
                      let combined = (ch == 0x2A ? Self.combineMul(lhs, rhs) : Self.combineDiv(lhs, rhs)) else {
                    return nil
                }
                lhs = combined
            }
            return lhs
        }

        mutating func unary() -> ValueNode? {
            skip()
            if i >= bytes.count { return nil }
            let ch = bytes[i]
            if ch == 0x2B { // '+'
                if i + 1 < bytes.count && (CssParse.isASCIIDigit(bytes[i + 1]) || bytes[i + 1] == 0x2E) {
                    return primary()
                }
                i += 1
                return unary()
            }
            if ch == 0x2D { // '-'
                if i + 1 < bytes.count && (CssParse.isASCIIDigit(bytes[i + 1]) || bytes[i + 1] == 0x2E) {
                    return primary()
                }
                i += 1
                guard let inner = unary() else { return nil }
                return Self.combineMul(inner, .number(-1.0))
            }
            return primary()
        }

        mutating func primary() -> ValueNode? {
            skip()
            if i >= bytes.count { return nil }
            let ch = bytes[i]
            if ch == 0x28 { // '('
                i += 1
                guard let inner = sum(), eat(0x29) else { return nil }
                return inner
            }
            if CssParse.isASCIILetter(ch) {
                let start = i
                while i < bytes.count && (CssParse.isASCIILetter(bytes[i]) || bytes[i] == 0x2D) {
                    i += 1
                }
                let name = String(decoding: bytes[start..<i], as: UTF8.self)
                if !eat(0x28) {
                    if name == "pi" { return .number(Double.pi) }
                    if name == "e" { return .number(2.71828182845904523536) }
                    return nil
                }
                if name == "calc" {
                    guard let inner = sum(), eat(0x29) else { return nil }
                    return inner
                }
                if name == "min" || name == "max" || name == "clamp" {
                    var args: [ValueNode] = []
                    repeat {
                        guard let arg = sum() else { return nil }
                        args.append(arg)
                    } while eat(0x2C) // ','
                    guard eat(0x29) else { return nil }
                    return Self.combineMinMaxClamp(name, args: args)
                }
                return nil
            }

            var end = 0
            let n = CssParse.scanNumber(bytes, i, &end)
            if n.isNaN { return nil }
            i = end
            if i < bytes.count && bytes[i] == 0x25 { // '%'
                i += 1
                return .length(.dim(px: 0, rem: 0, em: 0, pct: n, vw: 0, vh: 0))
            }
            let unitStart = i
            while i < bytes.count && CssParse.isASCIILetter(bytes[i]) {
                i += 1
            }
            let unit = String(decoding: bytes[unitStart..<i], as: UTF8.self)
            if unit.isEmpty {
                return .number(n)
            }
            guard let dim = Self.unitDimension(n, unit: unit, ctx: ctx) else {
                return nil
            }
            return .length(dim)
        }

        static func unitDimension(_ n: Double, unit: String, ctx: CssParse.UnitContext) -> CssMathExpr? {
            switch unit {
            case "px":
                return .dim(px: n, rem: 0, em: 0, pct: 0, vw: 0, vh: 0)
            case "rem":
                return .dim(px: 0, rem: n, em: 0, pct: 0, vw: 0, vh: 0)
            case "em":
                return .dim(px: 0, rem: 0, em: n, pct: 0, vw: 0, vh: 0)
            case "vw", "svw", "lvw", "dvw":
                return .dim(px: 0, rem: 0, em: 0, pct: 0, vw: n, vh: 0)
            case "vh", "svh", "lvh", "dvh":
                return .dim(px: 0, rem: 0, em: 0, pct: 0, vw: 0, vh: n)
            default:
                let f = CssParse.unitPx(unit, ctx)
                if f.isNaN { return nil }
                return .dim(px: n * f, rem: 0, em: 0, pct: 0, vw: 0, vh: 0)
            }
        }

        static func combineSum(_ lhs: ValueNode, _ rhs: ValueNode, subtract: Bool) -> ValueNode? {
            switch (lhs, rhs) {
            case let (.number(a), .number(b)):
                return .number(subtract ? (a - b) : (a + b))
            case (.length, _), (_, .length):
                guard let el = lhs.asLengthCoercingZero, let er = rhs.asLengthCoercingZero else {
                    return nil
                }
                if case let .dim(px1, rem1, em1, pct1, vw1, vh1) = el,
                   case let .dim(px2, rem2, em2, pct2, vw2, vh2) = er {
                    let s: Double = subtract ? -1.0 : 1.0
                    return .length(.dim(
                        px: px1 + s * px2,
                        rem: rem1 + s * rem2,
                        em: em1 + s * em2,
                        pct: pct1 + s * pct2,
                        vw: vw1 + s * vw2,
                        vh: vh1 + s * vh2
                    ))
                }
                return .length(subtract ? .sub(el, er) : .add(el, er))
            }
        }

        static func combineMul(_ lhs: ValueNode, _ rhs: ValueNode) -> ValueNode? {
            switch (lhs, rhs) {
            case let (.number(a), .number(b)):
                return .number(a * b)
            case let (.number(k), .length(e)), let (.length(e), .number(k)):
                if case let .dim(px, rem, em, pct, vw, vh) = e {
                    return .length(.dim(px: px * k, rem: rem * k, em: em * k, pct: pct * k, vw: vw * k, vh: vh * k))
                }
                return .length(.scale(e, k))
            case (.length, .length):
                return nil
            }
        }

        static func combineDiv(_ lhs: ValueNode, _ rhs: ValueNode) -> ValueNode? {
            guard case let .number(k) = rhs, k != 0 else { return nil }
            switch lhs {
            case let .number(a):
                return .number(a / k)
            case let .length(e):
                let inv = 1.0 / k
                if case let .dim(px, rem, em, pct, vw, vh) = e {
                    return .length(.dim(px: px * inv, rem: rem * inv, em: em * inv, pct: pct * inv, vw: vw * inv, vh: vh * inv))
                }
                return .length(.scale(e, inv))
            }
        }

        static func combineMinMaxClamp(_ name: String, args: [ValueNode]) -> ValueNode? {
            if args.isEmpty { return nil }
            if name == "clamp" && args.count != 3 { return nil }
            let allNumbers = args.allSatisfy {
                if case .number = $0 { return true }
                return false
            }
            if allNumbers {
                let nums: [Double] = args.map {
                    if case let .number(n) = $0 { return n }
                    return 0
                }
                if name == "clamp" {
                    return .number(Swift.max(nums[0], Swift.min(nums[1], nums[2])))
                }
                var best = nums[0]
                for x in nums.dropFirst() {
                    best = name == "min" ? Swift.min(best, x) : Swift.max(best, x)
                }
                return .number(best)
            }
            var exprs: [CssMathExpr] = []
            exprs.reserveCapacity(args.count)
            for a in args {
                guard let e = a.asLengthCoercingZero else { return nil }
                exprs.append(e)
            }
            if name == "clamp" {
                return .length(.clamp(exprs[0], exprs[1], exprs[2]))
            }
            return .length(name == "min" ? .min(exprs) : .max(exprs))
        }
    }
}
