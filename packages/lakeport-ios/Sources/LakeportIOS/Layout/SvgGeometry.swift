import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

// MARK: - lp-svg Wire Convention (LPST v1 dataAttrs, zero wire breakage)

public struct SvgViewBox: Equatable, Sendable {
    public let minX: Float
    public let minY: Float
    public let width: Float
    public let height: Float

    public init(minX: Float, minY: Float, width: Float, height: Float) {
        self.minX = minX
        self.minY = minY
        self.width = width
        self.height = height
    }

    /// Parses `"minX minY w h"` (whitespace and/or comma separated); `nil` unless 4 finite numbers with `w, h > 0`.
    public static func parse(_ raw: String) -> SvgViewBox? {
        let parts = raw.split(whereSeparator: { $0 == " " || $0 == "," || $0 == "\t" || $0 == "\n" || $0 == "\r" })
        if parts.count != 4 { return nil }
        var v: [Float] = []
        for p in parts {
            let d = CssParse.number(String(p))
            if d.isNaN || d.isInfinite { return nil }
            v.append(Float(d))
        }
        if v[2] <= 0 || v[3] <= 0 { return nil }
        return SvgViewBox(minX: v[0], minY: v[1], width: v[2], height: v[3])
    }

    /// Uniform `xMidYMid meet` mapping of this viewBox into `content` (x, y, w, h): `(scale, tx, ty)` such that a
    /// viewBox point `p` paints at `p * scale + t`.
    public func fit(x: Float, y: Float, w: Float, h: Float) -> (scale: Float, tx: Float, ty: Float) {
        let s = Swift.max(0, Swift.min(w / width, h / height))
        let tx = x + (w - width * s) * 0.5 - minX * s
        let ty = y + (h - height * s) * 0.5 - minY * s
        return (s, tx, ty)
    }
}

/// SVG intrinsic sizing: CSS `width` / `height` win; when both are `auto` the viewBox size is the content size;
/// when exactly one is given the other follows the viewBox aspect ratio (via `aspect-ratio`, unless authored).
public enum SvgIntrinsic {
    public static let ATTR_VIEWBOX = "lp-svg"
    public static let ATTR_SHAPE = "lp-svg-shape"

    /// Mutates `cs` in place (idempotent). Under `box-sizing: border-box` absolute padding / borders are added so
    /// the viewBox size stays the content size.
    public static func apply(_ cs: ComputedStyle, viewBox vb: SvgViewBox, explicitW: Float? = nil, explicitH: Float? = nil) {
        let targetW = (explicitW != nil && explicitW! > 0) ? explicitW! : vb.width
        let targetH = (explicitH != nil && explicitH! > 0) ? explicitH! : vb.height

        var extraW: Float = 0
        var extraH: Float = 0
        if cs.borderBox {
            extraW = cs.borderLeft + cs.borderRight
            if cs.paddingLeft.isAbsolute { extraW += Swift.max(0, cs.paddingLeft.resolve(0)) }
            if cs.paddingRight.isAbsolute { extraW += Swift.max(0, cs.paddingRight.resolve(0)) }
            extraH = cs.borderTop + cs.borderBottom
            if cs.paddingTop.isAbsolute { extraH += Swift.max(0, cs.paddingTop.resolve(0)) }
            if cs.paddingBottom.isAbsolute { extraH += Swift.max(0, cs.paddingBottom.resolve(0)) }
        }

        if cs.width.isAuto, let ew = explicitW, ew > 0 {
            cs.width = .px(ew + extraW)
        }
        if cs.height.isAuto, let eh = explicitH, eh > 0 {
            cs.height = .px(eh + extraH)
        }

        let wAuto = cs.width.isAuto
        let hAuto = cs.height.isAuto
        if !cs.hasAspectRatio() && (wAuto || hAuto) && targetH > 0 {
            cs.aspectRatio = targetW / targetH
            cs.intrinsicAspectRatio = true
        }
        if wAuto && hAuto {
            cs.width = .px(targetW + extraW)
        }
    }
}

// MARK: - Path Data (SVG 1.1 / SVG 2 §9.3 including S/s, T/t, and W3C F.6.5/F.6.6 Elliptical Arc A/a)

public enum SvgPathCommand: Equatable, Sendable {
    case move(Float, Float)
    case line(Float, Float)
    case cubic(Float, Float, Float, Float, Float, Float)
    case quad(Float, Float, Float, Float)
    case close
}

public func parseSvgPath(_ d: String) -> [SvgPathCommand] {
    SvgPathParser.parse(d)
}

/// Pure SVG path-data parser (SVG 2 section 9.3): `M m L l H h V v C c S s Q q T t A a Z z`, absolute and relative,
/// implicit command repetition (extra pairs after `M`/`m` are `L`/`l`), compact numbers (`.5.5`, `1e-3`, `-1-2`),
/// compact arc flags (`0115`), and W3C SVG F.6.5 / F.6.6 elliptical arc conversion to exact cubic Bézier segments.
public enum SvgPathParser {
    public static func parse(_ d: String) -> [SvgPathCommand] {
        let b = Array(d.utf8)
        var i = 0
        var out: [SvgPathCommand] = []
        var cx: Float = 0, cy: Float = 0
        var sx: Float = 0, sy: Float = 0
        var lastCtrlX: Float = 0, lastCtrlY: Float = 0
        var lastKind: UInt8 = 0 // 'C' (0x43) or 'Q' (0x51) when the previous segment allows reflection
        var cmd: UInt8 = 0

        func skipSep() {
            while i < b.count && (b[i] == 0x20 || b[i] == 0x09 || b[i] == 0x0A || b[i] == 0x0D || b[i] == 0x0C || b[i] == 0x2C) {
                i += 1
            }
        }
        func num() -> Float? {
            skipSep()
            if i >= b.count { return nil }
            var end = 0
            let v = CssParse.scanNumber(b, i, &end)
            if v.isNaN || end <= i { return nil }
            i = end
            return Float(v)
        }
        func arcFlag() -> Bool? {
            skipSep()
            guard i < b.count else { return nil }
            let ch = b[i]
            if ch == 0x30 {
                i += 1
                return false
            } else if ch == 0x31 {
                i += 1
                return true
            }
            return nil
        }
        func atNumber() -> Bool {
            skipSep()
            guard i < b.count else { return false }
            let c = b[i]
            return (c >= 0x30 && c <= 0x39) || c == 0x2B || c == 0x2D || c == 0x2E
        }

        while true {
            skipSep()
            if i >= b.count { break }
            let c = b[i]
            let isLetter = (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A)
            if isLetter {
                cmd = c
                i += 1
            } else if cmd == 0 || !atNumber() {
                break
            }
            let rel = cmd >= 0x61
            let up = rel ? cmd - 0x20 : cmd
            switch up {
            case 0x4D: // M
                guard let x = num(), let y = num() else { return out }
                cx = rel ? cx + x : x
                cy = rel ? cy + y : y
                sx = cx
                sy = cy
                out.append(.move(cx, cy))
                lastKind = 0
                cmd = rel ? 0x6C : 0x4C // implicit lineto
            case 0x4C: // L
                guard let x = num(), let y = num() else { return out }
                cx = rel ? cx + x : x
                cy = rel ? cy + y : y
                out.append(.line(cx, cy))
                lastKind = 0
            case 0x48: // H
                guard let x = num() else { return out }
                cx = rel ? cx + x : x
                out.append(.line(cx, cy))
                lastKind = 0
            case 0x56: // V
                guard let y = num() else { return out }
                cy = rel ? cy + y : y
                out.append(.line(cx, cy))
                lastKind = 0
            case 0x43: // C
                guard let x1 = num(), let y1 = num(), let x2 = num(), let y2 = num(), let x = num(), let y = num() else {
                    return out
                }
                let ax1 = rel ? cx + x1 : x1, ay1 = rel ? cy + y1 : y1
                let ax2 = rel ? cx + x2 : x2, ay2 = rel ? cy + y2 : y2
                cx = rel ? cx + x : x
                cy = rel ? cy + y : y
                out.append(.cubic(ax1, ay1, ax2, ay2, cx, cy))
                lastCtrlX = ax2
                lastCtrlY = ay2
                lastKind = 0x43
            case 0x53: // S
                guard let x2 = num(), let y2 = num(), let x = num(), let y = num() else { return out }
                let ax1 = lastKind == 0x43 ? 2 * cx - lastCtrlX : cx
                let ay1 = lastKind == 0x43 ? 2 * cy - lastCtrlY : cy
                let ax2 = rel ? cx + x2 : x2, ay2 = rel ? cy + y2 : y2
                cx = rel ? cx + x : x
                cy = rel ? cy + y : y
                out.append(.cubic(ax1, ay1, ax2, ay2, cx, cy))
                lastCtrlX = ax2
                lastCtrlY = ay2
                lastKind = 0x43
            case 0x51: // Q
                guard let x1 = num(), let y1 = num(), let x = num(), let y = num() else { return out }
                let ax1 = rel ? cx + x1 : x1, ay1 = rel ? cy + y1 : y1
                cx = rel ? cx + x : x
                cy = rel ? cy + y : y
                out.append(.quad(ax1, ay1, cx, cy))
                lastCtrlX = ax1
                lastCtrlY = ay1
                lastKind = 0x51
            case 0x54: // T
                guard let x = num(), let y = num() else { return out }
                let ax1 = lastKind == 0x51 ? 2 * cx - lastCtrlX : cx
                let ay1 = lastKind == 0x51 ? 2 * cy - lastCtrlY : cy
                cx = rel ? cx + x : x
                cy = rel ? cy + y : y
                out.append(.quad(ax1, ay1, cx, cy))
                lastCtrlX = ax1
                lastCtrlY = ay1
                lastKind = 0x51
            case 0x41: // A (Elliptical Arc: rx ry xAxisRotation largeArcFlag sweepFlag x y)
                guard let rxIn = num(),
                      let ryIn = num(),
                      let xAxisRot = num(),
                      let largeArc = arcFlag(),
                      let sweep = arcFlag(),
                      let x = num(),
                      let y = num() else {
                    return out
                }
                let nx = rel ? cx + x : x
                let ny = rel ? cy + y : y
                appendEllipticalArc(
                    into: &out,
                    x1: cx,
                    y1: cy,
                    rxIn: rxIn,
                    ryIn: ryIn,
                    xAxisRotationDeg: xAxisRot,
                    largeArcFlag: largeArc,
                    sweepFlag: sweep,
                    x2: nx,
                    y2: ny
                )
                cx = nx
                cy = ny
                lastKind = 0
            case 0x5A: // Z
                out.append(.close)
                cx = sx
                cy = sy
                lastKind = 0
                cmd = 0
            default:
                return out
            }
        }
        return out
    }

    /// W3C SVG 1.1 Appendix F.6.5 / F.6.6 endpoint-to-center parameterization lowered into `<= 90°` cubic Bézier arcs.
    public static func appendEllipticalArc(
        into out: inout [SvgPathCommand],
        x1: Float,
        y1: Float,
        rxIn: Float,
        ryIn: Float,
        xAxisRotationDeg: Float,
        largeArcFlag: Bool,
        sweepFlag: Bool,
        x2: Float,
        y2: Float
    ) {
        if x1 == x2 && y1 == y2 {
            return
        }
        var rx = abs(Double(rxIn))
        var ry = abs(Double(ryIn))
        if rx <= 1e-9 || ry <= 1e-9 {
            out.append(.line(x2, y2))
            return
        }

        let phi = (Double(xAxisRotationDeg).truncatingRemainder(dividingBy: 360.0)) * (.pi / 180.0)
        let cosPhi = cos(phi)
        let sinPhi = sin(phi)

        let dx2 = (Double(x1) - Double(x2)) * 0.5
        let dy2 = (Double(y1) - Double(y2)) * 0.5
        let x1p = cosPhi * dx2 + sinPhi * dy2
        let y1p = -sinPhi * dx2 + cosPhi * dy2

        let x1p2 = x1p * x1p
        let y1p2 = y1p * y1p
        var rx2 = rx * rx
        var ry2 = ry * ry

        // F.6.6.3: scale up radii if insufficient to reach endpoint
        let lambda = (x1p2 / rx2) + (y1p2 / ry2)
        if lambda > 1.0 {
            let scale = sqrt(lambda)
            rx *= scale
            ry *= scale
            rx2 = rx * rx
            ry2 = ry * ry
        }

        // F.6.5.2: center in primed coordinates
        let denom = rx2 * y1p2 + ry2 * x1p2
        let numer = max(0.0, rx2 * ry2 - denom)
        let sign = (largeArcFlag == sweepFlag) ? -1.0 : 1.0
        let coef = sign * (denom > 0.0 ? sqrt(numer / denom) : 0.0)
        let cxp = coef * ((rx * y1p) / ry)
        let cyp = coef * (-(ry * x1p) / rx)

        // F.6.5.3: center in user coordinates
        let centerX = cosPhi * cxp - sinPhi * cyp + (Double(x1) + Double(x2)) * 0.5
        let centerY = sinPhi * cxp + cosPhi * cyp + (Double(y1) + Double(y2)) * 0.5

        func vectorAngle(_ ux: Double, _ uy: Double, _ vx: Double, _ vy: Double) -> Double {
            let cross = ux * vy - uy * vx
            let dot = ux * vx + uy * vy
            return atan2(cross, dot)
        }

        let ux = (x1p - cxp) / rx
        let uy = (y1p - cyp) / ry
        let vx = (-x1p - cxp) / rx
        let vy = (-y1p - cyp) / ry

        let theta1 = vectorAngle(1.0, 0.0, ux, uy)
        var dTheta = vectorAngle(ux, uy, vx, vy)
        if !sweepFlag && dTheta > 0 {
            dTheta -= 2.0 * .pi
        } else if sweepFlag && dTheta < 0 {
            dTheta += 2.0 * .pi
        }

        let segCount = max(1, Int(ceil(abs(dTheta) / (.pi * 0.5))))
        let step = dTheta / Double(segCount)
        let alpha = (4.0 / 3.0) * tan(step * 0.25)

        @inline(__always)
        func mapUnitPoint(_ px: Double, _ py: Double) -> (Float, Float) {
            let mx = centerX + cosPhi * rx * px - sinPhi * ry * py
            let my = centerY + sinPhi * rx * px + cosPhi * ry * py
            return (Float(mx), Float(my))
        }

        for seg in 0..<segCount {
            let a1 = theta1 + Double(seg) * step
            let a2 = a1 + step
            let cos1 = cos(a1), sin1 = sin(a1)
            let cos2 = cos(a2), sin2 = sin(a2)

            let q1 = mapUnitPoint(cos1 - alpha * sin1, sin1 + alpha * cos1)
            let q2 = mapUnitPoint(cos2 + alpha * sin2, sin2 - alpha * cos2)
            let endPt: (Float, Float) = (seg == segCount - 1) ? (x2, y2) : mapUnitPoint(cos2, sin2)
            out.append(.cubic(q1.0, q1.1, q2.0, q2.1, endPt.0, endPt.1))
        }
    }
}

// MARK: - 2D Affine Transform, Stroke/Fill Enums, Gradients, and ClipPaths

public enum SvgLineCap: String, Equatable, Sendable {
    case butt
    case round
    case square

    public static func parse(_ raw: String?, inherited: SvgLineCap = .butt) -> SvgLineCap {
        guard let r = raw else { return inherited }
        switch CssParse.lower(CssParse.trim(r)) {
        case "butt": return .butt
        case "round": return .round
        case "square": return .square
        default: return inherited
        }
    }
}

public enum SvgLineJoin: String, Equatable, Sendable {
    case miter
    case round
    case bevel

    public static func parse(_ raw: String?, inherited: SvgLineJoin = .miter) -> SvgLineJoin {
        guard let r = raw else { return inherited }
        switch CssParse.lower(CssParse.trim(r)) {
        case "miter": return .miter
        case "round": return .round
        case "bevel": return .bevel
        default: return inherited
        }
    }
}

public enum SvgFillRule: String, Equatable, Sendable {
    case nonzero
    case evenodd

    public static func parse(_ raw: String?, inherited: SvgFillRule = .nonzero) -> SvgFillRule {
        guard let r = raw else { return inherited }
        switch CssParse.lower(CssParse.trim(r)) {
        case "nonzero": return .nonzero
        case "evenodd": return .evenodd
        default: return inherited
        }
    }
}

public enum SvgUnits: String, Equatable, Sendable {
    case objectBoundingBox
    case userSpaceOnUse

    public static func parse(_ raw: String?, defaultUnits: SvgUnits) -> SvgUnits {
        guard let r = raw else { return defaultUnits }
        switch CssParse.lower(CssParse.trim(r)) {
        case "userspaceonuse": return .userSpaceOnUse
        case "objectboundingbox": return .objectBoundingBox
        default: return defaultUnits
        }
    }
}

/// Standard 2D affine matrix `[a c tx; b d ty; 0 0 1]` (`x' = a*x + c*y + tx`, `y' = b*x + d*y + ty`).
public struct SvgAffine2D: Equatable, Sendable {
    public let a: Float
    public let b: Float
    public let c: Float
    public let d: Float
    public let tx: Float
    public let ty: Float

    public static let identity = SvgAffine2D(a: 1, b: 0, c: 0, d: 1, tx: 0, ty: 0)

    public init(a: Float, b: Float, c: Float, d: Float, tx: Float, ty: Float) {
        self.a = a
        self.b = b
        self.c = c
        self.d = d
        self.tx = tx
        self.ty = ty
    }

    public var isIdentity: Bool {
        self == .identity
    }

    /// Returns `self * child` (applies `child` first, then `self`, matching SVG nested transform lists).
    public func concatenatingChild(_ child: SvgAffine2D) -> SvgAffine2D {
        if isIdentity { return child }
        if child.isIdentity { return self }
        return SvgAffine2D(
            a: a * child.a + c * child.b,
            b: b * child.a + d * child.b,
            c: a * child.c + c * child.d,
            d: b * child.c + d * child.d,
            tx: a * child.tx + c * child.ty + tx,
            ty: b * child.tx + d * child.ty + ty
        )
    }

    public func apply(_ x: Float, _ y: Float) -> (Float, Float) {
        if isIdentity { return (x, y) }
        return (a * x + c * y + tx, b * x + d * y + ty)
    }

    public func apply(to commands: [SvgPathCommand]) -> [SvgPathCommand] {
        if isIdentity { return commands }
        return commands.map { cmd in
            switch cmd {
            case let .move(x, y):
                let p = apply(x, y)
                return .move(p.0, p.1)
            case let .line(x, y):
                let p = apply(x, y)
                return .line(p.0, p.1)
            case let .cubic(x1, y1, x2, y2, x, y):
                let p1 = apply(x1, y1)
                let p2 = apply(x2, y2)
                let p = apply(x, y)
                return .cubic(p1.0, p1.1, p2.0, p2.1, p.0, p.1)
            case let .quad(x1, y1, x, y):
                let p1 = apply(x1, y1)
                let p = apply(x, y)
                return .quad(p1.0, p1.1, p.0, p.1)
            case .close:
                return .close
            }
        }
    }

    /// Parses SVG `transform` lists: `translate(...)`, `scale(...)`, `rotate(...)`, `matrix(...)`, `skewX(...)`, `skewY(...)`.
    public static func parse(_ raw: String?) -> SvgAffine2D {
        guard let raw = raw, !raw.isEmpty else { return .identity }
        let bytes = Array(raw.utf8)
        var i = 0
        var acc = SvgAffine2D.identity

        func skipWsAndCommas() {
            while i < bytes.count && (bytes[i] <= 0x20 || bytes[i] == 0x2C) {
                i += 1
            }
        }

        while i < bytes.count {
            skipWsAndCommas()
            if i >= bytes.count { break }
            let nameStart = i
            while i < bytes.count && ((bytes[i] >= 0x41 && bytes[i] <= 0x5A) || (bytes[i] >= 0x61 && bytes[i] <= 0x7A)) {
                i += 1
            }
            if i == nameStart { break }
            let fnName = String(decoding: bytes[nameStart..<i], as: UTF8.self).lowercased()
            while i < bytes.count && bytes[i] <= 0x20 { i += 1 }
            guard i < bytes.count && bytes[i] == 0x28 else { break } // '('
            i += 1

            var args: [Float] = []
            while i < bytes.count {
                skipWsAndCommas()
                if i < bytes.count && bytes[i] == 0x29 { // ')'
                    i += 1
                    break
                }
                var end = 0
                let val = CssParse.scanNumber(bytes, i, &end)
                if val.isNaN || end <= i {
                    while i < bytes.count && bytes[i] != 0x29 { i += 1 }
                    if i < bytes.count && bytes[i] == 0x29 { i += 1 }
                    break
                }
                args.append(Float(val))
                i = end
            }

            let step: SvgAffine2D
            switch fnName {
            case "translate" where args.count >= 1:
                let dx = args[0]
                let dy = args.count >= 2 ? args[1] : 0
                step = SvgAffine2D(a: 1, b: 0, c: 0, d: 1, tx: dx, ty: dy)
            case "scale" where args.count >= 1:
                let sx = args[0]
                let sy = args.count >= 2 ? args[1] : sx
                step = SvgAffine2D(a: sx, b: 0, c: 0, d: sy, tx: 0, ty: 0)
            case "rotate" where args.count >= 1:
                let rad = Double(args[0]) * (.pi / 180.0)
                let cs = Float(cos(rad))
                let sn = Float(sin(rad))
                let rot = SvgAffine2D(a: cs, b: sn, c: -sn, d: cs, tx: 0, ty: 0)
                if args.count >= 3 {
                    let cx = args[1], cy = args[2]
                    step = SvgAffine2D(a: 1, b: 0, c: 0, d: 1, tx: cx, ty: cy)
                        .concatenatingChild(rot)
                        .concatenatingChild(SvgAffine2D(a: 1, b: 0, c: 0, d: 1, tx: -cx, ty: -cy))
                } else {
                    step = rot
                }
            case "matrix" where args.count >= 6:
                step = SvgAffine2D(a: args[0], b: args[1], c: args[2], d: args[3], tx: args[4], ty: args[5])
            case "skewx" where args.count >= 1:
                let t = Float(tan(Double(args[0]) * (.pi / 180.0)))
                step = SvgAffine2D(a: 1, b: 0, c: t, d: 1, tx: 0, ty: 0)
            case "skewy" where args.count >= 1:
                let t = Float(tan(Double(args[0]) * (.pi / 180.0)))
                step = SvgAffine2D(a: 1, b: t, c: 0, d: 1, tx: 0, ty: 0)
            default:
                step = .identity
            }
            acc = acc.concatenatingChild(step)
        }
        return acc
    }

    #if canImport(CoreGraphics)
    public var cgAffineTransform: CGAffineTransform {
        CGAffineTransform(
            a: CGFloat(a),
            b: CGFloat(b),
            c: CGFloat(c),
            d: CGFloat(d),
            tx: CGFloat(tx),
            ty: CGFloat(ty)
        )
    }
    #endif
}

public enum SvgPaint: Equatable, Sendable {
    case none
    case solid(UInt32)
    case url(String)

    public var solidColor: UInt32? {
        if case let .solid(c) = self { return c }
        return nil
    }
}

public struct SvgGradientStop: Equatable, Sendable {
    public let offset: Float
    public let argb: UInt32

    public init(offset: Float, argb: UInt32) {
        self.offset = offset
        self.argb = argb
    }
}

public enum SvgGradientDef: Equatable, Sendable {
    case linear(
        id: String,
        x1: Float,
        y1: Float,
        x2: Float,
        y2: Float,
        units: SvgUnits,
        transform: SvgAffine2D,
        stops: [SvgGradientStop]
    )
    case radial(
        id: String,
        cx: Float,
        cy: Float,
        r: Float,
        fx: Float,
        fy: Float,
        units: SvgUnits,
        transform: SvgAffine2D,
        stops: [SvgGradientStop]
    )
}

public struct SvgClipPathDef: Equatable, Sendable {
    public let id: String
    public let units: SvgUnits
    public let clipRule: SvgFillRule
    public let transform: SvgAffine2D
    public let commands: [SvgPathCommand]

    public init(
        id: String,
        units: SvgUnits,
        clipRule: SvgFillRule,
        transform: SvgAffine2D,
        commands: [SvgPathCommand]
    ) {
        self.id = id
        self.units = units
        self.clipRule = clipRule
        self.transform = transform
        self.commands = commands
    }
}

public struct SvgTreeElement {
    public let color: UInt32
    public let attr: (String) -> String?
    public let children: [SvgTreeElement]

    public init(color: UInt32, attr: @escaping (String) -> String?, children: [SvgTreeElement] = []) {
        self.color = color
        self.attr = attr
        self.children = children
    }
}

public struct SvgStyledShape: Equatable, Sendable {
    public let commands: [SvgPathCommand]
    public let fill: SvgPaint
    public let stroke: SvgPaint
    public let strokeWidth: Float
    public let lineCap: SvgLineCap
    public let lineJoin: SvgLineJoin
    public let fillRule: SvgFillRule
    public let opacity: Float
    public let fillOpacity: Float
    public let strokeOpacity: Float
    public let transform: SvgAffine2D
    public let clipPathId: String?
}

public indirect enum SvgRenderNode: Equatable, Sendable {
    case shape(SvgStyledShape)
    case group(opacity: Float, transform: SvgAffine2D, clipPathId: String?, children: [SvgRenderNode])
}

// MARK: - Shapes & Scene

public struct SvgShape: Equatable, Sendable {
    public let commands: [SvgPathCommand]
    /// Resolved ARGB fill (`nil` == none or gradient url).
    public let fill: UInt32?
    /// Resolved ARGB stroke (`nil` == none or gradient url).
    public let stroke: UInt32?
    public let strokeWidth: Float

    public init(commands: [SvgPathCommand], fill: UInt32?, stroke: UInt32?, strokeWidth: Float) {
        self.commands = commands
        self.fill = fill
        self.stroke = stroke
        self.strokeWidth = strokeWidth
    }
}

/// A painted `lp-svg` container: viewBox, gradient/clipPath definitions, hierarchical render tree,
/// and flattened `shapes` summary.
public struct SvgScene: Equatable, Sendable {
    public let viewBox: SvgViewBox
    public let shapes: [SvgShape]
    public let rootOpacity: Float
    public let rootClipPathId: String?
    public let gradients: [String: SvgGradientDef]
    public let clipPaths: [String: SvgClipPathDef]
    public let nodes: [SvgRenderNode]

    public init(
        viewBox: SvgViewBox,
        shapes: [SvgShape],
        rootOpacity: Float = 1,
        rootClipPathId: String? = nil,
        gradients: [String: SvgGradientDef] = [:],
        clipPaths: [String: SvgClipPathDef] = [:],
        nodes: [SvgRenderNode] = []
    ) {
        self.viewBox = viewBox
        self.shapes = shapes
        self.rootOpacity = rootOpacity
        self.rootClipPathId = rootClipPathId
        self.gradients = gradients
        self.clipPaths = clipPaths
        if nodes.isEmpty && !shapes.isEmpty {
            self.nodes = shapes.map { s in
                .shape(
                    SvgStyledShape(
                        commands: s.commands,
                        fill: s.fill.map { .solid($0) } ?? .none,
                        stroke: s.stroke.map { .solid($0) } ?? .none,
                        strokeWidth: s.strokeWidth,
                        lineCap: .butt,
                        lineJoin: .miter,
                        fillRule: .nonzero,
                        opacity: 1,
                        fillOpacity: 1,
                        strokeOpacity: 1,
                        transform: .identity,
                        clipPathId: nil
                    )
                )
            }
        } else {
            self.nodes = nodes
        }
    }

    /// Cubic Bezier circle approximation constant `4/3 * (sqrt(2) - 1)`.
    static let kappa: Float = 0.552_284_75

    public static func circle(cx: Float, cy: Float, r: Float) -> [SvgPathCommand] {
        ellipse(cx: cx, cy: cy, rx: r, ry: r)
    }

    public static func ellipse(cx: Float, cy: Float, rx: Float, ry: Float) -> [SvgPathCommand] {
        if !(rx > 0) || !(ry > 0) { return [] }
        let kx = rx * kappa
        let ky = ry * kappa
        return [
            .move(cx + rx, cy),
            .cubic(cx + rx, cy + ky, cx + kx, cy + ry, cx, cy + ry),
            .cubic(cx - kx, cy + ry, cx - rx, cy + ky, cx - rx, cy),
            .cubic(cx - rx, cy - ky, cx - kx, cy - ry, cx, cy - ry),
            .cubic(cx + kx, cy - ry, cx + rx, cy - ky, cx + rx, cy),
            .close
        ]
    }

    /// Rect with optional uniform corner radius `rx` (clamped to half the width / height).
    public static func rect(x: Float, y: Float, w: Float, h: Float, rx: Float) -> [SvgPathCommand] {
        rect(x: x, y: y, w: w, h: h, rx: rx, ry: rx)
    }

    /// Rect with independent SVG corner radii `rx` and `ry` (clamped to `w/2` and `h/2`).
    public static func rect(x: Float, y: Float, w: Float, h: Float, rx: Float?, ry: Float?) -> [SvgPathCommand] {
        if !(w > 0) || !(h > 0) { return [] }
        let rawRx = rx ?? ry ?? 0
        let rawRy = ry ?? rx ?? 0
        let rX = Swift.max(0, Swift.min(rawRx.isNaN ? 0 : rawRx, w / 2))
        let rY = Swift.max(0, Swift.min(rawRy.isNaN ? 0 : rawRy, h / 2))
        if rX <= 0 || rY <= 0 {
            return [.move(x, y), .line(x + w, y), .line(x + w, y + h), .line(x, y + h), .close]
        }
        let kx = rX * kappa
        let ky = rY * kappa
        return [
            .move(x + rX, y),
            .line(x + w - rX, y),
            .cubic(x + w - rX + kx, y, x + w, y + rY - ky, x + w, y + rY),
            .line(x + w, y + h - rY),
            .cubic(x + w, y + h - rY + ky, x + w - rX + kx, y + h, x + w - rX, y + h),
            .line(x + rX, y + h),
            .cubic(x + rX - kx, y + h, x, y + h - rY + ky, x, y + h - rY),
            .line(x, y + rY),
            .cubic(x, y + rY - ky, x + rX - kx, y, x + rX, y),
            .close
        ]
    }

    public static func line(x1: Float, y1: Float, x2: Float, y2: Float) -> [SvgPathCommand] {
        if x1 == x2 && y1 == y2 { return [] }
        return [.move(x1, y1), .line(x2, y2)]
    }

    public static func parsePoints(_ raw: String) -> [(Float, Float)] {
        let bytes = Array(raw.utf8)
        var i = 0
        var vals: [Float] = []
        while i < bytes.count {
            while i < bytes.count && (bytes[i] <= 0x20 || bytes[i] == 0x2C) {
                i += 1
            }
            if i >= bytes.count { break }
            var end = 0
            let v = CssParse.scanNumber(bytes, i, &end)
            if v.isNaN || end <= i { break }
            vals.append(Float(v))
            i = end
        }
        var pts: [(Float, Float)] = []
        pts.reserveCapacity(vals.count / 2)
        var k = 0
        while k + 1 < vals.count {
            pts.append((vals[k], vals[k + 1]))
            k += 2
        }
        return pts
    }

    public static func polyline(_ rawPoints: String) -> [SvgPathCommand] {
        let pts = parsePoints(rawPoints)
        guard let first = pts.first, pts.count >= 2 else { return [] }
        var cmds: [SvgPathCommand] = [.move(first.0, first.1)]
        cmds.reserveCapacity(pts.count)
        for pt in pts.dropFirst() {
            cmds.append(.line(pt.0, pt.1))
        }
        return cmds
    }

    public static func polygon(_ rawPoints: String) -> [SvgPathCommand] {
        var cmds = polyline(rawPoints)
        if !cmds.isEmpty {
            cmds.append(.close)
        }
        return cmds
    }

    /// Parses `url(#id)` / `url('#id')` / `url("#id")` or `#id`.
    public static func parseUrlRef(_ raw: String?) -> String? {
        guard let raw = raw else { return nil }
        let trimmed = CssParse.trim(raw)
        if trimmed.lowercased().hasPrefix("url(") && trimmed.hasSuffix(")") {
            var inner = CssParse.trim(String(trimmed.dropFirst(4).dropLast()))
            if (inner.hasPrefix("\"") && inner.hasSuffix("\"")) || (inner.hasPrefix("'") && inner.hasSuffix("'")) {
                inner = String(inner.dropFirst().dropLast())
            }
            if inner.hasPrefix("#") {
                let id = String(inner.dropFirst())
                return id.isEmpty ? nil : id
            }
        }
        return nil
    }

    static func parsePaint(_ raw: String?, inherited: SvgPaint, color: UInt32) -> SvgPaint {
        guard let r = raw else { return inherited }
        let trimmed = CssParse.trim(r)
        if trimmed.isEmpty { return inherited }
        if let id = parseUrlRef(trimmed) {
            return .url(id)
        }
        let lower = CssParse.lower(trimmed)
        if lower == "none" || lower == "transparent" {
            return lower == "none" ? .none : .solid(0x00000000)
        }
        let c = CssColor.parse(lower)
        if c == CssColor.INVALID { return inherited }
        return .solid(CssColor.isCurrent(c) ? color : CssColor.argb(c))
    }

    static func paint(_ raw: String?, inherited: UInt32?, color: UInt32) -> UInt32? {
        parsePaint(raw, inherited: inherited.map { .solid($0) } ?? .none, color: color).solidColor
    }

    static func float(_ raw: String?, _ def: Float) -> Float {
        guard let r = raw else { return def }
        var t = CssParse.lower(CssParse.trim(r))
        if t.isEmpty { return def }
        if t.hasSuffix("px") { t = String(t.dropLast(2)) }
        let d = CssParse.number(t)
        return (d.isNaN || d.isInfinite) ? def : Float(d)
    }

    static func optionalFloat(_ raw: String?) -> Float? {
        guard let r = raw else { return nil }
        var t = CssParse.lower(CssParse.trim(r))
        if t.isEmpty { return nil }
        if t.hasSuffix("px") { t = String(t.dropLast(2)) }
        let d = CssParse.number(t)
        return (d.isNaN || d.isInfinite) ? nil : Float(d)
    }

    static func clampedUnitFloat(_ raw: String?, _ def: Float) -> Float {
        guard let r = raw else { return def }
        let t = CssParse.lower(CssParse.trim(r))
        if t.isEmpty { return def }
        if t.hasSuffix("%") {
            let d = CssParse.number(String(t.dropLast()))
            if d.isNaN || d.isInfinite { return def }
            return Swift.max(0, Swift.min(1, Float(d) / 100.0))
        }
        let d = CssParse.number(t)
        if d.isNaN || d.isInfinite { return def }
        return Swift.max(0, Swift.min(1, Float(d)))
    }

    static func gradCoord(_ raw: String?, defaultVal: Float, units: SvgUnits, span: Float) -> Float {
        guard let r = raw else { return defaultVal }
        let t = CssParse.lower(CssParse.trim(r))
        if t.isEmpty { return defaultVal }
        if t.hasSuffix("%") {
            let d = CssParse.number(String(t.dropLast()))
            if d.isNaN || d.isInfinite { return defaultVal }
            let frac = Float(d) / 100.0
            return units == .userSpaceOnUse ? frac * span : frac
        }
        var stripped = t
        if stripped.hasSuffix("px") { stripped = String(stripped.dropLast(2)) }
        let d = CssParse.number(stripped)
        return (d.isNaN || d.isInfinite) ? defaultVal : Float(d)
    }

    static func multiplyAlpha(_ argb: UInt32, factor: Float) -> UInt32 {
        let clamped = Swift.max(0, Swift.min(1, factor))
        if clamped >= 0.9999 { return argb }
        let baseA = Float((argb >> 24) & 0xFF)
        let outA = UInt32((baseA * clamped).rounded()).clamped(to: 0...255)
        return (outA << 24) | (argb & 0x00FF_FFFF)
    }

    static func leafCommands(kind: String, attr: (String) -> String?) -> [SvgPathCommand] {
        switch kind {
        case "path":
            return SvgPathParser.parse(attr("lp-d") ?? "")
        case "circle":
            return circle(
                cx: float(attr("lp-cx"), 0),
                cy: float(attr("lp-cy"), 0),
                r: float(attr("lp-r"), 0)
            )
        case "ellipse":
            return ellipse(
                cx: float(attr("lp-cx"), 0),
                cy: float(attr("lp-cy"), 0),
                rx: float(attr("lp-rx"), 0),
                ry: float(attr("lp-ry"), 0)
            )
        case "rect":
            return rect(
                x: float(attr("lp-x"), 0),
                y: float(attr("lp-y"), 0),
                w: float(attr("lp-w"), 0),
                h: float(attr("lp-h"), 0),
                rx: optionalFloat(attr("lp-rx")),
                ry: optionalFloat(attr("lp-ry"))
            )
        case "line":
            return line(
                x1: float(attr("lp-x1"), 0),
                y1: float(attr("lp-y1"), 0),
                x2: float(attr("lp-x2"), 0),
                y2: float(attr("lp-y2"), 0)
            )
        case "polyline":
            return polyline(attr("lp-points") ?? "")
        case "polygon":
            return polygon(attr("lp-points") ?? "")
        default:
            return []
        }
    }

    /// Flat builder preserved for 100% source compatibility with existing callers/tests.
    public static func build(
        viewBox: SvgViewBox,
        containerColor: UInt32,
        attr: (String) -> String?,
        shapes: [((String) -> String?, UInt32)]
    ) -> SvgScene {
        let elements = shapes.map { pair in
            SvgTreeElement(color: pair.1, attr: pair.0, children: [])
        }
        return buildTree(viewBox: viewBox, containerColor: containerColor, attr: attr, children: elements)
    }

    /// Full hierarchical builder supporting `<g>`, `<defs>`, `<linearGradient>`, `<radialGradient>`, `<stop>`,
    /// `<clipPath>`, all SVG leaf shapes, transforms, opacities, linecap/linejoin, and fill/clip rules.
    public static func buildTree(
        viewBox: SvgViewBox,
        containerColor: UInt32,
        attr: (String) -> String?,
        children: [SvgTreeElement]
    ) -> SvgScene {
        var gradients: [String: SvgGradientDef] = [:]
        var clipPaths: [String: SvgClipPathDef] = [:]

        func parseStops(_ stopNodes: [SvgTreeElement]) -> [SvgGradientStop] {
            var stops: [SvgGradientStop] = []
            var maxOffset: Float = 0
            for sn in stopNodes {
                guard let kind = sn.attr(SvgIntrinsic.ATTR_SHAPE),
                      CssParse.lower(CssParse.trim(kind)) == "stop" else { continue }
                let rawOff = clampedUnitFloat(sn.attr("lp-offset"), 0)
                let off = Swift.max(maxOffset, rawOff)
                maxOffset = off
                let baseColor = paint(sn.attr("lp-stop-color"), inherited: 0xFF000000, color: sn.color) ?? 0x00000000
                let stopOpacity = clampedUnitFloat(sn.attr("lp-stop-opacity"), 1)
                stops.append(SvgGradientStop(offset: off, argb: multiplyAlpha(baseColor, factor: stopOpacity)))
            }
            return stops
        }

        func collectClipCommands(_ nodes: [SvgTreeElement], parentTf: SvgAffine2D, into out: inout [SvgPathCommand]) {
            for n in nodes {
                guard let rawKind = n.attr(SvgIntrinsic.ATTR_SHAPE) else { continue }
                let kind = CssParse.lower(CssParse.trim(rawKind))
                let localTf = parentTf.concatenatingChild(SvgAffine2D.parse(n.attr("lp-transform")))
                if kind == "g" {
                    collectClipCommands(n.children, parentTf: localTf, into: &out)
                } else {
                    let cmds = leafCommands(kind: kind, attr: n.attr)
                    if !cmds.isEmpty {
                        out.append(contentsOf: localTf.apply(to: cmds))
                    }
                }
            }
        }

        func collectDefinitions(_ nodes: [SvgTreeElement]) {
            for n in nodes {
                let rawKind = n.attr(SvgIntrinsic.ATTR_SHAPE) ?? ""
                let kind = CssParse.lower(CssParse.trim(rawKind))
                switch kind {
                case "lineargradient":
                    if let id = n.attr("lp-id"), !id.isEmpty {
                        let units = SvgUnits.parse(n.attr("lp-gradient-units"), defaultUnits: .objectBoundingBox)
                        let x1 = gradCoord(n.attr("lp-x1"), defaultVal: 0, units: units, span: viewBox.width)
                        let y1 = gradCoord(n.attr("lp-y1"), defaultVal: 0, units: units, span: viewBox.height)
                        let x2 = gradCoord(n.attr("lp-x2"), defaultVal: units == .userSpaceOnUse ? viewBox.width : 1, units: units, span: viewBox.width)
                        let y2 = gradCoord(n.attr("lp-y2"), defaultVal: 0, units: units, span: viewBox.height)
                        let tf = SvgAffine2D.parse(n.attr("lp-transform"))
                        gradients[id] = .linear(
                            id: id,
                            x1: x1,
                            y1: y1,
                            x2: x2,
                            y2: y2,
                            units: units,
                            transform: tf,
                            stops: parseStops(n.children)
                        )
                    }
                case "radialgradient":
                    if let id = n.attr("lp-id"), !id.isEmpty {
                        let units = SvgUnits.parse(n.attr("lp-gradient-units"), defaultUnits: .objectBoundingBox)
                        let defC: Float = units == .userSpaceOnUse ? 0.5 * viewBox.width : 0.5
                        let defCY: Float = units == .userSpaceOnUse ? 0.5 * viewBox.height : 0.5
                        let cx = gradCoord(n.attr("lp-cx"), defaultVal: defC, units: units, span: viewBox.width)
                        let cy = gradCoord(n.attr("lp-cy"), defaultVal: defCY, units: units, span: viewBox.height)
                        let r = Swift.max(0, gradCoord(n.attr("lp-r"), defaultVal: defC, units: units, span: viewBox.width))
                        let fx = gradCoord(n.attr("lp-fx"), defaultVal: cx, units: units, span: viewBox.width)
                        let fy = gradCoord(n.attr("lp-fy"), defaultVal: cy, units: units, span: viewBox.height)
                        let tf = SvgAffine2D.parse(n.attr("lp-transform"))
                        gradients[id] = .radial(
                            id: id,
                            cx: cx,
                            cy: cy,
                            r: r,
                            fx: fx,
                            fy: fy,
                            units: units,
                            transform: tf,
                            stops: parseStops(n.children)
                        )
                    }
                case "clippath":
                    if let id = n.attr("lp-id"), !id.isEmpty {
                        let units = SvgUnits.parse(n.attr("lp-clip-units"), defaultUnits: .userSpaceOnUse)
                        let rule = SvgFillRule.parse(
                            n.attr("lp-clip-rule") ?? n.children.first?.attr("lp-clip-rule") ?? n.attr("lp-fill-rule"),
                            inherited: .nonzero
                        )
                        let tf = SvgAffine2D.parse(n.attr("lp-transform"))
                        var cmds: [SvgPathCommand] = []
                        collectClipCommands(n.children, parentTf: .identity, into: &cmds)
                        clipPaths[id] = SvgClipPathDef(id: id, units: units, clipRule: rule, transform: tf, commands: cmds)
                    }
                default:
                    if !n.children.isEmpty {
                        collectDefinitions(n.children)
                    }
                }
            }
        }

        collectDefinitions(children)

        struct InheritedPaintState {
            var fill: SvgPaint
            var stroke: SvgPaint
            var strokeWidth: Float
            var lineCap: SvgLineCap
            var lineJoin: SvgLineJoin
            var fillRule: SvgFillRule
            var fillOpacity: Float
            var strokeOpacity: Float
        }

        let rootState = InheritedPaintState(
            fill: parsePaint(attr("lp-svg-fill"), inherited: .solid(0xFF000000), color: containerColor),
            stroke: parsePaint(attr("lp-svg-stroke"), inherited: .none, color: containerColor),
            strokeWidth: Swift.max(0, float(attr("lp-svg-stroke-width"), 1)),
            lineCap: SvgLineCap.parse(attr("lp-svg-stroke-linecap"), inherited: .butt),
            lineJoin: SvgLineJoin.parse(attr("lp-svg-stroke-linejoin"), inherited: .miter),
            fillRule: SvgFillRule.parse(attr("lp-fill-rule"), inherited: .nonzero),
            fillOpacity: clampedUnitFloat(attr("lp-fill-opacity"), 1),
            strokeOpacity: clampedUnitFloat(attr("lp-stroke-opacity"), 1)
        )
        let rootOpacity = clampedUnitFloat(attr("lp-opacity"), 1)
        let rootClip = parseUrlRef(attr("lp-clip-path"))

        var flatShapes: [SvgShape] = []

        func buildNodes(
            _ list: [SvgTreeElement],
            inherited: InheritedPaintState,
            accumulatedTransform: SvgAffine2D
        ) -> [SvgRenderNode] {
            var result: [SvgRenderNode] = []
            for el in list {
                guard let rawKind = el.attr(SvgIntrinsic.ATTR_SHAPE) else { continue }
                let kind = CssParse.lower(CssParse.trim(rawKind))
                if kind == "defs" || kind == "lineargradient" || kind == "radialgradient" || kind == "clippath" || kind == "stop" {
                    continue
                }

                var nextState = inherited
                nextState.fill = parsePaint(el.attr("lp-fill"), inherited: inherited.fill, color: el.color)
                nextState.stroke = parsePaint(el.attr("lp-stroke"), inherited: inherited.stroke, color: el.color)
                nextState.strokeWidth = Swift.max(0, float(el.attr("lp-stroke-width"), inherited.strokeWidth))
                nextState.lineCap = SvgLineCap.parse(el.attr("lp-stroke-linecap"), inherited: inherited.lineCap)
                nextState.lineJoin = SvgLineJoin.parse(el.attr("lp-stroke-linejoin"), inherited: inherited.lineJoin)
                nextState.fillRule = SvgFillRule.parse(el.attr("lp-fill-rule"), inherited: inherited.fillRule)
                if el.attr("lp-fill-opacity") != nil {
                    nextState.fillOpacity = clampedUnitFloat(el.attr("lp-fill-opacity"), inherited.fillOpacity)
                }
                if el.attr("lp-stroke-opacity") != nil {
                    nextState.strokeOpacity = clampedUnitFloat(el.attr("lp-stroke-opacity"), inherited.strokeOpacity)
                }

                let localOpacity = clampedUnitFloat(el.attr("lp-opacity"), 1)
                let localTf = SvgAffine2D.parse(el.attr("lp-transform"))
                let worldTf = accumulatedTransform.concatenatingChild(localTf)
                let clipId = parseUrlRef(el.attr("lp-clip-path"))

                if kind == "g" {
                    let groupKids = buildNodes(el.children, inherited: nextState, accumulatedTransform: worldTf)
                    if !groupKids.isEmpty {
                        result.append(
                            .group(
                                opacity: localOpacity,
                                transform: localTf,
                                clipPathId: clipId,
                                children: groupKids
                            )
                        )
                    }
                    continue
                }

                let cmds = leafCommands(kind: kind, attr: el.attr)
                if cmds.isEmpty { continue }

                // SVG `<line>` has no interior fill area.
                let resolvedFill: SvgPaint = (kind == "line") ? .none : nextState.fill

                let styled = SvgStyledShape(
                    commands: cmds,
                    fill: resolvedFill,
                    stroke: nextState.stroke,
                    strokeWidth: nextState.strokeWidth,
                    lineCap: nextState.lineCap,
                    lineJoin: nextState.lineJoin,
                    fillRule: nextState.fillRule,
                    opacity: localOpacity,
                    fillOpacity: nextState.fillOpacity,
                    strokeOpacity: nextState.strokeOpacity,
                    transform: localTf,
                    clipPathId: clipId
                )
                result.append(.shape(styled))

                let flatFill = resolvedFill.solidColor.map {
                    multiplyAlpha($0, factor: nextState.fillOpacity * localOpacity)
                }
                let flatStroke = nextState.stroke.solidColor.map {
                    multiplyAlpha($0, factor: nextState.strokeOpacity * localOpacity)
                }
                flatShapes.append(
                    SvgShape(
                        commands: worldTf.apply(to: cmds),
                        fill: flatFill,
                        stroke: flatStroke,
                        strokeWidth: nextState.strokeWidth
                    )
                )
            }
            return result
        }

        let nodes = buildNodes(children, inherited: rootState, accumulatedTransform: .identity)
        return SvgScene(
            viewBox: viewBox,
            shapes: flatShapes,
            rootOpacity: rootOpacity,
            rootClipPathId: rootClip,
            gradients: gradients,
            clipPaths: clipPaths,
            nodes: nodes
        )
    }
}

private extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        Swift.min(Swift.max(self, range.lowerBound), range.upperBound)
    }
}

#if canImport(CoreGraphics)
extension SvgScene {
    /// `CGPath` for `commands` mapped through `scale` + `(tx, ty)` (viewBox -> view coordinates).
    public static func cgPath(_ commands: [SvgPathCommand], scale: CGFloat = 1, tx: CGFloat = 0, ty: CGFloat = 0) -> CGPath {
        let p = CGMutablePath()
        var open = false
        func pt(_ x: Float, _ y: Float) -> CGPoint {
            CGPoint(x: CGFloat(x) * scale + tx, y: CGFloat(y) * scale + ty)
        }
        for c in commands {
            switch c {
            case let .move(x, y):
                p.move(to: pt(x, y))
                open = true
            case let .line(x, y):
                if !open { p.move(to: pt(x, y)); open = true } else { p.addLine(to: pt(x, y)) }
            case let .cubic(x1, y1, x2, y2, x, y):
                if !open { p.move(to: pt(x1, y1)); open = true }
                p.addCurve(to: pt(x, y), control1: pt(x1, y1), control2: pt(x2, y2))
            case let .quad(x1, y1, x, y):
                if !open { p.move(to: pt(x1, y1)); open = true }
                p.addQuadCurve(to: pt(x, y), control: pt(x1, y1))
            case .close:
                if open { p.closeSubpath() }
            }
        }
        return p
    }

    private static func makeCGColor(_ argb: UInt32, opacityMultiplier: Float = 1.0) -> CGColor {
        let a = CGFloat(Float((argb >> 24) & 0xFF) / 255.0 * Swift.max(0, Swift.min(1, opacityMultiplier)))
        let r = CGFloat(Float((argb >> 16) & 0xFF) / 255.0)
        let g = CGFloat(Float((argb >> 8) & 0xFF) / 255.0)
        let b = CGFloat(Float(argb & 0xFF) / 255.0)
        return CGColor(srgbRed: r, green: g, blue: b, alpha: a)
    }

    private static func cgLineCap(_ cap: SvgLineCap) -> CGLineCap {
        switch cap {
        case .butt: return .butt
        case .round: return .round
        case .square: return .square
        }
    }

    private static func cgLineJoin(_ join: SvgLineJoin) -> CGLineJoin {
        switch join {
        case .miter: return .miter
        case .round: return .round
        case .bevel: return .bevel
        }
    }

    /// Rasterizes this `SvgScene` into a crisp Retina `CGImage` for `CALayer.contents` on iOS and macOS.
    public func rasterizeToCGImage(size: CGSize, scale: CGFloat) -> CGImage? {
        let safeScale = Swift.max(1.0, scale)
        let pxW = Int(ceil(size.width * safeScale))
        let pxH = Int(ceil(size.height * safeScale))
        guard pxW > 0, pxH > 0 else { return nil }

        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        guard let ctx = CGContext(
            data: nil,
            width: pxW,
            height: pxH,
            bitsPerComponent: 8,
            bytesPerRow: pxW * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }

        ctx.clear(CGRect(x: 0, y: 0, width: pxW, height: pxH))
        ctx.translateBy(x: 0, y: CGFloat(pxH))
        ctx.scaleBy(x: safeScale, y: -safeScale)
        ctx.setShouldAntialias(true)
        ctx.setAllowsAntialiasing(true)

        drawTopDown(in: ctx, content: CGRect(origin: .zero, size: size))
        return ctx.makeImage()
    }

    /// Draws the complete scene into a top-down (`+y` downward) CoreGraphics context within `content`.
    public func drawTopDown(in ctx: CGContext, content: CGRect) {
        guard content.width > 0, content.height > 0, !nodes.isEmpty else { return }
        let fit = viewBox.fit(
            x: Float(content.origin.x),
            y: Float(content.origin.y),
            w: Float(content.width),
            h: Float(content.height)
        )
        guard fit.scale > 0 else { return }

        ctx.saveGState()
        defer { ctx.restoreGState() }

        let rootLayerNeeded = rootOpacity < 0.9999
        if rootLayerNeeded {
            ctx.setAlpha(CGFloat(rootOpacity))
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        }
        defer {
            if rootLayerNeeded {
                ctx.endTransparencyLayer()
            }
        }

        // Map viewBox coordinates -> `content` coordinates
        ctx.translateBy(x: CGFloat(fit.tx), y: CGFloat(fit.ty))
        ctx.scaleBy(x: CGFloat(fit.scale), y: CGFloat(fit.scale))

        if let rootClipId = rootClipPathId, let clipDef = clipPaths[rootClipId] {
            let vbBox = CGRect(
                x: CGFloat(viewBox.minX),
                y: CGFloat(viewBox.minY),
                width: CGFloat(viewBox.width),
                height: CGFloat(viewBox.height)
            )
            applyClip(clipDef, targetBounds: vbBox, in: ctx)
        }

        for node in nodes {
            drawNode(node, in: ctx)
        }
    }

    private func applyClip(_ clipDef: SvgClipPathDef, targetBounds: CGRect, in ctx: CGContext) {
        guard !clipDef.commands.isEmpty else { return }
        var tf = clipDef.transform.cgAffineTransform
        if clipDef.units == .objectBoundingBox {
            let bboxTf = CGAffineTransform(
                a: targetBounds.width,
                b: 0,
                c: 0,
                d: targetBounds.height,
                tx: targetBounds.minX,
                ty: targetBounds.minY
            )
            tf = tf.concatenating(bboxTf)
        }
        let basePath = Self.cgPath(clipDef.commands)
        guard let transformed = basePath.copy(using: &tf) else { return }
        ctx.addPath(transformed)
        if clipDef.clipRule == .evenodd {
            ctx.clip(using: .evenOdd)
        } else {
            ctx.clip(using: .winding)
        }
    }

    private func drawGradient(
        _ gradDef: SvgGradientDef,
        clipTo targetPath: CGPath,
        fillRule: CGPathFillRule,
        opacityMultiplier: Float,
        in ctx: CGContext
    ) {
        let stops: [SvgGradientStop]
        switch gradDef {
        case let .linear(_, _, _, _, _, _, _, s): stops = s
        case let .radial(_, _, _, _, _, _, _, _, s): stops = s
        }
        guard !stops.isEmpty else { return }
        if stops.count == 1 {
            ctx.saveGState()
            ctx.addPath(targetPath)
            ctx.setFillColor(Self.makeCGColor(stops[0].argb, opacityMultiplier: opacityMultiplier))
            ctx.fillPath(using: fillRule)
            ctx.restoreGState()
            return
        }

        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let cgColors = stops.map { Self.makeCGColor($0.argb, opacityMultiplier: opacityMultiplier) } as CFArray
        var locations = stops.map { CGFloat($0.offset) }
        guard let cgGradient = CGGradient(colorsSpace: colorSpace, colors: cgColors, locations: &locations) else {
            return
        }

        let bbox = targetPath.boundingBoxOfPath
        ctx.saveGState()
        defer { ctx.restoreGState() }

        ctx.addPath(targetPath)
        ctx.clip(using: fillRule)

        switch gradDef {
        case let .linear(_, x1, y1, x2, y2, units, gradTf, _):
            if units == .objectBoundingBox {
                guard bbox.width > 0 || bbox.height > 0 else { return }
                let w = bbox.width > 0 ? bbox.width : 1
                let h = bbox.height > 0 ? bbox.height : 1
                ctx.translateBy(x: bbox.minX, y: bbox.minY)
                ctx.scaleBy(x: w, y: h)
            }
            if !gradTf.isIdentity {
                ctx.concatenate(gradTf.cgAffineTransform)
            }
            ctx.drawLinearGradient(
                cgGradient,
                start: CGPoint(x: CGFloat(x1), y: CGFloat(y1)),
                end: CGPoint(x: CGFloat(x2), y: CGFloat(y2)),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )

        case let .radial(_, cx, cy, r, fx, fy, units, gradTf, _):
            if units == .objectBoundingBox {
                guard bbox.width > 0, bbox.height > 0 else { return }
                ctx.translateBy(x: bbox.minX, y: bbox.minY)
                ctx.scaleBy(x: bbox.width, y: bbox.height)
            }
            if !gradTf.isIdentity {
                ctx.concatenate(gradTf.cgAffineTransform)
            }
            ctx.drawRadialGradient(
                cgGradient,
                startCenter: CGPoint(x: CGFloat(fx), y: CGFloat(fy)),
                startRadius: 0,
                endCenter: CGPoint(x: CGFloat(cx), y: CGFloat(cy)),
                endRadius: CGFloat(Swift.max(0, r)),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
        }
    }

    private func drawNode(_ node: SvgRenderNode, in ctx: CGContext) {
        switch node {
        case let .group(opacity, transform, clipPathId, children):
            if opacity <= 0 { return }
            ctx.saveGState()
            defer { ctx.restoreGState() }

            if !transform.isIdentity {
                ctx.concatenate(transform.cgAffineTransform)
            }
            if let clipId = clipPathId, let clipDef = clipPaths[clipId] {
                let vbBox = CGRect(
                    x: CGFloat(viewBox.minX),
                    y: CGFloat(viewBox.minY),
                    width: CGFloat(viewBox.width),
                    height: CGFloat(viewBox.height)
                )
                applyClip(clipDef, targetBounds: vbBox, in: ctx)
            }

            let needsLayer = opacity < 0.9999
            if needsLayer {
                ctx.setAlpha(CGFloat(opacity))
                ctx.beginTransparencyLayer(auxiliaryInfo: nil)
            }
            for child in children {
                drawNode(child, in: ctx)
            }
            if needsLayer {
                ctx.endTransparencyLayer()
            }

        case let .shape(s):
            if s.opacity <= 0 { return }
            ctx.saveGState()
            defer { ctx.restoreGState() }

            if !s.transform.isIdentity {
                ctx.concatenate(s.transform.cgAffineTransform)
            }

            let path = Self.cgPath(s.commands)
            if let clipId = s.clipPathId, let clipDef = clipPaths[clipId] {
                applyClip(clipDef, targetBounds: path.boundingBoxOfPath, in: ctx)
            }

            let needsShapeLayer = s.opacity < 0.9999
            if needsShapeLayer {
                ctx.setAlpha(CGFloat(s.opacity))
                ctx.beginTransparencyLayer(auxiliaryInfo: nil)
            }

            let cgRule: CGPathFillRule = (s.fillRule == .evenodd) ? .evenOdd : .winding

            // 1) Fill
            if s.fillOpacity > 0 {
                switch s.fill {
                case .none:
                    break
                case let .solid(argb):
                    if ((argb >> 24) & 0xFF) != 0 {
                        ctx.addPath(path)
                        ctx.setFillColor(Self.makeCGColor(argb, opacityMultiplier: s.fillOpacity))
                        ctx.fillPath(using: cgRule)
                    }
                case let .url(gradId):
                    if let gradDef = gradients[gradId] {
                        drawGradient(gradDef, clipTo: path, fillRule: cgRule, opacityMultiplier: s.fillOpacity, in: ctx)
                    }
                }
            }

            // 2) Stroke
            if s.strokeWidth > 0 && s.strokeOpacity > 0 {
                let cap = Self.cgLineCap(s.lineCap)
                let join = Self.cgLineJoin(s.lineJoin)
                switch s.stroke {
                case .none:
                    break
                case let .solid(argb):
                    if ((argb >> 24) & 0xFF) != 0 {
                        ctx.addPath(path)
                        ctx.setLineWidth(CGFloat(s.strokeWidth))
                        ctx.setLineCap(cap)
                        ctx.setLineJoin(join)
                        ctx.setStrokeColor(Self.makeCGColor(argb, opacityMultiplier: s.strokeOpacity))
                        ctx.strokePath()
                    }
                case let .url(gradId):
                    if let gradDef = gradients[gradId] {
                        let strokedPath = path.copy(
                            strokingWithWidth: CGFloat(s.strokeWidth),
                            lineCap: cap,
                            lineJoin: join,
                            miterLimit: 4.0
                        )
                        drawGradient(gradDef, clipTo: strokedPath, fillRule: .winding, opacityMultiplier: s.strokeOpacity, in: ctx)
                    }
                }
            }

            if needsShapeLayer {
                ctx.endTransparencyLayer()
            }
        }
    }
}
#endif
