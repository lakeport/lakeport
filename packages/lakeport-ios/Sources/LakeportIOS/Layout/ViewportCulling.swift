import Foundation

/// Pure viewport culling for scroll containers (shared by the UIKit and AppKit renderers).
///
/// Layout is never affected: the engine always lays out every child; culling only decides which of a scroll
/// container's `hostChildren` get a native view / layer materialized. A container is culled only when it scrolls and
/// hosts more than `threshold` children. A child is kept when its border box intersects the visible scrollport
/// expanded by `overscan` viewports on every side (default one viewport), or when its paint may escape its box
/// (`position: sticky`, non-identity `transform`), so materialization is O(visible) for long lists.
public enum ViewportCulling {
    public static let threshold = 64
    public static let defaultOverscan: Float = 1.0

    public static func shouldCull(_ scroller: LayoutNode) -> Bool {
        (scroller.scrollX || scroller.scrollY) && scroller.hostChildren.count > threshold
    }

    /// Visible rect (in the scroller's border-box coordinate space, i.e. the space of `hostChildren[i].x/y`)
    /// expanded by the overscan.
    public static func cullRect(
        _ scroller: LayoutNode,
        scrollLeft: Float,
        scrollTop: Float,
        viewportWidth: Float,
        viewportHeight: Float,
        overscan: Float = defaultOverscan
    ) -> (x: Float, y: Float, w: Float, h: Float) {
        let s = scroller.style
        let bl = s?.borderLeft ?? 0
        let bt = s?.borderTop ?? 0
        let isRoot = scroller.parent == nil
        let clientW = isRoot ? viewportWidth : Swift.max(0, scroller.width - bl - (s?.borderRight ?? 0))
        let clientH = isRoot ? viewportHeight : Swift.max(0, scroller.height - bt - (s?.borderBottom ?? 0))
        let ox = clientW * Swift.max(0, overscan)
        let oy = clientH * Swift.max(0, overscan)
        return (bl + scrollLeft - ox, bt + scrollTop - oy, clientW + 2 * ox, clientH + 2 * oy)
    }

    /// Indices of `frames` intersecting `rect` (zero-size boxes on the boundary count as visible).
    public static func visibleIndices(
        frames: [(x: Float, y: Float, w: Float, h: Float)],
        rect: (x: Float, y: Float, w: Float, h: Float)
    ) -> [Int] {
        var out: [Int] = []
        let rx1 = rect.x + rect.w
        let ry1 = rect.y + rect.h
        for (i, f) in frames.enumerated() {
            if f.x <= rx1 && f.x + f.w >= rect.x && f.y <= ry1 && f.y + f.h >= rect.y {
                out.append(i)
            }
        }
        return out
    }

    /// The `hostChildren` of `scroller` to materialize (paint order preserved). Returns all host children when the
    /// container is not culled.
    public static func materializedChildren(
        _ scroller: LayoutNode,
        scrollLeft: Float,
        scrollTop: Float,
        viewportWidth: Float,
        viewportHeight: Float,
        overscan: Float = defaultOverscan
    ) -> [LayoutNode] {
        let kids = scroller.hostChildren
        if !shouldCull(scroller) { return kids }
        let r = cullRect(
            scroller,
            scrollLeft: scrollLeft,
            scrollTop: scrollTop,
            viewportWidth: viewportWidth,
            viewportHeight: viewportHeight,
            overscan: overscan
        )
        let rx1 = r.x + r.w
        let ry1 = r.y + r.h
        var out: [LayoutNode] = []
        for c in kids {
            if let cs = c.style, cs.isSticky() || !cs.transform.isIdentity {
                out.append(c)
                continue
            }
            if c.x <= rx1 && c.x + c.width >= r.x && c.y <= ry1 && c.y + c.height >= r.y {
                out.append(c)
            }
        }
        return out
    }
}
