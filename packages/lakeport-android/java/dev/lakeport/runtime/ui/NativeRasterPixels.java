package dev.lakeport.runtime.ui;

import java.nio.ByteBuffer;

/** Pure byte packing of C premultiplied ARGB words. rgba() requests explicit
 * RGBA order; bytes() accepts a validated platform component permutation.
 * No color conversion, interpolation or additional premultiplication occurs. */
public final class NativeRasterPixels {
    private NativeRasterPixels() {}
    public static ByteBuffer rgba(int[] pixels,int width,int height,int byteStride) {
        return bytes(pixels,width,height,byteStride,new int[]{0,1,2,3});
    }
    /** Component byte positions {R,G,B,A}, supplied by the actual Bitmap storage probe. */
    public static ByteBuffer bytes(int[] pixels,int width,int height,int byteStride,int[] positions) {
        if(positions==null||positions.length!=4)throw new IllegalArgumentException("pixel channel layout");
        int mask=0;for(int p:positions){if(p<0||p>3||(mask&(1<<p))!=0)throw new IllegalArgumentException("pixel channel layout");mask|=1<<p;}
        if(pixels==null||width<=0||height<=0||byteStride<=0||(byteStride&3)!=0)
            throw new IllegalArgumentException("raster descriptor");
        long rowBytes=4L*width,storage=(long)(byteStride/4)*height;
        if(rowBytes>byteStride||storage!=pixels.length)
            throw new IllegalArgumentException("raster extent");
        long bytes=rowBytes*height;
        if(bytes>Integer.MAX_VALUE)
            throw new IllegalArgumentException("raster extent");
        ByteBuffer out=ByteBuffer.allocate((int)bytes);
        int words=byteStride/4;
        for(int y=0;y<height;y++)for(int x=0;x<width;x++) {
            int p=pixels[y*words+x],a=p>>>24,r=(p>>>16)&255,g=(p>>>8)&255,b=p&255;
            if(r>a||g>a||b>a)throw new IllegalArgumentException("non-premultiplied raster");
            int offset=out.position();
            out.put(offset+positions[0],(byte)r);out.put(offset+positions[1],(byte)g);out.put(offset+positions[2],(byte)b);out.put(offset+positions[3],(byte)a);out.position(offset+4);
        }
        out.flip();return out;
    }
}
