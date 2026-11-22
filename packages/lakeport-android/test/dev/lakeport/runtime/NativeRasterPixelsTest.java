package dev.lakeport.runtime;
import dev.lakeport.runtime.ui.NativeRasterPixels;
import java.nio.ByteBuffer;
import java.util.Arrays;
/** Documented Bitmap raw packing; JVM byte-level check, no Android Canvas claim. */
public final class NativeRasterPixelsTest {
    private NativeRasterPixelsTest() {}
    private static void reject(Runnable r){try{r.run();throw new AssertionError("accepted malformed raster");}catch(IllegalArgumentException expected){}}
    public static void main(String[] args){
        int[] pixels={0x80402010,0xffff0000,0x7fffffff,0xff0000ff,0x00000000,0x7fffffff};
        int[] original=pixels.clone();ByteBuffer b=NativeRasterPixels.rgba(pixels,2,2,12);
        byte[] expected={64,32,16,(byte)128,(byte)255,0,0,(byte)255,0,0,(byte)255,(byte)255,0,0,0,0};
        byte[] actual=new byte[b.remaining()];b.get(actual);
        if(!Arrays.equals(actual,expected)||!Arrays.equals(pixels,original))throw new AssertionError("channel/alpha/stride/source preservation");
        reject(()->NativeRasterPixels.rgba(null,1,1,4));reject(()->NativeRasterPixels.rgba(new int[1],0,1,4));
        reject(()->NativeRasterPixels.rgba(new int[1],1,-1,4));reject(()->NativeRasterPixels.rgba(new int[1],1,1,3));
        reject(()->NativeRasterPixels.rgba(new int[1],2,1,4));reject(()->NativeRasterPixels.rgba(new int[1],1,2,4));
        reject(()->NativeRasterPixels.rgba(new int[0],Integer.MAX_VALUE,Integer.MAX_VALUE,4));
        reject(()->NativeRasterPixels.rgba(new int[]{0x00ff0000},1,1,4));
        System.out.println("NativeRasterPixelsTest PASS: RGBA raw packing, premultiplied values, stride, exact source, invalid extents");
    }
}
