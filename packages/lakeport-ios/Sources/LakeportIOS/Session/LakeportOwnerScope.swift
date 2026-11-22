import Foundation

/// Native owner lifetime, with atomic registration/revocation and terminal admission.
/// Cancellation runs outside the lock on the closing thread. Platform contexts
/// dispatch their callbacks to the UI executor; native callers must do likewise.
public final class LakeportOwnerScope: @unchecked Sendable {
    /// Fresh native generation identity; close permanently revokes this scope.
    public let epoch = UUID()
    public final class Registration: @unchecked Sendable {
        fileprivate weak var owner: LakeportOwnerScope?
        fileprivate let id: UUID
        fileprivate init(owner: LakeportOwnerScope, id: UUID) { self.owner = owner; self.id = id }
        public var isActive: Bool { owner?.contains(id) ?? false }
        /// Exactly one local terminal outcome can win; false after revoke/unregister.
        @discardableResult public func finish() -> Bool { owner?.finish(id) ?? false }
        public func unregister() { finish() }
    }
    private let lock = NSLock()
    private var closed = false
    private var callbacks: [UUID: () -> Void] = [:]
    public init() {}
    public var isClosed: Bool { lock.lock(); defer { lock.unlock() }; return closed }
    public func register(onCancel: @escaping () -> Void) -> Registration {
        let id = UUID()
        let registration = Registration(owner: self, id: id)
        lock.lock()
        if closed { lock.unlock(); onCancel(); return registration }
        callbacks[id] = onCancel; lock.unlock(); return registration
    }
    private func contains(_ id: UUID) -> Bool { lock.lock(); defer { lock.unlock() }; return callbacks[id] != nil }
    private func finish(_ id: UUID) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return callbacks.removeValue(forKey: id) != nil
    }
    public func close() {
        lock.lock()
        if closed { lock.unlock(); return }
        closed = true
        let pending = Array(callbacks.values); callbacks.removeAll(); lock.unlock()
        for callback in pending { callback() }
    }
    deinit { close() }
}
