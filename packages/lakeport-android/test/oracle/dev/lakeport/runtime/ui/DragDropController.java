package dev.lakeport.runtime.ui;

import dev.lakeport.runtime.LakeportSession;

/**
 * Platform-free drag-and-drop state machine (docs 136 §1.2). The Android renderer feeds it from
 * {@code View.startDragAndDrop} / {@code OnDragListener}; host tests drive it directly. A drag starts only on a
 * node whose nearest draggable ancestor-or-self has {@code flags & 1}; a drop resolves the nearest
 * ancestor-or-self with {@code flags & 2} and sends {@code named 2} carrying
 * {@code (dragPayloadId, dropZoneId)}. Hover feedback is exposed as synthetic {@code data-dragging} /
 * {@code data-drop-active} attributes so CSS can style it on every platform; {@code data-drag-over} is set on the
 * hovered drop zone as well (the cross-platform name; {@code data-drop-active} is kept for existing sheets).
 *
 * <p>Ghost: while a drag is active the renderer shows a translucent ({@link #GHOST_ALPHA}) snapshot of the source
 * that follows the pointer, keeping the point where it was grabbed under the finger / cursor
 * ({@link #ghostOrigin}). Touch starts a drag on long-press; a mouse or stylus starts it once the pressed pointer
 * moved beyond the touch slop ({@link #exceedsSlop}).
 */
public final class DragDropController {
    /** Local state carried by the platform drag (identifies a Lakeport drag of one node). */
    public static final class Token {
        public final long sourceNodeId, dragPayloadId;

        Token(long sourceNodeId, long dragPayloadId) {
            this.sourceNodeId = sourceNodeId;
            this.dragPayloadId = dragPayloadId;
        }
    }

    public interface Sink {
        LakeportSession.Result drop(long dragPayloadId, long dropZoneId);
    }

    private final StyledDocument doc;
    private final Sink sink;
    private Token active;
    private long hovered = -1;
    private float grabX, grabY;
    public int started, dropped, cancelled;

    /** Opacity of the drag ghost (translucent snapshot of the source). */
    public static final float GHOST_ALPHA = 0.6f;

    public DragDropController(StyledDocument doc, Sink sink) {
        this.doc = doc;
        this.sink = sink;
    }

    public Token active() { return active; }

    /** Begins a drag from {@code nodeId}; null when no draggable ancestor-or-self exists. */
    public Token start(long nodeId) { return start(nodeId, 0f, 0f); }

    /**
     * Begins a drag from {@code nodeId} grabbed at ({@code grabX}, {@code grabY}) inside the source box; null when no
     * draggable ancestor-or-self exists.
     */
    public Token start(long nodeId, float grabX, float grabY) {
        this.grabX = grabX;
        this.grabY = grabY;
        StyledDocument.Element src = doc.draggableFor(nodeId);
        if (src == null) return null;
        active = new Token(src.id, src.record().dragPayloadId);
        doc.setSynthetic(src.id, "dragging", "true");
        started++;
        return active;
    }

    /** Pointer over {@code nodeId}: updates the hovered drop target; returns true when feedback changed. */
    public boolean hover(long nodeId) {
        if (active == null) return false;
        StyledDocument.Element t = doc.dropTargetFor(nodeId);
        long id = t == null ? -1 : t.id;
        if (id == hovered) return false;
        if (hovered >= 0) {
            doc.setSynthetic(hovered, "drop-active", null);
            doc.setSynthetic(hovered, "drag-over", null);
        }
        hovered = id;
        if (id >= 0) {
            doc.setSynthetic(id, "drop-active", "true");
            doc.setSynthetic(id, "drag-over", "true");
        }
        return true;
    }

    /** Drop over {@code nodeId}; returns the session result, or null when there is no drop target / drag. */
    public LakeportSession.Result drop(long nodeId) {
        Token t = active;
        StyledDocument.Element target = doc.dropTargetFor(nodeId);
        end();
        if (t == null || target == null) {
            cancelled++;
            return null;
        }
        dropped++;
        return sink.drop(t.dragPayloadId, target.record().dropZoneId);
    }

    /** Hovered drop-zone element id, or -1. */
    public long hovered() { return hovered; }

    /** Top-left of the ghost for a pointer at ({@code px}, {@code py}): the grab point stays under the pointer. */
    public float[] ghostOrigin(float px, float py) { return new float[] {px - grabX, py - grabY}; }

    /** True when a pressed pointer moved far enough ({@code slop}) to start a pointer drag. */
    public static boolean exceedsSlop(float dx, float dy, float slop) { return dx * dx + dy * dy > slop * slop; }

    /** Ends the drag without a drop (clears feedback). */
    public void end() {
        if (active != null) doc.setSynthetic(active.sourceNodeId, "dragging", null);
        if (hovered >= 0) {
            doc.setSynthetic(hovered, "drop-active", null);
            doc.setSynthetic(hovered, "drag-over", null);
        }
        active = null;
        hovered = -1;
    }
}
