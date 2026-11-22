import CLakeportLP2
import Foundation

@MainActor
private final class Presentation: NativePreparedPresentation {
    weak var host: Presenter?
    var frame: NativeFrame?
    let events: NativeEventSink
    private var discarded = false
    init(host: Presenter, frame: NativeFrame, events: NativeEventSink) { self.host = host; self.frame = frame; self.events = events }
    func commit() { precondition(!discarded); host?.active = self; host?.committed += 1 }
    func discard() {
        if discarded { return }; discarded = true
        if host?.active === self { host?.active = nil }
        frame = nil; host?.discarded += 1
        let callback = host?.onDiscard; host?.onDiscard = nil; callback?()
    }
}
@MainActor
private final class Presenter: NativePresentationHost {
    var active: Presentation?
    var latest: Presentation?
    var created = 0, committed = 0, discarded = 0
    var fail = false
    var onPrepare: (() -> Void)?
    var onDiscard: (() -> Void)?
    func prepare(frame: NativeFrame, events: NativeEventSink) throws -> any NativePreparedPresentation {
        let view = Presentation(host: self, frame: frame, events: events); created += 1; latest = view
        let callback = onPrepare; onPrepare = nil; callback?()
        if fail { fail = false; view.discard(); throw NativeRuntimeClient.Failure("injected private presentation failure") }
        return view
    }
}
@MainActor
private final class Reentry {
    var body: () -> Void
    init(_ body: @escaping () -> Void) { self.body = body }
}
private func nativeReentry(_ context: UnsafeMutableRawPointer?) {
    guard let context else { return }
    // The synchronous C hook runs on the model's checked owner thread. Carry
    // only the address across the actor assertion, never a task-local pointer.
    let address = UInt(bitPattern: context)
    MainActor.assumeIsolated { Unmanaged<Reentry>.fromOpaque(UnsafeMutableRawPointer(bitPattern: address)!).takeUnretainedValue().body() }
}

@main
@MainActor
struct NativeRuntimeSessionMain {
    private static func find(_ node: NativeFrameNode?, _ predicate: (NativeFrameNode) -> Bool) -> NativeFrameNode? {
        guard let node else { return nil }; if predicate(node) { return node }
        for child in node.children { if let found = find(child, predicate) { return found } }; return nil
    }
    private static func mainNode(_ frame: NativeFrame) -> NativeFrameNode { find(frame.root) { $0.id >= 0 }! }
    private static func button(_ frame: NativeFrame) -> UInt32 { UInt32(find(frame.root) { $0.kind == 2 && $0.subscribes(to: 0) }!.id) }
    private static func count(_ session: NativeRuntimeSession, _ expected: Int) { precondition(session.frame!.texts.contains(String(expected))) }
    private static func click(_ session: NativeRuntimeSession, _ presenter: Presenter, _ expected: Int) {
        precondition(presenter.active!.events.element(button(session.frame!), .click)); count(session, expected)
    }
    static func main() throws {
        precondition(CommandLine.arguments.count == 6)
        let valid = URL(fileURLWithPath: CommandLine.arguments[1]), incompatible = URL(fileURLWithPath: CommandLine.arguments[2])
        let white = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[3]))
        let blue = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[4]))
        var callbacks = LpNativeHostCallbacks()
        guard let provider = CommandLine.arguments[5].withCString({ lpai_session_text_provider($0, &callbacks) }) else { fatalError("real Pango provider failed") }
        defer { lpai_session_text_release(provider) }
        let presenter = Presenter()
        let session = try NativeRuntimeSession(callbacks: callbacks, viewport: .init(width: 1280, height: 800),
                                               stylesheet: white, presenter: presenter, motion: .atRest, sampleTime: { 0 })
        try session.start(); count(session, 0)
        let initialEvents = presenter.active!.events
        click(session, presenter, 1); click(session, presenter, 2)
        precondition(!initialEvents.element(button(session.frame!), .click)); count(session, 2)
        let whiteLease = session.frame!, beforeStyle = presenter.active!.events
        precondition(mainNode(whiteLease).backgroundARGB == 0xffffffff)
        let css = try session.prepareStylesheet(blue)
        precondition(mainNode(session.frame!).backgroundARGB == 0xffffffff)
        precondition(!presenter.latest!.events.element(button(session.frame!), .click))
        try session.commit(css); count(session, 2); precondition(session.epoch.reload == 1)
        precondition(mainNode(session.frame!).backgroundARGB == 0xff123456)
        precondition(!beforeStyle.element(button(session.frame!), .click))
        do { try session.replaceStylesheet(Data("broken".utf8)); preconditionFailure("bad stylesheet admitted") } catch {}
        count(session, 2); precondition(mainNode(session.frame!).backgroundARGB == 0xff123456)
        presenter.fail = true
        do { try session.replace(moduleURL: valid, stylesheet: blue); preconditionFailure("bad presentation admitted") } catch {}
        count(session, 2); click(session, presenter, 3)
        lpai_session_text_fail(provider, true)
        do { try session.replace(moduleURL: valid, stylesheet: blue); preconditionFailure("bad measured frame admitted") } catch {}
        lpai_session_text_fail(provider, false); count(session, 3); click(session, presenter, 4)
        do { try session.replace(moduleURL: incompatible, stylesheet: blue); preconditionFailure("bad migration admitted") } catch {}
        count(session, 4); click(session, presenter, 5)
        let stale = try session.prepareReplacement(moduleURL: valid, stylesheet: blue)
        precondition(!presenter.latest!.events.element(button(session.frame!), .click))
        click(session, presenter, 6)
        do { try session.commit(stale); preconditionFailure("stale candidate admitted") } catch { stale.cancel() }
        count(session, 6); precondition(session.epoch.reload == 1)
        let retiredEvents = presenter.active!.events
        var callbackRefused = false, closeRefused = false, providerRefused = false
        let reentry = Reentry { providerRefused = !retiredEvents.element(button(session.frame!), .click) }
        lpai_session_text_hook(provider, nativeReentry, Unmanaged.passUnretained(reentry).toOpaque())
        presenter.onPrepare = { precondition(!retiredEvents.element(button(session.frame!), .click)) }
        let good = try session.prepareReplacement(moduleURL: valid, stylesheet: blue)
        precondition(providerRefused); count(session, 6)
        presenter.onDiscard = {
            callbackRefused = !retiredEvents.element(button(session.frame!), .click)
            do { try session.close() } catch { closeRefused = true }
        }
        try session.commit(good); precondition(callbackRefused && closeRefused && !session.isClosed)
        count(session, 6); precondition(session.epoch.reload == 2); click(session, presenter, 8)
        precondition(!retiredEvents.element(button(session.frame!), .click)); count(session, 8)
        let staleCSS = try session.prepareStylesheet(white)
        click(session, presenter, 10)
        do { try session.commit(staleCSS); preconditionFailure("stale style admitted") } catch { staleCSS.cancel() }
        precondition(mainNode(session.frame!).backgroundARGB == 0xff123456)
        try session.updateViewport(.init(width: 640, height: 480)); count(session, 10); precondition(session.epoch.reload == 2)
        precondition(session.frame!.root!.width == 640)
        try session.replaceStylesheet(white); count(session, 10); precondition(mainNode(session.frame!).backgroundARGB == 0xffffffff)
        precondition(whiteLease.texts.contains("2") && mainNode(whiteLease).backgroundARGB == 0xffffffff)
        let closedEvents = presenter.active!.events
        try session.close(); try session.close()
        precondition(!closedEvents.element(1, .click)); precondition(presenter.active == nil && presenter.created == presenter.discarded)
        precondition(whiteLease.texts.contains("2"))
        print("PASS actual Swift session/C/Pango/Lean pid=\(ProcessInfo.processInfo.processIdentifier): retained6->new8, CSS and viewport, incompatible/measurement/presentation/stale refusal, old callbacks and cleanup blocked, old frame lease; Apple UI/signing unrun")
    }
}
