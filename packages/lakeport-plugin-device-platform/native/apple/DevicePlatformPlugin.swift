import Foundation
import LocalAuthentication
import CoreLocation
import UserNotifications
import AVFoundation
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif
#if canImport(LakeportIOS)
import LakeportIOS
#endif

/// Essential Mobile & Desktop Platform Capabilities — Apple (iOS & macOS) Adapter (`dev.lakeport.device-platform`)
/// Covers Permissions, Biometrics (`LAContext`), Geolocation (`CLLocationManager`), Haptics,
/// Clipboard (`UIPasteboard`/`NSPasteboard` text + image), Native Share Sheet, Deep Links, and Notifications.
public final class DevicePlatformPlugin: NSObject, LakeportNativePlugin {
    public let pluginId = "dev.lakeport.device-platform"
    public static let shared = DevicePlatformPlugin()

    private let lock = NSLock()
    private var initialDeepLinkUrl: String?
    private var deepLinkSubs: [(UUID, (String) -> Void)] = []
    private var notifSubs: [(UUID, (String) -> Void)] = []
    private var pendingLocOneShot: [OneShotLocationHelper] = []

    public override init() { super.init() }

    public static func register() {
        LakeportPluginRegistry.shared.register(plugin: DevicePlatformPlugin.shared)
    }

    /// Host app delegate hook for incoming Universal Links / custom URL schemes.
    public static func deliverDeepLink(url: URL, source: String = "apple.openURL") {
        let s = url.absoluteString
        let shared = DevicePlatformPlugin.shared
        shared.lock.lock()
        if shared.initialDeepLinkUrl == nil { shared.initialDeepLinkUrl = s }
        let subs = shared.deepLinkSubs
        shared.lock.unlock()
        let payload = Self.json(["url": s, "source": source, "timestampMs": Int(Date().timeIntervalSince1970 * 1000)])
        for (_, emit) in subs { emit(payload) }
    }

    static func json(_ value: Any) -> String {
        String(data: try! JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]), encoding: .utf8)!
    }

    static func args(_ raw: String) throws -> [String: Any] {
        guard !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [:] }
        guard let data = raw.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw LakeportPluginError(code: .invalidArgs, message: "Expected JSON object")
        }
        return obj
    }

    public static func validExternalUrl(_ url: String) -> Bool {
        guard !url.isEmpty, url.utf8.count <= 4096 else { return false }
        let low = url.lowercased()
        if low.hasPrefix("javascript:") || low.hasPrefix("data:") || low.hasPrefix("file:") || low.hasPrefix("vbscript:") {
            return false
        }
        return low.hasPrefix("https://") || low.hasPrefix("http://") || low.hasPrefix("mailto:") || low.hasPrefix("tel:")
    }

    private static func biometryTag(_ type: LABiometryType) -> String {
        switch type {
        case .faceID: return "faceId"
        case .touchID: return "touchId"
        default: return "none"
        }
    }

    public func invoke(method: String, payload: String,
                       completion: @escaping (Result<String, LakeportPluginError>) -> Void) {
        do {
            let p = try Self.args(payload)
            switch method {
            // ---- Permissions ----
            case "permissions.check.v1", "permissions.request.v1":
                let kind = (p["kind"] as? String) ?? ""
                let isRequest = (method == "permissions.request.v1")
                handlePermission(kind: kind, request: isRequest, completion: completion)

            case "permissions.rationale.v1":
                completion(.success(Self.json(["shouldShowRationale": false])))

            case "permissions.openSettings.v1":
                DispatchQueue.main.async {
                    #if canImport(UIKit)
                    if let url = URL(string: UIApplication.openSettingsURLString), UIApplication.shared.canOpenURL(url) {
                        UIApplication.shared.open(url) { ok in
                            completion(.success(Self.json(["opened": ok])))
                        }
                    } else {
                        completion(.success(Self.json(["opened": false])))
                    }
                    #else
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security") {
                        let ok = NSWorkspace.shared.open(url)
                        completion(.success(Self.json(["opened": ok])))
                    } else {
                        completion(.success(Self.json(["opened": false])))
                    }
                    #endif
                }

            // ---- Biometrics (LAContext) ----
            case "biometrics.capabilities.v1":
                let ctx = LAContext()
                var bioErr: NSError?
                let bioOk = ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &bioErr)
                var devErr: NSError?
                let devOk = ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: &devErr)
                let bt = Self.biometryTag(ctx.biometryType)
                completion(.success(Self.json([
                    "available": bioOk || devOk,
                    "enrolled": bioOk,
                    "biometryType": bt,
                    "deviceCredentialFallback": devOk,
                    "backend": "LocalAuthentication",
                    "note": bioOk ? "Biometrics enrolled and ready" : (bioErr?.localizedDescription ?? "Biometrics not enrolled")
                ])))

            case "biometrics.authenticate.v1":
                guard let reason = p["reason"] as? String, !reason.isEmpty else {
                    throw LakeportPluginError(code: .invalidArgs, message: "reason required")
                }
                let allowDev = (p["allowDeviceCredential"] as? Bool) ?? true
                let ctx = LAContext()
                if let cancel = p["cancelLabel"] as? String, !cancel.isEmpty {
                    ctx.localizedCancelTitle = cancel
                }
                let policy: LAPolicy = allowDev ? .deviceOwnerAuthentication : .deviceOwnerAuthenticationWithBiometrics
                var evalErr: NSError?
                guard ctx.canEvaluatePolicy(policy, error: &evalErr) else {
                    throw LakeportPluginError(code: .unavailable, message: evalErr?.localizedDescription ?? "Biometrics unavailable")
                }
                let bt = Self.biometryTag(ctx.biometryType)
                ctx.evaluatePolicy(policy, localizedReason: reason) { ok, err in
                    completion(.success(Self.json([
                        "authenticated": ok,
                        "usedDeviceCredential": allowDev && bt == "none",
                        "biometryType": bt,
                        "error": err?.localizedDescription as Any
                    ])))
                }

            // ---- Geolocation ----
            case "geolocation.capabilities.v1":
                let enabled = CLLocationManager.locationServicesEnabled()
                completion(.success(Self.json([
                    "available": enabled,
                    "highAccuracySupported": enabled,
                    "backgroundSupported": true,
                    "backend": "CoreLocation",
                    "note": enabled ? "CLLocationManager services enabled" : "Location services disabled"
                ])))

            case "geolocation.currentPosition.v1":
                let high = (p["highAccuracy"] as? Bool) ?? false
                DispatchQueue.main.async {
                    weak var helperRef: OneShotLocationHelper?
                    let helper = OneShotLocationHelper(highAccuracy: high) { [weak self] res in
                        if let h = helperRef {
                            self?.pendingLocOneShot.removeAll { $0 === h }
                        }
                        completion(res)
                    }
                    helperRef = helper
                    self.pendingLocOneShot.append(helper)
                    helper.start()
                }

            // ---- Haptics ----
            case "haptics.capabilities.v1":
                #if canImport(UIKit)
                completion(.success(Self.json([
                    "available": true, "impactSupported": true, "notificationSupported": true,
                    "selectionSupported": true, "vibrateSupported": true, "backend": "UIKitFeedbackGenerator"
                ])))
                #else
                completion(.success(Self.json([
                    "available": true, "impactSupported": true, "notificationSupported": false,
                    "selectionSupported": true, "vibrateSupported": false, "backend": "NSHapticFeedbackManager"
                ])))
                #endif

            case "haptics.impact.v1":
                let style = (p["style"] as? String) ?? "medium"
                DispatchQueue.main.async {
                    #if canImport(UIKit)
                    let map: [String: UIImpactFeedbackGenerator.FeedbackStyle] = [
                        "light": .light, "medium": .medium, "heavy": .heavy, "rigid": .rigid, "soft": .soft
                    ]
                    let gen = UIImpactFeedbackGenerator(style: map[style] ?? .medium)
                    gen.prepare()
                    gen.impactOccurred()
                    #else
                    NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .default)
                    #endif
                    completion(.success("1"))
                }

            case "haptics.notification.v1":
                let kind = (p["type"] as? String) ?? "success"
                DispatchQueue.main.async {
                    #if canImport(UIKit)
                    let map: [String: UINotificationFeedbackGenerator.FeedbackType] = [
                        "success": .success, "warning": .warning, "error": .error
                    ]
                    let gen = UINotificationFeedbackGenerator()
                    gen.prepare()
                    gen.notificationOccurred(map[kind] ?? .success)
                    #else
                    NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .default)
                    #endif
                    completion(.success("1"))
                }

            case "haptics.selection.v1":
                DispatchQueue.main.async {
                    #if canImport(UIKit)
                    let gen = UISelectionFeedbackGenerator()
                    gen.prepare()
                    gen.selectionChanged()
                    #else
                    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
                    #endif
                    completion(.success("1"))
                }

            case "haptics.vibrate.v1":
                let ms = (p["durationMs"] as? NSNumber)?.intValue ?? 0
                guard ms >= 0 && ms <= 5000 else {
                    throw LakeportPluginError(code: .invalidArgs, message: "durationMs must be 0..5000")
                }
                DispatchQueue.main.async {
                    #if canImport(UIKit)
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    #else
                    NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .default)
                    #endif
                    completion(.success("1"))
                }

            // ---- Clipboard (text + image/MIME) ----
            case "clipboard.capabilities.v1":
                completion(.success(Self.json([
                    "available": true, "readText": true, "writeText": true,
                    "readImage": true, "writeImage": true,
                    "backend": {
                        #if canImport(UIKit)
                        return "UIPasteboard"
                        #else
                        return "NSPasteboard"
                        #endif
                    }()
                ])))

            case "clipboard.read.v1":
                let preferred = (p["mime"] as? String) ?? "text/plain"
                DispatchQueue.main.async {
                    #if canImport(UIKit)
                    let pb = UIPasteboard.general
                    if preferred.hasPrefix("image/"), let img = pb.image, let png = img.pngData() {
                        completion(.success(Self.json(["mime": "image/png", "dataBase64": png.base64EncodedString()])))
                    } else {
                        completion(.success(Self.json(["mime": "text/plain", "text": pb.string ?? ""])))
                    }
                    #else
                    let pb = NSPasteboard.general
                    if preferred.hasPrefix("image/"), let data = pb.data(forType: .png) {
                        completion(.success(Self.json(["mime": "image/png", "dataBase64": data.base64EncodedString()])))
                    } else {
                        completion(.success(Self.json(["mime": "text/plain", "text": pb.string(forType: .string) ?? ""])))
                    }
                    #endif
                }

            case "clipboard.write.v1":
                let mime = (p["mime"] as? String) ?? "text/plain"
                DispatchQueue.main.async {
                    #if canImport(UIKit)
                    let pb = UIPasteboard.general
                    if mime.hasPrefix("image/"), let b64 = p["dataBase64"] as? String,
                       let data = Data(base64Encoded: b64), let img = UIImage(data: data) {
                        pb.image = img
                    } else if let text = p["text"] as? String {
                        pb.string = text
                    }
                    #else
                    let pb = NSPasteboard.general
                    pb.clearContents()
                    if mime.hasPrefix("image/"), let b64 = p["dataBase64"] as? String,
                       let data = Data(base64Encoded: b64) {
                        pb.setData(data, forType: .png)
                    } else if let text = p["text"] as? String {
                        pb.setString(text, forType: .string)
                    }
                    #endif
                    completion(.success("1"))
                }

            // ---- Share ----
            case "share.capabilities.v1":
                #if canImport(UIKit)
                let backend = "UIActivityViewController"
                #else
                let backend = "NSSharingServicePicker"
                #endif
                completion(.success(Self.json([
                    "available": true, "shareText": true, "shareUrl": true,
                    "shareFiles": true, "backend": backend
                ])))

            case "share.present.v1":
                DispatchQueue.main.async {
                    var items: [Any] = []
                    if let text = p["text"] as? String { items.append(text) }
                    if let u = p["url"] as? String, let url = URL(string: u) { items.append(url) }
                    guard !items.isEmpty else {
                        completion(.failure(LakeportPluginError(code: .invalidArgs, message: "No shareable items")))
                        return
                    }
                    #if canImport(UIKit)
                    guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first,
                          let vc = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController else {
                        completion(.failure(LakeportPluginError(code: .unavailable, message: "No active UIViewController")))
                        return
                    }
                    let act = UIActivityViewController(activityItems: items, applicationActivities: nil)
                    act.completionWithItemsHandler = { type, ok, _, _ in
                        completion(.success(Self.json(["completed": ok, "activityType": type?.rawValue as Any])))
                    }
                    vc.present(act, animated: true)
                    #else
                    guard let win = NSApp?.keyWindow, let view = win.contentView else {
                        completion(.failure(LakeportPluginError(code: .unavailable, message: "No active NSWindow for NSSharingServicePicker")))
                        return
                    }
                    let picker = NSSharingServicePicker(items: items)
                    picker.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
                    completion(.success(Self.json(["completed": true, "activityType": "macos.sharingServicePicker"])))
                    #endif
                }

            // ---- Deep Links ----
            case "deeplinks.initialUrl.v1":
                lock.lock()
                let u = initialDeepLinkUrl
                lock.unlock()
                completion(.success(Self.json(["url": u as Any])))

            case "deeplinks.openExternal.v1":
                guard let uStr = p["url"] as? String, Self.validExternalUrl(uStr), let url = URL(string: uStr) else {
                    throw LakeportPluginError(code: .invalidArgs, message: "disallowed or invalid external URL scheme")
                }
                DispatchQueue.main.async {
                    #if canImport(UIKit)
                    UIApplication.shared.open(url) { ok in
                        completion(.success(Self.json(["opened": ok])))
                    }
                    #else
                    let ok = NSWorkspace.shared.open(url)
                    completion(.success(Self.json(["opened": ok])))
                    #endif
                }

            // ---- Notifications ----
            case "notifications.capabilities.v1":
                let hasBundle = Bundle.main.bundleIdentifier != nil
                if !hasBundle {
                    completion(.success(Self.json([
                        "localAvailable": false, "pushAvailable": false,
                        "permissionStatus": "unavailable", "backend": "UNUserNotificationCenter",
                        "note": "No app bundle identifier (CLI/headless executable)"
                    ])))
                    return
                }
                UNUserNotificationCenter.current().getNotificationSettings { settings in
                    let st: String
                    switch settings.authorizationStatus {
                    case .authorized, .provisional, .ephemeral: st = "granted"
                    case .denied: st = "denied"
                    case .notDetermined: st = "prompt"
                    @unknown default: st = "unavailable"
                    }
                    completion(.success(Self.json([
                        "localAvailable": true, "pushAvailable": true,
                        "permissionStatus": st, "backend": "UNUserNotificationCenter",
                        "note": "Apple UserNotifications framework"
                    ])))
                }

            case "notifications.scheduleLocal.v1":
                guard Bundle.main.bundleIdentifier != nil else {
                    throw LakeportPluginError(code: .unavailable, message: "UNUserNotificationCenter requires a bundled app")
                }
                guard let id = p["id"] as? String, !id.isEmpty,
                      let title = p["title"] as? String, !title.isEmpty else {
                    throw LakeportPluginError(code: .invalidArgs, message: "id and title required")
                }
                let content = UNMutableNotificationContent()
                content.title = title
                content.body = (p["body"] as? String) ?? ""
                let delayMs = (p["delayMs"] as? NSNumber)?.doubleValue ?? 0
                let trigger = delayMs > 0 ? UNTimeIntervalNotificationTrigger(timeInterval: max(1.0, delayMs / 1000.0), repeats: false) : nil
                let req = UNNotificationRequest(identifier: id, content: content, trigger: trigger)
                UNUserNotificationCenter.current().add(req) { err in
                    if let err {
                        completion(.failure(LakeportPluginError(code: .runtimeError, message: err.localizedDescription)))
                    } else {
                        completion(.success("1"))
                    }
                }

            case "notifications.cancelLocal.v1":
                guard Bundle.main.bundleIdentifier != nil else { completion(.success("1")); return }
                let id = (p["id"] as? String) ?? ""
                UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id])
                UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [id])
                completion(.success("1"))

            case "notifications.cancelAllLocal.v1":
                guard Bundle.main.bundleIdentifier != nil else { completion(.success("1")); return }
                UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
                UNUserNotificationCenter.current().removeAllDeliveredNotifications()
                completion(.success("1"))

            case "notifications.registerPush.v1":
                #if canImport(UIKit)
                DispatchQueue.main.async {
                    UIApplication.shared.registerForRemoteNotifications()
                    completion(.failure(LakeportPluginError(code: .unavailable, message: "APNs device token delivery requires AppDelegate didRegisterForRemoteNotificationsWithDeviceToken hook")))
                }
                #else
                completion(.failure(LakeportPluginError(code: .unavailable, message: "APNs push registration requires signed macOS bundle with aps-environment entitlement")))
                #endif

            default:
                throw LakeportPluginError(code: .notImplemented, message: "Unknown device-platform method \(method)")
            }
        } catch let e as LakeportPluginError {
            completion(.failure(e))
        } catch {
            completion(.failure(LakeportPluginError(code: .runtimeError, message: String(describing: error))))
        }
    }

    private func handlePermission(kind: String, request: Bool,
                                  completion: @escaping (Result<String, LakeportPluginError>) -> Void) {
        switch kind {
        case "camera", "microphone":
            let media: AVMediaType = (kind == "camera") ? .video : .audio
            let st = AVCaptureDevice.authorizationStatus(for: media)
            let map: [AVAuthorizationStatus: String] = [.authorized: "granted", .denied: "denied", .restricted: "restricted", .notDetermined: "prompt"]
            if request && st == .notDetermined {
                AVCaptureDevice.requestAccess(for: media) { _ in
                    let ns = AVCaptureDevice.authorizationStatus(for: media)
                    completion(.success(Self.json(["kind": kind, "status": map[ns] ?? "unavailable", "canAskAgain": ns == .notDetermined, "shouldShowRationale": false])))
                }
            } else {
                completion(.success(Self.json(["kind": kind, "status": map[st] ?? "unavailable", "canAskAgain": st == .notDetermined, "shouldShowRationale": false])))
            }
        case "locationWhenInUse", "locationAlways":
            let mgr = CLLocationManager()
            let st = mgr.authorizationStatus
            let statusStr: String
            switch st {
            case .authorizedAlways, .authorizedWhenInUse: statusStr = "granted"
            case .denied: statusStr = "denied"
            case .restricted: statusStr = "restricted"
            case .notDetermined: statusStr = "prompt"
            @unknown default: statusStr = "unavailable"
            }
            completion(.success(Self.json(["kind": kind, "status": statusStr, "canAskAgain": st == .notDetermined, "shouldShowRationale": false])))
        case "notifications":
            guard Bundle.main.bundleIdentifier != nil else {
                completion(.success(Self.json(["kind": kind, "status": "unavailable", "canAskAgain": false, "shouldShowRationale": false, "note": "Unbundled process"])))
                return
            }
            if request {
                UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound]) { ok, _ in
                    completion(.success(Self.json(["kind": kind, "status": ok ? "granted" : "denied", "canAskAgain": false, "shouldShowRationale": false])))
                }
            } else {
                UNUserNotificationCenter.current().getNotificationSettings { s in
                    let str = s.authorizationStatus == .authorized ? "granted" : (s.authorizationStatus == .denied ? "denied" : "prompt")
                    completion(.success(Self.json(["kind": kind, "status": str, "canAskAgain": s.authorizationStatus == .notDetermined, "shouldShowRationale": false])))
                }
            }
        case "biometrics":
            let ctx = LAContext()
            let ok = ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
            completion(.success(Self.json(["kind": kind, "status": ok ? "granted" : "unavailable", "canAskAgain": false, "shouldShowRationale": false])))
        default:
            completion(.success(Self.json(["kind": kind, "status": "unavailable", "canAskAgain": false, "shouldShowRationale": false])))
        }
    }

    public func subscribe(event: String, payload: String, emit: @escaping (String) -> Void,
                          fail: @escaping (LakeportPluginError) -> Void) -> (() -> Void)? {
        switch event {
        case "deeplinks.events.v1":
            let tok = UUID()
            lock.lock()
            deepLinkSubs.append((tok, emit))
            lock.unlock()
            return { [weak self] in
                self?.lock.lock()
                self?.deepLinkSubs.removeAll { $0.0 == tok }
                self?.lock.unlock()
            }
        case "notifications.events.v1":
            let tok = UUID()
            lock.lock()
            notifSubs.append((tok, emit))
            lock.unlock()
            return { [weak self] in
                self?.lock.lock()
                self?.notifSubs.removeAll { $0.0 == tok }
                self?.lock.unlock()
            }
        case "geolocation.watch.v1":
            let p = (try? Self.args(payload)) ?? [:]
            let high = (p["highAccuracy"] as? Bool) ?? false
            let helper = ContinuousLocationHelper(highAccuracy: high, emit: emit, fail: fail)
            DispatchQueue.main.async { helper.start() }
            return { DispatchQueue.main.async { helper.stop() } }
        default:
            fail(LakeportPluginError(code: .notImplemented, message: "Unknown device-platform stream \(event)"))
            return nil
        }
    }
}

private final class OneShotLocationHelper: NSObject, CLLocationManagerDelegate {
    private let mgr = CLLocationManager()
    private let done: (Result<String, LakeportPluginError>) -> Void
    private var finished = false
    init(highAccuracy: Bool, done: @escaping (Result<String, LakeportPluginError>) -> Void) {
        self.done = done
        super.init()
        mgr.delegate = self
        mgr.desiredAccuracy = highAccuracy ? kCLLocationAccuracyBest : kCLLocationAccuracyHundredMeters
    }
    func start() {
        guard CLLocationManager.locationServicesEnabled() else {
            finish(.failure(LakeportPluginError(code: .unavailable, message: "Location services disabled")))
            return
        }
        mgr.requestLocation()
    }
    private func finish(_ res: Result<String, LakeportPluginError>) {
        guard !finished else { return }
        finished = true
        mgr.stopUpdatingLocation()
        mgr.delegate = nil
        done(res)
    }
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        finish(.success(DevicePlatformPlugin.json([
            "latitude": loc.coordinate.latitude,
            "longitude": loc.coordinate.longitude,
            "accuracyMeters": loc.horizontalAccuracy,
            "altitudeMeters": loc.altitude,
            "timestampMs": Int(loc.timestamp.timeIntervalSince1970 * 1000)
        ])))
    }
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        finish(.failure(LakeportPluginError(code: .unavailable, message: error.localizedDescription)))
    }
}

private final class ContinuousLocationHelper: NSObject, CLLocationManagerDelegate {
    private let mgr = CLLocationManager()
    private let emit: (String) -> Void
    private let fail: (LakeportPluginError) -> Void
    init(highAccuracy: Bool, emit: @escaping (String) -> Void, fail: @escaping (LakeportPluginError) -> Void) {
        self.emit = emit; self.fail = fail
        super.init()
        mgr.delegate = self
        mgr.desiredAccuracy = highAccuracy ? kCLLocationAccuracyBest : kCLLocationAccuracyHundredMeters
    }
    func start() {
        guard CLLocationManager.locationServicesEnabled() else {
            fail(LakeportPluginError(code: .unavailable, message: "Location services disabled"))
            return
        }
        mgr.startUpdatingLocation()
    }
    func stop() { mgr.stopUpdatingLocation(); mgr.delegate = nil }
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        for loc in locations where loc.horizontalAccuracy >= 0 {
            emit(DevicePlatformPlugin.json([
                "latitude": loc.coordinate.latitude,
                "longitude": loc.coordinate.longitude,
                "accuracyMeters": loc.horizontalAccuracy,
                "altitudeMeters": loc.altitude,
                "timestampMs": Int(loc.timestamp.timeIntervalSince1970 * 1000)
            ]))
        }
    }
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        fail(LakeportPluginError(code: .unavailable, message: error.localizedDescription))
    }
}
