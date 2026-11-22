package dev.lakeport.runtime;

/** Owning C11 engine bridge. All construction and measurement stays on the creating thread.
 * Frame handles pin canonical semantics and geometry independently of later mirror commits. */
public final class NativeStyleFrame implements AutoCloseable {
    public interface Measurements {
        /** Returns {ascent, descent} in CSS px; throws when actual font facts are unavailable. */
        float[] font(String family, float effectiveFont, int weight, boolean italic);
        /** Returns {width,height,lastLineWidth,lineCount}; text is exact standard UTF-8. */
        float[] shape(byte[] text, String family, float effectiveFont, int weight, boolean italic,
                      float letterSpacing, float wordSpacing, float lineHeight, float halfLeading,
                      float width, int maxLines);
        /** Tab-size aware shaping; defaults to shape(...) for mocks that do not exercise preserved tabs. */
        default float[] shapeWithTab(byte[] text, String family, float effectiveFont, int weight, boolean italic,
                                     float letterSpacing, float wordSpacing, float lineHeight, float halfLeading,
                                     float width, int maxLines, float tabSize, boolean tabSizeIsLength, boolean preserveTabs) {
            return shape(text, family, effectiveFont, weight, italic, letterSpacing, wordSpacing,
                         lineHeight, halfLeading, width, maxLines);
        }
        /** Tab-size + CSS text-indent aware shaping; defaults to shapeWithTab(...) for mocks. */
        default float[] shapeWithTabAndIndent(byte[] text, String family, float effectiveFont, int weight, boolean italic,
                                              float letterSpacing, float wordSpacing, float lineHeight, float halfLeading,
                                              float width, int maxLines, float tabSize, boolean tabSizeIsLength,
                                              boolean preserveTabs, float textIndentCssPx) {
            return shapeWithTab(text, family, effectiveFont, weight, italic, letterSpacing, wordSpacing,
                                lineHeight, halfLeading, width, maxLines, tabSize, tabSizeIsLength, preserveTabs);
        }
        /** Registers stylesheet @font-face descriptors (LPFF binary blob) prior to frame measurement. */
        default void registerFontFaces(byte[] lpffBlob) { }
    }
    /** Checked shared-engine refusal. Provider exceptions propagate unchanged. */
    public static final class BuildException extends IllegalArgumentException {
        public final int status;
        public final long nodeId;
        public BuildException(int status, long nodeId, String message) {
            super(message);
            this.status = status;
            this.nodeId = nodeId;
        }
    }
    private final Thread owner = Thread.currentThread();
    private long engine;
    private boolean building;
    public NativeStyleFrame(Measurements provider) {
        if (!Lp2Native.ensureLoaded()) throw new IllegalStateException(Lp2Native.loadError());
        if (provider == null) throw new NullPointerException("provider");
        engine = open(provider);
    }
    private void check() {
        if (owner != Thread.currentThread() || engine == 0 || building) throw new IllegalStateException("closed or wrong thread");
    }
    public enum MotionPolicy { LIVE, AT_REST }
    /** Explicit CSS-pixel viewport and C media requirement bits (0..13). */
    public static final class Environment {
        public final float width, height, density, fontScale;
        public final boolean dark, rejectUnresolvedCss;
        public final long mediaEnvironment;
        public final MotionPolicy motionPolicy;
        public final double timeMs;
        public Environment(float width, float height, float density, float fontScale, boolean dark,
                long mediaEnvironment, boolean rejectUnresolvedCss, MotionPolicy motionPolicy, double timeMs) {
            if (mediaEnvironment < 0 || mediaEnvironment > 0x3fffL
                    || conflict(mediaEnvironment, 3) || conflict(mediaEnvironment, 12)
                    || conflict(mediaEnvironment, 48) || conflict(mediaEnvironment, 448)
                    || conflict(mediaEnvironment, 1536)
                    || ((mediaEnvironment & 2048) != 0 && (mediaEnvironment & 12288) != 0))
                throw new IllegalArgumentException("invalid media environment");
            if (motionPolicy == null) throw new NullPointerException("motionPolicy");
            this.width=width; this.height=height; this.density=density; this.fontScale=fontScale;
            this.dark=dark; this.mediaEnvironment=mediaEnvironment;
            this.rejectUnresolvedCss=rejectUnresolvedCss; this.motionPolicy=motionPolicy; this.timeMs=timeMs;
        }
        private static boolean conflict(long value, long group) {
            long bits=value & group; return (bits & (bits-1)) != 0;
        }
    }
    public synchronized Frame build(ViewMirror mirror, byte[] stylesheet, Environment environment,
            long[] epoch, long[] interaction, long[] scrollIds, float[] scrollXY,
            long[] nativeMounts, Frame previous) {
        check();
        Environment v=java.util.Objects.requireNonNull(environment, "environment");
        building = true;
        try {
            long[] built=build0(engine, mirror.nativeHandle(), stylesheet, v.width, v.height, v.density,
                    v.fontScale, v.dark, v.mediaEnvironment, v.rejectUnresolvedCss, v.motionPolicy.ordinal(),
                    epoch, interaction, scrollIds, scrollXY, nativeMounts, v.timeMs,
                    previous == null ? 0 : previous.live());
            try { return new Frame(built[0],built[1],built[2]); }
            catch (Throwable failure) { closeFrame(built[0]); throw failure; }
        } finally { building = false; }
    }
    @Override public synchronized void close() { check(); closeEngine(engine); engine = 0; }
    public static final class Frame implements AutoCloseable {
        private long handle;
        public final long diagnosticCount, unresolvedCssCount;
        private Frame(long handle,long diagnosticCount,long unresolvedCssCount) {
            this.handle=handle; this.diagnosticCount=diagnosticCount; this.unresolvedCssCount=unresolvedCssCount;
        }
        public long diagnosticCount() { return diagnosticCount; }
        public long unresolvedCssCount() { return unresolvedCssCount; }
        public synchronized boolean animationsRunning() { return animationsRunning0(live()); }
        private long live() { if(handle == 0) throw new IllegalStateException("closed frame"); return handle; }
        public synchronized Frame retain() { Frame result=new Frame(0,diagnosticCount,unresolvedCssCount); result.handle=retainFrame(live()); return result; }
        public synchronized NativeFrameSnapshot project() { Frame owned=retain(); try { NativeFrameSnapshot.Record[] projection=project0(owned.live(), -1); return new NativeFrameSnapshot(projection[0], projection[1], identity0(owned.live()), semantics0(owned.live()), owned); } catch(Throwable failure) { owned.close(); throw failure; } }
        synchronized NativeFrameSnapshot.Raster raster(long node,int slot,double w,double h,double scale,double x,double y) {
            return raster0(live(),node,slot,w,h,scale,x,y);
        }
        synchronized int[] filterOutset(long node,boolean backdrop,double scale) {
            return filterOutset0(live(),node,backdrop,scale);
        }
        synchronized boolean applyFilter(long node,boolean backdrop,byte[] rgba,int width,int height,double scale,boolean edgeClamp) {
            return applyFilter0(live(),node,backdrop,rgba,width,height,scale,edgeClamp);
        }
        synchronized boolean applyMask(long node,byte[] rgba,int width,int height,double boxX,double boxY,double scale) {
            return applyMask0(live(),node,rgba,width,height,boxX,boxY,scale);
        }
        synchronized int bgFlags(long node) {
            return bgFlags0(live(),node);
        }
        synchronized boolean renderBackground(long node,byte[] rgba,int width,int height,double scale,byte[] textMask) {
            return renderBackground0(live(),node,rgba,width,height,scale,textMask);
        }
        synchronized double[] borderImageOutsets(long node) {
            return borderImageOutsets0(live(),node);
        }
        synchronized boolean renderBorderImage(long node,byte[] rgba,int width,int height,double scale,byte[] extRgba,int extW,int extH) {
            return renderBorderImage0(live(),node,rgba,width,height,scale,extRgba,extW,extH);
        }
        synchronized boolean blendComposite(long node,byte[] dstRgba,byte[] srcRgba,int width,int height,float opacity) {
            return blendComposite0(live(),node,dstRgba,srcRgba,width,height,opacity);
        }
        synchronized double[] resolveTransform(long node) {
            return resolveTransform0(live(),node);
        }
        synchronized byte[] warpTransform(byte[] srcRgba,int srcW,int srcH,double ux0,double uy0,double srcScale,
                                          double[] mat16,int clipX0,int clipY0,int clipX1,int clipY1,int[] outBounds4) {
            return warpTransform0(live(),srcRgba,srcW,srcH,ux0,uy0,srcScale,mat16,clipX0,clipY0,clipX1,clipY1,outBounds4);
        }
        synchronized double[] clipPathCommands(long node) {
            return clipPathCommands0(live(),node);
        }
        synchronized byte[] patchFontPalette(long node,byte[] sfnt) {
            return patchFontPalette0(live(),node,sfnt);
        }
        public synchronized long[] identity() { return identity0(live()); }
        public synchronized ViewMirror.Node[] semantics() { return semantics0(live()); }
        /** {x,y,absX,absY,width,height,padTop,padRight,padBottom,padLeft,scrollWidth,scrollHeight}. */
        public synchronized float[] geometry(long node) { return geometry0(live(), node); }
        public synchronized long hit(float x,float y,boolean interactive) { return hit0(live(),x,y,interactive); }
        @Override public synchronized void close() { if(handle != 0) { closeFrame(handle); handle=0; } }
    }
    private static native NativeFrameSnapshot.Raster raster0(long frame,long node,int slot,double w,double h,double scale,double x,double y);
    private static native int[] filterOutset0(long frame,long node,boolean backdrop,double scale);
    private static native boolean applyFilter0(long frame,long node,boolean backdrop,byte[] rgba,int width,int height,double scale,boolean edgeClamp);
    private static native boolean applyMask0(long frame,long node,byte[] rgba,int width,int height,double boxX,double boxY,double scale);
    private static native int bgFlags0(long frame,long node);
    private static native boolean renderBackground0(long frame,long node,byte[] rgba,int width,int height,double scale,byte[] textMask);
    private static native double[] borderImageOutsets0(long frame,long node);
    private static native boolean renderBorderImage0(long frame,long node,byte[] rgba,int width,int height,double scale,byte[] extRgba,int extW,int extH);
    private static native boolean blendComposite0(long frame,long node,byte[] dstRgba,byte[] srcRgba,int width,int height,float opacity);
    private static native double[] resolveTransform0(long frame,long node);
    private static native byte[] warpTransform0(long frame,byte[] srcRgba,int srcW,int srcH,double ux0,double uy0,double srcScale,
                                                double[] mat16,int clipX0,int clipY0,int clipX1,int clipY1,int[] outBounds4);
    private static native double[] clipPathCommands0(long frame,long node);
    private static native byte[] patchFontPalette0(long frame,long node,byte[] sfnt);
    private static native long open(Measurements provider);
    private static native void closeEngine(long engine);
    private static native long[] build0(long engine,long mirror,byte[] sheet,float w,float h,float density,
            float fontScale,boolean dark,long mediaEnvironment,boolean rejectUnresolvedCss,int motionPolicy,long[] epoch,long[] interaction,long[] scrollIds,float[] scrollXY,
            long[] mounts,double time,long previous);
    private static native boolean animationsRunning0(long frame);
    private static native long retainFrame(long frame);
    private static native void closeFrame(long frame);
    private static native NativeFrameSnapshot.Record[] project0(long frame, int allocationBudget);
    public static byte[] extractFontFaces(byte[] stylesheet, float w, float h, float density, float scale,
                                          boolean dark, long mediaEnvironment, String baseDir) {
        if (!Lp2Native.ensureLoaded()) throw new IllegalStateException(Lp2Native.loadError());
        return extractFontFaces0(stylesheet, w, h, density, scale, dark, mediaEnvironment, baseDir);
    }
    private static native byte[] extractFontFaces0(byte[] sheet, float w, float h, float density, float scale,
                                                   boolean dark, long mediaEnvironment, String baseDir);
    private static native long[] identity0(long frame);
    private static native ViewMirror.Node[] semantics0(long frame);
    private static native float[] geometry0(long frame,long node);
    private static native long hit0(long frame,float x,float y,boolean interactive);
}
