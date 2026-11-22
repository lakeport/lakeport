import Foundation
import Network
import AVFoundation
import CoreLocation
import CoreBluetooth
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif
#if canImport(LakeportIOS)
import LakeportIOS
#endif

// Versioned package adapter. All owned OS resources are scoped to subscriptions.
// UI / AV / CLLocation access is serialized on the main queue.
public final class MediaDevicePlugin: LakeportNativePlugin {
    public let pluginId = "dev.lakeport.media-device"
    public init() {}
    public static func register() {
        LakeportPluginRegistry.shared.register(plugin: MediaDevicePlugin())
        AttachmentBridge.registerView()
        MediaVideoView.register()
        MediaCanvasView.register()
        MediaWebViewHub.register()
    }
    static func json(_ value: Any) -> String {
        String(data: try! JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]), encoding: .utf8)!
    }
    static func args(_ raw: String) throws -> [String: Any] {
        guard let data = raw.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw LakeportPluginError(code: .invalidArgs, message: "Expected JSON object")
        }
        return obj
    }
    static var active: Bool {
        #if canImport(UIKit)
        return UIApplication.shared.applicationState == .active
        #else
        return NSApplication.shared.isActive
        #endif
    }
    public func invoke(method: String, payload: String,
                       completion: @escaping (Result<String, LakeportPluginError>) -> Void) {
        if method.hasPrefix("attachment.") { AttachmentBridge.shared.invoke(method: method, payload: payload, completion: completion); return }
        if method.hasPrefix("audio.") { LocalVoiceAudio.shared.invoke(method: method, payload: payload, completion: completion); return }
        if method.hasPrefix("canvas.") { MediaCanvasHub.shared.invoke(method: method, payload: payload, completion: completion); return }
        if method.hasPrefix("webview.") { MediaWebViewHub.shared.invoke(method: method, payload: payload, completion: completion); return }
        if method.hasPrefix("camera.") || method.hasPrefix("picker.") { MediaCameraPicker.shared.invoke(method: method, payload: payload, completion: completion); return }
        DispatchQueue.main.async {
            do {
                let p = try Self.args(payload)
                switch method {
                case "media.capabilities.v1":
                    completion(.success(Self.json(["version": 1, "views": ["dev.lakeport.media.video", "dev.lakeport.media.canvas", "dev.lakeport.media.webview"], "ownerStream": "media.owner.v1"])))
                case "v1.capabilities":
                    completion(.success(Self.json(["version": 1,
                        "methods": ["v1.capabilities", "v1.appState", "v1.device", "v1.permission"],
                        "streams": ["v1.appState", "v1.network", "v1.location", "v1.audio", "v1.bleScan", "v1.ble"],
                        "networkMeaning": "OS path availability; not internet validation"])))
                case "v1.appState": completion(.success(Self.json(["active": Self.active])))
                case "v1.device":
                    #if canImport(UIKit)
                    let d = UIDevice.current
                    completion(.success(Self.json(["platform": "ios", "model": d.model,
                        "osVersion": d.systemVersion, "language": Locale.preferredLanguages.first ?? "und"])))
                    #else
                    completion(.success(Self.json(["platform": "macos", "osVersion": ProcessInfo.processInfo.operatingSystemVersionString,
                        "language": Locale.preferredLanguages.first ?? "und"])))
                    #endif
                case "v1.permission":
                    guard let kind = p["kind"] as? String, ["camera", "microphone"].contains(kind),
                          let request = p["request"] as? Bool else {
                        throw LakeportPluginError(code: .invalidArgs, message: "kind camera/microphone and request boolean required")
                    }
                    let media: AVMediaType = kind == "camera" ? .video : .audio
                    let status = AVCaptureDevice.authorizationStatus(for: media)
                    func finish(_ s: AVAuthorizationStatus) {
                        let names: [AVAuthorizationStatus: String] = [.authorized: "granted", .denied: "denied", .restricted: "restricted", .notDetermined: "prompt"]
                        completion(.success(Self.json(["state": names[s] ?? "unknown"])))
                    }
                    if request && status == .notDetermined {
                        let key = kind == "camera" ? "NSCameraUsageDescription" : "NSMicrophoneUsageDescription"
                        guard Bundle.main.object(forInfoDictionaryKey: key) is String else {
                            throw LakeportPluginError(code: .unavailable, message: "Missing required Info.plist \(key)")
                        }
                        AVCaptureDevice.requestAccess(for: media) { _ in finish(AVCaptureDevice.authorizationStatus(for: media)) }
                    } else { finish(status) }
                default: throw LakeportPluginError(code: .notImplemented, message: "Unknown versioned method \(method)")
                }
            } catch let e as LakeportPluginError { completion(.failure(e)) }
              catch { completion(.failure(.init(code: .runtimeError, message: String(describing: error)))) }
        }
    }
    public func subscribe(event: String, payload: String, emit: @escaping (String) -> Void,
                          fail: @escaping (LakeportPluginError) -> Void) -> (() -> Void)? {
        if event == "audio.owner.v1" { return LocalVoiceAudio.shared.subscribe(payload: payload, emit: emit, fail: fail) }
        if event == "media.owner.v1" { return AttachmentBridge.shared.subscribeMedia(emit: emit, fail: fail) }
        if event == "attachment.owner.v1" { return AttachmentBridge.shared.subscribe(emit: emit, fail: fail) }
        if event == "webview.messages.v1" { return MediaWebViewHub.shared.subscribe(payload: payload, emit: emit) }
        let scope = MediaScope(emit: emit, fail: fail)
        DispatchQueue.main.async {
            guard !scope.closed else { return }
            do {
                let p = try Self.args(payload)
                switch event {
                case "v1.appState":
                    #if canImport(UIKit)
                    let names: [Notification.Name] = [UIApplication.didBecomeActiveNotification, UIApplication.willResignActiveNotification,
                        UIApplication.didEnterBackgroundNotification, UIApplication.willEnterForegroundNotification]
                    #else
                    let names: [Notification.Name] = [NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification]
                    #endif
                    for name in names {
                        let token = NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                            #if canImport(UIKit)
                            let active = name == UIApplication.didBecomeActiveNotification
                            #else
                            let active = name == NSApplication.didBecomeActiveNotification
                            #endif
                            scope.send(["active": active, "transition": name.rawValue])
                        }
                        scope.cleanup.append { NotificationCenter.default.removeObserver(token) }
                    }
                    scope.send(["active": Self.active, "transition": "initial"])
                case "v1.network":
                    let monitor = NWPathMonitor()
                    monitor.pathUpdateHandler = { path in
                        let connected = path.status == .satisfied
                        let type = !connected ? "none" : path.usesInterfaceType(.wifi) ? "wifi" : path.usesInterfaceType(.cellular) ? "cellular" : path.usesInterfaceType(.wiredEthernet) ? "ethernet" : "unknown"
                        DispatchQueue.main.async { scope.send(["connected": connected, "connectionType": type,
                            "expensive": path.isExpensive, "constrained": path.isConstrained]) }
                    }
                    monitor.start(queue: DispatchQueue(label: "dev.lakeport.media.network"))
                    scope.cleanup.append { monitor.cancel() }
                case "v1.location":
                    guard let accuracy = p["highAccuracy"] as? Bool else {
                        throw LakeportPluginError(code: .invalidArgs, message: "highAccuracy boolean required")
                    }
                    let delegate = MediaLocation(scope: scope)
                    scope.retained = delegate
                    delegate.manager.desiredAccuracy = accuracy ? kCLLocationAccuracyBest : kCLLocationAccuracyHundredMeters
                    scope.cleanup.append { delegate.manager.stopUpdatingLocation(); delegate.manager.delegate = nil }
                    delegate.start()
                case "v1.bleScan", "v1.ble":
                    guard let usage = Bundle.main.object(forInfoDictionaryKey: "NSBluetoothAlwaysUsageDescription") as? String,
                          !usage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                        throw LakeportPluginError(code: .unavailable, message: "Missing NSBluetoothAlwaysUsageDescription")
                    }
                    let ble = try MediaBluetooth(scope: scope, config: p, scan: event == "v1.bleScan")
                    scope.retained = ble
                    scope.cleanup.append { ble.stop() }
                    ble.start()
                case "v1.audio":
                    guard let raw = p["uri"] as? String, let url = URL(string: raw), url.isFileURL,
                          FileManager.default.fileExists(atPath: url.path) else {
                        throw LakeportPluginError(code: .invalidArgs, message: "Existing local file URI required; transport owns remote transfer")
                    }
                    let player = try AVAudioPlayer(contentsOf: url)
                    let delegate = MediaAudio(scope: scope)
                    scope.retained = delegate
                    player.delegate = delegate
                    scope.cleanup.append { player.stop(); player.delegate = nil }
                    guard player.prepareToPlay(), player.play() else {
                        throw LakeportPluginError(code: .runtimeError, message: "Audio device could not start playback")
                    }
                    scope.send(["state": "playing", "duration": player.duration])
                default: throw LakeportPluginError(code: .notImplemented, message: "Unknown versioned stream \(event)")
                }
            } catch let e as LakeportPluginError { scope.reject(e) }
              catch { scope.reject(.init(code: .runtimeError, message: String(describing: error))) }
        }
        // Mark closed synchronously so a queued setup/callback cannot escape cancellation.
        return { scope.close() }
    }
}

private final class MediaScope {
    private let lock = NSRecursiveLock()
    private var dead = false
    var closed: Bool { lock.lock(); defer { lock.unlock() }; return dead }
    var cleanup: [() -> Void] = [] // main queue only
    var retained: AnyObject?
    let emit: (String) -> Void
    let fail: (LakeportPluginError) -> Void
    init(emit: @escaping (String) -> Void, fail: @escaping (LakeportPluginError) -> Void) { self.emit = emit; self.fail = fail }
    func send(_ v: Any) { lock.lock(); defer { lock.unlock() }; if !dead { emit(MediaDevicePlugin.json(v)) } }
    func reject(_ e: LakeportPluginError) {
        lock.lock(); if !dead { dead = true; fail(e) }; lock.unlock(); dispose()
    }
    func close() { lock.lock(); dead = true; lock.unlock(); dispose() }
    private func dispose() {
        let work = { let actions = self.cleanup; self.cleanup.removeAll(); actions.forEach { $0() }; self.retained = nil }
        if Thread.isMainThread { work() } else { DispatchQueue.main.async(execute: work) }
    }
}
private final class MediaAudio: NSObject, AVAudioPlayerDelegate {
    weak var scope: MediaScope?
    init(scope: MediaScope) { self.scope = scope }
    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        if flag { scope?.send(["state": "ended"]); scope?.close() }
        else { scope?.reject(.init(code: .runtimeError, message: "Audio playback failed")) }
    }
    func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        scope?.reject(.init(code: .runtimeError, message: error?.localizedDescription ?? "Audio decode failed"))
    }
}
private final class MediaLocation: NSObject, CLLocationManagerDelegate {
    let manager = CLLocationManager()
    weak var scope: MediaScope?
    init(scope: MediaScope) { self.scope = scope; super.init(); manager.delegate = self }
    func start() {
        guard CLLocationManager.locationServicesEnabled() else {
            scope?.reject(.init(code: .unavailable, message: "Location services disabled")); return
        }
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse: manager.startUpdatingLocation()
        case .notDetermined:
            guard Bundle.main.object(forInfoDictionaryKey: "NSLocationWhenInUseUsageDescription") is String else {
                scope?.reject(.init(code: .unavailable, message: "Missing NSLocationWhenInUseUsageDescription")); return
            }
            manager.requestWhenInUseAuthorization()
        default: scope?.reject(.init(code: .permissionDenied, message: "Location denied or restricted"))
        }
    }
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if manager.authorizationStatus != .notDetermined { start() }
    }
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        for p in locations where p.horizontalAccuracy >= 0 {
            scope?.send(["latitude": p.coordinate.latitude, "longitude": p.coordinate.longitude,
                "accuracy": p.horizontalAccuracy, "timestamp": p.timestamp.timeIntervalSince1970 * 1000])
        }
    }
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let e = error as NSError
        if e.domain == kCLErrorDomain && e.code == CLError.locationUnknown.rawValue { return }
        scope?.reject(.init(code: e.code == CLError.denied.rawValue ? .permissionDenied : .runtimeError, message: error.localizedDescription))
    }
}

private final class MediaBluetooth: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    weak var scope: MediaScope?
    var central: CBCentralManager!
    var peripheral: CBPeripheral?
    let scan: Bool
    let services: [CBUUID]
    let device: UUID?
    let characteristic: CBUUID?
    let operation: String
    let value: Data
    var stopped = false
    init(scope: MediaScope, config: [String: Any], scan: Bool) throws {
        self.scope = scope; self.scan = scan
        guard let raw = config["services"] as? [String], !raw.isEmpty, raw.count <= 16,
              raw.allSatisfy({ UUID(uuidString: $0) != nil }) else {
            throw LakeportPluginError(code: .invalidArgs, message: "services requires 1..16 full UUID strings")
        }
        services = raw.map { CBUUID(string: $0) }
        if scan { device = nil; characteristic = nil; operation = "scan"; value = Data() }
        else {
            guard let id = config["device"] as? String, let uuid = UUID(uuidString: id),
                  let ch = config["characteristic"] as? String, UUID(uuidString: ch) != nil,
                  let op = config["operation"] as? String, ["read", "write", "notify"].contains(op), raw.count == 1 else {
                throw LakeportPluginError(code: .invalidArgs, message: "GATT requires device, one service, characteristic UUID and read/write/notify operation")
            }
            device = uuid; characteristic = CBUUID(string: ch); operation = op
            if op == "write" {
                guard let b64 = config["base64"] as? String, let data = Data(base64Encoded: b64), data.count <= 512 else {
                    throw LakeportPluginError(code: .invalidArgs, message: "write base64 requires at most 512 bytes")
                }
                value = data
            } else { value = Data() }
        }
        super.init()
    }
    func start() { central = CBCentralManager(delegate: self, queue: .main, options: [CBCentralManagerOptionShowPowerAlertKey: false]) }
    func stop() {
        stopped = true
        central?.stopScan()
        if let p = peripheral { p.delegate = nil; central?.cancelPeripheralConnection(p) }
        central?.delegate = nil
    }
    func reject(_ error: Error?, _ message: String) {
        scope?.reject(.init(code: .runtimeError, message: error?.localizedDescription ?? message))
    }
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard !stopped else { return }
        switch central.state {
        case .unknown, .resetting: return
        case .unauthorized: scope?.reject(.init(code: .permissionDenied, message: "Bluetooth permission denied"))
        case .unsupported, .poweredOff: scope?.reject(.init(code: .unavailable, message: "Bluetooth unavailable or powered off"))
        case .poweredOn:
            if scan { central.scanForPeripherals(withServices: services, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]) }
            else if let id = device, let p = central.retrievePeripherals(withIdentifiers: [id]).first {
                peripheral = p; p.delegate = self; central.connect(p)
            } else { scope?.reject(.init(code: .unavailable, message: "Peripheral not known to OS; scan first")) }
        @unknown default: scope?.reject(.init(code: .unavailable, message: "Unknown Bluetooth state"))
        }
    }
    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        scope?.send(["device": peripheral.identifier.uuidString, "name": peripheral.name ?? "", "rssi": RSSI])
    }
    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) { peripheral.discoverServices(services) }
    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) { reject(error, "BLE connect failed") }
    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) { reject(error, "BLE disconnected") }
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard error == nil else { reject(error, "Service discovery failed"); return }
        guard let service = peripheral.services?.first(where: { $0.uuid == services[0] }), let ch = characteristic else {
            reject(nil, "Service not found"); return
        }
        peripheral.discoverCharacteristics([ch], for: service)
    }
    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard error == nil else { reject(error, "Characteristic discovery failed"); return }
        guard let ch = service.characteristics?.first(where: { $0.uuid == characteristic }) else { reject(nil, "Characteristic not found"); return }
        switch operation {
        case "read":
            guard ch.properties.contains(.read) else { reject(nil, "Characteristic not readable"); return }
            peripheral.readValue(for: ch)
        case "write":
            guard ch.properties.contains(.write), value.count <= peripheral.maximumWriteValueLength(for: .withResponse) else {
                reject(nil, "Write exceeds negotiated limit or characteristic not writable"); return
            }
            peripheral.writeValue(value, for: ch, type: .withResponse)
        default:
            guard ch.properties.contains(.notify) || ch.properties.contains(.indicate) else { reject(nil, "Characteristic not notifiable"); return }
            peripheral.setNotifyValue(true, for: ch)
        }
    }
    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        if let e = error { reject(e, "Notify failed") } else { scope?.send(["state": "subscribed"]) }
    }
    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        if let e = error { reject(e, "Read failed"); return }
        scope?.send(["base64": (characteristic.value ?? Data()).base64EncodedString()])
        if operation == "read" { scope?.close() }
    }
    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        if let e = error { reject(e, "Write failed"); return }
        scope?.send(["state": "written"]); scope?.close()
    }
}
