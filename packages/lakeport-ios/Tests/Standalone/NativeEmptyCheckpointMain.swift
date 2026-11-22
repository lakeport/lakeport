import CLakeportLP2
import Foundation

@MainActor private final class EmptyPresentation: NativePreparedPresentation {
    weak var host: EmptyPresenter?
    let events: NativeEventSink
    init(_ host: EmptyPresenter, _ events: NativeEventSink) { self.host = host; self.events = events }
    func commit() { host?.events = events }
    func discard() {}
}
@MainActor private final class EmptyPresenter: NativePresentationHost {
    var events: NativeEventSink?
    func prepare(frame: NativeFrame, events: NativeEventSink) throws -> any NativePreparedPresentation { EmptyPresentation(self, events) }
}
@main @MainActor struct NativeEmptyCheckpointMain {
    private static func button(_ node: NativeFrameNode?) -> UInt32? {
        guard let node else { return nil }; if node.kind == 2 && node.subscribes(to: 0) { return UInt32(node.id) }
        for child in node.children { if let id = button(child) { return id } }; return nil
    }
    static func main() throws {
        precondition(CommandLine.arguments.count == 6)
        let valid = URL(fileURLWithPath: CommandLine.arguments[1]), bad = URL(fileURLWithPath: CommandLine.arguments[2])
        let client = try NativeRuntimeClient(); try client.initialize()
        let bytes = try client.checkpoint(); precondition(bytes.isEmpty)
        let other = try NativeRuntimeClient(moduleURL: valid); try other.initialize(); try other.restore(bytes, reload: 2)
        let restored = try other.checkpoint(); precondition(restored.isEmpty)
        let incompatible = try NativeRuntimeClient(moduleURL: bad); try incompatible.initialize()
        do { try incompatible.restore(bytes, reload: 2); preconditionFailure("incompatible empty encoding admitted") } catch {}
        try client.close(); try other.close(); try incompatible.close()
        let styles = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[3]))
        var callbacks = LpNativeHostCallbacks()
        guard let provider = CommandLine.arguments[5].withCString({ lpai_session_text_provider($0, &callbacks) }) else { fatalError("Pango provider") }
        defer { lpai_session_text_release(provider) }
        let presenter = EmptyPresenter()
        let session = try NativeRuntimeSession(callbacks: callbacks, viewport: .init(width: 800, height: 600), stylesheet: styles,
                                              presenter: presenter, motion: .atRest, sampleTime: { 0 })
        try session.start(); precondition(session.frame!.texts.contains("Empty checkpoint v1"))
        let retired = presenter.events!, oldButton = button(session.frame!.root)!
        try session.replace(moduleURL: valid, stylesheet: styles)
        precondition(session.epoch.reload == 2 && session.frame!.texts.contains("Empty checkpoint v2"))
        precondition(!retired.element(oldButton, .click))
        do { try session.replace(moduleURL: bad, stylesheet: styles); preconditionFailure("incompatible session admitted") } catch {}
        precondition(session.epoch.reload == 2 && presenter.events!.element(button(session.frame!.root)!, .click))
        precondition(session.frame!.texts.contains("Empty checkpoint v2")); try session.close()
        print("PASS actual Swift/C/Pango/Lean Unit: zero-byte save/restore, changed native view without relaunch, incompatible retains old interactive session, retired events refused; Apple execution unrun")
    }
}
