#if canImport(CoreText) && canImport(CoreGraphics)
import CLakeportLP2
import CoreGraphics
import CoreText
import Foundation

/// A copied font request. Resolution must use the backend's immutable font
/// environment; changing that environment requires a new NativeTextProvider.
public struct NativeCoreTextFontRequest {
    public let families: String
    public let size: CGFloat
    public let weight: Int
    public let italic: Bool
}

/// Active ::selection highlight specification projected from LpLayoutNode.
public struct NativeTextSelection: Sendable {
    public let startByte: Int32
    public let endByte: Int32
    public let bgColor: LpColor
    public let fgColor: LpColor
    public let shadows: [LpTextShadow]
    public init(startByte: Int32, endByte: Int32, bgColor: LpColor, fgColor: LpColor, shadows: [LpTextShadow]) {
        self.startByte = startByte
        self.endByte = endByte
        self.bgColor = bgColor
        self.fgColor = fgColor
        self.shadows = shadows
    }
}

/// Prepared platform glyph resources. All positions are CSS pixels, with a
/// top-left origin. Shared C, rather than this object, determines box geometry,
/// font scaling, line-height policy, text transformation, cache and rounding.
@MainActor
public final class NativeCoreTextParagraph: NativePaintText {
    fileprivate struct Line {
        let glyphs: CTLine
        let width: CGFloat
        let baseline: CGFloat
        let ascent: CGFloat
        let descent: CGFloat
        let offset: CGFloat
    }
    fileprivate let lines: [Line]
    fileprivate let fontPx: CGFloat
    fileprivate let halfLeading: CGFloat
    fileprivate let lineHeight: CGFloat
    fileprivate let fontAscent: CGFloat
    fileprivate let fontDescent: CGFloat
    fileprivate let ctFont: CTFont
    fileprivate let rawText: String
    public let metrics: LpNativeShapedText
    fileprivate init(lines: [Line], fontPx: CGFloat, halfLeading: CGFloat, lineHeight: CGFloat,
                     fontAscent: CGFloat, fontDescent: CGFloat, ctFont: CTFont,
                     rawText: String, metrics: LpNativeShapedText) {
        self.lines = lines
        self.fontPx = fontPx
        self.halfLeading = halfLeading
        self.lineHeight = lineHeight
        self.fontAscent = fontAscent
        self.fontDescent = fontDescent
        self.ctFont = ctFont
        self.rawText = rawText
        self.metrics = metrics
    }

    private static func cgColor(_ c: LpColor) -> CGColor {
        let a = CGFloat((c >> 24) & 0xFF) / 255.0
        let r = CGFloat((c >> 16) & 0xFF) / 255.0
        let g = CGFloat((c >> 8) & 0xFF) / 255.0
        let b = CGFloat(c & 0xFF) / 255.0
        return CGColor(colorSpace: CGColorSpaceCreateDeviceRGB(), components: [r, g, b, a])!
    }

    private static func utf8ByteToUtf16Offset(_ text: String, byteOffset: Int32) -> Int {
        if byteOffset <= 0 { return 0 }
        let utf8 = text.utf8
        let clamped = min(Int(byteOffset), utf8.count)
        let idx = utf8.index(utf8.startIndex, offsetBy: clamped)
        return text.utf16.distance(from: text.utf16.startIndex, to: idx)
    }

    private func selectionRects(at origin: CGPoint, startByte: Int32, endByte: Int32) -> [CGRect] {
        guard endByte > startByte else { return [] }
        let u16Start = Self.utf8ByteToUtf16Offset(rawText, byteOffset: startByte)
        let u16End = Self.utf8ByteToUtf16Offset(rawText, byteOffset: endByte)
        guard u16End > u16Start else { return [] }
        var rects: [CGRect] = []
        for line in lines {
            let lr = CTLineGetStringRange(line.glyphs)
            guard lr.length > 0 else { continue }
            let r0 = max(u16Start, lr.location)
            let r1 = min(u16End, lr.location + lr.length)
            if r0 < r1 {
                let x0 = origin.x + line.offset + CTLineGetOffsetForStringIndex(line.glyphs, r0, nil)
                let x1 = origin.x + line.offset + CTLineGetOffsetForStringIndex(line.glyphs, r1, nil)
                let rx = min(x0, x1)
                let rw = abs(x1 - x0)
                let fullH = line.ascent + line.descent + 2 * halfLeading
                let ry = fullH > 0 ? (origin.y + line.baseline - line.ascent - halfLeading) : (origin.y + line.baseline - line.ascent)
                let rh = fullH > 0 ? fullH : (line.ascent + line.descent)
                if rw > 0, rh > 0 {
                    rects.append(CGRect(x: rx, y: ry, width: rw, height: rh))
                }
            }
        }
        return rects
    }

    private static func drawDecorationStroke(
        in context: CGContext,
        x0: CGFloat,
        yTop: CGFloat,
        width: CGFloat,
        thick: CGFloat,
        style: LpTextDecorationStyle,
        doubleDir: Int,
        color: CGColor
    ) {
        guard width > 0.25, thick > 0.05 else { return }
        if style == LP_TDS_SOLID {
            context.setFillColor(color)
            context.fill(CGRect(x: x0, y: yTop, width: width, height: thick))
            return
        }
        if style == LP_TDS_DOUBLE {
            let gap = max(1.0, thick * 0.33)
            let y2 = yTop + CGFloat(doubleDir) * (thick + gap)
            context.setFillColor(color)
            context.fill(CGRect(x: x0, y: yTop, width: width, height: thick))
            context.fill(CGRect(x: x0, y: y2, width: width, height: thick))
            return
        }
        if style == LP_TDS_DASHED || style == LP_TDS_DOTTED {
            let dashLen = (style == LP_TDS_DASHED) ? (thick * 2.0) : thick
            let ym = yTop + thick * 0.5
            context.saveGState()
            context.setStrokeColor(color)
            context.setLineWidth(thick)
            context.setLineCap(.butt)
            context.setLineDash(phase: 0, lengths: [dashLen, thick])
            context.move(to: CGPoint(x: x0, y: ym))
            context.addLine(to: CGPoint(x: x0 + width, y: ym))
            context.strokePath()
            context.restoreGState()
            return
        }
        if style == LP_TDS_WAVY {
            let amp = max(1.5, thick)
            let halfP = max(3.0, thick * 2.25)
            let ym = yTop + thick * 0.5
            context.saveGState()
            context.clip(to: CGRect(x: x0, y: ym - amp - thick, width: width, height: (amp + thick) * 2.0))
            context.setStrokeColor(color)
            context.setLineWidth(thick)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            var xCur = x0 - halfP
            var dir: CGFloat = -1
            context.move(to: CGPoint(x: xCur, y: ym))
            while xCur < x0 + width + halfP {
                let xNext = xCur + halfP
                let cy = ym + dir * amp * 1.35
                context.addCurve(
                    to: CGPoint(x: xNext, y: ym),
                    control1: CGPoint(x: xCur + halfP * 0.33, y: cy),
                    control2: CGPoint(x: xCur + halfP * 0.67, y: cy)
                )
                xCur = xNext
                dir = -dir
            }
            context.strokePath()
            context.restoreGState()
        }
    }

    // Bezier evaluation kept out of the `applyWithBlock` closure below: inlined in the closure,
    // these arithmetic expressions exceed newer Swift type-checkers' time limit.
    private static func quadPoint(_ p0: CGPoint, _ c: CGPoint, _ p1: CGPoint, _ t: CGFloat) -> CGPoint {
        let mt: CGFloat = 1.0 - t
        let a: CGFloat = mt * mt
        let b: CGFloat = 2.0 * mt * t
        let d: CGFloat = t * t
        let x: CGFloat = a * p0.x + b * c.x + d * p1.x
        let y: CGFloat = a * p0.y + b * c.y + d * p1.y
        return CGPoint(x: x, y: y)
    }

    private static func cubicPoint(_ p0: CGPoint, _ c1: CGPoint, _ c2: CGPoint, _ p1: CGPoint,
                                   _ t: CGFloat) -> CGPoint {
        let mt: CGFloat = 1.0 - t
        let mt2: CGFloat = mt * mt
        let t2: CGFloat = t * t
        let a: CGFloat = mt2 * mt
        let b: CGFloat = 3.0 * mt2 * t
        let c: CGFloat = 3.0 * mt * t2
        let d: CGFloat = t2 * t
        let x: CGFloat = a * p0.x + b * c1.x + c * c2.x + d * p1.x
        let y: CGFloat = a * p0.y + b * c1.y + c * c2.y + d * p1.y
        return CGPoint(x: x, y: y)
    }

    private static func bandIntersectSegment(
        p0: CGPoint, p1: CGPoint,
        yMin: CGFloat, yMax: CGFloat,
        gxMin: inout CGFloat, gxMax: inout CGFloat
    ) {
        let minY = min(p0.y, p1.y), maxY = max(p0.y, p1.y)
        if maxY < yMin || minY > yMax { return }
        let dy = p1.y - p0.y
        if abs(dy) < 1e-6 {
            gxMin = min(gxMin, min(p0.x, p1.x))
            gxMax = max(gxMax, max(p0.x, p1.x))
            return
        }
        var t0 = (yMin - p0.y) / dy
        var t1 = (yMax - p0.y) / dy
        if t0 > t1 { swap(&t0, &t1) }
        t0 = max(0, t0)
        t1 = min(1, t1)
        if t1 < t0 { return }
        let x0 = p0.x + (p1.x - p0.x) * t0
        let x1 = p0.x + (p1.x - p0.x) * t1
        gxMin = min(gxMin, min(x0, x1))
        gxMax = max(gxMax, max(x0, x1))
    }

    private func collectLineSkipInk(
        line: CTLine,
        lineOriginX: CGFloat,
        baselineY: CGFloat,
        strokeYTop: CGFloat,
        thick: CGFloat
    ) -> [LpSpan1D] {
        let bandYMin = strokeYTop - 0.5
        let bandYMax = strokeYTop + thick + 0.5
        let gap = max(1.0, thick * 0.65)
        let runs = CTLineGetGlyphRuns(line)
        let runCount = CFArrayGetCount(runs)
        var skips: [LpSpan1D] = []
        skips.reserveCapacity(16)
        let fontKeyPtr = Unmanaged.passUnretained(kCTFontAttributeName).toOpaque()
        for ri in 0..<runCount {
            let run = unsafeBitCast(CFArrayGetValueAtIndex(runs, ri), to: CTRun.self)
            let gCount = CTRunGetGlyphCount(run)
            if gCount <= 0 { continue }
            var runFont = ctFont
            let attrs = CTRunGetAttributes(run)
            if let rawFont = CFDictionaryGetValue(attrs, fontKeyPtr) {
                runFont = Unmanaged<CTFont>.fromOpaque(rawFont).takeUnretainedValue()
            }
            var glyphs = [CGGlyph](repeating: 0, count: gCount)
            var positions = [CGPoint](repeating: .zero, count: gCount)
            let rng = CFRange(location: 0, length: gCount)
            CTRunGetGlyphs(run, rng, &glyphs)
            CTRunGetPositions(run, rng, &positions)
            for gi in 0..<gCount {
                if skips.count >= 64 { break }
                var g = glyphs[gi]
                var bbox = CGRect.zero
                _ = CTFontGetBoundingRectsForGlyphs(runFont, .horizontal, &g, &bbox, 1)
                if bbox.isEmpty { continue }
                let gBaseY = baselineY - positions[gi].y
                let localYMin = gBaseY - bandYMax
                let localYMax = gBaseY - bandYMin
                if bbox.maxY < localYMin || bbox.minY > localYMax { continue }
                guard let path = CTFontCreatePathForGlyph(runFont, g, nil) else { continue }
                var gxMin = CGFloat.greatestFiniteMagnitude
                var gxMax = -CGFloat.greatestFiniteMagnitude
                var cur = CGPoint.zero
                var subStart = CGPoint.zero
                path.applyWithBlock { (elemPtr: UnsafePointer<CGPathElement>) in
                    let elem = elemPtr.pointee
                    switch elem.type {
                    case .moveToPoint:
                        cur = elem.points[0]
                        subStart = cur
                    case .addLineToPoint:
                        let p1 = elem.points[0]
                        Self.bandIntersectSegment(p0: cur, p1: p1, yMin: localYMin, yMax: localYMax,
                                                  gxMin: &gxMin, gxMax: &gxMax)
                        cur = p1
                    case .addQuadCurveToPoint:
                        let c: CGPoint = elem.points[0]
                        let p1: CGPoint = elem.points[1]
                        var prev = cur
                        for s in 1...6 {
                            let q: CGPoint = Self.quadPoint(cur, c, p1, CGFloat(s) / 6.0)
                            Self.bandIntersectSegment(p0: prev, p1: q, yMin: localYMin, yMax: localYMax,
                                                      gxMin: &gxMin, gxMax: &gxMax)
                            prev = q
                        }
                        cur = p1
                    case .addCurveToPoint:
                        let c1: CGPoint = elem.points[0]
                        let c2: CGPoint = elem.points[1]
                        let p1: CGPoint = elem.points[2]
                        var prev = cur
                        for s in 1...8 {
                            let q: CGPoint = Self.cubicPoint(cur, c1, c2, p1, CGFloat(s) / 8.0)
                            Self.bandIntersectSegment(p0: prev, p1: q, yMin: localYMin, yMax: localYMax,
                                                      gxMin: &gxMin, gxMax: &gxMax)
                            prev = q
                        }
                        cur = p1
                    case .closeSubpath:
                        Self.bandIntersectSegment(p0: cur, p1: subStart, yMin: localYMin, yMax: localYMax,
                                                  gxMin: &gxMin, gxMax: &gxMax)
                        cur = subStart
                    @unknown default:
                        break
                    }
                }
                if gxMin <= gxMax {
                    let gxBase = lineOriginX + positions[gi].x
                    skips.append(LpSpan1D(x0: Float(gxBase + gxMin - gap), x1: Float(gxBase + gxMax + gap)))
                }
            }
        }
        return skips
    }

    private func drawDecorations(
        in context: CGContext,
        at origin: CGPoint,
        style: LpComputedStyle,
        maskFilter: UInt8,
        color: LpColor,
        ulLocalOver: Bool = false
    ) {
        let tdEff = (style.decorations_in_effect != 0 ? style.decorations_in_effect : style.text_decoration) & maskFilter
        guard tdEff != 0, ((color >> 24) & 0xFF) != 0 else { return }
        let tdStyle = style.decorations_in_effect != 0 ? style.decorations_style_in_effect : style.text_decoration_style
        let tdTKind = style.decorations_in_effect != 0 ? style.decorations_thickness_kind_in_effect : style.text_decoration_thickness_kind
        let tdTLen = style.decorations_in_effect != 0 ? style.decorations_thickness_in_effect : style.text_decoration_thickness
        var csCopy = style
        let fpx = Float(max(1.0, fontPx))
        let ctThick = CTFontGetUnderlineThickness(ctFont)
        let fontUThick = (ctThick.isFinite && ctThick > 0.1) ? Float(ctThick) : 0.0
        let ctUPos = -CTFontGetUnderlinePosition(ctFont)
        let fontUPos = (ctUPos.isFinite && ctUPos > 0.1) ? Float(ctUPos) : max(0.5, fpx * 0.08)
        let thick = CGFloat(lp_text_decoration_thickness_px(tdTKind, tdTLen, fpx, fontUThick))
        let doSkipInk = (style.text_decoration_skip_ink != LP_TDSI_NONE)
        let strokeCol = Self.cgColor(color)

        for line in lines {
            guard line.width > 0.25 else { continue }
            let lx = origin.x + line.offset
            let baselineY = origin.y + line.baseline
            let ascent = max(1.0, line.ascent)
            let descent = max(1.0, line.descent)
            let lineTopY = baselineY - ascent
            if (tdEff & UInt8(LP_TD_UNDERLINE)) != 0 {
                let ulY: CGFloat
                let ddir: Int
                if ulLocalOver {
                    let uOff = CGFloat(lp_text_underline_offset_px(&csCopy, fpx, 0.0))
                    ulY = lineTopY - thick - uOff
                    ddir = -1
                } else {
                    ulY = CGFloat(lp_text_underline_y_px(&csCopy, Float(baselineY), Float(descent),
                                                         fpx, max(0.5, fpx * 0.03), fontUPos))
                    ddir = 1
                }
                if doSkipInk {
                    let skips = collectLineSkipInk(line: line.glyphs, lineOriginX: lx, baselineY: baselineY,
                                                   strokeYTop: ulY, thick: thick)
                    var segs = [LpSpan1D](repeating: LpSpan1D(x0: 0, x1: 0), count: 64)
                    let nseg = skips.withUnsafeBufferPointer { sb in
                        lp_skip_ink_subtract(Float(lx), Float(lx + line.width), sb.baseAddress, sb.count, &segs, segs.count)
                    }
                    for si in 0..<nseg {
                        Self.drawDecorationStroke(in: context, x0: CGFloat(segs[si].x0), yTop: ulY,
                                                  width: CGFloat(segs[si].x1 - segs[si].x0), thick: thick,
                                                  style: tdStyle, doubleDir: ddir, color: strokeCol)
                    }
                } else {
                    Self.drawDecorationStroke(in: context, x0: lx, yTop: ulY,
                                              width: line.width, thick: thick, style: tdStyle, doubleDir: ddir, color: strokeCol)
                }
            }
            if (tdEff & UInt8(LP_TD_OVERLINE)) != 0 {
                let ovY = lineTopY - thick
                if doSkipInk {
                    let skips = collectLineSkipInk(line: line.glyphs, lineOriginX: lx, baselineY: baselineY,
                                                   strokeYTop: ovY, thick: thick)
                    var segs = [LpSpan1D](repeating: LpSpan1D(x0: 0, x1: 0), count: 64)
                    let nseg = skips.withUnsafeBufferPointer { sb in
                        lp_skip_ink_subtract(Float(lx), Float(lx + line.width), sb.baseAddress, sb.count, &segs, segs.count)
                    }
                    for si in 0..<nseg {
                        Self.drawDecorationStroke(in: context, x0: CGFloat(segs[si].x0), yTop: ovY,
                                                  width: CGFloat(segs[si].x1 - segs[si].x0), thick: thick,
                                                  style: tdStyle, doubleDir: -1, color: strokeCol)
                    }
                } else {
                    Self.drawDecorationStroke(in: context, x0: lx, yTop: ovY,
                                              width: line.width, thick: thick, style: tdStyle, doubleDir: -1, color: strokeCol)
                }
            }
            if (tdEff & UInt8(LP_TD_LINE_THROUGH)) != 0 {
                Self.drawDecorationStroke(in: context, x0: lx, yTop: baselineY - 0.35 * ascent - thick * 0.5,
                                          width: line.width, thick: thick, style: tdStyle, doubleDir: 1, color: strokeCol)
            }
        }
    }

    private func drawTextEmphasis(
        in context: CGContext,
        at origin: CGPoint,
        style: LpComputedStyle,
        color: LpColor,
        isVertical: Bool = false,
        emLocalUnderOverride: Bool? = nil
    ) {
        var csCopy = style
        guard lp_text_emphasis_active(&csCopy), ((color >> 24) & 0xFF) != 0 else { return }
        guard let markC = lp_text_emphasis_mark_utf8(&csCopy, isVertical) else { return }
        let markStr = String(cString: markC)
        guard !markStr.isEmpty else { return }
        let emSize = max(1.0, fontPx * 0.5)
        let emFont = CTFontCreateCopyWithAttributes(ctFont, emSize, nil, nil)
        let emAttrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): emFont,
            NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true
        ]
        let emLine = CTLineCreateWithAttributedString(NSAttributedString(string: markStr, attributes: emAttrs) as CFAttributedString)
        var emAsc: CGFloat = 0, emDsc: CGFloat = 0
        let emW = CGFloat(CTLineGetTypographicBounds(emLine, &emAsc, &emDsc, nil))
        guard emW > 0.1 else { return }
        if emAsc <= 0 { emAsc = emSize * 0.8 }
        let localUnder = emLocalUnderOverride ?? ((style.text_emphasis_position & UInt8(LP_TE_POS_UNDER)) != 0)
        let ns = rawText as NSString
        let totalLen = ns.length

        context.saveGState()
        context.setFillColor(Self.cgColor(color))
        context.translateBy(x: origin.x, y: origin.y)
        context.scaleBy(x: 1, y: -1)
        context.textMatrix = .identity
        for line in lines {
            let lr = CTLineGetStringRange(line.glyphs)
            guard lr.length > 0 else { continue }
            let lineEnd = min(totalLen, lr.location + lr.length)
            let baselineY = line.baseline
            let lineTopY = baselineY - max(1.0, line.ascent)
            let lineBotY = baselineY + max(1.0, line.descent)
            let markBaselineY = localUnder ? (lineBotY + emAsc) : lineTopY
            var u16 = lr.location
            while u16 < lineEnd {
                let seq = ns.rangeOfComposedCharacterSequence(at: u16)
                let nextU16 = min(lineEnd, max(u16 + 1, seq.location + seq.length))
                let cu = ns.character(at: u16)
                var cp = UInt32(cu)
                if cu >= 0xD800 && cu <= 0xDBFF && u16 + 1 < nextU16 {
                    let lo = ns.character(at: u16 + 1)
                    if lo >= 0xDC00 && lo <= 0xDFFF {
                        cp = 0x10000 + ((UInt32(cu - 0xD800) << 10) | UInt32(lo - 0xDC00))
                    }
                }
                if lp_text_emphasis_should_mark_cp(cp) {
                    let x0 = CTLineGetOffsetForStringIndex(line.glyphs, u16, nil)
                    let x1 = CTLineGetOffsetForStringIndex(line.glyphs, nextU16, nil)
                    let cx = line.offset + 0.5 * (x0 + x1)
                    context.textPosition = CGPoint(x: cx - emW * 0.5, y: -markBaselineY)
                    CTLineDraw(emLine, context)
                }
                u16 = nextU16
            }
        }
        context.restoreGState()
    }

    private func drawPass(
        in context: CGContext,
        at origin: CGPoint,
        style: LpComputedStyle,
        glyphColor: LpColor,
        decColor: LpColor,
        emColor: LpColor,
        ulLocalOver: Bool = false,
        emIsVertical: Bool = false,
        emLocalUnderOverride: Bool? = nil
    ) {
        let tdEff = style.decorations_in_effect != 0 ? style.decorations_in_effect : style.text_decoration
        if (tdEff & UInt8(LP_TD_UNDERLINE | LP_TD_OVERLINE)) != 0 {
            drawDecorations(in: context, at: origin, style: style,
                            maskFilter: UInt8(LP_TD_UNDERLINE | LP_TD_OVERLINE), color: decColor,
                            ulLocalOver: ulLocalOver)
        }
        context.saveGState()
        let gc = Self.cgColor(glyphColor)
        context.setFillColor(gc)
        context.setStrokeColor(gc)
        draw(in: context, at: origin)
        context.restoreGState()
        drawTextEmphasis(in: context, at: origin, style: style, color: emColor,
                         isVertical: emIsVertical, emLocalUnderOverride: emLocalUnderOverride)
        if (tdEff & UInt8(LP_TD_LINE_THROUGH)) != 0 {
            drawDecorations(in: context, at: origin, style: style,
                            maskFilter: UInt8(LP_TD_LINE_THROUGH), color: decColor,
                            ulLocalOver: ulLocalOver)
        }
    }

    private func drawShadowLayers(
        in context: CGContext,
        at origin: CGPoint,
        style: LpComputedStyle,
        shadows: [LpTextShadow],
        clipRects: [CGRect]?,
        ulLocalOver: Bool = false,
        emIsVertical: Bool = false,
        emLocalUnderOverride: Bool? = nil
    ) {
        guard !shadows.isEmpty else { return }
        let ctm = context.ctm
        let rawScale = max(hypot(Double(ctm.a), Double(ctm.b)), hypot(Double(ctm.c), Double(ctm.d)))
        let scale = min(8.0, max(1.0, rawScale.isFinite ? rawScale : 1.0))

        var minX: Double = 0, maxX: Double = 0, minY: Double = -Double(fontPx) * 0.5, maxY: Double = Double(fontPx)
        if !lines.isEmpty {
            minX = lines.map { Double($0.offset) }.min() ?? 0
            maxX = lines.map { Double($0.offset + $0.width) }.max() ?? 0
            let firstTop = Double(lines[0].baseline - lines[0].ascent)
            let lastBase = Double(lines[lines.count - 1].baseline)
            minY = min(0, firstTop) - Double(fontPx) * 0.5
            maxY = max(Double(metrics.logical_height_css_px), lastBase + Double(fontPx) * 0.5)
        }
        minX -= Double(fontPx) * 0.25
        maxX += Double(fontPx) * 0.5

        let colorSpace = context.colorSpace ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue

        for sh in shadows.reversed() {
            if ((sh.color >> 24) & 0xFF) == 0 { continue }
            if sh.blur <= 1e-4 {
                context.saveGState()
                if let cr = clipRects, !cr.isEmpty {
                    context.clip(to: cr.map { $0.offsetBy(dx: CGFloat(sh.offset_x), dy: CGFloat(sh.offset_y)) })
                }
                drawPass(in: context,
                         at: CGPoint(x: origin.x + CGFloat(sh.offset_x), y: origin.y + CGFloat(sh.offset_y)),
                         style: style, glyphColor: sh.color, decColor: sh.color, emColor: sh.color,
                         ulLocalOver: ulLocalOver, emIsVertical: emIsVertical, emLocalUnderOverride: emLocalUnderOverride)
                context.restoreGState()
            } else {
                let pad = ceil(Double(sh.blur) * 1.5) + 2.0
                let bx0 = floor(minX - pad)
                let by0 = floor(minY - pad)
                let bw = ceil(maxX + pad) - bx0
                let bh = ceil(maxY + pad) - by0
                let pw = Int(ceil(bw * scale))
                let ph = Int(ceil(bh * scale))
                if pw > 0, ph > 0, pw <= 8192, ph <= 8192, Int64(pw) * Int64(ph) <= 16_000_000,
                   let sctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8,
                                        bytesPerRow: pw * 4, space: colorSpace, bitmapInfo: bitmapInfo),
                   let sdata = sctx.data {
                    sctx.translateBy(x: 0, y: CGFloat(ph))
                    sctx.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))
                    sctx.saveGState()
                    if let cr = clipRects, !cr.isEmpty {
                        sctx.clip(to: cr.map { $0.offsetBy(dx: -origin.x - CGFloat(bx0), dy: -origin.y - CGFloat(by0)) })
                    }
                    drawPass(in: sctx, at: CGPoint(x: CGFloat(-bx0), y: CGFloat(-by0)),
                             style: style, glyphColor: sh.color, decColor: sh.color, emColor: sh.color,
                             ulLocalOver: ulLocalOver, emIsVertical: emIsVertical, emLocalUnderOverride: emLocalUnderOverride)
                    sctx.restoreGState()
                    var fl = LpFilterList()
                    fl.count = 1
                    fl.ops.0.kind = LP_FILTER_BLUR
                    fl.ops.0.amount = sh.blur * 0.5
                    let ptr = sdata.assumingMemoryBound(to: UInt8.self)
                    _ = lp_filter_apply_buffer(&fl, ptr, UInt32(pw), UInt32(ph),
                                               UInt32(sctx.bytesPerRow), LP_FILTER_FMT_BGRA8_PREMUL, scale, false)
                    if let img = sctx.makeImage() {
                        let dstW = CGFloat(Double(pw) / scale)
                        let dstH = CGFloat(Double(ph) / scale)
                        let dstX = origin.x + CGFloat(sh.offset_x) + CGFloat(bx0)
                        let dstY = origin.y + CGFloat(sh.offset_y) + CGFloat(by0)
                        context.saveGState()
                        context.translateBy(x: dstX, y: dstY + dstH)
                        context.scaleBy(x: 1, y: -1)
                        context.draw(img, in: CGRect(origin: .zero, size: CGSize(width: dstW, height: dstH)))
                        context.restoreGState()
                    }
                }
            }
        }
    }

    /// The caller supplies clipping and final frame foreground/opacity. The
    /// paragraph stores no mutable CGContext or borrowed frame/request pointer.
    public func draw(in context: CGContext, at origin: CGPoint) {
        context.saveGState()
        context.translateBy(x: origin.x, y: origin.y)
        context.scaleBy(x: 1, y: -1)
        context.textMatrix = .identity
        for line in lines {
            context.textPosition = CGPoint(x: line.offset, y: -line.baseline)
            CTLineDraw(line.glyphs, context)
        }
        context.restoreGState()
    }

    /// Full CSS Text Decoration Level 4 + text-shadow + ::selection draw pass.
    public func draw(in context: CGContext, at origin: CGPoint, style: LpComputedStyle, color: LpColor,
                     selection: NativeTextSelection? = nil) {
        drawInternal(in: context, at: origin, style: style, color: color, selection: selection,
                     ulLocalOver: false, emIsVertical: false, emLocalUnderOverride: nil)
    }

    private func drawInternal(in context: CGContext, at origin: CGPoint, style: LpComputedStyle, color: LpColor,
                              selection: NativeTextSelection?, ulLocalOver: Bool,
                              emIsVertical: Bool, emLocalUnderOverride: Bool?) {
        let tdCol = style.decorations_in_effect != 0 ? style.decorations_color_in_effect : style.text_decoration_color
        var csCopy = style
        let emCol = lp_text_emphasis_resolve_color(&csCopy, color)
        let selRects: [CGRect] = selection.map { selectionRects(at: origin, startByte: $0.startByte, endByte: $0.endByte) } ?? []

        // 0. Paint ::selection highlight background behind shadows & glyphs.
        if let sel = selection, !selRects.isEmpty, ((sel.bgColor >> 24) & 0xFF) != 0 {
            context.saveGState()
            context.setFillColor(Self.cgColor(sel.bgColor))
            context.fill(selRects)
            context.restoreGState()
        }

        // 1. Paint text-shadow layers (normal + ::selection).
        if style.text_shadow_count > 0 {
            var csShadow = style
            var shadows: [LpTextShadow] = []
            shadows.reserveCapacity(Int(csShadow.text_shadow_count))
            withUnsafePointer(to: &csShadow.text_shadows) { tuplePtr in
                let base = UnsafeRawPointer(tuplePtr).assumingMemoryBound(to: LpTextShadow.self)
                for i in 0..<Int(csShadow.text_shadow_count) {
                    shadows.append(base[i])
                }
            }
            drawShadowLayers(in: context, at: origin, style: style, shadows: shadows, clipRects: nil,
                             ulLocalOver: ulLocalOver, emIsVertical: emIsVertical, emLocalUnderOverride: emLocalUnderOverride)
        }
        if let sel = selection, !selRects.isEmpty, !sel.shadows.isEmpty {
            var noDecStyle = style
            noDecStyle.text_decoration = 0
            noDecStyle.decorations_in_effect = 0
            drawShadowLayers(in: context, at: origin, style: noDecStyle, shadows: sel.shadows, clipRects: selRects,
                             ulLocalOver: ulLocalOver, emIsVertical: emIsVertical, emLocalUnderOverride: emLocalUnderOverride)
        }

        // 2-4. Paint foreground glyphs, emphasis marks & decorations, using exact complementary clips when ::selection alters color.
        if let sel = selection, !selRects.isEmpty, sel.fgColor != color {
            let tdEff = style.decorations_in_effect != 0 ? style.decorations_in_effect : style.text_decoration
            if (tdEff & UInt8(LP_TD_UNDERLINE | LP_TD_OVERLINE)) != 0 {
                drawDecorations(in: context, at: origin, style: style,
                                maskFilter: UInt8(LP_TD_UNDERLINE | LP_TD_OVERLINE), color: tdCol,
                                ulLocalOver: ulLocalOver)
            }
            // Unselected glyphs (even-odd complement of selRects).
            context.saveGState()
            let clipBox = context.boundingBoxOfClipPath
            let path = CGMutablePath()
            path.addRect(clipBox)
            for r in selRects { path.addRect(r) }
            context.addPath(path)
            context.clip(using: .evenOdd)
            context.setFillColor(Self.cgColor(color))
            draw(in: context, at: origin)
            context.restoreGState()
            // Selected glyphs (exact selRects).
            context.saveGState()
            context.clip(to: selRects)
            context.setFillColor(Self.cgColor(sel.fgColor))
            draw(in: context, at: origin)
            context.restoreGState()
            drawTextEmphasis(in: context, at: origin, style: style, color: emCol,
                             isVertical: emIsVertical, emLocalUnderOverride: emLocalUnderOverride)
            if (tdEff & UInt8(LP_TD_LINE_THROUGH)) != 0 {
                drawDecorations(in: context, at: origin, style: style,
                                maskFilter: UInt8(LP_TD_LINE_THROUGH), color: tdCol,
                                ulLocalOver: ulLocalOver)
            }
        } else {
            drawPass(in: context, at: origin, style: style, glyphColor: color, decColor: tdCol, emColor: emCol,
                     ulLocalOver: ulLocalOver, emIsVertical: emIsVertical, emLocalUnderOverride: emLocalUnderOverride)
        }
    }

    private func drawUprightGlyphs(in context: CGContext, availRect: CGRect, style: LpComputedStyle, color: LpColor?) {
        let baseStep = (fontAscent + fontDescent) > 0.5 ? (fontAscent + fontDescent).rounded() : (fontPx * 1.1875).rounded()
        let step = max(1.0, baseStep + CGFloat(style.letter_spacing))
        let colW = lineHeight >= 1.0 ? lineHeight : max(1.0, fontPx)
        let wraps = (style.white_space != LP_WS_NOWRAP && style.white_space != LP_WS_PRE)
        let preserveWs = (style.white_space == LP_WS_PRE || style.white_space == LP_WS_PRE_WRAP ||
                          style.white_space_collapse == LP_WSC_BREAK_SPACES)
        let preserveNl = preserveWs || (style.white_space == LP_WS_PRE_LINE)
        let blockRL = lp_wm_is_block_rl(style.writing_mode)
        let attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): ctFont,
            NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true
        ]
        var csCopy = style
        var emLine: CTLine? = nil
        var emW: CGFloat = 0, emAsc: CGFloat = 0, emDsc: CGFloat = 0
        var emCol: LpColor = 0
        let emWantLeft = (style.text_emphasis_position & UInt8(LP_TE_POS_LEFT)) != 0
        let emWantRight = (style.text_emphasis_position & UInt8(LP_TE_POS_RIGHT)) != 0
        let emRight = emWantRight || !emWantLeft
        if let col = color, lp_text_emphasis_active(&csCopy) {
            emCol = lp_text_emphasis_resolve_color(&csCopy, col)
            if ((emCol >> 24) & 0xFF) != 0, let mc = lp_text_emphasis_mark_utf8(&csCopy, true) {
                let ms = String(cString: mc)
                if !ms.isEmpty {
                    let emSize = max(1.0, fontPx * 0.5)
                    let emFont = CTFontCreateCopyWithAttributes(ctFont, emSize, nil, nil)
                    let emAttrs: [NSAttributedString.Key: Any] = [
                        NSAttributedString.Key(kCTFontAttributeName as String): emFont,
                        NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true
                    ]
                    let ln = CTLineCreateWithAttributedString(NSAttributedString(string: ms, attributes: emAttrs) as CFAttributedString)
                    emW = CGFloat(CTLineGetTypographicBounds(ln, &emAsc, &emDsc, nil))
                    if emW > 0.1 { emLine = ln }
                }
            }
        }
        var colIdx = 0
        var curY: CGFloat = 0
        var prevSpace = !preserveWs
        let scalars = Array(rawText.unicodeScalars)
        let count = scalars.count
        var i = 0
        context.saveGState()
        if let col = color { context.setFillColor(Self.cgColor(col)) }
        while i < count {
            let sc = scalars[i]
            if sc == "\r" { i += 1; continue }
            if sc == "\n" && preserveNl {
                curY = 0; colIdx += 1; prevSpace = !preserveWs; i += 1; continue
            }
            let isWs = (sc == " " || sc == "\t" || sc == "\n" || sc == "\u{000C}")
            if isWs && !preserveWs {
                if prevSpace { i += 1; continue }
                var q = i + 1
                while q < count {
                    let qs = scalars[q]
                    if qs == " " || qs == "\t" || qs == "\n" || qs == "\r" || qs == "\u{000C}" { q += 1 } else { break }
                }
                if q >= count { break }
                prevSpace = true
                i += 1
            } else {
                prevSpace = false
                i += 1
            }
            if wraps && availRect.height > 0.5 && curY > 0 && curY + step > availRect.height + 0.01 {
                curY = 0; colIdx += 1
            }
            if style.line_clamp > 0 && colIdx >= Int(style.line_clamp) { break }
            if !isWs {
                let s = String(sc)
                let ctLine = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: attrs) as CFAttributedString)
                let glyphW = CGFloat(CTLineGetTypographicBounds(ctLine, nil, nil, nil))
                let colX = blockRL ? (availRect.maxX - CGFloat(colIdx + 1) * colW)
                                   : (availRect.minX + CGFloat(colIdx) * colW)
                let gx = colX + (colW - glyphW) * 0.5
                let halfLead = 0.5 * (step - (fontAscent + fontDescent))
                let gy = availRect.minY + curY + halfLead + fontAscent
                context.saveGState()
                context.translateBy(x: gx, y: gy)
                context.scaleBy(x: 1, y: -1)
                context.textMatrix = .identity
                context.textPosition = .zero
                CTLineDraw(ctLine, context)
                context.restoreGState()
                if let emLn = emLine, lp_text_emphasis_should_mark_cp(sc.value) {
                    let mx = emRight ? (colX + colW + 1.0) : (colX - emW - 1.0)
                    let my = availRect.minY + curY + halfLead + (fontAscent + fontDescent - (emAsc + emDsc)) * 0.5 + emAsc
                    context.saveGState()
                    context.setFillColor(Self.cgColor(emCol))
                    context.translateBy(x: mx, y: my)
                    context.scaleBy(x: 1, y: -1)
                    context.textMatrix = .identity
                    context.textPosition = .zero
                    CTLineDraw(emLn, context)
                    context.restoreGState()
                }
            }
            curY += step
        }
        context.restoreGState()
    }

    public func drawVertical(in context: CGContext, availRect: CGRect, style: LpComputedStyle,
                             color: LpColor, selection: NativeTextSelection? = nil) {
        if style.text_combine_upright == LP_TCU_ALL {
            if availRect.width <= 0.5 || availRect.height <= 0.5 { return }
            var styleH = style
            styleH.writing_mode = LP_WM_HORIZONTAL_TB
            styleH.text_orientation = LP_TEXT_ORIENT_MIXED
            styleH.text_combine_upright = LP_TCU_NONE
            let natW: CGFloat = lines.first.map { CGFloat(CTLineGetTypographicBounds($0.glyphs, nil, nil, nil)) } ?? CGFloat(metrics.logical_width_css_px)
            let natH: CGFloat = max(CGFloat(metrics.logical_height_css_px), CGFloat(style.font_size))
            let targetW: CGFloat = max(CGFloat(style.font_size) * 1.1, 1.0)
            let sx: CGFloat = (natW > targetW && natW > 0.5) ? (targetW / natW) : 1.0
            let dx: CGFloat = (availRect.width - natW * sx) * 0.5
            let dy: CGFloat = (availRect.height - natH) * 0.5
            context.saveGState()
            context.translateBy(x: availRect.minX + dx, y: availRect.minY + dy)
            if sx < 0.999 { context.scaleBy(x: sx, y: 1.0) }
            drawInternal(in: context, at: .zero, style: styleH, color: color, selection: selection,
                         ulLocalOver: false, emIsVertical: false, emLocalUnderOverride: nil)
            context.restoreGState()
            return
        }
        if lp_wm_uses_upright(style.writing_mode, style.text_orientation) {
            drawUprightGlyphs(in: context, availRect: availRect, style: style, color: color)
            return
        }
        if availRect.width <= 0.5 || availRect.height <= 0.5 { return }
        let tup = style.text_underline_position
        let isSidewaysLr = (style.writing_mode == LP_WM_SIDEWAYS_LR)
        let wantRight = (tup & UInt8(LP_TUP_RIGHT)) != 0
        let wantLeft = (tup & UInt8(LP_TUP_LEFT)) != 0
        let autoRight = (!wantRight && !wantLeft && (style.writing_mode == LP_WM_VERTICAL_RL || style.writing_mode == LP_WM_VERTICAL_LR))
        let ulLocalOver = isSidewaysLr ? wantLeft : (wantRight || autoRight)
        let emWantLeft = (style.text_emphasis_position & UInt8(LP_TE_POS_LEFT)) != 0
        let emWantRight = (style.text_emphasis_position & UInt8(LP_TE_POS_RIGHT)) != 0
        let emRight = emWantRight || !emWantLeft
        let emLocalUnder = isSidewaysLr ? emRight : !emRight
        var styleH = style
        styleH.writing_mode = LP_WM_HORIZONTAL_TB
        styleH.text_orientation = LP_TEXT_ORIENT_MIXED
        if style.writing_mode == LP_WM_VERTICAL_RL || style.writing_mode == LP_WM_SIDEWAYS_RL {
            context.saveGState()
            context.translateBy(x: availRect.maxX, y: availRect.minY)
            context.rotate(by: .pi * 0.5)
            drawInternal(in: context, at: .zero, style: styleH, color: color, selection: selection,
                         ulLocalOver: ulLocalOver, emIsVertical: true, emLocalUnderOverride: emLocalUnder)
            context.restoreGState()
            return
        }
        if style.writing_mode == LP_WM_SIDEWAYS_LR {
            context.saveGState()
            context.translateBy(x: availRect.minX, y: availRect.maxY)
            context.rotate(by: -.pi * 0.5)
            drawInternal(in: context, at: .zero, style: styleH, color: color, selection: selection,
                         ulLocalOver: ulLocalOver, emIsVertical: true, emLocalUnderOverride: emLocalUnder)
            context.restoreGState()
            return
        }
        /* vertical-lr (mixed/sideways): each line rotated +90 deg CW, lines progress left-to-right. */
        let lh = lineHeight >= 1.0 ? lineHeight : max(1.0, fontPx)
        let nlines = max(1, lines.count)
        if nlines == 1 {
            context.saveGState()
            context.translateBy(x: availRect.minX + lh, y: availRect.minY)
            context.rotate(by: .pi * 0.5)
            drawInternal(in: context, at: .zero, style: styleH, color: color, selection: selection,
                         ulLocalOver: ulLocalOver, emIsVertical: true, emLocalUnderOverride: emLocalUnder)
            context.restoreGState()
        } else {
            for li in 0..<nlines {
                let y0 = CGFloat(li) * lh
                let y1 = y0 + lh
                context.saveGState()
                context.translateBy(x: availRect.minX + y0 + y1, y: availRect.minY)
                context.rotate(by: .pi * 0.5)
                context.clip(to: CGRect(x: -64, y: y0, width: availRect.height + 128, height: lh))
                drawInternal(in: context, at: .zero, style: styleH, color: color, selection: selection,
                             ulLocalOver: ulLocalOver, emIsVertical: true, emLocalUnderOverride: emLocalUnder)
                context.restoreGState()
            }
        }
    }

    public func drawVerticalMask(in context: CGContext, availRect: CGRect, style: LpComputedStyle) {
        if lp_wm_uses_upright(style.writing_mode, style.text_orientation) {
            drawUprightGlyphs(in: context, availRect: availRect, style: style, color: nil)
            return
        }
        if availRect.width <= 0.5 || availRect.height <= 0.5 { return }
        if style.writing_mode == LP_WM_VERTICAL_RL || style.writing_mode == LP_WM_SIDEWAYS_RL {
            context.saveGState()
            context.translateBy(x: availRect.maxX, y: availRect.minY)
            context.rotate(by: .pi * 0.5)
            draw(in: context, at: .zero)
            context.restoreGState()
            return
        }
        if style.writing_mode == LP_WM_SIDEWAYS_LR {
            context.saveGState()
            context.translateBy(x: availRect.minX, y: availRect.maxY)
            context.rotate(by: -.pi * 0.5)
            draw(in: context, at: .zero)
            context.restoreGState()
            return
        }
        let lh = lineHeight >= 1.0 ? lineHeight : max(1.0, fontPx)
        let nlines = max(1, lines.count)
        for li in 0..<nlines {
            let y0 = CGFloat(li) * lh
            let y1 = y0 + lh
            context.saveGState()
            context.translateBy(x: availRect.minX + y0 + y1, y: availRect.minY)
            context.rotate(by: .pi * 0.5)
            if nlines > 1 {
                context.clip(to: CGRect(x: -64, y: y0, width: availRect.height + 128, height: lh))
            }
            draw(in: context, at: .zero)
            context.restoreGState()
        }
    }
}

/// Core Text is the native shaping port, not another CSS or layout engine.
/// Construction is explicit: no legacy Swift cascade/measurer, JavaScript,
/// remote execution, mutable process-global font registration or fake root.
/// Apple API typechecking/execution and paragraph parity remain platform gates.
@MainActor
public final class NativeCoreTextBackend: NativePaintTextBackend {
    public typealias FontResolver = @MainActor @Sendable (NativeCoreTextFontRequest) throws -> CTFont
    public struct Limits: Sendable {
        public var textBytes: Int = 16 * 1024 * 1024
        public var lines: Int = 65_536
        public init() {}
    }
    private final class RegisteredFontFace {
        var desc: LpFontFaceDesc
        let template: CTFont
        let rawSFNT: Data?
        let hasCPAL: Bool

        init?(copying src: LpFontFaceDesc, template: CTFont, rawSFNT: Data?) {
            var d = LpFontFaceDesc()
            lp_font_face_desc_init(&d)
            d.valid = src.valid
            if let fam = src.family {
                d.family = strdup(fam)
                if d.family == nil {
                    lp_font_face_desc_free(&d)
                    return nil
                }
            }
            d.weight_min = src.weight_min
            d.weight_max = src.weight_max
            d.style_kind = src.style_kind
            d.style_auto = src.style_auto
            d.oblique_min_deg = src.oblique_min_deg
            d.oblique_max_deg = src.oblique_max_deg
            d.stretch_min_pct = src.stretch_min_pct
            d.stretch_max_pct = src.stretch_max_pct
            if src.unicode_range_count > 0, let ur = src.unicode_ranges {
                let n = Int(src.unicode_range_count)
                let buf = malloc(n * MemoryLayout<LpUnicodeRange>.stride)?.assumingMemoryBound(to: LpUnicodeRange.self)
                guard let buf else {
                    lp_font_face_desc_free(&d)
                    return nil
                }
                buf.initialize(from: ur, count: n)
                d.unicode_ranges = buf
                d.unicode_range_count = src.unicode_range_count
            }
            d.display = src.display
            d.size_adjust = src.size_adjust
            d.has_ascent_override = src.has_ascent_override
            d.ascent_override = src.ascent_override
            d.has_descent_override = src.has_descent_override
            d.descent_override = src.descent_override
            d.has_line_gap_override = src.has_line_gap_override
            d.line_gap_override = src.line_gap_override
            d.features = src.features
            d.feature_count = src.feature_count
            d.variations = src.variations
            d.variation_count = src.variation_count
            self.desc = d
            self.template = template
            self.rawSFNT = rawSFNT
            if let raw = rawSFNT, raw.count >= 12 {
                self.hasCPAL = raw.withUnsafeBytes { bp -> Bool in
                    guard let ptr = bp.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return false }
                    return lp_font_sfnt_has_cpal(ptr, bp.count)
                }
            } else {
                self.hasCPAL = false
            }
        }

        deinit {
            lp_font_face_desc_free(&desc)
        }
    }

    private struct PaletteCacheKey: Hashable {
        let fontId: String
        let hash: UInt64
    }

    private let resolve: FontResolver
    private let limits: Limits
    private var registeredFaces: [RegisteredFontFace] = []
    private var paletteCGFontCache: [PaletteCacheKey: CGFont] = [:]

    public init(limits: Limits = .init(), resolveFont: @escaping FontResolver) throws {
        guard limits.textBytes > 0, limits.textBytes <= Int(Int32.max), limits.lines > 0,
              limits.lines <= Int(Int32.max) else { throw NativeTextFailure(LP_NATIVE_INVALID_INPUT, "invalid Core Text limits") }
        self.limits = limits; resolve = resolveFont
    }

    private static func matchLocalFont(named name: String) -> CTFont? {
        guard !name.isEmpty else { return nil }
        let keys: [CFString] = [kCTFontNameAttribute, kCTFontDisplayNameAttribute, kCTFontFamilyNameAttribute]
        for key in keys {
            let desc = CTFontDescriptorCreateWithAttributes([key: name as CFString] as CFDictionary)
            guard let matched = CTFontDescriptorCreateMatchingFontDescriptor(desc, nil) else { continue }
            let candidate = CTFontCreateWithFontDescriptor(matched, 16, nil)
            let psName = CTFontCopyPostScriptName(candidate) as String
            let fullName = CTFontCopyFullName(candidate) as String
            let famName = CTFontCopyFamilyName(candidate) as String
            if psName.caseInsensitiveCompare(name) == .orderedSame ||
               fullName.caseInsensitiveCompare(name) == .orderedSame ||
               famName.caseInsensitiveCompare(name) == .orderedSame {
                return candidate
            }
        }
        return nil
    }

    private static func loadFontTemplate(from loaded: LpFontFaceLoadedSrc) -> (CTFont, Data?)? {
        if loaded.is_local {
            guard let cname = loaded.local_name else { return nil }
            guard let matched = matchLocalFont(named: String(cString: cname)) else { return nil }
            return (matched, nil)
        }
        guard let bytes = loaded.bytes, loaded.len > 0 else { return nil }
        let fmt = loaded.format
        if fmt == LP_FONT_FMT_UNSUPPORTED { return nil }
        let data = Data(bytes: bytes, count: loaded.len)
        if let provider = CGDataProvider(data: data as CFData), let cgFont = CGFont(provider) {
            return (CTFontCreateWithGraphicsFont(cgFont, 16, nil, nil), data)
        }
        if fmt == LP_FONT_FMT_WOFF || fmt == LP_FONT_FMT_WOFF2 || fmt == LP_FONT_FMT_TTC {
            if let descriptors = CTFontManagerCreateFontDescriptorsFromData(data as CFData) as? [CTFontDescriptor],
               let first = descriptors.first {
                return (CTFontCreateWithFontDescriptor(first, 16, nil), nil)
            }
        }
        return nil
    }

    private func applyFontPaletteIfNeeded(to font: CTFont, face: RegisteredFontFace?, style: LpComputedStyle, size: Float) -> CTFont {
        guard let spec = style.font_palette_spec else { return font }
        let rawData: Data
        let fontId: String
        if let face {
            guard face.hasCPAL, let raw = face.rawSFNT else { return font }
            rawData = raw
            fontId = "rf:\(ObjectIdentifier(face).hashValue)"
        } else {
            guard CTFontCopyTable(font, CTFontTableTag(kCTFontTableCPAL), []) != nil,
                  let url = CTFontCopyAttribute(font, kCTFontURLAttribute) as? URL,
                  let loaded = try? Data(contentsOf: url), loaded.count >= 12 else {
                return font
            }
            rawData = loaded
            fontId = url.path
        }
        let key = PaletteCacheKey(fontId: fontId, hash: spec.pointee.hash)
        if let cached = paletteCGFontCache[key] {
            return CTFontCreateWithGraphicsFont(cached, CGFloat(size), nil, nil)
        }
        var patchedPtr: UnsafeMutablePointer<UInt8>? = nil
        var patchedLen: Int = 0
        let ok = rawData.withUnsafeBytes { bp -> Bool in
            guard let ptr = bp.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return false }
            return lp_font_sfnt_patch_cpal(ptr, bp.count, spec, &patchedPtr, &patchedLen)
        }
        guard ok, let p = patchedPtr, patchedLen >= 12 else {
            if let p = patchedPtr { free(p) }
            return font
        }
        let patchedData = Data(bytesNoCopy: p, count: patchedLen, deallocator: .free)
        guard let provider = CGDataProvider(data: patchedData as CFData),
              let cgFont = CGFont(provider) else {
            return font
        }
        if paletteCGFontCache.count >= 64 {
            paletteCGFontCache.removeAll(keepingCapacity: true)
        }
        paletteCGFontCache[key] = cgFont
        return CTFontCreateWithGraphicsFont(cgFont, CGFloat(size), nil, nil)
    }

    public func registerFontFaces(css: UnsafePointer<LpCssStylesheet>?, viewport: LpViewport, baseDirectory: URL? = nil) {
        registeredFaces.removeAll(keepingCapacity: true)
        paletteCGFontCache.removeAll(keepingCapacity: true)
        guard let css else { return }
        let count = Int(css.pointee.font_face_count)
        guard count > 0, let facesPtr = css.pointee.font_faces else { return }
        let baseDirStr = baseDirectory?.path
        for i in 0..<count {
            var ff = facesPtr[i]
            guard ff.parsed.valid, ff.parsed.family != nil, ff.parsed.src_count > 0,
                  lpcss_font_face_matches(&ff, viewport) else { continue }
            var loadedTemplate: CTFont?
            var loadedRaw: Data?
            for s in 0..<Int(ff.parsed.src_count) {
                var item = ff.parsed.srcs[s]
                var loaded = LpFontFaceLoadedSrc()
                let ok: Bool
                if let baseDirStr {
                    ok = baseDirStr.withCString { lp_font_face_load_src_item(&item, $0, &loaded) }
                } else {
                    ok = lp_font_face_load_src_item(&item, nil, &loaded)
                }
                if !ok { continue }
                let pair = Self.loadFontTemplate(from: loaded)
                lp_font_face_loaded_src_free(&loaded)
                if let pair {
                    loadedTemplate = pair.0
                    loadedRaw = pair.1
                    break
                }
            }
            if let tmpl = loadedTemplate,
               let entry = RegisteredFontFace(copying: ff.parsed, template: tmpl, rawSFNT: loadedRaw) {
                registeredFaces.append(entry)
            }
        }
    }

    public func registerFontFaces(stylesheet: OpaquePointer?, viewport: LpViewport, baseDirectory: URL? = nil) {
        guard let stylesheet, let css = lp_native_stylesheet_css(stylesheet) else {
            registeredFaces.removeAll(keepingCapacity: true)
            paletteCGFontCache.removeAll(keepingCapacity: true)
            return
        }
        registerFontFaces(css: css, viewport: viewport, baseDirectory: baseDirectory)
    }

    public func registerFontFaces(lpcssData: Data, viewport: NativeViewport, baseDirectory: URL? = nil) {
        registerFontFaces(lpcssData: lpcssData, viewport: viewport.cValue, baseDirectory: baseDirectory)
    }

    public func registerFontFaces(lpcssData: Data, viewport: LpViewport, baseDirectory: URL? = nil) {
        var sheet = LpCssStylesheet()
        var err = [CChar](repeating: 0, count: 256)
        let ok = lpcssData.withUnsafeBytes { raw -> Bool in
            guard let ptr = raw.baseAddress?.assumingMemoryBound(to: UInt8.self), raw.count > 0 else { return false }
            return lpcss_parse(ptr, raw.count, &sheet, &err, err.count)
        }
        if ok {
            withUnsafePointer(to: sheet) { registerFontFaces(css: $0, viewport: viewport, baseDirectory: baseDirectory) }
            lpcss_stylesheet_free(&sheet)
        } else {
            registeredFaces.removeAll(keepingCapacity: true)
            paletteCGFontCache.removeAll(keepingCapacity: true)
        }
    }

    private func matchRegisteredFamily(_ familyName: String, style: LpComputedStyle, codepoint: UInt32) -> Int {
        guard !registeredFaces.isEmpty else { return -1 }
        var ptrs: [UnsafePointer<LpFontFaceDesc>?] = []
        ptrs.reserveCapacity(registeredFaces.count)
        for rf in registeredFaces {
            ptrs.append(withUnsafePointer(to: &rf.desc) { UnsafePointer($0) })
        }
        let idx = familyName.withCString { cstr in
            ptrs.withUnsafeBufferPointer { buf in
                lp_font_face_match_family(buf.baseAddress, nil, buf.count, cstr,
                                          Float(style.font_weight), style.italic, style.font_stretch, codepoint)
            }
        }
        return Int(idx)
    }

    private static func isGenericFamilyName(_ name: String) -> Bool {
        switch name.lowercased() {
        case "sans-serif", "serif", "monospace", "cursive", "fantasy",
             "system-ui", "ui-sans-serif", "ui-serif", "ui-monospace", "ui-rounded",
             "-apple-system", "blinkmacsystemfont":
            return true
        default:
            return false
        }
    }

    private func parseFamilyTokens(_ familyList: String) -> [String] {
        var tokens: [String] = []
        familyList.withCString { cstr in
            var cursor: UnsafePointer<CChar>? = cstr
            var buf = [CChar](repeating: 0, count: 256)
            var quoted = false
            while lp_font_next_family_token(&cursor, &buf, buf.count, &quoted) {
                let tok = buf.withUnsafeBufferPointer { bp -> String in
                    let len = strnlen(bp.baseAddress!, bp.count)
                    let bytes = bp.prefix(len).map { UInt8(bitPattern: $0) }
                    return String(decoding: bytes, as: UTF8.self)
                }
                if !tok.isEmpty { tokens.append(tok) }
            }
        }
        return tokens
    }

    private func styleHasUnicodeRange(_ style: LpComputedStyle) -> Bool {
        guard !registeredFaces.isEmpty, let famPtr = style.font_family else { return false }
        let tokens = parseFamilyTokens(String(cString: famPtr))
        for tok in tokens {
            for rf in registeredFaces where rf.desc.unicode_range_count > 0 {
                if let rFam = rf.desc.family, String(cString: rFam).caseInsensitiveCompare(tok) == .orderedSame {
                    return true
                }
            }
        }
        return false
    }

    private func resolveRegisteredForCodepoint(_ style: LpComputedStyle, size: Float, codepoint: UInt32) throws -> (CTFont, RegisteredFontFace?) {
        let famStr = style.font_family.map { String(cString: $0) } ?? ""
        if !registeredFaces.isEmpty && !famStr.isEmpty {
            let tokens = parseFamilyTokens(famStr)
            var fallbackTokens: [String] = []
            for tok in tokens {
                let anyIdx = matchRegisteredFamily(tok, style: style, codepoint: 0)
                if anyIdx >= 0 {
                    let cpIdx = (codepoint == 0) ? anyIdx : matchRegisteredFamily(tok, style: style, codepoint: codepoint)
                    if cpIdx >= 0 {
                        let rf = registeredFaces[cpIdx]
                        return (buildCTFont(baseFont: rf.template, face: rf, style: style, size: size), rf)
                    }
                    // CSS Fonts 4 §5.2: @font-face shadows any local/system family of the same name.
                    continue
                }
                if Self.isGenericFamilyName(tok) {
                    let baseFont = try resolve(.init(families: tok, size: CGFloat(size),
                                                     weight: Int(style.font_weight), italic: style.italic))
                    return (try applyStyleAttributes(to: baseFont, face: nil, style: style, size: size), nil)
                }
                if let candidate = try? resolve(.init(families: tok, size: CGFloat(size),
                                                      weight: Int(style.font_weight), italic: style.italic)) {
                    let cfam = CTFontCopyFamilyName(candidate) as String
                    let cps = CTFontCopyPostScriptName(candidate) as String
                    if cfam.caseInsensitiveCompare(tok) == .orderedSame ||
                       cps.caseInsensitiveCompare(tok) == .orderedSame {
                        return (try applyStyleAttributes(to: candidate, face: nil, style: style, size: size), nil)
                    }
                }
                fallbackTokens.append(tok)
            }
            let fbFam = fallbackTokens.joined(separator: ", ")
            let baseFont = try resolve(.init(families: fbFam, size: CGFloat(size),
                                             weight: Int(style.font_weight), italic: style.italic))
            return (try applyStyleAttributes(to: baseFont, face: nil, style: style, size: size), nil)
        }
        let baseFont = try resolve(.init(families: famStr, size: CGFloat(size),
                                         weight: Int(style.font_weight), italic: style.italic))
        return (try applyStyleAttributes(to: baseFont, face: nil, style: style, size: size), nil)
    }

    private func buildCTFont(baseFont: CTFont, face: RegisteredFontFace, style: LpComputedStyle, size: Float) -> CTFont {
        let effSize = CGFloat(max(0.1, size * face.desc.size_adjust))
        let sized = CTFontCreateCopyWithAttributes(baseFont, effSize, nil, nil)
        return (try? applyStyleAttributes(to: sized, face: face, style: style, size: Float(effSize))) ?? sized
    }

    private static func ctFontHasNativeCaps(_ ctFont: CTFont, caps: LpFontVariantCaps) -> Bool {
        guard caps != LP_FVC_NORMAL else { return true }
        guard let table = CTFontCopyTable(ctFont, CTFontTableTag(kCTFontTableGSUB), []) else { return false }
        let len = CFDataGetLength(table)
        guard len > 0, let ptr = CFDataGetBytePtr(table) else { return false }
        let hasSmcp = lp_font_gsub_table_has_feature(ptr, len, "smcp")
        if caps == LP_FVC_ALL_SMALL_CAPS {
            return hasSmcp && lp_font_gsub_table_has_feature(ptr, len, "c2sc")
        }
        return hasSmcp
    }

    private static func ctFontNeedsSyntheticBold(_ ctFont: CTFont, style: LpComputedStyle) -> Bool {
        guard style.font_weight >= 600, style.font_synthesis_weight != LP_FSYN_NONE else { return false }
        let sym = CTFontGetSymbolicTraits(ctFont)
        if sym.contains(.traitBold) { return false }
        if let traits = CTFontCopyTraits(ctFont) as? [CFString: Any],
           let w = traits[kCTFontWeightTrait] as? NSNumber, w.doubleValue >= 0.2 {
            return false
        }
        return true
    }

    private static func ctFontNeedsSyntheticItalic(_ ctFont: CTFont, style: LpComputedStyle) -> Bool {
        guard style.italic, style.font_synthesis_style != LP_FSYN_NONE else { return false }
        let sym = CTFontGetSymbolicTraits(ctFont)
        return !sym.contains(.traitItalic)
    }

    private static func ctFontOpszAxisInfo(_ ctFont: CTFont) -> (min: Double, def: Double, max: Double)? {
        guard let axes = CTFontCopyVariationAxes(ctFont) as? [[CFString: Any]] else { return nil }
        let opszTag: UInt32 = 0x6F70737A // 'opsz'
        for axis in axes {
            guard let idNum = axis[kCTFontVariationAxisIdentifierKey] as? NSNumber,
                  idNum.uint32Value == opszTag,
                  let minV = (axis[kCTFontVariationAxisMinimumValueKey] as? NSNumber)?.doubleValue,
                  let defV = (axis[kCTFontVariationAxisDefaultValueKey] as? NSNumber)?.doubleValue,
                  let maxV = (axis[kCTFontVariationAxisMaximumValueKey] as? NSNumber)?.doubleValue else { continue }
            return (minV, defV, maxV)
        }
        return nil
    }

    private func applyStyleAttributes(to rawBaseFont: CTFont, face: RegisteredFontFace?, style: LpComputedStyle, size: Float) throws -> CTFont {
        if face == nil {
            // A resolver cannot silently substitute a different font scale.
            guard CTFontGetSize(rawBaseFont).isFinite, abs(CTFontGetSize(rawBaseFont) - CGFloat(size)) <= 0.001 else {
                throw NativeTextFailure(LP_NATIVE_INVALID_METRICS, "font resolver changed the resolved CSS size")
            }
        }
        let baseFont = applyFontPaletteIfNeeded(to: rawBaseFont, face: face, style: style, size: size)
        let allowStretch: Bool
        if let face {
            allowStretch = abs(face.desc.stretch_max_pct - face.desc.stretch_min_pct) >= 0.5 && abs(style.font_stretch - 100.0) > 0.01
        } else {
            allowStretch = abs(style.font_stretch - 100.0) > 0.01
        }
        let hasFaceFeatures = (face?.desc.feature_count ?? 0) > 0
        let hasFaceVariations = (face?.desc.variation_count ?? 0) > 0
        let hasStyleFeatures = style.font_variant_numeric != 0 ||
                               style.font_variant_ligatures != 0 ||
                               style.font_variant_caps != LP_FVC_NORMAL ||
                               style.font_variant_east_asian != 0 ||
                               style.font_alt_feature_count > 0 ||
                               style.font_variant_position != LP_FVP_NORMAL ||
                               style.font_kerning != LP_FKERN_AUTO ||
                               style.font_feature_count > 0
        let hasFeatures = hasFaceFeatures || hasStyleFeatures
        let opszAxis = Self.ctFontOpszAxisInfo(baseFont)
        let hasVariations = hasFaceVariations || style.font_variation_count > 0 || opszAxis != nil
        let synthItalic = Self.ctFontNeedsSyntheticItalic(baseFont, style: style)
        if !allowStretch && !hasFeatures && !hasVariations && !synthItalic {
            return baseFont
        }
        var attrs: [CFString: Any] = [:]
        if hasFeatures {
            var merged: [(String, Int32)] = []
            var tagIndex: [String: Int] = [:]
            if let face, face.desc.feature_count > 0 {
                var fCopy = face.desc.features
                withUnsafePointer(to: &fCopy) { tuplePtr in
                    let base = UnsafeRawPointer(tuplePtr).assumingMemoryBound(to: LpFontFaceFeature.self)
                    for i in 0..<Int(face.desc.feature_count) {
                        let f = base[i]
                        let tagBytes: [UInt8] = [UInt8(bitPattern: f.tag.0), UInt8(bitPattern: f.tag.1),
                                                 UInt8(bitPattern: f.tag.2), UInt8(bitPattern: f.tag.3)]
                        if let tagStr = String(bytes: tagBytes, encoding: .ascii) {
                            if let existing = tagIndex[tagStr] {
                                merged[existing] = (tagStr, f.value)
                            } else {
                                tagIndex[tagStr] = merged.count
                                merged.append((tagStr, f.value))
                            }
                        }
                    }
                }
            }
            if hasStyleFeatures {
                var styleCopy = style
                var resolved = [LpFontFeature](repeating: LpFontFeature(), count: Int(LP_MAX_FONT_FEATURES) + 64)
                let count = lp_font_resolve_all_features(&styleCopy, nil, 0, &resolved, resolved.count)
                for i in 0..<count {
                    let f = resolved[i]
                    let tagBytes: [UInt8] = [UInt8(bitPattern: f.tag.0), UInt8(bitPattern: f.tag.1),
                                             UInt8(bitPattern: f.tag.2), UInt8(bitPattern: f.tag.3)]
                    if let tagStr = String(bytes: tagBytes, encoding: .ascii) {
                        if let existing = tagIndex[tagStr] {
                            merged[existing] = (tagStr, f.value)
                        } else {
                            tagIndex[tagStr] = merged.count
                            merged.append((tagStr, f.value))
                        }
                    }
                }
            }
            if !merged.isEmpty {
                var featSettings: [[CFString: Any]] = []
                featSettings.reserveCapacity(merged.count)
                for (tagStr, val) in merged {
                    featSettings.append([
                        kCTFontOpenTypeFeatureTag: tagStr as CFString,
                        kCTFontOpenTypeFeatureValue: NSNumber(value: val)
                    ])
                }
                attrs[kCTFontFeatureSettingsAttribute] = featSettings as CFArray
            }
        }
        if hasVariations {
            var varDict: [NSNumber: NSNumber] = [:]
            if let face, face.desc.variation_count > 0 {
                var vCopy = face.desc.variations
                withUnsafePointer(to: &vCopy) { tuplePtr in
                    let base = UnsafeRawPointer(tuplePtr).assumingMemoryBound(to: LpFontFaceVariation.self)
                    for i in 0..<Int(face.desc.variation_count) {
                        let v = base[i]
                        let tag = (UInt32(UInt8(bitPattern: v.tag.0)) << 24) |
                                  (UInt32(UInt8(bitPattern: v.tag.1)) << 16) |
                                  (UInt32(UInt8(bitPattern: v.tag.2)) << 8)  |
                                  UInt32(UInt8(bitPattern: v.tag.3))
                        varDict[NSNumber(value: tag)] = NSNumber(value: v.value)
                    }
                }
            }
            if let opsz = opszAxis {
                let opszKey = NSNumber(value: UInt32(0x6F70737A))
                if varDict[opszKey] == nil {
                    if style.font_optical_sizing == LP_FOS_NONE {
                        varDict[opszKey] = NSNumber(value: opsz.def)
                    } else {
                        let clamped = max(opsz.min, min(opsz.max, Double(size)))
                        varDict[opszKey] = NSNumber(value: clamped)
                    }
                }
            }
            if style.font_variation_count > 0 {
                var styleCopy = style
                withUnsafePointer(to: &styleCopy.font_variations) { tuplePtr in
                    let base = UnsafeRawPointer(tuplePtr).assumingMemoryBound(to: LpFontVariation.self)
                    for i in 0..<Int(styleCopy.font_variation_count) {
                        let v = base[i]
                        let tag = (UInt32(UInt8(bitPattern: v.tag.0)) << 24) |
                                  (UInt32(UInt8(bitPattern: v.tag.1)) << 16) |
                                  (UInt32(UInt8(bitPattern: v.tag.2)) << 8)  |
                                  UInt32(UInt8(bitPattern: v.tag.3))
                        varDict[NSNumber(value: tag)] = NSNumber(value: v.value)
                    }
                }
            }
            if !varDict.isEmpty {
                attrs[kCTFontVariationAttribute] = varDict as CFDictionary
            }
        }
        if allowStretch {
            let trait = lp_font_stretch_to_ct_width_trait(style.font_stretch)
            attrs[kCTFontTraitsAttribute] = [kCTFontWidthTrait: NSNumber(value: trait)] as CFDictionary
        }
        guard !attrs.isEmpty || synthItalic else { return baseFont }
        let desc: CTFontDescriptor? = attrs.isEmpty ? nil : CTFontDescriptorCreateWithAttributes(attrs as CFDictionary)
        if synthItalic {
            var oblique = CGAffineTransform(a: 1, b: 0, c: 0.25, d: 1, tx: 0, ty: 0)
            return CTFontCreateCopyWithAttributes(baseFont, CGFloat(size), &oblique, desc)
        }
        return CTFontCreateCopyWithAttributes(baseFont, CGFloat(size), nil, desc)
    }

    private func font(_ style: LpComputedStyle, size: Float) throws -> (CTFont, RegisteredFontFace?) {
        guard size.isFinite, size > 0 else { throw NativeTextFailure(LP_NATIVE_INVALID_INPUT, "invalid resolved font size") }
        let (baseFont, baseFace) = try resolveRegisteredForCodepoint(style, size: size, codepoint: 0x20)
        if style.font_size_adjust_kind == LP_FSA_NUMBER && style.font_size_adjust_value > 0 {
            let actualRatio: Float
            switch style.font_size_adjust_metric {
            case LP_FSA_METRIC_CAP_HEIGHT:
                actualRatio = Float(CTFontGetCapHeight(baseFont)) / size
            case LP_FSA_METRIC_CH_WIDTH, LP_FSA_METRIC_IC_WIDTH, LP_FSA_METRIC_IC_HEIGHT:
                let sample = (style.font_size_adjust_metric == LP_FSA_METRIC_CH_WIDTH) ? "0" : "\u{6C34}"
                let probeAttr: [NSAttributedString.Key: Any] = [NSAttributedString.Key(kCTFontAttributeName as String): baseFont]
                let probeLine = CTLineCreateWithAttributedString(NSAttributedString(string: sample, attributes: probeAttr) as CFAttributedString)
                var pa: CGFloat = 0, pd: CGFloat = 0, pl: CGFloat = 0
                let pw = CTLineGetTypographicBounds(probeLine, &pa, &pd, &pl)
                let pv = (style.font_size_adjust_metric == LP_FSA_METRIC_IC_HEIGHT) ? Double(pa + pd) : pw
                actualRatio = pv > 0 ? Float(pv) / size : 0
            default:
                actualRatio = Float(CTFontGetXHeight(baseFont)) / size
            }
            let fsaScale = lp_font_size_adjust_scale(style.font_size_adjust_value, actualRatio)
            if fsaScale.isFinite && fsaScale > 0 && abs(fsaScale - 1.0) > 1e-4 {
                let adjPx = max(1.0, size * fsaScale)
                return try resolveRegisteredForCodepoint(style, size: adjPx, codepoint: 0x20)
            }
        }
        return (baseFont, baseFace)
    }

    public func fontMetrics(_ request: UnsafePointer<LpNativeFontRequest>) throws -> LpNativeFontMetrics {
        guard let style = request.pointee.style else { throw NativeTextFailure(LP_NATIVE_INVALID_INPUT, "missing font style") }
        let (ctFont, face) = try font(style.pointee, size: request.pointee.font_css_px)
        let rawAsc = CTFontGetAscent(ctFont), rawDsc = CTFontGetDescent(ctFont), rawGap = CTFontGetLeading(ctFont)
        guard rawAsc.isFinite, rawDsc.isFinite, rawAsc >= 0, rawDsc >= 0, rawAsc + rawDsc > 0 else {
            throw NativeTextFailure(LP_NATIVE_INVALID_METRICS, "invalid Core Text font metrics")
        }
        if let face,
           face.desc.has_ascent_override || face.desc.has_descent_override || face.desc.has_line_gap_override {
            var adjAsc = Float(rawAsc), adjDsc = Float(rawDsc), adjGap = Float(max(0, rawGap))
            withUnsafePointer(to: &face.desc) { dptr in
                lp_font_face_apply_metrics(dptr, request.pointee.font_css_px,
                                           Float(rawAsc), Float(rawDsc), Float(max(0, rawGap)),
                                           &adjAsc, &adjDsc, &adjGap)
            }
            let ascEff = adjAsc + 0.5 * adjGap
            let dscEff = adjDsc + 0.5 * adjGap
            return .init(ascent_css_px: ascEff, descent_css_px: dscEff,
                         normal_line_height_css_px: adjAsc + adjDsc + adjGap)
        }
        return .init(ascent_css_px: Float(rawAsc), descent_css_px: Float(rawDsc), normal_line_height_css_px: 0)
    }

    public func measureText(_ request: UnsafePointer<LpNativeTextRequest>) throws -> LpNativeShapedText {
        try paragraph(request).metrics
    }

    public func prepareText(_ request: UnsafePointer<LpNativeTextRequest>) throws -> any NativePaintText { try paragraph(request) }

    private final class TabAdvanceBox {
        let width: CGFloat
        init(_ width: CGFloat) { self.width = width }
    }

    private static func makeTabDelegate(width: CGFloat) -> CTRunDelegate? {
        let clamped = width.isFinite && width > 0 ? width : 0
        var callbacks = CTRunDelegateCallbacks(
            version: kCTRunDelegateCurrentVersion,
            dealloc: { refCon in
                Unmanaged<TabAdvanceBox>.fromOpaque(refCon).release()
            },
            getAscent: { _ in 0 },
            getDescent: { _ in 0 },
            getWidth: { refCon in
                Unmanaged<TabAdvanceBox>.fromOpaque(refCon).takeUnretainedValue().width
            }
        )
        let box = Unmanaged.passRetained(TabAdvanceBox(clamped)).toOpaque()
        guard let delegate = CTRunDelegateCreate(&callbacks, box) else {
            Unmanaged<TabAdvanceBox>.fromOpaque(box).release()
            return nil
        }
        return delegate
    }

    private static func applyTabDelegates(
        to attributed: NSMutableAttributedString,
        string: NSString,
        rangeStart: Int,
        rangeEnd: Int,
        interval: Double,
        minimum: Double
    ) {
        var lineStart = rangeStart
        let kernKey = NSAttributedString.Key(kCTKernAttributeName as String)
        let delegateKey = NSAttributedString.Key(kCTRunDelegateAttributeName as String)
        for index in rangeStart..<rangeEnd {
            let ch = string.character(at: index)
            if ch == 0x0A {
                lineStart = index + 1
                continue
            }
            if ch != 0x09 { continue }
            let tabRange = NSRange(location: index, length: 1)
            // CoreText applies CTParagraphStyle's default 28pt tab stops to U+0009
            // before consulting CTRunDelegate. Replacing the U+0009 code unit in
            // the attributed string with U+FFFC (also 1 UTF-16 code unit) ensures
            // CTRunDelegate controls the exact CSS Text 3 §4.2 tab advance while
            // keeping all UTF-16 indices identical to `string`.
            attributed.replaceCharacters(in: tabRange, with: "\u{FFFC}")
            attributed.removeAttribute(kernKey, range: tabRange)
            var adv: Double = 0
            if interval > 0 {
                var pos: Double = 0
                if index > lineStart {
                    let prefix = attributed.attributedSubstring(from: NSRange(location: lineStart, length: index - lineStart))
                    let prefixLine = CTLineCreateWithAttributedString(prefix as CFAttributedString)
                    pos = Double(CTLineGetTypographicBounds(prefixLine, nil, nil, nil))
                    if !pos.isFinite || pos < 0 { pos = 0 }
                }
                _ = lp_text_tab_advance(pos, interval, minimum, &adv)
            }
            if let delegate = makeTabDelegate(width: CGFloat(adv)) {
                attributed.addAttribute(delegateKey, value: delegate, range: tabRange)
            }
        }
    }

    /// Used during private presentation preparation as well as measurement.
    /// No pointer in request/style/text survives this synchronous operation.
    public func paragraph(_ request: UnsafePointer<LpNativeTextRequest>) throws -> NativeCoreTextParagraph {
        let value = request.pointee
        guard let stylePointer = value.style, value.text.length <= limits.textBytes,
              value.text.length == 0 || value.text.data != nil,
              value.half_leading_css_px.isFinite, value.line_height_css_px.isFinite,
              value.line_height_css_px >= 0, value.max_width_css_px >= 0,
              !value.max_width_css_px.isNaN else {
            throw NativeTextFailure(LP_NATIVE_INVALID_INPUT, "invalid Core Text request/span")
        }
        let bytes = UnsafeBufferPointer(start: value.text.data, count: value.text.length)
        guard !bytes.contains(0), let rawText = String(bytes: bytes, encoding: .utf8) else {
            throw NativeTextFailure(LP_NATIVE_INVALID_INPUT, "Core Text requires exact UTF-8 without NUL")
        }
        let style = stylePointer.pointee
        guard style.letter_spacing.isFinite, style.word_spacing.isFinite,
              (style.letter_spacing + style.word_spacing).isFinite else {
            throw NativeTextFailure(LP_NATIVE_INVALID_METRICS, "invalid computed text spacing")
        }
        let preserveTabs = style.white_space == LP_WS_PRE || style.white_space == LP_WS_PRE_WRAP ||
            style.white_space_collapse == LP_WSC_PRESERVE ||
            style.white_space_collapse == LP_WSC_PRESERVE_SPACES ||
            style.white_space_collapse == LP_WSC_BREAK_SPACES
        let rawHasTab = rawText.contains("\t")
        let zeroTab = rawHasTab && preserveTabs && !(style.tab_size.isFinite && style.tab_size > 0)
        let tabText: String
        if rawHasTab && !preserveTabs {
            tabText = rawText.replacingOccurrences(of: "\t", with: " ")
        } else if zeroTab {
            tabText = rawText.replacingOccurrences(of: "\t", with: "")
        } else {
            tabText = rawText
        }
        let hyText: String
        if style.hyphens != LP_HYPHENS_MANUAL && !tabText.isEmpty {
            let langStr: String = withUnsafeBytes(of: style.lang) { raw in
                let bytes = raw.prefix { $0 != 0 }
                return String(decoding: bytes, as: UTF8.self)
            }
            let utf8 = Array(tabText.utf8)
            let need = langStr.withCString { langPtr in
                utf8.withUnsafeBufferPointer { buf -> Int in
                    let ptr = UnsafeRawPointer(buf.baseAddress!).assumingMemoryBound(to: CChar.self)
                    return lp_text_prepare_hyphens_ex(ptr, buf.count, UInt8(style.hyphens.rawValue),
                                                      langPtr, style.hyphenate_limit_word,
                                                      style.hyphenate_limit_before, style.hyphenate_limit_after,
                                                      nil, 0)
                }
            }
            var outBuf = [CChar](repeating: 0, count: need + 1)
            langStr.withCString { langPtr in
                utf8.withUnsafeBufferPointer { buf in
                    let ptr = UnsafeRawPointer(buf.baseAddress!).assumingMemoryBound(to: CChar.self)
                    _ = lp_text_prepare_hyphens_ex(ptr, buf.count, UInt8(style.hyphens.rawValue),
                                                   langPtr, style.hyphenate_limit_word,
                                                   style.hyphenate_limit_before, style.hyphenate_limit_after,
                                                   &outBuf, need + 1)
                }
            }
            hyText = String(bytes: outBuf.prefix(need).map { UInt8(bitPattern: $0) }, encoding: .utf8) ?? tabText
        } else {
            hyText = tabText
        }
        let lbText: String
        if style.line_break != LP_LINE_BREAK_AUTO && !hyText.isEmpty {
            let utf8 = Array(hyText.utf8)
            let need = utf8.withUnsafeBufferPointer { buf -> Int in
                let ptr = UnsafeRawPointer(buf.baseAddress!).assumingMemoryBound(to: CChar.self)
                return lp_text_prepare_line_break(ptr, buf.count, UInt8(style.line_break.rawValue), nil, 0)
            }
            var outBuf = [CChar](repeating: 0, count: need + 1)
            utf8.withUnsafeBufferPointer { buf in
                let ptr = UnsafeRawPointer(buf.baseAddress!).assumingMemoryBound(to: CChar.self)
                _ = lp_text_prepare_line_break(ptr, buf.count, UInt8(style.line_break.rawValue), &outBuf, need + 1)
            }
            lbText = String(bytes: outBuf.prefix(need).map { UInt8(bitPattern: $0) }, encoding: .utf8) ?? hyText
        } else {
            lbText = hyText
        }
        let text: String
        if style.unicode_bidi != LP_UBIDI_NORMAL && !lbText.isEmpty {
            let utf8 = Array(lbText.utf8)
            let need = utf8.withUnsafeBufferPointer { buf -> Int in
                let ptr = UnsafeRawPointer(buf.baseAddress!).assumingMemoryBound(to: CChar.self)
                return lp_text_prepare_bidi(ptr, buf.count, style.direction_rtl, UInt8(style.unicode_bidi.rawValue), nil, 0)
            }
            var outBuf = [CChar](repeating: 0, count: need + 1)
            utf8.withUnsafeBufferPointer { buf in
                let ptr = UnsafeRawPointer(buf.baseAddress!).assumingMemoryBound(to: CChar.self)
                _ = lp_text_prepare_bidi(ptr, buf.count, style.direction_rtl, UInt8(style.unicode_bidi.rawValue), &outBuf, need + 1)
            }
            text = String(bytes: outBuf.prefix(need).map { UInt8(bitPattern: $0) }, encoding: .utf8) ?? lbText
        } else {
            text = lbText
        }
        let hasPreservedTab = rawHasTab && preserveTabs && !zeroTab

        let (font, primaryFace) = try font(style, size: value.font_css_px)
        let hasNativeCaps = Self.ctFontHasNativeCaps(font, caps: style.font_variant_caps)
        var styleForCaps = style
        let scMode = lp_font_small_caps_synth_mode(&styleForCaps, hasNativeCaps)
        var effectiveText = text
        var scRuns: [LpSmallCapsRun] = []
        if scMode != LP_SC_SYNTH_NONE && !text.isEmpty {
            let utf8 = Array(text.utf8)
            var runCount = 0
            let need = utf8.withUnsafeBufferPointer { buf -> Int in
                let ptr = UnsafeRawPointer(buf.baseAddress!).assumingMemoryBound(to: CChar.self)
                return lp_font_build_small_caps_runs(ptr, buf.count, scMode, nil, 0, nil, 0, &runCount)
            }
            if need > 0 {
                var outBuf = [CChar](repeating: 0, count: need + 1)
                var runsBuf = [LpSmallCapsRun](repeating: LpSmallCapsRun(), count: max(1, runCount))
                var actualRuns = 0
                utf8.withUnsafeBufferPointer { buf in
                    let ptr = UnsafeRawPointer(buf.baseAddress!).assumingMemoryBound(to: CChar.self)
                    _ = lp_font_build_small_caps_runs(ptr, buf.count, scMode, &outBuf, need + 1,
                                                      &runsBuf, runsBuf.count, &actualRuns)
                }
                if let built = String(bytes: outBuf.prefix(need).map { UInt8(bitPattern: $0) }, encoding: .utf8) {
                    effectiveText = built
                    scRuns = Array(runsBuf.prefix(min(actualRuns, runsBuf.count)))
                }
            }
        }
        var attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true
        ]
        if Self.ctFontNeedsSyntheticBold(font, style: style) {
            attributes[NSAttributedString.Key(kCTStrokeWidthAttributeName as String)] = NSNumber(value: -2.5)
        }
        let attributed = NSMutableAttributedString(string: effectiveText, attributes: attributes)
        let string = effectiveText as NSString
        if styleHasUnicodeRange(style) && string.length > 0 {
            let fontKey = NSAttributedString.Key(kCTFontAttributeName as String)
            var utf16Offset = 0
            var runStart = 0
            var runFont: CTFont?
            var runKeyId: ObjectIdentifier?
            for scalar in effectiveText.unicodeScalars {
                let scalarUtf16Len = scalar.utf16.count
                let (cpFont, cpFace) = try resolveRegisteredForCodepoint(style, size: value.font_css_px, codepoint: scalar.value)
                let keyId = cpFace.map { ObjectIdentifier($0) }
                if runFont != nil && keyId != runKeyId {
                    if utf16Offset > runStart, let rf = runFont {
                        attributed.addAttribute(fontKey, value: rf, range: NSRange(location: runStart, length: utf16Offset - runStart))
                    }
                    runStart = utf16Offset
                    runFont = cpFont
                    runKeyId = keyId
                } else if runFont == nil {
                    runStart = utf16Offset
                    runFont = cpFont
                    runKeyId = keyId
                }
                utf16Offset += scalarUtf16Len
            }
            if utf16Offset > runStart, let rf = runFont {
                attributed.addAttribute(fontKey, value: rf, range: NSRange(location: runStart, length: utf16Offset - runStart))
            }
        }
        if !scRuns.isEmpty && string.length > 0 {
            let fontKey = NSAttributedString.Key(kCTFontAttributeName as String)
            let smallFont = CTFontCreateCopyWithAttributes(font, CTFontGetSize(font) * CGFloat(LP_SMALL_CAPS_SYNTH_SCALE), nil, nil)
            let utf8View = effectiveText.utf8
            let utf16View = effectiveText.utf16
            for run in scRuns where run.is_small_cap && run.byte_len > 0 {
                let bStart = Int(run.byte_start)
                let bEnd = Int(run.byte_start + run.byte_len)
                guard bStart >= 0, bEnd <= utf8View.count,
                      let sIdx = utf8View.index(utf8View.startIndex, offsetBy: bStart, limitedBy: utf8View.endIndex),
                      let eIdx = utf8View.index(utf8View.startIndex, offsetBy: bEnd, limitedBy: utf8View.endIndex) else { continue }
                let u16Start = utf16View.distance(from: utf16View.startIndex, to: sIdx)
                let u16End = utf16View.distance(from: utf16View.startIndex, to: eIdx)
                guard u16Start >= 0, u16End > u16Start, u16End <= string.length else { continue }
                attributed.addAttribute(fontKey, value: smallFont, range: NSRange(location: u16Start, length: u16End - u16Start))
            }
        }
        // Omit the kern attribute at zero to retain the font's standard kerning,
        // except when CSS `font-kerning: none` explicitly disables kerning.
        if style.letter_spacing != 0 {
            attributed.addAttribute(NSAttributedString.Key(kCTKernAttributeName as String),
                                    value: NSNumber(value: style.letter_spacing), range: NSRange(location: 0, length: string.length))
        } else if style.font_kerning == LP_FKERN_NONE {
            attributed.addAttribute(NSAttributedString.Key(kCTKernAttributeName as String),
                                    value: NSNumber(value: 0.0), range: NSRange(location: 0, length: string.length))
        }
        if style.word_spacing != 0 {
            for index in 0..<string.length where string.character(at: index) == 0x20 {
                attributed.addAttribute(NSAttributedString.Key(kCTKernAttributeName as String),
                                        value: NSNumber(value: style.letter_spacing + style.word_spacing), range: NSRange(location: index, length: 1))
            }
        }
        var tabInterval: Double = 0
        var tabMinimum: Double = 0
        if hasPreservedTab {
            let spaceLine = CTLineCreateWithAttributedString(NSAttributedString(string: " ", attributes: attributes) as CFAttributedString)
            let zeroLine = CTLineCreateWithAttributedString(NSAttributedString(string: "0", attributes: attributes) as CFAttributedString)
            let rawSpace = Double(CTLineGetTypographicBounds(spaceLine, nil, nil, nil))
            let spaceWidth = max(0.0, (rawSpace.isFinite ? rawSpace : 0.0) + Double(style.letter_spacing) + Double(style.word_spacing))
            let rawZero = Double(CTLineGetTypographicBounds(zeroLine, nil, nil, nil))
            let zeroWidth = (rawZero.isFinite && rawZero > 0) ? rawZero : 0.5 * Double(value.font_css_px)
            let tabVal = (style.tab_size.isFinite && style.tab_size > 0) ? Double(style.tab_size) : 0.0
            tabInterval = style.tab_size_is_length ? tabVal : tabVal * spaceWidth
            tabMinimum = 0.5 * zeroWidth
            Self.applyTabDelegates(to: attributed, string: string, rangeStart: 0, rangeEnd: string.length,
                                   interval: tabInterval, minimum: tabMinimum)
        }
        var typesetter = CTTypesetterCreateWithAttributedString(attributed as CFAttributedString)
        let emptyLine = CTLineCreateWithAttributedString(NSAttributedString(string: "", attributes: attributes) as CFAttributedString)
        let token = CTLineCreateWithAttributedString(NSAttributedString(string: "\u{2026}", attributes: attributes) as CFAttributedString)
        let isTcuAll = (style.text_combine_upright == LP_TCU_ALL && lp_wm_is_vertical(style.writing_mode))
        let wraps = !isTcuAll && style.white_space != LP_WS_NOWRAP && style.white_space != LP_WS_PRE
        let finiteWidth = !isTcuAll && value.max_width_css_px.isFinite
        let width = CGFloat(value.max_width_css_px)
        let effectiveLimit = value.max_lines > 0 ? Int(value.max_lines) : max(0, Int(style.line_clamp))
        let clamp = wraps && finiteWidth ? effectiveLimit : 0
        let halfLeading = CGFloat(value.half_leading_css_px)
        var fallbackAscent = CTFontGetAscent(font), fallbackDescent = CTFontGetDescent(font)
        let hasMetricOverrides = primaryFace.map {
            $0.desc.has_ascent_override || $0.desc.has_descent_override || $0.desc.has_line_gap_override
        } ?? false
        if hasMetricOverrides, let pf = primaryFace {
            let rawGap = Float(max(0, CTFontGetLeading(font)))
            var adjAsc = Float(fallbackAscent), adjDsc = Float(fallbackDescent), adjGap = rawGap
            withUnsafePointer(to: &pf.desc) { dptr in
                lp_font_face_apply_metrics(dptr, value.font_css_px,
                                           Float(fallbackAscent), Float(fallbackDescent), rawGap,
                                           &adjAsc, &adjDsc, &adjGap)
            }
            fallbackAscent = CGFloat(adjAsc + 0.5 * adjGap)
            fallbackDescent = CGFloat(adjDsc + 0.5 * adjGap)
        }
        guard fallbackAscent.isFinite, fallbackDescent.isFinite, fallbackAscent >= 0,
              fallbackDescent >= 0, fallbackAscent + fallbackDescent > 0 else {
            throw NativeTextFailure(LP_NATIVE_INVALID_METRICS, "invalid Core Text fallback metrics")
        }
        let normAlign = lp_text_align_resolve(style.text_align, style.direction_rtl)
        let lastAlign = lp_text_align_effective_last(style.text_align, style.text_align_last, style.direction_rtl)
        let flushFor: (LpTextAlign) -> CGFloat = { a in
            if a == LP_TA_CENTER { return 0.5 }
            if a == LP_TA_RIGHT { return 1.0 }
            if a == LP_TA_JUSTIFY { return style.direction_rtl ? 1.0 : 0.0 }
            return 0.0
        }
        var styleForIndent = style
        let indentPx = CGFloat(lp_resolve_text_indent(&styleForIndent, finiteWidth ? Float(width) : 0))
        let hyStrDefault: String
        if style.hyphenate_character_custom {
            hyStrDefault = withUnsafeBytes(of: style.hyphenate_character) { raw in
                String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
            }
        } else {
            hyStrDefault = "-"
        }
        let stripShySlice: (Int, Int) -> NSMutableAttributedString = { loc, len in
            let sub = NSMutableAttributedString(attributedString: attributed.attributedSubstring(
                from: NSRange(location: loc, length: len)))
            let s = sub.string as NSString
            var idx = s.length - 1
            while idx >= 0 {
                if s.character(at: idx) == 0x00AD {
                    sub.deleteCharacters(in: NSRange(location: idx, length: 1))
                }
                idx -= 1
            }
            return sub
        }
        var lines: [NativeCoreTextParagraph.Line] = []
        var start = 0, logicalHeight: CGFloat = 0, widest: CGFloat = 0
        var pendingEmpty = string.length == 0
        var newline = string.range(of: "\n").location

        while start < string.length || pendingEmpty {
            guard lines.count < limits.lines else { throw NativeTextFailure(LP_NATIVE_RESOURCE_FAILURE, "Core Text line budget exhausted") }
            let isFirstLine = lines.isEmpty
            let lineIndent: CGFloat = isFirstLine ? indentPx : 0
            let lineWidth: CGFloat = finiteWidth ? max(1, width - lineIndent) : width
            if pendingEmpty {
                pendingEmpty = false
                if !lines.isEmpty { logicalHeight += 2 * halfLeading }
                let baseline = logicalHeight + fallbackAscent + halfLeading
                logicalHeight += fallbackAscent + fallbackDescent
                lines.append(.init(glyphs: emptyLine, width: 0, baseline: baseline, ascent: fallbackAscent, descent: fallbackDescent, offset: lineIndent))
                break
            }
            let remaining = NSRange(location: start, length: string.length - start)
            let paragraphEnd = newline == NSNotFound ? string.length : newline
            let hardLength = paragraphEnd - start
            var count = hardLength
            if wraps && finiteWidth && hardLength > 0 {
                let available = Double(max(1, lineWidth))
                count = style.break_anywhere ? CTTypesetterSuggestClusterBreak(typesetter, start, available) :
                    CTTypesetterSuggestLineBreak(typesetter, start, available)
                if count <= 0 { count = CTTypesetterSuggestClusterBreak(typesetter, start, available) }
                if count <= 0 { count = string.rangeOfComposedCharacterSequence(at: start).length }
                count = min(hardLength, count)
                if style.hyphens != LP_HYPHENS_NONE && !hyStrDefault.isEmpty &&
                   count > 0 && start + count < paragraphEnd &&
                   string.character(at: start + count - 1) == 0x00AD {
                    var shyOffsets: [Int] = []
                    for i in 0..<count {
                        if string.character(at: start + i) == 0x00AD {
                            shyOffsets.append(i)
                        }
                    }
                    if shyOffsets.count > 1 {
                        var chosen = shyOffsets.last! + 1
                        for off in shyOffsets.reversed() {
                            let probe = stripShySlice(start, off)
                            probe.append(NSAttributedString(string: hyStrDefault, attributes: attributes))
                            let pLine = CTLineCreateWithAttributedString(probe as CFAttributedString)
                            let pW = CGFloat(CTLineGetTypographicBounds(pLine, nil, nil, nil))
                            if pW <= lineWidth + 0.25 {
                                chosen = off + 1
                                break
                            }
                            if off == shyOffsets.first! {
                                chosen = off + 1
                            }
                        }
                        count = chosen
                    }
                }
            }
            guard count >= 0, count <= remaining.length, count > 0 || hardLength == 0 else {
                throw NativeTextFailure(LP_NATIVE_MEASUREMENT_FAILED, "Core Text did not advance a valid line")
            }
            var next = start + count
            let hardBreak = next == paragraphEnd && newline != NSNotFound
            if hardBreak { next += 1 }
            let hiddenTail = next < string.length || (hardBreak && next == string.length)
            let finalClamp = clamp > 0 && lines.count + 1 == clamp && hiddenTail
            // A zero-length CTTypesetter range means the entire remaining
            // string, not an empty line. Use the explicit empty CTLine instead.
            var line: CTLine
            if count == 0 {
                line = emptyLine
            } else if !finalClamp && !hardBreak && next < string.length && style.hyphens != LP_HYPHENS_NONE &&
                      string.character(at: start + count - 1) == 0x00AD {
                let hySlice = stripShySlice(start, count - 1)
                if !hyStrDefault.isEmpty {
                    hySlice.append(NSAttributedString(string: hyStrDefault, attributes: attributes))
                }
                line = CTLineCreateWithAttributedString(hySlice as CFAttributedString)
            } else {
                line = CTTypesetterCreateLine(typesetter, CFRange(location: start, length: count))
            }
            if finalClamp {
                // A soft final wrap can draw up to its truncation point from
                // this paragraph. A hard break must not expose the hidden next
                // paragraph, even when its text would fit on the same line.
                let tail = NSMutableAttributedString(attributedString: attributed.attributedSubstring(
                    from: NSRange(location: start, length: hardLength)))
                tail.append(NSAttributedString(string: "\u{2026}", attributes: attributes))
                line = CTLineCreateWithAttributedString(tail as CFAttributedString)
            }
            if finiteWidth && (finalClamp || (!wraps && style.text_overflow_ellipsis)) {
                let natural = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
                if natural > lineWidth { line = CTLineCreateTruncatedLine(line, Double(lineWidth), .end, token) ?? emptyLine }
            }
            let isLastLine = hardBreak || next >= string.length || finalClamp
            let effAlign = isLastLine ? lastAlign : normAlign
            if effAlign == LP_TA_JUSTIFY && finiteWidth && !finalClamp && count > 0 {
                // Trim trailing ASCII spaces so justification expands only internal word spaces
                // (matching Chrome/Pango/DirectWrite instead of CoreText's inter-letter fallback).
                var trimLen = count
                while trimLen > 0 && string.character(at: start + trimLen - 1) == 0x0020 {
                    trimLen -= 1
                }
                var spaceOffsets: [Int] = []
                if trimLen > 2 {
                    for idx in 1..<(trimLen - 1) {
                        if string.character(at: start + idx) == 0x0020 {
                            spaceOffsets.append(idx)
                        }
                    }
                }
                if !spaceOffsets.isEmpty {
                    let sub = NSMutableAttributedString(attributedString: attributed.attributedSubstring(
                        from: NSRange(location: start, length: trimLen)))
                    let natLine = CTLineCreateWithAttributedString(sub as CFAttributedString)
                    let natW = CGFloat(CTLineGetTypographicBounds(natLine, nil, nil, nil))
                    let extra = lineWidth - natW
                    if extra > 0.25 {
                        let perSpace = extra / CGFloat(spaceOffsets.count)
                        for off in spaceOffsets {
                            let r = NSRange(location: off, length: 1)
                            let cur = (sub.attribute(kCTKernAttributeName as NSAttributedString.Key, at: off, effectiveRange: nil) as? NSNumber)?.doubleValue ?? 0.0
                            sub.addAttribute(kCTKernAttributeName as NSAttributedString.Key, value: NSNumber(value: cur + Double(perSpace)), range: r)
                        }
                        line = CTLineCreateWithAttributedString(sub as CFAttributedString)
                    }
                }
            }
            var ascent: CGFloat = 0, descent: CGFloat = 0
            var advance = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, nil))
            if hasMetricOverrides || ascent + descent <= 0 { ascent = fallbackAscent; descent = fallbackDescent }
            if style.white_space == LP_WS_NORMAL || style.white_space == LP_WS_PRE_LINE {
                advance -= CGFloat(CTLineGetTrailingWhitespaceWidth(line))
            }
            advance = max(0, advance)
            guard advance.isFinite, ascent.isFinite, descent.isFinite, ascent >= 0, descent >= 0 else {
                throw NativeTextFailure(LP_NATIVE_INVALID_METRICS, "invalid Core Text line metrics")
            }
            if !lines.isEmpty { logicalHeight += 2 * halfLeading }
            let baseline = logicalHeight + ascent + halfLeading
            logicalHeight += ascent + descent
            let lineFlush = flushFor(effAlign)
            let baseOffset = finiteWidth ? CGFloat(CTLineGetPenOffsetForFlush(line, lineFlush, Double(lineWidth))) : 0
            let offset = baseOffset + lineIndent
            guard offset.isFinite, logicalHeight.isFinite else { throw NativeTextFailure(LP_NATIVE_INVALID_METRICS, "Core Text paragraph overflow") }
            lines.append(.init(glyphs: line, width: advance, baseline: baseline, ascent: ascent, descent: descent, offset: offset))
            let reportedW = isFirstLine ? max(0, advance + lineIndent) : advance
            widest = max(widest, finiteWidth ? min(width, reportedW) : reportedW)
            start = next
            if finalClamp { break }
            if hasPreservedTab && tabInterval > 0 && !hardBreak && start < paragraphEnd {
                let tailRange = NSRange(location: start, length: paragraphEnd - start)
                if string.range(of: "\t", options: [], range: tailRange).location != NSNotFound {
                    Self.applyTabDelegates(to: attributed, string: string, rangeStart: start, rangeEnd: paragraphEnd,
                                           interval: tabInterval, minimum: tabMinimum)
                    typesetter = CTTypesetterCreateWithAttributedString(attributed as CFAttributedString)
                }
            }
            pendingEmpty = hardBreak && next == string.length
            if hardBreak, next < string.length {
                newline = string.range(of: "\n", options: [], range: NSRange(location: next, length: string.length-next)).location
            }
        }
        let lastRawW = lines.last?.width ?? 0
        let lastReportedW = lines.count == 1 ? max(0, lastRawW + indentPx) : lastRawW
        let metrics = LpNativeShapedText(logical_width_css_px: Float(widest), logical_height_css_px: Float(max(0, logicalHeight)),
                                       last_line_width_css_px: Float(finiteWidth ? min(width, lastReportedW) : lastReportedW), lines: Int32(lines.count))
        guard metrics.logical_width_css_px.isFinite, metrics.logical_height_css_px.isFinite,
              metrics.last_line_width_css_px.isFinite else { throw NativeTextFailure(LP_NATIVE_INVALID_METRICS, "Core Text metrics exceed shared float range") }
        return NativeCoreTextParagraph(lines: lines, fontPx: CGFloat(value.font_css_px), halfLeading: halfLeading,
                                       lineHeight: CGFloat(value.line_height_css_px), fontAscent: fallbackAscent,
                                       fontDescent: fallbackDescent, ctFont: font, rawText: string as String, metrics: metrics)
    }
}
#endif
