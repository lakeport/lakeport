package dev.lakeport.runtime.ui;

import android.graphics.*;
import android.graphics.drawable.Drawable;
import dev.lakeport.runtime.NativeFrameSnapshot;

/** Paint-only projection of an immutable C frame. Caller closes on replacement/teardown. */
public final class NativeBackgroundDrawable extends Drawable implements AutoCloseable {
    private final NativeDocument pin;
    private final NativeDocument.Element element;
    private final float density;
    private final boolean drawBackground;
    private final Paint paint=new Paint(Paint.ANTI_ALIAS_FLAG);
    private final RectF boxRect=new RectF();
    private final RectF innerRect=new RectF();
    private final RectF drawRect=new RectF();
    private final RectF shadowRect=new RectF();
    private final Path outerPath=new Path();
    private final Path holePath=new Path();
    private final Path wedgePath=new Path();
    private final Path shadowPath=new Path();
    private final float[] radiiBuf=new float[8];
    private final float[] edgeWidths=new float[4];
    private final String[] edgeStyles=new String[4];
    private final DashPathEffect[] edgeDashCache=new DashPathEffect[4];
    private final float[] edgeDashUnit=new float[4];
    private DashPathEffect colRuleDashCache;
    private float colRuleDashOn=-1f,colRuleDashOff=-1f;
    private BlurMaskFilter cachedBlurFilter;
    private float cachedBlurRadius=-1f;
    private int cachedBoundsL,cachedBoundsT,cachedBoundsR,cachedBoundsB;
    private boolean hasCachedOuter;
    private Bitmap bitmap;
    private float rasterWidth=-1,rasterHeight=-1;
    private float rasterLeft,rasterTop,rasterRight,rasterBottom;
    private Bitmap borderImageBitmap;
    private float borderImageWidth=-1,borderImageHeight=-1;
    private float borderImageOutT,borderImageOutR,borderImageOutB,borderImageOutL;
    private boolean closed;
    private int alpha=255;
    private ColorFilter filter;
    public NativeBackgroundDrawable(NativeDocument document,NativeDocument.Element element,float density) {
        this(document,element,density,true);
    }
    public NativeBackgroundDrawable(NativeDocument document,NativeDocument.Element element,float density,boolean drawBackground) {
        this.drawBackground=drawBackground;
        if(element==null||!Float.isFinite(density)||density<=0)throw new IllegalArgumentException("paint input");
        NativeDocument retained=document.deepSnapshot();
        if(retained.element(element.id)!=element){retained.close();throw new IllegalArgumentException("foreign element");}
        this.pin=retained;this.element=element;this.density=density;
    }
    private Path fillRounded(Path target,RectF box,float inset) {
        target.rewind();
        for(int i=0;i<4;i++)radiiBuf[2*i]=radiiBuf[2*i+1]=Math.max(0,element.paint_facts.radii.get(i).floatValue()*density-inset);
        target.addRoundRect(box,radiiBuf,Path.Direction.CW);return target;
    }
    private void color(int c) {
        paint.reset();paint.setAntiAlias(true);paint.setColor(c);
        paint.setAlpha(Math.round((c>>>24)*alpha/255f));paint.setColorFilter(filter);
    }
    private DashPathEffect edgeDash(int idx,float unit) {
        if(edgeDashCache[idx]==null||edgeDashUnit[idx]!=unit) {
            edgeDashUnit[idx]=unit;
            edgeDashCache[idx]=new DashPathEffect(new float[]{unit,unit},0f);
        }
        return edgeDashCache[idx];
    }
    private DashPathEffect colRuleDash(float on,float off) {
        if(colRuleDashCache==null||colRuleDashOn!=on||colRuleDashOff!=off) {
            colRuleDashOn=on;colRuleDashOff=off;
            colRuleDashCache=new DashPathEffect(new float[]{on,off},0f);
        }
        return colRuleDashCache;
    }
    private BlurMaskFilter blurFilter(float radius) {
        if(cachedBlurFilter==null||cachedBlurRadius!=radius) {
            cachedBlurRadius=radius;
            cachedBlurFilter=new BlurMaskFilter(radius,BlurMaskFilter.Blur.NORMAL);
        }
        return cachedBlurFilter;
    }
    @Override @SuppressWarnings("deprecation") public synchronized void draw(Canvas canvas) {
        if(closed)return;
        Rect bounds=getBounds();if(bounds.isEmpty())return;
        NativePaintStyle s=element.paint;
        boxRect.set(bounds);
        if(!hasCachedOuter||cachedBoundsL!=bounds.left||cachedBoundsT!=bounds.top
                ||cachedBoundsR!=bounds.right||cachedBoundsB!=bounds.bottom) {
            fillRounded(outerPath,boxRect,0f);
            cachedBoundsL=bounds.left;cachedBoundsT=bounds.top;
            cachedBoundsR=bounds.right;cachedBoundsB=bounds.bottom;
            hasCachedOuter=true;
        }
        Path outer=outerPath;
        drawShadows(canvas,boxRect,outer,false);
        int save=canvas.save();canvas.clipPath(outer);
        boolean paintBg=drawBackground&&!element.suppress_background;
        int bgFlags=pin.bgFlags(element.id);
        if(paintBg&&(bgFlags&1)!=0) {
            if((bgFlags&2)==0) {
                int bw=Math.max(1,Math.round(boxRect.width())),bh=Math.max(1,Math.round(boxRect.height()));
                if(bw<=4096&&bh<=4096&&(long)bw*(long)bh<=16777216L) {
                    if(bitmap==null||rasterWidth!=boxRect.width()||rasterHeight!=boxRect.height()) {
                        boolean reused=bitmap!=null&&!bitmap.isRecycled()&&bitmap.getWidth()==bw&&bitmap.getHeight()==bh;
                        Bitmap candidate=reused?bitmap:Bitmap.createBitmap(bw,bh,Bitmap.Config.ARGB_8888);
                        if(reused)candidate.eraseColor(0);
                        if(NativeRasterBitmap.renderBackground(pin,element.id,candidate,density,null)) {
                            if(!reused&&bitmap!=null)bitmap.recycle();
                            bitmap=candidate;
                            rasterWidth=boxRect.width();rasterHeight=boxRect.height();
                            rasterLeft=0;rasterTop=0;rasterRight=boxRect.width();rasterBottom=boxRect.height();
                        } else if(!reused) {
                            candidate.recycle();
                        }
                    }
                    if(bitmap!=null){color(0xffffffff);drawRect.set(boxRect.left,boxRect.top,boxRect.right,boxRect.bottom);canvas.drawBitmap(bitmap,null,drawRect,paint);}
                }
            }
        } else {
            if(paintBg){color(s.finalColor("background_color"));canvas.drawPath(outer,paint);}
            if(paintBg&&s.has_gradient&&s.precise_gradient!=null) {
                if(bitmap==null||rasterWidth!=boxRect.width()||rasterHeight!=boxRect.height()) {
                    NativeFrameSnapshot.Raster raster=s.precise_gradient.raster(boxRect.width()/density,boxRect.height()/density,density,0,0);
                    if(raster.width>0&&raster.height>0) {
                        Bitmap candidate=NativeRasterBitmap.create(raster);
                        if(bitmap!=null)bitmap.recycle();bitmap=candidate;
                        rasterWidth=boxRect.width();rasterHeight=boxRect.height();
                        rasterLeft=(float)(raster.x*density);rasterTop=(float)(raster.y*density);
                        rasterRight=(float)((raster.x+raster.width/raster.scale)*density);
                        rasterBottom=(float)((raster.y+raster.height/raster.scale)*density);
                    }
                }
                if(bitmap!=null){color(0xffffffff);drawRect.set(boxRect.left+rasterLeft,boxRect.top+rasterTop,boxRect.left+rasterRight,boxRect.top+rasterBottom);canvas.drawBitmap(bitmap,null,drawRect,paint);}
            }
        }
        drawShadows(canvas,boxRect,outer,true);
        boolean hasBorderImage=false;
        if(!element.suppress_borders&&(bgFlags&4)!=0) {
            if(borderImageBitmap==null||borderImageWidth!=boxRect.width()||borderImageHeight!=boxRect.height()) {
                double[] outsets=pin.borderImageOutsets(element.id);
                if(outsets!=null&&outsets.length>=4) {
                    float ot=(float)(outsets[0]*density),or=(float)(outsets[1]*density),ob=(float)(outsets[2]*density),ol=(float)(outsets[3]*density);
                    int bw=Math.max(1,Math.round(boxRect.width()+ol+or)),bh=Math.max(1,Math.round(boxRect.height()+ot+ob));
                    if(bw<=4096&&bh<=4096&&(long)bw*(long)bh<=16777216L) {
                        boolean reused=borderImageBitmap!=null&&!borderImageBitmap.isRecycled()&&borderImageBitmap.getWidth()==bw&&borderImageBitmap.getHeight()==bh;
                        Bitmap candidate=reused?borderImageBitmap:Bitmap.createBitmap(bw,bh,Bitmap.Config.ARGB_8888);
                        if(reused)candidate.eraseColor(0);
                        if(NativeRasterBitmap.renderBorderImage(pin,element.id,candidate,density,null)) {
                            if(!reused&&borderImageBitmap!=null)borderImageBitmap.recycle();
                            borderImageBitmap=candidate;
                            borderImageWidth=boxRect.width();borderImageHeight=boxRect.height();
                            borderImageOutT=ot;borderImageOutR=or;borderImageOutB=ob;borderImageOutL=ol;
                        } else if(!reused) {
                            candidate.recycle();
                        }
                    }
                }
            }
            hasBorderImage=(borderImageBitmap!=null);
        }
        if(!element.suppress_borders&&!hasBorderImage) {
            edgeWidths[0]=(float)s.border_top*density;
            edgeWidths[1]=(float)s.border_right*density;
            edgeWidths[2]=(float)s.border_bottom*density;
            edgeWidths[3]=(float)s.border_left*density;
            NativePaintStyle.BorderEdge[] colors=NativePaintStyle.BorderEdge.values();
            for(int i=0;i<4;i++)edgeStyles[i]=s.finalBorderStyle(colors[i]);
            innerRect.set(boxRect.left+edgeWidths[3],boxRect.top+edgeWidths[0],boxRect.right-edgeWidths[1],boxRect.bottom-edgeWidths[2]);
            Path hole=fillRounded(holePath,innerRect,Math.min(Math.min(edgeWidths[0],edgeWidths[1]),Math.min(edgeWidths[2],edgeWidths[3])));
            canvas.clipPath(hole,Region.Op.DIFFERENCE);
            for(int i=0;i<4;i++) {
                if(edgeWidths[i]<=0||"LP_BORDER_NONE".equals(edgeStyles[i])||"LP_BORDER_HIDDEN".equals(edgeStyles[i]))continue;
                int edgeSave=canvas.save();
                wedgePath.rewind();
                if(i==0){wedgePath.moveTo(boxRect.left,boxRect.top);wedgePath.lineTo(boxRect.right,boxRect.top);wedgePath.lineTo(innerRect.right,innerRect.top);wedgePath.lineTo(innerRect.left,innerRect.top);}
                else if(i==1){wedgePath.moveTo(boxRect.right,boxRect.top);wedgePath.lineTo(boxRect.right,boxRect.bottom);wedgePath.lineTo(innerRect.right,innerRect.bottom);wedgePath.lineTo(innerRect.right,innerRect.top);}
                else if(i==2){wedgePath.moveTo(boxRect.right,boxRect.bottom);wedgePath.lineTo(boxRect.left,boxRect.bottom);wedgePath.lineTo(innerRect.left,innerRect.bottom);wedgePath.lineTo(innerRect.right,innerRect.bottom);}
                else {wedgePath.moveTo(boxRect.left,boxRect.bottom);wedgePath.lineTo(boxRect.left,boxRect.top);wedgePath.lineTo(innerRect.left,innerRect.top);wedgePath.lineTo(innerRect.left,innerRect.bottom);}
                wedgePath.close();canvas.clipPath(wedgePath);
                color(s.finalBorderColor(colors[i]));
                if("LP_BORDER_SOLID".equals(edgeStyles[i]))canvas.drawPath(outer,paint);
                else {
                    paint.setStyle(Paint.Style.STROKE);paint.setStrokeWidth(edgeWidths[i]);
                    float unit=edgeWidths[i]*("LP_BORDER_DOTTED".equals(edgeStyles[i])?1:3);
                    paint.setPathEffect(edgeDash(i,unit));
                    float l=boxRect.left,t=boxRect.top,r=boxRect.right,b=boxRect.bottom;
                    if(i==0)canvas.drawLine(l,t+edgeWidths[i]/2,r,t+edgeWidths[i]/2,paint);
                    if(i==1)canvas.drawLine(r-edgeWidths[i]/2,t,r-edgeWidths[i]/2,b,paint);
                    if(i==2)canvas.drawLine(r,b-edgeWidths[i]/2,l,b-edgeWidths[i]/2,paint);
                    if(i==3)canvas.drawLine(l+edgeWidths[i]/2,b,l+edgeWidths[i]/2,t,paint);
                }
                canvas.restoreToCount(edgeSave);
            }
        }
        drawColumnRules(canvas);
        canvas.restoreToCount(save);
        if(hasBorderImage&&borderImageBitmap!=null) {
            color(0xffffffff);
            drawRect.set(boxRect.left-borderImageOutL,boxRect.top-borderImageOutT,
                         boxRect.right+borderImageOutR,boxRect.bottom+borderImageOutB);
            canvas.drawBitmap(borderImageBitmap,null,drawRect,paint);
        }
    }
    private static int shadeRuleColor(int c,boolean dark) {
        int a=(c>>>24)&0xff,r=(c>>>16)&0xff,g=(c>>>8)&0xff,b=c&0xff;
        if(dark){r=(r*2)/3;g=(g*2)/3;b=(b*2)/3;}
        else{r=r+((255-r)/3);g=g+((255-g)/3);b=b+((255-b)/3);}
        return (a<<24)|(r<<16)|(g<<8)|b;
    }
    private void drawColumnRules(Canvas canvas) {
        if(element.col_rule_count<=0||element.col_rules==null||element.col_rules.isEmpty())return;
        NativePaintStyle s=element.paint;
        String st=s.column_rule_style;
        if("LP_BORDER_NONE".equals(st)||"LP_BORDER_HIDDEN".equals(st))return;
        int col=s.column_rule_color;
        if((col>>>24)==0)return;
        float ox=(float)(-element.scroll_offset_x*density);
        float oy=(float)(-element.scroll_offset_y*density);
        int cnt=(int)Math.min(element.col_rule_count,element.col_rules.size());
        for(int i=0;i<cnt;i++) {
            NativeFrameSnapshot.Record r=(NativeFrameSnapshot.Record)element.col_rules.get(i);
            float rw=(float)(NativePaintStyle.number(r,"w")*density);
            float rh=(float)(NativePaintStyle.number(r,"h")*density);
            if(rw<=0f||rh<=0f)continue;
            float rx=(float)(NativePaintStyle.number(r,"x")*density)+ox;
            float ry=(float)(NativePaintStyle.number(r,"y")*density)+oy;
            if("LP_BORDER_SOLID".equals(st)) {
                color(col);
                canvas.drawRect(rx,ry,rx+rw,ry+rh,paint);
            } else if("LP_BORDER_DASHED".equals(st)||"LP_BORDER_DOTTED".equals(st)) {
                color(col);
                paint.setStyle(Paint.Style.STROKE);
                paint.setStrokeWidth(rw);
                paint.setStrokeCap(Paint.Cap.BUTT);
                float on="LP_BORDER_DASHED".equals(st)?Math.max(3f*density,rw*3f):Math.max(1f*density,rw);
                float off="LP_BORDER_DASHED".equals(st)?Math.max(2f*density,rw*2f):Math.max(1.5f*density,rw*1.5f);
                paint.setPathEffect(colRuleDash(on,off));
                float cx=rx+rw*0.5f;
                canvas.drawLine(cx,ry,cx,ry+rh,paint);
            } else if("LP_BORDER_DOUBLE".equals(st)) {
                color(col);
                if(rw<3f*density) {
                    canvas.drawRect(rx,ry,rx+rw,ry+rh,paint);
                } else {
                    float bar=Math.max(1f,(float)Math.floor(rw/3f));
                    canvas.drawRect(rx,ry,rx+bar,ry+rh,paint);
                    canvas.drawRect(rx+rw-bar,ry,rx+rw,ry+rh,paint);
                }
            } else if("LP_BORDER_GROOVE".equals(st)||"LP_BORDER_RIDGE".equals(st)) {
                boolean groove="LP_BORDER_GROOVE".equals(st);
                float half=rw*0.5f;
                color(shadeRuleColor(col,groove));
                canvas.drawRect(rx,ry,rx+half,ry+rh,paint);
                color(shadeRuleColor(col,!groove));
                canvas.drawRect(rx+half,ry,rx+rw,ry+rh,paint);
            } else if("LP_BORDER_INSET".equals(st)||"LP_BORDER_OUTSET".equals(st)) {
                color(shadeRuleColor(col,"LP_BORDER_INSET".equals(st)));
                canvas.drawRect(rx,ry,rx+rw,ry+rh,paint);
            }
        }
    }
    @SuppressWarnings("deprecation")
    private void drawShadows(Canvas canvas,RectF box,Path outer,boolean inset) {
        NativePaintStyle s=element.paint;
        // C shadow facts only. Canvas blur is platform rasterization, not CSS evaluation.
        for(int i=(int)s.shadow_count-1;i>=0;i--) {
            NativeFrameSnapshot.Record sh=(NativeFrameSnapshot.Record)s.shadows.get(i);
            if(NativePaintStyle.flag(sh,"inset")!=inset)continue;
            float spread=(float)NativePaintStyle.number(sh,"spread")*density;
            shadowRect.set(box);shadowRect.inset(inset?spread:-spread,inset?spread:-spread);
            shadowRect.offset((float)NativePaintStyle.number(sh,"offset_x")*density,(float)NativePaintStyle.number(sh,"offset_y")*density);
            color((int)NativePaintStyle.integer(sh,"color"));
            float blur=(float)NativePaintStyle.number(sh,"blur")*density;
            if(blur>0)paint.setMaskFilter(blurFilter(blur/2f));
            int save=canvas.save();
            if(inset) {
                canvas.clipPath(outer);
                shadowPath.rewind();shadowPath.setFillType(Path.FillType.EVEN_ODD);
                float extent=Math.max(box.width(),box.height())+blur*4+Math.abs(spread)*2;
                shadowPath.addRect(box.left-extent,box.top-extent,box.right+extent,box.bottom+extent,Path.Direction.CW);
                shadowPath.addPath(fillRounded(holePath,shadowRect,spread));canvas.drawPath(shadowPath,paint);
            } else {
                canvas.clipPath(outer,Region.Op.DIFFERENCE);
                canvas.drawPath(fillRounded(holePath,shadowRect,-spread),paint);
            }
            canvas.restoreToCount(save);
        }
    }
    @Override public synchronized void close(){if(!closed){closed=true;if(bitmap!=null){bitmap.recycle();bitmap=null;}if(borderImageBitmap!=null){borderImageBitmap.recycle();borderImageBitmap=null;}pin.close();}}
    @Override public void setAlpha(int value){alpha=Math.max(0,Math.min(255,value));invalidateSelf();}
    @Override public void setColorFilter(ColorFilter value){filter=value;invalidateSelf();}
    @Override @SuppressWarnings("deprecation") public int getOpacity(){return PixelFormat.TRANSLUCENT;}
}
