package dev.lakeport.runtime;
import dev.lakeport.runtime.ui.*;
import java.nio.file.*;
import java.util.*;
/** Actual production JNI projection; synthetic font facts, no Java style engine. */
public final class NativeDocumentTest {
 private NativeDocumentTest() {}
 private static void require(boolean b,String m){if(!b)throw new AssertionError(m);}
 public static void main(String[] args)throws Exception {
  NativeStyleFrame.Measurements facts=new NativeStyleFrame.Measurements(){
   public float[] font(String f,float s,int w,boolean i){return new float[]{s*.8f,s*.2f};}
   public float[] shape(byte[] t,String f,float s,int w,boolean i,float l,float ws,float h,float hl,float width,int max){return new float[]{t.length*s/2,h,t.length*s/2,1};}
  };
  for(String path:args){
   ViewMirror mirror=new ViewMirror();Wire2.Op op=new Wire2.Op();op.type="createText";op.id=1;op.value="retained 🚀";dev.lakeport.runtime.MirrorFixture.apply(mirror,op);
   NativeStyleFrame engine=new NativeStyleFrame(facts);
   NativeStyleFrame.Frame frame=engine.build(mirror,Files.readAllBytes(Path.of(path)),new NativeStyleFrame.Environment(320,240,1,1,false,8985,true,NativeStyleFrame.MotionPolicy.LIVE,100),new long[]{11,22,33},new long[]{-1,-1,-1,-1,-1},new long[0],new float[0],new long[0],null);
   NativeDocument d=new NativeDocument(frame);NativeDocument pin=d.deepSnapshot();
   NativeDocument.Element text=d.element(1);
   require(text.width==frame.geometry(1)[4]&&text.abs_x==frame.geometry(1)[2],"actual C geometry");
   require("retained 🚀".equals(text.semantic.value),"canonical semantics");
   require(d.identity.equals(Arrays.asList(11L,22L,33L,1L)) || d.identity.subList(0,3).equals(Arrays.asList(11L,22L,33L)),"epoch");
   for(NativeDocument.Element e:d.allNodes){
    require(e.paint.typography==e.paint_facts.typography,"shared immutable facts");
    require(e.paint.typography.font_css_px>0&&e.paint.typography.ascent_css_px>=0,"C provider facts");
    require(e.paint_facts.radii.size()==4,"all radii");
    require(e.paint_facts.transform_origin_x==((Number)((NativeFrameSnapshot.Record)e.source.get("paint_facts")).get("transform_origin_x")).doubleValue(),"direct used origin");
    if(e.placeholderPaint!=null)require(e.placeholderPaint.typography==e.paint_facts.placeholder_typography,"placeholder facts");
    require(e.paint.source.fields.size()>100,"complete style");
    require(e.paint.color==(int)((Number)e.paint.source.get("color")).longValue(),"exact color bits");
    for(NativeDocument.Element c:e.children())require(d.element(c.id)==c,"linked owned traversal");
   }
   if(path.contains("families"))require("LP_DISP_GRID".equals(d.root.paint.display)&&d.root.paint.color==0xff123456&&d.root.paint.shadow_count==1,"nondefault families");
   if(path.contains("used-paint")) {
    NativeDocument.Element e=d.root;
    require(e.paint.typography.font_css_px==20,"nondefault used font");
    require(Math.abs(e.paint.typography.line_height_css_px-34)<0.001,"nondefault used line height");
    require(Math.abs(e.paint_facts.radii.get(0)-Math.min(e.width,e.paint_facts.box_height)*.5)<0.001,"percent circular radius clamped by C");
   }
   NativeFrameSnapshot.GradientRef gradient=d.root.paint.precise_gradient;
   op.type="setText";op.value="replacement";dev.lakeport.runtime.MirrorFixture.apply(mirror,op);
   frame.close();engine.close();mirror.close();d.close();d.close();
   require("retained 🚀".equals(pin.element(1).semantic.value),"pin semantics after sources close");
   require(pin.element(1).width==text.width,"pin geometry");
   if(gradient!=null)require(gradient.raster(17,13,1,0,0).pixels.length==221,"C raster with retained pin");
   try{pin.allNodes.clear();throw new AssertionError("mutable nodes");}catch(UnsupportedOperationException expected){}
   try{pin.element(1).children().clear();throw new AssertionError("mutable children");}catch(UnsupportedOperationException expected){}
   pin.close();try{pin.deepSnapshot();throw new AssertionError("closed pin accepted");}catch(IllegalStateException expected){}
   if(gradient!=null)try{gradient.raster(17,13,1,0,0);throw new AssertionError("gradient after final close");}catch(IllegalStateException expected){}
  }
  System.out.println("NativeDocumentTest PASS: actual C/JNI mapping and retained pins");
 }
}
