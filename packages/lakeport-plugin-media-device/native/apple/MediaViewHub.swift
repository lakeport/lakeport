import Foundation
#if canImport(LakeportIOS)
import LakeportIOS
#endif

protocol MediaOwnedView: AnyObject { func closeMediaView() }
private final class WeakMediaView {
    weak var value: MediaOwnedView?
    init(_ value: MediaOwnedView) { self.value = value }
}
/// Subscription token owns native view callbacks and resources, not just response suppression.
final class MediaViewHub {
    static let shared = MediaViewHub()
    private let lock = NSRecursiveLock()
    private struct Owner { let emit: (String) -> Void; var views: [String: WeakMediaView] = [:] }
    private var owners: [String: Owner] = [:]
    func activate(_ owner: String, emit: @escaping (String) -> Void) {
        lock.lock(); defer { lock.unlock() }; owners[owner] = Owner(emit: emit)
    }
    func attach(owner: String, id: String, view: MediaOwnedView) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard var o = owners[owner] else { return false }
        if let prior = o.views[id]?.value, prior !== view { return false }
        o.views[id] = WeakMediaView(view); owners[owner] = o; return true
    }
    func detach(owner: String, id: String, view: MediaOwnedView) {
        lock.lock(); defer { lock.unlock() }
        if owners[owner]?.views[id]?.value === view { owners[owner]?.views.removeValue(forKey: id) }
    }
    func send(owner: String, id: String, kind: String, fields: [String: Any] = [:]) {
        lock.lock(); defer { lock.unlock() }
        guard let o = owners[owner] else { return }
        var value = fields; value["id"] = id; value["type"] = kind
        o.emit(MediaDevicePlugin.json(value))
    }
    func revoke(_ owner: String) {
        lock.lock(); let views = owners.removeValue(forKey: owner)?.views.values.compactMap { $0.value } ?? []; lock.unlock()
        let close = { views.forEach { $0.closeMediaView() } }
        if Thread.isMainThread { close() } else { DispatchQueue.main.async(execute: close) }
    }
}
