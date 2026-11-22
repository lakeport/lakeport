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
 @Test public void currentFrameGradientUploadsAndDrawable()throws Exception{
  NativeStyleFrame.Measurements facts=new NativeStyleFrame.Measurements(){public float[] font(String f,float s,int w,boolean i){return new float[]{s*.8f,s*.2f};}public float[] shape(byte[] t,String f,float s,int w,boolean i,float l,float ws,float h,float hl,float width,int max){return new float[]{0,h,0,1};}};
  for(String name:List.of("raster-opaque","raster-alpha")){
   try(ViewMirror mirror=new ViewMirror();NativeStyleFrame engine=new NativeStyleFrame(facts)){
    Wire2.Op op=new Wire2.Op();op.type="createText";op.id=1;op.value="";MirrorFixture.apply(mirror,op);
    byte[] css=Files.readAllBytes(Path.of(System.getProperty("widget.task"),"fixtures",name+".lpcss"));
    try(NativeStyleFrame.Frame frame=engine.build(mirror,css,new NativeStyleFrame.Environment(320,240,1,1,false,8985,false,NativeStyleFrame.MotionPolicy.AT_REST,0),new long[]{1,2,3},new long[]{-1,-1,-1,-1,-1},new long[0],new float[0],new long[0],null);NativeDocument doc=new NativeDocument(frame)){
     NativeFrameSnapshot.Raster raster=doc.root.paint.precise_gradient.raster(7,5,1,0,0);int[] original=raster.pixels.clone();Bitmap uploaded=NativeRasterBitmap.create(raster),drawn=Bitmap.createBitmap(7,5,Bitmap.Config.ARGB_8888);
     try(NativeBackgroundDrawable drawable=new NativeBackgroundDrawable(doc,doc.root,1)){
      drawable.setBounds(0,0,7,5);drawable.draw(new Canvas(drawn));
      for(int y=0;y<5;y++)for(int x=0;x<7;x++){
       int word=original[y*raster.stride/4+x],alpha=word>>>24;
       for(Bitmap actual:List.of(uploaded,drawn)){
        int pixel=actual.getPixel(x,y);assertEquals("exact alpha",alpha,pixel>>>24);
        for(int shift:new int[]{0,8,16}){int expected=alpha==0?0:Math.min(255,(((word>>>shift)&255)*255+alpha/2)/alpha);assertTrue("pixel channel order and exactly one premultiplication",Math.abs(((pixel>>>shift)&255)-expected)<=1);}
       }
      }
      assertArrayEquals("source remains unchanged",original,raster.pixels);
     }finally{uploaded.recycle();drawn.recycle();}
    }
   }
  }
 }
}
