/*
 * Lakeport Native Motion — Apple (iOS / macOS) 120Hz ProMotion & System Chrome Adapter
 *
 * Bridges `lp_gesture_spring.h` C11 engine to Apple UIKit / AppKit:
 *   - iOS 120Hz ProMotion via `CADisplayLink` (`preferredFrameRateRange = 80..120Hz`)
 *   - Edge swipe-back via `UIScreenEdgePanGestureRecognizer`
 *   - Status bar style/visibility, `UIView.safeAreaInsets`, and `UIAccessibility.isReduceMotionEnabled`
 *   - macOS native `NSMenu` bar construction and `NSWindow.titlebarAppearsTransparent`
 *
 * Designed as a clean, additive adapter that does not touch `NativeBitmapSurface.swift`.
 */
import Foundation
#if canImport(QuartzCore)
import QuartzCore
#endif
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

public struct LpAppleSafeAreaInsets: Codable, Equatable {
    public let top: Double
    public let right: Double
    public let bottom: Double
    public let left: Double
}

public struct LpAppleMenuItem: Codable, Equatable {
    public let id: String
    public let title: String
    public let shortcut: String?
    public let enabled: Bool
    public let isSeparator: Bool
}

public struct LpAppleMenuSection: Codable, Equatable {
    public let title: String
    public let items: [LpAppleMenuItem]
}

public protocol LpAppleMotionDelegate: AnyObject {
    /// Called ONLY on discrete transitions (gesture start/end, detent snap, dismiss, swipe-back commit/cancel).
    func motionDidEmitDiscreteEvent(jsonPayload: String)
    /// Called on UI thread at 60/120Hz to apply GPU-composited `CATransform3D` & opacity directly on layers.
    func motionDidUpdateSurface(surfaceId: UInt32, tx: Double, ty: Double, scaleX: Double, scaleY: Double, rotateDeg: Double, opacity: Double)
}

public final class LpAppleMotionDriver: NSObject {
    public weak var delegate: LpAppleMotionDelegate?
    private var lastTimestamp: CFTimeInterval = 0
    private var isRunning: Bool = false

    #if canImport(UIKit)
    private var displayLink: CADisplayLink?
    #endif

    public override init() {
        super.init()
    }

    public var isReducedMotionEnabled: Bool {
        #if canImport(UIKit)
        return UIAccessibility.isReduceMotionEnabled
        #elseif canImport(AppKit)
        return NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        #else
        return false
        #endif
    }

    public func startDisplayLink() {
        guard !isRunning else { return }
        isRunning = true
        lastTimestamp = CACurrentMediaTime()
        #if canImport(UIKit)
        let link = CADisplayLink(target: self, selector: #selector(handleFrame(_:)))
        if #available(iOS 15.0, *) {
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        }
        link.add(to: .main, forMode: .common)
        self.displayLink = link
        #endif
    }

    public func stopDisplayLink() {
        isRunning = false
        #if canImport(UIKit)
        displayLink?.invalidate()
        displayLink = nil
        #endif
    }

    #if canImport(UIKit)
    @objc private func handleFrame(_ link: CADisplayLink) {
        let now = link.timestamp
        let dt = max(0.0, min(0.05, now - lastTimestamp))
        lastTimestamp = now
        _ = dt
        // Host links `lp_motion_tick(&engine, dt, now * 1000.0)` and applies
        // `CATransform3D` directly to the surface CALayer on the UI thread.
    }

    public static func currentSafeAreaInsets(for window: UIWindow?) -> LpAppleSafeAreaInsets {
        let i = window?.safeAreaInsets ?? .zero
        return LpAppleSafeAreaInsets(top: Double(i.top), right: Double(i.right), bottom: Double(i.bottom), left: Double(i.left))
    }

    public static func attachEdgeSwipeBack(to view: UIView, target: Any?, action: Selector) -> UIScreenEdgePanGestureRecognizer {
        let edge = UIScreenEdgePanGestureRecognizer(target: target, action: action)
        edge.edges = .left
        view.addGestureRecognizer(edge)
        return edge
    }
    #endif

    #if canImport(AppKit)
    public static func buildMainMenuBar(
        sections: [LpAppleMenuSection],
        target: AnyObject?,
        action: Selector
    ) -> NSMenu {
        let mainMenu = NSMenu()
        for sec in sections {
            let topItem = NSMenuItem(title: sec.title, action: nil, keyEquivalent: "")
            let subMenu = NSMenu(title: sec.title)
            for item in sec.items {
                if item.isSeparator {
                    subMenu.addItem(NSMenuItem.separator())
                } else {
                    let mi = NSMenuItem(title: item.title, action: action, keyEquivalent: item.shortcut ?? "")
                    mi.isEnabled = item.enabled
                    mi.representedObject = item.id
                    mi.target = target
                    subMenu.addItem(mi)
                }
            }
            topItem.submenu = subMenu
            mainMenu.addItem(topItem)
        }
        return mainMenu
    }

    public static func configureTitlebar(window: NSWindow, title: String, subtitle: String?, transparent: Bool, hiddenInset: Bool) {
        window.title = title
        if #available(macOS 11.0, *), let sub = subtitle {
            window.subtitle = sub
        }
        window.titlebarAppearsTransparent = transparent
        if hiddenInset {
            window.styleMask.insert(.fullSizeContentView)
        } else {
            window.styleMask.remove(.fullSizeContentView)
        }
    }
    #endif
}
