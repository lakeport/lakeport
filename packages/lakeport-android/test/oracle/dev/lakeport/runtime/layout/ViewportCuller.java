package dev.lakeport.runtime.layout;

import java.util.ArrayList;
import java.util.List;

/**
 * Pure viewport culling for large child lists (host-tested). A host box with more than {@link #THRESHOLD} hosted
 * children materialises native views only for children whose border box intersects the visible rect of its nearest
 * scroll container expanded by one viewport on every side ({@link #OVERSCAN_VIEWPORTS}). Layout is computed for
 * every child regardless, so culling never changes geometry; sticky and fixed boxes are never culled.
 */
public final class ViewportCuller {
    private ViewportCuller() {}

    public static final int THRESHOLD = 64;
    public static final float OVERSCAN_VIEWPORTS = 1f;

    /** True when {@code host} has enough hosted children to cull. */
    public static boolean applies(LayoutNode host) { return host != null && host.hostChildren.size() > THRESHOLD; }

    /** Nearest scroll container of {@code n} (ancestor-or-self with overflow scroll/auto, else the document). */
    public static LayoutNode scroller(LayoutNode n) {
        for (LayoutNode p = n; p != null; p = p.parent) {
            if (p.parent == null || p.style.isScrollContainer()) return p;
        }
        return null;
    }

    /**
     * The window (layout-absolute dp, scroll offsets applied) {left, top, right, bottom} of scroller {@code sc} at
     * scroll offsets ({@code scrollLeft}, {@code scrollTop}) with a scrollport of {@code portW x portH}, expanded by
     * one viewport. Child boxes intersecting it stay materialised.
     */
    public static float[] window(LayoutNode sc, float scrollLeft, float scrollTop, float portW, float portH) {
        float left = sc.absX + sc.style.borderLeft + scrollLeft, top = sc.absY + sc.style.borderTop + scrollTop;
        float ox = portW * OVERSCAN_VIEWPORTS, oy = portH * OVERSCAN_VIEWPORTS;
        return new float[] {left - ox, top - oy, left + portW + ox, top + portH + oy};
    }

    /** Hosted children of {@code host} (paint order kept) to materialise for {@code window}. */
    public static List<LayoutNode> visible(LayoutNode host, float[] window) {
        List<LayoutNode> kids = host.hostChildren;
        if (kids.size() <= THRESHOLD) return kids;
        List<LayoutNode> out = new ArrayList<LayoutNode>();
        for (LayoutNode c : kids) {
            if (c.stickyScroller != null || c.fixedLayer || intersects(c, window)) out.add(c);
        }
        return out;
    }

    static boolean intersects(LayoutNode c, float[] w) {
        return c.absX < w[2] && c.absX + c.width > w[0] && c.absY < w[3] && c.absY + c.height > w[1];
    }
}
