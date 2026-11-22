#if canImport(CoreGraphics) && canImport(CoreText) && canImport(QuartzCore)
import Foundation
import QuartzCore

#if canImport(UIKit)
import UIKit

@MainActor
private final class NativeUIDisplayLinkTarget: NSObject {
    var onTick: (@MainActor (CFTimeInterval) -> Void)?

    @objc func handleTick(_ link: CADisplayLink) {
        onTick?(link.targetTimestamp)
    }
}

/// Display-synchronized iOS frame clock backed by `CADisplayLink`.
/// Runs ONLY while animations, transitions, or scroll compositing require ticks;
/// pauses automatically when idle or detached from a window, and invalidates on teardown.
@MainActor
internal final class NativeDisplayClock {
    private final class SendableDisplayLink: @unchecked Sendable {
        let link: CADisplayLink
        init(_ link: CADisplayLink) { self.link = link }
    }

    private final class LinkStorage: @unchecked Sendable {
        private let lock = NSLock()
        private var link: CADisplayLink?

        func store(_ newLink: CADisplayLink?) {
            lock.lock()
            let previous = link
            link = newLink
            lock.unlock()
            if let previous {
                if Thread.isMainThread {
                    previous.invalidate()
                } else {
                    let box = SendableDisplayLink(previous)
                    DispatchQueue.main.async { box.link.invalidate() }
                }
            }
        }

        func setPaused(_ paused: Bool) {
            lock.lock()
            let current = link
            lock.unlock()
            current?.isPaused = paused
        }

        var hasLink: Bool {
            lock.lock()
            let result = (link != nil)
            lock.unlock()
            return result
        }

        func invalidate() {
            store(nil)
        }
    }

    private let storage = LinkStorage()
    private let target = NativeUIDisplayLinkTarget()
    private var requestedActive = false
    private var suspended = false
    private var invalidated = false

    public var isRunning: Bool {
        requestedActive && !suspended && !invalidated && storage.hasLink
    }

    init(onTick: @escaping @MainActor (CFTimeInterval) -> Void) {
        self.target.onTick = onTick
    }

    deinit {
        storage.invalidate()
    }

    func attach(to view: UIView) {
        guard !invalidated else { return }
        suspended = (view.window == nil)
        syncState()
    }

    func suspend() {
        suspended = true
        storage.setPaused(true)
    }

    func setActive(_ active: Bool) {
        guard !invalidated else { return }
        requestedActive = active
        syncState()
    }

    func invalidate() {
        invalidated = true
        requestedActive = false
        target.onTick = nil
        storage.invalidate()
    }

    private func syncState() {
        guard !invalidated else { return }
        let shouldRun = requestedActive && !suspended
        if shouldRun {
            if !storage.hasLink {
                let link = CADisplayLink(target: target, selector: #selector(NativeUIDisplayLinkTarget.handleTick(_:)))
                link.add(to: .main, forMode: .common)
                storage.store(link)
            }
            storage.setPaused(false)
        } else {
            storage.setPaused(true)
        }
    }
}

#elseif canImport(AppKit)
import AppKit
import Darwin

@available(macOS 14.0, *)
@MainActor
private final class NativeMacDisplayLinkTarget: NSObject {
    var onTick: (@MainActor (CFTimeInterval) -> Void)?

    @objc func handleTick(_ link: CADisplayLink) {
        onTick?(link.targetTimestamp)
    }
}

/// Dynamic CoreVideo `CVDisplayLink` fallback for macOS 13 (and windowless hosts)
/// loaded via `dlsym` so builds against macOS 15+ SDKs stay clean under `-warnings-as-errors`.
private final class NativeCVDisplayLinkFallback: @unchecked Sendable {
    private typealias CVReturnCode = Int32
    private typealias CVLinkRef = UnsafeMutableRawPointer
    private typealias OutputCallback = @convention(c) (
        CVLinkRef?,
        UnsafeRawPointer?,
        UnsafeRawPointer?,
        UInt64,
        UnsafeMutablePointer<UInt64>?,
        UnsafeMutableRawPointer?
    ) -> CVReturnCode

    private typealias CreateActiveFn = @convention(c) (UnsafeMutablePointer<CVLinkRef?>?) -> CVReturnCode
    private typealias SetCallbackFn = @convention(c) (CVLinkRef?, OutputCallback?, UnsafeMutableRawPointer?) -> CVReturnCode
    private typealias StartFn = @convention(c) (CVLinkRef?) -> CVReturnCode
    private typealias StopFn = @convention(c) (CVLinkRef?) -> CVReturnCode
    private typealias ReleaseFn = @convention(c) (CVLinkRef?) -> Void

    private struct Symbols {
        let createActive: CreateActiveFn
        let setCallback: SetCallbackFn
        let start: StartFn
        let stop: StopFn
        let release: ReleaseFn

        static func load() -> Symbols? {
            guard let handle = dlopen("/System/Library/Frameworks/CoreVideo.framework/CoreVideo", RTLD_LAZY | RTLD_LOCAL),
                  let sCreate = dlsym(handle, "CVDisplayLinkCreateWithActiveCGDisplays"),
                  let sSetCb = dlsym(handle, "CVDisplayLinkSetOutputCallback"),
                  let sStart = dlsym(handle, "CVDisplayLinkStart"),
                  let sStop = dlsym(handle, "CVDisplayLinkStop"),
                  let sRelease = dlsym(handle, "CVDisplayLinkRelease") else {
                return nil
            }
            return Symbols(
                createActive: unsafeBitCast(sCreate, to: CreateActiveFn.self),
                setCallback: unsafeBitCast(sSetCb, to: SetCallbackFn.self),
                start: unsafeBitCast(sStart, to: StartFn.self),
                stop: unsafeBitCast(sStop, to: StopFn.self),
                release: unsafeBitCast(sRelease, to: ReleaseFn.self)
            )
        }
    }

    private let lock = NSLock()
    private let symbols: Symbols
    private var link: CVLinkRef?
    private var running = false
    private var pendingDispatch = false
    private var invalidated = false
    private var onMainTick: (@MainActor @Sendable (CFTimeInterval) -> Void)?

    init?(onMainTick: @escaping @MainActor @Sendable (CFTimeInterval) -> Void) {
        guard let symbols = Symbols.load() else { return nil }
        self.symbols = symbols
        self.onMainTick = onMainTick
        var created: CVLinkRef?
        guard symbols.createActive(&created) == 0, let link = created else {
            return nil
        }
        self.link = link
        let userInfo = Unmanaged.passUnretained(self).toOpaque()
        let status = symbols.setCallback(link, Self.outputCallback, userInfo)
        guard status == 0 else {
            symbols.release(link)
            self.link = nil
            return nil
        }
    }

    deinit {
        invalidate()
    }

    private static let outputCallback: OutputCallback = { _, _, _, _, _, userInfo in
        guard let userInfo else { return 0 }
        let box = Unmanaged<NativeCVDisplayLinkFallback>.fromOpaque(userInfo).takeUnretainedValue()
        box.scheduleMainTick()
        return 0
    }

    private func scheduleMainTick() {
        lock.lock()
        if invalidated || !running || pendingDispatch {
            lock.unlock()
            return
        }
        pendingDispatch = true
        let callback = onMainTick
        lock.unlock()

        let timestamp = CACurrentMediaTime()
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.lock.lock()
            self.pendingDispatch = false
            let stillActive = !self.invalidated && self.running
            self.lock.unlock()
            if stillActive {
                MainActor.assumeIsolated {
                    callback?(timestamp)
                }
            }
        }
    }

    func setRunning(_ shouldRun: Bool) {
        lock.lock()
        guard !invalidated, let link else {
            lock.unlock()
            return
        }
        if shouldRun == running {
            lock.unlock()
            return
        }
        running = shouldRun
        lock.unlock()
        if shouldRun {
            _ = symbols.start(link)
        } else {
            _ = symbols.stop(link)
        }
    }

    func invalidate() {
        lock.lock()
        if invalidated {
            lock.unlock()
            return
        }
        invalidated = true
        let wasRunning = running
        running = false
        onMainTick = nil
        let existing = link
        link = nil
        lock.unlock()

        if let existing {
            if wasRunning {
                _ = symbols.stop(existing)
            }
            symbols.release(existing)
        }
    }
}

/// Display-synchronized macOS frame clock using `NSView.displayLink(target:selector:)`
/// / `NSScreen.displayLink(target:selector:)` on macOS 14+ with `CVDisplayLink` fallback
/// for macOS 13. Runs ONLY while animations or scroll compositing require ticks; pauses
/// automatically when idle or detached from a window, and invalidates on teardown.
@MainActor
internal final class NativeDisplayClock {
    private final class SendableObjectBox: @unchecked Sendable {
        let object: AnyObject
        init(_ object: AnyObject) { self.object = object }
    }

    private final class LinkStorage: @unchecked Sendable {
        private let lock = NSLock()
        private var caLinkObject: AnyObject?
        private var cvFallback: NativeCVDisplayLinkFallback?

        func storeCALink(_ newLink: AnyObject?) {
            lock.lock()
            let previous = caLinkObject
            caLinkObject = newLink
            lock.unlock()
            if #available(macOS 14.0, *), let prevLink = previous as? CADisplayLink {
                if Thread.isMainThread {
                    prevLink.invalidate()
                } else {
                    let box = SendableObjectBox(prevLink)
                    DispatchQueue.main.async {
                        if let link = box.object as? CADisplayLink {
                            link.invalidate()
                        }
                    }
                }
            }
        }

        func setCALinkPaused(_ paused: Bool) {
            lock.lock()
            let current = caLinkObject
            lock.unlock()
            if #available(macOS 14.0, *), let link = current as? CADisplayLink {
                link.isPaused = paused
            }
        }

        var hasCALink: Bool {
            lock.lock()
            let result = (caLinkObject != nil)
            lock.unlock()
            return result
        }

        func storeCVFallback(_ fallback: NativeCVDisplayLinkFallback?) {
            lock.lock()
            let previous = cvFallback
            cvFallback = fallback
            lock.unlock()
            previous?.invalidate()
        }

        func setCVRunning(_ running: Bool) {
            lock.lock()
            let current = cvFallback
            lock.unlock()
            current?.setRunning(running)
        }

        var hasCVFallback: Bool {
            lock.lock()
            let result = (cvFallback != nil)
            lock.unlock()
            return result
        }

        func invalidate() {
            storeCALink(nil)
            storeCVFallback(nil)
        }
    }

    private let storage = LinkStorage()
    private var caTargetObject: AnyObject?
    private weak var boundView: NSView?
    private var onTick: (@MainActor @Sendable (CFTimeInterval) -> Void)?
    private var requestedActive = false
    private var suspended = false
    private var invalidated = false

    public var isRunning: Bool {
        requestedActive && !suspended && !invalidated && (storage.hasCALink || storage.hasCVFallback)
    }

    init(onTick: @escaping @MainActor @Sendable (CFTimeInterval) -> Void) {
        self.onTick = onTick
        if #available(macOS 14.0, *) {
            let target = NativeMacDisplayLinkTarget()
            target.onTick = onTick
            self.caTargetObject = target
        }
    }

    deinit {
        storage.invalidate()
    }

    func attach(to view: NSView) {
        guard !invalidated else { return }
        boundView = view
        let inWindow = (view.window != nil)
        suspended = !inWindow
        if inWindow {
            // Rebind display link when moving between windows/displays so refresh rate tracks the screen.
            storage.storeCALink(nil)
        }
        syncState()
    }

    func suspend() {
        suspended = true
        storage.setCALinkPaused(true)
        storage.setCVRunning(false)
    }

    func setActive(_ active: Bool) {
        guard !invalidated else { return }
        requestedActive = active
        syncState()
    }

    func invalidate() {
        invalidated = true
        requestedActive = false
        onTick = nil
        if #available(macOS 14.0, *), let target = caTargetObject as? NativeMacDisplayLinkTarget {
            target.onTick = nil
        }
        caTargetObject = nil
        storage.invalidate()
    }

    private func syncState() {
        guard !invalidated else { return }
        let shouldRun = requestedActive && !suspended
        if !shouldRun {
            storage.setCALinkPaused(true)
            storage.setCVRunning(false)
            return
        }

        if #available(macOS 14.0, *), let target = caTargetObject as? NativeMacDisplayLinkTarget {
            if !storage.hasCALink {
                let link: CADisplayLink?
                if let view = boundView, view.window != nil {
                    link = view.displayLink(target: target, selector: #selector(NativeMacDisplayLinkTarget.handleTick(_:)))
                } else {
                    link = NSScreen.main?.displayLink(target: target, selector: #selector(NativeMacDisplayLinkTarget.handleTick(_:)))
                }
                if let link {
                    link.add(to: .main, forMode: .common)
                    storage.storeCALink(link)
                }
            }
            if storage.hasCALink {
                storage.setCVRunning(false)
                storage.setCALinkPaused(false)
                return
            }
        }

        // macOS 13 fallback (or headless macOS without NSScreen.main)
        if !storage.hasCVFallback, let callback = onTick {
            if let fallback = NativeCVDisplayLinkFallback(onMainTick: callback) {
                storage.storeCVFallback(fallback)
            }
        }
        storage.setCVRunning(true)
    }
}
#endif
#endif
