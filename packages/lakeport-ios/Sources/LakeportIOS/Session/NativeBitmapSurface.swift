#if canImport(CoreGraphics) && canImport(CoreText)
import CLakeportLP2
import CoreGraphics
import CoreText
import Foundation
import QuartzCore

// MARK: - iOS Hybrid UIKit Surface

#if canImport(UIKit)
import UIKit

/// Hybrid canonical-frame UIKit surface: ABI5 C11 CSS/layout + CoreGraphics paint
/// with GPU CoreAnimation scroll-offset compositing, `CADisplayLink` frame clock
/// (active only during animations/transitions/scroll refresh), disambiguated UIKit
/// gesture recognition, keyed native controls (`UITextField`, `UITextView`, `UIScrollView`,
/// `UIButton`, per-instance `<native-view>`), keyboard avoidance, `safeAreaInsets`
/// propagation, and unified VoiceOver accessibility.
@MainActor
public final class NativeUIKitSurface: UIView, NativeInteractiveStateHost, UITextFieldDelegate, UITextViewDelegate, UIScrollViewDelegate {
    public weak var session: NativeRuntimeSession?
    public private(set) var viewport: NativeViewport
    public let viewRegistry: NativeAppleViewRegistry
    public var onSafeAreaInsetsChanged: (@MainActor (UIEdgeInsets) -> Void)?
    public var onLongPress: (@MainActor (_ nodeId: UInt32, _ point: CGPoint) -> Void)?
    public var onRotation: (@MainActor (_ nodeId: UInt32, _ point: CGPoint, _ rotation: CGFloat, _ velocity: CGFloat) -> Void)?

    private let text: NativeCoreTextBackend
    private let rasterizer = NativeBitmapRasterizer()
    private var displayClock: NativeDisplayClock!
    private var gestureCoordinator: NativeUIKitGestureCoordinator!
    private var pendingViewport: NativeViewport?
    private var active: NativeBitmapPresentation?
    private var gesture: NativeBitmapGesture?
    private var activeTouchIds: [ObjectIdentifier: UInt64] = [:]
    private var nextPointer: UInt64 = 1

    // Hybrid layer/view hosts keyed by ABI5 node ID
    private let scrollLayerHost = LakeportUIPassThroughView()
    private let controlsLayerHost = LakeportUIPassThroughView()
    private var scrollViews: [UInt32: LakeportUIScrollView] = [:]
    private var textFields: [UInt32: LakeportUITextField] = [:]
    private var textViews: [UInt32: LakeportUITextView] = [:]
    private var inputHosts: [UInt32: LakeportUIClipHostView] = [:]
    private var errorLabels: [UInt32: (host: LakeportUIClipHostView, label: UILabel)] = [:]
    private var buttons: [UInt32: LakeportUIButton] = [:]
    private var buttonHosts: [UInt32: LakeportUIClipHostView] = [:]
    private var nativeViewHosts: [UInt32: (host: LakeportUIClipHostView, view: UIView, viewType: String)] = [:]
    private var mountedNativeIds: Set<UInt32> = []
    private var pendingNativeMountSync = false

    private var focusedNodeId: Int64 = -1
    private var activeNodeId: Int64 = -1
    private var isRestoringFocus = false
    private var keyboardHeight: CGFloat = 0
    private var keyboardShiftY: CGFloat = 0

    public var hasActiveInputComposition: Bool {
        for field in textFields.values where field.activeComposition || field.markedTextRange != nil { return true }
        for tv in textViews.values where tv.activeComposition || tv.markedTextRange != nil { return true }
        return false
    }

    public var hasTransientInteraction: Bool {
        if gesture != nil || !activeTouchIds.isEmpty || gestureCoordinator.hasActiveGesture { return true }
        if hasActiveInputComposition { return true }
        for sv in scrollViews.values where sv.isTracking || sv.isDragging || sv.isDecelerating { return true }
        return false
    }

    public init(viewport: NativeViewport,
                text: NativeCoreTextBackend,
                viewRegistry: NativeAppleViewRegistry = NativeAppleViewRegistry()) {
        self.viewport = viewport
        self.text = text
        self.viewRegistry = viewRegistry
        super.init(frame: CGRect(x: 0, y: 0, width: CGFloat(viewport.width), height: CGFloat(viewport.height)))
        isOpaque = false
        clipsToBounds = true
        isMultipleTouchEnabled = true
        // UIView.layer has contentsAreFlipped == true while CALayer.contentsGravity
        // uses unflipped Y-up names, so .bottomLeft anchors the CGImage to top-left.
        layer.contentsGravity = .bottomLeft

        scrollLayerHost.frame = bounds
        scrollLayerHost.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        scrollLayerHost.backgroundColor = .clear
        scrollLayerHost.isOpaque = false
        addSubview(scrollLayerHost)

        controlsLayerHost.frame = bounds
        controlsLayerHost.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        controlsLayerHost.backgroundColor = .clear
        controlsLayerHost.isOpaque = false
        addSubview(controlsLayerHost)

        self.displayClock = NativeDisplayClock { [weak self] timestamp in
            self?.handleDisplayTick(timestamp: timestamp)
        }
        self.gestureCoordinator = NativeUIKitGestureCoordinator(
            surface: self,
            activePresentation: { [weak self] in self?.active },
            scrollViewsProvider: { [weak self] in self?.scrollViews ?? [:] },
            onLongPressBegan: { [weak self] nodeId, point in
                self?.handleLongPressBegan(nodeId: nodeId, point: point)
            },
            onRotationChanged: { [weak self] nodeId, point, rotation, velocity in
                self?.onRotation?(nodeId, point, rotation, velocity)
            }
        )
        installKeyboardObservers()
    }

    @available(*, unavailable) public required init?(coder: NSCoder) { fatalError("use init(viewport:text:viewRegistry:)") }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            displayClock.suspend()
        } else {
            displayClock.attach(to: self)
            updateDisplayClockActivity()
        }
    }

    public override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        onSafeAreaInsetsChanged?(safeAreaInsets)
    }

    // MARK: - DisplayLink Frame Clock

    private var shouldRunDisplayClock: Bool {
        guard let session, session.isStarted, !session.isClosed else { return false }
        if active?.bitmap.assets.frame.animationsRunning == true { return true }
        if rasterizer.hasPendingWork { return true }
        return false
    }

    private func updateDisplayClockActivity() {
        displayClock.setActive(shouldRunDisplayClock)
    }

    private func handleDisplayTick(timestamp: CFTimeInterval) {
        guard let session, session.isStarted, !session.isClosed else {
            displayClock.setActive(false)
            return
        }
        let animating = active?.bitmap.assets.frame.animationsRunning == true
        let (shouldScrollRelayout, didSettle) = rasterizer.consumeTickRefresh(timestamp: timestamp)

        var publishedViaScrollEvent = false
        if animating || shouldScrollRelayout || didSettle {
            publishedViaScrollEvent = flushPendingScrollEvents()
        }

        if (animating || shouldScrollRelayout) && !publishedViaScrollEvent {
            try? session.relayoutInteraction()
        }
        if didSettle {
            rasterizer.clearScrollComposites()
            applyActiveScrollDeltasToOverlays()
        }
        updateDisplayClockActivity()
    }

    @discardableResult
    private func flushPendingScrollEvents() -> Bool {
        let events = rasterizer.drainPendingScrollEvents()
        guard !events.isEmpty else { return false }
        var published = false
        for ev in events {
            guard let active,
                  let node = active.bitmap.assets.frame.node(Int64(ev.nodeId)),
                  node.subscribes(to: 9) else { continue }
            if active.events.element(
                ev.nodeId,
                .scroll(
                    x: NativeBitmapPointer.milli(CGFloat(ev.x)),
                    y: NativeBitmapPointer.milli(CGFloat(ev.y)),
                    deltaX: NativeBitmapPointer.milli(CGFloat(ev.deltaX)),
                    deltaY: NativeBitmapPointer.milli(CGFloat(ev.deltaY))
                )
            ) {
                published = true
            }
        }
        return published
    }

    // MARK: - Keyboard Avoidance

    private func installKeyboardObservers() {
        NotificationCenter.default.addObserver(
            self, selector: #selector(handleKeyboardWillChangeFrame(_:)),
            name: UIResponder.keyboardWillChangeFrameNotification, object: nil
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(handleKeyboardWillHide(_:)),
            name: UIResponder.keyboardWillHideNotification, object: nil
        )
    }

    @objc private func handleKeyboardWillChangeFrame(_ note: Notification) {
        guard let info = note.userInfo,
              let endRectValue = info[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue else { return }
        let endRectInWindow = endRectValue.cgRectValue
        let localRect = convert(endRectInWindow, from: nil)
        let overlap = max(0, bounds.maxY - localRect.minY)
        keyboardHeight = overlap
        let duration = (info[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double) ?? 0.25
        updateKeyboardAvoidance(duration: duration)
    }

    @objc private func handleKeyboardWillHide(_ note: Notification) {
        keyboardHeight = 0
        let duration = (note.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double) ?? 0.25
        updateKeyboardAvoidance(duration: duration)
    }

    private func updateKeyboardAvoidance(duration: Double) {
        var desiredShift: CGFloat = 0
        if keyboardHeight > 0 && focusedNodeId >= 0, let host = inputHosts[UInt32(focusedNodeId)] {
            let inputBottom = host.frame.minY + host.contentView.frame.maxY + 16
            let visibleBottom = bounds.height - keyboardHeight
            if inputBottom > visibleBottom {
                desiredShift = -(inputBottom - visibleBottom)
            }
        }
        guard abs(desiredShift - keyboardShiftY) > 0.5 else { return }
        keyboardShiftY = desiredShift
        UIView.animate(withDuration: max(0.05, duration)) {
            self.transform = desiredShift == 0 ? .identity : CGAffineTransform(translationX: 0, y: desiredShift)
        }
    }

    // MARK: - NativePresentationHost

    public func prepare(frame: NativeFrame, events: NativeEventSink) throws -> any NativePreparedPresentation {
        let assets = try NativePaintAssets(frame: frame, viewport: pendingViewport ?? viewport, text: text)
        let bitmap = try NativeCoreGraphicsFrame(assets: assets, nativeInputControls: true, nativeViewAdopter: true)
        let snapshot = NativeHybridSceneSnapshot(assets: assets)
        return NativeBitmapPresentation(
            bitmap: bitmap,
            events: events,
            snapshot: snapshot,
            publish: { [weak self] in self?.publish($0) },
            retire: { [weak self] in self?.retire($0) }
        )
    }

    public func replaceViewport(_ value: NativeViewport) throws {
        guard let session, pendingViewport == nil else {
            throw NativeRuntimeClient.Failure("surface viewport owner/reentry refused")
        }
        pendingViewport = value
        defer { pendingViewport = nil }
        try session.updateViewport(value)
    }

    // MARK: - NativeInteractiveStateHost (HMR Keyed Rebind, Draft & Selection Handoff)

    private static func clampUTF16Range(_ span: NativeSelectionSpan, in text: String) -> NSRange {
        let ns = text as NSString
        let total = ns.length
        var loc = max(0, min(span.location, total))
        if loc > 0 && loc < total {
            let cu = ns.character(at: loc)
            let prev = ns.character(at: loc - 1)
            if (0xDC00...0xDFFF).contains(cu) && (0xD800...0xDBFF).contains(prev) {
                loc -= 1
            }
        }
        var end = max(loc, min(span.location + max(0, span.length), total))
        if end > loc && end < total {
            let cu = ns.character(at: end)
            let prev = ns.character(at: end - 1)
            if (0xDC00...0xDFFF).contains(cu) && (0xD800...0xDBFF).contains(prev) {
                end -= 1
            }
        }
        return NSRange(location: loc, length: max(0, end - loc))
    }

    public func captureLiveControlTexts(frame: NativeFrame?) -> [UInt32: String] {
        var result: [UInt32: String] = [:]
        for (id, field) in textFields {
            result[id] = field.text ?? ""
        }
        for (id, tv) in textViews {
            result[id] = tv.text ?? ""
        }
        return result
    }

    public func captureInteractiveState(frame: NativeFrame?) -> NativeInteractiveSnapshot {
        let currentFrame = frame ?? active?.bitmap.assets.frame
        var effFocusId = focusedNodeId
        for (id, field) in textFields where field.isFirstResponder {
            effFocusId = Int64(id)
            break
        }
        for (id, tv) in textViews where tv.isFirstResponder {
            effFocusId = Int64(id)
            break
        }
        let focusedNode = (effFocusId >= 0) ? currentFrame?.node(effFocusId) : nil
        let focusedKey = focusedNode?.uniqueHmrKey ?? focusedNode?.stableHmrKey

        var selStart: Int?
        var selEnd: Int?
        var selByKey: [String: NativeSelectionSpan] = [:]
        var selById: [Int64: NativeSelectionSpan] = [:]

        for (id, field) in textFields {
            if let range = field.selectedTextRange {
                let s = field.offset(from: field.beginningOfDocument, to: range.start)
                let e = field.offset(from: field.beginningOfDocument, to: range.end)
                let span = NativeSelectionSpan(location: min(s, e), length: max(0, abs(e - s)))
                if let key = currentFrame?.node(Int64(id))?.uniqueHmrKey {
                    selByKey[key] = span
                } else {
                    selById[Int64(id)] = span
                }
                if Int64(id) == effFocusId {
                    selStart = min(s, e)
                    selEnd = max(s, e)
                }
            }
        }
        for (id, tv) in textViews {
            let r = tv.selectedRange
            let span = NativeSelectionSpan(location: r.location, length: r.length)
            if let key = currentFrame?.node(Int64(id))?.uniqueHmrKey {
                selByKey[key] = span
            } else {
                selById[Int64(id)] = span
            }
            if Int64(id) == effFocusId {
                selStart = r.location
                selEnd = r.location + r.length
            }
        }

        var scrollsByKey: [String: NativeScrollOffset] = [:]
        var scrollsById: [Int64: NativeScrollOffset] = [:]
        for (id, sv) in scrollViews {
            let off = NativeScrollOffset(x: Float(sv.contentOffset.x), y: Float(sv.contentOffset.y))
            if let node = currentFrame?.node(Int64(id)) {
                if let skey = node.stableHmrKey { scrollsByKey[skey] = off }
                if let ukey = node.uniqueHmrKey { scrollsByKey[ukey] = off }
                if node.stableHmrKey == nil && node.uniqueHmrKey == nil {
                    scrollsById[Int64(id)] = off
                }
            } else {
                scrollsById[Int64(id)] = off
            }
        }

        return NativeInteractiveSnapshot(
            focusedNodeKey: focusedKey,
            focusedNodeId: effFocusId >= 0 ? effFocusId : nil,
            selectionStart: selStart,
            selectionEnd: selEnd,
            selectionRangesByKey: selByKey,
            selectionRangesById: selById,
            scrollOffsetsByKey: scrollsByKey,
            scrollOffsetsById: scrollsById
        )
    }

    public func rebindControlsForReplacement(from oldFrame: NativeFrame?, to newFrame: NativeFrame) {
        guard let oldFrame else { return }
        var newNodesByKey: [String: NativeFrameNode] = [:]
        for n in newFrame.allNodes {
            if let k = n.uniqueHmrKey { newNodesByKey[k] = n }
        }

        func mapNodeId(_ oldId: UInt32) -> NativeFrameNode? {
            guard let oldNode = oldFrame.node(Int64(oldId)) else { return nil }
            if let key = oldNode.uniqueHmrKey {
                guard let cand = newNodesByKey[key], cand.kind == oldNode.kind,
                      cand.id >= 0, cand.id <= Int64(UInt32.max) else { return nil }
                return cand
            }
            return nil
        }

        // 1. Rebind <native-view> UIView hosts in-place.
        var nextNativeViewHosts: [UInt32: (host: LakeportUIClipHostView, view: UIView, viewType: String)] = [:]
        var nextMountedNativeIds = Set<UInt32>()
        for (oldId, entry) in nativeViewHosts {
            if let cand = mapNodeId(oldId), cand.nativeViewType == entry.viewType,
               nextNativeViewHosts[UInt32(cand.id)] == nil {
                let newId = UInt32(cand.id)
                nextNativeViewHosts[newId] = entry
                if mountedNativeIds.contains(oldId) {
                    nextMountedNativeIds.insert(newId)
                }
            } else {
                entry.host.removeFromSuperview()
            }
        }
        nativeViewHosts = nextNativeViewHosts
        mountedNativeIds = nextMountedNativeIds

        // 2. Rebind UIKit text inputs & error labels.
        var nextInputHosts: [UInt32: LakeportUIClipHostView] = [:]
        var nextTextFields: [UInt32: LakeportUITextField] = [:]
        var nextTextViews: [UInt32: LakeportUITextView] = [:]
        var nextErrorLabels: [UInt32: (host: LakeportUIClipHostView, label: UILabel)] = [:]

        for (oldId, host) in inputHosts {
            guard let oldNode = oldFrame.node(Int64(oldId)),
                  let cand = mapNodeId(oldId),
                  cand.isMultiline == oldNode.isMultiline else {
                host.removeFromSuperview()
                if let err = errorLabels[oldId] { err.host.removeFromSuperview() }
                continue
            }
            let newId = UInt32(cand.id)
            guard nextInputHosts[newId] == nil else {
                host.removeFromSuperview()
                if let err = errorLabels[oldId] { err.host.removeFromSuperview() }
                continue
            }
            if cand.isMultiline {
                if let tv = textViews[oldId] {
                    tv.nodeId = newId
                    nextInputHosts[newId] = host
                    nextTextViews[newId] = tv
                } else {
                    host.removeFromSuperview()
                }
            } else if let field = textFields[oldId] {
                field.nodeId = newId
                nextInputHosts[newId] = host
                nextTextFields[newId] = field
            } else {
                host.removeFromSuperview()
            }
            if nextInputHosts[newId] != nil, let err = errorLabels[oldId] {
                nextErrorLabels[newId] = err
            } else if let err = errorLabels[oldId] {
                err.host.removeFromSuperview()
            }
        }
        for (oldId, err) in errorLabels where inputHosts[oldId] == nil {
            err.host.removeFromSuperview()
        }
        inputHosts = nextInputHosts
        textFields = nextTextFields
        textViews = nextTextViews
        errorLabels = nextErrorLabels

        // 3. Rebind UIScrollViews & UIButtons.
        var nextScrollViews: [UInt32: LakeportUIScrollView] = [:]
        for (oldId, sv) in scrollViews {
            if let cand = mapNodeId(oldId), (cand.userScrollX || cand.userScrollY),
               nextScrollViews[UInt32(cand.id)] == nil {
                let newId = UInt32(cand.id)
                sv.nodeId = newId
                nextScrollViews[newId] = sv
            } else {
                sv.removeFromSuperview()
            }
        }
        scrollViews = nextScrollViews

        var nextButtonHosts: [UInt32: LakeportUIClipHostView] = [:]
        var nextButtons: [UInt32: LakeportUIButton] = [:]
        for (oldId, host) in buttonHosts {
            if let cand = mapNodeId(oldId), let btn = buttons[oldId],
               nextButtonHosts[UInt32(cand.id)] == nil {
                let newId = UInt32(cand.id)
                btn.nodeId = newId
                nextButtonHosts[newId] = host
                nextButtons[newId] = btn
            } else {
                host.removeFromSuperview()
            }
        }
        buttonHosts = nextButtonHosts
        buttons = nextButtons

        if focusedNodeId >= 0, focusedNodeId <= Int64(UInt32.max) {
            focusedNodeId = mapNodeId(UInt32(focusedNodeId))?.id ?? -1
        }
        activeNodeId = -1
    }

    public func restoreInteractiveState(_ snapshot: NativeInteractiveSnapshot, frame: NativeFrame) {
        var resolvedFocusId: Int64 = -1
        if let fkey = snapshot.focusedNodeKey {
            if let match = frame.allNodes.first(where: { $0.uniqueHmrKey == fkey || $0.stableHmrKey == fkey }) {
                resolvedFocusId = match.id
            }
        } else if let fid = snapshot.focusedNodeId, let match = frame.node(fid), match.uniqueHmrKey == nil {
            resolvedFocusId = match.id
        }

        if resolvedFocusId >= 0 && resolvedFocusId <= Int64(UInt32.max) {
            let uid = UInt32(resolvedFocusId)
            focusedNodeId = resolvedFocusId
            isRestoringFocus = true
            defer { isRestoringFocus = false }
            if let tv = textViews[uid], window != nil, !tv.isFirstResponder {
                _ = tv.becomeFirstResponder()
            } else if let field = textFields[uid], window != nil, !field.isFirstResponder {
                _ = field.becomeFirstResponder()
            }
        }

        for node in frame.allNodes where node.kind == LP_LN_INPUT.rawValue && node.id >= 0 && node.id <= Int64(UInt32.max) {
            let uid = UInt32(node.id)
            let span: NativeSelectionSpan?
            if let ukey = node.uniqueHmrKey, let byKey = snapshot.selectionRangesByKey[ukey] {
                span = byKey
            } else if let byId = snapshot.selectionRangesById[node.id] {
                span = byId
            } else if node.id == resolvedFocusId, let s = snapshot.selectionStart {
                let e = snapshot.selectionEnd ?? s
                span = NativeSelectionSpan(location: min(s, e), length: abs(e - s))
            } else {
                span = nil
            }
            guard let span else { continue }
            if let tv = textViews[uid] {
                tv.selectedRange = Self.clampUTF16Range(span, in: tv.text ?? "")
            } else if let field = textFields[uid] {
                let clamped = Self.clampUTF16Range(span, in: field.text ?? "")
                if let s = field.position(from: field.beginningOfDocument, offset: clamped.location),
                   let e = field.position(from: field.beginningOfDocument, offset: clamped.location + clamped.length) {
                    field.selectedTextRange = field.textRange(from: s, to: e)
                }
            }
        }
    }

    private func publish(_ value: NativeBitmapPresentation) {
        active = value
        viewport = value.bitmap.assets.viewport
        if let gesture,
           value.bitmap.assets.frame.epoch != gesture.epoch || value.bitmap.assets.frame.node(Int64(gesture.serial)) == nil {
            self.gesture = nil
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        rasterizer.commitPresentation(value, on: layer)
        reconcileHybridControls(presentation: value)
        if rasterizer.hasActiveScrollComposite {
            applyActiveScrollDeltasToOverlays()
        }
        CATransaction.commit()
        updateDisplayClockActivity()
    }

    private func retire(_ value: NativeBitmapPresentation) {
        if active === value {
            active = nil
            displayClock.setActive(false)
            rasterizer.reset(on: layer)
            accessibilityElements = nil
            gesture = nil
            activeTouchIds.removeAll()
            clearAllMountedControls()
        }
    }

    private func clearAllMountedControls() {
        for v in scrollViews.values { v.removeFromSuperview() }
        scrollViews.removeAll()
        for v in inputHosts.values { v.removeFromSuperview() }
        inputHosts.removeAll()
        textFields.removeAll()
        textViews.removeAll()
        for entry in errorLabels.values { entry.host.removeFromSuperview() }
        errorLabels.removeAll()
        for v in buttonHosts.values { v.removeFromSuperview() }
        buttonHosts.removeAll()
        buttons.removeAll()
        for entry in nativeViewHosts.values { entry.host.removeFromSuperview() }
        nativeViewHosts.removeAll()
        mountedNativeIds.removeAll()
    }

    private func applyActiveScrollDeltasToOverlays() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for host in inputHosts.values where !host.enclosingScrollIds.isEmpty {
            host.applyScrollDelta(rasterizer.cumulativeScrollDelta(for: host.enclosingScrollIds))
        }
        for entry in errorLabels.values where !entry.host.enclosingScrollIds.isEmpty {
            entry.host.applyScrollDelta(rasterizer.cumulativeScrollDelta(for: entry.host.enclosingScrollIds))
        }
        for host in buttonHosts.values where !host.enclosingScrollIds.isEmpty {
            host.applyScrollDelta(rasterizer.cumulativeScrollDelta(for: host.enclosingScrollIds))
        }
        for entry in nativeViewHosts.values where !entry.host.enclosingScrollIds.isEmpty {
            entry.host.applyScrollDelta(rasterizer.cumulativeScrollDelta(for: entry.host.enclosingScrollIds))
        }
        CATransaction.commit()
    }

    private func reconcileHybridControls(presentation: NativeBitmapPresentation) {
        let snap = presentation.snapshot

        // 1. Scroll views (real UIScrollView with 120Hz rubber-band physics & momentum)
        var liveScrollIds = Set<UInt32>()
        for desc in snap.scrolls {
            liveScrollIds.insert(desc.nodeId)
            let sv: LakeportUIScrollView
            if let existing = scrollViews[desc.nodeId] {
                sv = existing
            } else {
                sv = LakeportUIScrollView(nodeId: desc.nodeId)
                sv.delegate = self
                scrollLayerHost.addSubview(sv)
                scrollViews[desc.nodeId] = sv
            }
            let visibleFrame = desc.frame.intersection(desc.clipRect)
            sv.frame = visibleFrame.isNull ? .zero : visibleFrame
            sv.layer.zPosition = CGFloat(desc.order)
            sv.allowsHorizontalScroll = desc.userScrollX
            sv.allowsVerticalScroll = desc.userScrollY
            sv.alwaysBounceVertical = desc.userScrollY
            sv.alwaysBounceHorizontal = desc.userScrollX
            sv.showsVerticalScrollIndicator = desc.userScrollY
            sv.showsHorizontalScrollIndicator = desc.userScrollX
            sv.scrollsToTop = desc.userScrollY
            if sv.contentSize != desc.contentSize {
                sv.contentSize = desc.contentSize
            }
            if !sv.isTracking && !sv.isDragging && !sv.isDecelerating {
                if abs(sv.contentOffset.x - desc.scrollOffset.x) > 0.5 || abs(sv.contentOffset.y - desc.scrollOffset.y) > 0.5 {
                    sv.isSyncingOffset = true
                    sv.setContentOffset(desc.scrollOffset, animated: false)
                    sv.isSyncingOffset = false
                }
            }
        }
        for (id, sv) in scrollViews where !liveScrollIds.contains(id) {
            sv.removeFromSuperview()
            scrollViews.removeValue(forKey: id)
        }

        // 2. Native inputs (UITextField / UITextView + error UILabel)
        var liveInputIds = Set<UInt32>()
        var liveErrorIds = Set<UInt32>()
        for desc in snap.inputs {
            liveInputIds.insert(desc.nodeId)
            let host: LakeportUIClipHostView
            if let existing = inputHosts[desc.nodeId] {
                host = existing
            } else {
                host = LakeportUIClipHostView(frame: desc.clipRect)
                controlsLayerHost.addSubview(host)
                inputHosts[desc.nodeId] = host
            }
            let inputInsets = UIEdgeInsets(
                top: max(0, desc.contentFrame.minY - desc.boxFrame.minY),
                left: max(0, desc.contentFrame.minX - desc.boxFrame.minX),
                bottom: max(0, desc.boxFrame.maxY - desc.contentFrame.maxY),
                right: max(0, desc.boxFrame.maxX - desc.contentFrame.maxX)
            )
            host.apply(clipRect: desc.clipRect, contentFrame: desc.boxFrame, world: desc.world,
                       opacity: desc.opacity, radii: desc.radii, zOrder: desc.order + 1000,
                       enclosingScrollIds: desc.enclosingScrollIds)

            let font = uiFont(size: desc.fontSize, weight: desc.fontWeight, italic: desc.italic)
            let fgColor = uiColor(argb: desc.textColorARGB)
            let phColor = uiColor(argb: desc.placeholderColorARGB)
            let tint = (desc.caretColorARGB >> 24) > 0 ? uiColor(argb: desc.caretColorARGB) : fgColor
            let align = uiTextAlignment(desc.textAlign)

            if desc.isMultiline {
                if let oldField = textFields.removeValue(forKey: desc.nodeId) { oldField.removeFromSuperview() }
                let tv: LakeportUITextView
                if let existing = textViews[desc.nodeId] {
                    tv = existing
                } else {
                    tv = LakeportUITextView(nodeId: desc.nodeId)
                    tv.delegate = self
                    host.contentView.addSubview(tv)
                    textViews[desc.nodeId] = tv
                }
                tv.frame = host.contentView.bounds
                tv.textContainerInset = inputInsets
                tv.font = font
                tv.textColor = fgColor
                tv.tintColor = tint
                tv.textAlignment = align
                tv.isEditable = desc.enabled && !desc.readOnly
                tv.isSelectable = true
                tv.maxLength = desc.maxLength
                tv.isReadOnly = desc.readOnly
                tv.dataSubmit = desc.dataSubmit
                tv.textContentType = uiContentType(for: desc.autocomplete)
                applyUITextInputTraits(tv, desc: desc)
                tv.accessibilityLabel = desc.semanticLabel ?? (desc.placeholderText.isEmpty ? "Text area" : desc.placeholderText)
                tv.accessibilityIdentifier = desc.testId
                tv.accessibilityValue = desc.rawText
                tv.placeholderLabel.text = desc.placeholderText
                tv.placeholderLabel.font = font
                tv.placeholderLabel.textColor = phColor
                tv.placeholderLabel.textAlignment = align
                tv.setNeedsLayout()

                if tv.markedTextRange == nil && !tv.activeComposition && tv.text != desc.rawText {
                    let savedRange = tv.selectedRange
                    tv.isSyncing = true
                    tv.text = desc.rawText
                    if tv.isFirstResponder {
                        let utf16Len = (desc.rawText as NSString).length
                        let loc = min(savedRange.location, utf16Len)
                        let len = min(savedRange.length, max(0, utf16Len - loc))
                        tv.selectedRange = NSRange(location: loc, length: len)
                    }
                    tv.lastObservedText = desc.rawText
                    tv.isSyncing = false
                }
                tv.updatePlaceholderVisibility()
            } else {
                if let oldTv = textViews.removeValue(forKey: desc.nodeId) { oldTv.removeFromSuperview() }
                let field: LakeportUITextField
                if let existing = textFields[desc.nodeId] {
                    field = existing
                } else {
                    field = LakeportUITextField(nodeId: desc.nodeId)
                    field.delegate = self
                    field.addTarget(self, action: #selector(handleTextFieldEditingChanged(_:)), for: .editingChanged)
                    host.contentView.addSubview(field)
                    textFields[desc.nodeId] = field
                }
                field.frame = host.contentView.bounds
                field.textInsets = inputInsets
                field.font = font
                field.textColor = fgColor
                field.tintColor = tint
                field.textAlignment = align
                if field.isEnabled != desc.enabled { field.isEnabled = desc.enabled }
                let wantsSecure = (desc.inputType == "password")
                if field.isSecureTextEntry != wantsSecure { field.isSecureTextEntry = wantsSecure }
                field.maxLength = desc.maxLength
                field.isReadOnly = desc.readOnly
                field.dataSubmit = desc.dataSubmit
                field.textContentType = uiContentType(for: desc.autocomplete)
                applyUITextInputTraits(field, desc: desc)
                field.accessibilityLabel = desc.semanticLabel ?? (desc.placeholderText.isEmpty ? "Text field" : desc.placeholderText)
                field.accessibilityIdentifier = desc.testId
                if !desc.placeholderText.isEmpty {
                    field.attributedPlaceholder = NSAttributedString(
                        string: desc.placeholderText,
                        attributes: [.foregroundColor: phColor, .font: font]
                    )
                } else {
                    field.attributedPlaceholder = nil
                }

                if field.markedTextRange == nil && !field.activeComposition && (field.text ?? "") != desc.rawText {
                    let savedOffsets: (Int, Int)? = field.selectedTextRange.map { range in
                        (
                            field.offset(from: field.beginningOfDocument, to: range.start),
                            field.offset(from: field.beginningOfDocument, to: range.end)
                        )
                    }
                    field.isSyncing = true
                    field.text = desc.rawText
                    if field.isFirstResponder, let (startOff, endOff) = savedOffsets {
                        let utf16Len = (desc.rawText as NSString).length
                        let clampedStart = max(0, min(startOff, utf16Len))
                        let clampedEnd = max(clampedStart, min(endOff, utf16Len))
                        if let s = field.position(from: field.beginningOfDocument, offset: clampedStart),
                           let e = field.position(from: field.beginningOfDocument, offset: clampedEnd) {
                            field.selectedTextRange = field.textRange(from: s, to: e)
                        }
                    }
                    field.lastObservedText = desc.rawText
                    field.isSyncing = false
                }
            }

            if let errRect = desc.errorFrame {
                liveErrorIds.insert(desc.nodeId)
                let host: LakeportUIClipHostView
                let label: UILabel
                if let existing = errorLabels[desc.nodeId] {
                    host = existing.host
                    label = existing.label
                } else {
                    host = LakeportUIClipHostView(frame: desc.clipRect)
                    host.isUserInteractionEnabled = false
                    label = UILabel()
                    label.textColor = .systemRed
                    label.numberOfLines = 0
                    label.lineBreakMode = .byWordWrapping
                    label.isUserInteractionEnabled = false
                    host.contentView.addSubview(label)
                    controlsLayerHost.addSubview(host)
                    errorLabels[desc.nodeId] = (host: host, label: label)
                }
                let errFontSize = max(1, desc.fontSize * 0.8125)
                if label.font == nil || abs(label.font.pointSize - errFontSize) > 0.1 {
                    label.font = UIFont.systemFont(ofSize: errFontSize, weight: .regular)
                }
                host.apply(clipRect: desc.clipRect, contentFrame: errRect, world: desc.world,
                           opacity: desc.opacity, radii: (0, 0, 0, 0), zOrder: desc.order + 1001,
                           enclosingScrollIds: desc.enclosingScrollIds)
                label.frame = host.contentView.bounds
                label.text = desc.errorText
            }
        }
        for (id, host) in inputHosts where !liveInputIds.contains(id) {
            host.removeFromSuperview()
            inputHosts.removeValue(forKey: id)
            textFields.removeValue(forKey: id)
            textViews.removeValue(forKey: id)
        }
        for (id, entry) in errorLabels where !liveErrorIds.contains(id) {
            entry.host.removeFromSuperview()
            errorLabels.removeValue(forKey: id)
        }

        // 3. Native UIButton overlays (transparent over ABI5 CSS paint)
        var liveButtonIds = Set<UInt32>()
        for desc in snap.buttons {
            guard desc.frame.width > 0.5 && desc.frame.height > 0.5 else { continue }
            liveButtonIds.insert(desc.nodeId)
            let host: LakeportUIClipHostView
            let btn: LakeportUIButton
            if let existingHost = buttonHosts[desc.nodeId], let existingBtn = buttons[desc.nodeId] {
                host = existingHost
                btn = existingBtn
            } else {
                host = LakeportUIClipHostView(frame: desc.clipRect)
                btn = LakeportUIButton(nodeId: desc.nodeId)
                btn.addTarget(self, action: #selector(handleButtonTouchDown(_:)), for: .touchDown)
                btn.addTarget(self, action: #selector(handleButtonTouchUpInside(_:)), for: .touchUpInside)
                btn.addTarget(self, action: #selector(handleButtonTouchCancel(_:)), for: [.touchUpOutside, .touchCancel])
                host.contentView.addSubview(btn)
                controlsLayerHost.addSubview(host)
                buttonHosts[desc.nodeId] = host
                buttons[desc.nodeId] = btn
            }
            host.apply(clipRect: desc.clipRect, contentFrame: desc.frame, world: desc.world,
                       opacity: desc.opacity, radii: desc.radii, zOrder: desc.order + 500,
                       enclosingScrollIds: desc.enclosingScrollIds)
            btn.frame = host.contentView.bounds
            btn.isEnabled = desc.enabled
            btn.accessibilityLabel = desc.label.isEmpty ? "Button" : desc.label
            btn.accessibilityIdentifier = desc.testId
            btn.accessibilityTraits = desc.enabled ? .button : [.button, .notEnabled]
        }
        for (id, host) in buttonHosts where !liveButtonIds.contains(id) {
            host.removeFromSuperview()
            buttonHosts.removeValue(forKey: id)
            buttons.removeValue(forKey: id)
        }

        // 4. Native embedded <native-view> subviews via per-instance viewRegistry
        var liveNativeIds = Set<UInt32>()
        for desc in snap.nativeViews {
            if let existing = nativeViewHosts[desc.nodeId], existing.viewType == desc.viewType {
                liveNativeIds.insert(desc.nodeId)
                viewRegistry.updateView(existing.view, viewType: desc.viewType, properties: desc.properties, attributes: desc.attributes)
                if let tid = desc.testId { existing.view.accessibilityIdentifier = tid }
                existing.host.apply(clipRect: desc.clipRect, contentFrame: desc.frame, world: desc.world,
                                    opacity: desc.opacity, radii: desc.radii, zOrder: desc.order + 750,
                                    enclosingScrollIds: desc.enclosingScrollIds)
                existing.view.frame = existing.host.contentView.bounds
            } else if let created = viewRegistry.createView(nodeId: desc.nodeId, viewType: desc.viewType, properties: desc.properties, attributes: desc.attributes) {
                if let stale = nativeViewHosts.removeValue(forKey: desc.nodeId) {
                    stale.host.removeFromSuperview()
                }
                liveNativeIds.insert(desc.nodeId)
                if let tid = desc.testId { created.accessibilityIdentifier = tid }
                let host = LakeportUIClipHostView(frame: desc.clipRect)
                host.contentView.addSubview(created)
                controlsLayerHost.addSubview(host)
                host.apply(clipRect: desc.clipRect, contentFrame: desc.frame, world: desc.world,
                           opacity: desc.opacity, radii: desc.radii, zOrder: desc.order + 750,
                           enclosingScrollIds: desc.enclosingScrollIds)
                created.frame = host.contentView.bounds
                nativeViewHosts[desc.nodeId] = (host: host, view: created, viewType: desc.viewType)
            }
        }
        for (id, entry) in nativeViewHosts where !liveNativeIds.contains(id) {
            entry.host.removeFromSuperview()
            nativeViewHosts.removeValue(forKey: id)
        }
        if liveNativeIds != mountedNativeIds {
            mountedNativeIds = liveNativeIds
            scheduleNativeMountSync()
        }

        // 5. Unified VoiceOver accessibility elements in paint order
        let errLabelMap = errorLabels.mapValues(\.label)
        accessibilityElements = buildUIKitAccessibilityElements(
            container: self,
            snapshot: snap,
            events: presentation.events,
            buttons: buttons,
            textFields: textFields,
            textViews: textViews,
            errorLabels: errLabelMap,
            nativeViewHosts: nativeViewHosts
        )
    }

    private func scheduleNativeMountSync() {
        guard !pendingNativeMountSync else { return }
        pendingNativeMountSync = true
        let mainLoop = CFRunLoopGetMain()
        CFRunLoopPerformBlock(mainLoop, CFRunLoopMode.commonModes.rawValue) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.pendingNativeMountSync = false
                guard self.active != nil, let session = self.session, session.isStarted, !session.isClosed else { return }
                let latestIds = Array(self.mountedNativeIds).sorted()
                if session.setNativeMounts(latestIds) {
                    try? session.relayoutInteraction()
                }
            }
        }
        CFRunLoopWakeUp(mainLoop)
    }

    // MARK: - UIButton Actions

    @objc private func handleButtonTouchDown(_ sender: LakeportUIButton) {
        activeNodeId = Int64(sender.nodeId)
        if let session, session.setInteraction(hover: -1, active: activeNodeId, focus: focusedNodeId) {
            try? session.relayoutInteraction()
        }
    }

    @objc private func handleButtonTouchUpInside(_ sender: LakeportUIButton) {
        if activeNodeId == Int64(sender.nodeId) {
            activeNodeId = -1
            if let session, session.setInteraction(hover: -1, active: -1, focus: focusedNodeId) {
                try? session.relayoutInteraction()
            }
        }
        guard let active, let node = active.bitmap.assets.frame.node(Int64(sender.nodeId)),
              node.enabled, node.subscribes(to: 0) else { return }
        _ = active.events.element(sender.nodeId, .click)
    }

    @objc private func handleButtonTouchCancel(_ sender: LakeportUIButton) {
        if activeNodeId == Int64(sender.nodeId) {
            activeNodeId = -1
            if let session, session.setInteraction(hover: -1, active: -1, focus: focusedNodeId) {
                try? session.relayoutInteraction()
            }
        }
    }

    // MARK: - UITextFieldDelegate & IME Handling

    @objc private func handleTextFieldEditingChanged(_ field: LakeportUITextField) {
        guard !field.isSyncing, let active else { return }
        if field.isReadOnly {
            if (field.text ?? "") != field.lastObservedText {
                field.isSyncing = true
                field.text = field.lastObservedText
                field.isSyncing = false
            }
            return
        }
        var current = field.text ?? ""
        if let maxLen = field.maxLength, maxLen >= 0, current.count > maxLen {
            current = String(current.prefix(maxLen))
            field.isSyncing = true
            field.text = current
            field.isSyncing = false
        }
        let hasMarked = (field.markedTextRange != nil)
        if hasMarked {
            if !field.activeComposition {
                field.compositionSeq &+= 1
                if field.compositionSeq == 0 { field.compositionSeq = 1 }
                field.activeComposition = true
                _ = active.events.text(field.nodeId, .init(.compositionStart, sequence: field.compositionSeq, text: field.lastObservedText))
            }
            _ = active.events.text(field.nodeId, .init(.compositionUpdate, sequence: field.compositionSeq, text: current))
        } else {
            if field.activeComposition {
                let seq = field.compositionSeq
                field.activeComposition = false
                _ = active.events.text(field.nodeId, .init(.compositionEnd, sequence: seq, text: current))
                _ = active.events.input(field.nodeId, current, sequence: seq)
            } else {
                _ = active.events.input(field.nodeId, current)
            }
        }
        field.lastObservedText = current
    }

    public func textFieldDidBeginEditing(_ textField: UITextField) {
        guard !isRestoringFocus, let field = textField as? LakeportUITextField else { return }
        focusedNodeId = Int64(field.nodeId)
        if let active {
            _ = active.events.element(field.nodeId, .focus(true))
        }
        if let session, session.setInteraction(hover: -1, active: activeNodeId, focus: focusedNodeId) {
            try? session.relayoutInteraction()
        }
        updateKeyboardAvoidance(duration: 0.2)
    }

    public func textFieldDidEndEditing(_ textField: UITextField) {
        guard let field = textField as? LakeportUITextField else { return }
        if field.activeComposition, let active {
            let seq = field.compositionSeq
            field.activeComposition = false
            _ = active.events.text(field.nodeId, .init(.compositionEnd, sequence: seq, text: field.text ?? ""))
        }
        if focusedNodeId == Int64(field.nodeId) { focusedNodeId = -1 }
        if let active {
            _ = active.events.element(field.nodeId, .focus(false))
        }
        if let session, session.setInteraction(hover: -1, active: activeNodeId, focus: focusedNodeId) {
            try? session.relayoutInteraction()
        }
        updateKeyboardAvoidance(duration: 0.2)
    }

    public func textField(_ textField: UITextField, shouldChangeCharactersIn range: NSRange, replacementString string: String) -> Bool {
        guard let field = textField as? LakeportUITextField else { return true }
        return !field.isReadOnly
    }

    public func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        guard let field = textField as? LakeportUITextField else { return true }
        if let active {
            _ = active.events.element(field.nodeId, .key(down: true, key: "Enter", code: "Enter", repeatKey: false, modifiers: .init()))
            _ = active.events.element(field.nodeId, .key(down: false, key: "Enter", code: "Enter", repeatKey: false, modifiers: .init()))
        }
        if field.dataSubmit != nil {
            field.resignFirstResponder()
        }
        return true
    }

    // MARK: - UITextViewDelegate & IME Handling

    public func textViewDidBeginEditing(_ textView: UITextView) {
        guard !isRestoringFocus, let tv = textView as? LakeportUITextView else { return }
        focusedNodeId = Int64(tv.nodeId)
        if let active {
            _ = active.events.element(tv.nodeId, .focus(true))
        }
        if let session, session.setInteraction(hover: -1, active: activeNodeId, focus: focusedNodeId) {
            try? session.relayoutInteraction()
        }
        updateKeyboardAvoidance(duration: 0.2)
    }

    public func textViewDidEndEditing(_ textView: UITextView) {
        guard let tv = textView as? LakeportUITextView else { return }
        if tv.activeComposition, let active {
            let seq = tv.compositionSeq
            tv.activeComposition = false
            _ = active.events.text(tv.nodeId, .init(.compositionEnd, sequence: seq, text: tv.text ?? ""))
        }
        if focusedNodeId == Int64(tv.nodeId) { focusedNodeId = -1 }
        if let active {
            _ = active.events.element(tv.nodeId, .focus(false))
        }
        if let session, session.setInteraction(hover: -1, active: activeNodeId, focus: focusedNodeId) {
            try? session.relayoutInteraction()
        }
        updateKeyboardAvoidance(duration: 0.2)
    }

    public func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        guard let tv = textView as? LakeportUITextView else { return true }
        return !tv.isReadOnly
    }

    public func textViewDidChange(_ textView: UITextView) {
        guard let tv = textView as? LakeportUITextView, !tv.isSyncing, let active else { return }
        if tv.isReadOnly {
            if (tv.text ?? "") != tv.lastObservedText {
                tv.isSyncing = true
                tv.text = tv.lastObservedText
                tv.isSyncing = false
            }
            return
        }
        tv.updatePlaceholderVisibility()
        var current = tv.text ?? ""
        if let maxLen = tv.maxLength, maxLen >= 0, current.count > maxLen {
            current = String(current.prefix(maxLen))
            tv.isSyncing = true
            tv.text = current
            tv.isSyncing = false
        }
        let hasMarked = (tv.markedTextRange != nil)
        if hasMarked {
            if !tv.activeComposition {
                tv.compositionSeq &+= 1
                if tv.compositionSeq == 0 { tv.compositionSeq = 1 }
                tv.activeComposition = true
                _ = active.events.text(tv.nodeId, .init(.compositionStart, sequence: tv.compositionSeq, text: tv.lastObservedText))
            }
            _ = active.events.text(tv.nodeId, .init(.compositionUpdate, sequence: tv.compositionSeq, text: current))
        } else {
            if tv.activeComposition {
                let seq = tv.compositionSeq
                tv.activeComposition = false
                _ = active.events.text(tv.nodeId, .init(.compositionEnd, sequence: seq, text: current))
                _ = active.events.input(tv.nodeId, current, sequence: seq)
            } else {
                _ = active.events.input(tv.nodeId, current)
            }
        }
        tv.lastObservedText = current
    }

    // MARK: - UIScrollViewDelegate (GPU CoreAnimation Composited Scroll & Scroll-Snap)

    public func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        guard let sv = scrollView as? LakeportUIScrollView else { return }
        rasterizer.beginScrollInteraction(nodeId: sv.nodeId)
    }

    public func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard let sv = scrollView as? LakeportUIScrollView, !sv.isSyncingOffset, let session else { return }
        let maxX = max(0, sv.contentSize.width - sv.bounds.width)
        let maxY = max(0, sv.contentSize.height - sv.bounds.height)
        let clampedX = Float(min(max(0, sv.contentOffset.x), maxX))
        let clampedY = Float(min(max(0, sv.contentOffset.y), maxY))
        let prev = rasterizer.currentScrollOffset(
            for: sv.nodeId,
            fallback: CGPoint(
                x: CGFloat(active?.bitmap.assets.frame.node(Int64(sv.nodeId))?.scrollOffsetX ?? 0),
                y: CGFloat(active?.bitmap.assets.frame.node(Int64(sv.nodeId))?.scrollOffsetY ?? 0)
            )
        )
        let prevX = Float(prev.x)
        let prevY = Float(prev.y)
        if abs(clampedX - prevX) < 0.25 && abs(clampedY - prevY) < 0.25 { return }

        // 1. Update canonical scroll offset in C11 model (O(1), no CPU layout or bitmap redraw).
        _ = session.setScroll(nodeId: Int64(sv.nodeId), x: clampedX, y: clampedY)

        // 2. Composite scroll offset smoothly via CoreAnimation CALayer transform + overlay shift.
        rasterizer.applyScrollOffset(
            nodeId: sv.nodeId,
            offset: CGPoint(x: CGFloat(clampedX), y: CGFloat(clampedY)),
            on: layer
        )
        applyActiveScrollDeltasToOverlays()

        // 3. Coalesce .scroll element event delivery onto display-link / settle cadence.
        if let active, let node = active.bitmap.assets.frame.node(Int64(sv.nodeId)), node.subscribes(to: 9) {
            rasterizer.enqueueScrollEvent(
                nodeId: sv.nodeId,
                x: clampedX,
                y: clampedY,
                deltaX: clampedX - prevX,
                deltaY: clampedY - prevY
            )
        }
        updateDisplayClockActivity()
    }

    public func scrollViewWillEndDragging(_ scrollView: UIScrollView,
                                          withVelocity velocity: CGPoint,
                                          targetContentOffset: UnsafeMutablePointer<CGPoint>) {
        guard let sv = scrollView as? LakeportUIScrollView,
              let active,
              let node = active.bitmap.assets.frame.node(Int64(sv.nodeId)) else { return }
        var outX: Float = Float(targetContentOffset.pointee.x)
        var outY: Float = Float(targetContentOffset.pointee.y)
        if lp_scroll_snap_resolve(node.nativeNode, Float(sv.contentOffset.x), Float(sv.contentOffset.y),
                                  Float(targetContentOffset.pointee.x), Float(targetContentOffset.pointee.y),
                                  &outX, &outY) {
            targetContentOffset.pointee = CGPoint(x: CGFloat(outX), y: CGFloat(outY))
        }
    }

    public func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        guard let sv = scrollView as? LakeportUIScrollView, !decelerate else { return }
        settleScrollInteraction(nodeId: sv.nodeId)
    }

    public func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        guard let sv = scrollView as? LakeportUIScrollView else { return }
        settleScrollInteraction(nodeId: sv.nodeId)
    }

    public func scrollViewDidScrollToTop(_ scrollView: UIScrollView) {
        guard let sv = scrollView as? LakeportUIScrollView else { return }
        settleScrollInteraction(nodeId: sv.nodeId)
    }

    private func settleScrollInteraction(nodeId: UInt32) {
        let publishedViaEvent = flushPendingScrollEvents()
        rasterizer.markScrollSettled(nodeId: nodeId)
        if !publishedViaEvent, let session, session.isStarted, !session.isClosed {
            try? session.relayoutInteraction()
        }
        updateDisplayClockActivity()
    }

    // MARK: - Multi-Touch & Long-Press Cancellation

    private func handleLongPressBegan(nodeId: UInt32, point: CGPoint) {
        // Cancel any pending pointer tap/click so releasing after long-press never fires .click.
        if let currentGesture = gesture {
            gesture = nil
            NativeBitmapPointer.send(.cancel, point: point, gesture: currentGesture, current: active)
            if activeNodeId != -1 {
                activeNodeId = -1
                if let session, session.setInteraction(hover: -1, active: -1, focus: focusedNodeId) {
                    try? session.relayoutInteraction()
                }
            }
        }
        onLongPress?(nodeId, point)
    }

    private func touchContacts(_ touches: Set<UITouch>, down: Bool) -> [NativePointerEvent] {
        var result: [NativePointerEvent] = []
        result.reserveCapacity(touches.count)
        for touch in touches {
            let key = ObjectIdentifier(touch)
            let pid: UInt64
            if let existing = activeTouchIds[key] {
                pid = existing
            } else {
                pid = nextPointer
                nextPointer = nextPointer < UInt64.max ? nextPointer + 1 : 1
                activeTouchIds[key] = pid
            }
            if let ev = NativeBitmapPointer.event(touch.location(in: self), id: pid, down: down) {
                result.append(ev)
            }
        }
        return result
    }

    private func emitTouch(_ kind: NativeElementEvent.TouchKind, touches: Set<UITouch>, down: Bool) {
        guard let active, let first = touches.first,
              let node = NativeBitmapPointer.target(active, point: first.location(in: self)),
              node.id >= 0, node.id <= Int64(UInt32.max), node.enabled,
              node.subscribes(to: kind.rawValue) else { return }
        let contacts = touchContacts(touches, down: down)
        guard !contacts.isEmpty else { return }
        _ = active.events.element(UInt32(node.id), .touch(kind, contacts))
    }

    public override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        // Dismiss keyboard when tapping outside inputs
        if let first = touches.first, let active,
           let hit = NativeBitmapPointer.target(active, point: first.location(in: self)),
           hit.kind != LP_LN_INPUT.rawValue {
            endEditing(true)
        }
        emitTouch(.start, touches: touches, down: true)
        guard gesture == nil, nextPointer < UInt64.max, let touch = touches.first,
              let active, let node = NativeBitmapPointer.target(active, point: touch.location(in: self)),
              node.id >= 0, node.id <= Int64(UInt32.max), node.enabled else { return }
        let key = ObjectIdentifier(touch)
        let pid = activeTouchIds[key] ?? {
            let v = nextPointer; nextPointer += 1; activeTouchIds[key] = v; return v
        }()
        let next = NativeBitmapGesture(epoch: active.bitmap.assets.frame.epoch, serial: UInt32(node.id), pointer: pid)
        gesture = next
        activeNodeId = node.id
        if let session, session.setInteraction(hover: -1, active: activeNodeId, focus: focusedNodeId) {
            try? session.relayoutInteraction()
        }
        NativeBitmapPointer.send(.down, point: touch.location(in: self), gesture: next, current: self.active)
    }

    public override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        emitTouch(.move, touches: touches, down: true)
        guard let gesture, let touch = touches.first else { return }
        NativeBitmapPointer.send(.move, point: touch.location(in: self), gesture: gesture, current: active)
    }

    public override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        emitTouch(.end, touches: touches, down: false)
        for touch in touches { activeTouchIds.removeValue(forKey: ObjectIdentifier(touch)) }
        guard let gesture, let touch = touches.first else { return }
        defer {
            self.gesture = nil
            if activeNodeId != -1 {
                activeNodeId = -1
                if let session, session.setInteraction(hover: -1, active: -1, focus: focusedNodeId) {
                    try? session.relayoutInteraction()
                }
            }
        }
        NativeBitmapPointer.send(.up, point: touch.location(in: self), gesture: gesture, current: active)
        if !gestureCoordinator.isLongPressActive {
            NativeBitmapPointer.click(point: touch.location(in: self), gesture: gesture, current: active)
        }
    }

    public override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        emitTouch(.cancel, touches: touches, down: false)
        for touch in touches { activeTouchIds.removeValue(forKey: ObjectIdentifier(touch)) }
        guard let gesture else { return }
        defer {
            self.gesture = nil
            if activeNodeId != -1 {
                activeNodeId = -1
                if let session, session.setInteraction(hover: -1, active: -1, focus: focusedNodeId) {
                    try? session.relayoutInteraction()
                }
            }
        }
        if let touch = touches.first {
            NativeBitmapPointer.send(.cancel, point: touch.location(in: self), gesture: gesture, current: active)
        }
    }
}
#endif

#endif
