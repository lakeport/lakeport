import CLakeportLP2
import Foundation

@MainActor private final class CommandsView: NativePreparedPresentation {
    weak var presenter: CommandsPresenter?
    let events: NativeEventSink
    init(_ presenter: CommandsPresenter, _ events: NativeEventSink) { self.presenter = presenter; self.events = events }
    func commit() { presenter?.events = events }
    func discard() {}
}
@MainActor private final class CommandsPresenter: NativePresentationHost {
    var events: NativeEventSink?
    var getterHook: (@MainActor () -> Void)?
    var hasTransientInteraction: Bool {
        if let hook = getterHook { getterHook = nil; hook() }
        return false
    }
    func prepare(frame: NativeFrame, events: NativeEventSink) throws -> any NativePreparedPresentation { CommandsView(self, events) }
}
@MainActor private final class CommandsHost: NativeCommandHost {
    var images: [Data] = [], ports: [NativeCommandPort] = [], cancelled: [UInt64] = []
    var reentry: (() -> Void)?
    func admits(_ bytes: Data) -> Bool { !bytes.isEmpty }
    func execute(_ bytes: Data, responses: NativeCommandPort) {
        images.append(bytes); ports.append(responses)
        reentry?()
    }
    func cancel(_ responses: NativeCommandPort) { cancelled.append(responses.id); precondition(isRetired(responses.send(Data()))) }
}
private func isAccepted(_ value: NativeResponseAdmission) -> Bool { if case .accepted = value { return true }; return false }
private func isRetired(_ value: NativeResponseAdmission) -> Bool { if case .retired = value { return true }; return false }

@main @MainActor struct NativeRuntimeCommandsMain {
    private static func findButton(_ node: NativeFrameNode?) -> UInt32? {
        guard let node else { return nil }; if node.kind == 2 && node.subscribes(to: 0) { return UInt32(node.id) }
        for child in node.children { if let id = findButton(child) { return id } }; return nil
    }
    private static func wait(_ session: NativeRuntimeSession, count: String) {
        // Run the host main loop, keeping the C semantic owner on this thread.
        // This exercises actual deferred MainActor response delivery.
        for _ in 0..<100 {
            if session.frame!.texts.contains(count) { return }
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.005))
        }
        preconditionFailure("response queue did not reach \(count): \(session.lastDiagnostic ?? "no diagnostic")")
    }
    static func main() throws {
        precondition(CommandLine.arguments.count == 6)
        let valid = URL(fileURLWithPath: CommandLine.arguments[1])
        let styles = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[3]))
        var callbacks = LpNativeHostCallbacks()
        guard let provider = CommandLine.arguments[5].withCString({ lpai_session_text_provider($0, &callbacks) }) else { fatalError("Pango provider") }
        defer { lpai_session_text_release(provider) }
        let presenter = CommandsPresenter(), host = CommandsHost()
        let session = try NativeRuntimeSession(callbacks: callbacks, viewport: .init(width: 800, height: 600),
                                              stylesheet: styles, presenter: presenter, commandHost: host, motion: .atRest, sampleTime: { 0 })
        try session.start()
        var refusedEvents = 0, refusedClose = 0
        host.reentry = {
            if !presenter.events!.element(findButton(session.frame!.root)!, .click) { refusedEvents += 1 }
            do { try session.close() } catch { refusedClose += 1 }
        }
        precondition(presenter.events!.element(findButton(session.frame!.root)!, .click))
        precondition(session.frame!.texts.contains("1") && host.images.count == 2 && host.ports.count == 2)
        precondition(refusedEvents == 2 && refusedClose == 2 && !session.isClosed)
        precondition(host.ports[0].id != host.ports[1].id)
        do { try session.replace(moduleURL: valid, stylesheet: styles); preconditionFailure("pending effects admitted") } catch {}
        precondition(session.frame!.texts.contains("1"))
        // Images are real Lean Named.encodeNat(19), Named.encodeNat(23). Echo
        // them to Lean's actual decodeNamed/message decisions, in arrival order.
        presenter.getterHook = { precondition(isAccepted(host.ports[0].send(host.images[0]))) }
        let fromGetter = try session.prepareStylesheet(styles)
        precondition(session.frame!.texts.contains("1")) // getter queued; no Lean reentry
        try session.commit(fromGetter)
        wait(session,count: "119") // busy query/publication must resume the queue
        precondition(isAccepted(host.ports[1].send(host.images[1])))
        wait(session, count: "11923")
        do { try session.replace(moduleURL: valid, stylesheet: styles); preconditionFailure("streaming effects admitted") } catch {}
        precondition(isAccepted(host.ports[0].send(host.images[0])))
        precondition(isAccepted(host.ports[0].finish()))
        precondition(isRetired(host.ports[0].finish(host.images[0])))
        precondition(isAccepted(host.ports[1].finish()))
        wait(session, count: "1192319")
        // The batch drains terminal markers after the message in the same loop.
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
        host.reentry = nil
        try session.replace(moduleURL: valid, stylesheet: styles)
        precondition(session.epoch.reload == 2 && session.frame!.texts.contains("1192319"))
        precondition(isRetired(host.ports[0].send(host.images[0])))
        precondition(presenter.events!.element(findButton(session.frame!.root)!, .click))
        precondition(session.frame!.texts.contains("1192321") && host.images.count == 2)
        try session.close(); precondition(host.cancelled.isEmpty)
        let otherPresenter = CommandsPresenter(), otherHost = CommandsHost()
        let other = try NativeRuntimeSession(callbacks: callbacks, viewport: .init(width: 800, height: 600),
                                            stylesheet: styles, presenter: otherPresenter, commandHost: otherHost, motion: .atRest, sampleTime: { 0 })
        try other.start(); precondition(otherPresenter.events!.element(findButton(other.frame!.root)!, .click))
        precondition(otherPresenter.events!.element(findButton(other.frame!.root)!, .click))
        precondition(other.frame!.texts.contains("2") && otherHost.ports.count == 4 && Set(otherHost.ports.map(\.id)).count == 4)
        try other.close()
        precondition(otherHost.cancelled.count == 4 && Set(otherHost.cancelled) == Set(otherHost.ports.map(\.id)))
        let boundedPresenter = CommandsPresenter(), boundedHost = CommandsHost()
        var limits = NativeRuntimeSession.Limits(); limits.queuedResponses = 1; limits.inputBytes = 16_384
        let bounded = try NativeRuntimeSession(callbacks: callbacks, viewport: .init(width: 800, height: 600),
                                              stylesheet: styles, presenter: boundedPresenter, commandHost: boundedHost,
                                              limits: limits, motion: .atRest, sampleTime: { 0 })
        try bounded.start(); precondition(boundedPresenter.events!.element(findButton(bounded.frame!.root)!, .click))
        // The raw response fits in 16 KiB, but its actual shared-codec
        // request envelope does not. Refusal must not consume the effect port.
        if case .refused = boundedHost.ports[0].finish(Data(repeating: 0, count: 16_360)) {} else { preconditionFailure("encoded input bound ignored") }
        if case .refused = boundedHost.ports[0].send(Data(repeating: 0, count: 16_385)) {} else { preconditionFailure("raw input bound ignored") }
        precondition(isAccepted(boundedHost.ports[0].send(boundedHost.images[0])))
        if case .backpressure = boundedHost.ports[1].finish(boundedHost.images[1]) {} else { preconditionFailure("queue bound ignored") }
        precondition(bounded.frame!.texts.contains("1"))
        wait(bounded, count: "119")
        precondition(isAccepted(boundedHost.ports[1].finish(boundedHost.images[1])))
        precondition(isRetired(boundedHost.ports[1].finish(boundedHost.images[1])))
        wait(bounded, count: "11923")
        precondition(isAccepted(boundedHost.ports[0].finish()))
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
        try bounded.replace(moduleURL: valid, stylesheet: styles)
        precondition(bounded.frame!.texts.contains("11923") && boundedHost.images.count == 2)
        try bounded.close(); precondition(boundedHost.cancelled.isEmpty)
        print("PASS real Swift/C/Pango/Lean command stream: 1->11923->1192319 arrival order, response queued from guarded physical-state getter resumes after CSS publication without Lean reentry, pending/stream HMR refusal, completed stream HMR retains state, duplicate/retired responses refused, release reentry blocked, batches/cancellation/backpressure, encoded input refusal preserves port; Apple execution unrun")
    }
}
