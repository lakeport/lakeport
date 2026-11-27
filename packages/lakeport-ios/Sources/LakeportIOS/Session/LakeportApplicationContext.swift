#if canImport(UIKit)
import Foundation
import UIKit

/// Optional native app context. It never serializes URL/token data into Lean or
/// logs, and does not replace router or push handling. Lifecycle delivery is on
/// main; owner registration/removal may originate on any native thread.
public final class LakeportApplicationContext: @unchecked Sendable {
    public static let shared = LakeportApplicationContext()
    public enum Kind: @unchecked Sendable {
        case launchURL(URL)
        case openURL(URL)
        case foreground
        case background
        case sceneConnected(String)
        case sceneDisconnected(String)
        case overflow(Int)
    }
    public struct Event: @unchecked Sendable {
        public let epoch: UUID
        public let sequence: UInt64
        public let value: Kind
    }
    private struct UncheckedHandler: @unchecked Sendable {
        let invoke: (Event) -> Void
    }
    public let epoch = UUID()
    private var sequence: UInt64 = 0
    private struct Listener {
        let token: LakeportOwnerScope.Registration
        let receive: (Event) -> Void
    }
    private weak var mountedController: UIViewController?
    private var listeners: [UUID: Listener] = [:]
    private var queued: [Event] = []
    private var dropped = 0
    public private(set) var launchURL: URL?
    public init() {}

    /// Bind an actual mounted host, never an inferred first UIApplication scene.
    public func bind(_ controller: UIViewController) { precondition(Thread.isMainThread); mountedController = controller }
    public func unbind(_ controller: UIViewController) {
        precondition(Thread.isMainThread)
        if mountedController === controller { mountedController = nil }
    }
    /// Call on main; an absent/inactive/unmounted host means unavailable.
    public func foregroundPresenter(for owner: LakeportOwnerScope) -> UIViewController? {
        precondition(Thread.isMainThread)
        return MainActor.assumeIsolated {
            guard !owner.isClosed, UIApplication.shared.applicationState == .active,
                  let controller = mountedController, let window = controller.viewIfLoaded?.window else { return nil }
            if let scene = window.windowScene, scene.activationState != .foregroundActive { return nil }
            return controller
        }
    }
    @discardableResult private func publish(_ value: Kind) -> Bool {
        precondition(Thread.isMainThread)
        guard sequence < UInt64.max else { return false }
        sequence += 1
        let event = Event(epoch: epoch, sequence: sequence, value: value)
        if queued.count == 16 { queued.removeFirst(); if dropped < Int.max { dropped += 1 } }
        queued.append(event)
        for listener in Array(listeners.values) where listener.token.isActive { listener.receive(event) }
        return true
    }
    /// Invalid/oversized URLs reject; native adapters still own origin/route policy.
    @discardableResult public func receiveURL(_ url: URL, launching: Bool = false) -> Bool {
        precondition(Thread.isMainThread)
        guard url.absoluteString.utf8.count <= 8192 else { return false }
        if launching {
            guard sequence < UInt64.max else { return false }
            launchURL = url
            return publish(.launchURL(url))
        }
        return publish(.openURL(url))
    }
    public func didBecomeActive() { publish(.foreground) }
    public func didEnterBackground() { publish(.background) }
    public func sceneConnected(_ scene: UIScene) {
        precondition(Thread.isMainThread)
        let pid = MainActor.assumeIsolated { scene.session.persistentIdentifier }
        publish(.sceneConnected(pid))
    }
    public func sceneDisconnected(_ scene: UIScene) {
        precondition(Thread.isMainThread)
        let pid = MainActor.assumeIsolated { scene.session.persistentIdentifier }
        publish(.sceneDisconnected(pid))
    }
    public func sceneOpenURLs(_ contexts: Set<UIOpenURLContext>, launching: Bool = false) {
        precondition(Thread.isMainThread)
        let urls = MainActor.assumeIsolated { contexts.map(\.url) }
        for url in urls { receiveURL(url, launching: launching) }
    }
    /// Each observer replays the bounded history, with epoch/sequence identities
    /// for caller deduplication and explicit overflow. No global first-listener wins.
    /// The returned function is idempotent. Retain/close the scope at subscription
    /// disposal; this does not invent an owner for existing unscoped pluginInvoke.
    public func observe(owner: LakeportOwnerScope, receive: @escaping (Event) -> Void) -> () -> Void {
        let id = UUID()
        let boxed = UncheckedHandler(invoke: receive)
        let token = owner.register { [weak self] in
            DispatchQueue.main.async { self?.listeners.removeValue(forKey: id) }
        }
        DispatchQueue.main.async { [weak self] in
            guard let self, token.isActive else { return }
            guard self.listeners.count < 32 else {
                if token.finish() { boxed.invoke(Event(epoch: self.epoch, sequence: 0, value: .overflow(1))) }
                return
            }
            self.listeners[id] = Listener(token: token, receive: boxed.invoke)
            let pending = self.queued
            let lost = self.dropped
            if lost > 0 && token.isActive { boxed.invoke(Event(epoch: self.epoch, sequence: 0, value: .overflow(lost))) }
            for event in pending where token.isActive { boxed.invoke(event) }
        }
        return { [weak self] in
            token.unregister()
            DispatchQueue.main.async { self?.listeners.removeValue(forKey: id) }
        }
    }
}
#endif
