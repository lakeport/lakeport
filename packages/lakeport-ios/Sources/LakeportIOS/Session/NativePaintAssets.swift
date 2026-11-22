import CLakeportLP2
import Foundation

@MainActor
public protocol NativePaintText: AnyObject, Sendable {
    var metrics: LpNativeShapedText { get }
}

@MainActor
public protocol NativePaintTextBackend: NativeTextBackend {
    /// Own all platform glyph resources before returning. The input pointers
    /// borrow only for this call; publication/drawing cannot repeat shaping.
    func prepareText(_ request: UnsafePointer<LpNativeTextRequest>) throws -> any NativePaintText
}

internal extension UnsafePointer where Pointee == LpLayoutNode {
    @inline(__always)
    var stylePtr: UnsafePointer<LpComputedStyle> {
        UnsafeRawPointer(self)
            .advanced(by: MemoryLayout<LpLayoutNode>.offset(of: \LpLayoutNode.style)!)
            .assumingMemoryBound(to: LpComputedStyle.self)
    }
}

internal extension UnsafePointer where Pointee == LpComputedStyle {
    @inline(__always)
    var transformPtr: UnsafePointer<LpCssTransform> {
        UnsafeRawPointer(self)
            .advanced(by: MemoryLayout<LpComputedStyle>.offset(of: \LpComputedStyle.transform)!)
            .assumingMemoryBound(to: LpCssTransform.self)
    }
    @inline(__always)
    var bgPtr: UnsafePointer<LpCssBackground> {
        UnsafeRawPointer(self)
            .advanced(by: MemoryLayout<LpComputedStyle>.offset(of: \LpComputedStyle.bg)!)
            .assumingMemoryBound(to: LpCssBackground.self)
    }
    @inline(__always)
    var filterPtr: UnsafePointer<LpFilterList> {
        UnsafeRawPointer(self)
            .advanced(by: MemoryLayout<LpComputedStyle>.offset(of: \LpComputedStyle.filter)!)
            .assumingMemoryBound(to: LpFilterList.self)
    }
    @inline(__always)
    var shadowsPtr: UnsafePointer<LpCssShadow> {
        UnsafeRawPointer(self)
            .advanced(by: MemoryLayout<LpComputedStyle>.offset(of: \LpComputedStyle.shadows)!)
            .assumingMemoryBound(to: LpCssShadow.self)
    }
    @inline(__always)
    var clipPathPtr: UnsafePointer<LpClipPath> {
        UnsafeRawPointer(self)
            .advanced(by: MemoryLayout<LpComputedStyle>.offset(of: \LpComputedStyle.clip_path)!)
            .assumingMemoryBound(to: LpClipPath.self)
    }
    @inline(__always)
    var maskPtr: UnsafePointer<LpCssMask> {
        UnsafeRawPointer(self)
            .advanced(by: MemoryLayout<LpComputedStyle>.offset(of: \LpComputedStyle.mask)!)
            .assumingMemoryBound(to: LpCssMask.self)
    }
    @inline(__always)
    var backdropFilterPtr: UnsafePointer<LpFilterList> {
        UnsafeRawPointer(self)
            .advanced(by: MemoryLayout<LpComputedStyle>.offset(of: \LpComputedStyle.backdrop_filter)!)
            .assumingMemoryBound(to: LpFilterList.self)
    }
}

/// Platform-independent paint placement derived from final C frame facts.
/// Matrix multiplication means parent * local, using column-vector coordinates.
internal struct NativePaintTransform {
    var a: Double = 1, b: Double = 0, c: Double = 0, d: Double = 1, tx: Double = 0, ty: Double = 0
    func times(_ v: Self) -> Self {
        .init(a: a*v.a+c*v.b, b: b*v.a+d*v.b, c: a*v.c+c*v.d, d: b*v.c+d*v.d,
              tx: a*v.tx+c*v.ty+tx, ty: b*v.tx+d*v.ty+ty)
    }
    static func translation(_ x: Double, _ y: Double) -> Self { .init(tx: x, ty: y) }
    static func localMat4(_ nodePtr: UnsafePointer<LpLayoutNode>) -> LpMat4 {
        var out = LpMat4()
        lp_mat4_identity(&out)
        let f = nodePtr.pointee.paint_facts, v = nodePtr.pointee.visual
        let stylePtr = nodePtr.stylePtr
        if (v.mask & UInt32(LP_CSS_TRANSITION_TRANSFORM)) != 0 {
            lp_mat4_from_trs_2d(Double(v.tx), Double(v.ty), Double(v.sx), Double(v.sy), Double(v.deg), Double(f.transform_origin_x), Double(f.transform_origin_y), &out)
        } else if stylePtr.transformPtr.pointee.count > 0 {
            var rx: Float = 0, ry: Float = 0, rw: Float = 0, rh: Float = 0
            lp_layout_transform_ref_box(nodePtr, &rx, &ry, &rw, &rh)
            lp_transform_build_mat4(stylePtr.transformPtr, f.transform_origin_x, f.transform_origin_y, f.transform_origin_z,
                                    rw, rh, &out)
        }
        return out
    }
    static func totalMat4(_ nodePtr: UnsafePointer<LpLayoutNode>, parent3D: LpMat4? = nil) -> LpMat4 {
        let f = nodePtr.pointee.paint_facts
        var pos = LpMat4(), localM = localMat4(nodePtr), out = LpMat4()
        lp_mat4_translate(Double(nodePtr.pointee.x + f.sticky_dx), Double(nodePtr.pointee.y + f.sticky_dy), 0, &pos)
        lp_mat4_mul(&pos, &localM, &out)
        if var p3 = parent3D, !lp_mat4_is_identity(&p3) {
            var combined = LpMat4()
            lp_mat4_mul(&p3, &out, &combined)
            out = combined
        }
        return out
    }
    static func visual(_ nodePtr: UnsafePointer<LpLayoutNode>) -> Self {
        var m4 = totalMat4(nodePtr)
        if !lp_mat4_finite(&m4) {
            return .init(a: .nan, b: .nan, c: .nan, d: .nan, tx: .nan, ty: .nan)
        }
        var aff = [Double](repeating: 0, count: 6)
        var vis = true
        let isAffine = aff.withUnsafeMutableBufferPointer { buf in
            lp_mat4_is_plane_affine(&m4, buf.baseAddress, &vis)
        }
        if isAffine {
            if !vis { return .init(a: 0, b: 0, c: 0, d: 0, tx: 0, ty: 0) }
            return .init(a: aff[0], b: aff[1], c: aff[2], d: aff[3], tx: aff[4], ty: aff[5])
        }
        let f = nodePtr.pointee.paint_facts
        return .translation(Double(nodePtr.pointee.x + f.sticky_dx), Double(nodePtr.pointee.y + f.sticky_dy))
    }
    var finite: Bool { [a,b,c,d,tx,ty].allSatisfy(\.isFinite) }
}

/// Copied canonical premultiplied BGRA8 pixels. Byte order is explicit and
/// independent of a platform bitmap's native ARGB storage interpretation.
public struct NativePaintRaster: Sendable {
    public let bytes: Data
    public let width: Int, height: Int, stride: Int
    public let x: Double, y: Double, scale: Double
    internal init(bytes: Data, width: Int, height: Int, stride: Int, x: Double, y: Double, scale: Double) {
        self.bytes = bytes; self.width = width; self.height = height; self.stride = stride
        self.x = x; self.y = y; self.scale = scale
    }
}

internal struct NativeCanvasAssets {
    let hasSource: Bool
    let backgroundColor: UInt32
    let gradient: NativePaintRaster?
    let originX: Double, originY: Double
    let suppressHtmlId: Int64?, suppressBodyId: Int64?
}

@MainActor
internal final class NativePaintNode {
    let frameNode: NativeFrameNode
    let local: NativePaintTransform, world: NativePaintTransform
    let suppressBackground: Bool
    var children: [NativePaintNode] = []
    var gradient: NativePaintRaster?
    var outerShadows: [NativePaintRaster] = [], innerShadows: [NativePaintRaster] = []
    var text: (any NativePaintText)?
    var textX: Double = 0, textY: Double = 0
    var textColorOverride: UInt32?
    var textBgColor: UInt32 = 0
    var textBgY: Double = 0, textBgHeight: Double = 0
    var textStyleOverridePtr: UnsafePointer<LpComputedStyle>?
    init(_ node: NativeFrameNode, local: NativePaintTransform, world: NativePaintTransform, suppressBackground: Bool = false) {
        frameNode = node; self.local = local; self.world = world; self.suppressBackground = suppressBackground
    }
}

/// Private, owning resources for one complete C frame. Kernel raster failures,
/// platform text failures and cumulative budgets throw before a live surface is
/// touched. Native/CoreGraphics/UIKit adapters consume this same prepared set.
@MainActor
public final class NativePaintAssets {
    public struct Limits: Sendable {
        public var nodes: Int = 100_000
        public var depth: Int = 512
        public var rasterBytes: Int = 64 * 1024 * 1024
        public init() {}
    }
    public let frame: NativeFrame
    public let viewport: NativeViewport
    public let paintInputsForHeadless: Bool
    public private(set) var nodeCount = 0, rasterBytes = 0
    public private(set) var rasters: [NativePaintRaster] = []
    internal private(set) var canvas: NativeCanvasAssets?
    internal private(set) var roots: [NativePaintNode] = []
    private let limits: Limits

    public init(frame: NativeFrame, viewport: NativeViewport, text: any NativePaintTextBackend,
                limits: Limits = .init(), paintInputsForHeadless: Bool = false) throws {
        guard limits.nodes > 0, limits.depth > 0, limits.depth <= 1024, limits.rasterBytes >= 0,
              viewport.density.isFinite, viewport.density > 0 else { throw NativeRuntimeClient.Failure("invalid paint resource limits/density") }
        self.frame = frame; self.viewport = viewport; self.limits = limits; self.paintInputsForHeadless = paintInputsForHeadless
        if let root = frame.root {
            guard let view = frame.canvas else { throw NativeRuntimeClient.Failure("canonical frame canvas unavailable") }
            var canvasGradient: NativePaintRaster?
            let originX = Double(view.positioning_box?.pointee.abs_x ?? 0)
            let originY = Double(view.positioning_box?.pointee.abs_y ?? 0)
            if let sourcePtr = view.source, sourcePtr.pointee.style.has_gradient {
                guard let boxPtr = view.positioning_box,
                      boxPtr.pointee.width.isFinite, boxPtr.pointee.height.isFinite else {
                    throw NativeRuntimeClient.Failure("invalid canvas positioning box")
                }
                let bw = Double(boxPtr.pointee.width), bh = Double(boxPtr.pointee.height)
                if bw > 0 && bh > 0 {
                    guard let gradient = sourcePtr.pointee.style.precise_gradient else {
                        throw NativeRuntimeClient.Failure("canvas gradient has no authoritative C value")
                    }
                    var prepared: OpaquePointer?
                    let status = lp_gradient_prepare(gradient, bw, bh, &prepared)
                    guard status == LP_VALUE_OK, let prepared else {
                        throw NativeRuntimeClient.Failure("canonical canvas gradient preparation refused: \(status.rawValue)")
                    }
                    defer { lp_gradient_prepared_free(prepared) }
                    var raster = LpGradientRaster()
                    let rasterStatus = lp_gradient_raster(prepared, Double(viewport.density), 0, 0, &raster)
                    guard rasterStatus == LP_VALUE_OK else {
                        throw NativeRuntimeClient.Failure("canonical canvas gradient raster refused: \(rasterStatus.rawValue)")
                    }
                    defer { lp_gradient_raster_free(&raster) }
                    let count = Int(raster.stride)*Int(raster.height)
                    try admitRaster(count)
                    guard let pixels = raster.pixels else { throw NativeRuntimeClient.Failure("empty canvas gradient pixels") }
                    let owned = NativePaintRaster(bytes: Data(bytes: pixels, count: count), width: Int(raster.width), height: Int(raster.height),
                                                  stride: Int(raster.stride), x: raster.x, y: raster.y, scale: raster.scale)
                    canvasGradient = owned
                    rasters.append(owned)
                }
            }
            let htmlId: Int64? = view.suppress_html_background ? view.positioning_box?.pointee.id : nil
            let bodyId: Int64? = view.suppress_body_background ? -3 : nil
            self.canvas = NativeCanvasAssets(hasSource: view.source != nil, backgroundColor: view.background_color,
                                             gradient: canvasGradient, originX: originX, originY: originY,
                                             suppressHtmlId: htmlId, suppressBodyId: bodyId)
            roots.append(try prepare(root, parent: .init(), depth: 0, participates: true, text: text))
        }
        for node in frame.fixedRoots { roots.append(try prepare(node, parent: .init(), depth: 0, participates: true, text: text)) }
    }

    private func admitRaster(_ size: Int) throws {
        guard size >= 0, size <= limits.rasterBytes-rasterBytes else { throw NativeRuntimeClient.Failure("cumulative paint raster budget exhausted") }
        rasterBytes += size
    }
    private func prepare(_ view: NativeFrameNode, parent: NativePaintTransform, depth: Int, participates: Bool, text: any NativePaintTextBackend) throws -> NativePaintNode {
        guard depth < limits.depth, nodeCount < limits.nodes else { throw NativeRuntimeClient.Failure("paint node/depth budget exhausted") }
        nodeCount += 1
        let (result, childParent, childParticipates) = try prepareSelf(view, parent: parent, participates: participates, text: text)
        for child in view.children {
            result.children.append(try prepare(child, parent: childParent, depth: depth + 1, participates: childParticipates, text: text))
        }
        return result
    }

    @inline(never)
    private func prepareSelf(_ view: NativeFrameNode, parent: NativePaintTransform, participates: Bool, text: any NativePaintTextBackend) throws -> (NativePaintNode, NativePaintTransform, Bool) {
        let nodePtr = view.nativeNode
        let stylePtr = nodePtr.stylePtr
        let local = NativePaintTransform.visual(nodePtr), world = parent.times(local)
        guard local.finite, world.finite else { throw NativeRuntimeClient.Failure("nonfinite frame paint transform") }
        let nodeId = nodePtr.pointee.id
        let suppressBg = (canvas?.suppressHtmlId == nodeId) || (canvas?.suppressBodyId == nodeId)
        let result = NativePaintNode(view, local: local, world: world, suppressBackground: suppressBg)
        let nonSingular = world.a*world.d - world.b*world.c != 0
        let laidOut = nodePtr.pointee.laid_out
        let opacity = nodePtr.pointee.visual.opacity
        let selfParticipates = participates && laidOut && opacity > 0 && nonSingular
        let width = nodePtr.pointee.width
        let boxHeight = nodePtr.pointee.paint_facts.box_height
        if selfParticipates && stylePtr.pointee.visible && width > 0 && boxHeight > 0 {
            let scale = Double(viewport.density) * max(hypot(world.a,world.b),hypot(world.c,world.d))
            let phaseX = world.tx*Double(viewport.density)-floor(world.tx*Double(viewport.density))
            let phaseY = world.ty*Double(viewport.density)-floor(world.ty*Double(viewport.density))
            // A singular transform paints no area. There is no lower-resolution
            // fallback when a nondegenerate transform exceeds a kernel budget.
            if nonSingular {
                if !suppressBg && stylePtr.pointee.has_gradient {
                    guard let gradient = stylePtr.pointee.precise_gradient else { throw NativeRuntimeClient.Failure("gradient has no authoritative C value") }
                    var prepared: OpaquePointer?
                    let status = lp_gradient_prepare(gradient, Double(width), Double(boxHeight), &prepared)
                    guard status == LP_VALUE_OK, let prepared else { throw NativeRuntimeClient.Failure("canonical gradient preparation refused: \(status.rawValue)") }
                    defer { lp_gradient_prepared_free(prepared) }
                    var raster = LpGradientRaster()
                    let rasterStatus = lp_gradient_raster(prepared, scale, phaseX, phaseY, &raster)
                    guard rasterStatus == LP_VALUE_OK else { throw NativeRuntimeClient.Failure("canonical gradient raster refused: \(rasterStatus.rawValue)") }
                    defer { lp_gradient_raster_free(&raster) }
                    let count = Int(raster.stride)*Int(raster.height)
                    try admitRaster(count)
                    guard let pixels = raster.pixels else { throw NativeRuntimeClient.Failure("empty gradient pixels") }
                    result.gradient = .init(bytes: Data(bytes: pixels, count: count), width: Int(raster.width), height: Int(raster.height),
                                            stride: Int(raster.stride), x: raster.x, y: raster.y, scale: raster.scale)
                    rasters.append(result.gradient!)
                }
                let shadowCount = Int(stylePtr.pointee.shadow_count)
                if shadowCount > 0 {
                    let shadowsBase = stylePtr.shadowsPtr
                    for i in stride(from: shadowCount - 1, through: 0, by: -1) {
                        let shadow = shadowsBase[i]
                        if (shadow.color >> 24) != 0 {
                            if let raster = try prepareShadow(nodePtr, shadow, scale: scale, phaseX: phaseX, phaseY: phaseY) {
                                rasters.append(raster)
                                if shadow.inset { result.innerShadows.append(raster) } else { result.outerShadows.append(raster) }
                            }
                        }
                    }
                }
            }
            let kind = nodePtr.pointee.kind
            if kind == LP_LN_TEXT || kind == LP_LN_BUTTON {
                if let pointer = nodePtr.pointee.display_text, pointer.pointee != 0 {
                    let padLeft = nodePtr.pointee.pad_left, padRight = nodePtr.pointee.pad_right
                    let padTop = nodePtr.pointee.pad_top, padBottom = nodePtr.pointee.pad_bottom
                    let availWidth = max(0, width - padLeft - padRight)
                    let wrapOverride = nodePtr.pointee.paint_facts.text_wrap_width
                    let narrowed = wrapOverride.isFinite && wrapOverride > 0.5 && wrapOverride < availWidth - 0.125
                    let textWidth = narrowed ? wrapOverride : availWidth
                    let height = max(0, boxHeight - padTop - padBottom)
                    let typography = nodePtr.pointee.paint_facts.typography
                    let effClamp = nodePtr.pointee.paint_facts.effective_line_clamp > 0 ? nodePtr.pointee.paint_facts.effective_line_clamp : stylePtr.pointee.line_clamp
                    let multiline = nodePtr.pointee.multiline
                    let maxLines = kind == LP_LN_BUTTON && !multiline ? 1 : effClamp
                    let count = strlen(pointer)
                    let wm = stylePtr.pointee.writing_mode
                    let maxWidth: Float = lp_wm_is_vertical(wm) ? height : textWidth
                    var request = LpNativeTextRequest(text: .init(data: UnsafeRawPointer(pointer).assumingMemoryBound(to: UInt8.self), length: count),
                        style: stylePtr, font_css_px: typography.font_css_px, line_height_css_px: typography.line_height_css_px,
                        half_leading_css_px: typography.half_leading_css_px, max_width_css_px: maxWidth,
                        max_lines: maxLines, viewport: viewport.cValue)
                    let prepared: any NativePaintText = try text.prepareText(&request)
                    let measured = prepared.metrics
                    guard measured.logical_width_css_px.isFinite, measured.logical_height_css_px.isFinite, measured.last_line_width_css_px.isFinite,
                          measured.logical_width_css_px >= 0, measured.logical_height_css_px >= 0, measured.last_line_width_css_px >= 0, measured.lines > 0 else {
                        throw NativeRuntimeClient.Failure("invalid prepared text metrics")
                    }
                    var alignDx: Double = 0
                    if narrowed && !lp_wm_is_vertical(wm) {
                        let ta = stylePtr.pointee.text_align
                        if ta == LP_TA_CENTER { alignDx = Double(availWidth - textWidth) * 0.5 }
                        else if ta == LP_TA_RIGHT || ta == LP_TA_END { alignDx = Double(availWidth - textWidth) }
                    }
                    result.text = prepared; result.textX = Double(padLeft) + alignDx; result.textY = Double(padTop)
                    if kind == LP_LN_BUTTON && !multiline && !lp_wm_is_vertical(wm) {
                        result.textY += Double(max(0,(height-Float(measured.lines)*typography.line_height_css_px)*0.5))
                    }
                }
            } else if paintInputsForHeadless && kind == LP_LN_INPUT && nodePtr.pointee.host_child_count == 0 {
                let valPtr: UnsafePointer<CChar>? = nodePtr.pointee.text.map { UnsafePointer($0) }
                let hasVal = valPtr != nil && valPtr!.pointee != 0
                let phPtr: UnsafePointer<CChar>? = hasVal ? nil : lp_layout_placeholder_text(nodePtr)
                let drawPtr: UnsafePointer<CChar>? = hasVal ? valPtr : phPtr
                if let pointer = drawPtr, pointer.pointee != 0 {
                    let padLeft = nodePtr.pointee.pad_left, padRight = nodePtr.pointee.pad_right
                    let padTop = nodePtr.pointee.pad_top, padBottom = nodePtr.pointee.pad_bottom
                    let availWidth = max(0, width - padLeft - padRight)
                    let height = max(0, boxHeight - padTop - padBottom)
                    let typography = nodePtr.pointee.paint_facts.typography
                    let activeStylePtr: UnsafePointer<LpComputedStyle> = hasVal ? stylePtr : (lp_layout_placeholder_style(nodePtr) ?? stylePtr)
                    let fontPx: Float = activeStylePtr.pointee.font_size > 0 ? activeStylePtr.pointee.font_size : typography.font_css_px
                    let computedLh = lp_computed_line_height_px(activeStylePtr, fontPx)
                    let lhPx: Float = computedLh > 0 ? computedLh : (hasVal ? typography.line_height_css_px : max(fontPx * 1.2, typography.line_height_css_px))
                    let halfLead: Float = max(0, (lhPx - fontPx) * 0.5)
                    let multiline = nodePtr.pointee.multiline
                    let maxLines: Int32 = multiline ? 0 : 1
                    let count = strlen(pointer)
                    var request = LpNativeTextRequest(text: .init(data: UnsafeRawPointer(pointer).assumingMemoryBound(to: UInt8.self), length: count),
                        style: activeStylePtr, font_css_px: fontPx, line_height_css_px: lhPx,
                        half_leading_css_px: halfLead, max_width_css_px: availWidth,
                        max_lines: maxLines, viewport: viewport.cValue)
                    let prepared: any NativePaintText = try text.prepareText(&request)
                    let measured = prepared.metrics
                    result.text = prepared
                    result.textX = Double(padLeft)
                    result.textY = Double(padTop)
                    if !multiline {
                        result.textY += Double(max(0, (height - Float(measured.lines) * lhPx) * 0.5))
                    }
                    if !hasVal {
                        result.textColorOverride = lp_layout_placeholder_color(nodePtr)
                        result.textBgColor = lp_layout_placeholder_bg_color(nodePtr)
                        result.textBgY = multiline ? Double(padTop) : Double(padTop + max(0, (height - lhPx) * 0.5))
                        result.textBgHeight = multiline ? Double(height) : Double(min(height, lhPx))
                        result.textStyleOverridePtr = activeStylePtr
                    }
                }
            }
        }
        let childParticipates = participates && laidOut && opacity > 0 && (nonSingular || stylePtr.pointee.preserve_3d)
        let childParent = (nonSingular ? world : .init()).times(.translation(-Double(nodePtr.pointee.scroll_offset_x),-Double(nodePtr.pointee.scroll_offset_y)))
        return (result, childParent, childParticipates)
    }

    private func prepareShadow(_ nodePtr: UnsafePointer<LpLayoutNode>, _ shadow: LpCssShadow, scale: Double, phaseX: Double, phaseY: Double) throws -> NativePaintRaster? {
        let stylePtr = nodePtr.stylePtr
        var request = LpShadowRequest()
        request.width = Double(nodePtr.pointee.width); request.height = Double(nodePtr.pointee.paint_facts.box_height)
        request.dx = Double(shadow.offset_x); request.dy = Double(shadow.offset_y); request.blur = Double(shadow.blur); request.spread = Double(shadow.spread)
        request.scale = scale; request.phase_x = phaseX; request.phase_y = phaseY; request.inset = shadow.inset ? 1 : 0
        let rTuple = nodePtr.pointee.paint_facts.radii
        let radii = [rTuple.0, rTuple.1, rTuple.2, rTuple.3]
        withUnsafeMutableBytes(of: &request.rx) { bytes in for i in 0..<4 { bytes.bindMemory(to: Double.self)[i] = Double(radii[i]) } }
        withUnsafeMutableBytes(of: &request.ry) { bytes in for i in 0..<4 { bytes.bindMemory(to: Double.self)[i] = Double(radii[i]) } }
        let borders = [stylePtr.pointee.border_top,stylePtr.pointee.border_right,stylePtr.pointee.border_bottom,stylePtr.pointee.border_left]
        withUnsafeMutableBytes(of: &request.border) { bytes in for i in 0..<4 { bytes.bindMemory(to: Double.self)[i] = Double(borders[i]) } }
        var mask = LpShadowMask()
        let status = lp_shadow_mask_build(&request, &mask)
        if status == LP_SHADOW_EMPTY { return nil }
        guard status == LP_SHADOW_OK else { throw NativeRuntimeClient.Failure("canonical shadow raster refused: \(status.rawValue)") }
        defer { lp_shadow_mask_free(&mask) }
        let count = Int(mask.width)*Int(mask.height)
        try admitRaster(count*4)
        guard let alpha = mask.alpha, mask.stride == mask.width else { throw NativeRuntimeClient.Failure("invalid shadow mask storage") }
        let color = shadow.color, ca = color >> 24, red = (color >> 16)&255, green = (color >> 8)&255, blue = color&255
        var bytes = Data(count: count*4)
        bytes.withUnsafeMutableBytes { (pixels: UnsafeMutableRawBufferPointer) in
            for i in 0..<count {
                let a = (UInt32(alpha[i])*ca+127)/255
                pixels[i*4] = UInt8((blue*a+127)/255); pixels[i*4+1] = UInt8((green*a+127)/255)
                pixels[i*4+2] = UInt8((red*a+127)/255); pixels[i*4+3] = UInt8(a)
            }
        }
        return .init(bytes: bytes, width: Int(mask.width), height: Int(mask.height), stride: Int(mask.width)*4, x: mask.x, y: mask.y, scale: mask.scale)
    }
}
