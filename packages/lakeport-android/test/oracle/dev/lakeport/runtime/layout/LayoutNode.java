package dev.lakeport.runtime.layout;

import dev.lakeport.runtime.css.ComputedStyle;

import java.util.ArrayList;
import java.util.List;

/**
 * Pure layout tree node (no android.view dependency). Inputs: computed style, content (text / label / value /
 * placeholder) and children in document order. Outputs (dp): the border box relative to {@link #hostParent}'s
 * border-box origin (scroll offset 0), absolute viewport coordinates, the host-view assignment used by native
 * renderers (in-flow children stay in their parent; {@code position: absolute} moves to its containing block;
 * {@code position: fixed} moves to the viewport overlay layer) and scroll extents.
 */
public final class LayoutNode {
    public static final int BOX = 0, TEXT = 1, BUTTON = 2, INPUT = 3;

    public final long id;
    public int kind;
    public ComputedStyle style;
    public String text = "";
    public String placeholder = "";
    public boolean multiline;
    /** Inline error line rendered under an input (null = none). */
    public String errorText;
    public LayoutNode parent;
    public final List<LayoutNode> children = new ArrayList<LayoutNode>();
    /** Platform handle (the Android view binding); never read by the engine. */
    public Object host;
    /**
     * {@code lp-svg} container: the parsed viewBox {minX, minY, width, height} (null = not an SVG container). The
     * box takes its intrinsic size from it (CSS width/height first, else the viewBox size, keeping the viewBox
     * aspect ratio when only one dimension is given).
     */
    public float[] svgViewBox;
    /** {@code lp-svg-shape} child: painted by its SVG container, takes no part in box layout. */
    public boolean svgShape;
    /** Natural content dimensions (dp) for {@code lp-svg}, {@code lp-img}, or active {@code lp-native-view}. */
    public float intrinsicW = Float.NaN, intrinsicH = Float.NaN;
    /** Explicit intrinsic aspect ratio (width / height) when both {@code lp-w} and {@code lp-h} are positive. */
    public float intrinsicRatio = Float.NaN;
    /** True when this box is an atomic replaced element ({@code lp-svg}, {@code lp-img}, or active {@code lp-native-view}). */
    public boolean replaced;

    /* -------- results -------- */
    public boolean laidOut;
    public float x, y, width, height;
    public float absX, absY;
    public LayoutNode hostParent;
    public boolean fixedLayer;
    /** Children hosted by this node's view, in paint order (z-index, then tree order). */
    public final List<LayoutNode> hostChildren = new ArrayList<LayoutNode>();
    public boolean scrollX, scrollY;
    /** Scrollable padding-box extent when {@link #scrollX}/{@link #scrollY}. */
    public float scrollWidth, scrollHeight;
    /** Height of the inline error line included in {@link #height} (inputs). */
    public float errorHeight;
    /** Used content-box geometry (border + padding offsets), for native padding. */
    public float padTop, padRight, padBottom, padLeft;
    /**
     * {@code position: sticky}: the nearest scroll container (the document element when none), else null. Sticky
     * geometry below is in that scroller's scrollport coordinates at scroll offset 0 (padding-box origin).
     */
    public LayoutNode stickyScroller;
    /** Sticky insets {top, right, bottom, left} in dp; NaN = auto (no constraint on that side). */
    public final float[] stickyInsets = new float[4];
    /** In-flow border-box position of a sticky box in scroller coordinates. */
    public float stickyFlowX, stickyFlowY;
    /** The sticky box's containing block (parent content box) in scroller coordinates {left, top, right, bottom}. */
    public final float[] stickyBounds = new float[4];
    /** The scroller's scrollport size (client width/height). */
    public float stickyPortW, stickyPortH;
    int treeOrder, paintSeq;

    /* -------- per-pass caches -------- */
    float minContent = Float.NaN, maxContent = Float.NaN, minContentSize = Float.NaN;
    final float[] cacheKeys = new float[4 * 8];
    final float[] cacheVals = new float[8];
    int cacheSize, cacheNext;

    public LayoutNode(long id, int kind) {
        this.id = id;
        this.kind = kind;
    }

    public LayoutNode add(LayoutNode c) {
        c.parent = this;
        children.add(c);
        return c;
    }

    void resetPass() {
        laidOut = false;
        x = y = width = height = absX = absY = 0;
        hostParent = null;
        fixedLayer = false;
        hostChildren.clear();
        scrollX = scrollY = false;
        scrollWidth = scrollHeight = 0;
        errorHeight = 0;
        padTop = padRight = padBottom = padLeft = 0;
        stickyScroller = null;
        paintSeq = -1;
        minContent = maxContent = minContentSize = Float.NaN;
        cacheSize = cacheNext = 0;
    }

    float cached(float w, float h, float cbW, float cbH) {
        for (int i = 0; i < cacheSize; i++) {
            int k = 4 * i;
            if (same(cacheKeys[k], w) && same(cacheKeys[k + 1], h) && same(cacheKeys[k + 2], cbW) && same(cacheKeys[k + 3], cbH))
                return cacheVals[i];
        }
        return Float.NaN;
    }

    void cache(float w, float h, float cbW, float cbH, float v) {
        int i = cacheNext;
        cacheNext = (cacheNext + 1) % cacheVals.length;
        if (cacheSize < cacheVals.length) cacheSize++;
        cacheKeys[4 * i] = w;
        cacheKeys[4 * i + 1] = h;
        cacheKeys[4 * i + 2] = cbW;
        cacheKeys[4 * i + 3] = cbH;
        cacheVals[i] = v;
    }

    static boolean same(float a, float b) { return a == b || (Float.isNaN(a) && Float.isNaN(b)); }

    public boolean displayed() { return style != null && !style.isNone() && !svgShape; }

    /** True when this box is an {@code lp-svg} container with a usable viewBox. */
    public boolean isSvg() { return svgViewBox != null && svgViewBox[2] > 0 && svgViewBox[3] > 0; }

    /** True when this box is an atomic replaced element ({@code lp-svg}, {@code lp-img}, or active {@code lp-native-view}). */
    public boolean isReplaced() { return replaced || isSvg(); }

    /** Natural aspect ratio (width / height) for replaced sizing, or {@code Float.NaN} when none. */
    public float naturalRatio() {
        if (!Float.isNaN(intrinsicRatio) && intrinsicRatio > 0f) return intrinsicRatio;
        if (isSvg()) return svgViewBox[2] / svgViewBox[3];
        return Float.NaN;
    }

    /** Natural content width (dp) for replaced sizing, or {@code Float.NaN} when none. */
    public float naturalWidth() {
        if (!Float.isNaN(intrinsicW) && intrinsicW >= 0f) return intrinsicW;
        float r = naturalRatio();
        if (!Float.isNaN(intrinsicH) && intrinsicH >= 0f && !Float.isNaN(r)) return intrinsicH * r;
        if (isSvg()) return svgViewBox[2];
        return Float.NaN;
    }

    /** Natural content height (dp) for replaced sizing, or {@code Float.NaN} when none. */
    public float naturalHeight() {
        if (!Float.isNaN(intrinsicH) && intrinsicH >= 0f) return intrinsicH;
        float r = naturalRatio();
        if (!Float.isNaN(intrinsicW) && intrinsicW >= 0f && !Float.isNaN(r)) return intrinsicW / r;
        if (isSvg()) return svgViewBox[3];
        return Float.NaN;
    }

    /**
     * Sticky paint offset {dx, dy} (dp) relative to the in-flow position for the scroller's current scroll offsets
     * ({@link StickyMath}); {0, 0} for a non-sticky box. Never changes layout.
     */
    public float[] stickyOffset(float scrollLeft, float scrollTop) {
        if (stickyScroller == null) return new float[] {0f, 0f};
        float y = StickyMath.paintedStart(stickyFlowY, height, scrollTop, stickyPortH, stickyInsets[0], stickyInsets[2],
                stickyBounds[1], stickyBounds[3]);
        float x = StickyMath.paintedStart(stickyFlowX, width, scrollLeft, stickyPortW, stickyInsets[3], stickyInsets[1],
                stickyBounds[0], stickyBounds[2]);
        return new float[] {x - stickyFlowX, y - stickyFlowY};
    }

    /** Pre-order walk of displayed nodes (convenience for tests/renderers). */
    public void collect(List<LayoutNode> out) {
        out.add(this);
        for (LayoutNode c : children) if (c.displayed()) c.collect(out);
    }

    @Override
    public String toString() {
        return "#" + id + "[" + x + "," + y + " " + width + "x" + height + " abs " + absX + "," + absY + "]";
    }
}
