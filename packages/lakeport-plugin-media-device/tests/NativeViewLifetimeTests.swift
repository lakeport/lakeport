import Foundation
import AppKit
import Darwin
@main struct NativeViewLifetimeTests {
    static func main() throws {
        let registry = LakeportPluginRegistry()
        let file = URL(fileURLWithPath: ProcessInfo.processInfo.environment["TMPDIR"]!).appendingPathComponent("view-owned-file")
        try Data([1,2,3]).write(to: file)
        let resource = try FileHandle(forReadingFrom: file); let fd = resource.fileDescriptor
        var disposed = 0; var oldUpdates = 0; var replacementDisposed = 0
        registry.registerView(type: "resource", create: { _ in NSView() }, update: { _, _ in oldUpdates += 1 }, dispose: { _ in
            disposed += 1; try! resource.close()
        })
        let mounted = registry.createViewMount(type: "resource", propsJson: "{}")!
        let firstId = mounted.registrationId
        registry.registerView(type: "resource", create: { _ in NSView() }, update: { _, _ in }, dispose: { _ in replacementDisposed += 1 })
        precondition(registry.viewRegistrationId(type: "resource") != firstId)
        mounted.update(propsJson: "{\"x\":1}"); precondition(oldUpdates == 1)
        mounted.dispose(); mounted.dispose()
        precondition(disposed == 1 && fcntl(fd, F_GETFD) == -1)
        mounted.update(propsJson: "{}"); precondition(oldUpdates == 1)
        var replacement: LakeportNativeViewMount? = registry.createViewMount(type: "resource", propsJson: "{}")
        precondition(replacement != nil); replacement = nil; precondition(replacementDisposed == 1)
        // Source compatibility includes the former trailing-update closure form.
        registry.registerView(type: "legacy", create: { _ in NSView() }) { _, _ in }
        let legacy = registry.createViewMount(type: "legacy", propsJson: "{}")!; legacy.dispose(); legacy.dispose()
        try FileManager.default.removeItem(at: file)
        print("Native NSView mount lifetime: captured factory/update, real file descriptor closed once, post-disposal update suppressed, deinit cleanup and legacy registration passed")
    }
}
