import Foundation

/// Optional app-owned push sink. Platform callbacks remain trusted inputs.
/// Pending launch/tap payloads are retained until the plugin subscribes, bounded at 16.
public enum LakeportPushEvents {
    nonisolated(unsafe) public static var notificationRoute: (([AnyHashable: Any]) -> URL?)?
    nonisolated(unsafe) private static var queued: [(String, [String: Any])] = []
    nonisolated(unsafe) private static var listeners: [UUID: (String, [String: Any]) -> Void] = [:]
    public static func send(_ kind: String, _ value: [String: Any]) {
        precondition(Thread.isMainThread)
        if listeners.isEmpty { if queued.count == 16 { queued.removeFirst() }; queued.append((kind, value)) }
        else { for f in Array(listeners.values) { f(kind, value) } }
    }
    public static func subscribe(_ callback: @escaping (String, [String: Any]) -> Void) -> () -> Void {
        precondition(Thread.isMainThread)
        let id = UUID(); listeners[id] = callback
        let pending = queued; queued.removeAll()
        for (kind, payload) in pending { callback(kind, payload) }
        return { precondition(Thread.isMainThread); listeners.removeValue(forKey: id) }
    }
}
