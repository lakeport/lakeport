import CLakeportLP2
import Foundation

@MainActor private final class PangoBackend: NativeTextBackend {
    private let address: UInt
    private let callbacks: LpNativeHostCallbacks
    var fail = false, invalid = false
    var calls = 0
    init(fonts: String) throws {
        var callbacks = LpNativeHostCallbacks()
        guard let context = fonts.withCString({ lpai_session_text_provider($0, &callbacks) }) else { throw NativeTextFailure(LP_NATIVE_MEASUREMENT_FAILED,"Pango provider failed") }
        address = UInt(bitPattern: context); self.callbacks = callbacks
    }
    deinit { lpai_session_text_release(OpaquePointer(bitPattern: address)) }
    func fontMetrics(_ request: UnsafePointer<LpNativeFontRequest>) throws -> LpNativeFontMetrics {
        calls += 1
        if fail { throw NativeTextFailure(LP_NATIVE_RESOURCE_FAILURE,"injected platform metrics refusal") }
        if invalid { return LpNativeFontMetrics(ascent_css_px: -1, descent_css_px: 1, normal_line_height_css_px: 0) }
        var output = LpNativeFontMetrics(), error = LpNativeError()
        let status = callbacks.font_metrics(callbacks.context,request,&output,&error)
        guard status == LP_NATIVE_READY else { throw NativeTextFailure(status,"actual Pango metrics refused") }
        return output
    }
    func measureText(_ request: UnsafePointer<LpNativeTextRequest>) throws -> LpNativeShapedText {
        calls += 1; var output = LpNativeShapedText(), error = LpNativeError()
        let status = callbacks.measure_text(callbacks.context,request,&output,&error)
        guard status == LP_NATIVE_READY else { throw NativeTextFailure(status,"actual Pango shaping refused") }
        return output
    }
}
@MainActor private final class TextPresentation: NativePreparedPresentation {
    weak var host: TextPresenter?
    var frame: NativeFrame?
    let events: NativeEventSink
    init(_ host: TextPresenter, _ frame: NativeFrame, _ events: NativeEventSink) { self.host = host; self.frame = frame; self.events = events }
    func commit() { host?.active = self }
    func discard() { if host?.active === self { host?.active = nil }; frame = nil }
}
@MainActor private final class TextPresenter: NativePresentationHost {
    var active: TextPresentation?
    func prepare(frame: NativeFrame, events: NativeEventSink) throws -> any NativePreparedPresentation { TextPresentation(self,frame,events) }
}
@main @MainActor struct NativeTextProviderMain {
    private static func button(_ node: NativeFrameNode?) -> UInt32? {
        guard let node else { return nil }; if node.kind == 2 && node.subscribes(to: 0) { return UInt32(node.id) }
        for child in node.children { if let found = button(child) { return found } }; return nil
    }
    static func main() throws {
        precondition(CommandLine.arguments.count == 6)
        let white = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[3]))
        let blue = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[4]))
        var backend: PangoBackend? = try PangoBackend(fonts: CommandLine.arguments[5])
        weak var retainedBackend = backend
        var provider: NativeTextProvider? = try NativeTextProvider(backend: backend!)
        weak var retainedProvider = provider
        var callbacks = provider!.callbacks
        let presenter = TextPresenter()
        let session = try NativeRuntimeSession(callbacks: callbacks, viewport: .init(width: 800,height: 600), stylesheet: white,
                                              presenter: presenter, motion: .atRest, sampleTime: { 0 })
        provider = nil; backend = nil
        precondition(retainedBackend != nil && retainedProvider != nil)
        try session.start(); precondition(session.frame!.texts.contains("0"))
        precondition(presenter.active!.events.element(button(session.frame!.root)!, .click))
        precondition(session.frame!.texts.contains("1"))
        var lease = session.frame
        let beforeForeign = retainedBackend!.calls
        precondition(lpai_text_provider_foreign_probe(&callbacks) == 1)
        precondition(retainedBackend!.calls == beforeForeign)
        // Complete the foreign reader's main-queue release before teardown.
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
        retainedBackend!.fail = true
        do { try session.replaceStylesheet(blue); preconditionFailure("platform resource refusal adopted") } catch {}
        precondition(session.frame === lease && session.frame!.texts.contains("1"))
        retainedBackend!.fail = false; retainedBackend!.invalid = true
        do { try session.replaceStylesheet(blue); preconditionFailure("invalid native metrics adopted") } catch {}
        precondition(session.frame === lease)
        retainedBackend!.invalid = false
        precondition(presenter.active!.events.element(button(session.frame!.root)!, .click)); precondition(session.frame!.texts.contains("2"))
        try session.replaceStylesheet(blue); try session.close()
        precondition(retainedBackend != nil && retainedProvider != nil && lease!.texts.contains("1"))
        lease = nil
        precondition(retainedBackend == nil && retainedProvider == nil)
        print("PASS owning Swift text provider with real C/Pango/Lean: main-owner callbacks, foreign refusal without output mutation, retained backend through old-frame lease, staged resource/metric failure keeps frame, continued interaction and CSS, final context release; CoreText/Apple execution unrun")
    }
}
