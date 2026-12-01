package dev.lakeport.runtime.layout;

import android.content.Context;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewGroup;

/**
 * Android {@link ViewGroup} for one CSS box (or a scroll container's content, the document or the fixed overlay
 * layer). It performs no layout logic: sizes and child rectangles come from the owning native frame through
 * a {@link Geometry} (pixel-snapped from absolute dp edges so adjacent boxes share exact edges). Children are kept
 * in paint order by the renderer (z-index, then tree order).
 *
 * <p>CSS hit testing: every box is a hit target even without a background (a click on an empty
 * {@code position: fixed} backdrop never reaches the content underneath), so the group consumes touches unless
 * {@code pointer-events: none} or it is a pass-through layer (document / overlay root).
 */
public class CssBoxViewGroup extends ViewGroup {
    /** Supplies engine geometry in px. */
    public interface Geometry {
        /** This host's measured size {w, h}. */
        void ownSize(CssBoxViewGroup host, int[] out);

        /** Child rect {l, t, r, b} relative to this host; false if the child has no geometry (kept at 0x0). */
        boolean childRect(CssBoxViewGroup host, View child, int[] out);
    }

    private Geometry geometry;
    private boolean hitTarget = true;
    private final int[] tmp = new int[4];

    // JDK 21+ `-Xlint:all` flags these framework setters as a possible `this` escape; they only
    // set ViewGroup flags and read no subclass state. Older javac ignores the unknown key.
    @SuppressWarnings("this-escape")
    public CssBoxViewGroup(Context c) {
        super(c);
        setClipChildren(false);
        setClipToPadding(false);
        setWillNotDraw(false);
    }

    public void setGeometry(Geometry g) { geometry = g; }

    /** false for pass-through layers and pointer-events: none. */
    public void setHitTarget(boolean b) { hitTarget = b; }

    @Override
    protected void onMeasure(int widthSpec, int heightSpec) {
        if (geometry == null) {
            setMeasuredDimension(MeasureSpec.getSize(widthSpec), MeasureSpec.getSize(heightSpec));
            return;
        }
        geometry.ownSize(this, tmp);
        setMeasuredDimension(Math.max(0, tmp[0]), Math.max(0, tmp[1]));
        for (int i = 0; i < getChildCount(); i++) {
            View c = getChildAt(i);
            if (c.getVisibility() == GONE) continue;
            if (!geometry.childRect(this, c, tmp)) {
                c.measure(MeasureSpec.makeMeasureSpec(0, MeasureSpec.EXACTLY), MeasureSpec.makeMeasureSpec(0, MeasureSpec.EXACTLY));
                continue;
            }
            c.measure(MeasureSpec.makeMeasureSpec(Math.max(0, tmp[2] - tmp[0]), MeasureSpec.EXACTLY),
                    MeasureSpec.makeMeasureSpec(Math.max(0, tmp[3] - tmp[1]), MeasureSpec.EXACTLY));
        }
    }

    @Override
    protected void onLayout(boolean changed, int l, int t, int r, int b) {
        if (geometry == null) return;
        for (int i = 0; i < getChildCount(); i++) {
            View c = getChildAt(i);
            if (c.getVisibility() == GONE) continue;
            if (geometry.childRect(this, c, tmp)) c.layout(tmp[0], tmp[1], tmp[2], tmp[3]);
            else c.layout(0, 0, 0, 0);
        }
    }

    @Override
    public boolean onTouchEvent(MotionEvent e) {
        boolean handled = super.onTouchEvent(e);
        return handled || (hitTarget && isEnabled());
    }

    @Override
    public boolean shouldDelayChildPressedState() { return false; }
}
