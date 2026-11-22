import Foundation
#if canImport(UIKit)
import UIKit
import UserNotifications
#if canImport(LakeportIOS)
import LakeportIOS
#endif

/// App-owned APNs adapter. No token, remote delivery or permission is synthesized.
public final class HarborPushPlugin: LakeportNativePlugin {
    public let pluginId = "dev.lakeport.harbor.push"
    public static func register() {
        LakeportPluginRegistry.shared.register(plugin: HarborPushPlugin())
        LakeportPushEvents.notificationRoute = { payload in
            guard let raw = payload["lakeportURL"] as? String, raw.utf8.count <= 1024,
                  let url = URL(string: raw), url.scheme == "lakeport",
                  ["g", "dm"].contains(url.host ?? ""), url.user == nil, url.password == nil,
                  url.query == nil, url.fragment == nil,
                  url.path.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" || $0 == "/") }) else { return nil }
            // Existing compiled-Lean router validates guild/channel/item identity.
            return url
        }
    }
    public func invoke(method: String, payload: String, completion: @escaping (Result<String,LakeportPluginError>) -> Void) {
        guard method == "request.v1" else { completion(.failure(.init(code: .notImplemented, message: "Unknown push method"))); return }
        DispatchQueue.main.async {
            guard UIApplication.shared.applicationState == .active else {
                completion(.failure(.init(code: .unavailable, message: "Push permission requires active application"))); return
            }
            UNUserNotificationCenter.current().getNotificationSettings { settings in
                func register() {
                    DispatchQueue.main.async {
                        guard UIApplication.shared.applicationState == .active else {
                            completion(.failure(.init(code: .unavailable, message: "App left foreground before registration"))); return
                        }
                        UIApplication.shared.registerForRemoteNotifications()
                        completion(.success("registration-pending"))
                    }
                }
                if settings.authorizationStatus == .denied {
                    completion(.failure(.init(code: .permissionDenied, message: "Notifications denied in Settings")))
                } else if settings.authorizationStatus == .notDetermined {
                    UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound]) { granted, error in
                        if let error = error { completion(.failure(.init(code: .runtimeError, message: error.localizedDescription))) }
                        else if !granted { completion(.failure(.init(code: .permissionDenied, message: "Notification permission denied"))) }
                        else { register() }
                    }
                } else { register() }
            }
        }
    }
    public func subscribe(event: String, payload: String, emit: @escaping (String) -> Void,
                          fail: @escaping (LakeportPluginError) -> Void) -> (() -> Void)? {
        guard event == "events.v1" else { fail(.init(code: .notImplemented, message: "Unknown push event")); return nil }
        let lock = NSRecursiveLock()
        var active = true
        var stop: (() -> Void)?
        DispatchQueue.main.async {
            lock.lock(); defer { lock.unlock() }
            guard active else { return }
            stop = LakeportPushEvents.subscribe { kind, _ in
                lock.lock(); defer { lock.unlock() }
                // Do not expose APNs tokens or arbitrary notification contents in app logs.
                if active { emit(kind) }
            }
            emit("ready")
        }
        return {
            lock.lock(); active = false; lock.unlock()
            DispatchQueue.main.async { stop?(); stop = nil }
        }
    }
}
#endif
