package dev.lakeport.runtime.ui;
import android.graphics.Bitmap;
import dev.lakeport.runtime.NativeFrameSnapshot;
import java.nio.ByteBuffer;
/** Platform storage projection, with no color conversion or extra premultiplication.
 * Android/host Skia builds can select different native 8888 channel orders. */
public final class NativeRasterBitmap {
 private NativeRasterBitmap(){}
 private static final class Layout {static final int[] POSITIONS=detect();}
 private static int[] detect(){
  Bitmap probe=Bitmap.createBitmap(1,1,Bitmap.Config.ARGB_8888);
  try{
   if(!probe.isPremultiplied())throw new IllegalStateException("ARGB_8888 is not premultiplied");
   ByteBuffer bytes=ByteBuffer.allocate(probe.getByteCount());probe.setPixel(0,0,0xff123456);probe.copyPixelsToBuffer(bytes);
   int[] wanted={0x12,0x34,0x56,0xff},positions=new int[4];int mask=0;
   for(int i=0;i<4;i++){int found=-1;for(int j=0;j<4;j++)if((bytes.get(j)&255)==wanted[i])found=j;if(found<0||(mask&(1<<found))!=0)throw new IllegalStateException("unsupported ARGB_8888 byte layout");positions[i]=found;mask|=1<<found;}
   bytes.clear();probe.setPixel(0,0,0x80102040);probe.copyPixelsToBuffer(bytes);int[] premultiplied={8,16,32,128};
   for(int i=0;i<4;i++)if((bytes.get(positions[i])&255)!=premultiplied[i])throw new IllegalStateException("unsupported ARGB_8888 premultiplication");
   return positions;
  }finally{probe.recycle();}
 }
 public static Bitmap create(NativeFrameSnapshot.Raster raster){
  ByteBuffer bytes=NativeRasterPixels.bytes(raster.pixels,raster.width,raster.height,raster.stride,Layout.POSITIONS);
  Bitmap candidate=Bitmap.createBitmap(raster.width,raster.height,Bitmap.Config.ARGB_8888);
  try{candidate.copyPixelsFromBuffer(bytes);return candidate;}
  catch(RuntimeException|Error failure){candidate.recycle();throw failure;}
 }
 public static boolean applyFilter(NativeDocument doc,long nodeId,boolean backdrop,Bitmap bitmap,double scale,boolean edgeClamp){
  if(doc==null||bitmap==null||bitmap.isRecycled())return false;
  int w=bitmap.getWidth(),h=bitmap.getHeight();
  if(w<=0||h<=0||w>8192||h>8192)return false;
  long total=(long)w*(long)h*4L;
  if(total>Integer.MAX_VALUE)return false;
  byte[] raw=new byte[(int)total];
  ByteBuffer buf=ByteBuffer.wrap(raw);
  bitmap.copyPixelsToBuffer(buf);
  int[] pos=Layout.POSITIONS;
  boolean nativeRgba=(pos[0]==0&&pos[1]==1&&pos[2]==2&&pos[3]==3);
  byte[] work=nativeRgba?raw:new byte[(int)total];
  if(!nativeRgba){
   for(int i=0;i<raw.length;i+=4){
    work[i]=raw[i+pos[0]];
    work[i+1]=raw[i+pos[1]];
    work[i+2]=raw[i+pos[2]];
    work[i+3]=raw[i+pos[3]];
   }
  }
  boolean applied=doc.applyFilter(nodeId,backdrop,work,w,h,scale,edgeClamp);
  if(!applied)return false;
  if(!nativeRgba){
   for(int i=0;i<raw.length;i+=4){
    raw[i+pos[0]]=work[i];
    raw[i+pos[1]]=work[i+1];
    raw[i+pos[2]]=work[i+2];
    raw[i+pos[3]]=work[i+3];
   }
  }
  buf.rewind();
  bitmap.copyPixelsFromBuffer(buf);
  return true;
 }
 public static boolean applyMask(NativeDocument doc,long nodeId,Bitmap bitmap,double boxX,double boxY,double scale){
  if(doc==null||bitmap==null||bitmap.isRecycled())return false;
  int w=bitmap.getWidth(),h=bitmap.getHeight();
  if(w<=0||h<=0||w>8192||h>8192)return false;
  long total=(long)w*(long)h*4L;
  if(total>Integer.MAX_VALUE)return false;
  byte[] raw=new byte[(int)total];
  ByteBuffer buf=ByteBuffer.wrap(raw);
  bitmap.copyPixelsToBuffer(buf);
  int[] pos=Layout.POSITIONS;
  boolean nativeRgba=(pos[0]==0&&pos[1]==1&&pos[2]==2&&pos[3]==3);
  byte[] work=nativeRgba?raw:new byte[(int)total];
  if(!nativeRgba){
   for(int i=0;i<raw.length;i+=4){
    work[i]=raw[i+pos[0]];
    work[i+1]=raw[i+pos[1]];
    work[i+2]=raw[i+pos[2]];
    work[i+3]=raw[i+pos[3]];
   }
  }
  boolean applied=doc.applyMask(nodeId,work,w,h,boxX,boxY,scale);
  if(!applied)return false;
  if(!nativeRgba){
   for(int i=0;i<raw.length;i+=4){
    raw[i+pos[0]]=work[i];
    raw[i+pos[1]]=work[i+1];
    raw[i+pos[2]]=work[i+2];
    raw[i+pos[3]]=work[i+3];
   }
  }
  buf.rewind();
  bitmap.copyPixelsFromBuffer(buf);
  return true;
 }
 public static boolean renderBackground(NativeDocument doc,long nodeId,Bitmap bitmap,double scale,Bitmap textMask){
  if(doc==null||bitmap==null||bitmap.isRecycled())return false;
  int w=bitmap.getWidth(),h=bitmap.getHeight();
  if(w<=0||h<=0||w>8192||h>8192)return false;
  long total=(long)w*(long)h*4L;
  if(total>Integer.MAX_VALUE)return false;
  int[] pos=Layout.POSITIONS;
  boolean nativeRgba=(pos[0]==0&&pos[1]==1&&pos[2]==2&&pos[3]==3);
  byte[] work=new byte[(int)total];
  byte[] maskWork=null;
  if(textMask!=null&&!textMask.isRecycled()&&textMask.getWidth()==w&&textMask.getHeight()==h){
   byte[] mraw=new byte[(int)total];
   textMask.copyPixelsToBuffer(ByteBuffer.wrap(mraw));
   if(nativeRgba){maskWork=mraw;}
   else{
    maskWork=new byte[(int)total];
    for(int i=0;i<mraw.length;i+=4){
     maskWork[i]=mraw[i+pos[0]];maskWork[i+1]=mraw[i+pos[1]];
     maskWork[i+2]=mraw[i+pos[2]];maskWork[i+3]=mraw[i+pos[3]];
    }
   }
  }
  boolean ok=doc.renderBackground(nodeId,work,w,h,scale,maskWork);
  if(!ok)return false;
  byte[] out=nativeRgba?work:new byte[(int)total];
  if(!nativeRgba){
   for(int i=0;i<work.length;i+=4){
    out[i+pos[0]]=work[i];out[i+pos[1]]=work[i+1];
    out[i+pos[2]]=work[i+2];out[i+pos[3]]=work[i+3];
   }
  }
  bitmap.copyPixelsFromBuffer(ByteBuffer.wrap(out));
  return true;
 }
 public static boolean renderBorderImage(NativeDocument doc,long nodeId,Bitmap bitmap,double scale,Bitmap extImage){
  if(doc==null||bitmap==null||bitmap.isRecycled())return false;
  int w=bitmap.getWidth(),h=bitmap.getHeight();
  if(w<=0||h<=0||w>8192||h>8192)return false;
  long total=(long)w*(long)h*4L;
  if(total>Integer.MAX_VALUE)return false;
  int[] pos=Layout.POSITIONS;
  boolean nativeRgba=(pos[0]==0&&pos[1]==1&&pos[2]==2&&pos[3]==3);
  byte[] work=new byte[(int)total];
  byte[] extWork=null;
  int ew=0,eh=0;
  if(extImage!=null&&!extImage.isRecycled()&&extImage.getWidth()>0&&extImage.getHeight()>0){
   ew=extImage.getWidth();eh=extImage.getHeight();
   long etotal=(long)ew*(long)eh*4L;
   if(ew<=8192&&eh<=8192&&etotal<=Integer.MAX_VALUE){
    byte[] eraw=new byte[(int)etotal];
    extImage.copyPixelsToBuffer(ByteBuffer.wrap(eraw));
    if(nativeRgba){extWork=eraw;}
    else{
     extWork=new byte[(int)etotal];
     for(int i=0;i<eraw.length;i+=4){
      extWork[i]=eraw[i+pos[0]];extWork[i+1]=eraw[i+pos[1]];
      extWork[i+2]=eraw[i+pos[2]];extWork[i+3]=eraw[i+pos[3]];
     }
    }
   }
  }
  boolean ok=doc.renderBorderImage(nodeId,work,w,h,scale,extWork,ew,eh);
  if(!ok)return false;
  byte[] out=nativeRgba?work:new byte[(int)total];
  if(!nativeRgba){
   for(int i=0;i<work.length;i+=4){
    out[i+pos[0]]=work[i];out[i+pos[1]]=work[i+1];
    out[i+pos[2]]=work[i+2];out[i+pos[3]]=work[i+3];
   }
  }
  bitmap.copyPixelsFromBuffer(ByteBuffer.wrap(out));
  return true;
 }
 public static boolean blendComposite(NativeDocument doc,long nodeId,Bitmap dstBackdrop,Bitmap srcElem,float opacity){
  if(doc==null||dstBackdrop==null||dstBackdrop.isRecycled()||srcElem==null||srcElem.isRecycled())return false;
  int w=dstBackdrop.getWidth(),h=dstBackdrop.getHeight();
  if(w<=0||h<=0||w>8192||h>8192||srcElem.getWidth()!=w||srcElem.getHeight()!=h)return false;
  long total=(long)w*(long)h*4L;
  if(total>Integer.MAX_VALUE)return false;
  byte[] draw=new byte[(int)total],sraw=new byte[(int)total];
  ByteBuffer dbuf=ByteBuffer.wrap(draw);
  dstBackdrop.copyPixelsToBuffer(dbuf);
  srcElem.copyPixelsToBuffer(ByteBuffer.wrap(sraw));
  int[] pos=Layout.POSITIONS;
  boolean nativeRgba=(pos[0]==0&&pos[1]==1&&pos[2]==2&&pos[3]==3);
  byte[] dwork=nativeRgba?draw:new byte[(int)total];
  byte[] swork=nativeRgba?sraw:new byte[(int)total];
  if(!nativeRgba){
   for(int i=0;i<draw.length;i+=4){
    dwork[i]=draw[i+pos[0]];dwork[i+1]=draw[i+pos[1]];dwork[i+2]=draw[i+pos[2]];dwork[i+3]=draw[i+pos[3]];
    swork[i]=sraw[i+pos[0]];swork[i+1]=sraw[i+pos[1]];swork[i+2]=sraw[i+pos[2]];swork[i+3]=sraw[i+pos[3]];
   }
  }
  boolean ok=doc.blendComposite(nodeId,dwork,swork,w,h,opacity);
  if(!ok)return false;
  if(!nativeRgba){
   for(int i=0;i<draw.length;i+=4){
    draw[i+pos[0]]=dwork[i];draw[i+pos[1]]=dwork[i+1];draw[i+pos[2]]=dwork[i+2];draw[i+pos[3]]=dwork[i+3];
   }
  }
  dbuf.rewind();
  dstBackdrop.copyPixelsFromBuffer(dbuf);
  return true;
 }
 public static Bitmap warpTransform(NativeDocument doc,Bitmap src,double ux0,double uy0,double srcScale,
                                    double[] mat16,int clipX0,int clipY0,int clipX1,int clipY1,int[] outBounds4){
  if(doc==null||src==null||src.isRecycled()||mat16==null||mat16.length<16||outBounds4==null||outBounds4.length<4)return null;
  int w=src.getWidth(),h=src.getHeight();
  if(w<=0||h<=0||w>8192||h>8192)return null;
  long total=(long)w*(long)h*4L;
  if(total>Integer.MAX_VALUE)return null;
  byte[] raw=new byte[(int)total];
  src.copyPixelsToBuffer(ByteBuffer.wrap(raw));
  int[] pos=Layout.POSITIONS;
  boolean nativeRgba=(pos[0]==0&&pos[1]==1&&pos[2]==2&&pos[3]==3);
  byte[] work=nativeRgba?raw:new byte[(int)total];
  if(!nativeRgba){
   for(int i=0;i<raw.length;i+=4){
    work[i]=raw[i+pos[0]];
    work[i+1]=raw[i+pos[1]];
    work[i+2]=raw[i+pos[2]];
    work[i+3]=raw[i+pos[3]];
   }
  }
  byte[] dstRgba=doc.warpTransform(work,w,h,ux0,uy0,srcScale,mat16,clipX0,clipY0,clipX1,clipY1,outBounds4);
  if(dstRgba==null||outBounds4[2]<=0||outBounds4[3]<=0)return null;
  int dw=outBounds4[2],dh=outBounds4[3];
  byte[] dstRaw=nativeRgba?dstRgba:new byte[dstRgba.length];
  if(!nativeRgba){
   for(int i=0;i<dstRgba.length;i+=4){
    dstRaw[i+pos[0]]=dstRgba[i];
    dstRaw[i+pos[1]]=dstRgba[i+1];
    dstRaw[i+pos[2]]=dstRgba[i+2];
    dstRaw[i+pos[3]]=dstRgba[i+3];
   }
  }
  Bitmap out=Bitmap.createBitmap(dw,dh,Bitmap.Config.ARGB_8888);
  try{out.copyPixelsFromBuffer(ByteBuffer.wrap(dstRaw));return out;}
  catch(RuntimeException|Error failure){out.recycle();throw failure;}
 }
}
