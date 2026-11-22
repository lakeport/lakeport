package dev.lakeport.runtime.layout;

/**
 * Pure {@code position: sticky} paint-offset math (CSS Positioned Layout 3 §3.4), shared by the renderer's scroll
 * handler and the host tests. All values are dp along one axis in the nearest scroll container's scrollport
 * coordinates at scroll offset 0. A sticky box is laid out in flow exactly like {@code position: relative} with a
 * zero offset; only its painted position moves, so sibling layout never changes.
 *
 * <p>For a start inset ({@code top}/{@code left}) the painted start is
 * {@code min(max(flow, scroll + inset), boundsEnd - size)}; for an end inset ({@code bottom}/{@code right}) it is
 * {@code max(min(flow, scroll + port - inset - size), boundsStart)}. The containing-block clamp never pushes the box
 * before its in-flow position for a start inset (nor after it for an end inset), matching browsers when the box
 * already sits at its containing block's edge.
 */
public final class StickyMath {
    private StickyMath() {}

    /**
     * Painted start coordinate of a sticky box on one axis.
     *
     * @param flow        in-flow start (border box) of the sticky box
     * @param size        border-box size on this axis
     * @param scroll      the scroller's scroll offset on this axis (scrollTop / scrollLeft)
     * @param port        the scrollport size on this axis (client height / width)
     * @param startInset  {@code top} / {@code left} in dp, NaN for auto
     * @param endInset    {@code bottom} / {@code right} in dp, NaN for auto
     * @param boundsStart containing block (parent content box) start
     * @param boundsEnd   containing block (parent content box) end
     */
    public static float paintedStart(float flow, float size, float scroll, float port, float startInset, float endInset,
            float boundsStart, float boundsEnd) {
        float y = flow;
        if (!Float.isNaN(startInset)) {
            y = Math.max(y, scroll + startInset);
            y = Math.min(y, Math.max(flow, boundsEnd - size));
        }
        if (!Float.isNaN(endInset)) {
            float limit = scroll + port - endInset - size;
            if (y > limit) {
                y = limit;
                y = Math.max(y, Math.min(flow, boundsStart));
            }
        }
        return y;
    }
}
