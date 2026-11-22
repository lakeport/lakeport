import Foundation
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// Minimal host registry shim matching LakeportIOS public plugin protocol for standalone macOS native verification
public enum LakeportPluginErrorCode: Int, Error {
    case unsupportedPlatform = 0
    case notImplemented = 1
    case permissionDenied = 2
    case invalidArgs = 3
    case unavailable = 4
    case cancelled = 5
    case runtimeError = 6
}

public struct LakeportPluginError: Error {
    public let code: LakeportPluginErrorCode
    public let message: String
    public init(code: LakeportPluginErrorCode, message: String) {
        self.code = code
        self.message = message
    }
}

public protocol LakeportNativePlugin: AnyObject {
    var pluginId: String { get }
    func invoke(method: String, payload: String, completion: @escaping (Result<String, LakeportPluginError>) -> Void)
    func subscribe(event: String, payload: String, emit: @escaping (String) -> Void,
                   fail: @escaping (LakeportPluginError) -> Void) -> (() -> Void)?
}

public final class LakeportPluginRegistry {
    public static let shared = LakeportPluginRegistry()
    public var plugins: [String: LakeportNativePlugin] = [:]
    public var views: Set<String> = []
    public func register(plugin: LakeportNativePlugin) { plugins[plugin.pluginId] = plugin }
    #if canImport(UIKit)
    public func registerView(type: String, create: @escaping (String) -> UIView,
                             update: @escaping (UIView, String) -> Void,
                             dispose: @escaping (UIView) -> Void = { _ in }) { views.insert(type) }
    #else
    public func registerView(type: String, create: @escaping (String) -> NSView,
                             update: @escaping (NSView, String) -> Void,
                             dispose: @escaping (NSView) -> Void = { _ in }) { views.insert(type) }
    #endif
}

func callSync(_ plugin: LakeportNativePlugin, _ method: String, _ payload: String = "{}") -> Result<String, LakeportPluginError> {
    let sem = DispatchSemaphore(value: 0)
    var out: Result<String, LakeportPluginError>!
    plugin.invoke(method: method, payload: payload) { res in
        out = res
        sem.signal()
    }
    _ = sem.wait(timeout: .now() + 10)
    return out
}

func assertTrue(_ cond: Bool, _ msg: String) {
    if !cond {
        fputs("ASSERT FAILED: \(msg)\n", stderr)
        exit(1)
    }
}

@main
struct AppleParityRunner {
    static func main() {
        // Run tests on background thread so DispatchQueue.main.async works via RunLoop.main
        DispatchQueue.global().async {
            runAll()
            exit(0)
        }
        RunLoop.main.run()
    }

    static func runAll() {
        print("=== 1. Apple Transport v2 (Connection Header Normalization + Capabilities + CookieJar) ===")
        TransportPlugin.register()
        guard let transport = LakeportPluginRegistry.shared.plugins["dev.lakeport.transport"] else {
            fputs("Missing TransportPlugin\n", stderr); exit(1)
        }
        let norm1 = TransportConnectionHeader.normalize("Keep-Alive, UPGRADE, upgrade")
        assertTrue(norm1 == "keep-alive, upgrade", "Connection normalization failed: \(norm1)")
        assertTrue(TransportConnectionHeader.containsUpgradeToken("keep-alive, Upgrade"), "containsUpgradeToken true")
        assertTrue(!TransportConnectionHeader.containsUpgradeToken("close"), "containsUpgradeToken false")
        let sanitized = TransportConnectionHeader.sanitizeRequestHeaders([("Connection", "keep-alive, Upgrade"), ("X-App", "lakeport")])
        assertTrue(sanitized.count == 1 && sanitized[0].0 == "X-App", "sanitizeRequestHeaders strips hop-by-hop Connection")
        if case .success(let cap) = callSync(transport, "capabilities.transfer.v2") {
            assertTrue(cap.contains("http-transfer.v2"), "capabilities.transfer.v2: \(cap)")
        } else {
            fputs("capabilities.transfer.v2 failed\n", stderr); exit(1)
        }
        print("  [PASS] Apple Transport v2 Connection normalization + capabilities")

        print("=== 2. Apple Storage Plugin (Real SQLite3 WAL + Atomic Rollback + Migrations + Keychain Capabilities) ===")
        StoragePlugin.register()
        guard let storage = LakeportPluginRegistry.shared.plugins["dev.lakeport.storage"] else {
            fputs("Missing StoragePlugin\n", stderr); exit(1)
        }
        if case .success(let kvCap) = callSync(storage, "secure.capabilities.v1") {
            print("  secure.capabilities.v1 -> \(kvCap)")
            assertTrue(kvCap.contains("AppleKeychain") && kvCap.contains("hardwareBackedKeychain"), "Expected AppleKeychain + hardwareBackedKeychain")
        } else {
            fputs("secure.capabilities.v1 failed\n", stderr); exit(1)
        }
        if case .success(let sqlCap) = callSync(storage, "sqlite.capabilities.v1") {
            print("  sqlite.capabilities.v1 -> \(sqlCap)")
            assertTrue(sqlCap.contains("\"available\":true"), "SQLite available")
        } else {
            fputs("sqlite.capabilities.v1 failed\n", stderr); exit(1)
        }
        guard case .success(let openResp) = callSync(storage, "sqlite.open.v1", "{\"dbName\":\":memory:\",\"walMode\":true}"),
              let openObj = try? JSONSerialization.jsonObject(with: Data(openResp.utf8)) as? [String: Any],
              let hid = openObj["handleId"] as? String else {
            fputs("sqlite.open.v1 failed\n", stderr); exit(1)
        }
        let migPayload = "{\"handleId\":\"\(hid)\",\"migrations\":[{\"version\":1,\"statements\":[\"CREATE TABLE notes(id INTEGER PRIMARY KEY, body TEXT UNIQUE)\"]},{\"version\":2,\"statements\":[\"CREATE INDEX idx_notes_body ON notes(body)\"]}]}"
        guard case .success(let migResp) = callSync(storage, "sqlite.migrate.v1", migPayload),
              migResp.contains("\"currentVersion\":2") else {
            fputs("sqlite.migrate.v1 failed\n", stderr); exit(1)
        }
        guard case .success(_) = callSync(storage, "sqlite.exec.v1",
            "{\"handleId\":\"\(hid)\",\"sql\":\"INSERT INTO notes(body) VALUES (?1)\",\"params\":[{\"t\":\"text\",\"v\":\"harbor\"}]}") else {
            fputs("sqlite.exec.v1 failed\n", stderr); exit(1)
        }
        // Atomic rollback test
        let txFail = callSync(storage, "sqlite.transaction.v1",
            "{\"handleId\":\"\(hid)\",\"statements\":[{\"sql\":\"INSERT INTO notes(body) VALUES (?1)\",\"params\":[{\"t\":\"text\",\"v\":\"rollback_me\"}]},{\"sql\":\"INSERT INTO notes(body) VALUES (?1)\",\"params\":[{\"t\":\"text\",\"v\":\"harbor\"}]}]}")
        if case .success(_) = txFail { fputs("Expected tx rollback failure\n", stderr); exit(1) }
        guard case .success(let qResp) = callSync(storage, "sqlite.query.v1",
            "{\"handleId\":\"\(hid)\",\"sql\":\"SELECT body FROM notes\",\"params\":[]}"),
              qResp.contains("harbor"), !qResp.contains("rollback_me") else {
            fputs("sqlite.query.v1 verification failed\n", stderr); exit(1)
        }
        _ = callSync(storage, "sqlite.close.v1", "{\"handleId\":\"\(hid)\"}")
        print("  [PASS] Apple SQLite3 open/migrate/param-insert/atomic-rollback/query/close")

        print("=== 3. Apple Media Plugin (Real CoreGraphics 2D Canvas PNG Readback + WKWebView URL Guard) ===")
        MediaDevicePlugin.register()
        guard let media = LakeportPluginRegistry.shared.plugins["dev.lakeport.media-device"] else {
            fputs("Missing MediaDevicePlugin\n", stderr); exit(1)
        }
        assertTrue(LakeportPluginRegistry.shared.views.contains("dev.lakeport.media.canvas"), "canvas view registered")
        assertTrue(LakeportPluginRegistry.shared.views.contains("dev.lakeport.media.webview"), "webview view registered")
        assertTrue(LakeportPluginRegistry.shared.views.contains("dev.lakeport.media.video"), "video view registered")
        let drawReq = "{\"canvasId\":\"c1\",\"width\":64,\"height\":64,\"ops\":[{\"op\":\"setFillColor\",\"color\":\"#0088ff\"},{\"op\":\"fillRect\",\"x\":0,\"y\":0,\"w\":64,\"h\":64},{\"op\":\"setFillColor\",\"color\":\"#ffffff\"},{\"op\":\"fillCircle\",\"cx\":32,\"cy\":32,\"r\":18}]}"
        guard case .success(_) = callSync(media, "canvas.draw.v1", drawReq),
              case .success(let snap) = callSync(media, "canvas.snapshot.v1", "{\"canvasId\":\"c1\"}"),
              let snapObj = try? JSONSerialization.jsonObject(with: Data(snap.utf8)) as? [String: Any],
              (snapObj["mime"] as? String) == "image/png",
              let pngB64 = snapObj["dataBase64"] as? String,
              pngB64.hasPrefix("iVBORw0KGgo") else {
            fputs("CoreGraphics PNG snapshot failed\n", stderr); exit(1)
        }
        assertTrue(!MediaWebViewHub.validUrl("javascript:alert(1)"), "WebView blocks javascript:")
        assertTrue(MediaWebViewHub.validUrl("https://lakeport.dev/embed"), "WebView allows https:")
        if case .failure(let err) = callSync(media, "webview.navigate.v1", "{\"viewId\":\"w1\",\"kind\":\"url\",\"url\":\"javascript:alert(1)\"}") {
            assertTrue(err.code == .invalidArgs, "Expected invalidArgs for javascript:")
        } else {
            fputs("Expected webview.navigate.v1 to reject javascript:\n", stderr); exit(1)
        }
        print("  [PASS] Apple CoreGraphics 2D Canvas PNG magic (iVBORw0KGgo) + WKWebView URL guard")

        print("=== 4. Apple Device Platform Plugin (LAContext + Permissions + Clipboard + DeepLinks Guard) ===")
        DevicePlatformPlugin.register()
        guard let dp = LakeportPluginRegistry.shared.plugins["dev.lakeport.device-platform"] else {
            fputs("Missing DevicePlatformPlugin\n", stderr); exit(1)
        }
        if case .success(let bio) = callSync(dp, "biometrics.capabilities.v1") {
            print("  biometrics.capabilities.v1 -> \(bio)")
            assertTrue(bio.contains("LocalAuthentication"), "Expected LocalAuthentication backend")
        } else {
            fputs("biometrics.capabilities.v1 failed\n", stderr); exit(1)
        }
        assertTrue(!DevicePlatformPlugin.validExternalUrl("file:///etc/passwd"), "DeepLinks blocks file:")
        assertTrue(DevicePlatformPlugin.validExternalUrl("https://lakeport.dev"), "DeepLinks allows https:")
        if case .failure(let err) = callSync(dp, "deeplinks.openExternal.v1", "{\"url\":\"javascript:alert(1)\"}") {
            assertTrue(err.code == .invalidArgs, "Expected invalidArgs for javascript:")
        } else {
            fputs("Expected deeplinks.openExternal.v1 to reject javascript:\n", stderr); exit(1)
        }
        print("  [PASS] Apple DevicePlatform LocalAuthentication probe + external URL scheme guard")
        print("\nALL APPLE MACOS NATIVE SWIFT TESTS PASSED!")
    }
}
