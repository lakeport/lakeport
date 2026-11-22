#if canImport(UIKit)
import UIKit
import QuartzCore
import Foundation

/// CoreAnimation (`CAShapeLayer`, `CAGradientLayer`, `CALayer` shadow) & CoreGraphics painter for CSS backgrounds,
/// gradients, overlap-clamped elliptical 8-value corner radii (CSS Backgrounds 3 §5.5), solid/dashed/dotted uniform
/// or per-side borders, and `box-shadow`.
public enum CssLayerDecorations {
    private static let kappa: CGFloat = 0.552284749831
    private static let containerLayerName = "dev.lakeport.css.decoration"

    // MARK: - Color Helpers

    public static func uiColor(_ argb: UInt32) -> UIColor {
        let a = CGFloat((argb >> 24) & 0xFF) / 255.0
        let r = CGFloat((argb >> 16) & 0xFF) / 255.0
        let g = CGFloat((argb >> 8) & 0xFF) / 255.0
        let b = CGFloat(argb & 0xFF) / 255.0
        return UIColor(red: r, green: g, blue: b, alpha: a)
    }

    public static func opaqueCGColor(_ argb: UInt32) -> CGColor {
        let r = CGFloat((argb >> 16) & 0xFF) / 255.0
        let g = CGFloat((argb >> 8) & 0xFF) / 255.0
        let b = CGFloat(argb & 0xFF) / 255.0
        return UIColor(red: r, green: g, blue: b, alpha: 1.0).cgColor
    }

    public static func alphaFraction(_ argb: UInt32) -> Float {
        Float((argb >> 24) & 0xFF) / 255.0
    }

    public static func paints(_ s: ComputedStyle, backgroundColorOverride: UInt32? = nil) -> Bool {
        let bg = backgroundColorOverride ?? s.backgroundColor
        return (bg >> 24) != 0 || s.backgroundImage != nil || s.hasBorder() || !s.boxShadow.isEmpty || s.hasOutline()
    }

    // MARK: - Radii & Rounded Paths (CSS Backgrounds 3 §5.5)

    /// Resolves the 8 corner radii `[tlX, tlY, trX, trY, brX, brY, blX, blY]` in UIKit points with CSS overlap scaling.
    public static func usedRadii(_ s: ComputedStyle, width w: CGFloat, height h: CGFloat) -> [CGFloat] {
        guard w > 0, h > 0, s.radii.count >= 8 else {
            return [0, 0, 0, 0, 0, 0, 0, 0]
        }
        let wf = Float(w)
        let hf = Float(h)
        var r = [CGFloat](repeating: 0, count: 8)
        for i in 0..<8 {
            let basis = (i % 2 == 0) ? wf : hf
            r[i] = CGFloat(max(0, s.radii[i].resolveOrZero(basis, s.fontSize)))
        }
        var f: CGFloat = 1.0
        let top = r[0] + r[2]
        let bottom = r[6] + r[4]
        let left = r[1] + r[7]
        let right = r[3] + r[5]
        if top > w && top > 0 { f = min(f, w / top) }
        if bottom > w && bottom > 0 { f = min(f, w / bottom) }
        if left > h && left > 0 { f = min(f, h / left) }
        if right > h && right > 0 { f = min(f, h / right) }
        if f < 1.0 {
            for i in 0..<8 { r[i] *= f }
        }
        return r
    }

    public static func uniformCircularRadius(_ radii: [CGFloat], tolerance: CGFloat = 0.05) -> CGFloat? {
        guard radii.count == 8 else { return 0 }
        let r0 = radii[0]
        for i in 1..<8 {
            if abs(radii[i] - r0) > tolerance { return nil }
        }
        return r0
    }

    /// Builds an elliptical 8-value rounded rectangle `CGPath` without singular scale transforms.
    public static func roundedRectPath(in rect: CGRect, radii r: [CGFloat]) -> CGPath {
        if rect.width <= 0 || rect.height <= 0 {
            return CGPath(rect: .zero, transform: nil)
        }
        if let uniform = uniformCircularRadius(r) {
            if uniform <= 0 {
                return CGPath(rect: rect, transform: nil)
            }
            let clamped = min(uniform, min(rect.width, rect.height) * 0.5)
            return UIBezierPath(roundedRect: rect, cornerRadius: clamped).cgPath
        }

        let minX = rect.minX
        let minY = rect.minY
        let maxX = rect.maxX
        let maxY = rect.maxY
        let tlX = r[0], tlY = r[1]
        let trX = r[2], trY = r[3]
        let brX = r[4], brY = r[5]
        let blX = r[6], blY = r[7]
        let k = kappa

        let p = CGMutablePath()
        p.move(to: CGPoint(x: minX + tlX, y: minY))
        p.addLine(to: CGPoint(x: maxX - trX, y: minY))
        if trX > 0 || trY > 0 {
            p.addCurve(
                to: CGPoint(x: maxX, y: minY + trY),
                control1: CGPoint(x: maxX - trX * (1 - k), y: minY),
                control2: CGPoint(x: maxX, y: minY + trY * (1 - k))
            )
        }
        p.addLine(to: CGPoint(x: maxX, y: maxY - brY))
        if brX > 0 || brY > 0 {
            p.addCurve(
                to: CGPoint(x: maxX - brX, y: maxY),
                control1: CGPoint(x: maxX, y: maxY - brY * (1 - k)),
                control2: CGPoint(x: maxX - brX * (1 - k), y: maxY)
            )
        }
        p.addLine(to: CGPoint(x: minX + blX, y: maxY))
        if blX > 0 || blY > 0 {
            p.addCurve(
                to: CGPoint(x: minX, y: maxY - blY),
                control1: CGPoint(x: minX + blX * (1 - k), y: maxY),
                control2: CGPoint(x: minX, y: maxY - blY * (1 - k))
            )
        }
        p.addLine(to: CGPoint(x: minX, y: minY + tlY))
        if tlX > 0 || tlY > 0 {
            p.addCurve(
                to: CGPoint(x: minX + tlX, y: minY),
                control1: CGPoint(x: minX, y: minY + tlY * (1 - k)),
                control2: CGPoint(x: minX + tlX * (1 - k), y: minY)
            )
        }
        p.closeSubpath()
        return p
    }

    // MARK: - Gradient Stops & Geometry

    public static func resolvedGradientStops(_ g: CssGradient, lineLength: CGFloat) -> (colors: [CGColor], locations: [NSNumber]) {
        let stops = g.stops
        if stops.isEmpty {
            return ([], [])
        }
        if stops.count == 1 {
            let c = uiColor(stops[0].color).cgColor
            return ([c, c], [0.0, 1.0])
        }
        let offs = g.offsets(Float(max(1.0, lineLength)))
        let colors = stops.map { uiColor($0.color).cgColor }
        let locations = offs.map { NSNumber(value: Double(max(0.0, min(1.0, $0)))) }
        return (colors, locations)
    }

    public static func linearGradientPoints(angleDeg: Float) -> (start: CGPoint, end: CGPoint) {
        let rad = Double(angleDeg) * .pi / 180.0
        let vx = sin(rad)
        let vy = -cos(rad)
        let len = abs(vx) + abs(vy)
        let hx = vx * len * 0.5
        let hy = vy * len * 0.5
        return (
            start: CGPoint(x: 0.5 - hx, y: 0.5 - hy),
            end: CGPoint(x: 0.5 + hx, y: 0.5 + hy)
        )
    }

    // MARK: - Native Fast-Path Check

    public static func isNativeLayerExpressible(
        _ s: ComputedStyle,
        bounds: CGRect,
        backgroundColorOverride: UInt32? = nil
    ) -> Bool {
        if backgroundColorOverride == nil && s.backgroundImage != nil {
            return false
        }
        if s.hasOutline() {
            return false
        }
        let outerShadows = s.boxShadow.filter { !$0.inset && ($0.color >> 24) != 0 }
        let insetShadows = s.boxShadow.filter { $0.inset && ($0.color >> 24) != 0 }
        if outerShadows.count > 1 || !insetShadows.isEmpty {
            return false
        }
        let radii = usedRadii(s, width: bounds.width, height: bounds.height)
        guard uniformCircularRadius(radii) != nil else {
            return false
        }
        if !s.hasBorder() {
            return true
        }
        return s.uniformBorder() && s.borderTopStyle == ComputedStyle.BS_SOLID
    }

    // MARK: - Applying Decorations to a UIView / CALayer

    private static let outlineLayerName = "dev.lakeport.css.outline"

    public static func clear(from view: UIView) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        removeContainerLayer(from: view.layer)
        removeOutlineLayer(from: view.layer)
        view.layer.backgroundColor = nil
        view.layer.borderWidth = 0
        view.layer.borderColor = nil
        view.layer.cornerRadius = 0
        clearShadow(on: view.layer)
        CATransaction.commit()
    }

    public static func apply(
        to view: UIView,
        style s: ComputedStyle,
        bounds: CGRect,
        backgroundColorOverride: UInt32? = nil,
        allowsSublayers: Bool = true
    ) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        let w = max(0, bounds.width)
        let h = max(0, bounds.height)
        let radii = usedRadii(s, width: w, height: h)
        let bgArgb = backgroundColorOverride ?? s.backgroundColor
        let effectiveGradient = backgroundColorOverride == nil ? s.backgroundImage : nil
        let boxRect = CGRect(x: 0, y: 0, width: w, height: h)

        let outerShadows = s.boxShadow.filter { !$0.inset && ($0.color >> 24) != 0 }
        let insetShadows = s.boxShadow.filter { $0.inset && ($0.color >> 24) != 0 }
        let needsMultiShadowLayers = outerShadows.count > 1 || !insetShadows.isEmpty

        if needsMultiShadowLayers {
            clearShadow(on: view.layer)
        } else {
            // Single outer box-shadow on view.layer (when view does not clip to bounds).
            applyShadow(to: view.layer, style: s, bounds: boxRect, radii: radii, clipped: view.clipsToBounds)
        }

        if allowsSublayers && w > 0 && h > 0 && s.hasOutline() {
            applyOutlineLayer(on: view.layer, style: s, boxRect: boxRect, radii: radii)
        } else {
            removeOutlineLayer(from: view.layer)
        }

        // Fast path: native CALayer background + cornerRadius + solid uniform border.
        if effectiveGradient == nil,
           !needsMultiShadowLayers,
           let uniformR = uniformCircularRadius(radii),
           (!s.hasBorder() || (s.uniformBorder() && s.borderTopStyle == ComputedStyle.BS_SOLID)) {
            removeContainerLayer(from: view.layer)
            view.layer.cornerRadius = min(uniformR, min(w, h) * 0.5)
            view.layer.backgroundColor = (bgArgb >> 24) != 0 ? uiColor(bgArgb).cgColor : nil
            if s.hasBorder() && s.borderTop > 0 && (s.borderTopColor >> 24) != 0 {
                view.layer.borderWidth = CGFloat(s.borderTop)
                view.layer.borderColor = uiColor(s.borderTopColor).cgColor
            } else {
                view.layer.borderWidth = 0
                view.layer.borderColor = nil
            }
            return
        }

        // Reset direct layer paint before custom layer/context rendering.
        view.layer.backgroundColor = nil
        view.layer.borderWidth = 0
        view.layer.borderColor = nil
        if let uniformR = uniformCircularRadius(radii) {
            view.layer.cornerRadius = min(uniformR, min(w, h) * 0.5)
        } else {
            view.layer.cornerRadius = 0
        }

        guard allowsSublayers else {
            removeContainerLayer(from: view.layer)
            view.setNeedsDisplay()
            return
        }

        guard w > 0, h > 0, paints(s, backgroundColorOverride: backgroundColorOverride) else {
            removeContainerLayer(from: view.layer)
            return
        }

        let outerPath = roundedRectPath(in: boxRect, radii: radii)
        let container = ensureContainerLayer(on: view.layer, frame: boxRect)
        container.sublayers = nil

        // 0. Multi-layer outer box-shadows (CSS paint order: last shadow painted first, first shadow on top)
        if needsMultiShadowLayers && !view.clipsToBounds {
            for sh in outerShadows.reversed() {
                let shLayer = CALayer()
                shLayer.frame = boxRect
                let spread = CGFloat(sh.spread)
                let shadowRect = boxRect.insetBy(dx: -spread, dy: -spread)
                let shadowRadii = radii.map { max(0, $0 + spread) }
                shLayer.shadowPath = roundedRectPath(in: shadowRect, radii: shadowRadii)
                shLayer.shadowColor = opaqueCGColor(sh.color)
                shLayer.shadowOpacity = alphaFraction(sh.color)
                shLayer.shadowOffset = CGSize(width: CGFloat(sh.offsetX), height: CGFloat(sh.offsetY))
                shLayer.shadowRadius = CGFloat(max(0, sh.blur * 0.5))
                container.addSublayer(shLayer)
            }
        }

        // 1. Solid background fill
        if (bgArgb >> 24) != 0 {
            let bgLayer = CAShapeLayer()
            bgLayer.frame = boxRect
            bgLayer.path = outerPath
            bgLayer.fillColor = uiColor(bgArgb).cgColor
            container.addSublayer(bgLayer)
        }

        // 2. Gradient background fill
        if let g = effectiveGradient, !g.stops.isEmpty {
            let gradLayer = CAGradientLayer()
            gradLayer.frame = boxRect
            let effAngle = g.angleFor(Float(w), Float(h))
            let radAngle = Double(effAngle) * .pi / 180.0
            let cx = CGFloat(max(0, min(1, g.centerX)))
            let cy = CGFloat(max(0, min(1, g.centerY)))
            let rx = max(cx, 1.0 - cx)
            let ry = max(cy, 1.0 - cy)
            let lineLen = g.radial
                ? hypot(w * rx, h * ry)
                : (abs(w * CGFloat(sin(radAngle))) + abs(h * CGFloat(cos(radAngle))))
            let resolved = resolvedGradientStops(g, lineLength: lineLen)
            gradLayer.colors = resolved.colors
            gradLayer.locations = resolved.locations
            if g.radial {
                gradLayer.type = .radial
                gradLayer.startPoint = CGPoint(x: cx, y: cy)
                gradLayer.endPoint = CGPoint(x: cx + rx, y: cy + ry)
            } else {
                gradLayer.type = .axial
                let pts = linearGradientPoints(angleDeg: effAngle)
                gradLayer.startPoint = pts.start
                gradLayer.endPoint = pts.end
            }
            let maskLayer = CAShapeLayer()
            maskLayer.frame = boxRect
            maskLayer.path = outerPath
            gradLayer.mask = maskLayer
            container.addSublayer(gradLayer)
        }

        // 2b. Inset box-shadows (clipped to padding/border box)
        if !insetShadows.isEmpty {
            let insetClip = CALayer()
            insetClip.frame = boxRect
            let clipMask = CAShapeLayer()
            clipMask.frame = boxRect
            clipMask.path = outerPath
            insetClip.mask = clipMask
            for sh in insetShadows.reversed() {
                let spread = CGFloat(sh.spread)
                let holeRect = boxRect.insetBy(dx: spread, dy: spread)
                let holeRadii = radii.map { max(0, $0 - spread) }
                let surround = boxRect.insetBy(dx: -max(w, h) - abs(CGFloat(sh.offsetX)) - CGFloat(sh.blur),
                                               dy: -max(w, h) - abs(CGFloat(sh.offsetY)) - CGFloat(sh.blur))
                let p = CGMutablePath()
                p.addRect(surround)
                if holeRect.width > 0 && holeRect.height > 0 {
                    p.addPath(roundedRectPath(in: holeRect, radii: holeRadii))
                }
                let shLayer = CAShapeLayer()
                shLayer.frame = boxRect
                shLayer.path = p
                shLayer.fillRule = .evenOdd
                shLayer.fillColor = UIColor.clear.cgColor
                shLayer.shadowPath = p
                shLayer.shadowColor = opaqueCGColor(sh.color)
                shLayer.shadowOpacity = alphaFraction(sh.color)
                shLayer.shadowOffset = CGSize(width: CGFloat(sh.offsetX), height: CGFloat(sh.offsetY))
                shLayer.shadowRadius = CGFloat(max(0, sh.blur * 0.5))
                insetClip.addSublayer(shLayer)
            }
            container.addSublayer(insetClip)
        }

        // 3. Borders (uniform dashed/dotted, single-color even-odd ring, or per-side trapezoid-clipped ring)
        let bt = CGFloat(max(0, s.borderTop))
        let br = CGFloat(max(0, s.borderRight))
        let bb = CGFloat(max(0, s.borderBottom))
        let bl = CGFloat(max(0, s.borderLeft))
        guard bt > 0 || br > 0 || bb > 0 || bl > 0 else { return }

        if s.uniformBorder() && (s.borderTopStyle == ComputedStyle.BS_DASHED || s.borderTopStyle == ComputedStyle.BS_DOTTED) {
            let sw = bt
            if sw > 0 && (s.borderTopColor >> 24) != 0 {
                let midRect = boxRect.insetBy(dx: sw * 0.5, dy: sw * 0.5)
                let midRadii = radii.map { max(0, $0 - sw * 0.5) }
                let dashLayer = CAShapeLayer()
                dashLayer.frame = boxRect
                dashLayer.path = roundedRectPath(in: midRect, radii: midRadii)
                dashLayer.fillColor = nil
                dashLayer.strokeColor = uiColor(s.borderTopColor).cgColor
                dashLayer.lineWidth = sw
                let dashLen = Double(s.borderTopStyle == ComputedStyle.BS_DOTTED ? sw : 3.0 * sw)
                dashLayer.lineDashPattern = [NSNumber(value: dashLen), NSNumber(value: dashLen)]
                container.addSublayer(dashLayer)
            }
            return
        }

        let innerRect = CGRect(
            x: boxRect.minX + bl,
            y: boxRect.minY + bt,
            width: max(0, boxRect.width - bl - br),
            height: max(0, boxRect.height - bt - bb)
        )
        let innerRadii: [CGFloat] = [
            max(0, radii[0] - bl), max(0, radii[1] - bt),
            max(0, radii[2] - br), max(0, radii[3] - bt),
            max(0, radii[4] - br), max(0, radii[5] - bb),
            max(0, radii[6] - bl), max(0, radii[7] - bb)
        ]

        let ringPath = CGMutablePath()
        ringPath.addPath(outerPath)
        if innerRect.width > 0 && innerRect.height > 0 {
            ringPath.addPath(roundedRectPath(in: innerRect, radii: innerRadii))
        }

        if let sharedColor = sharedActiveSolidBorderColor(s, bt: bt, br: br, bb: bb, bl: bl) {
            let borderLayer = CAShapeLayer()
            borderLayer.frame = boxRect
            borderLayer.path = ringPath
            borderLayer.fillRule = .evenOdd
            borderLayer.fillColor = uiColor(sharedColor).cgColor
            container.addSublayer(borderLayer)
            return
        }

        // Per-side colors: clip the border ring to each side's corner-mitred trapezoid.
        addBorderSide(
            to: container, boxRect: boxRect, ringPath: ringPath,
            width: bt, style: s.borderTopStyle, color: s.borderTopColor,
            p0: CGPoint(x: boxRect.minX, y: boxRect.minY),
            p1: CGPoint(x: boxRect.maxX, y: boxRect.minY),
            p2: CGPoint(x: innerRect.maxX, y: innerRect.minY),
            p3: CGPoint(x: innerRect.minX, y: innerRect.minY)
        )
        addBorderSide(
            to: container, boxRect: boxRect, ringPath: ringPath,
            width: br, style: s.borderRightStyle, color: s.borderRightColor,
            p0: CGPoint(x: boxRect.maxX, y: boxRect.minY),
            p1: CGPoint(x: boxRect.maxX, y: boxRect.maxY),
            p2: CGPoint(x: innerRect.maxX, y: innerRect.maxY),
            p3: CGPoint(x: innerRect.maxX, y: innerRect.minY)
        )
        addBorderSide(
            to: container, boxRect: boxRect, ringPath: ringPath,
            width: bb, style: s.borderBottomStyle, color: s.borderBottomColor,
            p0: CGPoint(x: boxRect.maxX, y: boxRect.maxY),
            p1: CGPoint(x: boxRect.minX, y: boxRect.maxY),
            p2: CGPoint(x: innerRect.minX, y: innerRect.maxY),
            p3: CGPoint(x: innerRect.maxX, y: innerRect.maxY)
        )
        addBorderSide(
            to: container, boxRect: boxRect, ringPath: ringPath,
            width: bl, style: s.borderLeftStyle, color: s.borderLeftColor,
            p0: CGPoint(x: boxRect.minX, y: boxRect.maxY),
            p1: CGPoint(x: boxRect.minX, y: boxRect.minY),
            p2: CGPoint(x: innerRect.minX, y: innerRect.minY),
            p3: CGPoint(x: innerRect.minX, y: innerRect.maxY)
        )
    }

    // MARK: - CoreGraphics Fallback Drawing (for UILabel backing stores with non-native decorations)

    public static func draw(
        in ctx: CGContext,
        bounds: CGRect,
        style s: ComputedStyle,
        backgroundColorOverride: UInt32? = nil
    ) {
        let w = bounds.width
        let h = bounds.height
        guard w > 0, h > 0 else { return }
        let boxRect = CGRect(x: 0, y: 0, width: w, height: h)
        let radii = usedRadii(s, width: w, height: h)
        let outerPath = roundedRectPath(in: boxRect, radii: radii)
        let bgArgb = backgroundColorOverride ?? s.backgroundColor

        if (bgArgb >> 24) != 0 {
            ctx.saveGState()
            ctx.addPath(outerPath)
            ctx.setFillColor(uiColor(bgArgb).cgColor)
            ctx.fillPath()
            ctx.restoreGState()
        }

        if backgroundColorOverride == nil, let g = s.backgroundImage, !g.stops.isEmpty {
            let effAngle = g.angleFor(Float(w), Float(h))
            let radAngle = Double(effAngle) * .pi / 180.0
            let cx = CGFloat(max(0, min(1, g.centerX)))
            let cy = CGFloat(max(0, min(1, g.centerY)))
            let rx = max(cx, 1.0 - cx)
            let ry = max(cy, 1.0 - cy)
            let lineLen = g.radial
                ? hypot(w * rx, h * ry)
                : (abs(w * CGFloat(sin(radAngle))) + abs(h * CGFloat(cos(radAngle))))
            let resolved = resolvedGradientStops(g, lineLength: lineLen)
            let locs = resolved.locations.map { CGFloat($0.doubleValue) }
            if let cgGrad = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: resolved.colors as CFArray,
                locations: locs
            ) {
                ctx.saveGState()
                ctx.addPath(outerPath)
                ctx.clip()
                if g.radial {
                    let center = CGPoint(x: w * cx, y: h * cy)
                    ctx.drawRadialGradient(
                        cgGrad,
                        startCenter: center, startRadius: 0,
                        endCenter: center, endRadius: max(1.0, hypot(w * rx, h * ry)),
                        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
                    )
                } else {
                    let pts = linearGradientPoints(angleDeg: effAngle)
                    ctx.drawLinearGradient(
                        cgGrad,
                        start: CGPoint(x: pts.start.x * w, y: pts.start.y * h),
                        end: CGPoint(x: pts.end.x * w, y: pts.end.y * h),
                        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
                    )
                }
                ctx.restoreGState()
            }
        }

        let bt = CGFloat(max(0, s.borderTop))
        let br = CGFloat(max(0, s.borderRight))
        let bb = CGFloat(max(0, s.borderBottom))
        let bl = CGFloat(max(0, s.borderLeft))
        guard bt > 0 || br > 0 || bb > 0 || bl > 0 else { return }

        let innerRect = CGRect(
            x: boxRect.minX + bl,
            y: boxRect.minY + bt,
            width: max(0, boxRect.width - bl - br),
            height: max(0, boxRect.height - bt - bb)
        )
        let innerRadii: [CGFloat] = [
            max(0, radii[0] - bl), max(0, radii[1] - bt),
            max(0, radii[2] - br), max(0, radii[3] - bt),
            max(0, radii[4] - br), max(0, radii[5] - bb),
            max(0, radii[6] - bl), max(0, radii[7] - bb)
        ]
        let ringPath = CGMutablePath()
        ringPath.addPath(outerPath)
        if innerRect.width > 0 && innerRect.height > 0 {
            ringPath.addPath(roundedRectPath(in: innerRect, radii: innerRadii))
        }
        if let sharedColor = sharedActiveSolidBorderColor(s, bt: bt, br: br, bb: bb, bl: bl) {
            ctx.saveGState()
            ctx.addPath(ringPath)
            ctx.setFillColor(uiColor(sharedColor).cgColor)
            ctx.fillPath(using: .evenOdd)
            ctx.restoreGState()
        }
    }

    // MARK: - Shadow & Sublayer Helpers

    public static func applyShadow(
        to layer: CALayer,
        style s: ComputedStyle,
        bounds: CGRect,
        radii: [CGFloat],
        clipped: Bool
    ) {
        guard !clipped, bounds.width > 0, bounds.height > 0 else {
            clearShadow(on: layer)
            return
        }
        guard let sh = s.boxShadow.first(where: { !$0.inset && ($0.color >> 24) != 0 }) else {
            clearShadow(on: layer)
            return
        }
        let spread = CGFloat(sh.spread)
        let shadowRect = bounds.insetBy(dx: -spread, dy: -spread)
        let shadowRadii = radii.map { max(0, $0 + spread) }
        layer.shadowPath = roundedRectPath(in: shadowRect, radii: shadowRadii)
        layer.shadowColor = opaqueCGColor(sh.color)
        layer.shadowOpacity = alphaFraction(sh.color)
        layer.shadowOffset = CGSize(width: CGFloat(sh.offsetX), height: CGFloat(sh.offsetY))
        layer.shadowRadius = CGFloat(max(0, sh.blur * 0.5))
    }

    private static func clearShadow(on layer: CALayer) {
        if layer.shadowOpacity != 0 || layer.shadowPath != nil {
            layer.shadowOpacity = 0
            layer.shadowPath = nil
            layer.shadowRadius = 0
            layer.shadowOffset = .zero
        }
    }

    private static func sharedActiveSolidBorderColor(
        _ s: ComputedStyle,
        bt: CGFloat, br: CGFloat, bb: CGFloat, bl: CGFloat
    ) -> UInt32? {
        var activeColor: UInt32?
        let sides: [(CGFloat, Int, UInt32)] = [
            (bt, s.borderTopStyle, s.borderTopColor),
            (br, s.borderRightStyle, s.borderRightColor),
            (bb, s.borderBottomStyle, s.borderBottomColor),
            (bl, s.borderLeftStyle, s.borderLeftColor)
        ]
        for (w, st, col) in sides where w > 0 {
            if st == ComputedStyle.BS_NONE { continue }
            if st != ComputedStyle.BS_SOLID { return nil }
            if let existing = activeColor, existing != col { return nil }
            activeColor = col
        }
        guard let c = activeColor, (c >> 24) != 0 else { return nil }
        return c
    }

    private static func addBorderSide(
        to container: CALayer,
        boxRect: CGRect,
        ringPath: CGPath,
        width: CGFloat,
        style: Int,
        color: UInt32,
        p0: CGPoint, p1: CGPoint, p2: CGPoint, p3: CGPoint
    ) {
        guard width > 0, style != ComputedStyle.BS_NONE, (color >> 24) != 0 else { return }
        let sideLayer = CAShapeLayer()
        sideLayer.frame = boxRect
        sideLayer.path = ringPath
        sideLayer.fillRule = .evenOdd
        sideLayer.fillColor = uiColor(color).cgColor

        let trap = CGMutablePath()
        trap.move(to: p0)
        trap.addLine(to: p1)
        trap.addLine(to: p2)
        trap.addLine(to: p3)
        trap.closeSubpath()

        let mask = CAShapeLayer()
        mask.frame = boxRect
        mask.path = trap
        sideLayer.mask = mask
        container.addSublayer(sideLayer)
    }

    private static func ensureContainerLayer(on host: CALayer, frame: CGRect) -> CALayer {
        if let existing = host.sublayers?.first(where: { $0.name == containerLayerName }) {
            existing.frame = frame
            if host.sublayers?.first !== existing {
                existing.removeFromSuperlayer()
                host.insertSublayer(existing, at: 0)
            }
            return existing
        }
        let c = CALayer()
        c.name = containerLayerName
        c.frame = frame
        c.zPosition = -1000
        host.insertSublayer(c, at: 0)
        return c
    }

    private static func applyOutlineLayer(
        on host: CALayer,
        style s: ComputedStyle,
        boxRect: CGRect,
        radii: [CGFloat]
    ) {
        let ow = CGFloat(max(0, s.outlineWidth))
        guard ow > 0, s.outlineStyle != ComputedStyle.BS_NONE, (s.outlineColor >> 24) != 0 else {
            removeOutlineLayer(from: host)
            return
        }
        let expand = CGFloat(s.outlineOffset) + ow * 0.5
        let outRect = boxRect.insetBy(dx: -expand, dy: -expand)
        guard outRect.width > 0, outRect.height > 0 else {
            removeOutlineLayer(from: host)
            return
        }
        let outRadii = radii.map { max(0, $0 + expand) }
        let ol: CAShapeLayer
        if let existing = host.sublayers?.first(where: { $0.name == outlineLayerName }) as? CAShapeLayer {
            ol = existing
        } else {
            ol = CAShapeLayer()
            ol.name = outlineLayerName
            ol.zPosition = 1000
            host.addSublayer(ol)
        }
        ol.frame = boxRect
        ol.path = roundedRectPath(in: outRect, radii: outRadii)
        ol.fillColor = nil
        ol.strokeColor = uiColor(s.outlineColor).cgColor
        ol.lineWidth = ow
        if s.outlineStyle == ComputedStyle.BS_DASHED || s.outlineStyle == ComputedStyle.BS_DOTTED {
            let dashLen = Double(s.outlineStyle == ComputedStyle.BS_DOTTED ? ow : 3.0 * ow)
            ol.lineDashPattern = [NSNumber(value: dashLen), NSNumber(value: dashLen)]
        } else {
            ol.lineDashPattern = nil
        }
    }

    private static func removeOutlineLayer(from host: CALayer) {
        guard let sublayers = host.sublayers else { return }
        for sub in sublayers where sub.name == outlineLayerName {
            sub.removeFromSuperlayer()
        }
    }

    private static func removeContainerLayer(from host: CALayer) {
        guard let sublayers = host.sublayers else { return }
        for sub in sublayers where sub.name == containerLayerName {
            sub.removeFromSuperlayer()
        }
    }
}
#endif
