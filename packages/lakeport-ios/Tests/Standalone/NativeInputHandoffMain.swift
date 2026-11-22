import CLakeportLP2
import Foundation

@MainActor private final class InputPresentation: NativePreparedPresentation {
    weak var host: InputPresenter?
    var frame: NativeFrame?
    let events: NativeEventSink
    init(_ host: InputPresenter, _ frame: NativeFrame, _ events: NativeEventSink) { self.host = host; self.frame = frame; self.events = events }
    func commit() { host?.active = self }
    func discard() { if host?.active === self { host?.active = nil }; frame = nil }
}
@MainActor private final class InputPresenter: NativePresentationHost {
    var active: InputPresentation?
    func prepare(frame: NativeFrame, events: NativeEventSink) throws -> any NativePreparedPresentation { InputPresentation(self, frame, events) }
}
@main @MainActor struct NativeInputHandoffMain {
    private static func find(_ node: NativeFrameNode?, _ kind: UInt32) -> NativeFrameNode? {
        guard let node else { return nil }; if node.kind == kind { return node }
        for child in node.children { if let result = find(child, kind) { return result } }; return nil
    }
    private static func refuses(_ operation: () throws -> Void) {
        do { try operation(); preconditionFailure("unsupported input handoff admitted") } catch {}
    }
    static func main() throws {
        precondition(CommandLine.arguments.count == 6)
        let valid = URL(fileURLWithPath: CommandLine.arguments[1])
        let white = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[3]))
        let blue = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[4]))
        var callbacks = LpNativeHostCallbacks()
        guard let provider = CommandLine.arguments[5].withCString({ lpai_session_text_provider($0, &callbacks) }) else { fatalError("Pango provider") }
        defer { lpai_session_text_release(provider) }
        let presenter = InputPresenter()
        let session = try NativeRuntimeSession(callbacks: callbacks, viewport: .init(width: 800, height: 600), stylesheet: white,
                                              presenter: presenter, motion: .atRest, sampleTime: { 0 })
        try session.start()
        precondition(presenter.active!.events.element(UInt32(find(session.frame!.root, 2)!.id), .click))
        precondition(session.frame!.texts.contains("1") && find(session.frame!.root, 3)!.text == "1")
        let staged = try session.prepareStylesheet(blue)
        session.transientInteractionActive = true
        refuses { try session.commit(staged) }; staged.cancel()
        refuses { try session.replaceStylesheet(blue) }
        refuses { try session.replace(moduleURL: valid, stylesheet: blue) }
        precondition(session.epoch.reload == 1 && session.frame!.texts.contains("1"))
        session.transientInteractionActive = false
        let serial = UInt32(find(session.frame!.root, 3)!.id)
        // Lean rejects a completed edit and publishes corrective presentation
        // ops. The consumer must accept that exact noCommit/empty-held shape.
        precondition(presenter.active!.events.input(serial, "draft😀"), session.lastDiagnostic ?? "input event refused")
        precondition(session.frame!.texts.contains("1") && find(session.frame!.root, 3)!.text == "1")
        let beforeComposition = try session.prepareStylesheet(blue)
        precondition(presenter.active!.events.text(serial, .init(.compositionStart, sequence: 1, text: "1")), session.lastDiagnostic ?? "composition start refused")
        precondition(session.hasActiveTextComposition)
        refuses { try session.commit(beforeComposition) }; beforeComposition.cancel()
        refuses { try session.replaceStylesheet(blue) }
        refuses { try session.replace(moduleURL: valid, stylesheet: blue) }
        precondition(presenter.active!.events.text(serial, .init(.compositionUpdate, sequence: 1, text: "draft😀")), session.lastDiagnostic ?? "composition update refused")
        let draftLease = session.frame!
        precondition(draftLease.texts.contains("1") && find(draftLease.root, 3)!.text == "draft😀")
        refuses { try session.replaceStylesheet(blue) }
        refuses { try session.updateViewport(.init(width: 640, height: 480)) }
        refuses { try session.replace(moduleURL: valid, stylesheet: blue) }
        precondition(session.epoch.reload == 1 && find(session.frame!.root, 3)!.text == "draft😀")
        precondition(!presenter.active!.events.text(serial, .init(.compositionEnd, sequence: 2, text: "1")))
        precondition(session.hasActiveTextComposition && find(session.frame!.root, 3)!.text == "draft😀")
        refuses { try session.replace(moduleURL: valid, stylesheet: blue) }
        precondition(presenter.active!.events.text(serial, .init(.compositionEnd, sequence: 1, text: "draft😀")), session.lastDiagnostic ?? "composition end refused")
        precondition(!session.hasActiveTextComposition)
        precondition(find(session.frame!.root, 3)!.text == "1")
        precondition(presenter.active!.events.input(serial, "1", sequence: 1))
        try session.replaceStylesheet(blue)
        let retired = presenter.active!.events
        try session.replace(moduleURL: valid, stylesheet: blue)
        precondition(session.epoch.reload == 2 && session.frame!.texts.contains("1"))
        precondition(!retired.input(serial, "retired"))
        precondition(presenter.active!.events.element(UInt32(find(session.frame!.root, 2)!.id), .click))
        precondition(session.frame!.texts.contains("3"))
        precondition(find(draftLease.root, 3)!.text == "draft😀")
        try session.close(); precondition(find(draftLease.root, 3)!.text == "draft😀")
        print("PASS real Swift/C/Pango/Lean: rejected edits obey Lean correction; active Unicode composition survives CSS/viewport/code refusal, stale composition sequence refused, end obeys Lean correction; composition after staging refuses commit, completed composition permits retained1->new3 replacement, retired input refused, old draft frame survives retirement; Apple UI input/IME execution unrun")
    }
}
