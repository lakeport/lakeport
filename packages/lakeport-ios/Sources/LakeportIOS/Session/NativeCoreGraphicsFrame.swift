#if canImport(CoreGraphics) && canImport(CoreText)
import CLakeportLP2
import CoreGraphics
import CoreText
import Foundation
#if canImport(ImageIO)
import ImageIO
#endif

/// One already rendered candidate image and its owning canonical C frame.
/// Platform surfaces publish the image; draw callbacks never enter Lean,
/// shape text, allocate kernel rasters or run another CSS/layout engine.
@MainActor
public final class NativeCoreGraphicsFrame {
    public let assets: NativePaintAssets
    public let image: CGImage

    private struct Raster {
        let image: CGImage, rect: CGRect
    }
    private final class Node {
        let source: NativePaintNode
        let outer: CGPath, inner: CGPath
        let gradient: Raster?
        let outerShadows: [Raster], innerShadows: [Raster]
        let text: NativeCoreTextParagraph?
        let contentImage: CGImage?
        let fitAttr: String?
        let isImageElement: Bool
        var children: [Node] = []
        init(source: NativePaintNode, outer: CGPath, inner: CGPath, gradient: Raster?,
             outerShadows: [Raster], innerShadows: [Raster], text: NativeCoreTextParagraph?,
             contentImage: CGImage? = nil, fitAttr: String? = nil, isImageElement: Bool = false) {
            self.source = source; self.outer = outer; self.inner = inner; self.gradient = gradient
            self.outerShadows = outerShadows; self.innerShadows = innerShadows; self.text = text
            self.contentImage = contentImage; self.fitAttr = fitAttr; self.isImageElement = isImageElement
        }
    }

    /// Inputs and `<native-view>` nodes require a native-control adopter.
    /// When `nativeInputControls` is false, the bitmap refuses editable controls
    /// so it never paints a fake non-editable field. When `nativeViewAdopter` is
    /// false, `<native-view>` nodes are refused explicitly.
    public init(assets: NativePaintAssets, nativeInputControls: Bool = false,
                nativeViewAdopter: Bool = false,
                imageProvider: (@MainActor (String) -> CGImage?)? = nil,
                maxPixels: Int = 16*1024*1024) throws {
        let viewport = assets.viewport
        let width = ceil(Double(viewport.width)*Double(viewport.density)), height = ceil(Double(viewport.height)*Double(viewport.density))
        guard width.isFinite, height.isFinite, width >= 1, height >= 1, width <= 8192, height <= 8192,
              maxPixels > 0, width*height <= Double(maxPixels) else { throw NativeRuntimeClient.Failure("candidate bitmap budget exhausted") }
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else { throw NativeRuntimeClient.Failure("sRGB bitmap space unavailable") }
        let canvasGradient = try assets.canvas?.gradient.map { try Self.raster($0, colorSpace: colorSpace) }
        var imageCache: [String: CGImage?] = [:]
        let roots = try assets.roots.map {
            try Self.prepare($0, colorSpace: colorSpace,
                             nativeInputs: nativeInputControls || assets.paintInputsForHeadless,
                             nativeViews: nativeViewAdopter,
                             imageProvider: imageProvider, imageCache: &imageCache)
        }
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let context = CGContext(data: nil, width: Int(width), height: Int(height), bitsPerComponent: 8,
                                      bytesPerRow: Int(width)*4, space: colorSpace, bitmapInfo: bitmapInfo) else {
            throw NativeRuntimeClient.Failure("candidate bitmap allocation refused")
        }
        context.translateBy(x: 0,y: CGFloat(height))
        context.scaleBy(x: CGFloat(viewport.density),y: -CGFloat(viewport.density))
        let viewportRect = CGRect(x: 0,y: 0,width: CGFloat(viewport.width),height: CGFloat(viewport.height))
        context.clip(to: viewportRect)
        if let canvas = assets.canvas {
            // Explicit native surface policy matching Linux Cairo and Windows D2D.
            context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
            context.fill(viewportRect)
            if canvas.hasSource {
                context.setFillColor(Self.rgba(canvas.backgroundColor))
                context.fill(viewportRect)
                if let gradient = canvasGradient, gradient.rect.width > 0, gradient.rect.height > 0 {
                    Self.drawTiledRaster(gradient, originX: CGFloat(canvas.originX), originY: CGFloat(canvas.originY), viewport: viewportRect, context: context)
                }
            }
        }
        for root in roots { Self.draw(root, context: context) }
        guard let image = context.makeImage() else { throw NativeRuntimeClient.Failure("candidate bitmap image allocation refused") }
        self.assets = assets; self.image = image
    }

    private static func rgba(_ value: UInt32) -> CGColor {
        CGColor(srgbRed: CGFloat((value>>16)&255)/255, green: CGFloat((value>>8)&255)/255,
                blue: CGFloat(value&255)/255, alpha: CGFloat(value>>24)/255)
    }
    private static func raster(_ source: NativePaintRaster, colorSpace: CGColorSpace) throws -> Raster {
        guard source.width > 0, source.height > 0, source.stride == source.width*4,
              source.bytes.count == source.stride*source.height, source.scale.isFinite, source.scale > 0,
              let provider = CGDataProvider(data: source.bytes as CFData) else { throw NativeRuntimeClient.Failure("invalid owned BGRA raster") }
        let info = CGBitmapInfo(rawValue: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue)
        guard let image = CGImage(width: source.width,height: source.height,bitsPerComponent: 8,bitsPerPixel: 32,
                                  bytesPerRow: source.stride,space: colorSpace,bitmapInfo: info,provider: provider,
                                  decode: nil,shouldInterpolate: false,intent: .defaultIntent) else {
            throw NativeRuntimeClient.Failure("canonical BGRA image creation refused")
        }
        return .init(image: image,rect: CGRect(x: source.x,y: source.y,width: Double(source.width)/source.scale,height: Double(source.height)/source.scale))
    }
    private static func normalizeExifOrientation(_ img: CGImage, orientation: UInt32, colorSpace: CGColorSpace) -> CGImage {
        guard orientation >= 2 && orientation <= 8 else { return img }
        let iw = img.width, ih = img.height
        let swap = (orientation >= 5 && orientation <= 8)
        let ow = swap ? ih : iw, oh = swap ? iw : ih
        let info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let ctx = CGContext(data: nil, width: ow, height: oh, bitsPerComponent: 8,
                                  bytesPerRow: ow * 4, space: colorSpace, bitmapInfo: info) else { return img }
        let w = CGFloat(ow), h = CGFloat(oh)
        switch orientation {
        case 2: ctx.translateBy(x: w, y: 0); ctx.scaleBy(x: -1, y: 1)
        case 3: ctx.translateBy(x: w, y: h); ctx.rotate(by: .pi)
        case 4: ctx.translateBy(x: 0, y: h); ctx.scaleBy(x: 1, y: -1)
        case 5: ctx.translateBy(x: 0, y: h); ctx.rotate(by: -.pi / 2); ctx.scaleBy(x: -1, y: 1); ctx.translateBy(x: -CGFloat(iw), y: 0)
        case 6: ctx.translateBy(x: 0, y: h); ctx.rotate(by: -.pi / 2)
        case 7: ctx.translateBy(x: w, y: 0); ctx.rotate(by: .pi / 2); ctx.scaleBy(x: -1, y: 1); ctx.translateBy(x: -CGFloat(iw), y: 0)
        case 8: ctx.translateBy(x: w, y: 0); ctx.rotate(by: .pi / 2)
        default: break
        }
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: CGFloat(iw), height: CGFloat(ih)))
        return ctx.makeImage() ?? img
    }
    private static func decodeImage(src: String, colorSpace: CGColorSpace, applyExif: Bool = true, maxBytes: Int = 32 * 1024 * 1024) -> CGImage? {
        #if canImport(ImageIO)
        let data: Data?
        if src.hasPrefix("data:") {
            guard let comma = src.firstIndex(of: ",") else { return nil }
            let meta = src[src.index(src.startIndex, offsetBy: 5)..<comma]
            let payload = String(src[src.index(after: comma)...])
            if meta.lowercased().contains(";base64") {
                data = Data(base64Encoded: payload, options: [.ignoreUnknownCharacters])
            } else {
                data = (payload.removingPercentEncoding ?? payload).data(using: .utf8)
            }
        } else {
            let url: URL
            if src.hasPrefix("file://"), let parsed = URL(string: src), parsed.isFileURL {
                url = parsed
            } else if src.hasPrefix("/") {
                url = URL(fileURLWithPath: src)
            } else if !src.isEmpty && !src.contains("://") && !src.hasPrefix("//") && !src.contains("..") {
                url = URL(fileURLWithPath: src, relativeTo: URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)).standardizedFileURL
            } else {
                return nil
            }
            guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
                  let size = (attrs[.size] as? NSNumber)?.intValue,
                  size > 0 && size <= maxBytes else { return nil }
            data = try? Data(contentsOf: url, options: .mappedIfSafe)
        }
        guard let bytes = data, !bytes.isEmpty, bytes.count <= maxBytes,
              let imgSrc = CGImageSourceCreateWithData(bytes as CFData, nil),
              CGImageSourceGetCount(imgSrc) > 0,
              let rawImg = CGImageSourceCreateImageAtIndex(imgSrc, 0, nil) else { return nil }
        if !applyExif {
            return rawImg
        }
        var orientation: UInt32 = 1
        if let props = CGImageSourceCopyPropertiesAtIndex(imgSrc, 0, nil) as? [CFString: Any],
           let orientNum = props[kCGImagePropertyOrientation] as? NSNumber {
            orientation = orientNum.uint32Value
        }
        return normalizeExifOrientation(rawImg, orientation: orientation, colorSpace: colorSpace)
        #else
        return nil
        #endif
    }
    private struct DecodedExternalImg {
        let layerIndex: Int
        let bytes: Data
        let width: Int
        let height: Int
        let stride: Int
    }
    private static func decodeExternalImageBytes(src: String, layerIndex: Int, colorSpace: CGColorSpace,
                                                 applyExif: Bool, bitmapInfo: UInt32) -> DecodedExternalImg? {
        guard let decoded = decodeImage(src: src, colorSpace: colorSpace, applyExif: applyExif) else { return nil }
        let iw = decoded.width, ih = decoded.height
        guard iw > 0, ih > 0, iw <= 8192, ih <= 8192 else { return nil }
        let istride = iw * 4
        var buf = Data(count: istride * ih)
        let okDec = buf.withUnsafeMutableBytes { raw -> Bool in
            guard let ptr = raw.baseAddress,
                  let ctx = CGContext(data: ptr, width: iw, height: ih, bitsPerComponent: 8,
                                      bytesPerRow: istride, space: colorSpace, bitmapInfo: bitmapInfo) else {
                return false
            }
            ctx.draw(decoded, in: CGRect(x: 0, y: 0, width: CGFloat(iw), height: CGFloat(ih)))
            return true
        }
        guard okDec else { return nil }
        return DecodedExternalImg(layerIndex: layerIndex, bytes: buf, width: iw, height: ih, stride: istride)
    }
    private static func withExternalImages<R>(_ items: [DecodedExternalImg],
                                              _ body: (UnsafePointer<LpMaskExternalImage>?, Int) -> R) -> R {
        if items.isEmpty { return body(nil, 0) }
        var structs: [LpMaskExternalImage] = []
        structs.reserveCapacity(items.count)
        func step(_ idx: Int) -> R {
            if idx == items.count {
                return structs.withUnsafeBufferPointer { bp in
                    body(bp.baseAddress, bp.count)
                }
            }
            let item = items[idx]
            return item.bytes.withUnsafeBytes { raw in
                var ext = LpMaskExternalImage()
                ext.layer_index = UInt8(item.layerIndex)
                ext.pixels = raw.baseAddress?.assumingMemoryBound(to: UInt8.self)
                ext.width = UInt32(item.width)
                ext.height = UInt32(item.height)
                ext.stride = UInt32(item.stride)
                ext.format = LP_FILTER_FMT_BGRA8_PREMUL
                structs.append(ext)
                return step(idx + 1)
            }
        }
        return step(0)
    }
    private static func prepare(_ source: NativePaintNode, colorSpace: CGColorSpace, nativeInputs: Bool,
                                nativeViews: Bool,
                                imageProvider: (@MainActor (String) -> CGImage?)?,
                                imageCache: inout [String: CGImage?]) throws -> Node {
        let (result, recurseChildren) = try prepareSelf(source, colorSpace: colorSpace, nativeInputs: nativeInputs,
                                                        nativeViews: nativeViews, imageProvider: imageProvider, imageCache: &imageCache)
        if recurseChildren {
            result.children = try source.children.map {
                try prepare($0, colorSpace: colorSpace, nativeInputs: nativeInputs, nativeViews: nativeViews,
                            imageProvider: imageProvider, imageCache: &imageCache)
            }
        }
        return result
    }

    @inline(never)
    private static func prepareSelf(_ source: NativePaintNode, colorSpace: CGColorSpace, nativeInputs: Bool,
                                    nativeViews: Bool,
                                    imageProvider: (@MainActor (String) -> CGImage?)?,
                                    imageCache: inout [String: CGImage?]) throws -> (Node, Bool) {
        let nodePtr = source.frameNode.nativeNode
        let stylePtr = nodePtr.stylePtr
        var kind = LP_CONTENT_CONTAINER
        var isImgEl = false
        var contentImg: CGImage? = nil
        var fitAttr: String? = nil
        if nodePtr.pointee.native_mounted && !nativeViews { throw NativeRuntimeClient.Failure("Apple native-view painter adoption is pending") }
        if let element = source.frameNode.element, lp_element_props_kind(element,&kind) {
            if kind == LP_CONTENT_NATIVE_VIEW && !nativeViews {
                throw NativeRuntimeClient.Failure("Apple native-view resource adapter is pending")
            }
            if kind == LP_CONTENT_IMAGE {
                isImgEl = true
                if let fitPtr = lp_element_attr(element, "fit") {
                    fitAttr = String(cString: fitPtr)
                }
                if let srcPtr = lp_element_attr(element, "src") {
                    let srcStr = String(cString: srcPtr)
                    if !srcStr.isEmpty {
                        let applyExif = stylePtr.pointee.image_orientation != LP_IO_NONE
                        let cacheKey = applyExif ? srcStr : ("noexif:" + srcStr)
                        if let cached = imageCache[cacheKey] {
                            contentImg = cached
                        } else {
                            let decoded = (applyExif ? imageProvider?(srcStr) : nil) ?? decodeImage(src: srcStr, colorSpace: colorSpace, applyExif: applyExif)
                            imageCache[cacheKey] = decoded
                            contentImg = decoded
                        }
                    }
                }
            }
        }
        if nodePtr.pointee.kind == LP_LN_INPUT && nodePtr.pointee.host_child_count == 0 && !nativeInputs { throw NativeRuntimeClient.Failure("native input-control adopter is required") }
        if nodePtr.pointee.error_height > 0 && !nativeInputs { throw NativeRuntimeClient.Failure("Apple inline input error typography adoption is pending") }
        let rTuple = nodePtr.pointee.paint_facts.radii
        let radii = [CGFloat(rTuple.0), CGFloat(rTuple.1), CGFloat(rTuple.2), CGFloat(rTuple.3)]
        let w = CGFloat(nodePtr.pointee.width), h = CGFloat(nodePtr.pointee.paint_facts.box_height)
        let borders = [stylePtr.pointee.border_top,stylePtr.pointee.border_right,stylePtr.pointee.border_bottom,stylePtr.pointee.border_left].map { CGFloat($0) }
        let outer = rounded(CGRect(x: 0,y: 0,width: w,height: h),rx: radii,ry: radii)
        let inner = rounded(CGRect(x: borders[3],y: borders[0],width: max(0,w-borders[1]-borders[3]),height: max(0,h-borders[0]-borders[2])),
                            rx: [max(0,radii[0]-borders[3]),max(0,radii[1]-borders[1]),max(0,radii[2]-borders[1]),max(0,radii[3]-borders[3])],
                            ry: [max(0,radii[0]-borders[0]),max(0,radii[1]-borders[0]),max(0,radii[2]-borders[2]),max(0,radii[3]-borders[2])])
        let glyphs: NativeCoreTextParagraph?
        if let text = source.text {
            guard let paragraph = text as? NativeCoreTextParagraph else { throw NativeRuntimeClient.Failure("prepared glyph resource is not Core Text") }
            glyphs = paragraph
        } else { glyphs = nil }
        let result = Node(source: source,outer: outer,inner: inner,gradient: try source.gradient.map { try raster($0,colorSpace: colorSpace) },
                          outerShadows: try source.outerShadows.map { try raster($0,colorSpace: colorSpace) },
                          innerShadows: try source.innerShadows.map { try raster($0,colorSpace: colorSpace) },text: glyphs,
                          contentImage: contentImg, fitAttr: fitAttr, isImageElement: isImgEl)
        return (result, !nodePtr.pointee.svg_container)
    }
    private static func rounded(_ rect: CGRect, rx inputX: [CGFloat], ry inputY: [CGFloat]) -> CGPath {
        // Circular frame radii are already clamped by C. Inner border radii
        // subtract their respective sides. These are paint path primitives.
        let p = CGMutablePath(), k: CGFloat = 0.5522847498307936
        let x = rect.minX, y = rect.minY, r = rect.maxX, b = rect.maxY
        var scale: CGFloat = 1
        for (sum,limit) in [(inputX[0]+inputX[1],rect.width),(inputX[3]+inputX[2],rect.width),
                            (inputY[0]+inputY[3],rect.height),(inputY[1]+inputY[2],rect.height)] where sum > 0 {
            scale = min(scale,max(0,limit)/sum)
        }
        let rx = inputX.map { $0*scale }, ry = inputY.map { $0*scale }
        p.move(to: CGPoint(x: x+rx[0],y: y)); p.addLine(to: CGPoint(x: r-rx[1],y: y))
        p.addCurve(to: CGPoint(x: r,y: y+ry[1]),control1: CGPoint(x: r-rx[1]*(1-k),y: y),control2: CGPoint(x: r,y: y+ry[1]*(1-k)))
        p.addLine(to: CGPoint(x: r,y: b-ry[2]))
        p.addCurve(to: CGPoint(x: r-rx[2],y: b),control1: CGPoint(x: r,y: b-ry[2]*(1-k)),control2: CGPoint(x: r-rx[2]*(1-k),y: b))
        p.addLine(to: CGPoint(x: x+rx[3],y: b))
        p.addCurve(to: CGPoint(x: x,y: b-ry[3]),control1: CGPoint(x: x+rx[3]*(1-k),y: b),control2: CGPoint(x: x,y: b-ry[3]*(1-k)))
        p.addLine(to: CGPoint(x: x,y: y+ry[0]))
        p.addCurve(to: CGPoint(x: x+rx[0],y: y),control1: CGPoint(x: x,y: y+ry[0]*(1-k)),control2: CGPoint(x: x+rx[0]*(1-k),y: y))
        p.closeSubpath(); return p
    }
    private static func drawRaster(_ raster: Raster, _ context: CGContext) {
        context.saveGState(); context.interpolationQuality = .none
        context.translateBy(x: raster.rect.minX,y: raster.rect.maxY); context.scaleBy(x: 1,y: -1)
        context.draw(raster.image,in: CGRect(origin: .zero,size: raster.rect.size)); context.restoreGState()
    }
    private static func drawTiledRaster(_ raster: Raster, originX: CGFloat, originY: CGFloat, viewport: CGRect, context: CGContext) {
        let tw = raster.rect.width, th = raster.rect.height
        guard tw > 0, th > 0 else { return }
        let startX = originX + floor((viewport.minX - originX) / tw) * tw
        let startY = originY + floor((viewport.minY - originY) / th) * th
        context.saveGState(); context.interpolationQuality = .none
        var y = startY
        while y < viewport.maxY {
            var x = startX
            while x < viewport.maxX {
                context.saveGState()
                context.translateBy(x: x, y: y + th); context.scaleBy(x: 1, y: -1)
                context.draw(raster.image, in: CGRect(origin: .zero, size: raster.rect.size))
                context.restoreGState()
                x += tw
            }
            y += th
        }
        context.restoreGState()
    }
    private static func drawBorders(_ node: Node, _ context: CGContext) {
        let value = node.source.frameNode.nativeNode.pointee, s = value.style
        let widths = [s.border_top,s.border_right,s.border_bottom,s.border_left].map { CGFloat($0) }
        let styles = withUnsafeBytes(of: value.visual.border_styles) { Array($0.bindMemory(to: LpBorderStyle.self)) }
        let colors = withUnsafeBytes(of: value.visual.border_colors) { Array($0.bindMemory(to: UInt32.self)) }
        let w = CGFloat(value.width), h = CGFloat(value.paint_facts.box_height)
        let outside = [CGPoint(x: 0,y: 0),CGPoint(x: w,y: 0),CGPoint(x: w,y: h),CGPoint(x: 0,y: h)]
        let inside = [CGPoint(x: widths[3],y: widths[0]),CGPoint(x: w-widths[1],y: widths[0]),
                      CGPoint(x: w-widths[1],y: h-widths[2]),CGPoint(x: widths[3],y: h-widths[2])]
        for side in 0..<4 where widths[side] > 0 && styles[side] != LP_BORDER_NONE && styles[side] != LP_BORDER_HIDDEN && colors[side] >> 24 != 0 {
            let next = (side+1)%4, clip = CGMutablePath()
            clip.move(to: outside[side]); clip.addLine(to: outside[next]); clip.addLine(to: inside[next]); clip.addLine(to: inside[side]); clip.closeSubpath()
            context.saveGState(); context.addPath(clip); context.clip()
            if styles[side] == LP_BORDER_SOLID || (styles[side] == LP_BORDER_DOUBLE && widths[side] < 3) {
                context.addPath(node.outer); context.addPath(node.inner); context.setFillColor(rgba(colors[side])); context.drawPath(using: .eoFill)
            } else if styles[side] == LP_BORDER_DOUBLE {
                let bw = widths[side], bar = max(1, floor(bw / 3)), ins = bw - bar
                context.setFillColor(rgba(colors[side]))
                let outerIn = CGRect(x: bar, y: bar, width: max(0, w - 2 * bar), height: max(0, h - 2 * bar))
                context.addPath(node.outer)
                if outerIn.width > 0 && outerIn.height > 0 { context.addRect(outerIn) }
                context.drawPath(using: .eoFill)
                let innerOut = CGRect(x: ins, y: ins, width: max(0, w - 2 * ins), height: max(0, h - 2 * ins))
                if innerOut.width > 0 && innerOut.height > 0 {
                    context.addRect(innerOut)
                    context.addPath(node.inner)
                    context.drawPath(using: .eoFill)
                }
            } else {
                context.addPath(node.outer); context.clip(); context.setStrokeColor(rgba(colors[side])); context.setLineWidth(widths[side]*2)
                context.setLineCap(styles[side] == LP_BORDER_DOTTED ? .round : .butt)
                context.setLineDash(phase: 0,lengths: styles[side] == LP_BORDER_DOTTED ? [0,max(1,widths[side]*2)] : [widths[side]*3,widths[side]*2])
                context.addPath(node.outer); context.strokePath()
            }
            context.restoreGState()
        }
    }
    private static func outlineShadeColor(_ rgbaVal: UInt32, lighten: Bool) -> UInt32 {
        let a = (rgbaVal >> 24) & 0xFF
        var r = (rgbaVal >> 16) & 0xFF
        var g = (rgbaVal >> 8) & 0xFF
        var b = rgbaVal & 0xFF
        if lighten {
            r = r + ((255 - r) * 2) / 5
            g = g + ((255 - g) * 2) / 5
            b = b + ((255 - b) * 2) / 5
        } else {
            r = (r * 3) / 5
            g = (g * 3) / 5
            b = (b * 3) / 5
        }
        return (a << 24) | (r << 16) | (g << 8) | b
    }
    private static func drawColumnRules(_ node: Node, _ context: CGContext) {
        let value = node.source.frameNode.nativeNode.pointee
        guard let rules = value.col_rules, value.col_rule_count > 0 else { return }
        let s = value.style
        let st = s.column_rule_style
        guard st != LP_BORDER_NONE && st != LP_BORDER_HIDDEN else { return }
        let col = s.column_rule_color
        guard (col >> 24) != 0 else { return }
        context.saveGState()
        if value.scroll_offset_x != 0 || value.scroll_offset_y != 0 {
            context.translateBy(x: -CGFloat(value.scroll_offset_x), y: -CGFloat(value.scroll_offset_y))
        }
        for i in 0..<Int(value.col_rule_count) {
            let r = rules[i]
            if r.w <= 0 || r.h <= 0 { continue }
            let rx = CGFloat(r.x), ry = CGFloat(r.y), rw = CGFloat(r.w), rh = CGFloat(r.h)
            switch st {
            case LP_BORDER_SOLID:
                context.setFillColor(rgba(col))
                context.fill(CGRect(x: rx, y: ry, width: rw, height: rh))
            case LP_BORDER_DASHED, LP_BORDER_DOTTED:
                context.saveGState()
                context.setStrokeColor(rgba(col))
                context.setLineWidth(rw)
                context.setLineCap(.butt)
                let dashes: [CGFloat] = (st == LP_BORDER_DASHED)
                    ? [max(3, rw * 3), max(2, rw * 2)]
                    : [max(1, rw), max(1.5, rw * 1.5)]
                context.setLineDash(phase: 0, lengths: dashes)
                context.move(to: CGPoint(x: rx + rw * 0.5, y: ry))
                context.addLine(to: CGPoint(x: rx + rw * 0.5, y: ry + rh))
                context.strokePath()
                context.restoreGState()
            case LP_BORDER_DOUBLE:
                context.setFillColor(rgba(col))
                if rw < 3 {
                    context.fill(CGRect(x: rx, y: ry, width: rw, height: rh))
                } else {
                    let bar = max(1, floor(rw / 3))
                    context.fill(CGRect(x: rx, y: ry, width: bar, height: rh))
                    context.fill(CGRect(x: rx + rw - bar, y: ry, width: bar, height: rh))
                }
            case LP_BORDER_GROOVE, LP_BORDER_RIDGE:
                let leftCol = outlineShadeColor(col, lighten: st != LP_BORDER_GROOVE)
                let rightCol = outlineShadeColor(col, lighten: st == LP_BORDER_GROOVE)
                let half = rw * 0.5
                context.setFillColor(rgba(leftCol))
                context.fill(CGRect(x: rx, y: ry, width: half, height: rh))
                context.setFillColor(rgba(rightCol))
                context.fill(CGRect(x: rx + half, y: ry, width: rw - half, height: rh))
            case LP_BORDER_INSET, LP_BORDER_OUTSET:
                context.setFillColor(rgba(outlineShadeColor(col, lighten: st == LP_BORDER_OUTSET)))
                context.fill(CGRect(x: rx, y: ry, width: rw, height: rh))
            default:
                break
            }
        }
        context.restoreGState()
    }
    private static func outlineRounded(_ rect: CGRect, baseRadii: [CGFloat], expand: CGFloat) -> CGPath {
        let r = baseRadii.map { $0 > 0 ? max(0, $0 + expand) : 0 }
        return rounded(rect, rx: r, ry: r)
    }
    private static func drawScrollbars(_ node: Node, _ context: CGContext) {
        let ptr = node.source.frameNode.nativeNode
        guard ptr.pointee.parent != nil else { return }
        var sb = LpScrollbarGeom()
        guard lp_layout_scrollbar_geometry(ptr, &sb) else { return }
        context.saveGState()
        context.addPath(node.inner)
        context.clip()
        let trackVis = ((sb.track_color >> 24) & 0xFF) != 0
        let thumbVis = ((sb.thumb_color >> 24) & 0xFF) != 0
        if sb.has_v {
            if trackVis && sb.v_track.w > 0 && sb.v_track.h > 0 {
                context.setFillColor(rgba(sb.track_color))
                context.fill(CGRect(x: CGFloat(sb.v_track.x), y: CGFloat(sb.v_track.y),
                                    width: CGFloat(sb.v_track.w), height: CGFloat(sb.v_track.h)))
            }
            if thumbVis && sb.v_thumb.w > 0 && sb.v_thumb.h > 0 {
                let r = CGFloat(sb.v_thumb_radius)
                let tr = CGRect(x: CGFloat(sb.v_thumb.x), y: CGFloat(sb.v_thumb.y),
                                width: CGFloat(sb.v_thumb.w), height: CGFloat(sb.v_thumb.h))
                context.addPath(rounded(tr, rx: [r, r, r, r], ry: [r, r, r, r]))
                context.setFillColor(rgba(sb.thumb_color))
                context.fillPath()
            }
        }
        if sb.has_h {
            if trackVis && sb.h_track.w > 0 && sb.h_track.h > 0 {
                context.setFillColor(rgba(sb.track_color))
                context.fill(CGRect(x: CGFloat(sb.h_track.x), y: CGFloat(sb.h_track.y),
                                    width: CGFloat(sb.h_track.w), height: CGFloat(sb.h_track.h)))
            }
            if thumbVis && sb.h_thumb.w > 0 && sb.h_thumb.h > 0 {
                let r = CGFloat(sb.h_thumb_radius)
                let tr = CGRect(x: CGFloat(sb.h_thumb.x), y: CGFloat(sb.h_thumb.y),
                                width: CGFloat(sb.h_thumb.w), height: CGFloat(sb.h_thumb.h))
                context.addPath(rounded(tr, rx: [r, r, r, r], ry: [r, r, r, r]))
                context.setFillColor(rgba(sb.thumb_color))
                context.fillPath()
            }
        }
        if sb.has_corner && trackVis && sb.corner.w > 0 && sb.corner.h > 0 {
            context.setFillColor(rgba(sb.track_color))
            context.fill(CGRect(x: CGFloat(sb.corner.x), y: CGFloat(sb.corner.y),
                                width: CGFloat(sb.corner.w), height: CGFloat(sb.corner.h)))
        }
        context.restoreGState()
    }
    private static func drawOutline(_ node: Node, _ context: CGContext) {
        let value = node.source.frameNode.nativeNode.pointee, s = value.style
        let ow = CGFloat(s.outline_width)
        guard s.outline_style != LP_OUTLINE_NONE, ow > 0, (s.outline_color >> 24) != 0 else { return }
        let w = CGFloat(value.width), h = CGFloat(value.paint_facts.box_height)
        let off = CGFloat(s.outline_offset)
        let innerExpand = off
        let outerExpand = off + ow
        let ox = -outerExpand, oy = -outerExpand
        let owBox = w + outerExpand * 2, ohBox = h + outerExpand * 2
        guard owBox > 0, ohBox > 0 else { return }
        let ix = -innerExpand, iy = -innerExpand
        let iwBox = w + innerExpand * 2, ihBox = h + innerExpand * 2
        let baseRadii = withUnsafeBytes(of: value.paint_facts.radii) { $0.bindMemory(to: Float.self).map { CGFloat($0) } }
        let outerRect = CGRect(x: ox, y: oy, width: owBox, height: ohBox)
        let outerPath = outlineRounded(outerRect, baseRadii: baseRadii, expand: outerExpand)
        let innerPath: CGPath? = (iwBox > 0 && ihBox > 0)
            ? outlineRounded(CGRect(x: ix, y: iy, width: iwBox, height: ihBox), baseRadii: baseRadii, expand: innerExpand)
            : nil

        let style = s.outline_style
        if style == LP_OUTLINE_SOLID || style == LP_OUTLINE_AUTO || (style == LP_OUTLINE_DOUBLE && ow < 3) {
            context.saveGState()
            context.addPath(outerPath)
            if let ip = innerPath { context.addPath(ip) }
            context.setFillColor(rgba(s.outline_color))
            context.drawPath(using: .eoFill)
            context.restoreGState()
            return
        }
        if style == LP_OUTLINE_DOUBLE {
            let ring = ow / 3.0
            let moExp = outerExpand - ring
            let moW = w + moExp * 2, moH = h + moExp * 2
            context.saveGState()
            context.setFillColor(rgba(s.outline_color))
            context.addPath(outerPath)
            if moW > 0 && moH > 0 {
                context.addPath(outlineRounded(CGRect(x: -moExp, y: -moExp, width: moW, height: moH), baseRadii: baseRadii, expand: moExp))
            }
            context.drawPath(using: .eoFill)

            let miExp = innerExpand + ring
            let miW = w + miExp * 2, miH = h + miExp * 2
            if miW > 0 && miH > 0 {
                context.addPath(outlineRounded(CGRect(x: -miExp, y: -miExp, width: miW, height: miH), baseRadii: baseRadii, expand: miExp))
                if let ip = innerPath { context.addPath(ip) }
                context.drawPath(using: .eoFill)
            }
            context.restoreGState()
            return
        }
        if style == LP_OUTLINE_DASHED || style == LP_OUTLINE_DOTTED {
            let midExpand = off + ow * 0.5
            let mw = w + midExpand * 2, mh = h + midExpand * 2
            guard mw > 0, mh > 0 else { return }
            let midPath = outlineRounded(CGRect(x: -midExpand, y: -midExpand, width: mw, height: mh), baseRadii: baseRadii, expand: midExpand)
            context.saveGState()
            context.setStrokeColor(rgba(s.outline_color))
            context.setLineWidth(ow)
            if style == LP_OUTLINE_DOTTED {
                context.setLineCap(.round)
                context.setLineDash(phase: 0, lengths: [0, max(1, ow * 2)])
            } else {
                context.setLineCap(.butt)
                context.setLineDash(phase: 0, lengths: [ow * 3, ow * 2])
            }
            context.addPath(midPath)
            context.strokePath()
            context.restoreGState()
            return
        }
        // Beveled styles: groove, ridge, inset, outset
        let tlLight = (style == LP_OUTLINE_RIDGE || style == LP_OUTLINE_OUTSET)
        let tlCol = outlineShadeColor(s.outline_color, lighten: tlLight)
        let brCol = outlineShadeColor(s.outline_color, lighten: !tlLight)
        let tlTri = CGMutablePath()
        tlTri.move(to: CGPoint(x: ox, y: oy + ohBox))
        tlTri.addLine(to: CGPoint(x: ox, y: oy))
        tlTri.addLine(to: CGPoint(x: ox + owBox, y: oy))
        tlTri.closeSubpath()
        let brTri = CGMutablePath()
        brTri.move(to: CGPoint(x: ox + owBox, y: oy))
        brTri.addLine(to: CGPoint(x: ox + owBox, y: oy + ohBox))
        brTri.addLine(to: CGPoint(x: ox, y: oy + ohBox))
        brTri.closeSubpath()

        context.saveGState()
        context.addPath(outerPath)
        if let ip = innerPath { context.addPath(ip) }
        context.clip(using: .evenOdd)

        context.saveGState(); context.addPath(tlTri); context.setFillColor(rgba(tlCol)); context.fillPath(); context.restoreGState()
        context.saveGState(); context.addPath(brTri); context.setFillColor(rgba(brCol)); context.fillPath(); context.restoreGState()

        if style == LP_OUTLINE_GROOVE || style == LP_OUTLINE_RIDGE {
            let midExpand = off + ow * 0.5
            let mw = w + midExpand * 2, mh = h + midExpand * 2
            if mw > 0 && mh > 0 {
                let midPath = outlineRounded(CGRect(x: -midExpand, y: -midExpand, width: mw, height: mh), baseRadii: baseRadii, expand: midExpand)
                context.addPath(midPath)
                if let ip = innerPath { context.addPath(ip) }
                context.clip(using: .evenOdd)
                context.saveGState(); context.addPath(tlTri); context.setFillColor(rgba(brCol)); context.fillPath(); context.restoreGState()
                context.saveGState(); context.addPath(brTri); context.setFillColor(rgba(tlCol)); context.fillPath(); context.restoreGState()
            }
        }
        context.restoreGState()
    }
    private static func subtreeBounds(_ node: Node, ox: CGFloat, oy: CGFloat, bounds: inout CGRect, depth: Int) {
        guard depth <= 32 else { return }
        let nodePtr = node.source.frameNode.nativeNode
        guard nodePtr.pointee.laid_out, nodePtr.pointee.visual.display != LP_DISP_NONE else { return }
        let w = CGFloat(nodePtr.pointee.width), h = CGFloat(nodePtr.pointee.paint_facts.box_height)
        var rect = CGRect(x: ox, y: oy, width: w, height: h)
        let stylePtr = nodePtr.stylePtr
        let oOut = max(max(CGFloat(lp_outline_outset(stylePtr)), CGFloat(lp_text_shadow_outset(stylePtr))),
                       CGFloat(lp_border_image_outset(stylePtr)))
        if oOut > 0 {
            rect = rect.union(CGRect(x: ox - oOut, y: oy - oOut, width: w + oOut * 2, height: h + oOut * 2))
        }
        for sh in node.outerShadows { rect = rect.union(sh.rect.offsetBy(dx: ox, dy: oy)) }
        bounds = bounds.isNull ? rect : bounds.union(rect)
        if nodePtr.pointee.paint_facts.clip_x && nodePtr.pointee.paint_facts.clip_y { return }
        let sx = nodePtr.pointee.scroll_offset_x, sy = nodePtr.pointee.scroll_offset_y
        for child in node.children {
            let childPtr = child.source.frameNode.nativeNode
            subtreeBounds(child, ox: ox + CGFloat(childPtr.pointee.x - sx),
                          oy: oy + CGFloat(childPtr.pointee.y - sy), bounds: &bounds, depth: depth + 1)
        }
    }
    private static func captureBackdrop(_ node: Node, context: CGContext) -> (image: CGImage, px0: Int, py0: Int, pw: Int, ph: Int)? {
        let value = node.source.frameNode.nativeNode.pointee
        var bf = value.style.backdrop_filter
        guard bf.count > 0, value.width > 0, value.paint_facts.box_height > 0,
              let srcData = context.data, let colorSpace = context.colorSpace else { return nil }
        let sw = context.width, sh = context.height, srcStride = context.bytesPerRow
        guard sw > 0, sh > 0, srcStride >= sw * 4 else { return nil }
        let ctm = context.ctm
        let scale = max(hypot(Double(ctm.a), Double(ctm.b)), hypot(Double(ctm.c), Double(ctm.d)))
        guard scale.isFinite, scale > 0 else { return nil }
        let w = CGFloat(value.width), h = CGFloat(value.paint_facts.box_height)
        let pts = [CGPoint(x: 0, y: 0), CGPoint(x: w, y: 0), CGPoint(x: w, y: h), CGPoint(x: 0, y: h)]
            .map { pt -> CGPoint in
                let d = pt.applying(ctm)
                return CGPoint(x: d.x, y: CGFloat(sh) - d.y)
            }
        let minX = pts.map(\.x).min() ?? 0, maxX = pts.map(\.x).max() ?? 0
        let minY = pts.map(\.y).min() ?? 0, maxY = pts.map(\.y).max() ?? 0
        let outset = lp_filter_compute_outset(&bf, scale)
        let px0 = max(0, Int(floor(minX)) - Int(outset.left))
        let py0 = max(0, Int(floor(minY)) - Int(outset.top))
        let px1 = min(sw, Int(ceil(maxX)) + Int(outset.right))
        let py1 = min(sh, Int(ceil(maxY)) + Int(outset.bottom))
        let pw = px1 - px0, ph = py1 - py0
        guard pw > 0, ph > 0, pw <= 8192, ph <= 8192 else { return nil }
        let dstStride = pw * 4
        var bytes = Data(count: dstStride * ph)
        let srcPtr = srcData.assumingMemoryBound(to: UInt8.self)
        let ok = bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let dstPtr = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return false }
            for y in 0..<ph {
                memcpy(dstPtr.advanced(by: y * dstStride),
                       srcPtr.advanced(by: (py0 + y) * srcStride + px0 * 4),
                       dstStride)
            }
            return lp_filter_apply_buffer(&bf, dstPtr, UInt32(pw), UInt32(ph),
                                          UInt32(dstStride), LP_FILTER_FMT_BGRA8_PREMUL, scale, true)
        }
        guard ok, let provider = CGDataProvider(data: bytes as CFData) else { return nil }
        let info = CGBitmapInfo(rawValue: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue)
        guard let img = CGImage(width: pw, height: ph, bitsPerComponent: 8, bitsPerPixel: 32,
                                bytesPerRow: dstStride, space: colorSpace, bitmapInfo: info,
                                provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return nil }
        return (img, px0, py0, pw, ph)
    }
    private static func cgBlendMode(_ mode: LpBlendMode) -> CGBlendMode {
        switch mode {
        case LP_BLEND_MULTIPLY: return .multiply
        case LP_BLEND_SCREEN: return .screen
        case LP_BLEND_OVERLAY: return .overlay
        case LP_BLEND_DARKEN: return .darken
        case LP_BLEND_LIGHTEN: return .lighten
        case LP_BLEND_COLOR_DODGE: return .colorDodge
        case LP_BLEND_COLOR_BURN: return .colorBurn
        case LP_BLEND_HARD_LIGHT: return .hardLight
        case LP_BLEND_SOFT_LIGHT: return .softLight
        case LP_BLEND_DIFFERENCE: return .difference
        case LP_BLEND_EXCLUSION: return .exclusion
        case LP_BLEND_HUE: return .hue
        case LP_BLEND_SATURATION: return .saturation
        case LP_BLEND_COLOR: return .color
        case LP_BLEND_LUMINOSITY: return .luminosity
        case LP_BLEND_PLUS_DARKER: return .plusDarker
        case LP_BLEND_PLUS_LIGHTER: return .plusLighter
        default: return .normal
        }
    }
    private static func drawTextMaskRec(_ node: Node, context: CGContext) {
        let value = node.source.frameNode.nativeNode.pointee, s = value.style
        guard value.laid_out, value.visual.display != LP_DISP_NONE else { return }
        if value.visual.visible, let text = node.text {
            context.saveGState()
            context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
            if value.kind == LP_LN_BUTTON || s.text_overflow_ellipsis {
                context.clip(to: CGRect(x: CGFloat(value.pad_left), y: CGFloat(value.pad_top),
                                        width: CGFloat(max(0, value.width - value.pad_left - value.pad_right)),
                                        height: CGFloat(max(0, value.paint_facts.box_height - value.pad_top - value.pad_bottom))))
            }
            if lp_wm_is_vertical(s.writing_mode) {
                let availRect = CGRect(x: CGFloat(value.pad_left), y: CGFloat(value.pad_top),
                                       width: CGFloat(max(0, value.width - value.pad_left - value.pad_right)),
                                       height: CGFloat(max(0, value.paint_facts.box_height - value.pad_top - value.pad_bottom)))
                text.drawVerticalMask(in: context, availRect: availRect, style: s)
            } else {
                text.draw(in: context, at: CGPoint(x: node.source.textX, y: node.source.textY))
            }
            context.restoreGState()
        }
        if !node.children.isEmpty {
            context.saveGState()
            if value.scroll_offset_x != 0 || value.scroll_offset_y != 0 {
                context.translateBy(x: -CGFloat(value.scroll_offset_x), y: -CGFloat(value.scroll_offset_y))
            }
            for child in node.children {
                let cv = child.source.frameNode.nativeNode.pointee
                context.saveGState()
                context.translateBy(x: CGFloat(cv.x), y: CGFloat(cv.y))
                drawTextMaskRec(child, context: context)
                context.restoreGState()
            }
            context.restoreGState()
        }
    }
    private static func drawCustomBackground(_ node: Node, context: CGContext) {
        let value = node.source.frameNode.nativeNode.pointee, s = value.style
        let w = Double(value.width), h = Double(value.paint_facts.box_height)
        guard w > 0.5, h > 0.5, let colorSpace = context.colorSpace else { return }
        let ctm = context.ctm
        var scale = max(hypot(Double(ctm.a), Double(ctm.b)), hypot(Double(ctm.c), Double(ctm.d)))
        if !scale.isFinite || scale < 1.0 { scale = 1.0 }
        if scale > 4.0 { scale = 4.0 }
        let maxDim = max(w * scale, h * scale)
        if maxDim > 4096.0 { scale *= 4096.0 / maxDim }
        let pw = max(1, Int(ceil(w * scale)))
        let ph = max(1, Int(ceil(h * scale)))
        guard pw <= 8192, ph <= 8192 else { return }

        var bgCopy = s.bg
        var bm = LpMaskMetrics()
        bm.box_w = w
        bm.box_h = h
        let bt = (s.border_top_style != LP_BORDER_NONE) ? Double(s.border_top) : 0.0
        let br = (s.border_right_style != LP_BORDER_NONE) ? Double(s.border_right) : 0.0
        let bb = (s.border_bottom_style != LP_BORDER_NONE) ? Double(s.border_bottom) : 0.0
        let bl = (s.border_left_style != LP_BORDER_NONE) ? Double(s.border_left) : 0.0
        bm.border_top = bt; bm.border_right = br; bm.border_bottom = bb; bm.border_left = bl
        bm.padding_top = max(0.0, Double(value.pad_top) - bt)
        bm.padding_right = max(0.0, Double(value.pad_right) - br)
        bm.padding_bottom = max(0.0, Double(value.pad_bottom) - bb)
        bm.padding_left = max(0.0, Double(value.pad_left) - bl)
        bm.scroll_x = Double(value.scroll_offset_x)
        bm.scroll_y = Double(value.scroll_offset_y)
        bm.scroll_w = Double(value.scroll_width)
        bm.scroll_h = Double(value.scroll_height)
        lp_layout_node_viewport_origin(node.source.frameNode.nativeNode,
                                       &bm.viewport_x, &bm.viewport_y, &bm.viewport_w, &bm.viewport_h)
        bm.radii = (Double(value.paint_facts.radii.0), Double(value.paint_facts.radii.1),
                    Double(value.paint_facts.radii.2), Double(value.paint_facts.radii.3))
        bm.scale = scale
        bm.image_pixelated = (s.image_rendering == LP_IR_PIXELATED || s.image_rendering == LP_IR_CRISP_EDGES)

        let stride = pw * 4
        var bytes = Data(count: stride * ph)
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        let applyExif = (s.image_orientation != LP_IO_NONE)
        var bgExts: [DecodedExternalImg] = []
        if bgCopy.image_count > 0 {
            withUnsafePointer(to: &bgCopy.images) { tuplePtr in
                let imgs = UnsafeRawPointer(tuplePtr).assumingMemoryBound(to: LpMaskImageLayer.self)
                let cnt = min(Int(bgCopy.image_count), Int(LP_BG_MAX_LAYERS))
                for i in 0..<cnt {
                    if imgs[i].kind == LP_MASK_IMG_URL, let urlPtr = imgs[i].url {
                        let srcStr = String(cString: urlPtr)
                        if let dec = decodeExternalImageBytes(src: srcStr, layerIndex: i, colorSpace: colorSpace,
                                                              applyExif: applyExif, bitmapInfo: bitmapInfo) {
                            bgExts.append(dec)
                        }
                    }
                }
            }
        }
        let rendered = bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let ptr = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return false }
            let ok = withExternalImages(bgExts) { extPtr, extCount in
                lp_background_render_buffer(&bgCopy, value.visual.background_color, &bm,
                                            extPtr, extCount, ptr, UInt32(pw), UInt32(ph),
                                            UInt32(stride), LP_FILTER_FMT_BGRA8_PREMUL)
            }
            guard ok else { return false }
            if lp_bg_is_clip_text(&bgCopy) {
                if let maskCtx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8,
                                           bytesPerRow: stride, space: colorSpace, bitmapInfo: bitmapInfo),
                   let maskData = maskCtx.data {
                    maskCtx.translateBy(x: 0, y: CGFloat(ph))
                    maskCtx.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))
                    drawTextMaskRec(node, context: maskCtx)
                    _ = lp_bg_apply_text_clip_mask(ptr, maskData.assumingMemoryBound(to: UInt8.self),
                                                   UInt32(pw), UInt32(ph), UInt32(stride),
                                                   UInt32(maskCtx.bytesPerRow))
                }
            }
            return true
        }
        guard rendered, let provider = CGDataProvider(data: bytes as CFData) else { return }
        let cgInfo = CGBitmapInfo(rawValue: bitmapInfo)
        guard let img = CGImage(width: pw, height: ph, bitsPerComponent: 8, bitsPerPixel: 32,
                                bytesPerRow: stride, space: colorSpace, bitmapInfo: cgInfo,
                                provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return }
        context.saveGState()
        context.interpolationQuality = .none
        context.translateBy(x: 0, y: CGFloat(h))
        context.scaleBy(x: 1, y: -1)
        context.draw(img, in: CGRect(x: 0, y: 0, width: CGFloat(w), height: CGFloat(h)))
        context.restoreGState()
    }
    private static func drawBorderImage(_ node: Node, context: CGContext) -> Bool {
        let value = node.source.frameNode.nativeNode.pointee
        let s = value.style
        var biCopy = s.border_image
        guard lp_border_image_is_active(&biCopy) else { return false }
        let w = Double(value.width), h = Double(value.paint_facts.box_height)
        guard w >= 0.0, h >= 0.0, let colorSpace = context.colorSpace else { return false }

        let bt = (s.border_top_style != LP_BORDER_NONE && s.border_top_style != LP_BORDER_HIDDEN) ? Double(s.border_top) : 0.0
        let br = (s.border_right_style != LP_BORDER_NONE && s.border_right_style != LP_BORDER_HIDDEN) ? Double(s.border_right) : 0.0
        let bb = (s.border_bottom_style != LP_BORDER_NONE && s.border_bottom_style != LP_BORDER_HIDDEN) ? Double(s.border_bottom) : 0.0
        let bl = (s.border_left_style != LP_BORDER_NONE && s.border_left_style != LP_BORDER_HIDDEN) ? Double(s.border_left) : 0.0

        var out: [Double] = [0.0, 0.0, 0.0, 0.0]
        lp_border_image_resolved_outsets(&biCopy, bt, br, bb, bl, &out)
        let areaW = w + out[3] + out[1]
        let areaH = h + out[0] + out[2]
        if areaW <= 0.0 || areaH <= 0.0 { return true }

        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        let applyExif = (s.image_orientation != LP_IO_NONE)
        var extDecoded: DecodedExternalImg? = nil
        if biCopy.source.kind == LP_MASK_IMG_URL {
            guard let urlPtr = biCopy.source.url else { return false }
            let srcStr = String(cString: urlPtr)
            guard let dec = decodeExternalImageBytes(src: srcStr, layerIndex: 0, colorSpace: colorSpace,
                                                     applyExif: applyExif, bitmapInfo: bitmapInfo) else { return false }
            extDecoded = dec
        }

        let ctm = context.ctm
        var scale = max(hypot(Double(ctm.a), Double(ctm.b)), hypot(Double(ctm.c), Double(ctm.d)))
        if !scale.isFinite || scale < 1.0 { scale = 1.0 }
        if scale > 8.0 { scale = 8.0 }
        let maxDim = max(areaW * scale, areaH * scale)
        if maxDim > 4096.0 { scale *= 4096.0 / maxDim }
        let pw = max(1, Int(ceil(areaW * scale)))
        let ph = max(1, Int(ceil(areaH * scale)))
        guard pw <= 8192, ph <= 8192 else { return false }

        var bm = LpMaskMetrics()
        bm.box_x = out[3]
        bm.box_y = out[0]
        bm.box_w = w
        bm.box_h = h
        bm.border_top = bt; bm.border_right = br; bm.border_bottom = bb; bm.border_left = bl
        bm.scale = scale
        bm.image_pixelated = (s.image_rendering == LP_IR_PIXELATED || s.image_rendering == LP_IR_CRISP_EDGES)

        let stride = pw * 4
        var bytes = Data(count: stride * ph)
        let rendered: Bool = bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let ptr = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return false }
            if let ext = extDecoded {
                return withExternalImages([ext]) { extPtr, _ in
                    lp_border_image_render_buffer(&biCopy, &bm, extPtr, ptr,
                                                  UInt32(pw), UInt32(ph), UInt32(stride),
                                                  LP_FILTER_FMT_BGRA8_PREMUL)
                }
            } else {
                return lp_border_image_render_buffer(&biCopy, &bm, nil, ptr,
                                                     UInt32(pw), UInt32(ph), UInt32(stride),
                                                     LP_FILTER_FMT_BGRA8_PREMUL)
            }
        }
        guard rendered, let provider = CGDataProvider(data: bytes as CFData) else { return false }
        let cgInfo = CGBitmapInfo(rawValue: bitmapInfo)
        guard let img = CGImage(width: pw, height: ph, bitsPerComponent: 8, bitsPerPixel: 32,
                                bytesPerRow: stride, space: colorSpace, bitmapInfo: cgInfo,
                                provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return false }
        let drawW = Double(pw) / scale
        let drawH = Double(ph) / scale
        context.saveGState()
        context.interpolationQuality = .none
        context.translateBy(x: CGFloat(-out[3]), y: CGFloat(-out[0] + drawH))
        context.scaleBy(x: 1, y: -1)
        context.draw(img, in: CGRect(x: 0, y: 0, width: CGFloat(drawW), height: CGFloat(drawH)))
        context.restoreGState()
        return true
    }
    private static func drawContentImage(_ node: Node, context: CGContext) {
        guard let img = node.contentImage else { return }
        let iw = Float(img.width), ih = Float(img.height)
        guard iw > 0, ih > 0 else { return }
        let value = node.source.frameNode.nativeNode.pointee, s = value.style
        let w = value.width, h = value.paint_facts.box_height
        guard w > 0.5, h > 0.5 else { return }
        let isImg = node.isImageElement
        let dstX = isImg ? value.pad_left : 0.0
        let dstY = isImg ? value.pad_top : 0.0
        let dstW = isImg ? max(0.0, w - value.pad_left - value.pad_right) : w
        let dstH = isImg ? max(0.0, h - value.pad_top - value.pad_bottom) : h
        guard dstW > 0.0, dstH > 0.0 else { return }
        var sx: Float = 0, sy: Float = 0, ox: Float = 0, oy: Float = 0
        let callFit: (UnsafePointer<CChar>?) -> Void = { fitC in
            lp_img_object_fit_pos(
                Int32(s.object_fit.rawValue), s.object_fit_set,
                s.object_position.x.px, s.object_position.x.pct, s.object_position.from_right,
                s.object_position.y.px, s.object_position.y.pct, s.object_position.from_bottom,
                fitC, isImg, iw, ih, dstX, dstY, dstW, dstH, &sx, &sy, &ox, &oy
            )
        }
        if let fitStr = node.fitAttr {
            fitStr.withCString { callFit($0) }
        } else {
            callFit(nil)
        }
        guard sx > 0, sy > 0, sx.isFinite, sy.isFinite, ox.isFinite, oy.isFinite else { return }
        let drawW = CGFloat(iw * sx), drawH = CGFloat(ih * sy)
        context.saveGState()
        context.addPath(node.outer)
        context.clip()
        if isImg {
            context.clip(to: CGRect(x: CGFloat(dstX), y: CGFloat(dstY), width: CGFloat(dstW), height: CGFloat(dstH)))
        }
        let nearest = (s.image_rendering == LP_IR_PIXELATED || s.image_rendering == LP_IR_CRISP_EDGES)
        context.interpolationQuality = nearest ? .none : .high
        context.translateBy(x: CGFloat(ox), y: CGFloat(oy) + drawH)
        context.scaleBy(x: 1, y: -1)
        context.draw(img, in: CGRect(origin: .zero, size: CGSize(width: drawW, height: drawH)))
        context.restoreGState()
    }
    private static func svgColor(_ value: UInt32, alphaMul: Float) -> CGColor {
        let a = CGFloat((value >> 24) & 255) / 255.0 * CGFloat(max(0, min(1, alphaMul)))
        return CGColor(srgbRed: CGFloat((value >> 16) & 255) / 255.0,
                       green: CGFloat((value >> 8) & 255) / 255.0,
                       blue: CGFloat(value & 255) / 255.0,
                       alpha: a)
    }
    private static func svgAttr(_ el: UnsafePointer<LpElementValue>?, _ name: String) -> String? {
        guard let el, let ptr = lp_element_attr(el, name) else { return nil }
        let s = String(cString: ptr)
        return s.isEmpty ? nil : s
    }
    private static func svgNumAttr(_ el: UnsafePointer<LpElementValue>?, _ name: String, _ def: Float) -> Float {
        guard let el, let ptr = lp_element_attr(el, name) else { return def }
        var f: Float = def
        return lp_svg_parse_number(ptr, &f) ? f : def
    }
    private static func svgCoordOrPctAttr(_ el: UnsafePointer<LpElementValue>?, _ name: String) -> (val: Float, isPct: Bool)? {
        guard let s = svgAttr(el, name) else { return nil }
        let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasSuffix("%") {
            let numStr = String(trimmed.dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
            if let f = Float(numStr), f.isFinite { return (f * 0.01, true) }
            return nil
        }
        if let f = Float(trimmed), f.isFinite { return (f, false) }
        return nil
    }
    private static func svgResolveGradCoord(_ el: UnsafePointer<LpElementValue>?, _ name: String, _ defVal: Float,
                                            userSpace: Bool, vbOrigin: Float, vbSpan: Float) -> Float {
        guard let parsed = svgCoordOrPctAttr(el, name) else { return defVal }
        if parsed.isPct && userSpace { return vbOrigin + parsed.val * vbSpan }
        return parsed.val
    }
    private static func svgUrlId(_ paint: LpSvgPaint) -> String {
        withUnsafeBytes(of: paint.url_id) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
    }
    private static func svgCollectDefs(_ frameNode: NativeFrameNode, _ raw: UnsafePointer<LpLayoutNode>,
                                       into defs: inout [String: UnsafePointer<LpLayoutNode>]) {
        if let el = frameNode.element(for: raw), let id = svgAttr(el, "id") {
            defs[id] = raw
        }
        guard let kids = raw.pointee.children else { return }
        for i in 0..<raw.pointee.child_count {
            if let child = kids[i] {
                svgCollectDefs(frameNode, UnsafePointer(child), into: &defs)
            }
        }
    }
    private static func svgTransform(_ el: UnsafePointer<LpElementValue>?, attr: String = "transform") -> CGAffineTransform {
        guard let el, let ptr = lp_element_attr(el, attr), ptr.pointee != 0 else { return .identity }
        var m: [Float] = [1, 0, 0, 1, 0, 0]
        if lp_svg_parse_transform(ptr, &m) {
            return CGAffineTransform(a: CGFloat(m[0]), b: CGFloat(m[1]),
                                     c: CGFloat(m[2]), d: CGFloat(m[3]),
                                     tx: CGFloat(m[4]), ty: CGFloat(m[5]))
        }
        return .identity
    }
    private static func svgBuildLeafPath(_ shape: String, _ el: UnsafePointer<LpElementValue>?) -> (path: CGPath, canFill: Bool)? {
        guard let el else { return nil }
        switch shape {
        case "path":
            guard let dPtr = lp_element_attr(el, "d"), dPtr.pointee != 0 else { return nil }
            var sp = LpSvgPath()
            lp_svg_path_init(&sp)
            defer { lp_svg_path_free(&sp) }
            _ = lp_svg_parse_path(dPtr, &sp)
            guard sp.count > 0, let segs = sp.segs else { return nil }
            let path = CGMutablePath()
            for i in 0..<sp.count {
                let seg = segs[i]
                switch seg.kind {
                case LP_SVG_MOVE:
                    path.move(to: CGPoint(x: CGFloat(seg.x), y: CGFloat(seg.y)))
                case LP_SVG_LINE:
                    path.addLine(to: CGPoint(x: CGFloat(seg.x), y: CGFloat(seg.y)))
                case LP_SVG_CUBIC:
                    path.addCurve(to: CGPoint(x: CGFloat(seg.x), y: CGFloat(seg.y)),
                                  control1: CGPoint(x: CGFloat(seg.x1), y: CGFloat(seg.y1)),
                                  control2: CGPoint(x: CGFloat(seg.x2), y: CGFloat(seg.y2)))
                case LP_SVG_CLOSE:
                    path.closeSubpath()
                default:
                    break
                }
            }
            return (path, true)
        case "circle":
            let r = svgNumAttr(el, "r", 0)
            guard r > 0 else { return nil }
            let cx = svgNumAttr(el, "cx", 0), cy = svgNumAttr(el, "cy", 0)
            let rect = CGRect(x: CGFloat(cx - r), y: CGFloat(cy - r), width: CGFloat(r * 2), height: CGFloat(r * 2))
            return (CGPath(ellipseIn: rect, transform: nil), true)
        case "ellipse":
            let rx = svgNumAttr(el, "rx", 0), ry = svgNumAttr(el, "ry", 0)
            guard rx > 0, ry > 0 else { return nil }
            let cx = svgNumAttr(el, "cx", 0), cy = svgNumAttr(el, "cy", 0)
            let rect = CGRect(x: CGFloat(cx - rx), y: CGFloat(cy - ry), width: CGFloat(rx * 2), height: CGFloat(ry * 2))
            return (CGPath(ellipseIn: rect, transform: nil), true)
        case "rect":
            let x = svgNumAttr(el, "x", 0), y = svgNumAttr(el, "y", 0)
            let w = svgNumAttr(el, "width", 0), h = svgNumAttr(el, "height", 0)
            guard w > 0, h > 0 else { return nil }
            var rx: Float = 0, ry: Float = 0
            let hasRx = lp_element_attr(el, "rx").map { lp_svg_parse_number($0, &rx) && rx > 0 } ?? false
            let hasRy = lp_element_attr(el, "ry").map { lp_svg_parse_number($0, &ry) && ry > 0 } ?? false
            if hasRx && !hasRy { ry = rx }
            else if hasRy && !hasRx { rx = ry }
            let rect = CGRect(x: CGFloat(x), y: CGFloat(y), width: CGFloat(w), height: CGFloat(h))
            if rx > 0 && ry > 0 {
                let crx = CGFloat(min(rx, w * 0.5)), cry = CGFloat(min(ry, h * 0.5))
                return (CGPath(roundedRect: rect, cornerWidth: crx, cornerHeight: cry, transform: nil), true)
            }
            return (CGPath(rect: rect, transform: nil), true)
        case "line":
            let x1 = svgNumAttr(el, "x1", 0), y1 = svgNumAttr(el, "y1", 0)
            let x2 = svgNumAttr(el, "x2", 0), y2 = svgNumAttr(el, "y2", 0)
            let path = CGMutablePath()
            path.move(to: CGPoint(x: CGFloat(x1), y: CGFloat(y1)))
            path.addLine(to: CGPoint(x: CGFloat(x2), y: CGFloat(y2)))
            return (path, false)
        case "polyline", "polygon":
            guard let ptsPtr = lp_element_attr(el, "points"), ptsPtr.pointee != 0 else { return nil }
            var pts: UnsafeMutablePointer<Float>? = nil
            var npts: Int = 0
            let ok = lp_svg_parse_points(ptsPtr, &pts, &npts)
            defer { if let pts { free(pts) } }
            guard ok, npts >= 2, let pts else { return nil }
            let path = CGMutablePath()
            path.move(to: CGPoint(x: CGFloat(pts[0]), y: CGFloat(pts[1])))
            for i in 1..<npts {
                path.addLine(to: CGPoint(x: CGFloat(pts[i * 2]), y: CGFloat(pts[i * 2 + 1])))
            }
            if shape == "polygon" { path.closeSubpath() }
            return (path, true)
        default:
            return nil
        }
    }
    private static func svgAppendClipChildren(_ frameNode: NativeFrameNode, _ raw: UnsafePointer<LpLayoutNode>,
                                              transform: CGAffineTransform, into outPath: CGMutablePath,
                                              fillRule: inout CGPathFillRule) {
        guard let kids = raw.pointee.children else { return }
        for i in 0..<raw.pointee.child_count {
            guard let childMut = kids[i] else { continue }
            let child = UnsafePointer(childMut)
            if child.pointee.style.display == LP_DISP_NONE || !child.pointee.style.visible { continue }
            guard let el = frameNode.element(for: child), let shape = svgAttr(el, "svgKind") else { continue }
            if let ruleAttr = svgAttr(el, "clipRule") ?? svgAttr(el, "fillRule") {
                if ruleAttr.caseInsensitiveCompare("evenodd") == .orderedSame { fillRule = .evenOdd }
                else if ruleAttr.caseInsensitiveCompare("nonzero") == .orderedSame { fillRule = .winding }
            }
            let localTf = svgTransform(el).concatenating(transform)
            if shape == "group" || shape == "g" {
                svgAppendClipChildren(frameNode, child, transform: localTf, into: outPath, fillRule: &fillRule)
            } else if let built = svgBuildLeafPath(shape, el) {
                var t = localTf
                if let tp = built.path.copy(using: &t) {
                    outPath.addPath(tp)
                }
            }
        }
    }
    private static func svgApplyClipUrl(_ frameNode: NativeFrameNode, context: CGContext,
                                        defs: [String: UnsafePointer<LpLayoutNode>], clipAttr: String,
                                        bbox: CGRect) {
        var idBuf = [CChar](repeating: 0, count: 128)
        let ok = clipAttr.withCString { lp_svg_parse_url_id($0, &idBuf, idBuf.count) }
        guard ok else { return }
        let id = idBuf.withUnsafeBufferPointer { buf in
            String(decoding: buf.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        }
        guard let cpNode = defs[id], let cpEl = frameNode.element(for: cpNode),
              svgAttr(cpEl, "svgKind") == "clipPath" else { return }
        let objBbox = svgAttr(cpEl, "clipPathUnits") == "objectBoundingBox"
        var rootTf = svgTransform(cpEl)
        if objBbox {
            let bTf = CGAffineTransform(a: max(1e-4, bbox.width), b: 0, c: 0, d: max(1e-4, bbox.height),
                                        tx: bbox.minX, ty: bbox.minY)
            rootTf = rootTf.concatenating(bTf)
        }
        var rule: CGPathFillRule = (svgAttr(cpEl, "clipRule")?.caseInsensitiveCompare("evenodd") == .orderedSame)
            ? .evenOdd : .winding
        let clipPath = CGMutablePath()
        svgAppendClipChildren(frameNode, cpNode, transform: rootTf, into: clipPath, fillRule: &rule)
        context.addPath(clipPath)
        context.clip(using: rule)
    }
    private static func svgDrawGradient(_ frameNode: NativeFrameNode, context: CGContext,
                                        defs: [String: UnsafePointer<LpLayoutNode>], vb: [Float],
                                        id: String, bbox: CGRect, alphaMul: Float) -> Bool {
        guard let gn = defs[id], let gEl = frameNode.element(for: gn),
              let gkind = svgAttr(gEl, "svgKind") else { return false }
        let isLinear = (gkind == "linearGradient")
        let isRadial = (gkind == "radialGradient")
        guard isLinear || isRadial else { return false }

        var colors: [CGColor] = []
        var locations: [CGFloat] = []
        var prevOff: Float = 0
        if let kids = gn.pointee.children {
            for i in 0..<gn.pointee.child_count {
                guard let snMut = kids[i] else { continue }
                let sn = UnsafePointer(snMut)
                guard let sEl = frameNode.element(for: sn), svgAttr(sEl, "svgKind") == "stop" else { continue }
                var off: Float = 0
                if let parsed = svgCoordOrPctAttr(sEl, "offset") {
                    off = max(0, min(1, parsed.val))
                }
                if off < prevOff { off = prevOff }
                prevOff = off
                var scol: LpColor = 0xFF000000
                if let scPtr = lp_element_attr(sEl, "stopColor") {
                    _ = lpcss_parse_color(scPtr, sn.pointee.style.color, &scol)
                }
                let sop = max(0, min(1, svgNumAttr(sEl, "stopOpacity", 1.0)))
                colors.append(svgColor(scol, alphaMul: sop * alphaMul))
                locations.append(CGFloat(off))
            }
        }
        guard !colors.isEmpty, let cs = CGColorSpace(name: CGColorSpace.sRGB),
              let cgGrad = CGGradient(colorsSpace: cs, colors: colors as CFArray, locations: locations) else {
            return false
        }

        let userSpace = svgAttr(gEl, "gradientUnits") == "userSpaceOnUse"
        let ba: CGFloat = userSpace ? 1.0 : max(1e-4, bbox.width)
        let bd: CGFloat = userSpace ? 1.0 : max(1e-4, bbox.height)
        let be: CGFloat = userSpace ? 0.0 : bbox.minX
        let bf: CGFloat = userSpace ? 0.0 : bbox.minY
        let gt = svgTransform(gEl, attr: "gradientTransform")
        let gradToUser = CGAffineTransform(
            a: ba * gt.a, b: bd * gt.b,
            c: ba * gt.c, d: bd * gt.d,
            tx: ba * gt.tx + be, ty: bd * gt.ty + bf
        )

        context.saveGState()
        context.concatenate(gradToUser)
        if isLinear {
            let x1 = svgResolveGradCoord(gEl, "x1", userSpace ? vb[0] : 0, userSpace: userSpace, vbOrigin: vb[0], vbSpan: vb[2])
            let y1 = svgResolveGradCoord(gEl, "y1", userSpace ? vb[1] : 0, userSpace: userSpace, vbOrigin: vb[1], vbSpan: vb[3])
            let x2 = svgResolveGradCoord(gEl, "x2", userSpace ? (vb[0] + vb[2]) : 1, userSpace: userSpace, vbOrigin: vb[0], vbSpan: vb[2])
            let y2 = svgResolveGradCoord(gEl, "y2", userSpace ? vb[1] : 0, userSpace: userSpace, vbOrigin: vb[1], vbSpan: vb[3])
            context.drawLinearGradient(cgGrad,
                                       start: CGPoint(x: CGFloat(x1), y: CGFloat(y1)),
                                       end: CGPoint(x: CGFloat(x2), y: CGFloat(y2)),
                                       options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        } else {
            let cx = svgResolveGradCoord(gEl, "cx", userSpace ? (vb[0] + vb[2] * 0.5) : 0.5, userSpace: userSpace, vbOrigin: vb[0], vbSpan: vb[2])
            let cy = svgResolveGradCoord(gEl, "cy", userSpace ? (vb[1] + vb[3] * 0.5) : 0.5, userSpace: userSpace, vbOrigin: vb[1], vbSpan: vb[3])
            let diag = hypot(vb[2], vb[3]) / 1.41421356
            let r = max(1e-5, svgResolveGradCoord(gEl, "r", userSpace ? (diag * 0.5) : 0.5, userSpace: userSpace, vbOrigin: 0, vbSpan: diag))
            let fx = svgResolveGradCoord(gEl, "fx", cx, userSpace: userSpace, vbOrigin: vb[0], vbSpan: vb[2])
            let fy = svgResolveGradCoord(gEl, "fy", cy, userSpace: userSpace, vbOrigin: vb[1], vbSpan: vb[3])
            context.drawRadialGradient(cgGrad,
                                       startCenter: CGPoint(x: CGFloat(fx), y: CGFloat(fy)), startRadius: 0,
                                       endCenter: CGPoint(x: CGFloat(cx), y: CGFloat(cy)), endRadius: CGFloat(r),
                                       options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        context.restoreGState()
        return true
    }
    private static func drawSvgNode(_ frameNode: NativeFrameNode, context: CGContext,
                                    defs: [String: UnsafePointer<LpLayoutNode>], vb: [Float],
                                    raw: UnsafePointer<LpLayoutNode>, depth: Int) {
        let c = raw.pointee
        guard c.svg_shape, c.style.display != LP_DISP_NONE, depth <= 32 else { return }
        guard let el = frameNode.element(for: raw), let shape = svgAttr(el, "svgKind") else { return }
        if shape == "defs" || shape == "linearGradient" || shape == "radialGradient" ||
           shape == "clipPath" || shape == "stop" || shape == "mask" ||
           shape == "filter" || shape.hasPrefix("fe") {
            return
        }
        let attrOp = max(0, min(1, svgNumAttr(el, "opacity", 1.0)))
        let elemOp = c.style.opacity * attrOp
        guard elemOp > 0.002 else { return }

        context.saveGState()
        let tf = svgTransform(el)
        if !tf.isIdentity { context.concatenate(tf) }

        if let clipAttr = svgAttr(el, "clipPath") {
            let subPath = CGMutablePath()
            var dummyRule: CGPathFillRule = .winding
            if shape == "group" || shape == "g" {
                svgAppendClipChildren(frameNode, raw, transform: .identity, into: subPath, fillRule: &dummyRule)
            } else if let built = svgBuildLeafPath(shape, el) {
                subPath.addPath(built.path)
            }
            let sb = subPath.boundingBoxOfPath
            let bbox = sb.isNull ? CGRect(x: 0, y: 0, width: 1, height: 1) : sb
            svgApplyClipUrl(frameNode, context: context, defs: defs, clipAttr: clipAttr, bbox: bbox)
        }

        let isolated = elemOp < 0.999
        if isolated {
            context.setAlpha(CGFloat(elemOp))
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            context.saveGState()
            context.setAlpha(1.0)
        }

        if shape == "group" || shape == "g" {
            if let kids = c.children {
                for i in 0..<c.child_count {
                    if let child = kids[i] {
                        drawSvgNode(frameNode, context: context, defs: defs, vb: vb, raw: UnsafePointer(child), depth: depth + 1)
                    }
                }
            }
        } else if c.style.visible, let built = svgBuildLeafPath(shape, el) {
            let path = built.path
            let rawBbox = path.boundingBoxOfPath
            let bbox = rawBbox.isNull ? CGRect(x: 0, y: 0, width: 1, height: 1) : rawBbox

            let fill = c.style.svg_fill
            let fillOpacity = c.style.svg_fill_opacity
            let fillRule: CGPathFillRule = (c.style.svg_fill_rule == LP_SVG_FILL_RULE_EVENODD) ? .evenOdd : .winding
            if built.canFill && fill.kind != LP_SVG_PAINT_NONE && fillOpacity > 0 {
                if fill.kind == LP_SVG_PAINT_COLOR || fill.kind == LP_SVG_PAINT_CURRENT_COLOR {
                    let col = (fill.kind == LP_SVG_PAINT_CURRENT_COLOR) ? c.style.color : fill.color
                    if ((col >> 24) & 0xFF) > 0 {
                        context.addPath(path)
                        context.setFillColor(svgColor(col, alphaMul: fillOpacity))
                        context.fillPath(using: fillRule)
                    }
                } else if fill.kind == LP_SVG_PAINT_URL {
                    let id = svgUrlId(fill)
                    context.saveGState()
                    context.addPath(path)
                    context.clip(using: fillRule)
                    let drewGrad = svgDrawGradient(frameNode, context: context, defs: defs, vb: vb,
                                                   id: id, bbox: bbox, alphaMul: fillOpacity)
                    context.restoreGState()
                    if !drewGrad && fill.has_fallback {
                        let col = fill.fallback_current_color ? c.style.color : fill.color
                        if ((col >> 24) & 0xFF) > 0 {
                            context.addPath(path)
                            context.setFillColor(svgColor(col, alphaMul: fillOpacity))
                            context.fillPath(using: fillRule)
                        }
                    }
                }
            }

            let stroke = c.style.svg_stroke
            let strokeOpacity = c.style.svg_stroke_opacity
            let strokeWidth = vb.withUnsafeBufferPointer { vbuf in
                lpcss_resolve_svg_stroke_width(c.style.svg_stroke_width, vbuf.baseAddress)
            }
            if stroke.kind != LP_SVG_PAINT_NONE && strokeWidth > 0 && strokeOpacity > 0 {
                let lineCap: CGLineCap = (c.style.svg_stroke_linecap == LP_SVG_LINECAP_ROUND) ? .round
                    : (c.style.svg_stroke_linecap == LP_SVG_LINECAP_SQUARE) ? .square : .butt
                let lineJoin: CGLineJoin = (c.style.svg_stroke_linejoin == LP_SVG_LINEJOIN_ROUND) ? .round
                    : (c.style.svg_stroke_linejoin == LP_SVG_LINEJOIN_BEVEL) ? .bevel : .miter
                let miterLimit = CGFloat((c.style.svg_stroke_miterlimit >= 1.0 && c.style.svg_stroke_miterlimit.isFinite)
                    ? c.style.svg_stroke_miterlimit : 4.0)
                if stroke.kind == LP_SVG_PAINT_COLOR || stroke.kind == LP_SVG_PAINT_CURRENT_COLOR {
                    let col = (stroke.kind == LP_SVG_PAINT_CURRENT_COLOR) ? c.style.color : stroke.color
                    if ((col >> 24) & 0xFF) > 0 {
                        context.addPath(path)
                        context.setLineWidth(CGFloat(strokeWidth))
                        context.setLineCap(lineCap)
                        context.setLineJoin(lineJoin)
                        context.setMiterLimit(miterLimit)
                        context.setStrokeColor(svgColor(col, alphaMul: strokeOpacity))
                        context.strokePath()
                    }
                } else if stroke.kind == LP_SVG_PAINT_URL {
                    let id = svgUrlId(stroke)
                    let stroked = path.copy(strokingWithWidth: CGFloat(strokeWidth),
                                            lineCap: lineCap, lineJoin: lineJoin, miterLimit: miterLimit)
                    context.saveGState()
                    context.addPath(stroked)
                    context.clip()
                    let drewGrad = svgDrawGradient(frameNode, context: context, defs: defs, vb: vb,
                                                   id: id, bbox: bbox, alphaMul: strokeOpacity)
                    context.restoreGState()
                    if !drewGrad && stroke.has_fallback {
                        let col = stroke.fallback_current_color ? c.style.color : stroke.color
                        if ((col >> 24) & 0xFF) > 0 {
                            context.addPath(path)
                            context.setLineWidth(CGFloat(strokeWidth))
                            context.setLineCap(lineCap)
                            context.setLineJoin(lineJoin)
                            context.setMiterLimit(miterLimit)
                            context.setStrokeColor(svgColor(col, alphaMul: strokeOpacity))
                            context.strokePath()
                        }
                    }
                }
            }
        }

        if isolated {
            context.restoreGState()
            context.endTransparencyLayer()
        }
        context.restoreGState()
    }
    private static func drawSvg(_ node: Node, context: CGContext) {
        let frameNode = node.source.frameNode
        let raw = frameNode.nativeNode
        let n = raw.pointee
        let cx = n.pad_left, cy = n.pad_top
        let cw = max(0, n.width - n.pad_left - n.pad_right)
        let ch = max(0, n.paint_facts.box_height - n.pad_top - n.pad_bottom)
        guard cw > 0, ch > 0 else { return }

        let rootEl = frameNode.element
        let svgOp = max(0, min(1, svgNumAttr(rootEl, "opacity", 1.0)))
        guard svgOp > 0.002 else { return }

        var vb: [Float] = [n.svg_viewbox.0, n.svg_viewbox.1, n.svg_viewbox.2, n.svg_viewbox.3]
        var hasVb = vb[2] > 0 && vb[3] > 0
        if !hasVb, let rootEl, let vbPtr = lp_element_attr(rootEl, "viewBox") {
            hasVb = lp_svg_parse_viewbox(vbPtr, &vb)
        }

        var scale: Float = 1.0, tx: Float = cx, ty: Float = cy
        if hasVb {
            vb.withUnsafeBufferPointer { vbuf in
                lp_svg_meet_transform(vbuf.baseAddress, cx, cy, cw, ch, &scale, &tx, &ty)
            }
        } else {
            let effZoom = (n.style.effective_zoom > 0 && n.style.effective_zoom.isFinite) ? n.style.effective_zoom : 1.0
            scale = effZoom
            tx = cx
            ty = cy
            vb = [0, 0, cw / effZoom, ch / effZoom]
        }

        var defs: [String: UnsafePointer<LpLayoutNode>] = [:]
        svgCollectDefs(frameNode, raw, into: &defs)

        context.saveGState()
        context.clip(to: CGRect(x: CGFloat(cx), y: CGFloat(cy), width: CGFloat(cw), height: CGFloat(ch)))
        let rootIso = svgOp < 0.999
        if rootIso {
            context.setAlpha(CGFloat(svgOp))
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            context.saveGState()
            context.setAlpha(1.0)
        }
        context.translateBy(x: CGFloat(tx), y: CGFloat(ty))
        context.scaleBy(x: CGFloat(scale), y: CGFloat(scale))

        if let kids = n.children {
            for i in 0..<n.child_count {
                if let child = kids[i] {
                    drawSvgNode(frameNode, context: context, defs: defs, vb: vb, raw: UnsafePointer(child), depth: 0)
                }
            }
        }

        if rootIso {
            context.restoreGState()
            context.endTransparencyLayer()
        }
        context.restoreGState()
    }
    @inline(never)
    private static func buildClipPath(_ nodePtr: UnsafePointer<LpLayoutNode>) -> (path: CGPath, fillRule: CGPathFillRule, empty: Bool)? {
        let cpPtr = nodePtr.stylePtr.clipPathPtr
        guard cpPtr.pointee.active else { return nil }
        var cm = LpClipMetrics()
        let rTuple = nodePtr.pointee.paint_facts.radii
        let radii: [Float] = [rTuple.0, rTuple.1, rTuple.2, rTuple.3]
        radii.withUnsafeBufferPointer { rbuf in
            lp_layout_clip_metrics(nodePtr, nodePtr.pointee.paint_facts.box_height, rbuf.baseAddress, &cm)
        }
        var cmds = LpClipCmdList()
        guard lp_clip_path_build_commands(cpPtr, &cm, 0.0, 0.0, &cmds) else {
            return (CGMutablePath(), .winding, true)
        }
        defer { lp_clip_path_cmd_list_free(&cmds) }
        guard cmds.count > 0, let rawCmds = cmds.cmds else {
            return (CGMutablePath(), .winding, true)
        }
        let path = CGMutablePath()
        for i in 0..<Int(cmds.count) {
            let c = rawCmds[i]
            switch c.kind {
            case LP_CLIP_CMD_MOVE_TO:
                path.move(to: CGPoint(x: c.x, y: c.y))
            case LP_CLIP_CMD_LINE_TO:
                path.addLine(to: CGPoint(x: c.x, y: c.y))
            case LP_CLIP_CMD_CUBIC_TO:
                path.addCurve(to: CGPoint(x: c.x, y: c.y),
                              control1: CGPoint(x: c.x1, y: c.y1),
                              control2: CGPoint(x: c.x2, y: c.y2))
            case LP_CLIP_CMD_CLOSE:
                path.closeSubpath()
            default:
                break
            }
        }
        let fillRule: CGPathFillRule = (cmds.fill_rule == LP_CLIP_FILL_EVENODD) ? .evenOdd : .winding
        return (path, fillRule, false)
    }

    @inline(never)
    private static func drawBodySelf(_ node: Node, context: CGContext,
                                     backdrop: (image: CGImage, px0: Int, py0: Int, pw: Int, ph: Int)?,
                                     offX: Int, offY: Int, targetHeight: Int) {
        let nodePtr = node.source.frameNode.nativeNode
        let stylePtr = nodePtr.stylePtr
        for shadow in node.outerShadows { drawRaster(shadow,context) }
        if let bd = backdrop {
            context.saveGState()
            context.addPath(node.outer); context.clip()
            let inv = context.ctm.inverted()
            context.concatenate(inv)
            let drawX = CGFloat(bd.px0 - offX)
            let drawY = CGFloat(targetHeight - ((bd.py0 - offY) + bd.ph))
            context.draw(bd.image, in: CGRect(x: drawX, y: drawY, width: CGFloat(bd.pw), height: CGFloat(bd.ph)))
            context.restoreGState()
        }
        if !node.source.suppressBackground && !nodePtr.pointee.suppress_background {
            if lp_bg_needs_custom_render(stylePtr.bgPtr) {
                drawCustomBackground(node, context: context)
            } else {
                context.addPath(node.outer); context.setFillColor(rgba(nodePtr.pointee.visual.background_color)); context.fillPath()
                if let gradient = node.gradient { context.saveGState(); context.addPath(node.outer); context.clip(); drawRaster(gradient,context); context.restoreGState() }
            }
        }
        if node.contentImage != nil { drawContentImage(node, context: context) }
        if nodePtr.pointee.svg_container { drawSvg(node, context: context) }
        for shadow in node.innerShadows { drawRaster(shadow,context) }
        if !nodePtr.pointee.suppress_borders {
            if !drawBorderImage(node, context: context) { drawBorders(node, context) }
        }
        if nodePtr.pointee.col_rule_count > 0 { drawColumnRules(node, context) }
        if let text = node.text {
            let drawColor = node.source.textColorOverride ?? nodePtr.pointee.visual.color
            let drawStylePtr = node.source.textStyleOverridePtr ?? stylePtr
            let padLeft = nodePtr.pointee.pad_left, padRight = nodePtr.pointee.pad_right
            let padTop = nodePtr.pointee.pad_top, padBottom = nodePtr.pointee.pad_bottom
            let width = nodePtr.pointee.width, boxHeight = nodePtr.pointee.paint_facts.box_height
            context.saveGState(); context.setFillColor(rgba(drawColor))
            let kind = nodePtr.pointee.kind
            if kind == LP_LN_BUTTON || kind == LP_LN_INPUT || stylePtr.pointee.text_overflow_ellipsis {
                context.clip(to: CGRect(x: CGFloat(padLeft),y: CGFloat(padTop),width: CGFloat(max(0,width-padLeft-padRight)),
                                        height: CGFloat(max(0,boxHeight-padTop-padBottom))))
            }
            if (node.source.textBgColor >> 24) != 0 {
                context.setFillColor(rgba(node.source.textBgColor))
                context.fill(CGRect(x: CGFloat(padLeft), y: CGFloat(node.source.textBgY),
                                    width: CGFloat(max(0, width - padLeft - padRight)),
                                    height: CGFloat(max(0, node.source.textBgHeight))))
                context.setFillColor(rgba(drawColor))
            }
            var textSel: NativeTextSelection? = nil
            let selStart = nodePtr.pointee.selection_start, selEnd = nodePtr.pointee.selection_end
            if selEnd > selStart {
                var bg: LpColor = 0
                var fg: LpColor = drawColor
                if lp_layout_selection_colors(nodePtr, &bg, &fg) {
                    var selShadows: [LpTextShadow] = []
                    if let sp = lp_layout_selection_style(nodePtr), sp.pointee.text_shadow_count > 0 {
                        let cnt = Int(sp.pointee.text_shadow_count)
                        selShadows.reserveCapacity(cnt)
                        let base = UnsafeRawPointer(sp)
                            .advanced(by: MemoryLayout<LpComputedStyle>.offset(of: \LpComputedStyle.text_shadows)!)
                            .assumingMemoryBound(to: LpTextShadow.self)
                        for i in 0..<cnt { selShadows.append(base[i]) }
                    }
                    textSel = NativeTextSelection(startByte: selStart, endByte: selEnd,
                                                  bgColor: bg, fgColor: fg, shadows: selShadows)
                }
            }
            let drawStyle = drawStylePtr.pointee
            if lp_wm_is_vertical(drawStyle.writing_mode) {
                let availRect = CGRect(x: CGFloat(padLeft), y: CGFloat(padTop),
                                       width: CGFloat(max(0, width - padLeft - padRight)),
                                       height: CGFloat(max(0, boxHeight - padTop - padBottom)))
                text.drawVertical(in: context, availRect: availRect, style: drawStyle, color: drawColor, selection: textSel)
            } else {
                text.draw(in: context, at: CGPoint(x: node.source.textX, y: node.source.textY), style: drawStyle, color: drawColor, selection: textSel)
            }
            context.restoreGState()
        }
    }

    private static func drawBody(_ node: Node, context: CGContext,
                                 backdrop: (image: CGImage, px0: Int, py0: Int, pw: Int, ph: Int)?,
                                 offX: Int, offY: Int, targetHeight: Int, paintChildren: Bool) {
        let nodePtr = node.source.frameNode.nativeNode
        let stylePtr = nodePtr.stylePtr
        var pushedClipPath = false
        if let cp = buildClipPath(nodePtr) {
            if cp.empty { return }
            context.saveGState()
            context.addPath(cp.path)
            context.clip(using: cp.fillRule)
            pushedClipPath = true
        }
        defer {
            if pushedClipPath { context.restoreGState() }
        }
        let isVisible = nodePtr.pointee.visual.visible
        if isVisible {
            drawBodySelf(node, context: context, backdrop: backdrop, offX: offX, offY: offY, targetHeight: targetHeight)
        }
        if paintChildren && !node.children.isEmpty && !nodePtr.pointee.svg_container {
            context.saveGState()
            let clipX = nodePtr.pointee.paint_facts.clip_x, clipY = nodePtr.pointee.paint_facts.clip_y
            if clipX && clipY { context.addPath(node.inner); context.clip() }
            else if clipX || clipY {
                let current = context.boundingBoxOfClipPath
                let bl = stylePtr.pointee.border_left, br = stylePtr.pointee.border_right
                let bt = stylePtr.pointee.border_top, bb = stylePtr.pointee.border_bottom
                context.clip(to: CGRect(x: clipX ? CGFloat(bl) : current.minX,y: clipY ? CGFloat(bt) : current.minY,
                                        width: clipX ? CGFloat(max(0,nodePtr.pointee.width-bl-br)) : current.width,
                                        height: clipY ? CGFloat(max(0,nodePtr.pointee.paint_facts.box_height-bt-bb)) : current.height))
            }
            var childP3D: LpMat4? = nil
            let sx = nodePtr.pointee.scroll_offset_x, sy = nodePtr.pointee.scroll_offset_y
            if stylePtr.pointee.has_perspective {
                var pm = LpMat4()
                lp_mat4_perspective_origin(Double(stylePtr.pointee.perspective),
                                           Double(nodePtr.pointee.paint_facts.perspective_origin_x),
                                           Double(nodePtr.pointee.paint_facts.perspective_origin_y), &pm)
                if sx != 0 || sy != 0 {
                    var sc = LpMat4(), combined = LpMat4()
                    lp_mat4_translate(Double(-sx), Double(-sy), 0, &sc)
                    lp_mat4_mul(&pm, &sc, &combined)
                    pm = combined
                }
                childP3D = pm
            } else if sx != 0 || sy != 0 {
                context.translateBy(x: -CGFloat(sx), y: -CGFloat(sy))
            }
            for child in node.children { draw(child, context: context, parent3D: childP3D, paintChildren: true) }
            context.restoreGState()
        }
        if isVisible {
            drawScrollbars(node, context)
            drawOutline(node, context)
        }
    }

    @inline(never)
    private static func applyNodeMask(_ nodePtr: UnsafePointer<LpLayoutNode>, boxX: Double, boxY: Double, scale: Double,
                                      colorSpace: CGColorSpace,
                                      ptr: UnsafeMutablePointer<UInt8>, width: Int, height: Int, stride: Int) {
        let stylePtr = nodePtr.stylePtr
        let maskPtr = stylePtr.maskPtr
        guard maskPtr.pointee.active else { return }
        var mm = LpMaskMetrics()
        mm.box_x = boxX
        mm.box_y = boxY
        mm.box_w = Double(nodePtr.pointee.width)
        mm.box_h = Double(nodePtr.pointee.paint_facts.box_height)
        let bt = (stylePtr.pointee.border_top_style != LP_BORDER_NONE) ? Double(stylePtr.pointee.border_top) : 0.0
        let br = (stylePtr.pointee.border_right_style != LP_BORDER_NONE) ? Double(stylePtr.pointee.border_right) : 0.0
        let bb = (stylePtr.pointee.border_bottom_style != LP_BORDER_NONE) ? Double(stylePtr.pointee.border_bottom) : 0.0
        let bl = (stylePtr.pointee.border_left_style != LP_BORDER_NONE) ? Double(stylePtr.pointee.border_left) : 0.0
        mm.border_top = bt; mm.border_right = br; mm.border_bottom = bb; mm.border_left = bl
        mm.padding_top = max(0.0, Double(nodePtr.pointee.pad_top) - bt)
        mm.padding_right = max(0.0, Double(nodePtr.pointee.pad_right) - br)
        mm.padding_bottom = max(0.0, Double(nodePtr.pointee.pad_bottom) - bb)
        mm.padding_left = max(0.0, Double(nodePtr.pointee.pad_left) - bl)
        let rTuple = nodePtr.pointee.paint_facts.radii
        mm.radii = (Double(rTuple.0), Double(rTuple.1), Double(rTuple.2), Double(rTuple.3))
        mm.scale = scale
        let ir = stylePtr.pointee.image_rendering
        mm.image_pixelated = (ir == LP_IR_PIXELATED || ir == LP_IR_CRISP_EDGES)
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        let applyExif = (stylePtr.pointee.image_orientation != LP_IO_NONE)
        var maskExts: [DecodedExternalImg] = []
        let imgCount = Int(maskPtr.pointee.image_count)
        if imgCount > 0 {
            let imgs = UnsafeRawPointer(maskPtr)
                .advanced(by: MemoryLayout<LpCssMask>.offset(of: \LpCssMask.images)!)
                .assumingMemoryBound(to: LpMaskImageLayer.self)
            let cnt = min(imgCount, Int(LP_MASK_MAX_LAYERS))
            for i in 0..<cnt {
                if imgs[i].kind == LP_MASK_IMG_URL, let urlPtr = imgs[i].url {
                    let srcStr = String(cString: urlPtr)
                    if !srcStr.hasPrefix("#"),
                       let dec = decodeExternalImageBytes(src: srcStr, layerIndex: i, colorSpace: colorSpace,
                                                          applyExif: applyExif, bitmapInfo: bitmapInfo) {
                        maskExts.append(dec)
                    }
                }
            }
        }
        _ = withExternalImages(maskExts) { extPtr, extCount in
            lp_mask_apply_buffer(maskPtr, &mm, extPtr, extCount, ptr, UInt32(width), UInt32(height),
                                 UInt32(stride), LP_FILTER_FMT_BGRA8_PREMUL)
        }
    }

    @inline(never)
    private static func drawNonAffine3D(_ node: Node, context: CGContext, totalM: inout LpMat4, paintChildren: Bool) {
        let nodePtr = node.source.frameNode.nativeNode
        let stylePtr = nodePtr.stylePtr
        guard let colorSpace = context.colorSpace else { return }
        let ctm = context.ctm
        let sw = context.width, sh = context.height
        guard sw > 0, sh > 0 else { return }
        var ctmM = LpMat4()
        lp_mat4_identity(&ctmM)
        ctmM.m.0 = Double(ctm.a)
        ctmM.m.1 = Double(-ctm.b)
        ctmM.m.4 = Double(ctm.c)
        ctmM.m.5 = Double(-ctm.d)
        ctmM.m.12 = Double(ctm.tx)
        ctmM.m.13 = Double(sh) - Double(ctm.ty)
        var mPhys = LpMat4()
        lp_mat4_mul(&ctmM, &totalM, &mPhys)

        let w = CGFloat(nodePtr.pointee.width), h = CGFloat(nodePtr.pointee.paint_facts.box_height)
        var ub = CGRect(x: 0, y: 0, width: w, height: h)
        if paintChildren {
            subtreeBounds(node, ox: 0, oy: 0, bounds: &ub, depth: 0)
        } else {
            let oOut = max(max(CGFloat(lp_outline_outset(stylePtr)), CGFloat(lp_text_shadow_outset(stylePtr))),
                           CGFloat(lp_border_image_outset(stylePtr)))
            if oOut > 0 {
                ub = ub.union(CGRect(x: -oOut, y: -oOut, width: w + oOut * 2, height: h + oOut * 2))
            }
            for shd in node.outerShadows { ub = ub.union(shd.rect) }
        }
        var baseScale = max(hypot(Double(ctm.a), Double(ctm.b)), hypot(Double(ctm.c), Double(ctm.d)))
        if !baseScale.isFinite || baseScale < 1.0 { baseScale = 1.0 }
        if baseScale > 4.0 { baseScale = 4.0 }
        var ux0 = Double(ub.minX), uy0 = Double(ub.minY), ux1 = Double(ub.maxX), uy1 = Double(ub.maxY)
        let filterPtr = stylePtr.filterPtr
        let hasFilter = filterPtr.pointee.count > 0
        if hasFilter {
            let fo = lp_filter_compute_outset(filterPtr, baseScale)
            ux0 -= Double(fo.left) / baseScale
            uy0 -= Double(fo.top) / baseScale
            ux1 += Double(fo.right) / baseScale
            uy1 += Double(fo.bottom) / baseScale
        }
        ux0 -= 1.0; uy0 -= 1.0; ux1 += 1.0; uy1 += 1.0
        let lw = ux1 - ux0, lh = uy1 - uy0
        guard lw > 0, lh > 0 else { return }

        var srcScale = baseScale
        let maxDim = max(lw * srcScale, lh * srcScale)
        if maxDim > 4096.0 { srcScale *= 4096.0 / maxDim }
        let srcW = Int(ceil(lw * srcScale)), srcH = Int(ceil(lh * srcScale))
        guard srcW > 0, srcH > 0, srcW <= 8192, srcH <= 8192 else { return }

        var dstB = LpTransformBounds()
        guard lp_transform3d_project_bounds(&mPhys, ux0, uy0, ux1, uy1,
                                            0, 0, Int32(sw), Int32(sh), &dstB) else { return }
        let dstW = Int(dstB.width), dstH = Int(dstB.height)
        guard dstW > 0, dstH > 0 else { return }

        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let srcCtx = CGContext(data: nil, width: srcW, height: srcH, bitsPerComponent: 8,
                                     bytesPerRow: srcW * 4, space: colorSpace, bitmapInfo: bitmapInfo),
              let srcData = srcCtx.data else { return }
        srcCtx.translateBy(x: 0, y: CGFloat(srcH))
        srcCtx.scaleBy(x: CGFloat(srcScale), y: -CGFloat(srcScale))
        srcCtx.translateBy(x: CGFloat(-ux0), y: CGFloat(-uy0))
        drawBody(node, context: srcCtx, backdrop: nil, offX: 0, offY: 0, targetHeight: srcH, paintChildren: paintChildren)
        let srcPtr = srcData.assumingMemoryBound(to: UInt8.self)
        if hasFilter {
            _ = lp_filter_apply_buffer(filterPtr, srcPtr, UInt32(srcW), UInt32(srcH),
                                       UInt32(srcCtx.bytesPerRow), LP_FILTER_FMT_BGRA8_PREMUL, srcScale, false)
        }
        if stylePtr.maskPtr.pointee.active {
            applyNodeMask(nodePtr, boxX: -ux0, boxY: -uy0, scale: srcScale, colorSpace: colorSpace,
                          ptr: srcPtr, width: srcW, height: srcH, stride: srcCtx.bytesPerRow)
        }
        let dstStride = dstW * 4
        var warped = Data(count: dstStride * dstH)
        let warpedOk = warped.withUnsafeMutableBytes { raw -> Bool in
            guard let dstPtr = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return false }
            return lp_transform3d_warp_buffer(srcPtr, UInt32(srcW), UInt32(srcH), UInt32(srcCtx.bytesPerRow),
                                              ux0, uy0, srcScale, &mPhys,
                                              dstPtr, dstB.x0, dstB.y0, UInt32(dstW), UInt32(dstH),
                                              UInt32(dstStride), LP_TF3D_FMT_BGRA8_PREMUL)
        }
        guard warpedOk, let provider = CGDataProvider(data: warped as CFData) else { return }
        let cgInfo = CGBitmapInfo(rawValue: bitmapInfo)
        guard let wimg = CGImage(width: dstW, height: dstH, bitsPerComponent: 8, bitsPerPixel: 32,
                                 bytesPerRow: dstStride, space: colorSpace, bitmapInfo: cgInfo,
                                 provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return }
        context.saveGState()
        let blend = stylePtr.pointee.mix_blend_mode
        if blend != LP_BLEND_NORMAL { context.setBlendMode(cgBlendMode(blend)) }
        context.setAlpha(CGFloat(nodePtr.pointee.visual.opacity))
        context.concatenate(ctm.inverted())
        let drawY = CGFloat(sh - (Int(dstB.y0) + dstH))
        context.draw(wimg, in: CGRect(x: CGFloat(dstB.x0), y: drawY, width: CGFloat(dstW), height: CGFloat(dstH)))
        context.restoreGState()
    }

    @inline(never)
    private static func drawMasked(_ node: Node, context: CGContext, colorSpace: CGColorSpace, paintChildren: Bool) -> Bool {
        let nodePtr = node.source.frameNode.nativeNode
        let stylePtr = nodePtr.stylePtr
        let filterPtr = stylePtr.filterPtr
        let hasFilter = filterPtr.pointee.count > 0
        let ctm = context.ctm
        var mScale = max(hypot(Double(ctm.a), Double(ctm.b)), hypot(Double(ctm.c), Double(ctm.d)))
        if !mScale.isFinite || mScale < 1.0 { mScale = 1.0 }
        if mScale > 4.0 { mScale = 4.0 }
        let w = CGFloat(nodePtr.pointee.width), h = CGFloat(nodePtr.pointee.paint_facts.box_height)
        var ub = CGRect(x: 0, y: 0, width: w, height: h)
        if paintChildren {
            subtreeBounds(node, ox: 0, oy: 0, bounds: &ub, depth: 0)
        } else {
            let oOut = max(max(CGFloat(lp_outline_outset(stylePtr)), CGFloat(lp_text_shadow_outset(stylePtr))),
                           CGFloat(lp_border_image_outset(stylePtr)))
            if oOut > 0 {
                ub = ub.union(CGRect(x: -oOut, y: -oOut, width: w + oOut * 2, height: h + oOut * 2))
            }
            for shd in node.outerShadows { ub = ub.union(shd.rect) }
        }
        var ux0 = Double(ub.minX), uy0 = Double(ub.minY), ux1 = Double(ub.maxX), uy1 = Double(ub.maxY)
        if hasFilter {
            let fo = lp_filter_compute_outset(filterPtr, mScale)
            ux0 -= Double(fo.left) / mScale
            uy0 -= Double(fo.top) / mScale
            ux1 += Double(fo.right) / mScale
            uy1 += Double(fo.bottom) / mScale
        }
        ux0 -= 1.0; uy0 -= 1.0; ux1 += 1.0; uy1 += 1.0
        let lw = ux1 - ux0, lh = uy1 - uy0
        guard lw > 0, lh > 0 else { return false }
        let maxDim = max(lw * mScale, lh * mScale)
        if maxDim > 4096.0 { mScale *= 4096.0 / maxDim }
        let mw = Int(ceil(lw * mScale)), mh = Int(ceil(lh * mScale))
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard mw > 0, mh > 0, mw <= 8192, mh <= 8192,
              let mctx = CGContext(data: nil, width: mw, height: mh, bitsPerComponent: 8,
                                   bytesPerRow: mw * 4, space: colorSpace, bitmapInfo: bitmapInfo),
              let mdata = mctx.data else { return false }
        mctx.translateBy(x: 0, y: CGFloat(mh))
        mctx.scaleBy(x: CGFloat(mScale), y: -CGFloat(mScale))
        mctx.translateBy(x: CGFloat(-ux0), y: CGFloat(-uy0))
        drawBody(node, context: mctx, backdrop: nil, offX: 0, offY: 0, targetHeight: mh, paintChildren: paintChildren)
        let mptr = mdata.assumingMemoryBound(to: UInt8.self)
        if hasFilter {
            _ = lp_filter_apply_buffer(filterPtr, mptr, UInt32(mw), UInt32(mh),
                                       UInt32(mctx.bytesPerRow), LP_FILTER_FMT_BGRA8_PREMUL, mScale, false)
        }
        applyNodeMask(nodePtr, boxX: -ux0, boxY: -uy0, scale: mScale, colorSpace: colorSpace,
                      ptr: mptr, width: mw, height: mh, stride: mctx.bytesPerRow)
        if let mimg = mctx.makeImage() {
            let dstW = CGFloat(Double(mw) / mScale)
            let dstH = CGFloat(Double(mh) / mScale)
            context.saveGState()
            let blend = stylePtr.pointee.mix_blend_mode
            if blend != LP_BLEND_NORMAL { context.setBlendMode(cgBlendMode(blend)) }
            context.setAlpha(CGFloat(nodePtr.pointee.visual.opacity))
            context.translateBy(x: CGFloat(ux0), y: CGFloat(uy0) + dstH)
            context.scaleBy(x: 1, y: -1)
            context.draw(mimg, in: CGRect(x: 0, y: 0, width: dstW, height: dstH))
            context.restoreGState()
        }
        return true
    }

    @inline(never)
    private static func drawFiltered(_ node: Node, context: CGContext, colorSpace: CGColorSpace,
                                     backdrop: (image: CGImage, px0: Int, py0: Int, pw: Int, ph: Int)?,
                                     paintChildren: Bool) -> Bool {
        let nodePtr = node.source.frameNode.nativeNode
        let stylePtr = nodePtr.stylePtr
        let filterPtr = stylePtr.filterPtr
        let ctm = context.ctm
        let sh = context.height
        let scale = max(hypot(Double(ctm.a), Double(ctm.b)), hypot(Double(ctm.c), Double(ctm.d)))
        guard scale.isFinite, scale > 0 else { return false }
        var ub = CGRect.null
        subtreeBounds(node, ox: 0, oy: 0, bounds: &ub, depth: 0)
        guard !ub.isNull else { return false }
        let pts = [CGPoint(x: ub.minX, y: ub.minY), CGPoint(x: ub.maxX, y: ub.minY),
                   CGPoint(x: ub.maxX, y: ub.maxY), CGPoint(x: ub.minX, y: ub.maxY)]
            .map { pt -> CGPoint in
                let d = pt.applying(ctm)
                return CGPoint(x: d.x, y: CGFloat(sh) - d.y)
            }
        let minX = pts.map(\.x).min() ?? 0, maxX = pts.map(\.x).max() ?? 0
        let minY = pts.map(\.y).min() ?? 0, maxY = pts.map(\.y).max() ?? 0
        let outset = lp_filter_compute_outset(filterPtr, scale)
        let fx0 = Int(floor(minX)) - Int(outset.left) - 2
        let fy0 = Int(floor(minY)) - Int(outset.top) - 2
        let fx1 = Int(ceil(maxX)) + Int(outset.right) + 2
        let fy1 = Int(ceil(maxY)) + Int(outset.bottom) + 2
        let fw = fx1 - fx0, fh = fy1 - fy0
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard fw > 0, fh > 0, fw <= 8192, fh <= 8192,
              let fctx = CGContext(data: nil, width: fw, height: fh, bitsPerComponent: 8,
                                   bytesPerRow: fw * 4, space: colorSpace, bitmapInfo: bitmapInfo) else { return false }
        var shifted = ctm
        shifted.tx -= CGFloat(fx0)
        shifted.ty -= CGFloat(sh - (fy0 + fh))
        fctx.concatenate(shifted)
        drawBody(node, context: fctx, backdrop: backdrop, offX: fx0, offY: fy0, targetHeight: fh, paintChildren: paintChildren)
        if let fdata = fctx.data {
            _ = lp_filter_apply_buffer(filterPtr, fdata.assumingMemoryBound(to: UInt8.self),
                                       UInt32(fw), UInt32(fh), UInt32(fctx.bytesPerRow),
                                       LP_FILTER_FMT_BGRA8_PREMUL, scale, false)
        }
        if let fimg = fctx.makeImage() {
            context.saveGState()
            let blend = stylePtr.pointee.mix_blend_mode
            if blend != LP_BLEND_NORMAL { context.setBlendMode(cgBlendMode(blend)) }
            context.setAlpha(CGFloat(nodePtr.pointee.visual.opacity))
            context.concatenate(ctm.inverted())
            let drawY = CGFloat(sh - (fy0 + fh))
            context.draw(fimg, in: CGRect(x: CGFloat(fx0), y: drawY, width: CGFloat(fw), height: CGFloat(fh)))
            context.restoreGState()
        }
        return true
    }

    private static func draw(_ node: Node, context: CGContext, parent3D: LpMat4? = nil, paintChildren: Bool = true) {
        let nodePtr = node.source.frameNode.nativeNode
        let stylePtr = nodePtr.stylePtr
        guard nodePtr.pointee.laid_out, nodePtr.pointee.visual.display != LP_DISP_NONE else { return }
        let opacity = nodePtr.pointee.visual.opacity
        guard opacity > 0 else { return }

        var totalM = NativePaintTransform.totalMat4(nodePtr, parent3D: parent3D)
        guard lp_mat4_finite(&totalM) else { return }

        let clipX = nodePtr.pointee.paint_facts.clip_x, clipY = nodePtr.pointee.paint_facts.clip_y
        let filterCount = stylePtr.filterPtr.pointee.count
        let maskActive = stylePtr.maskPtr.pointee.active
        let blend = stylePtr.pointee.mix_blend_mode
        let containFlags = lp_style_effective_contain(stylePtr)
        let iso = stylePtr.pointee.isolation_isolate
        let effPreserve3D = paintChildren && stylePtr.pointee.preserve_3d && opacity >= 0.999 &&
                            filterCount == 0 && stylePtr.backdropFilterPtr.pointee.count == 0 && !maskActive &&
                            !stylePtr.clipPathPtr.pointee.active && !iso &&
                            (containFlags & UInt8(LP_CONTAIN_LAYOUT | LP_CONTAIN_PAINT)) == 0 &&
                            blend == LP_BLEND_NORMAL &&
                            !(clipX || clipY) && !node.children.isEmpty
        if effPreserve3D {
            var child3D = totalM
            if stylePtr.pointee.has_perspective {
                var pm = LpMat4(), combined = LpMat4()
                lp_mat4_perspective_origin(Double(stylePtr.pointee.perspective),
                                           Double(nodePtr.pointee.paint_facts.perspective_origin_x),
                                           Double(nodePtr.pointee.paint_facts.perspective_origin_y), &pm)
                lp_mat4_mul(&child3D, &pm, &combined)
                child3D = combined
            }
            let sx = nodePtr.pointee.scroll_offset_x, sy = nodePtr.pointee.scroll_offset_y
            if sx != 0 || sy != 0 {
                var sc = LpMat4(), combined = LpMat4()
                lp_mat4_translate(Double(-sx), Double(-sy), 0, &sc)
                lp_mat4_mul(&child3D, &sc, &combined)
                child3D = combined
            }
            let zSelf = lp_mat4_project_z(&totalM, Double(nodePtr.pointee.width) * 0.5, Double(nodePtr.pointee.paint_facts.box_height) * 0.5)
            var ord: [(child: Node, z: Double, order: Int)] = []
            ord.reserveCapacity(node.children.count)
            for (idx, child) in node.children.enumerated() {
                let cp = child.source.frameNode.nativeNode
                var cm = NativePaintTransform.totalMat4(cp, parent3D: child3D)
                let cz = lp_mat4_project_z(&cm, Double(cp.pointee.width) * 0.5, Double(cp.pointee.paint_facts.box_height) * 0.5)
                ord.append((child, cz, idx))
            }
            ord.sort { a, b in
                if a.z < b.z - 1e-5 { return true }
                if a.z > b.z + 1e-5 { return false }
                return a.order < b.order
            }
            var split = 0
            while split < ord.count && ord[split].z < zSelf - 1e-4 { split += 1 }
            for i in 0..<split { draw(ord[i].child, context: context, parent3D: child3D, paintChildren: true) }
            draw(node, context: context, parent3D: parent3D, paintChildren: false)
            for i in split..<ord.count { draw(ord[i].child, context: context, parent3D: child3D, paintChildren: true) }
            return
        }

        if stylePtr.pointee.backface_hidden && lp_mat4_is_backface(&totalM) { return }

        var aff = [Double](repeating: 0, count: 6)
        var vis = true
        let isAffine = aff.withUnsafeMutableBufferPointer { buf in
            lp_mat4_is_plane_affine(&totalM, buf.baseAddress, &vis)
        }

        if !isAffine {
            drawNonAffine3D(node, context: context, totalM: &totalM, paintChildren: paintChildren)
            return
        }

        guard vis else { return }
        context.saveGState(); defer { context.restoreGState() }
        context.concatenate(CGAffineTransform(a: aff[0], b: aff[1], c: aff[2], d: aff[3], tx: aff[4], ty: aff[5]))

        let backdrop = (nodePtr.pointee.visual.visible && stylePtr.backdropFilterPtr.pointee.count > 0)
            ? captureBackdrop(node, context: context) : nil
        if maskActive, let colorSpace = context.colorSpace {
            if drawMasked(node, context: context, colorSpace: colorSpace, paintChildren: paintChildren) { return }
        }
        if filterCount > 0, let colorSpace = context.colorSpace {
            if drawFiltered(node, context: context, colorSpace: colorSpace, backdrop: backdrop, paintChildren: paintChildren) { return }
        }

        let hasBlend = (blend != LP_BLEND_NORMAL)
        let group = opacity < 1 || iso ||
                    (containFlags & UInt8(LP_CONTAIN_LAYOUT | LP_CONTAIN_PAINT)) != 0 || hasBlend
        if hasBlend { context.setBlendMode(cgBlendMode(blend)) }
        context.setAlpha(CGFloat(opacity))
        if group {
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            if hasBlend {
                context.saveGState()
                context.setBlendMode(.normal)
            }
        }
        drawBody(node, context: context, backdrop: backdrop, offX: 0, offY: 0, targetHeight: context.height, paintChildren: paintChildren)
        if group {
            if hasBlend { context.restoreGState() }
            context.endTransparencyLayer()
        }
    }
}
#endif
