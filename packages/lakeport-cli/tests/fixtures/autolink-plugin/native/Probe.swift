import AppKit
import Foundation

public enum AutolinkProbe {
    public static func register() {
        LakeportPluginRegistry.shared.registerView(
            type: "dev.test.autolink.view",
            create: { _ in NSView(frame: .zero) },
            update: { _, _ in }
        )
        if let marker = ProcessInfo.processInfo.environment["LAKEPORT_PLUGIN_PROBE_PATH"] {
            try! "registered\n".write(toFile: marker, atomically: true, encoding: .utf8)
        }
    }
}
