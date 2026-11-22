package dev.lakeport.runtime;

import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.List;
import java.util.ArrayList;

/** Deeply owned C frame data. No CSS, layout, or animation evaluation occurs here. */
public final class NativeFrameSnapshot implements AutoCloseable {
    private final NativeStyleFrame.Frame frame;
    public final long diagnosticCount, unresolvedCssCount;
    public final Record document, canvas;
    public final List<Long> identity;
    public final List<ViewMirror.Node> semantics;
    NativeFrameSnapshot(Record document, Record canvas, long[] identity, ViewMirror.Node[] semantics, NativeStyleFrame.Frame frame) {
        this.frame = frame;
        diagnosticCount=frame.diagnosticCount(); unresolvedCssCount=frame.unresolvedCssCount();
        bind(document);
        this.document = document;this.canvas=canvas;
        List<Long> ids = new ArrayList<Long>();
        for (long id : identity) ids.add(id);
        this.identity = Collections.unmodifiableList(ids);
        this.semantics = Collections.unmodifiableList(java.util.Arrays.asList(semantics));
    }
    public enum StyleSlot { MAIN, PLACEHOLDER }
    public static final class GradientException extends IllegalArgumentException {
        public final int status;
        public GradientException(int status) { super("C gradient refusal: " + status); this.status=status; }
    }
    public static final class GradientRef {
        public final long node;
        public final StyleSlot styleSlot;
        private NativeFrameSnapshot owner;
        private GradientRef(long node, int slot) { this.node=node; this.styleSlot=StyleSlot.values()[slot]; }
        public Raster raster(double width,double height,double scale,double phaseX,double phaseY) {
            return owner.frame.raster(node,styleSlot.ordinal(),width,height,scale,phaseX,phaseY);
        }
    }
    /** Exact premultiplied ARGB8 words. The platform upload adapter validates
     * actual bitmap byte order. Never use Bitmap.createBitmap(int[] colors),
     * which premultiplies these already-premultiplied values again. */
    public static final class Raster {
        public final int[] pixels;
        public final int width,height,stride;
        public final double scale,x,y;
        private Raster(int[] pixels,int width,int height,int stride,double scale,double x,double y) {
            this.pixels=pixels;this.width=width;this.height=height;this.stride=stride;
            this.scale=scale;this.x=x;this.y=y;
        }
    }
    private void bind(Object value) {
        if(value instanceof GradientRef) ((GradientRef)value).owner=this;
        else if(value instanceof Record) for(Object item:((Record)value).fields.values()) bind(item);
        else if(value instanceof List<?>) for(Object item:(List<?>)value) bind(item);
    }
    public int[] filterOutset(long node,boolean backdrop,double scale) {
        return frame.filterOutset(node,backdrop,scale);
    }
    public boolean applyFilter(long node,boolean backdrop,byte[] rgba,int width,int height,double scale,boolean edgeClamp) {
        return frame.applyFilter(node,backdrop,rgba,width,height,scale,edgeClamp);
    }
    public boolean applyMask(long node,byte[] rgba,int width,int height,double boxX,double boxY,double scale) {
        return frame.applyMask(node,rgba,width,height,boxX,boxY,scale);
    }
    public int bgFlags(long node) {
        return frame.bgFlags(node);
    }
    public boolean renderBackground(long node,byte[] rgba,int width,int height,double scale,byte[] textMask) {
        return frame.renderBackground(node,rgba,width,height,scale,textMask);
    }
    public double[] borderImageOutsets(long node) {
        return frame.borderImageOutsets(node);
    }
    public boolean renderBorderImage(long node,byte[] rgba,int width,int height,double scale,byte[] extRgba,int extW,int extH) {
        return frame.renderBorderImage(node,rgba,width,height,scale,extRgba,extW,extH);
    }
    public boolean blendComposite(long node,byte[] dstRgba,byte[] srcRgba,int width,int height,float opacity) {
        return frame.blendComposite(node,dstRgba,srcRgba,width,height,opacity);
    }
    public double[] resolveTransform(long node) {
        return frame.resolveTransform(node);
    }
    public byte[] warpTransform(byte[] srcRgba,int srcW,int srcH,double ux0,double uy0,double srcScale,
                                double[] mat16,int clipX0,int clipY0,int clipX1,int clipY1,int[] outBounds4) {
        return frame.warpTransform(srcRgba,srcW,srcH,ux0,uy0,srcScale,mat16,clipX0,clipY0,clipX1,clipY1,outBounds4);
    }
    public double[] clipPathCommands(long node) {
        return frame.clipPathCommands(node);
    }
    public byte[] patchFontPalette(long node,byte[] sfnt) {
        return frame.patchFontPalette(node,sfnt);
    }
    @Override public void close() { frame.close(); }
    /** Named native struct fields. Enum values are C symbolic names, not Java ordinals. */
    public static final class Record {
        public final Map<String,Object> fields;
        private Record(String[] names, Object[] values) {
            Map<String,Object> result = new LinkedHashMap<String,Object>();
            for (int i=0;i<names.length;i++) result.put(names[i], freeze(values[i]));
            fields = Collections.unmodifiableMap(result);
        }
        public Object get(String field) { return fields.get(field); }
    }
    private static Object freeze(Object value) {
        if (!(value instanceof Object[])) return value;
        List<Object> result = new ArrayList<Object>();
        for (Object item : (Object[])value) result.add(freeze(item));
        return Collections.unmodifiableList(result);
    }
    static Record record(String[] names,Object[] values) { return new Record(names,values); }
}
