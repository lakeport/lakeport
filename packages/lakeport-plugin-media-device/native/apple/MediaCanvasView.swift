import Foundation
import CoreGraphics
import ImageIO
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif
#if canImport(LakeportIOS)
import LakeportIOS
#endif

/// 2D Canvas Drawing Surface — Apple (iOS & macOS) CoreGraphics Adapter (`dev.lakeport.media.canvas`)
/// Supports both offscreen/method-driven rendering (`canvas.draw.v1` + `canvas.snapshot.v1` PNG readback)
/// and `<native-view>` mounting via `LakeportPluginRegistry`.
public final class MediaCanvasHub {
    public static let shared = MediaCanvasHub()
    private let lock = NSLock()
    private var surfaces: [String: (width: Int, height: Int, context: CGContext)] = [:]

    private init() {}

    private static func parseColor(_ hex: String) -> (CGFloat, CGFloat, CGFloat, CGFloat) {
        let s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        let stripped = s.hasPrefix("#") ? String(s.dropFirst()) : s
        var val: UInt64 = 0
        guard Scanner(string: stripped).scanHexInt64(&val) else { return (0, 0, 0, 1) }
        if stripped.count == 6 {
            return (CGFloat((val >> 16) & 0xFF) / 255.0,
                    CGFloat((val >> 8) & 0xFF) / 255.0,
                    CGFloat(val & 0xFF) / 255.0, 1.0)
        } else if stripped.count == 8 {
            return (CGFloat((val >> 24) & 0xFF) / 255.0,
                    CGFloat((val >> 16) & 0xFF) / 255.0,
                    CGFloat((val >> 8) & 0xFF) / 255.0,
                    CGFloat(val & 0xFF) / 255.0)
        }
        return (0, 0, 0, 1)
    }

    private func getOrCreate(id: String, width: Int, height: Int) -> CGContext? {
        if let existing = surfaces[id], existing.width == width, existing.height == height {
            return existing.context
        }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                  bytesPerRow: width * 4, space: colorSpace, bitmapInfo: bitmapInfo) else {
            return nil
        }
        // Flip to top-left origin matching HTML5 Canvas / Skia / Cairo / Direct2D
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: 1, y: -1)
        surfaces[id] = (width, height, ctx)
        return ctx
    }

    public func draw(canvasId: String, width: Int, height: Int, ops: [[String: Any]]) throws {
        guard !canvasId.isEmpty, width >= 1, width <= 4096, height >= 1, height <= 4096 else {
            throw LakeportPluginError(code: .invalidArgs, message: "invalid canvasId or dimensions")
        }
        lock.lock()
        defer { lock.unlock() }
        guard let ctx = getOrCreate(id: canvasId, width: width, height: height) else {
            throw LakeportPluginError(code: .runtimeError, message: "failed to allocate CGContext")
        }
        for op in ops {
            guard let name = op["op"] as? String else { continue }
            switch name {
            case "clearRect":
                let x = (op["x"] as? NSNumber)?.doubleValue ?? 0
                let y = (op["y"] as? NSNumber)?.doubleValue ?? 0
                let w = (op["w"] as? NSNumber)?.doubleValue ?? 0
                let h = (op["h"] as? NSNumber)?.doubleValue ?? 0
                ctx.clear(CGRect(x: x, y: y, width: w, height: h))
            case "fillRect":
                let x = (op["x"] as? NSNumber)?.doubleValue ?? 0
                let y = (op["y"] as? NSNumber)?.doubleValue ?? 0
                let w = (op["w"] as? NSNumber)?.doubleValue ?? 0
                let h = (op["h"] as? NSNumber)?.doubleValue ?? 0
                ctx.fill(CGRect(x: x, y: y, width: w, height: h))
            case "strokeRect":
                let x = (op["x"] as? NSNumber)?.doubleValue ?? 0
                let y = (op["y"] as? NSNumber)?.doubleValue ?? 0
                let w = (op["w"] as? NSNumber)?.doubleValue ?? 0
                let h = (op["h"] as? NSNumber)?.doubleValue ?? 0
                ctx.stroke(CGRect(x: x, y: y, width: w, height: h))
            case "fillCircle":
                let cx = (op["cx"] as? NSNumber)?.doubleValue ?? 0
                let cy = (op["cy"] as? NSNumber)?.doubleValue ?? 0
                let r = (op["r"] as? NSNumber)?.doubleValue ?? 0
                ctx.fillEllipse(in: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
            case "strokeCircle":
                let cx = (op["cx"] as? NSNumber)?.doubleValue ?? 0
                let cy = (op["cy"] as? NSNumber)?.doubleValue ?? 0
                let r = (op["r"] as? NSNumber)?.doubleValue ?? 0
                ctx.strokeEllipse(in: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
            case "line":
                let x1 = (op["x1"] as? NSNumber)?.doubleValue ?? 0
                let y1 = (op["y1"] as? NSNumber)?.doubleValue ?? 0
                let x2 = (op["x2"] as? NSNumber)?.doubleValue ?? 0
                let y2 = (op["y2"] as? NSNumber)?.doubleValue ?? 0
                ctx.beginPath()
                ctx.move(to: CGPoint(x: x1, y: y1))
                ctx.addLine(to: CGPoint(x: x2, y: y2))
                ctx.strokePath()
            case "setFillColor":
                let (r, g, b, a) = Self.parseColor(op["color"] as? String ?? "#000000")
                ctx.setFillColor(red: r, green: g, blue: b, alpha: a)
            case "setStrokeColor":
                let (r, g, b, a) = Self.parseColor(op["color"] as? String ?? "#000000")
                ctx.setStrokeColor(red: r, green: g, blue: b, alpha: a)
            case "setLineWidth":
                let w = (op["width"] as? NSNumber)?.doubleValue ?? 1
                ctx.setLineWidth(CGFloat(w))
            case "setAlpha":
                let a = (op["alpha"] as? NSNumber)?.doubleValue ?? 1
                ctx.setAlpha(CGFloat(max(0, min(1, a))))
            case "save":
                ctx.saveGState()
            case "restore":
                ctx.restoreGState()
            case "translate":
                let dx = (op["dx"] as? NSNumber)?.doubleValue ?? 0
                let dy = (op["dy"] as? NSNumber)?.doubleValue ?? 0
                ctx.translateBy(x: CGFloat(dx), y: CGFloat(dy))
            case "scale":
                let sx = (op["sx"] as? NSNumber)?.doubleValue ?? 1
                let sy = (op["sy"] as? NSNumber)?.doubleValue ?? 1
                ctx.scaleBy(x: CGFloat(sx), y: CGFloat(sy))
            case "rotate":
                let rad = (op["radians"] as? NSNumber)?.doubleValue ?? 0
                ctx.rotate(by: CGFloat(rad))
            default:
                break
            }
        }
    }

    public func clear(canvasId: String) {
        lock.lock()
        defer { lock.unlock() }
        if let rec = surfaces[canvasId] {
            rec.context.clear(CGRect(x: 0, y: 0, width: rec.width, height: rec.height))
        }
    }

    public func snapshotPng(canvasId: String) throws -> [String: Any] {
        lock.lock()
        defer { lock.unlock() }
        guard let rec = surfaces[canvasId], let img = rec.context.makeImage() else {
            throw LakeportPluginError(code: .unavailable, message: "unknown canvasId or image failed")
        }
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data as CFMutableData, "public.png" as CFString, 1, nil) else {
            throw LakeportPluginError(code: .runtimeError, message: "CGImageDestination PNG failed")
        }
        CGImageDestinationAddImage(dest, img, nil)
        guard CGImageDestinationFinalize(dest) else {
            throw LakeportPluginError(code: .runtimeError, message: "PNG finalize failed")
        }
        return [
            "mime": "image/png",
            "width": rec.width,
            "height": rec.height,
            "dataBase64": (data as Data).base64EncodedString()
        ]
    }

    public func invoke(method: String, payload: String,
                       completion: @escaping (Result<String, LakeportPluginError>) -> Void) {
        do {
            switch method {
            case "canvas.capabilities.v1":
                completion(.success(MediaDevicePlugin.json([
                    "available": true,
                    "backend": "CoreGraphics",
                    "snapshotPng": true,
                    "maxDimension": 4096
                ])))
            case "canvas.draw.v1":
                let p = try MediaDevicePlugin.args(payload)
                let cid = p["canvasId"] as? String ?? ""
                let w = (p["width"] as? NSNumber)?.intValue ?? 0
                let h = (p["height"] as? NSNumber)?.intValue ?? 0
                let ops = p["ops"] as? [[String: Any]] ?? []
                try draw(canvasId: cid, width: w, height: h, ops: ops)
                completion(.success("1"))
            case "canvas.clear.v1":
                let p = try MediaDevicePlugin.args(payload)
                clear(canvasId: p["canvasId"] as? String ?? "")
                completion(.success("1"))
            case "canvas.snapshot.v1":
                let p = try MediaDevicePlugin.args(payload)
                let res = try snapshotPng(canvasId: p["canvasId"] as? String ?? "")
                completion(.success(MediaDevicePlugin.json(res)))
            default:
                completion(.failure(LakeportPluginError(code: .notImplemented, message: "unknown canvas method \(method)")))
            }
        } catch let e as LakeportPluginError {
            completion(.failure(e))
        } catch {
            completion(.failure(LakeportPluginError(code: .runtimeError, message: String(describing: error))))
        }
    }

    fileprivate func image(for canvasId: String) -> CGImage? {
        lock.lock()
        defer { lock.unlock() }
        return surfaces[canvasId]?.context.makeImage()
    }
}

#if canImport(UIKit)
public final class MediaCanvasView: UIView {
    private var canvasId: String = ""
    public init(propsJson: String) {
        super.init(frame: .zero)
        isOpaque = false
        update(propsJson)
    }
    required init?(coder: NSCoder) { fatalError("Use canvas view factory") }
    public func update(_ propsJson: String) {
        if let p = try? MediaDevicePlugin.args(propsJson), let cid = p["canvasId"] as? String {
            canvasId = cid
            if let ops = p["ops"] as? [[String: Any]], !ops.isEmpty {
                let w = (p["width"] as? NSNumber)?.intValue ?? max(1, Int(bounds.width))
                let h = (p["height"] as? NSNumber)?.intValue ?? max(1, Int(bounds.height))
                try? MediaCanvasHub.shared.draw(canvasId: cid, width: w, height: h, ops: ops)
            }
        }
        setNeedsDisplay()
    }
    public override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext(), let img = MediaCanvasHub.shared.image(for: canvasId) else { return }
        ctx.saveGState()
        ctx.translateBy(x: 0, y: bounds.height)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(img, in: bounds)
        ctx.restoreGState()
    }
    public static func register() {
        LakeportPluginRegistry.shared.registerView(
            type: "dev.lakeport.media.canvas",
            create: { MediaCanvasView(propsJson: $0) },
            update: { ($0 as? MediaCanvasView)?.update($1) },
            dispose: { _ in }
        )
    }
}
#else
public final class MediaCanvasView: NSView {
    private var canvasId: String = ""
    public init(propsJson: String) {
        super.init(frame: .zero)
        update(propsJson)
    }
    required init?(coder: NSCoder) { fatalError("Use canvas view factory") }
    public func update(_ propsJson: String) {
        if let p = try? MediaDevicePlugin.args(propsJson), let cid = p["canvasId"] as? String {
            canvasId = cid
            if let ops = p["ops"] as? [[String: Any]], !ops.isEmpty {
                let w = (p["width"] as? NSNumber)?.intValue ?? max(1, Int(bounds.width))
                let h = (p["height"] as? NSNumber)?.intValue ?? max(1, Int(bounds.height))
                try? MediaCanvasHub.shared.draw(canvasId: cid, width: w, height: h, ops: ops)
            }
        }
        needsDisplay = true
    }
    public override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext, let img = MediaCanvasHub.shared.image(for: canvasId) else { return }
        ctx.draw(img, in: bounds)
    }
    public static func register() {
        LakeportPluginRegistry.shared.registerView(
            type: "dev.lakeport.media.canvas",
            create: { MediaCanvasView(propsJson: $0) },
            update: { ($0 as? MediaCanvasView)?.update($1) },
            dispose: { _ in }
        )
    }
}
#endif

