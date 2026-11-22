import Foundation

/// Pure `position: sticky` paint-offset math (CSS Positioned Layout 3, section 3.4), shared by the UIKit / AppKit
/// renderers and the layout oracle. A sticky box is laid out in-flow exactly like `position: relative` with a zero
/// offset (layout never changes for siblings); at paint time it is shifted against the scrollport of its nearest
/// scroll container. All coordinates below are in the scroll container's content-box space (origin at the content
/// edge, i.e. padding-box origin + padding), which makes the constraint `scroll + inset` match Chromium's
/// padding-deflated sticky constraint rectangle.
///
/// Per axis: with only a start inset (`top` / `left`) the painted position is
/// `min(max(inFlow, scroll + inset), containerEnd - size)` but never above `inFlow` (Chromium never applies a negative
/// "top" delta); an end inset (`bottom` / `right`) mirrors this against `scroll + scrollport - inset - size` and the
/// container start. Both deltas are summed with the start-inset delta applied last (start wins), like Chromium.
public enum StickyPosition {
    /// One-axis sticky clamp; returns the painted position (`inFlow + delta`).
    public static func clamp(
        inFlow: Float,
        size: Float,
        scroll: Float,
        scrollportSize: Float,
        insetStart: Float?,
        insetEnd: Float?,
        containerStart: Float,
        containerEnd: Float
    ) -> Float {
        var delta: Float = 0
        if let e = insetEnd, !e.isNaN {
            let limit = scroll + scrollportSize - e
            var d = limit - (inFlow + size)
            d = Swift.max(d, containerStart - inFlow)
            if d < 0 { delta += d }
        }
        if let s = insetStart, !s.isNaN {
            let limit = scroll + s
            var d = limit - inFlow
            d = Swift.min(d, containerEnd - (inFlow + size))
            if d > 0 { delta += d }
        }
        return inFlow + delta
    }

    /// Nearest ancestor scroll container (`overflow` other than `visible` / `clip` on either axis) or the document
    /// root (`parent == nil`) of `n`, walking the DOM parent chain.
    public static func scrollContainer(of n: LayoutNode) -> LayoutNode? {
        var p = n.parent
        while let cur = p {
            if cur.parent == nil { return cur }
            if let s = cur.style, isScrollContainer(s) { return cur }
            p = cur.parent
        }
        return nil
    }

    public static func isScrollContainer(_ s: ComputedStyle) -> Bool {
        let x = s.overflowX
        let y = s.overflowY
        let xs = x == ComputedStyle.O_HIDDEN || x == ComputedStyle.O_AUTO || x == ComputedStyle.O_SCROLL
        let ys = y == ComputedStyle.O_HIDDEN || y == ComputedStyle.O_AUTO || y == ComputedStyle.O_SCROLL
        return xs || ys
    }

    /// Paint offset `(dx, dy)` of sticky box `n` for scroll offset `(scrollLeft, scrollTop)` of `scroller`
    /// (normally `scrollContainer(of: n)`). The document root's scrollport is the viewport. Returns `(0, 0)` for
    /// non-sticky or un-laid-out boxes, and is exactly `(0, 0)` at scroll `(0, 0)` whenever the box starts below
    /// `inset` (the in-flow position).
    public static func paintOffset(
        _ n: LayoutNode,
        scroller: LayoutNode,
        scrollLeft: Float,
        scrollTop: Float,
        viewportWidth: Float,
        viewportHeight: Float
    ) -> (dx: Float, dy: Float) {
        guard n.laidOut, let s = n.style, s.isSticky(), let parent = n.parent, let ss = scroller.style else {
            return (0, 0)
        }
        let isRoot = scroller.parent == nil
        let originX = scroller.absX + scroller.padLeft
        let originY = scroller.absY + scroller.padTop
        let outerW = isRoot ? Swift.max(viewportWidth, 0) : scroller.width
        let outerH = isRoot ? Swift.max(viewportHeight, 0) : scroller.height
        let portW = Swift.max(0, outerW - scroller.padLeft - scroller.padRight)
        let portH = Swift.max(0, outerH - scroller.padTop - scroller.padBottom)

        let cbW = Swift.max(0, parent.width - parent.padLeft - parent.padRight)
        func inset(_ l: CssLength, _ basis: Float) -> Float? {
            if l.isAuto || !l.isValue { return nil }
            let v = l.resolve(percentBasisPx: basis, emPx: s.fontSize, viewportWidth: viewportWidth, viewportHeight: viewportHeight)
            return v.isNaN ? nil : v
        }
        let top = inset(s.top, portH)
        let bottom = inset(s.bottom, portH)
        let left = inset(s.left, portW)
        let right = inset(s.right, portW)
        if top == nil && bottom == nil && left == nil && right == nil { return (0, 0) }

        let mT = Self.marginPx(s.marginTop, cbW, s)
        let mB = Self.marginPx(s.marginBottom, cbW, s)
        let mL = Self.marginPx(s.marginLeft, cbW, s)
        let mR = Self.marginPx(s.marginRight, cbW, s)

        // Containing block content box in scroller content coordinates (a scroller containing block contributes
        // its whole scrollable content extent, not just its client box).
        var cStartX: Float
        var cEndX: Float
        var cStartY: Float
        var cEndY: Float
        if parent === scroller {
            let padContentL = scroller.padLeft - ss.borderLeft
            let padContentR = scroller.padRight - ss.borderRight
            let padContentT = scroller.padTop - ss.borderTop
            let padContentB = scroller.padBottom - ss.borderBottom
            let extW = isRoot ? Swift.max(scroller.scrollWidth, viewportWidth) : Swift.max(scroller.scrollWidth, scroller.width - ss.borderLeft - ss.borderRight)
            let extH = isRoot ? Swift.max(scroller.scrollHeight, viewportHeight) : Swift.max(scroller.scrollHeight, scroller.height - ss.borderTop - ss.borderBottom)
            cStartX = 0
            cStartY = 0
            cEndX = Swift.max(0, extW - padContentL - padContentR)
            cEndY = Swift.max(0, extH - padContentT - padContentB)
        } else {
            cStartX = parent.absX + parent.padLeft - originX
            cStartY = parent.absY + parent.padTop - originY
            cEndX = parent.absX + parent.width - parent.padRight - originX
            cEndY = parent.absY + parent.height - parent.padBottom - originY
        }
        cStartX += mL
        cEndX -= mR
        cStartY += mT
        cEndY -= mB

        let inX = n.absX - originX
        let inY = n.absY - originY
        let px = (left == nil && right == nil) ? inX : clamp(
            inFlow: inX, size: n.width, scroll: scrollLeft, scrollportSize: portW,
            insetStart: left, insetEnd: right, containerStart: cStartX, containerEnd: cEndX
        )
        let py = (top == nil && bottom == nil) ? inY : clamp(
            inFlow: inY, size: n.height, scroll: scrollTop, scrollportSize: portH,
            insetStart: top, insetEnd: bottom, containerStart: cStartY, containerEnd: cEndY
        )
        return (px - inX, py - inY)
    }

    private static func marginPx(_ l: CssLength, _ basis: Float, _ s: ComputedStyle) -> Float {
        if !l.isValue { return 0 }
        let v = l.resolve(percentBasisPx: basis, emPx: s.fontSize, viewportWidth: 0, viewportHeight: 0)
        return v.isNaN ? 0 : v
    }
}
