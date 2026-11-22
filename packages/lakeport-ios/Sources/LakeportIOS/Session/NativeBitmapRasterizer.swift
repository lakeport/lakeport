#if canImport(CoreGraphics) && canImport(CoreText) && canImport(QuartzCore)
import CLakeportLP2
import CoreGraphics
import Foundation
import QuartzCore

/// Manages the cached canonical backing `CGImage` and GPU CoreAnimation scroll-offset
/// sublayer compositing so scroll ticks translate layers on the GPU instead of rebuilding
/// layout and re-rasterizing a full-screen CPU `CGContext` bitmap on every scroll tick.
@MainActor
internal final class NativeBitmapRasterizer {
    @MainActor
    private final class ScrollCompositeLayer {
        let clipLayer = CALayer()
        let contentLayer = CALayer()
        var visibleFrame: CGRect = .zero
        var baseOffset: CGPoint = .zero
        var currentOffset: CGPoint = .zero
        var croppedBackingImage: CGImage?
        var croppedImageIdentity: ObjectIdentifier?

        init() {
            clipLayer.masksToBounds = true
            clipLayer.actions = Self.disabledActions
            contentLayer.actions = Self.disabledActions
            contentLayer.contentsGravity = .resize
            clipLayer.addSublayer(contentLayer)
        }

        private static let disabledActions: [String: CAAction] = [
            "bounds": NSNull(),
            "position": NSNull(),
            "frame": NSNull(),
            "transform": NSNull(),
            "sublayerTransform": NSNull(),
            "contents": NSNull(),
            "backgroundColor": NSNull(),
            "hidden": NSNull(),
            "opacity": NSNull()
        ]
    }

    internal struct PendingScrollEvent {
        let nodeId: UInt32
        let x: Float
        let y: Float
        let deltaX: Float
        let deltaY: Float
    }

    internal struct ResolvedMacScrollStep {
        let nodeId: Int64
        let x: Float
        let y: Float
        let prevX: Float
        let prevY: Float
    }

    private let compositeRootLayer = CALayer()
    private var backingImage: CGImage?
    private var backingViewport: NativeViewport?
    private var scrollDescriptors: [UInt32: NativeScrollDescriptor] = [:]
    private var baseScrollOffsets: [UInt32: CGPoint] = [:]
    private var liveScrollOffsets: [UInt32: CGPoint] = [:]
    private var scrollLayers: [UInt32: ScrollCompositeLayer] = [:]
    private var activeScrollingIds: Set<UInt32> = []

    // Dirty invalidation & paced refresh state
    private var needsRasterRefresh = false
    private var settleDeadline: CFTimeInterval?
    private var lastRefreshTimestamp: CFTimeInterval = 0
    private var pendingScrollEvents: [UInt32: PendingScrollEvent] = [:]

    /// Minimum interval between paced mid-scroll CPU re-rasterizations (seconds).
    private let midScrollRefreshInterval: CFTimeInterval = 0.12
    /// Delay after the last non-phased scroll tick before committing a settled raster (seconds).
    private let wheelSettleDelay: CFTimeInterval = 0.09

    init() {
        compositeRootLayer.backgroundColor = nil
        compositeRootLayer.isOpaque = false
        compositeRootLayer.masksToBounds = true
        compositeRootLayer.zPosition = 0
        compositeRootLayer.actions = [
            "bounds": NSNull(),
            "position": NSNull(),
            "frame": NSNull(),
            "sublayers": NSNull()
        ]
    }

    var hasActiveScrollComposite: Bool {
        !scrollLayers.isEmpty
    }

    var hasPendingWork: Bool {
        needsRasterRefresh || settleDeadline != nil || !pendingScrollEvents.isEmpty
    }

    /// Publishes the canonical `CGImage` onto `hostLayer.contents` (keeping headless PNG
    /// snapshots exact) and refreshes scroll descriptors / cached backing state.
    func commitPresentation(_ presentation: NativeBitmapPresentation, on hostLayer: CALayer) {
        let image = presentation.bitmap.image
        let viewport = presentation.bitmap.assets.viewport
        backingImage = image
        backingViewport = viewport

        hostLayer.contentsScale = CGFloat(viewport.density)
        hostLayer.contents = image

        if compositeRootLayer.superlayer !== hostLayer {
            hostLayer.insertSublayer(compositeRootLayer, at: 0)
        }
        compositeRootLayer.frame = CGRect(x: 0, y: 0, width: CGFloat(viewport.width), height: CGFloat(viewport.height))

        var nextDescriptors: [UInt32: NativeScrollDescriptor] = [:]
        var nextBaseOffsets: [UInt32: CGPoint] = [:]
        for desc in presentation.snapshot.scrolls {
            nextDescriptors[desc.nodeId] = desc
            nextBaseOffsets[desc.nodeId] = desc.scrollOffset
        }
        scrollDescriptors = nextDescriptors
        baseScrollOffsets = nextBaseOffsets

        // Reconcile active scroll layers against the freshly rasterized backing image.
        var staleLayerIds: [UInt32] = []
        for (id, layerEntry) in scrollLayers {
            guard let desc = nextDescriptors[id] else {
                staleLayerIds.append(id)
                continue
            }
            let liveOffset = liveScrollOffsets[id] ?? desc.scrollOffset
            let residualDx = liveOffset.x - desc.scrollOffset.x
            let residualDy = liveOffset.y - desc.scrollOffset.y
            if !activeScrollingIds.contains(id) || (abs(residualDx) < 0.5 && abs(residualDy) < 0.5) {
                staleLayerIds.append(id)
                liveScrollOffsets[id] = desc.scrollOffset
            } else {
                updateScrollCompositeLayer(layerEntry, descriptor: desc, liveOffset: liveOffset, viewport: viewport, backingImage: image)
            }
        }
        for id in staleLayerIds {
            if let removed = scrollLayers.removeValue(forKey: id) {
                removed.clipLayer.removeFromSuperlayer()
            }
        }

        // Remove live offsets for scroll containers that no longer exist.
        for id in Array(liveScrollOffsets.keys) where nextDescriptors[id] == nil {
            liveScrollOffsets.removeValue(forKey: id)
            activeScrollingIds.remove(id)
            pendingScrollEvents.removeValue(forKey: id)
        }

        needsRasterRefresh = false
        lastRefreshTimestamp = CACurrentMediaTime()
    }

    /// Clears all backing and transient scroll composite state on retirement/teardown.
    func reset(on hostLayer: CALayer?) {
        backingImage = nil
        backingViewport = nil
        scrollDescriptors.removeAll()
        baseScrollOffsets.removeAll()
        liveScrollOffsets.removeAll()
        activeScrollingIds.removeAll()
        pendingScrollEvents.removeAll()
        needsRasterRefresh = false
        settleDeadline = nil
        for entry in scrollLayers.values {
            entry.clipLayer.removeFromSuperlayer()
        }
        scrollLayers.removeAll()
        compositeRootLayer.removeFromSuperlayer()
        hostLayer?.contents = nil
    }

    func currentScrollOffset(for nodeId: UInt32, fallback: CGPoint = .zero) -> CGPoint {
        if let live = liveScrollOffsets[nodeId] { return live }
        if let base = baseScrollOffsets[nodeId] { return base }
        return fallback
    }

    /// Returns the active GPU translation delta `(liveOffset - baseRasterizedOffset)` for a
    /// scroll container, or `.zero` when synchronized with the backing `CGImage`.
    func activeScrollDelta(for nodeId: UInt32) -> CGPoint {
        guard let live = liveScrollOffsets[nodeId], let base = baseScrollOffsets[nodeId] else {
            return .zero
        }
        return CGPoint(x: live.x - base.x, y: live.y - base.y)
    }

    /// Returns the cumulative active GPU scroll delta across all enclosing scroll containers.
    func cumulativeScrollDelta(for enclosingScrollIds: [UInt32]) -> CGPoint {
        guard !enclosingScrollIds.isEmpty, !scrollLayers.isEmpty else { return .zero }
        var dx: CGFloat = 0
        var dy: CGFloat = 0
        for id in enclosingScrollIds {
            let d = activeScrollDelta(for: id)
            dx += d.x
            dy += d.y
        }
        return CGPoint(x: dx, y: dy)
    }

    func beginScrollInteraction(nodeId: UInt32) {
        activeScrollingIds.insert(nodeId)
        settleDeadline = nil
    }

    /// Applies a scroll offset change using GPU CoreAnimation `CALayer` transforms without
    /// rebuilding layout or rasterizing a full-screen CPU `CGImage` on every tick.
    /// Marks `needsRasterRefresh` when the scroll distance crosses the dirty threshold so
    /// newly scrolled-in regions refresh on a paced display-link tick.
    func applyScrollOffset(nodeId: UInt32, offset: CGPoint, on hostLayer: CALayer, scheduleWheelSettle: Bool = false) {
        activeScrollingIds.insert(nodeId)
        liveScrollOffsets[nodeId] = offset

        guard let desc = scrollDescriptors[nodeId],
              let image = backingImage,
              let viewport = backingViewport else {
            needsRasterRefresh = true
            return
        }

        let visibleFrame = desc.frame.intersection(desc.clipRect)
        guard !visibleFrame.isNull && visibleFrame.width > 1 && visibleFrame.height > 1 else {
            needsRasterRefresh = true
            return
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if compositeRootLayer.superlayer !== hostLayer {
            hostLayer.insertSublayer(compositeRootLayer, at: 0)
            compositeRootLayer.frame = CGRect(x: 0, y: 0, width: CGFloat(viewport.width), height: CGFloat(viewport.height))
        }
        let entry: ScrollCompositeLayer
        if let existing = scrollLayers[nodeId] {
            entry = existing
        } else {
            entry = ScrollCompositeLayer()
            compositeRootLayer.addSublayer(entry.clipLayer)
            scrollLayers[nodeId] = entry
        }
        updateScrollCompositeLayer(entry, descriptor: desc, liveOffset: offset, viewport: viewport, backingImage: image)
        CATransaction.commit()

        let base = baseScrollOffsets[nodeId] ?? desc.scrollOffset
        let dx = abs(offset.x - base.x)
        let dy = abs(offset.y - base.y)
        let dirtyThresholdX = max(24.0, visibleFrame.width * 0.25)
        let dirtyThresholdY = max(24.0, visibleFrame.height * 0.25)
        if dx >= dirtyThresholdX || dy >= dirtyThresholdY {
            needsRasterRefresh = true
        }
        if scheduleWheelSettle {
            settleDeadline = CACurrentMediaTime() + wheelSettleDelay
        }
    }

    func enqueueScrollEvent(nodeId: UInt32, x: Float, y: Float, deltaX: Float, deltaY: Float) {
        if let existing = pendingScrollEvents[nodeId] {
            pendingScrollEvents[nodeId] = PendingScrollEvent(
                nodeId: nodeId,
                x: x,
                y: y,
                deltaX: existing.deltaX + deltaX,
                deltaY: existing.deltaY + deltaY
            )
        } else {
            pendingScrollEvents[nodeId] = PendingScrollEvent(
                nodeId: nodeId,
                x: x,
                y: y,
                deltaX: deltaX,
                deltaY: deltaY
            )
        }
    }

    func drainPendingScrollEvents() -> [PendingScrollEvent] {
        guard !pendingScrollEvents.isEmpty else { return [] }
        let events = Array(pendingScrollEvents.values)
        pendingScrollEvents.removeAll()
        return events
    }

    /// Marks the scroll interaction finished and tears down transient composite sublayers
    /// once the authoritative settled frame is ready to be rasterized.
    func markScrollSettled(nodeId: UInt32) {
        activeScrollingIds.remove(nodeId)
        settleDeadline = nil
        needsRasterRefresh = false
        clearScrollComposites()
    }

    /// Marks all active scroll interactions settled (used when trackpad gesture/momentum ends with zero delta).
    func markAllScrollsSettled() {
        activeScrollingIds.removeAll()
        settleDeadline = nil
        needsRasterRefresh = false
        clearScrollComposites()
    }

    func clearScrollComposites() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for entry in scrollLayers.values {
            entry.clipLayer.removeFromSuperlayer()
        }
        scrollLayers.removeAll()
        CATransaction.commit()
    }

    /// Evaluates on each DisplayLink tick whether a paced mid-scroll refresh or settle refresh
    /// should execute now. Returns `(shouldRelayout, didSettle)`.
    func consumeTickRefresh(timestamp: CFTimeInterval) -> (shouldRelayout: Bool, didSettle: Bool) {
        let now = timestamp > 0 ? timestamp : CACurrentMediaTime()
        if let deadline = settleDeadline, now >= deadline {
            settleDeadline = nil
            activeScrollingIds.removeAll()
            needsRasterRefresh = false
            return (true, true)
        }
        if needsRasterRefresh && (now - lastRefreshTimestamp >= midScrollRefreshInterval) {
            needsRasterRefresh = false
            lastRefreshTimestamp = now
            return (true, false)
        }
        return (false, false)
    }

    /// Resolves a macOS trackpad/mouse wheel delta against LIVE GPU scroll offsets (matching
    /// `lp_scroll_chain_step`'s CSS `overscroll-behavior` chaining and `lp_scroll_snap_resolve`)
    /// so consecutive scroll ticks accumulate cleanly without requiring a CPU layout rebuild per tick.
    func resolveMacScrollStep(doc: UnsafePointer<LpStyledDocument>,
                              point: CGPoint,
                              deltaX: Float,
                              deltaY: Float,
                              settleSnap: Bool) -> ResolvedMacScrollStep? {
        guard doc.pointee.root != nil else { return nil }
        var cur = lp_styled_doc_hit_test(doc, Float(point.x), Float(point.y), false)
        if cur == nil {
            cur = lp_styled_doc_hit_scroll_container(doc, Float(point.x), Float(point.y))
        }
        if cur == nil {
            cur = doc.pointee.root
        }

        var blockedX = false
        var blockedY = false
        var cursor = cur
        while let sc = cursor {
            let raw = sc.pointee
            let userX = raw.paint_facts.user_scroll_x
            let userY = raw.paint_facts.user_scroll_y
            if userX || userY {
                let clientW = max(0, raw.width - raw.style.border_left - raw.style.border_right -
                                     raw.scrollbar_gutter_left - raw.scrollbar_gutter_right)
                let clientH = max(0, raw.height - raw.style.border_top - raw.style.border_bottom -
                                     raw.scrollbar_gutter_bottom)
                let maxX = max(0, raw.scroll_width - clientW)
                let maxY = max(0, raw.scroll_height - clientH)

                let validId = raw.id >= 0 && raw.id <= Int64(UInt32.max)
                let live = validId ? liveScrollOffsets[UInt32(raw.id)] : nil
                let oldX = live.map { Float($0.x) } ?? raw.scroll_offset_x
                let oldY = live.map { Float($0.y) } ?? raw.scroll_offset_y

                var nx = (userX && !blockedX) ? max(0, min(maxX, oldX + deltaX)) : oldX
                var ny = (userY && !blockedY) ? max(0, min(maxY, oldY + deltaY)) : oldY

                if settleSnap && (abs(nx - oldX) > 0.01 || abs(ny - oldY) > 0.01) {
                    var snapX = nx
                    var snapY = ny
                    if lp_scroll_snap_resolve(sc, oldX, oldY, nx, ny, &snapX, &snapY) {
                        nx = snapX
                        ny = snapY
                    }
                }

                if abs(nx - oldX) > 0.01 || abs(ny - oldY) > 0.01 {
                    return ResolvedMacScrollStep(nodeId: raw.id, x: nx, y: ny, prevX: oldX, prevY: oldY)
                }

                if userX && abs(deltaX) > 0.01 && raw.style.overscroll_behavior_x != LP_OVERSCROLL_AUTO {
                    blockedX = true
                }
                if userY && abs(deltaY) > 0.01 && raw.style.overscroll_behavior_y != LP_OVERSCROLL_AUTO {
                    blockedY = true
                }
                if (abs(deltaX) <= 0.01 || blockedX) && (abs(deltaY) <= 0.01 || blockedY) {
                    return nil
                }
            }
            cursor = raw.host_parent
        }
        return nil
    }

    private func updateScrollCompositeLayer(_ entry: ScrollCompositeLayer,
                                            descriptor desc: NativeScrollDescriptor,
                                            liveOffset: CGPoint,
                                            viewport: NativeViewport,
                                            backingImage: CGImage) {
        let visibleFrame = desc.frame.intersection(desc.clipRect)
        guard !visibleFrame.isNull && visibleFrame.width > 0.5 && visibleFrame.height > 0.5 else {
            entry.clipLayer.isHidden = true
            return
        }
        entry.clipLayer.isHidden = false
        entry.clipLayer.frame = visibleFrame
        entry.clipLayer.zPosition = CGFloat(desc.order) * 0.001
        if (desc.backgroundARGB >> 24) > 0 {
            let a = CGFloat((desc.backgroundARGB >> 24) & 0xFF) / 255.0
            let r = CGFloat((desc.backgroundARGB >> 16) & 0xFF) / 255.0
            let g = CGFloat((desc.backgroundARGB >> 8) & 0xFF) / 255.0
            let b = CGFloat(desc.backgroundARGB & 0xFF) / 255.0
            entry.clipLayer.backgroundColor = CGColor(srgbRed: r, green: g, blue: b, alpha: a)
        } else {
            entry.clipLayer.backgroundColor = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
        }

        let imageId = ObjectIdentifier(backingImage)
        if entry.croppedImageIdentity != imageId || entry.visibleFrame != visibleFrame {
            let d = CGFloat(viewport.density)
            let imgBounds = CGRect(x: 0, y: 0, width: CGFloat(backingImage.width), height: CGFloat(backingImage.height))
            let cropRect = CGRect(
                x: floor(visibleFrame.minX * d),
                y: floor(visibleFrame.minY * d),
                width: ceil(visibleFrame.width * d),
                height: ceil(visibleFrame.height * d)
            ).intersection(imgBounds)
            if !cropRect.isNull && cropRect.width >= 1 && cropRect.height >= 1,
               let cropped = backingImage.cropping(to: cropRect) {
                entry.croppedBackingImage = cropped
                entry.croppedImageIdentity = imageId
                entry.visibleFrame = visibleFrame
                entry.contentLayer.contents = cropped
                entry.contentLayer.contentsScale = d
                entry.contentLayer.frame = CGRect(origin: .zero, size: visibleFrame.size)
            }
        }

        let base = baseScrollOffsets[desc.nodeId] ?? desc.scrollOffset
        entry.baseOffset = base
        entry.currentOffset = liveOffset
        let dx = liveOffset.x - base.x
        let dy = liveOffset.y - base.y
        entry.contentLayer.transform = CATransform3DMakeTranslation(-dx, -dy, 0)
    }
}
#endif
