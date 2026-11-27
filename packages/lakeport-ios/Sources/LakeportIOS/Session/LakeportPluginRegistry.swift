#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
import Foundation
#if canImport(UIKit)
import UIKit
public typealias LakeportPlatformView = UIView
#elseif canImport(AppKit)
import AppKit
public typealias LakeportPlatformView = NSView
#endif

#if canImport(UIKit) || canImport(AppKit)
/// One native instance, retaining the factory that created it across registry changes.
/// Callers run update/dispose on the platform UI executor. Disposal clears its
/// identity before user cleanup, so reentrant or repeated teardown is harmless.
public final class LakeportNativeViewMount {
    public let view: LakeportPlatformView
    public let registrationId: UUID
    private let updateBody: (LakeportPlatformView, String) -> Void
    private var disposeBody: ((LakeportPlatformView) -> Void)?
    private var closed = false
    init(view: LakeportPlatformView, registrationId: UUID,
         update: @escaping (LakeportPlatformView, String) -> Void,
         dispose: ((LakeportPlatformView) -> Void)?) {
        self.view = view; self.registrationId = registrationId
        updateBody = update; disposeBody = dispose
    }
    public func update(propsJson: String) { if !closed { updateBody(view, propsJson) } }
    public func dispose() {
        guard !closed else { return }
        closed = true
        let cleanup = disposeBody; disposeBody = nil
        cleanup?(view)
    }
    deinit { dispose() }
}
#endif

/// Canonical native plugin error codes matching `LakeportEffects.PluginErrorCode` (`0 .. 6`).
public enum LakeportPluginErrorCode: UInt32, Sendable {
    case unsupportedPlatform = 0
    case notImplemented = 1
    case permissionDenied = 2
    case invalidArgs = 3
    case unavailable = 4
    case cancelled = 5
    case runtimeError = 6
}

/// Structured native plugin rejection carried over Inbound tag `17` (`pluginError`).
public struct LakeportPluginError: Error, Sendable, Equatable {
    public let code: LakeportPluginErrorCode
    public let message: String

    public init(code: LakeportPluginErrorCode, message: String) {
        self.code = code
        self.message = message
    }
}

/// Protocol implemented by Apple native plugins (`iOS` UIKit + `macOS` AppKit).
public protocol LakeportNativePlugin: AnyObject {
    var pluginId: String { get }

    func invoke(
        method: String,
        payload: String,
        completion: @escaping (Result<String, LakeportPluginError>) -> Void
    )

    func subscribe(
        event: String,
        payload: String,
        emit: @escaping (String) -> Void,
        fail: @escaping (LakeportPluginError) -> Void
    ) -> (() -> Void)?
}

public extension LakeportNativePlugin {
    func subscribe(
        event: String,
        payload: String,
        emit: @escaping (String) -> Void,
        fail: @escaping (LakeportPluginError) -> Void
    ) -> (() -> Void)? {
        fail(LakeportPluginError(code: .notImplemented, message: "Unknown stream '\(event)' on \(pluginId)"))
        return nil
    }
}

/// Thread-safe process-wide registry for native plugins (`16..18`) and `<native-view>` factories (`UIView` / `NSView`).
public final class LakeportPluginRegistry: @unchecked Sendable {
    public static let shared = LakeportPluginRegistry()

    #if canImport(UIKit) || canImport(AppKit)
    private struct ViewFactory {
        let id = UUID()
        let dispose: ((LakeportPlatformView) -> Void)?
        let create: (String) -> LakeportPlatformView
        let update: (LakeportPlatformView, String) -> Void
    }
    private var viewFactories: [String: ViewFactory] = [:]
    #endif

    private let lock = NSLock()
    private var plugins: [String: LakeportNativePlugin] = [:]
    private var autolinked: Bool = false

    public init() {}

    public func register(plugin: LakeportNativePlugin) {
        lock.lock()
        plugins[plugin.pluginId] = plugin
        lock.unlock()
    }

    public func plugin(for id: String) -> LakeportNativePlugin? {
        lock.lock()
        defer { lock.unlock() }
        return plugins[id]
    }

    #if canImport(UIKit) || canImport(AppKit)
    public func registerView(
        type: String,
        create: @escaping (String) -> LakeportPlatformView,
        update: @escaping (LakeportPlatformView, String) -> Void
    ) {
        registerView(type: type, create: create, update: update, dispose: nil)
    }

    public func registerView(
        type: String,
        create: @escaping (String) -> LakeportPlatformView,
        update: @escaping (LakeportPlatformView, String) -> Void,
        dispose: ((LakeportPlatformView) -> Void)?
    ) {
        lock.lock()
        viewFactories[type] = ViewFactory(dispose: dispose, create: create, update: update)
        lock.unlock()
    }

    public func viewRegistrationId(type: String) -> UUID? {
        lock.lock(); defer { lock.unlock() }
        return viewFactories[type]?.id
    }

    public func createViewMount(type: String, propsJson: String) -> LakeportNativeViewMount? {
        lock.lock(); let factory = viewFactories[type]; lock.unlock()
        guard let factory = factory else { return nil }
        return LakeportNativeViewMount(view: factory.create(propsJson), registrationId: factory.id,
                                       update: factory.update, dispose: factory.dispose)
    }

    public func hasView(type: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return viewFactories[type] != nil
    }

    public func createView(type: String, propsJson: String) -> LakeportPlatformView? {
        let factory: ViewFactory? = {
            lock.lock()
            defer { lock.unlock() }
            return viewFactories[type]
        }()
        return factory?.create(propsJson)
    }

    public func updateView(type: String, view: LakeportPlatformView, propsJson: String) {
        let factory: ViewFactory? = {
            lock.lock()
            defer { lock.unlock() }
            return viewFactories[type]
        }()
        factory?.update(view, propsJson)
    }
    #endif

    public func resetForTesting() {
        lock.lock()
        plugins.removeAll()
        #if canImport(UIKit) || canImport(AppKit)
        viewFactories.removeAll()
        #endif
        autolinked = false
        lock.unlock()
    }

    /// Invokes `@_cdecl("lakeport_autolink_register_plugins")` once per process if linked into the host binary.
    public func ensureAutolinked() {
        lock.lock()
        if autolinked {
            lock.unlock()
            return
        }
        autolinked = true
        lock.unlock()

        #if canImport(Darwin)
        let rtldDefault = UnsafeMutableRawPointer(bitPattern: -2)
        #else
        let rtldDefault: UnsafeMutableRawPointer? = nil
        #endif
        if let sym = dlsym(rtldDefault, "lakeport_autolink_register_plugins") {
            typealias RegisterFn = @convention(c) () -> Void
            let fn = unsafeBitCast(sym, to: RegisterFn.self)
            fn()
        }
    }
}
