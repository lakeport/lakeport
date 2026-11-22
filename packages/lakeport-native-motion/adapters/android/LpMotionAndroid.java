package dev.lakeport.motion;

/*
 * Lakeport Native Motion — Android Choreographer 120Hz, Predictive Back & System Chrome Adapter
 *
 * Bridges `lp_gesture_spring.c` (via JNI native handle) to Android:
 *   - 60/120Hz UI-thread ticks via `android.view.Choreographer.FrameCallback`
 *   - Direct View `setTranslationX/Y`, `setScaleX/Y`, `setRotation`, `setAlpha` (zero Lean round-trip)
 *   - Predictive back progress forwarding (Android 13+/14+ `BackEventCompat`)
 *   - Safe-area insets (`WindowInsetsCompat` system bars + display cutout)
 *   - System reduced-motion (`Settings.Global.ANIMATOR_DURATION_SCALE == 0f`)
 */
public final class LpMotionAndroid {

    public interface DiscreteEventListener {
        void onDiscreteMotionEvent(String jsonPayload);
    }

    public interface VisualTarget {
        void applyTransform(
            int surfaceId,
            float translateX,
            float translateY,
            float scaleX,
            float scaleY,
            float rotateDeg,
            float opacity,
            float backdropOpacity
        );
    }

    public static final class SafeAreaInsets {
        public final int top;
        public final int right;
        public final int bottom;
        public final int left;

        public SafeAreaInsets(int top, int right, int bottom, int left) {
            this.top = top;
            this.right = right;
            this.bottom = bottom;
            this.left = left;
        }
    }

    public static final class PredictiveBackEvent {
        /** Normalized progress in 0..1000 permille matching `LakeportVirtual.Navigation`. */
        public final int progressPermille;
        public final boolean fromLeftEdge;

        public PredictiveBackEvent(float progress, boolean fromLeftEdge) {
            int p = Math.round(Math.max(0f, Math.min(1f, progress)) * 1000f);
            this.progressPermille = p;
            this.fromLeftEdge = fromLeftEdge;
        }
    }

    private long nativeEnginePtr;
    private long lastFrameNanos = 0L;
    private boolean running = false;
    private boolean reducedMotion = false;
    private DiscreteEventListener listener;
    private VisualTarget visualTarget;

    /* Native JNI hooks backed by `lp_gesture_spring.c`. */
    private static native long nativeCreate();
    private static native void nativeDestroy(long ptr);
    private static native void nativeSetReducedMotion(long ptr, boolean reduced);
    private static native boolean nativeTick(long ptr, double dtSec, double nowMs);
    private static native String nativePopDiscreteEventJson(long ptr);
    private static native float[] nativeEvalVisual(long ptr, int surfaceId);

    public void setListener(DiscreteEventListener listener) {
        this.listener = listener;
    }

    public void setVisualTarget(VisualTarget target) {
        this.visualTarget = target;
    }

    public void setReducedMotion(boolean reduced) {
        this.reducedMotion = reduced;
        if (nativeEnginePtr != 0L) {
            nativeSetReducedMotion(nativeEnginePtr, reduced);
        }
    }

    public boolean isReducedMotion() {
        return reducedMotion;
    }

    /**
     * Invoked from `Choreographer.FrameCallback.doFrame(long frameTimeNanos)`.
     * Returns true if another frame should be scheduled on the Choreographer.
     */
    public boolean onChoreographerFrame(long frameTimeNanos, int[] activeSurfaceIds) {
        if (nativeEnginePtr == 0L) return false;
        double dtSec = (lastFrameNanos > 0L && frameTimeNanos > lastFrameNanos)
            ? (frameTimeNanos - lastFrameNanos) / 1_000_000_000.0
            : (1.0 / 60.0);
        lastFrameNanos = frameTimeNanos;

        boolean active = nativeTick(nativeEnginePtr, dtSec, frameTimeNanos / 1_000_000.0);

        if (visualTarget != null && activeSurfaceIds != null) {
            for (int sid : activeSurfaceIds) {
                float[] v = nativeEvalVisual(nativeEnginePtr, sid);
                if (v != null && v.length >= 7) {
                    visualTarget.applyTransform(sid, v[0], v[1], v[2], v[3], v[4], v[5], v[6]);
                }
            }
        }

        if (listener != null) {
            String ev;
            while ((ev = nativePopDiscreteEventJson(nativeEnginePtr)) != null) {
                listener.onDiscreteMotionEvent(ev);
            }
        }
        running = active;
        return active;
    }

    public boolean isRunning() {
        return running;
    }

    public void close() {
        if (nativeEnginePtr != 0L) {
            nativeDestroy(nativeEnginePtr);
            nativeEnginePtr = 0L;
        }
        running = false;
    }
}
