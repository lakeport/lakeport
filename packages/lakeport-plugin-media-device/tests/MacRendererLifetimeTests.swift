import Foundation
import AppKit
import Darwin

/// Only supplies a session container; dispatch is forbidden. Mirror edits below
/// are explicit fixtures. This tests real AppKit renderer resources, not LP2.
private final class NoDispatchTransport: Lp2Transport {
    let glueAbi: UInt32 = 4, wireSchema: UInt32 = 2, ptrBytes: UInt32 = 8
    let inCap: UInt32 = 65536, publicCap: UInt32 = 262144, heldCap: UInt32 = 262144, minPublicCap: UInt32 = 52
    func lifecycle() -> UInt32 { 1 }
    func token() -> UInt32 { 0 }
    func initialize() -> Lp2InitResult { fatalError("No LP2 initialize permitted in renderer fixture") }
    func dispose() -> Lp2InitResult { .init(status: 0, lifecycle: 2, ok: true, statusName: "fixture", lifecycleName: "fixture") }
    func dispatch(request: [UInt8], publicCap: UInt32, heldCap: UInt32) -> Lp2DispatchResult { fatalError("No LP2 dispatch permitted in renderer fixture") }
}

private final class ResourceView: NSView {
    let handle: FileHandle
    init(_ handle: FileHandle) { self.handle = handle; super.init(frame: .zero) }
    required init?(coder: NSCoder) { fatalError("Test resource") }
}

@main struct MacRendererLifetimeTests {
    static func main() throws {
        _ = NSApplication.shared
        let directory = URL(fileURLWithPath: ProcessInfo.processInfo.environment["TMPDIR"]!)
        let file = directory.appendingPathComponent("mac-renderer-view-resource")
        try Data([1,2,3]).write(to: file)
        let registry = LakeportPluginRegistry.shared
        var descriptors: [Int32] = [], closed = 0, replacementClosed = 0
        func install(_ replacement: Bool) {
            registry.registerView(type: "lifetime", create: { _ in
                let handle = try! FileHandle(forReadingFrom: file)
                descriptors.append(handle.fileDescriptor)
                return ResourceView(handle)
            }, update: { _, _ in }, dispose: { view in
                if replacement { replacementClosed += 1 } else { closed += 1 }
                try! (view as! ResourceView).handle.close()
            })
        }
        install(false)
        let transport = MacEffectsTransport(base: NoDispatchTransport())
        let session = LakeportSession(client: transport, hostEpoch: .init(42,1,1), storage: ClosureStorageHook { _ in true })
        try session.mirror.apply(Wire2.Op(type: "createGroup", id: 1))
        try session.mirror.apply(Wire2.Op(type: "place", id: 1, parent: nil, index: 0))
        session.styleTable[1] = .init(nodeId: 1, tagKind: TagKind.DIV, flags: 0, className: "media",
            attrs: [("lp-native-view", "lifetime"), ("lp-native-props", "{}")])
        let renderer = LakeportMacView(frame: NSRect(x:0,y:0,width:200,height:200), session: session,
            effectsTransport: transport, effectsExecutor: MacEffectsExecutor(appName: "media-view-lifetime", baseDirectoryURL: directory),
            stylesheet: LpCssStylesheet.compileCss(".media { width:100px; height:100px; } .hidden { visibility:hidden; }"))
        func sync() { renderer.committed(session, .init(ops: [], removed: [], patch: nil, remount: false)) }
        sync(); precondition(descriptors.count == 1 && renderer.mountedNativeView(for: 1) != nil)
        let other = NSView(); other.addSubview(renderer.mountedNativeView(for: 1)!)
        renderer.relayoutAndSync(); precondition(closed == 0 && descriptors.count == 1)
        session.styleTable[1] = .init(nodeId: 1, tagKind: TagKind.DIV, flags: 0, className: "media hidden",
            attrs: [("lp-native-view", "lifetime")])
        sync(); precondition(closed == 0 && renderer.mountedNativeView(for: 1)?.isHidden == true)
        install(true); renderer.relayoutAndSync(); precondition(closed == 1 && descriptors.count == 2)
        try session.mirror.apply(Wire2.Op(type: "remove", id: 1)); sync()
        precondition(replacementClosed == 1 && renderer.mountedNativeView(for: 1) == nil)
        try session.mirror.apply(Wire2.Op(type: "createGroup", id: 1))
        try session.mirror.apply(Wire2.Op(type: "place", id: 1, parent: nil, index: 0))
        sync(); precondition(descriptors.count == 3)
        _ = session.dispose("fixture-end"); renderer.tearDown(); renderer.relayoutAndSync()
        precondition(replacementClosed == 2 && descriptors.count == 3 && renderer.mountedNativeView(for: 1) == nil)
        for fd in descriptors { precondition(fcntl(fd,F_GETFD) == -1) }

        func fixture(_ type: String) throws -> LakeportMacView {
            let transport = MacEffectsTransport(base: NoDispatchTransport())
            let session = LakeportSession(client: transport, hostEpoch: .init(43,1,1), storage: ClosureStorageHook { _ in true })
            try session.mirror.apply(Wire2.Op(type: "createGroup", id: 1))
            try session.mirror.apply(Wire2.Op(type: "place", id: 1, parent: nil, index: 0))
            session.styleTable[1] = .init(nodeId: 1, tagKind: TagKind.DIV, flags: 0, attrs: [("lp-native-view",type)])
            return LakeportMacView(frame: NSRect(x:0,y:0,width:200,height:200), session: session,
                effectsTransport: transport, effectsExecutor: MacEffectsExecutor(appName: "media-view-reentrant", baseDirectoryURL: directory), stylesheet: LpCssStylesheet.compileCss(""))
        }
        weak var disposingRenderer: LakeportMacView?
        var reentrantClosed = 0
        registry.registerView(type: "during-dispose", create: { _ in ResourceView(try! FileHandle(forReadingFrom: file)) }, update: { _,_ in }, dispose: { view in
            reentrantClosed += 1; try! (view as! ResourceView).handle.close(); disposingRenderer?.tearDown()
        })
        let disposing = try fixture("during-dispose"); disposingRenderer = disposing
        disposing.committed(disposing.session, .init(ops: [], removed: [], patch: nil, remount: false))
        registry.registerView(type: "during-dispose", create: { _ in fatalError("Created after reentrant disposal teardown") }, update: { _,_ in })
        disposing.relayoutAndSync(); disposing.relayoutAndSync()
        precondition(reentrantClosed == 1 && disposing.mountedNativeView(for: 1) == nil)
        weak var creatingRenderer: LakeportMacView?
        var creationClosed = 0
        let creationHandle = try FileHandle(forReadingFrom: file); let creationFD = creationHandle.fileDescriptor
        registry.registerView(type: "during-create", create: { _ in
            creatingRenderer?.tearDown(); return ResourceView(creationHandle)
        }, update: { _,_ in }, dispose: { view in creationClosed += 1; try! (view as! ResourceView).handle.close() })
        let creating = try fixture("during-create"); creatingRenderer = creating
        creating.committed(creating.session, .init(ops: [], removed: [], patch: nil, remount: false))
        creating.relayoutAndSync()
        precondition(creationClosed == 1 && fcntl(creationFD,F_GETFD) == -1 && creating.mountedNativeView(for: 1) == nil)
        try FileManager.default.removeItem(at: file)
        print("Real AppKit renderer lifetime PASS: layout reparent/visibility retain instance, factory replacement/removal/session disposal close FileHandle once, reentrant dispose/create teardown cannot remount or leak returned resource. Explicit mirror fixture, no LP2/Lean runtime claim.")
    }
}
