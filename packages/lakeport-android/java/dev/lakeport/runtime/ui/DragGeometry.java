package dev.lakeport.runtime.ui;

/** Platform drag gesture geometry; no drag lifecycle or layout engine. */
public final class DragGeometry {
    private DragGeometry() {}
    public static final float GHOST_ALPHA = 0.6f;
    public static boolean exceedsSlop(float dx, float dy, float slop) {
        return dx * dx + dy * dy > slop * slop;
    }
}
