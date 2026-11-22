import Foundation

/// Pure 2D CSS `transform` list (`translate`, `translateX`, `translateY`, `translate3d`,
/// `scale`, `scaleX`, `scaleY`, `scale3d`, `rotate`, `rotateZ`).
public struct CssTransform: Equatable, Hashable, Sendable {
    public static let OP_TRANSLATE: Int = 1
    public static let OP_SCALE: Int = 2
    public static let OP_ROTATE: Int = 3

    public struct Op: Equatable, Hashable, Sendable {
        public let kind: Int
        public let tx: CssLength
        public let ty: CssLength
        public let sx: Float
        public let sy: Float
        public let deg: Float

        private init(kind: Int, tx: CssLength, ty: CssLength, sx: Float, sy: Float, deg: Float) {
            self.kind = kind
            self.tx = tx
            self.ty = ty
            self.sx = sx == 0 ? 0 : sx
            self.sy = sy == 0 ? 0 : sy
            self.deg = deg == 0 ? 0 : deg
        }

        public static func translate(_ x: CssLength, _ y: CssLength) -> Op {
            Op(kind: CssTransform.OP_TRANSLATE, tx: x, ty: y, sx: 1.0, sy: 1.0, deg: 0.0)
        }

        public static func scale(_ sx: Float, _ sy: Float) -> Op {
            Op(kind: CssTransform.OP_SCALE, tx: .ZERO, ty: .ZERO, sx: sx, sy: sy, deg: 0.0)
        }

        public static func rotate(_ deg: Float) -> Op {
            Op(kind: CssTransform.OP_ROTATE, tx: .ZERO, ty: .ZERO, sx: 1.0, sy: 1.0, deg: deg)
        }
    }

    public static let NONE = CssTransform(ops: [])

    public let ops: [Op]

    public init(ops: [Op] = []) {
        self.ops = ops
    }

    /// Individual 2D property; non-Z axes and three-component values remain unsupported.
    public static func parseIndividual(_ property: String, _ raw: String, _ ctx: CssParse.UnitContext = .NEUTRAL) -> CssTransform? {
        if CssParse.lower(CssParse.trim(raw)) == "none" { return NONE }
        let p = CssParse.splitSpaces(raw)
        if property == "rotate" {
            if p.count == 1 { return parse("rotate(\(p[0]))", ctx) }
            if p.count == 2 && p[0] == "z" { return parse("rotate(\(p[1]))", ctx) }
            return nil
        }
        guard (property == "translate" || property == "scale") && !p.isEmpty && p.count <= 2 else { return nil }
        return parse("\(property)(\(p.joined(separator: ",")))", ctx)
    }

    public static func compose(_ translate: CssTransform, _ rotate: CssTransform, _ scale: CssTransform, _ list: CssTransform) -> CssTransform {
        CssTransform(ops: translate.ops + rotate.ops + scale.ops + list.ops)
    }

    public var isIdentity: Bool {
        ops.isEmpty
    }

    /// Resolves `(tx, ty, sx, sy, rotateDeg)` against the element's border-box dimensions.
    public func resolve(
        boxWidth: Float,
        boxHeight: Float,
        emPx: Float = 16.0,
        viewportWidth: Float = 0,
        viewportHeight: Float = 0
    ) -> (tx: Float, ty: Float, sx: Float, sy: Float, rotateDeg: Float) {
        var tx: Float = 0.0
        var ty: Float = 0.0
        var sx: Float = 1.0
        var sy: Float = 1.0
        var rot: Float = 0.0
        for op in ops {
            switch op.kind {
            case CssTransform.OP_TRANSLATE:
                tx += op.tx.resolveOrZero(boxWidth, emPx, viewportWidth, viewportHeight)
                ty += op.ty.resolveOrZero(boxHeight, emPx, viewportWidth, viewportHeight)
            case CssTransform.OP_SCALE:
                sx *= op.sx
                sy *= op.sy
            case CssTransform.OP_ROTATE:
                rot += op.deg
            default:
                break
            }
        }
        return (tx: tx, ty: ty, sx: sx, sy: sy, rotateDeg: rot)
    }

    /// Returns `[tx, ty, sx, sy, rotateDeg]`.
    public func resolveArray(
        _ boxW: Float,
        _ boxH: Float,
        emPx: Float = 16.0,
        viewportWidth: Float = 0,
        viewportHeight: Float = 0
    ) -> [Float] {
        let r = resolve(boxWidth: boxW, boxHeight: boxH, emPx: emPx, viewportWidth: viewportWidth, viewportHeight: viewportHeight)
        return [r.tx, r.ty, r.sx, r.sy, r.rotateDeg]
    }

    public static func parse(_ raw: String, _ ctx: CssParse.UnitContext = .NEUTRAL) -> CssTransform? {
        let v = CssParse.trim(raw)
        if v.isEmpty { return nil }
        if CssParse.lower(v) == "none" { return NONE }
        let tokens = CssParse.splitSpaces(v)
        if tokens.isEmpty { return nil }
        var out: [Op] = []
        out.reserveCapacity(tokens.count)
        for tok in tokens {
            guard let fn = CssParse.functionName(tok) else { return nil }
            let args = CssParse.splitTopLevel(CssParse.functionArgs(tok), 0x2C)
            switch fn {
            case "translate":
                if args.count < 1 || args.count > 2 { return nil }
                guard let lx = CssParse.length(args[0], ctx, allowPercent: true, allowNegative: true) else { return nil }
                let ly: CssLength
                if args.count == 2 {
                    guard let parsedY = CssParse.length(args[1], ctx, allowPercent: true, allowNegative: true) else { return nil }
                    ly = parsedY
                } else {
                    ly = .ZERO
                }
                out.append(.translate(lx, ly))
            case "translatex":
                if args.count != 1 { return nil }
                guard let lx = CssParse.length(args[0], ctx, allowPercent: true, allowNegative: true) else { return nil }
                out.append(.translate(lx, .ZERO))
            case "translatey":
                if args.count != 1 { return nil }
                guard let ly = CssParse.length(args[0], ctx, allowPercent: true, allowNegative: true) else { return nil }
                out.append(.translate(.ZERO, ly))
            case "translate3d":
                if args.count != 3 { return nil }
                guard let lx = CssParse.length(args[0], ctx, allowPercent: true, allowNegative: true),
                      let ly = CssParse.length(args[1], ctx, allowPercent: true, allowNegative: true),
                      CssParse.length(args[2], ctx, allowPercent: false, allowNegative: true) != nil else {
                    return nil
                }
                out.append(.translate(lx, ly))
            case "scale":
                if args.count < 1 || args.count > 2 { return nil }
                let sx = scaleArg(args[0])
                let sy = args.count == 2 ? scaleArg(args[1]) : sx
                if sx.isNaN || sy.isNaN { return nil }
                out.append(.scale(sx, sy))
            case "scalex":
                if args.count != 1 { return nil }
                let sx = scaleArg(args[0])
                if sx.isNaN { return nil }
                out.append(.scale(sx, 1.0))
            case "scaley":
                if args.count != 1 { return nil }
                let sy = scaleArg(args[0])
                if sy.isNaN { return nil }
                out.append(.scale(1.0, sy))
            case "scale3d":
                if args.count != 3 { return nil }
                let sx = scaleArg(args[0])
                let sy = scaleArg(args[1])
                let sz = scaleArg(args[2])
                if sx.isNaN || sy.isNaN || sz.isNaN { return nil }
                out.append(.scale(sx, sy))
            case "rotate", "rotatez":
                if args.count != 1 { return nil }
                let deg = CssParse.angleDeg(args[0])
                if deg.isNaN { return nil }
                out.append(.rotate(deg))
            default:
                return nil
            }
        }
        return out.isEmpty ? NONE : CssTransform(ops: out)
    }

    private static func scaleArg(_ raw: String) -> Float {
        let s = CssParse.trim(raw)
        if s.hasSuffix("%") {
            let p = CssParse.number(CssParse.trim(String(s.dropLast())))
            return !p.isFinite || abs(p / 100.0) > Double(Float.greatestFiniteMagnitude) ? .nan : Float(p / 100.0)
        }
        let n = CssMathEvaluator.evaluateNumber(s)
        return n.isNaN ? .nan : Float(n)
    }
}
