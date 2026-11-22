#if canImport(CoreGraphics) && canImport(CoreText)
import CLakeportLP2
import CoreGraphics
import Foundation

// MARK: - iOS UIKit Gesture Disambiguation Coordinator

#if canImport(UIKit)
import UIKit

/// Coordinates surface-level UIKit gesture recognizers with clean disambiguation across
/// scroll views, pan, pinch, rotate, swipe, long-press, and interactive native controls.
///
/// Key guarantees:
/// - `UILongPressGestureRecognizer` is strictly separated from `UIPanGestureRecognizer`
///   (`minimumPressDuration = 0.5`, `allowableMovement = 10.0`) and never fires `.pan`.
/// - `shouldRecognizeSimultaneouslyWith` permits only valid simultaneous pairs (pinch +
///   rotation, orthogonal nested scroll views) instead of blanket simultaneous recognition.
/// - Touches originating inside native text inputs, buttons, or embedded `<native-view>`
///   hosts are excluded so surface gestures never hijack native control interactions.
@MainActor
internal final class NativeUIKitGestureCoordinator: NSObject, UIGestureRecognizerDelegate {
    private weak var surface: UIView?
    private let activePresentation: @MainActor () -> NativeBitmapPresentation?
    private let scrollViewsProvider: @MainActor () -> [UInt32: LakeportUIScrollView]
    private let onLongPressBegan: @MainActor (_ nodeId: UInt32, _ point: CGPoint) -> Void
    private let onRotationChanged: @MainActor (_ nodeId: UInt32, _ point: CGPoint, _ rotation: CGFloat, _ velocity: CGFloat) -> Void

    private(set) var panRecognizer: UIPanGestureRecognizer!
    private(set) var longPressRecognizer: UILongPressGestureRecognizer!
    private(set) var pinchRecognizer: UIPinchGestureRecognizer!
    private(set) var rotationRecognizer: UIRotationGestureRecognizer!
    private(set) var swipeRecognizers: [UISwipeGestureRecognizer] = []

    /// Minimum finger displacement (points) before `.pan` begins emitting gesture deltas.
    private let panMovementThreshold: CGFloat = 6.0
    private var panActivated = false
    private var panTargetNodeId: UInt32?
    private var lastPanTranslation: CGPoint = .zero
    public private(set) var isLongPressActive = false

    init(surface: UIView,
         activePresentation: @escaping @MainActor () -> NativeBitmapPresentation?,
         scrollViewsProvider: @escaping @MainActor () -> [UInt32: LakeportUIScrollView],
         onLongPressBegan: @escaping @MainActor (_ nodeId: UInt32, _ point: CGPoint) -> Void,
         onRotationChanged: @escaping @MainActor (_ nodeId: UInt32, _ point: CGPoint, _ rotation: CGFloat, _ velocity: CGFloat) -> Void = { _, _, _, _ in }) {
        self.surface = surface
        self.activePresentation = activePresentation
        self.scrollViewsProvider = scrollViewsProvider
        self.onLongPressBegan = onLongPressBegan
        self.onRotationChanged = onRotationChanged
        super.init()
        installRecognizers(on: surface)
    }

    var hasActiveGesture: Bool {
        if isLongPressActive { return true }
        let recognizers: [UIGestureRecognizer] = [panRecognizer, longPressRecognizer, pinchRecognizer, rotationRecognizer]
        return recognizers.contains { $0.state == .began || $0.state == .changed }
    }

    private func installRecognizers(on view: UIView) {
        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        pan.minimumNumberOfTouches = 1
        pan.maximumNumberOfTouches = 2
        pan.cancelsTouchesInView = false
        pan.delegate = self
        view.addGestureRecognizer(pan)
        self.panRecognizer = pan

        let longPress = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
        longPress.minimumPressDuration = 0.5
        longPress.allowableMovement = 10.0
        longPress.cancelsTouchesInView = false
        longPress.delegate = self
        view.addGestureRecognizer(longPress)
        self.longPressRecognizer = longPress

        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))
        pinch.cancelsTouchesInView = false
        pinch.delegate = self
        view.addGestureRecognizer(pinch)
        self.pinchRecognizer = pinch

        let rotation = UIRotationGestureRecognizer(target: self, action: #selector(handleRotation(_:)))
        rotation.cancelsTouchesInView = false
        rotation.delegate = self
        view.addGestureRecognizer(rotation)
        self.rotationRecognizer = rotation

        var swipes: [UISwipeGestureRecognizer] = []
        for dir: UISwipeGestureRecognizer.Direction in [.left, .right, .up, .down] {
            let swipe = UISwipeGestureRecognizer(target: self, action: #selector(handleSwipe(_:)))
            swipe.direction = dir
            swipe.cancelsTouchesInView = false
            swipe.delegate = self
            view.addGestureRecognizer(swipe)
            swipes.append(swipe)
        }
        self.swipeRecognizers = swipes
    }

    private func isInteractiveNativeControl(_ view: UIView?) -> Bool {
        var current = view
        while let v = current {
            if v === surface { return false }
            if v is UITextField || v is UITextView || v is UIButton || v is LakeportUIClipHostView {
                return true
            }
            current = v.superview
        }
        return false
    }

    private func scrollView(at point: CGPoint) -> LakeportUIScrollView? {
        var best: LakeportUIScrollView?
        var bestZ: CGFloat = -.greatestFiniteMagnitude
        for sv in scrollViewsProvider().values {
            guard !sv.isHidden, sv.frame.contains(point) else { continue }
            if sv.layer.zPosition >= bestZ {
                bestZ = sv.layer.zPosition
                best = sv
            }
        }
        return best
    }

    // MARK: - UIGestureRecognizerDelegate

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if isInteractiveNativeControl(touch.view) {
            return false
        }
        return true
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let surface, let active = activePresentation() else { return false }
        let pt = gestureRecognizer.location(in: surface)

        if gestureRecognizer === panRecognizer {
            guard let node = NativeBitmapPointer.target(active, point: pt),
                  node.id >= 0, node.id <= Int64(UInt32.max), node.enabled, node.subscribes(to: 14) else {
                return false
            }
            // Yield to an underlying UIScrollView when panning along its scrollable axis.
            if let sv = scrollView(at: pt) {
                let vel = panRecognizer.velocity(in: surface)
                let horizontalDominant = abs(vel.x) > abs(vel.y)
                if horizontalDominant && sv.allowsHorizontalScroll { return false }
                if !horizontalDominant && sv.allowsVerticalScroll { return false }
            }
            return true
        }

        if gestureRecognizer === longPressRecognizer {
            // Never trigger long press while a scroll view is actively scrolling.
            for sv in scrollViewsProvider().values where sv.isDragging || sv.isDecelerating {
                return false
            }
            guard let node = NativeBitmapPointer.target(active, point: pt),
                  node.id >= 0, node.id <= Int64(UInt32.max), node.enabled else {
                return false
            }
            return true
        }

        if gestureRecognizer === pinchRecognizer {
            guard let node = NativeBitmapPointer.target(active, point: pt),
                  node.id >= 0, node.id <= Int64(UInt32.max), node.enabled, node.subscribes(to: 15) else {
                return false
            }
            return true
        }

        if gestureRecognizer === rotationRecognizer {
            guard let node = NativeBitmapPointer.target(active, point: pt),
                  node.id >= 0, node.id <= Int64(UInt32.max), node.enabled, node.subscribes(to: 15) else {
                return false
            }
            return true
        }

        if let swipe = gestureRecognizer as? UISwipeGestureRecognizer, swipeRecognizers.contains(where: { $0 === swipe }) {
            guard let node = NativeBitmapPointer.target(active, point: pt),
                  node.id >= 0, node.id <= Int64(UInt32.max), node.enabled, node.subscribes(to: 16) else {
                return false
            }
            if let sv = scrollView(at: pt) {
                let isHorizontal = (swipe.direction == .left || swipe.direction == .right)
                if isHorizontal && sv.allowsHorizontalScroll { return false }
                if !isHorizontal && sv.allowsVerticalScroll { return false }
            }
            return true
        }

        return true
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        // 1. Pinch + rotation are the standard simultaneous two-finger transform pair.
        if (gestureRecognizer === pinchRecognizer && otherGestureRecognizer === rotationRecognizer) ||
           (gestureRecognizer === rotationRecognizer && otherGestureRecognizer === pinchRecognizer) {
            return true
        }

        // 2. Orthogonal nested scroll views (e.g. horizontal carousel inside vertical page).
        if let svA = gestureRecognizer.view as? LakeportUIScrollView,
           let svB = otherGestureRecognizer.view as? LakeportUIScrollView,
           svA !== svB {
            let aOnlyX = svA.allowsHorizontalScroll && !svA.allowsVerticalScroll
            let aOnlyY = svA.allowsVerticalScroll && !svA.allowsHorizontalScroll
            let bOnlyX = svB.allowsHorizontalScroll && !svB.allowsVerticalScroll
            let bOnlyY = svB.allowsVerticalScroll && !svB.allowsHorizontalScroll
            return (aOnlyX && bOnlyY) || (aOnlyY && bOnlyX)
        }

        // 3. Disallow conflicting pairs: long-press vs pan/scroll, pan vs scroll/pinch/swipe,
        //    swipe vs scroll/pan/long-press, and any other unvalidated simultaneous pair.
        return false
    }

    // MARK: - Gesture Handlers

    @objc private func handlePan(_ recognizer: UIPanGestureRecognizer) {
        guard let surface, let active = activePresentation() else {
            resetPanState()
            return
        }
        let pt = recognizer.location(in: surface)
        let translation = recognizer.translation(in: surface)

        switch recognizer.state {
        case .began:
            panActivated = false
            lastPanTranslation = .zero
            if let node = NativeBitmapPointer.target(active, point: pt),
               node.id >= 0, node.id <= Int64(UInt32.max), node.enabled, node.subscribes(to: 14) {
                panTargetNodeId = UInt32(node.id)
            } else {
                panTargetNodeId = nil
            }
        case .changed:
            guard let nodeId = panTargetNodeId else { return }
            if !panActivated {
                let dist = hypot(translation.x, translation.y)
                guard dist >= panMovementThreshold else { return }
                panActivated = true
            }
            let dx = translation.x - lastPanTranslation.x
            let dy = translation.y - lastPanTranslation.y
            lastPanTranslation = translation
            _ = active.events.element(
                nodeId,
                .gesture(.pan,
                         x: NativeBitmapPointer.milli(pt.x),
                         y: NativeBitmapPointer.milli(pt.y),
                         deltaX: NativeBitmapPointer.milli(dx),
                         deltaY: NativeBitmapPointer.milli(dy),
                         scale: 1000)
            )
        case .ended, .cancelled, .failed:
            if panActivated, let nodeId = panTargetNodeId {
                let dx = translation.x - lastPanTranslation.x
                let dy = translation.y - lastPanTranslation.y
                if abs(dx) > 0.01 || abs(dy) > 0.01 {
                    _ = active.events.element(
                        nodeId,
                        .gesture(.pan,
                                 x: NativeBitmapPointer.milli(pt.x),
                                 y: NativeBitmapPointer.milli(pt.y),
                                 deltaX: NativeBitmapPointer.milli(dx),
                                 deltaY: NativeBitmapPointer.milli(dy),
                                 scale: 1000)
                    )
                }
            }
            resetPanState()
        default:
            break
        }
    }

    private func resetPanState() {
        panActivated = false
        panTargetNodeId = nil
        lastPanTranslation = .zero
    }

    @objc private func handleLongPress(_ recognizer: UILongPressGestureRecognizer) {
        guard let surface else {
            isLongPressActive = false
            return
        }
        switch recognizer.state {
        case .began:
            isLongPressActive = true
            let pt = recognizer.location(in: surface)
            if let active = activePresentation(),
               let node = NativeBitmapPointer.target(active, point: pt),
               node.id >= 0, node.id <= Int64(UInt32.max), node.enabled {
                // Separate from `.pan`: cancel active click/pointer capture and notify long-press hook.
                onLongPressBegan(UInt32(node.id), pt)
            }
        case .ended, .cancelled, .failed:
            isLongPressActive = false
        default:
            break
        }
    }

    @objc private func handlePinch(_ recognizer: UIPinchGestureRecognizer) {
        guard let surface, let active = activePresentation(),
              recognizer.state == .changed || recognizer.state == .ended else { return }
        let pt = recognizer.location(in: surface)
        guard let node = NativeBitmapPointer.target(active, point: pt),
              node.id >= 0, node.id <= Int64(UInt32.max), node.enabled, node.subscribes(to: 15) else { return }
        let scaleMilli = UInt64(max(0, (Double(recognizer.scale) * 1000.0).rounded()))
        _ = active.events.element(
            UInt32(node.id),
            .gesture(.pinch,
                     x: NativeBitmapPointer.milli(pt.x),
                     y: NativeBitmapPointer.milli(pt.y),
                     deltaX: 0, deltaY: 0, scale: scaleMilli)
        )
    }

    @objc private func handleRotation(_ recognizer: UIRotationGestureRecognizer) {
        guard let surface, let active = activePresentation(),
              recognizer.state == .changed || recognizer.state == .ended else { return }
        let pt = recognizer.location(in: surface)
        guard let node = NativeBitmapPointer.target(active, point: pt),
              node.id >= 0, node.id <= Int64(UInt32.max), node.enabled else { return }
        onRotationChanged(UInt32(node.id), pt, recognizer.rotation, recognizer.velocity)
    }

    @objc private func handleSwipe(_ recognizer: UISwipeGestureRecognizer) {
        guard let surface, let active = activePresentation(), recognizer.state == .ended else { return }
        let pt = recognizer.location(in: surface)
        guard let node = NativeBitmapPointer.target(active, point: pt),
              node.id >= 0, node.id <= Int64(UInt32.max), node.enabled, node.subscribes(to: 16) else { return }
        let dx: CGFloat = recognizer.direction == .right ? 1 : (recognizer.direction == .left ? -1 : 0)
        let dy: CGFloat = recognizer.direction == .down ? 1 : (recognizer.direction == .up ? -1 : 0)
        _ = active.events.element(
            UInt32(node.id),
            .gesture(.swipe,
                     x: NativeBitmapPointer.milli(pt.x),
                     y: NativeBitmapPointer.milli(pt.y),
                     deltaX: NativeBitmapPointer.milli(dx),
                     deltaY: NativeBitmapPointer.milli(dy),
                     scale: 1000)
        )
    }
}

// MARK: - macOS AppKit Gesture Disambiguation Coordinator

#elseif canImport(AppKit)
import AppKit

/// Coordinates surface-level AppKit gesture recognizers with clean disambiguation across
/// pan, long-press (`NSPressGestureRecognizer`), trackpad magnification (pinch), and
/// rotation without delaying primary mouse button events or hijacking native controls.
@MainActor
internal final class NativeAppKitGestureCoordinator: NSObject, NSGestureRecognizerDelegate {
    private weak var surface: NSView?
    private let activePresentation: @MainActor () -> NativeBitmapPresentation?
    private let onLongPressBegan: @MainActor (_ nodeId: UInt32, _ point: CGPoint) -> Void
    private let onRotationChanged: @MainActor (_ nodeId: UInt32, _ point: CGPoint, _ rotation: CGFloat) -> Void

    private(set) var panRecognizer: NSPanGestureRecognizer!
    private(set) var pressRecognizer: NSPressGestureRecognizer!
    private(set) var magnificationRecognizer: NSMagnificationGestureRecognizer!
    private(set) var rotationRecognizer: NSRotationGestureRecognizer!

    private let panMovementThreshold: CGFloat = 6.0
    private var panActivated = false
    private var panTargetNodeId: UInt32?
    private var lastPanTranslation: NSPoint = .zero
    public private(set) var isLongPressActive = false

    init(surface: NSView,
         activePresentation: @escaping @MainActor () -> NativeBitmapPresentation?,
         onLongPressBegan: @escaping @MainActor (_ nodeId: UInt32, _ point: CGPoint) -> Void,
         onRotationChanged: @escaping @MainActor (_ nodeId: UInt32, _ point: CGPoint, _ rotation: CGFloat) -> Void = { _, _, _ in }) {
        self.surface = surface
        self.activePresentation = activePresentation
        self.onLongPressBegan = onLongPressBegan
        self.onRotationChanged = onRotationChanged
        super.init()
        installRecognizers(on: surface)
    }

    var hasActiveGesture: Bool {
        if isLongPressActive { return true }
        let recognizers: [NSGestureRecognizer] = [panRecognizer, pressRecognizer, magnificationRecognizer, rotationRecognizer]
        return recognizers.contains { $0.state == .began || $0.state == .changed }
    }

    private func installRecognizers(on view: NSView) {
        let pan = NSPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        pan.delaysPrimaryMouseButtonEvents = false
        pan.delegate = self
        view.addGestureRecognizer(pan)
        self.panRecognizer = pan

        let press = NSPressGestureRecognizer(target: self, action: #selector(handlePress(_:)))
        press.minimumPressDuration = 0.5
        press.allowableMovement = 10.0
        press.delaysPrimaryMouseButtonEvents = false
        press.delegate = self
        view.addGestureRecognizer(press)
        self.pressRecognizer = press

        let magnify = NSMagnificationGestureRecognizer(target: self, action: #selector(handleMagnification(_:)))
        magnify.delegate = self
        view.addGestureRecognizer(magnify)
        self.magnificationRecognizer = magnify

        let rotation = NSRotationGestureRecognizer(target: self, action: #selector(handleRotation(_:)))
        rotation.delegate = self
        view.addGestureRecognizer(rotation)
        self.rotationRecognizer = rotation
    }

    private func isInteractiveNativeControl(at windowPoint: NSPoint) -> Bool {
        guard let surface, let superview = surface.superview else { return false }
        let ptInSuper = superview.convert(windowPoint, from: nil)
        guard let hit = surface.hitTest(ptInSuper) else { return false }
        var current: NSView? = hit
        while let v = current {
            if v === surface { return false }
            if v is NSTextField || v is NSTextView || v is NSButton || v is LakeportNSClipHostView {
                return true
            }
            current = v.superview
        }
        return false
    }

    // MARK: - NSGestureRecognizerDelegate

    func gestureRecognizer(_ gestureRecognizer: NSGestureRecognizer, shouldAttemptToRecognizeWith event: NSEvent) -> Bool {
        if isInteractiveNativeControl(at: event.locationInWindow) {
            return false
        }
        return true
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: NSGestureRecognizer) -> Bool {
        guard let surface, let active = activePresentation() else { return false }
        let pt = gestureRecognizer.location(in: surface)

        if gestureRecognizer === panRecognizer {
            guard let node = NativeBitmapPointer.target(active, point: pt),
                  node.id >= 0, node.id <= Int64(UInt32.max), node.enabled, node.subscribes(to: 14) else {
                return false
            }
            return true
        }

        if gestureRecognizer === pressRecognizer {
            guard let node = NativeBitmapPointer.target(active, point: pt),
                  node.id >= 0, node.id <= Int64(UInt32.max), node.enabled else {
                return false
            }
            return true
        }

        if gestureRecognizer === magnificationRecognizer || gestureRecognizer === rotationRecognizer {
            guard let node = NativeBitmapPointer.target(active, point: pt),
                  node.id >= 0, node.id <= Int64(UInt32.max), node.enabled, node.subscribes(to: 15) else {
                return false
            }
            return true
        }

        return true
    }

    func gestureRecognizer(_ gestureRecognizer: NSGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith otherGestureRecognizer: NSGestureRecognizer) -> Bool {
        // Allow trackpad magnification (pinch) + rotation simultaneously; block conflicting pairs
        // such as press vs pan or pan vs magnification/rotation.
        if (gestureRecognizer === magnificationRecognizer && otherGestureRecognizer === rotationRecognizer) ||
           (gestureRecognizer === rotationRecognizer && otherGestureRecognizer === magnificationRecognizer) {
            return true
        }
        return false
    }

    // MARK: - Gesture Handlers

    @objc private func handlePan(_ recognizer: NSPanGestureRecognizer) {
        guard let surface, let active = activePresentation() else {
            resetPanState()
            return
        }
        let pt = recognizer.location(in: surface)
        let translation = recognizer.translation(in: surface)

        switch recognizer.state {
        case .began:
            panActivated = false
            lastPanTranslation = .zero
            if let node = NativeBitmapPointer.target(active, point: pt),
               node.id >= 0, node.id <= Int64(UInt32.max), node.enabled, node.subscribes(to: 14) {
                panTargetNodeId = UInt32(node.id)
            } else {
                panTargetNodeId = nil
            }
        case .changed:
            guard let nodeId = panTargetNodeId else { return }
            if !panActivated {
                let dist = hypot(translation.x, translation.y)
                guard dist >= panMovementThreshold else { return }
                panActivated = true
            }
            let dx = translation.x - lastPanTranslation.x
            let dy = translation.y - lastPanTranslation.y
            lastPanTranslation = translation
            _ = active.events.element(
                nodeId,
                .gesture(.pan,
                         x: NativeBitmapPointer.milli(pt.x),
                         y: NativeBitmapPointer.milli(pt.y),
                         deltaX: NativeBitmapPointer.milli(dx),
                         deltaY: NativeBitmapPointer.milli(dy),
                         scale: 1000)
            )
        case .ended, .cancelled, .failed:
            resetPanState()
        default:
            break
        }
    }

    private func resetPanState() {
        panActivated = false
        panTargetNodeId = nil
        lastPanTranslation = .zero
    }

    @objc private func handlePress(_ recognizer: NSPressGestureRecognizer) {
        guard let surface else {
            isLongPressActive = false
            return
        }
        switch recognizer.state {
        case .began:
            isLongPressActive = true
            let pt = recognizer.location(in: surface)
            if let active = activePresentation(),
               let node = NativeBitmapPointer.target(active, point: pt),
               node.id >= 0, node.id <= Int64(UInt32.max), node.enabled {
                onLongPressBegan(UInt32(node.id), pt)
            }
        case .ended, .cancelled, .failed:
            isLongPressActive = false
        default:
            break
        }
    }

    @objc private func handleMagnification(_ recognizer: NSMagnificationGestureRecognizer) {
        guard let surface, let active = activePresentation(),
              recognizer.state == .changed || recognizer.state == .ended else { return }
        let pt = recognizer.location(in: surface)
        guard let node = NativeBitmapPointer.target(active, point: pt),
              node.id >= 0, node.id <= Int64(UInt32.max), node.enabled, node.subscribes(to: 15) else { return }
        let scaleFactor = max(0.01, 1.0 + Double(recognizer.magnification))
        let scaleMilli = UInt64((scaleFactor * 1000.0).rounded())
        _ = active.events.element(
            UInt32(node.id),
            .gesture(.pinch,
                     x: NativeBitmapPointer.milli(pt.x),
                     y: NativeBitmapPointer.milli(pt.y),
                     deltaX: 0, deltaY: 0, scale: scaleMilli)
        )
    }

    @objc private func handleRotation(_ recognizer: NSRotationGestureRecognizer) {
        guard let surface, let active = activePresentation(),
              recognizer.state == .changed || recognizer.state == .ended else { return }
        let pt = recognizer.location(in: surface)
        guard let node = NativeBitmapPointer.target(active, point: pt),
              node.id >= 0, node.id <= Int64(UInt32.max), node.enabled else { return }
        onRotationChanged(UInt32(node.id), pt, recognizer.rotation)
    }
}
#endif
#endif
