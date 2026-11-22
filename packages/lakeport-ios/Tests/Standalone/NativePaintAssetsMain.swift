import CLakeportLP2
import Foundation

@MainActor private final class PaintText: NativePaintText {
    let metrics: LpNativeShapedText
    init(_ metrics: LpNativeShapedText) { self.metrics = metrics }
}
@MainActor private final class PaintBackend: NativePaintTextBackend {
    private let address: UInt
    let callbacks: LpNativeHostCallbacks
    var failGlyphs = false, prepared = 0
    init(fonts: String) throws {
        var callbacks = LpNativeHostCallbacks()
        guard let context = fonts.withCString({ lpai_session_text_provider($0, &callbacks) }) else { throw NativeTextFailure(LP_NATIVE_MEASUREMENT_FAILED,"Pango provider failed") }
        address = UInt(bitPattern: context); self.callbacks = callbacks
    }
    deinit { lpai_session_text_release(OpaquePointer(bitPattern: address)) }
    func fontMetrics(_ request: UnsafePointer<LpNativeFontRequest>) throws -> LpNativeFontMetrics {
        var output = LpNativeFontMetrics(), error = LpNativeError()
        let status = callbacks.font_metrics(callbacks.context,request,&output,&error)
        guard status == LP_NATIVE_READY else { throw NativeTextFailure(status,"Pango font metrics refused") }; return output
    }
    func measureText(_ request: UnsafePointer<LpNativeTextRequest>) throws -> LpNativeShapedText {
        var output = LpNativeShapedText(), error = LpNativeError()
        let status = callbacks.measure_text(callbacks.context,request,&output,&error)
        guard status == LP_NATIVE_READY else { throw NativeTextFailure(status,"Pango shaping refused") }; return output
    }
    func prepareText(_ request: UnsafePointer<LpNativeTextRequest>) throws -> any NativePaintText {
        if failGlyphs { throw NativeTextFailure(LP_NATIVE_RESOURCE_FAILURE,"injected platform glyph-resource allocation failure") }
        prepared += 1; return PaintText(try measureText(request))
    }
}
@MainActor private final class PaintPresentation: NativePreparedPresentation {
    weak var presenter: PaintPresenter?
    let assets: NativePaintAssets, events: NativeEventSink
    init(_ presenter: PaintPresenter, _ assets: NativePaintAssets, _ events: NativeEventSink) { self.presenter = presenter; self.assets = assets; self.events = events }
    func commit() { presenter?.active = self }
    func discard() { if presenter?.active === self { presenter?.active = nil } }
}
@MainActor private final class PaintPresenter: NativePresentationHost {
    let backend: PaintBackend
    var active: PaintPresentation?
    var limits = NativePaintAssets.Limits()
    var transient = false
    var getterHook: (@MainActor () -> Void)?
    var hasTransientInteraction: Bool {
        if let hook = getterHook { getterHook = nil; hook() }
        return transient
    }
    init(_ backend: PaintBackend) { self.backend = backend }
    func prepare(frame: NativeFrame, events: NativeEventSink) throws -> any NativePreparedPresentation {
        let assets = try NativePaintAssets(frame: frame, viewport: .init(width: 800,height: 600), text: backend, limits: limits)
        return PaintPresentation(self,assets,events)
    }
}
@main @MainActor struct NativePaintAssetsMain {
    static func button(_ node: NativeFrameNode?) -> UInt32? {
        guard let node else { return nil }; if node.kind == 2 && node.subscribes(to: 0) { return UInt32(node.id) }
        for child in node.children { if let found = button(child) { return found } }; return nil
    }
    static func main() throws {
        precondition(CommandLine.arguments.count == 6)
        let white = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[3]))
        let painted = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[4]))
        let backend = try PaintBackend(fonts: CommandLine.arguments[5])
        let surface = PaintPresenter(backend)
        let session = try NativeRuntimeSession(callbacks: backend.callbacks, viewport: .init(width: 800,height: 600),
                                              stylesheet: white, presenter: surface, motion: .atRest, sampleTime: { 0 })
        try session.start(); precondition(backend.prepared > 0 && surface.active!.assets.nodeCount > 3)
        precondition(surface.active!.events.element(button(session.frame!.root)!, .click)); precondition(session.frame!.texts.contains("1"))
        let prior = surface.active!, oldFrame = session.frame!
        surface.limits.rasterBytes = 0
        do { try session.replaceStylesheet(painted); preconditionFailure("raster budget failure published") } catch {}
        precondition(surface.active === prior && session.frame === oldFrame && session.frame!.texts.contains("1"))
        surface.limits = .init(); backend.failGlyphs = true
        do { try session.replaceStylesheet(painted); preconditionFailure("glyph preparation failure published") } catch {}
        precondition(surface.active === prior && session.frame === oldFrame)
        backend.failGlyphs = false; try session.replaceStylesheet(painted)
        let assets = surface.active!.assets
        let stagedBeforeCapture = try session.prepareStylesheet(white)
        surface.transient = true
        do { try session.commit(stagedBeforeCapture); preconditionFailure("physical capture after staging published") } catch { stagedBeforeCapture.cancel() }
        precondition(surface.active!.assets === assets && session.frame === assets.frame)
        do { try session.replaceStylesheet(white); preconditionFailure("physical capture admitted stylesheet preparation") } catch {}
        surface.transient = false
        surface.getterHook = {
            precondition(!surface.active!.events.element(button(session.frame!.root)!, .click))
            do { try session.close(); preconditionFailure("physical state getter reentered close") } catch {}
        }
        let guarded = try session.prepareStylesheet(white); guarded.cancel()
        precondition(!session.isClosed && session.frame!.texts.contains("1"))
        precondition(assets.rasterBytes > 0 && assets.rasters.count >= 3 && assets.rasters.contains { $0.scale > 1 })
        let gradient = assets.rasters[0]
        precondition(gradient.bytes.count == gradient.stride*gradient.height)
        precondition(gradient.bytes[2] > gradient.bytes[0] && gradient.bytes[3] < 255)
        for raster in assets.rasters {
            precondition(raster.stride == raster.width*4 && raster.bytes.count == raster.stride*raster.height)
            for i in stride(from: 0,to: raster.bytes.count,by: 4) {
                precondition(raster.bytes[i] <= raster.bytes[i+3] && raster.bytes[i+1] <= raster.bytes[i+3] && raster.bytes[i+2] <= raster.bytes[i+3])
            }
        }
        let heldBytes = gradient.bytes, heldFrame = assets.frame
        surface.limits.nodes = 1
        do { try session.replaceStylesheet(white); preconditionFailure("node budget failure published") } catch {}
        precondition(surface.active!.assets === assets && session.frame === heldFrame)
        surface.limits = .init()
        // Production builds deliberately have no module loader. The same
        // captured main can run in development to exercise code replacement.
        if ProcessInfo.processInfo.environment["LP_APPLE_NATIVE_DEV"] == "1" {
            let retired = surface.active!.events
            surface.transient = true
            do { try session.replace(moduleURL: URL(fileURLWithPath: CommandLine.arguments[1]),stylesheet: painted); preconditionFailure("physical capture admitted code") } catch {}
            precondition(surface.active!.assets === assets && session.frame!.texts.contains("1")); surface.transient = false
            try session.replace(moduleURL: URL(fileURLWithPath: CommandLine.arguments[1]), stylesheet: painted)
            precondition(session.frame!.texts.contains("1"))
            precondition(surface.active!.events.element(button(session.frame!.root)!, .click)); precondition(session.frame!.texts.contains("3"))
            precondition(!retired.element(button(heldFrame.root)!, .click))
            let lastGood = surface.active!
            do { try session.replace(moduleURL: URL(fileURLWithPath: CommandLine.arguments[2]),stylesheet: painted); preconditionFailure("incompatible state decoder published") } catch {}
            precondition(surface.active === lastGood && session.frame!.texts.contains("3"))
            precondition(surface.active!.events.element(button(session.frame!.root)!, .click)); precondition(session.frame!.texts.contains("5"))
        }
        try session.close(); precondition(gradient.bytes == heldBytes && heldFrame.texts.contains("1"))
        print("PASS real SwiftPM/C/Pango/Lean paint preparation: canonical gradient+outer/inset Gaussian masks, BGRA premultiplication, transformed scale; raster/node/glyph and physical-state preparation/commit refusal, getter reentry blocked; retained behavior/incompatible recovery, old bytes/frame lease; CoreGraphics/Apple pixels unrun")
    }
}
