import Foundation

/// A computed CSS length: `px + pct%` of a layout basis (`em`/`rem`/`vw`/`vh` folded into `px`),
/// optionally a deferred algebraic `CssMathExpr` (`calc`/`min`/`max`/`clamp` over percentage/dynamic terms),
/// or a sizing keyword.
public struct CssLength: Equatable, Hashable, Sendable, CustomStringConvertible {
    public static let AUTO: Int = 0
    public static let NONE: Int = 1
    public static let VALUE: Int = 2
    public static let MIN_CONTENT: Int = 3
    public static let MAX_CONTENT: Int = 4
    public static let FIT_CONTENT: Int = 5
    public static let CONTENT: Int = 6

    static let FN_NONE: Int = 0
    static let FN_MIN: Int = 1
    static let FN_MAX: Int = 2
    static let FN_CLAMP: Int = 3

    public let kind: Int
    public let px: Float
    public let pct: Float
    let remPx: Float
    let expr: CssMathExpr?
    let rawExpr: CssMathExpr?

    public static let AUTO_LENGTH = CssLength(kind: AUTO, px: 0, pct: 0, remPx: CssParse.REM_DP, expr: nil, rawExpr: nil)
    public static let NONE_LENGTH = CssLength(kind: NONE, px: 0, pct: 0, remPx: CssParse.REM_DP, expr: nil, rawExpr: nil)
    public static let ZERO = CssLength(kind: VALUE, px: 0, pct: 0, remPx: CssParse.REM_DP, expr: nil, rawExpr: nil)
    public static let MIN_CONTENT_LENGTH = CssLength(kind: MIN_CONTENT, px: 0, pct: 0, remPx: CssParse.REM_DP, expr: nil, rawExpr: nil)
    public static let MAX_CONTENT_LENGTH = CssLength(kind: MAX_CONTENT, px: 0, pct: 0, remPx: CssParse.REM_DP, expr: nil, rawExpr: nil)
    public static let FIT_CONTENT_LENGTH = CssLength(kind: FIT_CONTENT, px: 0, pct: 0, remPx: CssParse.REM_DP, expr: nil, rawExpr: nil)
    public static let CONTENT_LENGTH = CssLength(kind: CONTENT, px: 0, pct: 0, remPx: CssParse.REM_DP, expr: nil, rawExpr: nil)

    init(kind: Int, px: Float, pct: Float, remPx: Float = CssParse.REM_DP, expr: CssMathExpr?, rawExpr: CssMathExpr?) {
        self.kind = kind
        // Normalize -0.0 to +0.0 so Equatable and Hashable are canonical.
        self.px = px == 0 ? 0 : px
        self.pct = pct == 0 ? 0 : pct
        self.remPx = remPx == 0 ? 0 : remPx
        self.expr = expr
        self.rawExpr = rawExpr
    }

    public static func == (lhs: CssLength, rhs: CssLength) -> Bool {
        lhs.kind == rhs.kind
            && lhs.px == rhs.px
            && lhs.pct == rhs.pct
            && lhs.expr == rhs.expr
            && (lhs.rawExpr == nil && rhs.rawExpr == nil || lhs.remPx == rhs.remPx)
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(kind)
        hasher.combine(px)
        hasher.combine(pct)
        hasher.combine(expr)
    }

    public static func px(_ px: Float) -> CssLength {
        px == 0 ? ZERO : CssLength(kind: VALUE, px: px, pct: 0, expr: nil, rawExpr: nil)
    }

    public static func percent(_ pct: Float) -> CssLength {
        CssLength(kind: VALUE, px: 0, pct: pct, expr: nil, rawExpr: nil)
    }

    public static func linear(_ px: Float, _ pct: Float) -> CssLength {
        (px == 0 && pct == 0) ? ZERO : CssLength(kind: VALUE, px: px, pct: pct, expr: nil, rawExpr: nil)
    }

    static func fromMath(raw: CssMathExpr, context: CssParse.UnitContext, clampNonNegative: Bool = false) -> CssLength {
        let folded = raw.folded(with: context)
        let keepRaw: CssMathExpr? = raw.hasContextUnits ? raw : nil
        if let lin = folded.linearComponents {
            let finalPx = (clampNonNegative && lin.pct == 0 && lin.px < 0) ? Float(0) : lin.px
            if finalPx == 0 && lin.pct == 0 && keepRaw == nil {
                return ZERO
            }
            return CssLength(kind: VALUE, px: finalPx, pct: lin.pct, remPx: context.rem, expr: nil, rawExpr: keepRaw)
        }
        return CssLength(kind: VALUE, px: 0, pct: 0, remPx: context.rem, expr: folded, rawExpr: keepRaw ?? folded)
    }

    public var isAuto: Bool { kind == CssLength.AUTO }
    public var isNone: Bool { kind == CssLength.NONE }
    public var isValue: Bool { kind == CssLength.VALUE }

    public var dependsOnBasis: Bool {
        if kind != CssLength.VALUE { return false }
        if let expr = expr { return expr.dependsOnPercent }
        return pct != 0
    }

    public var isAbsolute: Bool {
        kind == CssLength.VALUE && !dependsOnBasis
    }

    /// Resolved px/pt for a `VALUE`; `Float.nan` for keywords or when a percentage meets an indefinite (`NaN`) basis.
    public func resolve(_ basis: Float) -> Float {
        if kind != CssLength.VALUE { return .nan }
        if let expr = expr {
            let v = expr.evaluate(percentBasisPx: Double(basis), remPx: Double(remPx))
            return v.isNaN ? .nan : Float(v)
        }
        if pct == 0 { return px }
        if basis.isNaN { return .nan }
        return px + pct * basis / 100.0
    }

    /// Resolves against explicit runtime `(percentBasisPx, emPx, viewportWidth, viewportHeight)` context.
    public func resolve(
        percentBasisPx: Float,
        emPx: Float,
        viewportWidth: Float,
        viewportHeight: Float
    ) -> Float {
        if kind != CssLength.VALUE { return .nan }
        if let raw = rawExpr {
            let v = raw.evaluate(
                percentBasisPx: Double(percentBasisPx),
                emPx: Double(emPx),
                viewportWidth: Double(viewportWidth),
                viewportHeight: Double(viewportHeight),
                remPx: Double(remPx)
            )
            return v.isNaN ? .nan : Float(v)
        }
        return resolve(percentBasisPx)
    }

    public func resolve(_ percentBasisPx: Float, _ emPx: Float, _ viewportWidth: Float, _ viewportHeight: Float) -> Float {
        resolve(percentBasisPx: percentBasisPx, emPx: emPx, viewportWidth: viewportWidth, viewportHeight: viewportHeight)
    }

    /// Freezes `em` in `rawExpr` when inheriting a length into a child with a different `font-size`.
    public func bindInheritedEm(_ parentEmPx: Float) -> CssLength {
        guard let raw = rawExpr else { return self }
        return CssLength(kind: kind, px: px, pct: pct, remPx: remPx, expr: expr, rawExpr: raw.freezingEm(Double(parentEmPx)))
    }

    /// Resolve treating an indefinite percentage basis as 0.
    public func resolveOrZero(_ basis: Float) -> Float {
        let v = resolve(basis.isNaN ? 0 : basis)
        return v.isNaN ? 0 : v
    }

    public func resolveOrZero(_ percentBasisPx: Float, _ emPx: Float) -> Float {
        resolveOrZero(percentBasisPx)
    }

    public func resolveOrZero(
        _ percentBasisPx: Float,
        _ emPx: Float,
        _ viewportWidth: Float,
        _ viewportHeight: Float
    ) -> Float {
        let v = resolve(
            percentBasisPx: percentBasisPx.isNaN ? 0 : percentBasisPx,
            emPx: emPx,
            viewportWidth: viewportWidth,
            viewportHeight: viewportHeight
        )
        return v.isNaN ? 0 : v
    }

    public static func parse(_ raw: String, context: CssParse.UnitContext = .NEUTRAL, allowPercent: Bool = true, allowNegative: Bool = true) -> CssLength? {
        CssParse.length(raw, context, allowPercent: allowPercent, allowNegative: allowNegative)
    }

    public static func parse(
        _ raw: String,
        vars: (String) -> String?,
        context: CssParse.UnitContext = .NEUTRAL,
        allowPercent: Bool = true,
        allowNegative: Bool = true
    ) -> CssLength? {
        guard let sub = ValueParser.substitute(raw, lookup: vars) else { return nil }
        return CssParse.length(sub, context, allowPercent: allowPercent, allowNegative: allowNegative)
    }

    public var description: String {
        switch kind {
        case CssLength.AUTO: return "auto"
        case CssLength.NONE: return "none"
        case CssLength.MIN_CONTENT: return "min-content"
        case CssLength.MAX_CONTENT: return "max-content"
        case CssLength.FIT_CONTENT: return "fit-content"
        case CssLength.CONTENT: return "content"
        default: break
        }
        if let expr = expr {
            return expr.description
        }
        if pct == 0 { return "\(CssLength.trim(px))px" }
        if px == 0 { return "\(CssLength.trim(pct))%" }
        return "calc(\(CssLength.trim(px))px + \(CssLength.trim(pct))%)"
    }

    static func trim(_ f: Float) -> String {
        if f.isFinite && f == f.rounded(.toNearestOrEven) && abs(f) < Float(Int64.max) {
            return String(Int64(f))
        }
        return String(f)
    }
}
