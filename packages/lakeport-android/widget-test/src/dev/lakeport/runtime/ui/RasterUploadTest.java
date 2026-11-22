package dev.lakeport.runtime.ui;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import dev.lakeport.runtime.*;
import java.nio.file.*;
import java.util.*;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;
import org.robolectric.annotation.GraphicsMode;
import static org.junit.Assert.*;
/** Current production C interfaces, actual native Skia upload and Drawable; no root-candidate ABI. */
@RunWith(RobolectricTestRunner.class)
@Config(sdk=28,manifest=Config.NONE,qualifiers="mdpi")
@GraphicsMode(GraphicsMode.Mode.NATIVE)
public class RasterUploadTest {
 @Test public void currentCanvasGradientUploadsAndDrawable()throws Exception{
  NativeStyleFrame.Measurements facts=new NativeStyleFrame.Measurements(){public float[] font(String f,float s,int w,boolean i){return new float[]{s*.8f,s*.2f};}public float[] shape(byte[] t,String f,float s,int w,boolean i,float l,float ws,float h,float hl,float width,int max){return new float[]{0,h,0,1};}};
  for(String name:List.of("raster-opaque","raster-alpha")){
   try(ViewMirror mirror=new ViewMirror();NativeStyleFrame engine=new NativeStyleFrame(facts)){
    Wire2.Op op=new Wire2.Op();op.type="createText";op.id=1;op.value="";MirrorFixture.apply(mirror,op);
    byte[] css=Files.readAllBytes(Path.of(System.getProperty("widget.task"),"fixtures",name+".lpcss"));
    try(NativeStyleFrame.Frame frame=engine.build(mirror,css,new NativeStyleFrame.Environment(7,5,1,1,false,8985,false,NativeStyleFrame.MotionPolicy.AT_REST,0),new long[]{1,2,3},new long[]{-1,-1,-1,-1,-1},new long[0],new float[0],new long[0],null);NativeDocument doc=new NativeDocument(frame)){
     // The synthetic viewport root is not CSS-styled. C selects the html/body
     // background source separately; exercise the same source as production.
     assertNotNull("C-selected canvas source",doc.canvas.source);
     assertNotNull("canvas gradient",doc.canvas.source.paint.precise_gradient);
     assertNotNull("canvas positioning box",doc.canvas.positioningBox);
     int width=Math.toIntExact(Math.round(doc.canvas.positioningBox.width)),height=Math.toIntExact(Math.round(doc.canvas.positioningBox.height));
     assertTrue("bounded positive C canvas box",width>0&&width<=64&&height>0&&height<=64);
     assertEquals(0,doc.canvas.positioningBox.abs_x,0);assertEquals(0,doc.canvas.positioningBox.abs_y,0);
     NativeFrameSnapshot.Raster raster=doc.canvas.source.paint.precise_gradient.raster(width,height,1,0,0);int[] original=raster.pixels.clone();Bitmap uploaded=NativeRasterBitmap.create(raster),drawn=Bitmap.createBitmap(width,height,Bitmap.Config.ARGB_8888);
     try(NativeCanvasDrawable drawable=new NativeCanvasDrawable(doc,1)){
      drawable.setBounds(0,0,width,height);drawable.draw(new Canvas(drawn));
      for(int y=0;y<height;y++)for(int x=0;x<width;x++){
       int word=original[y*raster.stride/4+x],alpha=word>>>24;
       int pixel=uploaded.getPixel(x,y);assertEquals("uploaded exact alpha",alpha,pixel>>>24);
       for(int shift:new int[]{0,8,16}){
        int channel=(word>>>shift)&255;
        int expected=alpha==0?0:Math.min(255,(channel*255+alpha/2)/alpha);
        assertTrue("upload channel order and exactly one premultiplication",Math.abs(((pixel>>>shift)&255)-expected)<=1);
       }
       // NativeCanvasDrawable has an explicit opaque-white surface policy.
       // Compare its source-over result, rather than expecting transparent output.
       int canvasPixel=drawn.getPixel(x,y);assertEquals("canvas surface alpha",255,canvasPixel>>>24);
       for(int shift:new int[]{0,8,16}){
        int expected=Math.min(255,((word>>>shift)&255)+255-alpha);
        assertTrue("canvas composites the C gradient over white once",Math.abs(((canvasPixel>>>shift)&255)-expected)<=1);
       }
      }
      assertArrayEquals("source remains unchanged",original,raster.pixels);
     }finally{uploaded.recycle();drawn.recycle();}
    }
   }
  }
 }
}
