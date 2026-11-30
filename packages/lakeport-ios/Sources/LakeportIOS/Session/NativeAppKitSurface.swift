#if canImport(CoreGraphics) && canImport(CoreText)
import CLakeportLP2
import CoreGraphics
import CoreText
import Foundation
import QuartzCore

// MARK: - macOS Hybrid AppKit Surface

#if canImport(AppKit) && !canImport(UIKit)
import AppKit

/// Hybrid canonical-frame AppKit surface: GPU-composited `CALayer` ABI5 CoreGraphics
/// CSS paint with CoreAnimation scroll-offset compositing, `NSView.displayLink` /
/// `CVDisplayLink` frame clock (active only during animations/transitions/scroll refresh),
/// disambiguated AppKit gesture recognition, keyed native controls
/// (`NSTextField`/`NSSecureTextField`, `NSTextView`, `NSButton`, per-instance `<native-view>`),
/// CSS scroll-snap, CSS `NSCursor` mapping, `:hover`/`:active`/`:focus` pseudo-classes,
/// and `NSAccessibility`.
@MainActor
public final class NativeAppKitSurface: NSView, NativeInteractiveStateHost, NSTextFieldDelegate, NSTextViewDelegate {
    public weak var session: NativeRuntimeSession?
    public private(set) var viewport: NativeViewport
    public let viewRegistry: NativeAppleViewRegistry
    public var onLongPress: (@MainActor (_ nodeId: UInt32, _ point: CGPoint) -> Void)?
    public var onRotation: (@MainActor (_ nodeId: UInt32, _ point: CGPoint, _ rotation: CGFloat) -> Void)?

    private let text: NativeCoreTextBackend
    private let rasterizer = NativeBitmapRasterizer()
    private var displayClock: NativeDisplayClock!
    private var gestureCoordinator: NativeAppKitGestureCoordinator!
    private var pendingViewport: NativeViewport?
    private var active: NativeBitmapPresentation?
    private var gesture: NativeBitmapGesture?
    private var nextPointer: UInt64 = 1

    private var textFields: [UInt32: NSTextField] = [:]
    private var textViewScrolls: [UInt32: (scroll: NSScrollView, textView: LakeportNSTextView)] = [:]
    private var inputHosts: [UInt32: LakeportNSClipHostView] = [:]
    private var errorLabels: [UInt32: (host: LakeportNSClipHostView, label: NSTextField)] = [:]
    private var buttons: [UInt32: LakeportNSButton] = [:]
    private var buttonHosts: [UInt32: LakeportNSClipHostView] = [:]
    private var nativeViewHosts: [UInt32: (host: LakeportNSClipHostView, view: NSView, viewType: String)] = [:]
    private var mountedNativeIds: Set<UInt32> = []
    private var pendingNativeMountSync = false
    private var accessibleNodes: [Any] = []

    private var trackingArea: NSTrackingArea?
    private var hoveredNodeId: Int64 = -1
    private var activeNodeId: Int64 = -1
    private var focusedNodeId: Int64 = -1
    private var isRestoringFocus = false
    private var activeCursor: NSCursor = .arrow
    public var onRouterTitleChanged: ((String?) -> Void)?
    private var lastRouterTitle: String?
    private var hasReportedRouterTitle = false

    public var hasActiveInputComposition: Bool {
        for field in textFields.values {
            if let ctrl = field as? LakeportNSTextControl, ctrl.activeComposition { return true }
            if let editor = field.currentEditor() as? NSTextView, editor.hasMarkedText() { return true }
        }
        for pair in textViewScrolls.values {
            if pair.textView.activeComposition || pair.textView.hasMarkedText() { return true }
        }
        return false
    }

    public var hasTransientInteraction: Bool {
        if gesture != nil || gestureCoordinator.hasActiveGesture { return true }
        return hasActiveInputComposition
    }

    public override var isFlipped: Bool { true }
    public override var acceptsFirstResponder: Bool { true }

    public init(viewport: NativeViewport,
                text: NativeCoreTextBackend,
                viewRegistry: NativeAppleViewRegistry = NativeAppleViewRegistry()) {
        self.viewport = viewport
        self.text = text
        self.viewRegistry = viewRegistry
        super.init(frame: NSRect(x: 0, y: 0, width: CGFloat(viewport.width), height: CGFloat(viewport.height)))
        wantsLayer = true
        layer?.masksToBounds = true
        // Flipped NSView layers have contentsAreFlipped == true while CALayer.contentsGravity
        // uses unflipped Y-up names, so .bottomLeft anchors the CGImage to top-left.
        layer?.contentsGravity = .bottomLeft

        self.displayClock = NativeDisplayClock { [weak self] timestamp in
            self?.handleDisplayTick(timestamp: timestamp)
        }
        self.gestureCoordinator = NativeAppKitGestureCoordinator(
            surface: self,
            activePresentation: { [weak self] in self?.active },
            onLongPressBegan: { [weak self] nodeId, point in
                self?.handleLongPressBegan(nodeId: nodeId, point: point)
            },
            onRotationChanged: { [weak self] nodeId, point, rotation in
                self?.onRotation?(nodeId, point, rotation)
            }
        )
        updateTrackingAreas()
    }

    @available(*, unavailable) public required init?(coder: NSCoder) { fatalError("use init(viewport:text:viewRegistry:)") }

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            displayClock.suspend()
        } else {
            displayClock.attach(to: self)
            updateDisplayClockActivity()
        }
    }

    public override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea { removeTrackingArea(existing) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    public override func accessibilityChildren() -> [Any]? {
        accessibleNodes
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
            result[id] = field.stringValue
        }
        for (id, pair) in textViewScrolls {
            result[id] = pair.textView.string
        }
        return result
    }

    public func captureInteractiveState(frame: NativeFrame?) -> NativeInteractiveSnapshot {
        let currentFrame = frame ?? active?.bitmap.assets.frame
        var effFocusId = focusedNodeId
        if let firstResp = window?.firstResponder {
            for (id, pair) in textViewScrolls where firstResp === pair.textView {
                effFocusId = Int64(id)
                break
            }
            for (id, field) in textFields {
                if firstResp === field || (field.currentEditor() != nil && firstResp === field.currentEditor()) {
                    effFocusId = Int64(id)
                    break
                }
            }
        }
        let focusedNode = (effFocusId >= 0) ? currentFrame?.node(effFocusId) : nil
        let focusedKey = focusedNode?.uniqueHmrKey ?? focusedNode?.stableHmrKey

        var selStart: Int?
        var selEnd: Int?
        var selByKey: [String: NativeSelectionSpan] = [:]
        var selById: [Int64: NativeSelectionSpan] = [:]

        for (id, field) in textFields {
            if let editor = field.currentEditor() as? NSTextView {
                let r = editor.selectedRange()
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
        }
        for (id, pair) in textViewScrolls {
            let r = pair.textView.selectedRange()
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
        if let currentFrame {
            for node in currentFrame.allNodes where (node.scrollX || node.scrollY) && (node.scrollOffsetX != 0 || node.scrollOffsetY != 0) {
                let off = NativeScrollOffset(x: node.scrollOffsetX, y: node.scrollOffsetY)
                if let skey = node.stableHmrKey { scrollsByKey[skey] = off }
                if let ukey = node.uniqueHmrKey { scrollsByKey[ukey] = off }
                if node.stableHmrKey == nil && node.uniqueHmrKey == nil {
                    scrollsById[node.id] = off
                }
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

        // 1. Rebind <native-view> hosts without tearing down or recreating live NSViews.
        var nextNativeViewHosts: [UInt32: (host: LakeportNSClipHostView, view: NSView, viewType: String)] = [:]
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

        // 2. Rebind AppKit text inputs & error overlays across shifted node IDs.
        var nextInputHosts: [UInt32: LakeportNSClipHostView] = [:]
        var nextTextFields: [UInt32: NSTextField] = [:]
        var nextTextViewScrolls: [UInt32: (scroll: NSScrollView, textView: LakeportNSTextView)] = [:]
        var nextErrorLabels: [UInt32: (host: LakeportNSClipHostView, label: NSTextField)] = [:]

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
                if let pair = textViewScrolls[oldId] {
                    pair.textView.nodeId = newId
                    nextInputHosts[newId] = host
                    nextTextViewScrolls[newId] = pair
                } else {
                    host.removeFromSuperview()
                }
            } else if let field = textFields[oldId] {
                let wantsSecure = (cand.attribute("type")?.lowercased() == "password")
                if (field is NSSecureTextField) == wantsSecure {
                    (field as? LakeportNSTextControl)?.nodeId = newId
                    nextInputHosts[newId] = host
                    nextTextFields[newId] = field
                } else {
                    host.removeFromSuperview()
                }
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
        textViewScrolls = nextTextViewScrolls
        errorLabels = nextErrorLabels

        // 3. Rebind button overlays.
        var nextButtonHosts: [UInt32: LakeportNSClipHostView] = [:]
        var nextButtons: [UInt32: LakeportNSButton] = [:]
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

        // 4. Remap tracked focus/hover node IDs.
        if focusedNodeId >= 0, focusedNodeId <= Int64(UInt32.max) {
            focusedNodeId = mapNodeId(UInt32(focusedNodeId))?.id ?? -1
        }
        if hoveredNodeId >= 0, hoveredNodeId <= Int64(UInt32.max) {
            hoveredNodeId = mapNodeId(UInt32(hoveredNodeId))?.id ?? -1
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

        // Restore focus first so NSTextField attaches its window field editor before setting selection.
        if resolvedFocusId >= 0 && resolvedFocusId <= Int64(UInt32.max) {
            let uid = UInt32(resolvedFocusId)
            focusedNodeId = resolvedFocusId
            isRestoringFocus = true
            defer { isRestoringFocus = false }
            if let pair = textViewScrolls[uid] {
                if window != nil && window?.firstResponder !== pair.textView {
                    window?.makeFirstResponder(pair.textView)
                }
            } else if let field = textFields[uid] {
                let editor = field.currentEditor()
                if window != nil && window?.firstResponder !== field && (editor == nil || window?.firstResponder !== editor) {
                    window?.makeFirstResponder(field)
                }
            }
        }

        // Restore UTF-16 selection / caret ranges across all rebound text controls.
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
            if let pair = textViewScrolls[uid] {
                let clamped = Self.clampUTF16Range(span, in: pair.textView.string)
                pair.textView.setSelectedRange(clamped)
            } else if let field = textFields[uid], let editor = field.currentEditor() as? NSTextView {
                let clamped = Self.clampUTF16Range(span, in: field.stringValue)
                editor.setSelectedRange(clamped)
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
        if let hostLayer = layer {
            rasterizer.commitPresentation(value, on: hostLayer)
        }
        reconcileHybridControls(presentation: value)
        if rasterizer.hasActiveScrollComposite {
            applyActiveScrollDeltasToOverlays()
        }
        CATransaction.commit()
        updateDisplayClockActivity()
        let nextTitle = value.bitmap.assets.frame.currentTitle
        if !hasReportedRouterTitle || nextTitle != lastRouterTitle {
            hasReportedRouterTitle = true
            lastRouterTitle = nextTitle
            onRouterTitleChanged?(nextTitle)
        }
    }

    private func retire(_ value: NativeBitmapPresentation) {
        if active === value {
            active = nil
            displayClock.setActive(false)
            rasterizer.reset(on: layer)
            gesture = nil
            accessibleNodes.removeAll()
            clearAllMountedControls()
        }
    }

    private func clearAllMountedControls() {
        for v in inputHosts.values { v.removeFromSuperview() }
        inputHosts.removeAll()
        textFields.removeAll()
        textViewScrolls.removeAll()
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

        // 1. Native AppKit text inputs (NSTextField / NSSecureTextField / NSTextView)
        var liveInputIds = Set<UInt32>()
        var liveErrorIds = Set<UInt32>()
        for desc in snap.inputs {
            liveInputIds.insert(desc.nodeId)
            let host: LakeportNSClipHostView
            if let existing = inputHosts[desc.nodeId] {
                host = existing
            } else {
                host = LakeportNSClipHostView(frame: desc.clipRect)
                addSubview(host)
                inputHosts[desc.nodeId] = host
            }
            host.apply(clipRect: desc.clipRect, contentFrame: desc.contentFrame, world: desc.world,
                       opacity: desc.opacity, radii: desc.radii, zOrder: desc.order + 1000,
                       enclosingScrollIds: desc.enclosingScrollIds)

            let font = nsFont(size: desc.fontSize, weight: desc.fontWeight, italic: desc.italic)
            let fgColor = nsColor(argb: desc.textColorARGB)
            let phColor = nsColor(argb: desc.placeholderColorARGB)
            let caretColor = (desc.caretColorARGB >> 24) > 0 ? nsColor(argb: desc.caretColorARGB) : fgColor
            let align = nsTextAlignment(desc.textAlign)

            if desc.isMultiline {
                if let oldField = textFields.removeValue(forKey: desc.nodeId) { oldField.removeFromSuperview() }
                let pair: (scroll: NSScrollView, textView: LakeportNSTextView)
                if let existing = textViewScrolls[desc.nodeId] {
                    pair = existing
                } else {
                    let sv = NSScrollView(frame: host.contentView.bounds)
                    sv.drawsBackground = false
                    sv.borderType = .noBorder
                    sv.hasVerticalScroller = true
                    sv.autohidesScrollers = true
                    let tv = LakeportNSTextView(nodeId: desc.nodeId)
                    tv.delegate = self
                    tv.onFocusChanged = { [weak self, weak tv] focused in
                        guard let tv else { return }
                        self?.handleTextViewFocus(nodeId: tv.nodeId, focused: focused)
                    }
                    tv.onMarkedTextStateChanged = { [weak self] in
                        if self?.hasActiveInputComposition == false {
                            self?.session?.notifyMarkedTextCompositionEnded()
                        }
                    }
                    sv.documentView = tv
                    host.contentView.addSubview(sv)
                    pair = (scroll: sv, textView: tv)
                    textViewScrolls[desc.nodeId] = pair
                }
                if pair.scroll.frame != host.contentView.bounds {
                    pair.scroll.frame = host.contentView.bounds
                }
                let tv = pair.textView
                let nextMinSize = NSSize(width: 0, height: host.contentView.bounds.height)
                if tv.minSize != nextMinSize { tv.minSize = nextMinSize }
                let nextMaxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
                if tv.maxSize != nextMaxSize { tv.maxSize = nextMaxSize }
                let nextTvWidth = max(1, host.contentView.bounds.width)
                if abs(tv.frame.size.width - nextTvWidth) > 0.5 { tv.frame.size.width = nextTvWidth }
                if tv.font != font { tv.font = font }
                if tv.textColor != fgColor { tv.textColor = fgColor }
                if tv.insertionPointColor != caretColor { tv.insertionPointColor = caretColor }
                if tv.alignment != align { tv.alignment = align }
                let tvEditable = desc.enabled && !desc.readOnly
                if tv.isEditable != tvEditable { tv.isEditable = tvEditable }
                if !tv.isSelectable { tv.isSelectable = true }
                tv.maxLength = desc.maxLength
                tv.isReadOnly = desc.readOnly
                tv.dataSubmit = desc.dataSubmit
                tv.placeholderStringValue = desc.placeholderText
                tv.placeholderColor = phColor
                let wantsSpellCheck: Bool
                if let sc = desc.spellcheck?.lowercased() {
                    wantsSpellCheck = !(sc == "false" || sc == "off")
                } else {
                    wantsSpellCheck = true
                }
                if tv.isContinuousSpellCheckingEnabled != wantsSpellCheck {
                    tv.isContinuousSpellCheckingEnabled = wantsSpellCheck
                }
                let tvA11yLabel = desc.semanticLabel ?? (desc.placeholderText.isEmpty ? "Text area" : desc.placeholderText)
                if tv.accessibilityLabel() != tvA11yLabel {
                    tv.setAccessibilityLabel(tvA11yLabel)
                }
                let tvTestId = desc.testId ?? ""
                if tv.accessibilityIdentifier() != tvTestId {
                    tv.setAccessibilityIdentifier(desc.testId)
                }

                if !tv.hasMarkedText() && !tv.activeComposition && tv.string != desc.rawText {
                    let saved = tv.selectedRange()
                    tv.isSyncing = true
                    tv.string = desc.rawText
                    let utf16Len = (desc.rawText as NSString).length
                    let loc = min(saved.location, utf16Len)
                    let len = min(saved.length, max(0, utf16Len - loc))
                    tv.setSelectedRange(NSRange(location: loc, length: len))
                    tv.lastObservedText = desc.rawText
                    tv.isSyncing = false
                }
            } else {
                if let oldTv = textViewScrolls.removeValue(forKey: desc.nodeId) { oldTv.scroll.removeFromSuperview() }
                let wantsSecure = (desc.inputType == "password")
                let needsRecreate: Bool
                if let existing = textFields[desc.nodeId] {
                    needsRecreate = (existing is NSSecureTextField) != wantsSecure
                } else {
                    needsRecreate = true
                }
                let field: NSTextField
                if !needsRecreate, let existing = textFields[desc.nodeId] {
                    field = existing
                } else {
                    if let old = textFields.removeValue(forKey: desc.nodeId) { old.removeFromSuperview() }
                    field = wantsSecure ? LakeportNSSecureTextField(nodeId: desc.nodeId) : LakeportNSTextField(nodeId: desc.nodeId)
                    field.delegate = self
                    host.contentView.addSubview(field)
                    textFields[desc.nodeId] = field
                }
                if field.frame != host.contentView.bounds { field.frame = host.contentView.bounds }
                if field.font != font { field.font = font }
                if field.textColor != fgColor { field.textColor = fgColor }
                if field.alignment != align { field.alignment = align }
                if field.isEnabled != desc.enabled { field.isEnabled = desc.enabled }
                let wantsEditable = desc.enabled && !desc.readOnly
                if field.isEditable != wantsEditable { field.isEditable = wantsEditable }
                if !field.isSelectable { field.isSelectable = true }
                if let ctrl = field as? LakeportNSTextControl {
                    ctrl.maxLength = desc.maxLength
                    ctrl.isReadOnly = desc.readOnly
                    ctrl.dataSubmit = desc.dataSubmit
                }
                let nextPlaceholder: NSAttributedString? = desc.placeholderText.isEmpty
                    ? nil
                    : NSAttributedString(
                        string: desc.placeholderText,
                        attributes: [.foregroundColor: phColor, .font: font]
                    )
                if field.placeholderAttributedString != nextPlaceholder {
                    field.placeholderAttributedString = nextPlaceholder
                }
                let fieldA11yLabel = desc.semanticLabel ?? (desc.placeholderText.isEmpty ? "Text field" : desc.placeholderText)
                if field.accessibilityLabel() != fieldA11yLabel {
                    field.setAccessibilityLabel(fieldA11yLabel)
                }
                let fieldTestId = desc.testId ?? ""
                if field.accessibilityIdentifier() != fieldTestId {
                    field.setAccessibilityIdentifier(desc.testId)
                }

                let editor = field.currentEditor() as? NSTextView
                let hasMarked = editor?.hasMarkedText() ?? false
                let activeComp = (field as? LakeportNSTextControl)?.activeComposition ?? false
                if !hasMarked && !activeComp && field.stringValue != desc.rawText {
                    let saved = editor?.selectedRange()
                    (field as? LakeportNSTextControl)?.isSyncing = true
                    field.stringValue = desc.rawText
                    if let editor, let saved {
                        let utf16Len = (desc.rawText as NSString).length
                        let loc = min(saved.location, utf16Len)
                        let len = min(saved.length, max(0, utf16Len - loc))
                        editor.setSelectedRange(NSRange(location: loc, length: len))
                        editor.insertionPointColor = caretColor
                    }
                    (field as? LakeportNSTextControl)?.lastObservedText = desc.rawText
                    (field as? LakeportNSTextControl)?.isSyncing = false
                }
            }

            if let errRect = desc.errorFrame {
                liveErrorIds.insert(desc.nodeId)
                let host: LakeportNSClipHostView
                let label: NSTextField
                if let existing = errorLabels[desc.nodeId] {
                    host = existing.host
                    label = existing.label
                } else {
                    host = LakeportNSClipHostView(frame: desc.clipRect)
                    host.ignoresHitTest = true
                    label = NSTextField(labelWithString: "")
                    label.textColor = .systemRed
                    label.usesSingleLineMode = false
                    label.lineBreakMode = .byWordWrapping
                    label.maximumNumberOfLines = 0
                    label.cell?.wraps = true
                    label.cell?.isScrollable = false
                    label.wantsLayer = true
                    host.contentView.addSubview(label)
                    addSubview(host)
                    errorLabels[desc.nodeId] = (host: host, label: label)
                }
                let errFontSize = max(1, desc.fontSize * 0.8125)
                if label.font == nil || abs((label.font?.pointSize ?? 0) - errFontSize) > 0.1 {
                    label.font = NSFont.systemFont(ofSize: errFontSize, weight: .regular)
                }
                host.apply(clipRect: desc.clipRect, contentFrame: errRect, world: desc.world,
                           opacity: desc.opacity, radii: (0, 0, 0, 0), zOrder: desc.order + 1001,
                           enclosingScrollIds: desc.enclosingScrollIds)
                if label.frame != host.contentView.bounds { label.frame = host.contentView.bounds }
                if label.stringValue != desc.errorText { label.stringValue = desc.errorText }
            }
        }
        for (id, host) in inputHosts where !liveInputIds.contains(id) {
            host.removeFromSuperview()
            inputHosts.removeValue(forKey: id)
            textFields.removeValue(forKey: id)
            textViewScrolls.removeValue(forKey: id)
        }
        for (id, entry) in errorLabels where !liveErrorIds.contains(id) {
            entry.host.removeFromSuperview()
            errorLabels.removeValue(forKey: id)
        }

        // 2. Transparent NSButton overlays over ABI5 CSS paint
        var liveButtonIds = Set<UInt32>()
        for desc in snap.buttons {
            guard desc.frame.width > 0.5 && desc.frame.height > 0.5 else { continue }
            liveButtonIds.insert(desc.nodeId)
            let host: LakeportNSClipHostView
            let btn: LakeportNSButton
            if let existingHost = buttonHosts[desc.nodeId], let existingBtn = buttons[desc.nodeId] {
                host = existingHost
                btn = existingBtn
            } else {
                host = LakeportNSClipHostView(frame: desc.clipRect)
                btn = LakeportNSButton(nodeId: desc.nodeId)
                btn.target = self
                btn.action = #selector(handleButtonClick(_:))
                host.contentView.addSubview(btn)
                addSubview(host)
                buttonHosts[desc.nodeId] = host
                buttons[desc.nodeId] = btn
            }
            host.apply(clipRect: desc.clipRect, contentFrame: desc.frame, world: desc.world,
                       opacity: desc.opacity, radii: desc.radii, zOrder: desc.order + 500,
                       enclosingScrollIds: desc.enclosingScrollIds)
            if btn.frame != host.contentView.bounds { btn.frame = host.contentView.bounds }
            if btn.isEnabled != desc.enabled { btn.isEnabled = desc.enabled }
            let btnA11yLabel = desc.label.isEmpty ? "Button" : desc.label
            if btn.accessibilityLabel() != btnA11yLabel {
                btn.setAccessibilityLabel(btnA11yLabel)
            }
            let btnTestId = desc.testId ?? ""
            if btn.accessibilityIdentifier() != btnTestId {
                btn.setAccessibilityIdentifier(desc.testId)
            }
        }
        for (id, host) in buttonHosts where !liveButtonIds.contains(id) {
            host.removeFromSuperview()
            buttonHosts.removeValue(forKey: id)
            buttons.removeValue(forKey: id)
        }

        // 3. Native embedded <native-view> subviews via per-instance viewRegistry
        var liveNativeIds = Set<UInt32>()
        for desc in snap.nativeViews {
            if let existing = nativeViewHosts[desc.nodeId], existing.viewType == desc.viewType {
                liveNativeIds.insert(desc.nodeId)
                viewRegistry.updateView(existing.view, viewType: desc.viewType, properties: desc.properties, attributes: desc.attributes)
                if let tid = desc.testId, existing.view.accessibilityIdentifier() != tid {
                    existing.view.setAccessibilityIdentifier(tid)
                }
                existing.host.apply(clipRect: desc.clipRect, contentFrame: desc.frame, world: desc.world,
                                    opacity: desc.opacity, radii: desc.radii, zOrder: desc.order + 750,
                                    enclosingScrollIds: desc.enclosingScrollIds)
                existing.view.frame = existing.host.contentView.bounds
            } else if let created = viewRegistry.createView(nodeId: desc.nodeId, viewType: desc.viewType, properties: desc.properties, attributes: desc.attributes) {
                if let stale = nativeViewHosts.removeValue(forKey: desc.nodeId) {
                    stale.host.removeFromSuperview()
                }
                liveNativeIds.insert(desc.nodeId)
                if let tid = desc.testId {
                    created.setAccessibilityIdentifier(tid)
                }
                let host = LakeportNSClipHostView(frame: desc.clipRect)
                host.contentView.addSubview(created)
                addSubview(host)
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

        // 4. Unified NSAccessibility tree
        let errLabelMap = errorLabels.mapValues(\.label)
        accessibleNodes = buildAppKitAccessibilityElements(
            parent: self,
            snapshot: snap,
            events: presentation.events,
            buttons: buttons,
            textFields: textFields,
            textViewScrolls: textViewScrolls,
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

    // MARK: - NSButton Action

    @objc private func handleButtonClick(_ sender: LakeportNSButton) {
        guard let active, let node = active.bitmap.assets.frame.node(Int64(sender.nodeId)),
              node.enabled, node.subscribes(to: 0) else { return }
        _ = active.events.element(sender.nodeId, .click)
    }

    // MARK: - NSTextFieldDelegate & NSTextInputClient IME Handling

    public func controlTextDidBeginEditing(_ obj: Notification) {
        guard !isRestoringFocus, let field = obj.object as? NSTextField, let ctrl = field as? LakeportNSTextControl else { return }
        focusedNodeId = Int64(ctrl.nodeId)
        if let active {
            _ = active.events.element(ctrl.nodeId, .focus(true))
        }
        if let session, session.setInteraction(hover: hoveredNodeId, active: activeNodeId, focus: focusedNodeId) {
            try? session.relayoutInteraction()
        }
    }

    public func controlTextDidChange(_ obj: Notification) {
        guard let field = obj.object as? NSTextField, let ctrl = field as? LakeportNSTextControl,
              !ctrl.isSyncing, let active else { return }
        if ctrl.isReadOnly {
            if field.stringValue != ctrl.lastObservedText {
                ctrl.isSyncing = true
                field.stringValue = ctrl.lastObservedText
                ctrl.isSyncing = false
            }
            return
        }
        var current = field.stringValue
        if let maxLen = ctrl.maxLength, maxLen >= 0, current.count > maxLen {
            current = String(current.prefix(maxLen))
            ctrl.isSyncing = true
            field.stringValue = current
            ctrl.isSyncing = false
        }
        let hasMarked = (field.currentEditor() as? NSTextView)?.hasMarkedText() ?? false
        if hasMarked {
            if !ctrl.activeComposition {
                ctrl.compositionSeq &+= 1
                if ctrl.compositionSeq == 0 { ctrl.compositionSeq = 1 }
                ctrl.activeComposition = true
                _ = active.events.text(ctrl.nodeId, .init(.compositionStart, sequence: ctrl.compositionSeq, text: ctrl.lastObservedText))
            }
            _ = active.events.text(ctrl.nodeId, .init(.compositionUpdate, sequence: ctrl.compositionSeq, text: current))
        } else {
            if ctrl.activeComposition {
                let seq = ctrl.compositionSeq
                ctrl.activeComposition = false
                _ = active.events.text(ctrl.nodeId, .init(.compositionEnd, sequence: seq, text: current))
                _ = active.events.input(ctrl.nodeId, current, sequence: seq)
            } else {
                _ = active.events.input(ctrl.nodeId, current)
                if !hasActiveInputComposition {
                    session?.notifyMarkedTextCompositionEnded()
                }
            }
        }
        ctrl.lastObservedText = current
    }

    public func controlTextDidEndEditing(_ obj: Notification) {
        guard let field = obj.object as? NSTextField, let ctrl = field as? LakeportNSTextControl else { return }
        if ctrl.activeComposition, let active {
            let seq = ctrl.compositionSeq
            ctrl.activeComposition = false
            _ = active.events.text(ctrl.nodeId, .init(.compositionEnd, sequence: seq, text: field.stringValue))
        }
        if focusedNodeId == Int64(ctrl.nodeId) { focusedNodeId = -1 }
        if let active {
            _ = active.events.element(ctrl.nodeId, .focus(false))
        }
        if let session, session.setInteraction(hover: hoveredNodeId, active: activeNodeId, focus: focusedNodeId) {
            try? session.relayoutInteraction()
        }
    }

    public func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        guard let ctrl = control as? LakeportNSTextControl else { return false }
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            if let active {
                _ = active.events.element(ctrl.nodeId, .key(down: true, key: "Enter", code: "Enter", repeatKey: false, modifiers: .init()))
                _ = active.events.element(ctrl.nodeId, .key(down: false, key: "Enter", code: "Enter", repeatKey: false, modifiers: .init()))
            }
            return true
        }
        return false
    }

    // MARK: - NSTextViewDelegate (Multiline + IME)

    private func handleTextViewFocus(nodeId: UInt32, focused: Bool) {
        if isRestoringFocus { return }
        if focused {
            focusedNodeId = Int64(nodeId)
        } else if focusedNodeId == Int64(nodeId) {
            focusedNodeId = -1
        }
        if let active {
            _ = active.events.element(nodeId, .focus(focused))
        }
        if let session, session.setInteraction(hover: hoveredNodeId, active: activeNodeId, focus: focusedNodeId) {
            try? session.relayoutInteraction()
        }
    }

    public func textDidChange(_ notification: Notification) {
        guard let tv = notification.object as? LakeportNSTextView, !tv.isSyncing, let active else { return }
        if tv.isReadOnly {
            if tv.string != tv.lastObservedText {
                tv.isSyncing = true
                tv.string = tv.lastObservedText
                tv.isSyncing = false
            }
            return
        }
        tv.needsDisplay = true
        var current = tv.string
        if let maxLen = tv.maxLength, maxLen >= 0, current.count > maxLen {
            current = String(current.prefix(maxLen))
            tv.isSyncing = true
            tv.string = current
            tv.isSyncing = false
        }
        let hasMarked = tv.hasMarkedText()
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

    // MARK: - Mouse, Hover, NSCursor & GPU-Composited Trackpad Scroll

    private func handleLongPressBegan(nodeId: UInt32, point: CGPoint) {
        if let currentGesture = gesture {
            gesture = nil
            NativeBitmapPointer.send(.cancel, point: point, gesture: currentGesture, current: active)
            if activeNodeId != -1 {
                activeNodeId = -1
                if let session, session.setInteraction(hover: hoveredNodeId, active: -1, focus: focusedNodeId) {
                    try? session.relayoutInteraction()
                }
            }
        }
        onLongPress?(nodeId, point)
    }

    public override func mouseMoved(with event: NSEvent) {
        guard let active else { return }
        let pt = convert(event.locationInWindow, from: nil)
        let node = active.bitmap.assets.frame.hitTest(x: Float(pt.x), y: Float(pt.y), interactive: false)
        let nextHover = node?.id ?? -1
        let cursor = node.map { nsCursor(for: $0.cursorRawValue, nodeKind: $0.kind, isLink: $0.enclosingLink != nil) } ?? .arrow
        if cursor !== activeCursor {
            activeCursor = cursor
            cursor.set()
        }
        if nextHover != hoveredNodeId {
            hoveredNodeId = nextHover
            if let session, session.setInteraction(hover: hoveredNodeId, active: activeNodeId, focus: focusedNodeId) {
                try? session.relayoutInteraction()
            }
        }
    }

    public override func mouseExited(with event: NSEvent) {
        if activeCursor !== NSCursor.arrow {
            activeCursor = .arrow
            NSCursor.arrow.set()
        }
        if hoveredNodeId != -1 {
            hoveredNodeId = -1
            if let session, session.setInteraction(hover: -1, active: activeNodeId, focus: focusedNodeId) {
                try? session.relayoutInteraction()
            }
        }
    }

    public override func scrollWheel(with event: NSEvent) {
        guard let active, let session,
              let doc = lp_native_frame_document(active.bitmap.assets.frame.pointer) else {
            super.scrollWheel(with: event)
            return
        }
        let isGestureEnd = (event.phase == .ended || event.phase == .cancelled) && event.momentumPhase.isEmpty
        let isMomentumEnd = (event.momentumPhase == .ended || event.momentumPhase == .cancelled)
        let isSettling = isGestureEnd || isMomentumEnd

        let pt = convert(event.locationInWindow, from: nil)
        let scale: CGFloat = event.hasPreciseScrollingDeltas ? 1.0 : 28.0
        let dx = Float(-event.scrollingDeltaX * scale)
        let dy = Float(-event.scrollingDeltaY * scale)

        guard abs(dx) > 0.01 || abs(dy) > 0.01 else {
            if isSettling && (rasterizer.hasActiveScrollComposite || rasterizer.hasPendingWork) {
                let publishedViaEvent = flushPendingScrollEvents()
                rasterizer.markAllScrollsSettled()
                if !publishedViaEvent {
                    try? session.relayoutInteraction()
                }
                updateDisplayClockActivity()
            }
            return
        }

        let settleSnap = isSettling || !event.hasPreciseScrollingDeltas
        guard let step = rasterizer.resolveMacScrollStep(
            doc: doc,
            point: pt,
            deltaX: dx,
            deltaY: dy,
            settleSnap: settleSnap
        ) else {
            if isSettling && (rasterizer.hasActiveScrollComposite || rasterizer.hasPendingWork) {
                let publishedViaEvent = flushPendingScrollEvents()
                rasterizer.markAllScrollsSettled()
                if !publishedViaEvent {
                    try? session.relayoutInteraction()
                }
                updateDisplayClockActivity()
            }
            return
        }

        let movedId = step.nodeId
        // 1. Update canonical scroll offset in C11 model (O(1), no full-screen CPU redraw per tick).
        _ = session.setScroll(nodeId: movedId, x: step.x, y: step.y)

        let validNodeId = movedId >= 0 && movedId <= Int64(UInt32.max)
        if validNodeId,
           let fnode = active.bitmap.assets.frame.node(movedId),
           fnode.subscribes(to: 9) {
            rasterizer.enqueueScrollEvent(
                nodeId: UInt32(movedId),
                x: step.x,
                y: step.y,
                deltaX: step.x - step.prevX,
                deltaY: step.y - step.prevY
            )
        }

        if isSettling {
            let publishedViaEvent = flushPendingScrollEvents()
            if validNodeId {
                rasterizer.markScrollSettled(nodeId: UInt32(movedId))
            } else {
                rasterizer.clearScrollComposites()
            }
            if !publishedViaEvent {
                try? session.relayoutInteraction()
            }
            updateDisplayClockActivity()
            return
        }

        // 2. Composite scroll offset smoothly via CoreAnimation CALayer transform + overlay shift.
        if validNodeId, let hostLayer = layer {
            rasterizer.applyScrollOffset(
                nodeId: UInt32(movedId),
                offset: CGPoint(x: CGFloat(step.x), y: CGFloat(step.y)),
                on: hostLayer,
                scheduleWheelSettle: !event.hasPreciseScrollingDeltas
            )
            applyActiveScrollDeltasToOverlays()
        } else {
            try? session.relayoutInteraction()
        }
        updateDisplayClockActivity()
    }

    private func normalizeKeyName(for event: NSEvent) -> String {
        if let special = event.specialKey {
            switch special {
            case .upArrow: return "ArrowUp"
            case .downArrow: return "ArrowDown"
            case .leftArrow: return "ArrowLeft"
            case .rightArrow: return "ArrowRight"
            case .home: return "Home"
            case .end: return "End"
            case .pageUp: return "PageUp"
            case .pageDown: return "PageDown"
            case .delete, .deleteForward: return "Delete"
            case .backspace: return "Backspace"
            case .tab, .backTab: return "Tab"
            case .enter, .carriageReturn, .newline: return "Enter"
            default: break
            }
        }
        let raw = event.charactersIgnoringModifiers ?? ""
        switch raw {
        case "\u{001B}": return "Escape"
        case "\r", "\n", "\u{0003}": return "Enter"
        case "\u{007F}", "\u{0008}": return "Backspace"
        case "\t", "\u{0019}": return "Tab"
        default: return raw
        }
    }

    private func rootMostKeySubscriber(in frame: NativeFrame, eventKind: UInt32) -> NativeFrameNode? {
        guard let root = frame.root else { return nil }
        var queue: [NativeFrameNode] = [root]
        var idx = 0
        while idx < queue.count {
            let cur = queue[idx]
            idx += 1
            if cur.enabled && cur.subscribes(to: eventKind) {
                return cur
            }
            for child in cur.children {
                queue.append(child)
            }
        }
        return nil
    }

    private func resolveKeyTarget(in frame: NativeFrame, eventKind: UInt32) -> NativeFrameNode? {
        if focusedNodeId >= 0, focusedNodeId <= Int64(UInt32.max) {
            var cur = frame.node(focusedNodeId)
            while let node = cur {
                if node.enabled && node.subscribes(to: eventKind) {
                    return node
                }
                cur = node.parent
            }
            return nil
        }
        return rootMostKeySubscriber(in: frame, eventKind: eventKind)
    }

    public override func keyDown(with event: NSEvent) {
        guard let active else {
            super.keyDown(with: event)
            return
        }
        let frame = active.bitmap.assets.frame
        let key = normalizeKeyName(for: event)
        let code = "Hardware\(event.keyCode)"
        let mods = nsModifiers(from: event.modifierFlags)
        var delivered = false
        if let target = resolveKeyTarget(in: frame, eventKind: 5), target.id >= 0, target.id <= Int64(UInt32.max) {
            delivered = active.events.element(UInt32(target.id), .key(down: true, key: key, code: code, repeatKey: event.isARepeat, modifiers: mods))
        }
        if focusedNodeId >= 0, focusedNodeId <= Int64(UInt32.max),
           let node = frame.node(focusedNodeId), node.enabled {
            let raw = event.charactersIgnoringModifiers ?? ""
            if (raw == " " || raw == "\r") && node.kind == LP_LN_BUTTON.rawValue && node.subscribes(to: 0) {
                _ = active.events.element(UInt32(focusedNodeId), .click)
                return
            } else if (raw == "\r" || raw == "\u{0003}") && node.isLink {
                if node.subscribes(to: 0) {
                    _ = active.events.element(UInt32(focusedNodeId), .click)
                    return
                } else if let url = NativeBitmapPointer.safeExternalURL(for: node.attribute("href")) {
                    _ = NativeBitmapPointer.openExternalURL(url)
                    return
                }
            }
        }
        if !delivered {
            super.keyDown(with: event)
        }
    }

    public override func keyUp(with event: NSEvent) {
        guard let active else {
            super.keyUp(with: event)
            return
        }
        let frame = active.bitmap.assets.frame
        guard let target = resolveKeyTarget(in: frame, eventKind: 6), target.id >= 0, target.id <= Int64(UInt32.max) else {
            super.keyUp(with: event)
            return
        }
        let key = normalizeKeyName(for: event)
        let code = "Hardware\(event.keyCode)"
        if !active.events.element(UInt32(target.id), .key(down: false, key: key, code: code, repeatKey: false, modifiers: nsModifiers(from: event.modifierFlags))) {
            super.keyUp(with: event)
        }
    }

    public override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let pt = convert(event.locationInWindow, from: nil)
        guard gesture == nil, nextPointer < UInt64.max, let active,
              let node = NativeBitmapPointer.target(active, point: pt),
              node.id >= 0, node.id <= Int64(UInt32.max), node.enabled else { return }
        let next = NativeBitmapGesture(epoch: active.bitmap.assets.frame.epoch, serial: UInt32(node.id), pointer: nextPointer)
        nextPointer += 1
        gesture = next
        activeNodeId = node.id
        if let session, session.setInteraction(hover: hoveredNodeId, active: activeNodeId, focus: focusedNodeId) {
            try? session.relayoutInteraction()
        }
        NativeBitmapPointer.send(.down, point: pt, gesture: next, current: self.active, modifiers: nsModifiers(from: event.modifierFlags))
    }

    public override func mouseDragged(with event: NSEvent) {
        guard let gesture else { return }
        let pt = convert(event.locationInWindow, from: nil)
        NativeBitmapPointer.send(.move, point: pt, gesture: gesture, current: active, modifiers: nsModifiers(from: event.modifierFlags))
    }

    public override func mouseUp(with event: NSEvent) {
        guard let gesture else { return }
        let pt = convert(event.locationInWindow, from: nil)
        defer {
            self.gesture = nil
            if activeNodeId != -1 {
                activeNodeId = -1
                if let session, session.setInteraction(hover: hoveredNodeId, active: -1, focus: focusedNodeId) {
                    try? session.relayoutInteraction()
                }
            }
        }
        NativeBitmapPointer.send(.up, point: pt, gesture: gesture, current: active, modifiers: nsModifiers(from: event.modifierFlags))
        if !gestureCoordinator.isLongPressActive {
            NativeBitmapPointer.click(point: pt, gesture: gesture, current: active)
        }
    }
}
#endif
#endif
