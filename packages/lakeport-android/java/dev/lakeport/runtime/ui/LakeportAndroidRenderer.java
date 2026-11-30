package dev.lakeport.runtime.ui;

import android.app.Activity;
import android.content.ActivityNotFoundException;
import android.content.ClipData;
import android.content.Context;
import android.content.Intent;
import android.graphics.Bitmap;
import android.graphics.BlendMode;
import android.graphics.BlendModeColorFilter;
import android.graphics.BlurMaskFilter;
import android.graphics.Canvas;
import android.graphics.DashPathEffect;
import android.graphics.MaskFilter;
import android.graphics.Matrix;
import android.graphics.Outline;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.Rect;
import android.graphics.RectF;
import android.graphics.drawable.Drawable;
import android.graphics.text.LineBreakConfig;
import android.net.Uri;
import android.os.Build;
import android.text.Editable;
import android.text.InputType;
import android.text.Layout;
import android.text.SpannableString;
import android.text.Spanned;
import android.text.StaticLayout;
import android.text.TextPaint;
import android.text.TextUtils;
import android.text.TextWatcher;
import android.text.style.BackgroundColorSpan;
import android.text.style.MetricAffectingSpan;
import android.util.TypedValue;
import android.view.DragEvent;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.PointerIcon;
import android.view.View;
import android.view.ViewGroup;
import android.view.ViewConfiguration;
import android.view.ViewOutlineProvider;
import android.view.ViewParent;
import android.view.inputmethod.BaseInputConnection;
import android.view.inputmethod.EditorInfo;
import android.widget.Button;
import android.widget.EditText;
import android.widget.HorizontalScrollView;
import android.widget.ImageView;
import android.widget.ScrollView;
import android.widget.TextView;
import dev.lakeport.runtime.LakeportSession;
import dev.lakeport.runtime.NativeStyleFrame;
import dev.lakeport.runtime.NativeFrameSnapshot;
import dev.lakeport.runtime.NativeWire;
import dev.lakeport.runtime.ViewMirror;
import dev.lakeport.runtime.Wire2;
import dev.lakeport.runtime.css.ViewportContext;
import dev.lakeport.runtime.layout.AndroidFrameMeasurements;
import dev.lakeport.runtime.layout.CssBoxViewGroup;
import dev.lakeport.runtime.plugin.NativeProperties;
import dev.lakeport.runtime.plugin.LakeportNativeViewFactory;
import dev.lakeport.runtime.plugin.LakeportPluginRegistry;
import java.util.*;

/** Native widgets over one immutable shared-C frame. Java projects platform input and paint;
 * CSS, layout, keyframes, transitions and FLIP are evaluated only by the owning C engine. */
public final class LakeportAndroidRenderer implements LakeportSession.Listener, CssBoxViewGroup.Geometry {
    public interface Host {
        void failed(String message);
        void documentBackground(int argb);
        default void onTitleChanged(String title) {}
    }
    private interface CanvasDraw { void draw(Canvas canvas); }
    static final class NodeView {
        final long id; final String type; final boolean genericButton;
        NativeDocument binding,dispatchSource; NativeDocument.Element el;
        View outer; CssBoxViewGroup box; ScrollView vs; HorizontalScrollView hs;
        TextView text,error; Button button; EditText edit; Drawable nativeBg;
        NativeBackgroundDrawable background;
        Boolean multilineApplied;
        String inputConfigKey;
        String shown=""; boolean live=true,initialized; float downX,downY; boolean pointerDragArmed;
        SvgDrawable svg; ImageView imageView; int imgToken; String appliedImgSrc;
        View nativeView; LakeportNativeViewFactory nativeFactory;
        String appliedNativeViewType; NativeProperties appliedNativeProps;
        double[] customTransform;
        boolean hasGeom,prevLaidOut,prevScrollX,prevScrollY,prevFixed;
        double prevAbsX,prevAbsY,prevW,prevH,prevScrollW,prevScrollH,prevPadL,prevPadT,prevPadR,prevPadB,prevBorderL,prevBorderT,prevErrH;
        String lastFocusCommand;
        boolean updateGeometry(NativeDocument.Element e){
            boolean dirty=!hasGeom
                ||prevLaidOut!=e.laid_out||prevScrollX!=e.scroll_x||prevScrollY!=e.scroll_y||prevFixed!=e.in_fixed_layer
                ||prevAbsX!=e.abs_x||prevAbsY!=e.abs_y||prevW!=e.width||prevH!=e.height
                ||prevScrollW!=e.scroll_width||prevScrollH!=e.scroll_height
                ||prevPadL!=e.pad_left||prevPadT!=e.pad_top||prevPadR!=e.pad_right||prevPadB!=e.pad_bottom
                ||prevBorderL!=e.paint.border_left||prevBorderT!=e.paint.border_top||prevErrH!=e.error_height;
            hasGeom=true;
            prevLaidOut=e.laid_out;prevScrollX=e.scroll_x;prevScrollY=e.scroll_y;prevFixed=e.in_fixed_layer;
            prevAbsX=e.abs_x;prevAbsY=e.abs_y;prevW=e.width;prevH=e.height;
            prevScrollW=e.scroll_width;prevScrollH=e.scroll_height;
            prevPadL=e.pad_left;prevPadT=e.pad_top;prevPadR=e.pad_right;prevPadB=e.pad_bottom;
            prevBorderL=e.paint.border_left;prevBorderT=e.paint.border_top;prevErrH=e.error_height;
            return dirty;
        }
        NodeView(long id,String type,boolean genericButton) {this.id=id;this.type=type;this.genericButton=genericButton;}
        View paintTarget(){return vs!=null?vs:hs!=null?hs:box!=null?box:edit!=null?edit:text;}
    }
    private boolean pointerVisible(NodeView v){return v.live&&v.el!=null&&v.el.laid_out&&!v.el.paint.pointer_events_none&&current(v.binding);}
    private boolean pointerEnabled(NodeView v){return pointerVisible(v)&&v.el.enabled;}
    private Path roundedBorderBox(NativeDocument.Element e,float w,float h){
        float[] r=new float[8];
        for(int i=0;i<4;i++)r[2*i]=r[2*i+1]=Math.max(0f,e.paint_facts.radii.get(i).floatValue()*density);
        Path path=new Path();path.addRoundRect(new RectF(0f,0f,w,h),r,Path.Direction.CW);return path;
    }
    private Matrix matrixToRoot(View view){
        List<View> chain=new ArrayList<>();
        for(View cur=view;cur!=null&&cur!=root;){
            chain.add(cur);
            ViewParent p=cur.getParent();
            cur=p instanceof View?(View)p:null;
        }
        Matrix m=new Matrix();
        for(int i=chain.size()-1;i>=0;i--){
            View cur=chain.get(i);
            ViewParent p=cur.getParent();
            int psx=p instanceof View?((View)p).getScrollX():0;
            int psy=p instanceof View?((View)p).getScrollY():0;
            m.preTranslate(cur.getLeft()-psx,cur.getTop()-psy);
            Matrix vm=cur.getMatrix();
            if(vm!=null&&!vm.isIdentity())m.preConcat(vm);
        }
        return m;
    }
    private static int outlineShadeColor(int argb,boolean lighten){
        int a=(argb>>>24)&0xFF,r=(argb>>>16)&0xFF,g=(argb>>>8)&0xFF,b=argb&0xFF;
        if(lighten){
            r=r+((255-r)*2)/5;g=g+((255-g)*2)/5;b=b+((255-b)*2)/5;
        }else{
            r=(r*3)/5;g=(g*3)/5;b=(b*3)/5;
        }
        return (a<<24)|(r<<16)|(g<<8)|b;
    }
    private Path outlineRounded(NativeDocument.Element e,RectF rect,float expand){
        float[] r=new float[8];
        for(int i=0;i<4;i++){
            float base=Math.max(0f,e.paint_facts.radii.get(i).floatValue()*density);
            float ri=base>0f?Math.max(0f,base+expand):0f;
            r[2*i]=ri;r[2*i+1]=ri;
        }
        Path p=new Path();p.addRoundRect(rect,r,Path.Direction.CW);return p;
    }
    private void applyScrollbarAndOverscroll(View scroller, boolean horizontal, NativeDocument.Element e) {
        if (scroller == null || e == null || e.paint == null) return;
        NativePaintStyle s = e.paint;
        boolean userScrollable = horizontal ? e.paint_facts.user_scroll_x : e.paint_facts.user_scroll_y;
        boolean nativeBar = userScrollable
                && !s.hidesScrollbars() && !s.hasStyledScrollbars();
        if (horizontal) scroller.setHorizontalScrollBarEnabled(nativeBar);
        else scroller.setVerticalScrollBarEnabled(nativeBar);
        boolean isDocRoot = (scroller == docScroll || scroller == docHorizontal);
        double viewportExtent = isDocRoot
                ? (horizontal ? viewport.widthDp : viewport.heightDp)
                : (horizontal ? Math.max(0.0, e.width - s.border_left - s.border_right)
                              : Math.max(0.0, e.height - s.border_top - s.border_bottom));
        double scrollExtent = horizontal ? e.scroll_width : e.scroll_height;
        boolean canScroll = userScrollable && scrollExtent > viewportExtent + 0.5;
        scroller.setFocusable(canScroll);
        if (isDocRoot) {
            scroller.setImportantForAccessibility(canScroll
                    ? View.IMPORTANT_FOR_ACCESSIBILITY_AUTO
                    : View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        }
        String ob = horizontal ? s.overscroll_behavior_x : s.overscroll_behavior_y;
        if ("LP_OVERSCROLL_NONE".equals(ob)) {
            scroller.setOverScrollMode(View.OVER_SCROLL_NEVER);
            scroller.setNestedScrollingEnabled(false);
        } else if ("LP_OVERSCROLL_CONTAIN".equals(ob)) {
            scroller.setOverScrollMode(View.OVER_SCROLL_IF_CONTENT_SCROLLS);
            scroller.setNestedScrollingEnabled(false);
        } else {
            scroller.setOverScrollMode(View.OVER_SCROLL_IF_CONTENT_SCROLLS);
            scroller.setNestedScrollingEnabled(true);
        }
    }
    private void drawScrollbars(Canvas canvas, NativeDocument.Element e, float w, float h) {
        if (e == null || e.paint == null || e.parent() == null) return;
        NativePaintStyle s = e.paint;
        if (!s.hasStyledScrollbars()) return;
        float thickCss = "LP_SCROLLBAR_WIDTH_THIN".equals(s.scrollbar_width) ? 10f : 15f;
        float bl = (float)s.border_left * density, bt = (float)s.border_top * density;
        float br = (float)s.border_right * density, bb = (float)s.border_bottom * density;
        float iw = Math.max(0f, w - bl - br), ih = Math.max(0f, h - bt - bb);
        if (iw <= 0f || ih <= 0f) return;
        float thick = thickCss * density;
        boolean needV = "LP_OVERFLOW_SCROLL".equals(s.overflow_y)
                || ("LP_OVERFLOW_AUTO".equals(s.overflow_y) && e.scroll_height * density > ih + 0.5f);
        boolean needH = "LP_OVERFLOW_SCROLL".equals(s.overflow_x)
                || ("LP_OVERFLOW_AUTO".equals(s.overflow_x) && e.scroll_width * density > iw + 0.5f);
        if (!needV && !needH) return;
        boolean customCol = (s.scrollbar_color_flags & 1L) != 0L;
        int trackCol = customCol ? s.scrollbar_track_color : 0xFFF1F1F1;
        int thumbCol = customCol ? s.scrollbar_thumb_color : 0xFFC1C1C1;
        Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
        p.setStyle(Paint.Style.FILL);
        int save = canvas.save();
        try {
            canvas.clipRect(bl, bt, bl + iw, bt + ih);
            float vTrackH = needH ? Math.max(0f, ih - thick) : ih;
            float hTrackW = needV ? Math.max(0f, iw - thick) : iw;
            float inset = ("LP_SCROLLBAR_WIDTH_THIN".equals(s.scrollbar_width) ? 2f : 3f) * density;
            if (needV && vTrackH > 0f) {
                float vx = s.direction_rtl ? bl : (bl + iw - thick);
                if ((trackCol >>> 24) != 0) {
                    p.setColor(trackCol);
                    canvas.drawRect(vx, bt, vx + thick, bt + vTrackH, p);
                }
                if ((thumbCol >>> 24) != 0 && e.scroll_height * density > ih + 0.5f) {
                    float maxS = Math.max(1f, (float)e.scroll_height * density - ih);
                    float avail = Math.max(0f, vTrackH - 2f * inset);
                    float th = Math.max(Math.min(avail, 20f * density), avail * (ih / ((float)e.scroll_height * density)));
                    if (th > avail) th = avail;
                    float frac = Math.max(0f, Math.min(1f, ((float)e.scroll_offset_y * density) / maxS));
                    float ty = bt + inset + frac * Math.max(0f, avail - th);
                    float tw = Math.max(1f, thick - 2f * inset);
                    float rad = tw * 0.5f;
                    p.setColor(thumbCol);
                    canvas.drawRoundRect(new RectF(vx + inset, ty, vx + inset + tw, ty + th), rad, rad, p);
                }
            }
            if (needH && hTrackW > 0f) {
                float hx = (needV && s.direction_rtl) ? (bl + thick) : bl;
                float hy = bt + ih - thick;
                if ((trackCol >>> 24) != 0) {
                    p.setColor(trackCol);
                    canvas.drawRect(hx, hy, hx + hTrackW, hy + thick, p);
                }
                if ((thumbCol >>> 24) != 0 && e.scroll_width * density > iw + 0.5f) {
                    float maxS = Math.max(1f, (float)e.scroll_width * density - iw);
                    float avail = Math.max(0f, hTrackW - 2f * inset);
                    float tw = Math.max(Math.min(avail, 20f * density), avail * (iw / ((float)e.scroll_width * density)));
                    if (tw > avail) tw = avail;
                    float frac = Math.max(0f, Math.min(1f, ((float)e.scroll_offset_x * density) / maxS));
                    float tx = hx + inset + frac * Math.max(0f, avail - tw);
                    float th = Math.max(1f, thick - 2f * inset);
                    float rad = th * 0.5f;
                    p.setColor(thumbCol);
                    canvas.drawRoundRect(new RectF(tx, hy + inset, tx + tw, hy + inset + th), rad, rad, p);
                }
            }
            if (needV && needH && (trackCol >>> 24) != 0) {
                float cx = s.direction_rtl ? bl : (bl + iw - thick);
                float cy = bt + ih - thick;
                p.setColor(trackCol);
                canvas.drawRect(cx, cy, cx + thick, cy + thick, p);
            }
        } finally {
            canvas.restoreToCount(save);
        }
    }
    private void drawOutline(Canvas canvas,NativeDocument.Element e,float w,float h){
        if(e==null||!e.paint.finalVisible()||!e.paint.hasOutline())return;
        NativePaintStyle s=e.paint;
        float ow=(float)(s.outline_width*density);
        if(ow<=0f||(s.outline_color>>>24)==0)return;
        float off=(float)(s.outline_offset*density);
        float innerExpand=off,outerExpand=off+ow;
        float ox=-outerExpand,oy=-outerExpand,owBox=w+outerExpand*2f,ohBox=h+outerExpand*2f;
        if(owBox<=0f||ohBox<=0f)return;
        float ix=-innerExpand,iy=-innerExpand,iwBox=w+innerExpand*2f,ihBox=h+innerExpand*2f;
        Path outerPath=outlineRounded(e,new RectF(ox,oy,ox+owBox,oy+ohBox),outerExpand);
        Path innerPath=(iwBox>0f&&ihBox>0f)?outlineRounded(e,new RectF(ix,iy,ix+iwBox,iy+ihBox),innerExpand):null;
        Paint paint=new Paint(Paint.ANTI_ALIAS_FLAG);
        String style=s.outline_style;
        if("LP_OUTLINE_SOLID".equals(style)||"LP_OUTLINE_AUTO".equals(style)||("LP_OUTLINE_DOUBLE".equals(style)&&s.outline_width<3.0)){
            Path ring=new Path();ring.setFillType(Path.FillType.EVEN_ODD);
            ring.addPath(outerPath);if(innerPath!=null)ring.addPath(innerPath);
            paint.setStyle(Paint.Style.FILL);paint.setColor(s.outline_color);
            canvas.drawPath(ring,paint);
            return;
        }
        if("LP_OUTLINE_DOUBLE".equals(style)){
            float rw=ow/3f;
            paint.setStyle(Paint.Style.FILL);paint.setColor(s.outline_color);
            float moExp=outerExpand-rw,moW=w+moExp*2f,moH=h+moExp*2f;
            Path outerRing=new Path();outerRing.setFillType(Path.FillType.EVEN_ODD);
            outerRing.addPath(outerPath);
            if(moW>0f&&moH>0f)outerRing.addPath(outlineRounded(e,new RectF(-moExp,-moExp,w+moExp,h+moExp),moExp));
            canvas.drawPath(outerRing,paint);
            float miExp=innerExpand+rw,miW=w+miExp*2f,miH=h+miExp*2f;
            if(miW>0f&&miH>0f){
                Path innerRing=new Path();innerRing.setFillType(Path.FillType.EVEN_ODD);
                innerRing.addPath(outlineRounded(e,new RectF(-miExp,-miExp,w+miExp,h+miExp),miExp));
                if(innerPath!=null)innerRing.addPath(innerPath);
                canvas.drawPath(innerRing,paint);
            }
            return;
        }
        if("LP_OUTLINE_DASHED".equals(style)||"LP_OUTLINE_DOTTED".equals(style)){
            float midExpand=off+ow*0.5f,mw=w+midExpand*2f,mh=h+midExpand*2f;
            if(mw<=0f||mh<=0f)return;
            Path midPath=outlineRounded(e,new RectF(-midExpand,-midExpand,w+midExpand,h+midExpand),midExpand);
            paint.setStyle(Paint.Style.STROKE);paint.setColor(s.outline_color);paint.setStrokeWidth(ow);
            if("LP_OUTLINE_DOTTED".equals(style)){
                paint.setStrokeCap(Paint.Cap.ROUND);
                paint.setPathEffect(new DashPathEffect(new float[]{0.001f,Math.max(1f,ow*2f)},0f));
            }else{
                paint.setStrokeCap(Paint.Cap.BUTT);
                paint.setPathEffect(new DashPathEffect(new float[]{ow*3f,ow*2f},0f));
            }
            canvas.drawPath(midPath,paint);
            return;
        }
        boolean tlLight="LP_OUTLINE_RIDGE".equals(style)||"LP_OUTLINE_OUTSET".equals(style);
        int tlCol=outlineShadeColor(s.outline_color,tlLight),brCol=outlineShadeColor(s.outline_color,!tlLight);
        Path tlTri=new Path();tlTri.moveTo(ox,oy+ohBox);tlTri.lineTo(ox,oy);tlTri.lineTo(ox+owBox,oy);tlTri.close();
        Path brTri=new Path();brTri.moveTo(ox+owBox,oy);brTri.lineTo(ox+owBox,oy+ohBox);brTri.lineTo(ox,oy+ohBox);brTri.close();
        Path clipRing=new Path();clipRing.setFillType(Path.FillType.EVEN_ODD);
        clipRing.addPath(outerPath);if(innerPath!=null)clipRing.addPath(innerPath);
        int save=canvas.save();
        try{
            canvas.clipPath(clipRing);
            paint.setStyle(Paint.Style.FILL);
            paint.setColor(tlCol);canvas.drawPath(tlTri,paint);
            paint.setColor(brCol);canvas.drawPath(brTri,paint);
            if("LP_OUTLINE_GROOVE".equals(style)||"LP_OUTLINE_RIDGE".equals(style)){
                float midExpand=off+ow*0.5f,mw=w+midExpand*2f,mh=h+midExpand*2f;
                if(mw>0f&&mh>0f){
                    Path innerHalf=new Path();innerHalf.setFillType(Path.FillType.EVEN_ODD);
                    innerHalf.addPath(outlineRounded(e,new RectF(-midExpand,-midExpand,w+midExpand,h+midExpand),midExpand));
                    if(innerPath!=null)innerHalf.addPath(innerPath);
                    canvas.clipPath(innerHalf);
                    paint.setColor(brCol);canvas.drawPath(tlTri,paint);
                    paint.setColor(tlCol);canvas.drawPath(brTri,paint);
                }
            }
        }finally{canvas.restoreToCount(save);}
    }
    private void paintTextMaskRec(View v,Canvas maskCanvas){
        if(v==null||v.getVisibility()!=View.VISIBLE)return;
        if(v instanceof TextView){
            TextView tv=(TextView)v;
            Layout layout=tv.getLayout();
            if(layout!=null){
                int saved=tv.getCurrentTextColor();
                try{
                    tv.setTextColor(0xFFFFFFFF);
                    int s=maskCanvas.save();
                    maskCanvas.translate(tv.getTotalPaddingLeft()-tv.getScrollX(),tv.getTotalPaddingTop()-tv.getScrollY());
                    layout.draw(maskCanvas);
                    maskCanvas.restoreToCount(s);
                }finally{
                    tv.setTextColor(saved);
                }
            }
            return;
        }
        if(v instanceof ViewGroup){
            ViewGroup vg=(ViewGroup)v;
            int sx=vg.getScrollX(),sy=vg.getScrollY();
            for(int i=0;i<vg.getChildCount();i++){
                View c=vg.getChildAt(i);
                if(c.getVisibility()!=View.VISIBLE)continue;
                int s=maskCanvas.save();
                maskCanvas.translate(c.getLeft()-sx,c.getTop()-sy);
                Matrix cm=c.getMatrix();
                if(cm!=null&&!cm.isIdentity())maskCanvas.concat(cm);
                paintTextMaskRec(c,maskCanvas);
                maskCanvas.restoreToCount(s);
            }
        }
    }
    private void drawSelfWithBgClipText(View view,NativeDocument pin,NativeDocument.Element e,int w,int h,Canvas canvas,CanvasDraw superDraw,boolean hasBgClipText){
        if(hasBgClipText&&w>0&&h>0&&w<=4096&&h<=4096&&(long)w*(long)h<=16777216L){
            Bitmap maskBmp=Bitmap.createBitmap(w,h,Bitmap.Config.ARGB_8888);
            Bitmap bgBmp=Bitmap.createBitmap(w,h,Bitmap.Config.ARGB_8888);
            try{
                Canvas maskCanvas=new Canvas(maskBmp);
                paintTextMaskRec(view,maskCanvas);
                if(NativeRasterBitmap.renderBackground(pin,e.id,bgBmp,density,maskBmp)){
                    canvas.drawBitmap(bgBmp,0f,0f,null);
                }
            }finally{
                bgBmp.recycle();
                maskBmp.recycle();
            }
        }
        superDraw.draw(canvas);
    }
    private void compositeBlendedOntoCanvas(NativeDocument pin,NativeDocument.Element e,View view,Canvas canvas,Bitmap elemBmp,int padL,int padT,Matrix affineExtra){
        Bitmap bd=activeBackdropBitmap;
        if(bd==null||bd.isRecycled()||activeBackdropFromRoot==null){
            canvas.drawBitmap(elemBmp,-padL,-padT,null);
            return;
        }
        Matrix toBd=new Matrix(activeBackdropFromRoot);
        toBd.preConcat(matrixToRoot(view));
        if(affineExtra!=null)toBd.preConcat(affineExtra);
        float x0=-padL,y0=-padT,x1=elemBmp.getWidth()-padL,y1=elemBmp.getHeight()-padT;
        float[] pts={x0,y0,x1,y0,x1,y1,x0,y1};
        toBd.mapPoints(pts);
        float minX=Math.min(Math.min(pts[0],pts[2]),Math.min(pts[4],pts[6]));
        float minY=Math.min(Math.min(pts[1],pts[3]),Math.min(pts[5],pts[7]));
        float maxX=Math.max(Math.max(pts[0],pts[2]),Math.max(pts[4],pts[6]));
        float maxY=Math.max(Math.max(pts[1],pts[3]),Math.max(pts[5],pts[7]));
        int sw=bd.getWidth(),sh=bd.getHeight();
        int px0=Math.max(0,(int)Math.floor(minX));
        int py0=Math.max(0,(int)Math.floor(minY));
        int px1=Math.min(sw,(int)Math.ceil(maxX));
        int py1=Math.min(sh,(int)Math.ceil(maxY));
        int pw=px1-px0,ph=py1-py0;
        if(pw<=0||ph<=0||pw>4096||ph>4096||(long)pw*(long)ph>16777216L){
            canvas.drawBitmap(elemBmp,-padL,-padT,null);
            return;
        }
        Matrix inv=new Matrix();
        if(!toBd.invert(inv)){
            canvas.drawBitmap(elemBmp,-padL,-padT,null);
            return;
        }
        Bitmap patch=Bitmap.createBitmap(bd,px0,py0,pw,ph);
        Bitmap srcAligned=Bitmap.createBitmap(pw,ph,Bitmap.Config.ARGB_8888);
        try{
            Canvas sc=new Canvas(srcAligned);
            sc.translate(-px0,-py0);
            sc.concat(toBd);
            sc.drawBitmap(elemBmp,-padL,-padT,null);
            if(NativeRasterBitmap.blendComposite(pin,e.id,patch,srcAligned,1.0f)){
                Paint copyPaint=new Paint();
                copyPaint.setXfermode(new android.graphics.PorterDuffXfermode(android.graphics.PorterDuff.Mode.SRC));
                int save=canvas.save();
                try{
                    canvas.concat(inv);
                    canvas.drawBitmap(patch,px0,py0,copyPaint);
                }finally{canvas.restoreToCount(save);}
            }else{
                canvas.drawBitmap(elemBmp,-padL,-padT,null);
            }
        }finally{
            srcAligned.recycle();
            patch.recycle();
        }
    }
    private Path buildClipPath(NativeDocument pin,long nodeId,boolean[] outEmpty){
        outEmpty[0]=false;
        double[] cmds=pin.clipPathCommands(nodeId);
        if(cmds==null||cmds.length<2)return null;
        int count=(int)Math.round(cmds[1]);
        if(count<=0||cmds.length<2+count*7){
            outEmpty[0]=true;
            return null;
        }
        Path p=new Path();
        p.setFillType(cmds[0]>0.5?Path.FillType.EVEN_ODD:Path.FillType.WINDING);
        float d=density;
        for(int i=0;i<count;i++){
            int base=2+i*7;
            int kind=(int)Math.round(cmds[base]);
            if(kind==1){
                p.moveTo((float)(cmds[base+5]*d),(float)(cmds[base+6]*d));
            }else if(kind==2){
                p.lineTo((float)(cmds[base+5]*d),(float)(cmds[base+6]*d));
            }else if(kind==3){
                p.cubicTo((float)(cmds[base+1]*d),(float)(cmds[base+2]*d),
                          (float)(cmds[base+3]*d),(float)(cmds[base+4]*d),
                          (float)(cmds[base+5]*d),(float)(cmds[base+6]*d));
            }else if(kind==4){
                p.close();
            }
        }
        return p;
    }
    private void drawNode(View view,NodeView node,Canvas canvas,CanvasDraw superDraw){
        NativeDocument.Element e=node!=null?node.el:null;
        NativeDocument pin=node!=null?node.binding:null;
        double[] tf=node!=null?node.customTransform:null;
        int tfMode=(tf!=null&&tf.length>=24)?(int)Math.round(tf[16]):0;
        if(tfMode<0)return;
        boolean liveTarget=e!=null&&pin!=null&&node.live&&current(pin)&&view==node.paintTarget();
        boolean hasOutline=liveTarget&&e.paint.finalVisible()&&e.paint.hasOutline();
        int bgFlags=(liveTarget&&e.paint.finalVisible())?pin.bgFlags(e.id):0;
        boolean hasBgClipText=(bgFlags&2)!=0;
        boolean hasMixBlend=liveTarget&&e.paint.has_mix_blend_mode;
        boolean hasIsolation=liveTarget&&(e.paint.isolation_isolate||(e.paint.effectiveContainFlags()&(4L|16L))!=0L);
        boolean hasClipPath=liveTarget&&e.paint.has_clip_path;
        if(e==null||pin==null||!node.live||!current(pin)||(!e.paint.has_filter&&!e.paint.has_backdrop_filter&&!e.paint.has_mask&&!hasClipPath&&tfMode==0&&!hasOutline&&!hasBgClipText&&!hasMixBlend&&!hasIsolation)){
            superDraw.draw(canvas);
            return;
        }
        Path clipPath=null;
        if(hasClipPath){
            boolean[] empty=new boolean[1];
            clipPath=buildClipPath(pin,e.id,empty);
            if(empty[0])return;
        }
        int w=view.getWidth(),h=view.getHeight();
        if(w<=0||h<=0){superDraw.draw(canvas);return;}
        double padCss=hasOutline?e.paint.outlineOutsetCssPx():0.0;
        double tsOut=e.paint.textShadowOutsetCssPx();
        if(tsOut>padCss)padCss=tsOut;
        double negInd=-e.paint.resolveTextIndentCssPx(Math.max(0.0,e.width-e.pad_left-e.pad_right));
        if(negInd>padCss)padCss=negInd;
        int outlinePad=padCss>0.0?(int)Math.ceil(padCss*density):0;
        if(tfMode==2){
            int padL=2+outlinePad,padT=2+outlinePad,padR=2+outlinePad,padB=2+outlinePad;
            if(e.paint.has_filter){
                int[] outset=pin.filterOutset(e.id,false,density);
                padL+=outset[0];padT+=outset[1];padR+=outset[2];padB+=outset[3];
            }
            long fw=(long)w+padL+padR,fh=(long)h+padT+padB;
            if(fw>0&&fh>0&&fw<=4096&&fh<=4096&&fw*fh<=16777216L){
                Bitmap off=Bitmap.createBitmap((int)fw,(int)fh,Bitmap.Config.ARGB_8888);
                try{
                    Canvas offCanvas=new Canvas(off);
                    offCanvas.translate(padL,padT);
                    int cpSave=-1;
                    if(clipPath!=null){cpSave=offCanvas.save();offCanvas.clipPath(clipPath);}
                    try{
                        drawSelfWithBgClipText(view,pin,e,w,h,offCanvas,superDraw,hasBgClipText);
                        if(hasOutline)drawOutline(offCanvas,e,w,h);
                    }finally{
                        if(cpSave>=0)offCanvas.restoreToCount(cpSave);
                    }
                    if(e.paint.has_filter)NativeRasterBitmap.applyFilter(pin,e.id,false,off,density,false);
                    if(e.paint.has_mask)NativeRasterBitmap.applyMask(pin,e.id,off,(double)padL/density,(double)padT/density,density);
                    double[] mPhys=new double[16];
                    for(int col=0;col<4;col++){
                        mPhys[col*4+0]=tf[col*4+0]*density;
                        mPhys[col*4+1]=tf[col*4+1]*density;
                        mPhys[col*4+2]=tf[col*4+2];
                        mPhys[col*4+3]=tf[col*4+3];
                    }
                    int clipW=Math.max(w,root!=null?root.getWidth():w);
                    int clipH=Math.max(h,root!=null?root.getHeight():h);
                    int[] bounds=new int[4];
                    Bitmap warped=NativeRasterBitmap.warpTransform(pin,off,-(double)padL/density,-(double)padT/density,density,
                                                                   mPhys,-clipW,-clipH,clipW*2,clipH*2,bounds);
                    if(warped!=null){
                        try{
                            if(hasMixBlend)compositeBlendedOntoCanvas(pin,e,view,canvas,warped,-bounds[0],-bounds[1],null);
                            else canvas.drawBitmap(warped,bounds[0],bounds[1],null);
                        }finally{warped.recycle();}
                    }
                }finally{off.recycle();}
            }
            return;
        }
        int affineSave=-1;
        Matrix affineMat=null;
        if(tfMode==1){
            affineSave=canvas.save();
            affineMat=new Matrix();
            affineMat.setValues(new float[]{
                (float)tf[18],(float)tf[20],(float)(tf[22]*density),
                (float)tf[19],(float)tf[21],(float)(tf[23]*density),
                0f,0f,1f
            });
            canvas.concat(affineMat);
        }
        Bitmap bdPatch=null;
        int bdX0=0,bdY0=0;
        Matrix toRoot=null;
        if(e.paint.has_backdrop_filter&&e.paint.finalVisible()&&backdropSceneBitmap!=null&&!backdropSceneBitmap.isRecycled()){
            toRoot=matrixToRoot(view);
            float[] pts={0f,0f,w,0f,w,h,0f,h};
            toRoot.mapPoints(pts);
            float minX=Math.min(Math.min(pts[0],pts[2]),Math.min(pts[4],pts[6]));
            float minY=Math.min(Math.min(pts[1],pts[3]),Math.min(pts[5],pts[7]));
            float maxX=Math.max(Math.max(pts[0],pts[2]),Math.max(pts[4],pts[6]));
            float maxY=Math.max(Math.max(pts[1],pts[3]),Math.max(pts[5],pts[7]));
            int[] outset=pin.filterOutset(e.id,true,density);
            int sw=backdropSceneBitmap.getWidth(),sh=backdropSceneBitmap.getHeight();
            int px0=Math.max(0,(int)Math.floor(minX)-outset[0]);
            int py0=Math.max(0,(int)Math.floor(minY)-outset[1]);
            int px1=Math.min(sw,(int)Math.ceil(maxX)+outset[2]);
            int py1=Math.min(sh,(int)Math.ceil(maxY)+outset[3]);
            int pw=px1-px0,ph=py1-py0;
            if(pw>0&&ph>0&&pw<=4096&&ph<=4096&&(long)pw*(long)ph<=16777216L){
                Bitmap sub=Bitmap.createBitmap(backdropSceneBitmap,px0,py0,pw,ph);
                if(NativeRasterBitmap.applyFilter(pin,e.id,true,sub,density,true)){
                    bdPatch=sub;bdX0=px0;bdY0=py0;
                }else{
                    sub.recycle();
                }
            }
        }
        try{
            if(e.paint.has_filter||e.paint.has_mask||hasMixBlend||hasIsolation){
                int[] outset=e.paint.has_filter?pin.filterOutset(e.id,false,density):new int[]{0,0,0,0};
                int padL=outset[0]+2+outlinePad,padT=outset[1]+2+outlinePad,padR=outset[2]+2+outlinePad,padB=outset[3]+2+outlinePad;
                long fw=(long)w+padL+padR,fh=(long)h+padT+padB;
                if(fw>0&&fh>0&&fw<=4096&&fh<=4096&&fw*fh<=16777216L){
                    Bitmap off=Bitmap.createBitmap((int)fw,(int)fh,Bitmap.Config.ARGB_8888);
                    Bitmap prevBd=activeBackdropBitmap;
                    Matrix prevBdMat=activeBackdropFromRoot;
                    try{
                        Canvas offCanvas=new Canvas(off);
                        offCanvas.translate(padL,padT);
                        int cpSave=-1;
                        if(clipPath!=null){cpSave=offCanvas.save();offCanvas.clipPath(clipPath);}
                        try{
                            if(bdPatch!=null&&toRoot!=null)drawBackdropPatch(offCanvas,e,w,h,bdPatch,bdX0,bdY0,toRoot);
                            Matrix vToRoot=matrixToRoot(view);
                            if(affineMat!=null)vToRoot.preConcat(affineMat);
                            Matrix rootToOff=new Matrix();
                            if(vToRoot.invert(rootToOff)){
                                rootToOff.postTranslate(padL,padT);
                                activeBackdropBitmap=off;
                                activeBackdropFromRoot=rootToOff;
                            }
                            drawSelfWithBgClipText(view,pin,e,w,h,offCanvas,superDraw,hasBgClipText);
                            if(hasOutline)drawOutline(offCanvas,e,w,h);
                        }finally{
                            if(cpSave>=0)offCanvas.restoreToCount(cpSave);
                        }
                    }finally{
                        activeBackdropBitmap=prevBd;
                        activeBackdropFromRoot=prevBdMat;
                    }
                    try{
                        boolean ok=true;
                        if(e.paint.has_filter)ok=NativeRasterBitmap.applyFilter(pin,e.id,false,off,density,false);
                        if(ok&&e.paint.has_mask)ok=NativeRasterBitmap.applyMask(pin,e.id,off,(double)padL/density,(double)padT/density,density);
                        if(ok){
                            if(hasMixBlend)compositeBlendedOntoCanvas(pin,e,view,canvas,off,padL,padT,affineMat);
                            else canvas.drawBitmap(off,-padL,-padT,null);
                            return;
                        }
                    }finally{off.recycle();}
                }
            }
            int cpSave=-1;
            if(clipPath!=null){cpSave=canvas.save();canvas.clipPath(clipPath);}
            try{
                if(bdPatch!=null&&toRoot!=null)drawBackdropPatch(canvas,e,w,h,bdPatch,bdX0,bdY0,toRoot);
                drawSelfWithBgClipText(view,pin,e,w,h,canvas,superDraw,hasBgClipText);
                if(hasOutline)drawOutline(canvas,e,w,h);
            }finally{
                if(cpSave>=0)canvas.restoreToCount(cpSave);
            }
        }finally{
            if(bdPatch!=null)bdPatch.recycle();
            if(affineSave>=0)canvas.restoreToCount(affineSave);
        }
    }
    private void drawBackdropPatch(Canvas canvas,NativeDocument.Element e,int w,int h,Bitmap patch,int px0,int py0,Matrix toRoot){
        Matrix inv=new Matrix();
        if(!toRoot.invert(inv))return;
        int save=canvas.save();
        try{
            canvas.clipPath(roundedBorderBox(e,w,h));
            canvas.concat(inv);
            canvas.drawBitmap(patch,px0,py0,null);
        }finally{canvas.restoreToCount(save);}
    }
    private void drawTextDecorationStroke(Canvas canvas,float x0,float yTop,float width,float thick,String style,int color,float doubleDir){
        if(width<=0.5f||thick<=0f||(color>>>24)==0)return;
        Paint p=new Paint(Paint.ANTI_ALIAS_FLAG);
        p.setColor(color);
        if("LP_TDS_DOUBLE".equals(style)){
            float gap=Math.max(density,thick*0.33f);
            p.setStyle(Paint.Style.FILL);
            canvas.drawRect(x0,yTop,x0+width,yTop+thick,p);
            float y2=yTop+doubleDir*(thick+gap);
            canvas.drawRect(x0,y2,x0+width,y2+thick,p);
        }else if("LP_TDS_DOTTED".equals(style)||"LP_TDS_DASHED".equals(style)){
            boolean dotted="LP_TDS_DOTTED".equals(style);
            float dash=dotted?thick:2f*thick;
            float gap=thick;
            float ym=yTop+thick*0.5f;
            p.setStyle(Paint.Style.STROKE);
            p.setStrokeWidth(thick);
            p.setStrokeCap(Paint.Cap.BUTT);
            p.setPathEffect(new DashPathEffect(new float[]{dash,gap},0f));
            canvas.drawLine(x0,ym,x0+width,ym,p);
        }else if("LP_TDS_WAVY".equals(style)){
            float amp=Math.max(1.5f*density,thick);
            float halfP=Math.max(3f*density,thick*2.25f);
            float ym=yTop+thick*0.5f;
            int save=canvas.save();
            try{
                canvas.clipRect(x0,yTop-amp-thick,x0+width,yTop+thick+amp+thick);
                Path path=new Path();
                path.moveTo(x0,ym);
                float x=x0;
                float dir=1f;
                while(x<x0+width+halfP){
                    float nx=x+halfP;
                    float cy=ym+dir*amp*1.35f;
                    path.cubicTo(x+halfP*0.33f,cy,x+halfP*0.67f,cy,nx,ym);
                    x=nx;
                    dir=-dir;
                }
                p.setStyle(Paint.Style.STROKE);
                p.setStrokeWidth(thick);
                p.setStrokeCap(Paint.Cap.ROUND);
                p.setStrokeJoin(Paint.Join.ROUND);
                canvas.drawPath(path,p);
            }finally{canvas.restoreToCount(save);}
        }else{
            p.setStyle(Paint.Style.FILL);
            canvas.drawRect(x0,yTop,x0+width,yTop+thick,p);
        }
    }
    private static boolean isLayoutLineLast(Layout layout,int lineIdx){
        int n=layout.getLineCount();
        if(lineIdx>=n-1)return true;
        CharSequence t=layout.getText();
        int end=layout.getLineEnd(lineIdx);
        return t!=null&&end>0&&end<=t.length()&&t.charAt(end-1)=='\n';
    }
    private static float lineAlignDx(Layout layout,int lineIdx,NativePaintStyle s,float availW){
        if(s==null||!s.hasCustomTextAlignLast()||!isLayoutLineLast(layout,lineIdx))return 0f;
        String eff=s.effectiveLastLineAlign();
        if("LP_TA_JUSTIFY".equals(eff))return 0f;
        float x0=layout.getLineLeft(lineIdx);
        float x1=layout.getLineRight(lineIdx);
        float lw=Math.max(0f,x1-x0);
        if(availW<=lw+0.5f)return 0f;
        float target;
        if("LP_TA_CENTER".equals(eff))target=(availW-lw)*0.5f;
        else if("LP_TA_RIGHT".equals(eff))target=availW-lw;
        else target=0f;
        return target-x0;
    }
    private static void bandIntersectSeg(float x0,float y0,float x1,float y1,float yMin,float yMax,float[] minMax){
        float loY=Math.min(y0,y1),hiY=Math.max(y0,y1);
        if(hiY<yMin||loY>yMax)return;
        float dy=y1-y0;
        if(Math.abs(dy)<1e-5f){
            if(x0<minMax[0])minMax[0]=x0;
            if(x1<minMax[0])minMax[0]=x1;
            if(x0>minMax[1])minMax[1]=x0;
            if(x1>minMax[1])minMax[1]=x1;
            return;
        }
        float t0=(yMin-y0)/dy,t1=(yMax-y0)/dy;
        if(t0>t1){float tmp=t0;t0=t1;t1=tmp;}
        if(t0<0f)t0=0f;
        if(t1>1f)t1=1f;
        if(t1<t0)return;
        float xa=x0+(x1-x0)*t0,xb=x0+(x1-x0)*t1;
        if(xa<minMax[0])minMax[0]=xa;
        if(xb<minMax[0])minMax[0]=xb;
        if(xa>minMax[1])minMax[1]=xa;
        if(xb>minMax[1])minMax[1]=xb;
    }
    private static int collectAndroidSkipInk(TextPaint tp,CharSequence text,int start,int end,float drawX,float baseY,float strokeY,float thick,float[] skipA,float[] skipB){
        if(text==null||end<=start||tp==null)return 0;
        float yMin=strokeY-0.5f,yMax=strokeY+thick+0.5f;
        float gap=Math.max(1f,thick*0.65f);
        String lineStr=text.subSequence(start,end).toString();
        if(lineStr.isEmpty())return 0;
        Path gp=new Path();
        tp.getTextPath(lineStr,0,lineStr.length(),drawX,baseY,gp);
        if(gp.isEmpty())return 0;
        int cnt=0;
        float[] minMax=new float[2];
        if(Build.VERSION.SDK_INT>=26){
            android.graphics.PathMeasure pm=new android.graphics.PathMeasure(gp,false);
            Path contour=new Path();
            do{
                float len=pm.getLength();
                if(len<=0.1f)continue;
                contour.rewind();
                pm.getSegment(0f,len,contour,true);
                float[] pts=contour.approximate(0.5f);
                minMax[0]=Float.MAX_VALUE;minMax[1]=-Float.MAX_VALUE;
                for(int k=3;k<pts.length;k+=3){
                    bandIntersectSeg(pts[k-2],pts[k-1],pts[k+1],pts[k+2],yMin,yMax,minMax);
                }
                if(minMax[0]<=minMax[1]&&cnt<skipA.length){
                    skipA[cnt]=minMax[0]-gap;
                    skipB[cnt]=minMax[1]+gap;
                    cnt++;
                }
            }while(pm.nextContour()&&cnt<skipA.length);
        }else{
            android.graphics.PathMeasure pm=new android.graphics.PathMeasure(gp,false);
            float[] pos=new float[2];
            do{
                float len=pm.getLength();
                if(len<=0.1f)continue;
                minMax[0]=Float.MAX_VALUE;minMax[1]=-Float.MAX_VALUE;
                float step=Math.max(1f,len/Math.min(64f,Math.max(4f,len)));
                boolean hasPrev=false;
                float px=0f,py=0f;
                for(float d=0f;d<=len+0.01f;d+=step){
                    float dd=Math.min(d,len);
                    if(pm.getPosTan(dd,pos,null)){
                        if(hasPrev)bandIntersectSeg(px,py,pos[0],pos[1],yMin,yMax,minMax);
                        px=pos[0];py=pos[1];hasPrev=true;
                    }
                }
                if(minMax[0]<=minMax[1]&&cnt<skipA.length){
                    skipA[cnt]=minMax[0]-gap;
                    skipB[cnt]=minMax[1]+gap;
                    cnt++;
                }
            }while(pm.nextContour()&&cnt<skipA.length);
        }
        return cnt;
    }
    private void drawDecorationStrokeSkipInk(Canvas canvas,float lx0,float lx1,float yTop,float thick,String style,int col,float doubleDir,float[] skipA,float[] skipB,int nSkips){
        if(lx1<=lx0+0.25f)return;
        if(nSkips<=0){
            drawTextDecorationStroke(canvas,lx0,yTop,lx1-lx0,thick,style,col,doubleDir);
            return;
        }
        float[] sa=new float[nSkips],sb=new float[nSkips];
        int m=0;
        for(int i=0;i<nSkips;i++){
            float a=Math.max(lx0,skipA[i]),b=Math.min(lx1,skipB[i]);
            if(b<=a)continue;
            int p=m;
            while(p>0&&sa[p-1]>a){sa[p]=sa[p-1];sb[p]=sb[p-1];p--;}
            sa[p]=a;sb[p]=b;m++;
        }
        float cur=lx0;
        for(int i=0;i<m;i++){
            if(sa[i]>cur+0.5f)drawTextDecorationStroke(canvas,cur,yTop,sa[i]-cur,thick,style,col,doubleDir);
            if(sb[i]>cur)cur=sb[i];
        }
        if(lx1>cur+0.5f)drawTextDecorationStroke(canvas,cur,yTop,lx1-cur,thick,style,col,doubleDir);
    }
    private void drawTextDecorations(Canvas canvas,Layout layout,TextPaint tp,NativePaintStyle s,float tx,float ty,float availW,float ascent,float descent,boolean hasPosIndent,float negShiftPx,boolean overGlyphs,boolean ulLocalOver){
        long dec=s.decorations_in_effect;
        int col=s.decorations_color_in_effect;
        if((dec&7L)==0||(col>>>24)==0)return;
        boolean wantUl=!overGlyphs&&(dec&1L)!=0;
        boolean wantOl=!overGlyphs&&(dec&4L)!=0;
        boolean wantLt=overGlyphs&&(dec&2L)!=0;
        if(!wantUl&&!wantOl&&!wantLt)return;
        double fontCss=Math.max(1.0,s.typography.font_css_px);
        float thick=(float)(s.textDecorationThicknessCssPx(fontCss)*density);
        String style=s.decorations_style_in_effect;
        boolean doSkip=!"LP_TDSI_NONE".equals(s.text_decoration_skip_ink);
        float[] skipA=doSkip?new float[64]:null;
        float[] skipB=doSkip?new float[64]:null;
        int lines=layout.getLineCount();
        CharSequence lText=layout.getText();
        for(int i=0;i<lines;i++){
            float x0=layout.getLineLeft(i);
            float x1=layout.getLineRight(i);
            if(i==0&&hasPosIndent&&layout.getLineStart(0)==0&&layout.getLineEnd(0)>1){
                float after=layout.getPrimaryHorizontal(1);
                if(after>x0&&after<x1)x0=after;
            }
            if(i==0&&negShiftPx<-0.25f){x0+=negShiftPx;x1+=negShiftPx;}
            float dx=lineAlignDx(layout,i,s,availW);
            x0+=dx;x1+=dx;
            float spanW=x1-x0;
            if(spanW<=0.5f)continue;
            float baseY=ty+layout.getLineBaseline(i);
            int ls=layout.getLineStart(i),le=layout.getLineEnd(i);
            if(le>ls&&lText!=null&&lText.charAt(le-1)=='\n')le--;
            if(wantUl){
                float ulY;
                float ddir;
                if(ulLocalOver){
                    float uOff=s.text_underline_offset_auto?0f:(float)(s.textUnderlineOffsetCssPx(fontCss)*density);
                    ulY=(baseY-ascent)-thick-uOff;
                    ddir=-1f;
                }else{
                    ulY=baseY+(float)s.textUnderlineYOffsetPx(descent,fontCss,density);
                    ddir=1f;
                }
                if(doSkip){
                    int ns=collectAndroidSkipInk(tp,lText,ls,le,tx+x0,baseY,ulY,thick,skipA,skipB);
                    drawDecorationStrokeSkipInk(canvas,tx+x0,tx+x1,ulY,thick,style,col,ddir,skipA,skipB,ns);
                }else{
                    drawTextDecorationStroke(canvas,tx+x0,ulY,spanW,thick,style,col,ddir);
                }
            }
            if(wantOl){
                float ovY=(baseY-ascent)-thick;
                if(doSkip){
                    int ns=collectAndroidSkipInk(tp,lText,ls,le,tx+x0,baseY,ovY,thick,skipA,skipB);
                    drawDecorationStrokeSkipInk(canvas,tx+x0,tx+x1,ovY,thick,style,col,-1f,skipA,skipB,ns);
                }else{
                    drawTextDecorationStroke(canvas,tx+x0,ovY,spanW,thick,style,col,-1f);
                }
            }
            if(wantLt)drawTextDecorationStroke(canvas,tx+x0,baseY-0.35f*ascent-thick*0.5f,spanW,thick,style,col,1f);
        }
    }
    private void drawTextEmphasis(Canvas canvas,Layout layout,TextPaint tp,NativePaintStyle s,float tx,float ty,float availW,float ascent,float descent,int glyphCol,boolean negShiftFirst,float negShiftPx,boolean isVertical,Boolean emLocalUnderOverride){
        if(s==null||!s.hasTextEmphasis())return;
        int emCol=s.resolveTextEmphasisColor(glyphCol);
        if((emCol>>>24)==0)return;
        String mark=s.textEmphasisMark(isVertical);
        if(mark.isEmpty())return;
        Paint emPaint=new Paint(tp);
        emPaint.setMaskFilter(null);
        emPaint.setColor(emCol);
        emPaint.setTextSize(Math.max(1f,tp.getTextSize()*0.5f));
        float emW=emPaint.measureText(mark);
        if(emW<=0.1f)return;
        Paint.FontMetrics emFm=emPaint.getFontMetrics();
        float emAsc=Math.max(1f,-emFm.ascent);
        boolean localUnder=emLocalUnderOverride!=null?emLocalUnderOverride:((s.text_emphasis_position&1L)!=0L);
        CharSequence text=layout.getText();
        if(text==null)return;
        int len=text.length();
        int nLines=layout.getLineCount();
        for(int i=0;i<nLines;i++){
            int ls=layout.getLineStart(i),le=Math.min(len,layout.getLineEnd(i));
            float dx=lineAlignDx(layout,i,s,availW)+(i==0&&negShiftFirst?negShiftPx:0f);
            float baseY=ty+layout.getLineBaseline(i);
            float lineTopY=baseY-ascent;
            float lineBotY=baseY+descent;
            float markBaseY=localUnder?(lineBotY+emAsc):lineTopY;
            int idx=ls;
            while(idx<le){
                int cp=Character.codePointAt(text,idx);
                int cc=Character.charCount(cp);
                if(NativePaintStyle.shouldMarkEmphasisCp(cp)){
                    float gx0=layout.getPrimaryHorizontal(idx);
                    float gx1=(idx+cc<le)?layout.getPrimaryHorizontal(idx+cc):layout.getLineRight(i);
                    float cx=tx+dx+0.5f*(gx0+gx1);
                    canvas.drawText(mark,cx-emW*0.5f,markBaseY,emPaint);
                }
                idx+=cc;
            }
        }
    }
    private static void drawJustifiedLine(Canvas canvas,Layout layout,int lineIdx,TextPaint tp,float availW){
        CharSequence cs=layout.getText();
        if(cs==null)return;
        int ls=layout.getLineStart(lineIdx),le=layout.getLineEnd(lineIdx);
        while(le>ls&&(cs.charAt(le-1)==' '||cs.charAt(le-1)=='\n'||cs.charAt(le-1)=='\r'))le--;
        while(ls<le&&cs.charAt(ls)==' ')ls++;
        if(le<=ls)return;
        String lineStr=cs.subSequence(ls,le).toString();
        String[] words=lineStr.split(" +");
        if(words.length<=1){
            int s0=canvas.save();
            canvas.clipRect(-1e6f,layout.getLineTop(lineIdx),1e6f,layout.getLineBottom(lineIdx));
            layout.draw(canvas);
            canvas.restoreToCount(s0);
            return;
        }
        float totalWordsW=0f;
        float[] ww=new float[words.length];
        for(int k=0;k<words.length;k++){ww[k]=tp.measureText(words[k]);totalWordsW+=ww[k];}
        float gap=(availW-totalWordsW)/(words.length-1);
        if(gap<0f)gap=tp.measureText(" ");
        float x=0f;
        float baseY=layout.getLineBaseline(lineIdx);
        for(int k=0;k<words.length;k++){
            canvas.drawText(words[k],x,baseY,tp);
            x+=ww[k]+gap;
        }
    }
    private void drawTextLayout(Canvas canvas,Layout layout,TextPaint tp,NativePaintStyle s,float tx,float ty,float availW,float negShiftPx){
        int save=canvas.save();
        try{
            canvas.translate(tx,ty);
            boolean hasTal=s!=null&&s.hasCustomTextAlignLast();
            if((negShiftPx<-0.25f||hasTal)&&layout.getLineCount()>0){
                int n=layout.getLineCount();
                String lastEff=hasTal?s.effectiveLastLineAlign():null;
                for(int i=0;i<n;i++){
                    int top=layout.getLineTop(i),bot=layout.getLineBottom(i);
                    float dx=(i==0&&negShiftPx<-0.25f?negShiftPx:0f)+lineAlignDx(layout,i,s,availW);
                    if(hasTal&&isLayoutLineLast(layout,i)&&"LP_TA_JUSTIFY".equals(lastEff)){
                        drawJustifiedLine(canvas,layout,i,tp,availW);
                    }else{
                        int sl=canvas.save();
                        canvas.clipRect(-1e6f,top,1e6f,bot);
                        if(Math.abs(dx)>0.01f)canvas.translate(dx,0f);
                        layout.draw(canvas);
                        canvas.restoreToCount(sl);
                    }
                }
            }else{
                layout.draw(canvas);
            }
        }finally{canvas.restoreToCount(save);}
    }
    private static int utf8ByteToUtf16(String text,int byteOff){
        if(text==null||byteOff<=0)return 0;
        int b=0,i=0,n=text.length();
        while(i<n&&b<byteOff){
            int cp=text.codePointAt(i);
            int cb=cp<=0x7F?1:(cp<=0x7FF?2:(cp<=0xFFFF?3:4));
            if(b+cb>byteOff)break;
            b+=cb;
            i+=Character.charCount(cp);
        }
        return i;
    }
    private void drawVerticalTextContent(TextView tv,NativeDocument.Element e,NativePaintStyle s,Canvas canvas){
        String txt=e.display_text!=null?e.display_text:"";
        if(txt.isEmpty())return;
        float x0=tv.getCompoundPaddingLeft()-tv.getScrollX();
        float y0=tv.getExtendedPaddingTop()-tv.getScrollY();
        float availW=Math.max(0f,tv.getWidth()-tv.getCompoundPaddingLeft()-tv.getCompoundPaddingRight());
        float availH=Math.max(0f,tv.getHeight()-tv.getExtendedPaddingTop()-tv.getExtendedPaddingBottom());
        if(availW<=0.5f||availH<=0.5f)return;
        TextPaint tp=tv.getPaint();
        int savedColor=tp.getColor();
        int baseFg=s.finalColor("color");
        tp.setColor(baseFg);
        Paint.FontMetrics fm=tp.getFontMetrics();
        float ascent=-fm.ascent;
        float descent=fm.descent;
        float lhPx=(float)(e.paint_facts.typography.line_height_css_px*density);
        if(!Float.isFinite(lhPx)||lhPx<1f)lhPx=Math.max(1f,ascent+descent);
        boolean isVrl="LP_WM_VERTICAL_RL".equals(s.writing_mode);
        boolean isVlr="LP_WM_VERTICAL_LR".equals(s.writing_mode);
        boolean isSrl="LP_WM_SIDEWAYS_RL".equals(s.writing_mode);
        boolean isSlr="LP_WM_SIDEWAYS_LR".equals(s.writing_mode);
        boolean upright="LP_TEXT_ORIENT_UPRIGHT".equals(s.text_orientation)&&(isVrl||isVlr);
        boolean emRight=(s.text_emphasis_position&2L)==0L;
        try{
            if("LP_TCU_ALL".equals(s.text_combine_upright)){
                float natW=tp.measureText(txt);
                float targetW=Math.max((float)(s.font_size*density*1.1f),1f);
                float sx=(natW>targetW&&natW>0.5f)?(targetW/natW):1f;
                float drawW=natW*sx;
                float dx=(availW-drawW)*0.5f;
                float dy=(availH-(ascent+descent))*0.5f;
                canvas.save();
                canvas.translate(x0+dx,y0+dy);
                if(sx<0.999f)canvas.scale(sx,1f);
                canvas.drawText(txt,0f,ascent,tp);
                canvas.restore();
                return;
            }
            if(upright){
                Paint emPaint=null;
                String emMark="";
                float emW=0f,emAsc=0f,emDsc=0f;
                if(s.hasTextEmphasis()){
                    int emCol=s.resolveTextEmphasisColor(baseFg);
                    emMark=s.textEmphasisMark(true);
                    if((emCol>>>24)!=0&&!emMark.isEmpty()){
                        emPaint=new Paint(tp);
                        emPaint.setColor(emCol);
                        emPaint.setTextSize(Math.max(1f,tp.getTextSize()*0.5f));
                        emW=emPaint.measureText(emMark);
                        Paint.FontMetrics efm=emPaint.getFontMetrics();
                        emAsc=-efm.ascent;emDsc=efm.descent;
                    }
                }
                float step=Math.max(1f,(float)Math.round(ascent+descent)+(float)(s.letter_spacing*density));
                boolean wraps=!"LP_WS_NOWRAP".equals(s.white_space)&&!"LP_WS_PRE".equals(s.white_space);
                boolean preserveWs="LP_WS_PRE".equals(s.white_space)||"LP_WS_PRE_WRAP".equals(s.white_space)||"LP_WSC_BREAK_SPACES".equals(s.white_space_collapse);
                boolean preserveNl=preserveWs||"LP_WS_PRE_LINE".equals(s.white_space);
                boolean blockRL=isVrl;
                int colIdx=0;
                float curY=0f;
                boolean prevSpace=!preserveWs;
                int len=txt.length();
                int i=0;
                while(i<len){
                    int cp=txt.codePointAt(i);
                    int cc=Character.charCount(cp);
                    if(cp=='\r'){i+=cc;continue;}
                    if(cp=='\n'&&preserveNl){curY=0f;colIdx++;prevSpace=!preserveWs;i+=cc;continue;}
                    boolean isWs=(cp==' '||cp=='\t'||cp=='\n'||cp=='\f');
                    if(isWs&&!preserveWs){
                        if(prevSpace){i+=cc;continue;}
                        int q=i+cc;
                        while(q<len){
                            char qc=txt.charAt(q);
                            if(qc==' '||qc=='\t'||qc=='\n'||qc=='\r'||qc=='\f')q++;else break;
                        }
                        if(q>=len)break;
                        prevSpace=true;
                        i+=cc;
                    }else{
                        prevSpace=false;
                        i+=cc;
                    }
                    if(wraps&&curY>0f&&curY+step>availH+0.01f){curY=0f;colIdx++;}
                    if(s.line_clamp>0&&colIdx>=s.line_clamp)break;
                    if(!isWs){
                        String gs=new String(Character.toChars(cp));
                        float gw=tp.measureText(gs);
                        float colX=blockRL?(x0+availW-(colIdx+1)*lhPx):(x0+colIdx*lhPx);
                        float gx=colX+(lhPx-gw)*0.5f;
                        float halfLead=0.5f*(step-(ascent+descent));
                        canvas.drawText(gs,gx,y0+curY+halfLead+ascent,tp);
                        if(emPaint!=null&&emW>0.1f&&NativePaintStyle.shouldMarkEmphasisCp(cp)){
                            float mx=emRight?(colX+lhPx+density):(colX-emW-density);
                            float my=y0+curY+halfLead+(ascent+descent-(emAsc+emDsc))*0.5f+emAsc;
                            canvas.drawText(emMark,mx,my,emPaint);
                        }
                    }
                    curY+=step;
                }
                return;
            }
            String normTa=s.resolvedTextAlign();
            Layout.Alignment align=Layout.Alignment.ALIGN_NORMAL;
            if("LP_TA_CENTER".equals(normTa))align=Layout.Alignment.ALIGN_CENTER;
            else if("LP_TA_RIGHT".equals(normTa))align=Layout.Alignment.ALIGN_OPPOSITE;
            int wrapPx=Math.max(1,(int)Math.ceil(availH));
            StaticLayout.Builder b=StaticLayout.Builder.obtain(txt,0,txt.length(),tp,wrapPx)
                .setAlignment(align).setIncludePad(false);
            if(s.line_clamp>0)b.setMaxLines((int)s.line_clamp);
            StaticLayout sl=b.build();
            float halfLead=Math.max(0f,(float)(e.paint_facts.typography.half_leading_css_px*density));
            boolean wantRight=(s.text_underline_position&8L)!=0L;
            boolean wantLeft=(s.text_underline_position&4L)!=0L;
            boolean autoRight=!wantRight&&!wantLeft&&(isVrl||isVlr);
            boolean ulLocalOver=isSlr?wantLeft:(wantRight||autoRight);
            boolean emLocalUnder=isSlr?emRight:!emRight;
            boolean hasDec=(s.decorations_in_effect&7L)!=0L;
            boolean hasEm=s.hasTextEmphasis();
            if(isVrl||isSrl){
                canvas.save();
                canvas.translate(x0+availW,y0);
                canvas.rotate(90f);
                if(hasDec)drawTextDecorations(canvas,sl,tp,s,0f,halfLead,availH,ascent,descent,false,0f,false,ulLocalOver);
                drawTextLayout(canvas,sl,tp,s,0f,halfLead,availH,0f);
                if(hasEm)drawTextEmphasis(canvas,sl,tp,s,0f,halfLead,availH,ascent,descent,baseFg,false,0f,true,emLocalUnder);
                if(hasDec)drawTextDecorations(canvas,sl,tp,s,0f,halfLead,availH,ascent,descent,false,0f,true,ulLocalOver);
                canvas.restore();
            }else if(isSlr){
                canvas.save();
                canvas.translate(x0,y0+availH);
                canvas.rotate(-90f);
                if(hasDec)drawTextDecorations(canvas,sl,tp,s,0f,halfLead,availH,ascent,descent,false,0f,false,ulLocalOver);
                drawTextLayout(canvas,sl,tp,s,0f,halfLead,availH,0f);
                if(hasEm)drawTextEmphasis(canvas,sl,tp,s,0f,halfLead,availH,ascent,descent,baseFg,false,0f,true,emLocalUnder);
                if(hasDec)drawTextDecorations(canvas,sl,tp,s,0f,halfLead,availH,ascent,descent,false,0f,true,ulLocalOver);
                canvas.restore();
            }else{
                int nlines=Math.max(1,sl.getLineCount());
                if(nlines==1){
                    canvas.save();
                    canvas.translate(x0+lhPx,y0);
                    canvas.rotate(90f);
                    if(hasDec)drawTextDecorations(canvas,sl,tp,s,0f,halfLead,availH,ascent,descent,false,0f,false,ulLocalOver);
                    drawTextLayout(canvas,sl,tp,s,0f,halfLead,availH,0f);
                    if(hasEm)drawTextEmphasis(canvas,sl,tp,s,0f,halfLead,availH,ascent,descent,baseFg,false,0f,true,emLocalUnder);
                    if(hasDec)drawTextDecorations(canvas,sl,tp,s,0f,halfLead,availH,ascent,descent,false,0f,true,ulLocalOver);
                    canvas.restore();
                }else{
                    for(int li=0;li<nlines;li++){
                        float ly0=li*lhPx;
                        float ly1=ly0+lhPx;
                        canvas.save();
                        canvas.translate(x0+ly0+ly1,y0);
                        canvas.rotate(90f);
                        canvas.clipRect(-64f,ly0,availH+128f,ly1);
                        if(hasDec)drawTextDecorations(canvas,sl,tp,s,0f,halfLead,availH,ascent,descent,false,0f,false,ulLocalOver);
                        drawTextLayout(canvas,sl,tp,s,0f,halfLead,availH,0f);
                        if(hasEm)drawTextEmphasis(canvas,sl,tp,s,0f,halfLead,availH,ascent,descent,baseFg,false,0f,true,emLocalUnder);
                        if(hasDec)drawTextDecorations(canvas,sl,tp,s,0f,halfLead,availH,ascent,descent,false,0f,true,ulLocalOver);
                        canvas.restore();
                    }
                }
            }
        }finally{
            tp.setColor(savedColor);
        }
    }
    private void drawTextContent(TextView tv,NodeView node,Canvas canvas,CanvasDraw superOnDraw){
        NativeDocument.Element e=node!=null?node.el:null;
        if(e==null||node.binding==null||!node.live||!current(node.binding)){superOnDraw.draw(canvas);return;}
        NativePaintStyle s=e.paint;
        if(s!=null&&s.writing_mode!=null&&!"LP_WM_HORIZONTAL_TB".equals(s.writing_mode)){
            drawVerticalTextContent(tv,e,s,canvas);
            return;
        }
        boolean hasDec=(s.decorations_in_effect&7L)!=0;
        int shadowCount=(int)Math.min(s.text_shadow_count,s.text_shadows.size());
        boolean hasShadow=shadowCount>0;
        boolean hasSel=e.selection_end>e.selection_start&&e.display_text!=null&&!e.display_text.isEmpty();
        boolean hasEm=s.hasTextEmphasis();
        boolean hasTal=s.hasCustomTextAlignLast();
        double contentW=Math.max(0.0,e.width-e.pad_left-e.pad_right);
        double indentCss=s.resolveTextIndentCssPx(contentW);
        boolean hasPosIndent=indentCss>1e-4;
        float negShiftPx=indentCss<-1e-4?(float)(indentCss*density):0f;
        if(!hasDec&&!hasShadow&&negShiftPx==0f&&!hasSel&&!hasEm&&!hasTal){superOnDraw.draw(canvas);return;}
        Layout layout=tv.getLayout();
        if(layout==null){superOnDraw.draw(canvas);return;}
        float tx=tv.getCompoundPaddingLeft()-tv.getScrollX();
        float ty=tv.getExtendedPaddingTop()-tv.getScrollY();
        float availW=Math.max(0f,tv.getWidth()-tv.getCompoundPaddingLeft()-tv.getCompoundPaddingRight());
        int vGrav=tv.getGravity()&Gravity.VERTICAL_GRAVITY_MASK;
        int availH=tv.getHeight()-tv.getExtendedPaddingTop()-tv.getExtendedPaddingBottom();
        int layoutH=layout.getHeight();
        if(vGrav==Gravity.CENTER_VERTICAL&&availH>layoutH)ty+=(availH-layoutH)*0.5f;
        else if(vGrav==Gravity.BOTTOM&&availH>layoutH)ty+=(availH-layoutH);
        TextPaint tp=tv.getPaint();
        Paint.FontMetrics fm=tp.getFontMetrics();
        float ascent=-fm.ascent;
        float descent=fm.descent;
        int savedColor=tp.getColor();
        MaskFilter savedMf=tp.getMaskFilter();
        int baseFg=s.finalColor("color");
        Path selPath=null;
        int selBg=0,selFg=baseFg;
        boolean selFull=false;
        if(hasSel){
            CharSequence lt=layout.getText();
            int ltLen=lt!=null?lt.length():0;
            int prefix=(hasPosIndent&&ltLen>0&&lt.charAt(0)=='\uFFFC')?1:0;
            int u16Start=Math.min(ltLen,prefix+utf8ByteToUtf16(e.display_text,e.selection_start));
            int u16End=Math.min(ltLen,prefix+utf8ByteToUtf16(e.display_text,e.selection_end));
            if(u16End>u16Start){
                selPath=new Path();
                layout.getSelectionPath(u16Start,u16End,selPath);
                selPath.offset(tx,ty);
                selBg=e.selectionBgColor();
                selFg=e.selectionFgColor();
                selFull=(u16Start<=prefix&&u16End>=ltLen);
            }
        }
        try{
            if(selPath!=null&&(selBg>>>24)!=0){
                Paint bgPaint=new Paint();
                bgPaint.setStyle(Paint.Style.FILL);
                bgPaint.setColor(selBg);
                canvas.drawPath(selPath,bgPaint);
            }
            if(hasShadow){
                for(int i=shadowCount-1;i>=0;i--){
                    NativeFrameSnapshot.Record sh=(NativeFrameSnapshot.Record)s.text_shadows.get(i);
                    int col=(int)NativePaintStyle.integer(sh,"color");
                    if((col>>>24)==0)continue;
                    float ox=(float)(NativePaintStyle.number(sh,"offset_x")*density);
                    float oy=(float)(NativePaintStyle.number(sh,"offset_y")*density);
                    float blurPx=(float)(Math.max(0.0,NativePaintStyle.number(sh,"blur"))*density);
                    tp.setColor(col);
                    tp.setMaskFilter(blurPx>0.25f?new BlurMaskFilter(blurPx*0.5f,BlurMaskFilter.Blur.NORMAL):null);
                    drawTextLayout(canvas,layout,tp,s,tx+ox,ty+oy,availW,negShiftPx);
                }
            }
            if(selPath!=null&&e.selectionPaint!=null&&e.selectionPaint.text_shadow_count>0){
                int selShCount=(int)Math.min(e.selectionPaint.text_shadow_count,e.selectionPaint.text_shadows.size());
                int shSave=canvas.save();
                if(!selFull)canvas.clipPath(selPath);
                try{
                    for(int i=selShCount-1;i>=0;i--){
                        NativeFrameSnapshot.Record sh=(NativeFrameSnapshot.Record)e.selectionPaint.text_shadows.get(i);
                        boolean useCur=(Boolean)sh.get("use_current_color");
                        int col=useCur?selFg:(int)NativePaintStyle.integer(sh,"color");
                        if((col>>>24)==0)continue;
                        float ox=(float)(NativePaintStyle.number(sh,"offset_x")*density);
                        float oy=(float)(NativePaintStyle.number(sh,"offset_y")*density);
                        float blurPx=(float)(Math.max(0.0,NativePaintStyle.number(sh,"blur"))*density);
                        tp.setColor(col);
                        tp.setMaskFilter(blurPx>0.25f?new BlurMaskFilter(blurPx*0.5f,BlurMaskFilter.Blur.NORMAL):null);
                        drawTextLayout(canvas,layout,tp,s,tx+ox,ty+oy,availW,negShiftPx);
                    }
                }finally{canvas.restoreToCount(shSave);}
            }
            tp.setColor(baseFg);
            tp.setMaskFilter(null);
            if(hasDec)drawTextDecorations(canvas,layout,tp,s,tx,ty,availW,ascent,descent,hasPosIndent,negShiftPx,false,false);
            if(selPath!=null&&selFg!=baseFg){
                if(!selFull){
                    int sOut=canvas.save();
                    try{
                        if(Build.VERSION.SDK_INT>=26){
                            canvas.clipOutPath(selPath);
                        }else{
                            Path inv=new Path(selPath);
                            inv.setFillType(Path.FillType.INVERSE_WINDING);
                            canvas.clipPath(inv);
                        }
                        drawTextLayout(canvas,layout,tp,s,tx,ty,availW,negShiftPx);
                    }finally{canvas.restoreToCount(sOut);}
                }
                int sIn=canvas.save();
                try{
                    if(!selFull)canvas.clipPath(selPath);
                    tp.setColor(selFg);
                    drawTextLayout(canvas,layout,tp,s,tx,ty,availW,negShiftPx);
                }finally{canvas.restoreToCount(sIn);}
                tp.setColor(baseFg);
            }else{
                drawTextLayout(canvas,layout,tp,s,tx,ty,availW,negShiftPx);
            }
            if(hasEm)drawTextEmphasis(canvas,layout,tp,s,tx,ty,availW,ascent,descent,baseFg,negShiftPx<-0.25f,negShiftPx,false,null);
            if(hasDec)drawTextDecorations(canvas,layout,tp,s,tx,ty,availW,ascent,descent,hasPosIndent,negShiftPx,true,false);
        }finally{
            tp.setColor(savedColor);
            tp.setMaskFilter(savedMf);
        }
    }
    final class FrameTextView extends TextView {
        final NodeView node;FrameTextView(NodeView node){super(ctx);this.node=node;}
        @Override public void draw(Canvas canvas){drawNode(this,node,canvas,super::draw);}
        @Override protected void onDraw(Canvas canvas){drawTextContent(this,node,canvas,super::onDraw);}
        // Text nodes carry no enabled state (the mirror sets it only for elements), so they
        // must not absorb pointers like a disabled control; their element ancestor owns policy.
        @Override public boolean dispatchTouchEvent(MotionEvent event){return pointerVisible(node)&&super.dispatchTouchEvent(event);}
        @Override public boolean dispatchGenericMotionEvent(MotionEvent event){return pointerEnabled(node)&&super.dispatchGenericMotionEvent(event);}
        @Override public boolean dispatchHoverEvent(MotionEvent event){return pointerVisible(node)&&super.dispatchHoverEvent(event);}
    }
    final class FrameButton extends Button {
        final NodeView node;FrameButton(NodeView node){super(ctx);this.node=node;}
        @Override public void draw(Canvas canvas){drawNode(this,node,canvas,super::draw);}
        @Override protected void onDraw(Canvas canvas){drawTextContent(this,node,canvas,super::onDraw);}
        @Override public boolean dispatchTouchEvent(MotionEvent event){return pointerVisible(node)&&(!node.el.enabled||super.dispatchTouchEvent(event));}
        @Override public boolean dispatchGenericMotionEvent(MotionEvent event){return pointerEnabled(node)&&super.dispatchGenericMotionEvent(event);}
        @Override public boolean dispatchHoverEvent(MotionEvent event){return pointerVisible(node)&&super.dispatchHoverEvent(event);}
    }
    final class FrameEditText extends EditText {
        final NodeView node;FrameEditText(NodeView node){super(ctx);this.node=node;}
        @Override public void draw(Canvas canvas){drawNode(this,node,canvas,super::draw);}
        @Override public boolean dispatchTouchEvent(MotionEvent event){return pointerVisible(node)&&(!node.el.enabled||super.dispatchTouchEvent(event));}
        @Override public boolean dispatchGenericMotionEvent(MotionEvent event){return pointerEnabled(node)&&super.dispatchGenericMotionEvent(event);}
        @Override public boolean dispatchHoverEvent(MotionEvent event){return pointerVisible(node)&&super.dispatchHoverEvent(event);}
        @Override public android.view.inputmethod.InputConnection onCreateInputConnection(EditorInfo outAttrs){
            android.view.inputmethod.InputConnection base=super.onCreateInputConnection(outAttrs);
            if(base==null)return null;
            return new android.view.inputmethod.InputConnectionWrapper(base,false){
                @Override public boolean finishComposingText(){
                    Editable before=getText();
                    boolean hadComposing=before!=null&&BaseInputConnection.getComposingSpanStart(before)>=0;
                    boolean ok=super.finishComposingText();
                    if(hadComposing){
                        Editable after=getText();
                        if(!suppressWatch&&node.live&&node.el!=null&&after!=null&&BaseInputConnection.getComposingSpanStart(after)<0){
                            String committed=node.el.semantic==null?node.el.text:node.el.semantic.value;
                            if(committed==null)committed="";
                            String cur=after.toString();
                            if(!committed.equals(cur))input(node,cur);
                        }
                    }
                    return ok;
                }
            };
        }
    }
    final class FrameBox extends CssBoxViewGroup {
        final NodeView node;FrameBox(NodeView node){super(ctx);this.node=node;}
        @Override public void draw(Canvas canvas){drawNode(this,node,canvas,super::draw);}
        @Override protected void dispatchDraw(Canvas canvas){
            int save=canvas.save();try{if(node.vs==null&&node.hs==null){canvas.restoreToCount(save);save=overflowClip(canvas,this,node.el);}super.dispatchDraw(canvas);}finally{canvas.restoreToCount(save);}
        }
        @Override public boolean dispatchTouchEvent(MotionEvent event){
            // Native plugin descendants are opaque to CSS; the mounted element owns their pointer policy.
            if(!node.live)return false;
            if(node.el!=null&&node.el.native_mounted){if(!pointerVisible(node))return false;if(!node.el.enabled)return true;}
            return super.dispatchTouchEvent(event);
        }
    }
    final class InputBox extends ViewGroup {
        final NodeView v;
        InputBox(NodeView v){super(ctx);this.v=v;}
        int errorPixels(){return v.el==null?0:px(v.el.error_height);}
        @Override protected void onMeasure(int ws,int hs){
            int w=MeasureSpec.getSize(ws),h=MeasureSpec.getSize(hs),e=Math.min(h,errorPixels());
            setMeasuredDimension(w,h);
            v.edit.measure(exact(w),exact(h-e));v.error.measure(exact(w),exact(e));
        }
        @Override protected void onLayout(boolean changed,int l,int t,int r,int b){
            int h=b-t,e=Math.min(h,errorPixels());v.edit.layout(0,0,r-l,h-e);v.error.layout(0,h-e,r-l,h);
        }
    }
    private NativeDocument.Element scrollElement(NodeView node){return node==null?(doc==null?null:doc.root):node.el;}
    private boolean userScroll(NodeView node,boolean horizontal){
        NativeDocument source=node==null?doc:node.binding;NativeDocument.Element e=scrollElement(node);
        return e!=null&&(node==null||node.live)&&current(source)&&(horizontal?e.paint_facts.user_scroll_x:e.paint_facts.user_scroll_y);
    }
    private boolean unchangedScrollInput(NativeDocument source,long id){
        double x=0,y=0;
        for(Object value:source.scrolls){NativeFrameSnapshot.Record record=(NativeFrameSnapshot.Record)value;
            if(((Number)record.get("node_id")).longValue()==id){x=((Number)record.get("scroll_x")).doubleValue();y=((Number)record.get("scroll_y")).doubleValue();break;}}
        float[] pending=scrolls.get(id);return (pending==null?0:pending[0])==x&&(pending==null?0:pending[1])==y;
    }
    private int overflowClip(Canvas canvas,View view,NativeDocument.Element e){
        int save=canvas.save();if(e==null)return save;
        boolean x=e.paint_facts.clip_x,y=e.paint_facts.clip_y;
        if(x||y){Rect bounds=canvas.getClipBounds();
            if(x){bounds.left=view.getScrollX()+px(e.paint.border_left);bounds.right=view.getScrollX()+px(e.width-e.paint.border_right);}
            if(y){bounds.top=view.getScrollY()+px(e.paint.border_top);bounds.bottom=view.getScrollY()+px(e.height-e.paint.border_bottom);}
            canvas.clipRect(bounds);
        }
        return save;
    }
    /** Restore C offsets after measurement, without overwriting newer platform input.
     *  Uses Android fading overlay scrollbars (SCROLLBARS_INSIDE_OVERLAY): scrollbars
     *  overlay without layout gutter, stay hidden at rest and during programmatic
     *  restoration, and awaken naturally on user touch/wheel/key/fling scrolling. */
    final class FrameScrollView extends ScrollView {
        final NodeView node;boolean restore=true;private float lastTouchY;
        FrameScrollView(NodeView node){super(ctx);this.node=node;setClipToPadding(false);setScrollbarFadingEnabled(true);setScrollBarStyle(View.SCROLLBARS_INSIDE_OVERLAY);if(Build.VERSION.SDK_INT>=21)setNestedScrollingEnabled(true);}
        @Override protected boolean awakenScrollBars(int startDelay,boolean invalidate){return !restoringScroll&&super.awakenScrollBars(startDelay,invalidate);}
        private void coordinateNestedParent(MotionEvent e){
            android.view.ViewParent p=getParent();
            if(p==null)return;
            int a=e.getActionMasked();
            if(a==MotionEvent.ACTION_DOWN){
                lastTouchY=e.getY();
                if(canScrollVertically(-1)||canScrollVertically(1))p.requestDisallowInterceptTouchEvent(true);
            }else if(a==MotionEvent.ACTION_MOVE){
                float dy=e.getY()-lastTouchY;lastTouchY=e.getY();
                boolean canMove=(dy>0&&canScrollVertically(-1))||(dy<0&&canScrollVertically(1));
                p.requestDisallowInterceptTouchEvent(canMove);
            }else if(a==MotionEvent.ACTION_UP||a==MotionEvent.ACTION_CANCEL){
                p.requestDisallowInterceptTouchEvent(false);
            }
        }
        @Override public boolean onInterceptTouchEvent(MotionEvent e){if(!userScroll(node,false))return false;coordinateNestedParent(e);return super.onInterceptTouchEvent(e);}
        @Override public boolean onTouchEvent(MotionEvent e){if(!userScroll(node,false))return false;coordinateNestedParent(e);return super.onTouchEvent(e);}
        @Override public boolean onGenericMotionEvent(MotionEvent e){return userScroll(node,false)&&super.onGenericMotionEvent(e);}
        @Override public boolean executeKeyEvent(android.view.KeyEvent e){return userScroll(node,false)&&super.executeKeyEvent(e);}
        @Override public void fling(int velocity){if(userScroll(node,false))super.fling(velocity);}
        @Override public void scrollTo(int x,int y){NativeDocument.Element e=scrollElement(node);super.scrollTo(0,e!=null&&e.scroll_y?y:0);}
        @Override public void draw(Canvas canvas){super.draw(canvas);if(node!=null&&this==node.paintTarget()&&node.live&&current(node.binding)){int s=canvas.save();canvas.translate(getScrollX(),getScrollY());drawScrollbars(canvas,node.el,getWidth(),getHeight());canvas.restoreToCount(s);drawOutline(canvas,node.el,getWidth(),getHeight());}}
        @Override protected void dispatchDraw(Canvas canvas){int save=overflowClip(canvas,this,scrollElement(node));try{super.dispatchDraw(canvas);}finally{canvas.restoreToCount(save);}}
        @Override protected void onLayout(boolean changed,int l,int t,int r,int b){
            boolean prior=restoringScroll;restoringScroll=true;
            try{super.onLayout(changed,l,t,r,b);
                NativeDocument source=node==null?doc:node.binding;NativeDocument.Element e=scrollElement(node);
                if(restore&&e!=null&&current(source)){restore=false;if(unchangedScrollInput(source,e.id))scrollTo(0,px(e.scroll_offset_y));}
            }finally{restoringScroll=prior;}
        }
    }
    final class FrameHorizontalScrollView extends HorizontalScrollView {
        final NodeView node;boolean restore=true;private float lastTouchX;
        FrameHorizontalScrollView(NodeView node){super(ctx);this.node=node;setClipToPadding(false);setScrollbarFadingEnabled(true);setScrollBarStyle(View.SCROLLBARS_INSIDE_OVERLAY);if(Build.VERSION.SDK_INT>=21)setNestedScrollingEnabled(true);}
        @Override protected boolean awakenScrollBars(int startDelay,boolean invalidate){return !restoringScroll&&super.awakenScrollBars(startDelay,invalidate);}
        private void coordinateNestedParent(MotionEvent e){
            android.view.ViewParent p=getParent();
            if(p==null)return;
            int a=e.getActionMasked();
            if(a==MotionEvent.ACTION_DOWN){
                lastTouchX=e.getX();
                if(canScrollHorizontally(-1)||canScrollHorizontally(1))p.requestDisallowInterceptTouchEvent(true);
            }else if(a==MotionEvent.ACTION_MOVE){
                float dx=e.getX()-lastTouchX;lastTouchX=e.getX();
                boolean canMove=(dx>0&&canScrollHorizontally(-1))||(dx<0&&canScrollHorizontally(1));
                p.requestDisallowInterceptTouchEvent(canMove);
            }else if(a==MotionEvent.ACTION_UP||a==MotionEvent.ACTION_CANCEL){
                p.requestDisallowInterceptTouchEvent(false);
            }
        }
        @Override public boolean onInterceptTouchEvent(MotionEvent e){if(!userScroll(node,true))return false;coordinateNestedParent(e);return super.onInterceptTouchEvent(e);}
        @Override public boolean onTouchEvent(MotionEvent e){if(!userScroll(node,true))return false;coordinateNestedParent(e);return super.onTouchEvent(e);}
        @Override public boolean onGenericMotionEvent(MotionEvent e){return userScroll(node,true)&&super.onGenericMotionEvent(e);}
        @Override public boolean executeKeyEvent(android.view.KeyEvent e){return userScroll(node,true)&&super.executeKeyEvent(e);}
        @Override public void fling(int velocity){if(userScroll(node,true))super.fling(velocity);}
        @Override public void scrollTo(int x,int y){NativeDocument.Element e=scrollElement(node);super.scrollTo(e!=null&&e.scroll_x?x:0,0);}
        @Override public void draw(Canvas canvas){super.draw(canvas);if(node!=null&&this==node.paintTarget()&&node.live&&current(node.binding)){int s=canvas.save();canvas.translate(getScrollX(),getScrollY());drawScrollbars(canvas,node.el,getWidth(),getHeight());canvas.restoreToCount(s);drawOutline(canvas,node.el,getWidth(),getHeight());}}
        @Override protected void dispatchDraw(Canvas canvas){
            int save=canvas.save();try{if(node!=null&&node.vs==null){canvas.restoreToCount(save);save=overflowClip(canvas,this,scrollElement(node));}super.dispatchDraw(canvas);}finally{canvas.restoreToCount(save);}
        }
        @Override protected void onLayout(boolean changed,int l,int t,int r,int b){
            boolean prior=restoringScroll;restoringScroll=true;
            try{super.onLayout(changed,l,t,r,b);
                NativeDocument source=node==null?doc:node.binding;NativeDocument.Element e=scrollElement(node);
                if(restore&&e!=null&&current(source)){restore=false;if(unchangedScrollInput(source,e.id))scrollTo(px(e.scroll_offset_x),0);}
            }finally{restoringScroll=prior;}
        }
    }
    final class RootLayout extends ViewGroup {
        RootLayout(){super(ctx);setClipChildren(false);}
        @Override public void draw(Canvas canvas){
            boolean needBackdrop=false;
            if(doc!=null){
                for(NativeDocument.Element e:doc.allNodes){
                    if((e.paint.has_backdrop_filter||e.paint.has_mix_blend_mode)&&e.laid_out&&e.paint.finalVisible()){needBackdrop=true;break;}
                }
            }
            int w=getWidth(),h=getHeight();
            if(!needBackdrop||backdropSceneBitmap!=null||w<=0||h<=0||w>4096||h>4096||(long)w*(long)h>16777216L){
                super.draw(canvas);
                return;
            }
            Bitmap scene=Bitmap.createBitmap(w,h,Bitmap.Config.ARGB_8888);
            backdropSceneBitmap=scene;
            activeBackdropBitmap=scene;
            activeBackdropFromRoot=new Matrix();
            try{
                Canvas sceneCanvas=new Canvas(scene);
                super.draw(sceneCanvas);
                canvas.drawBitmap(scene,0f,0f,null);
            }finally{
                activeBackdropBitmap=null;
                activeBackdropFromRoot=null;
                backdropSceneBitmap=null;
                scene.recycle();
            }
        }
        @Override protected void onMeasure(int ws,int hs){
            int w=MeasureSpec.getSize(ws),h=MeasureSpec.getSize(hs);setMeasuredDimension(w,h);
            if(w>0&&h>0){ViewportContext next=viewport.withSize(w/density,h/density);
                if(!next.sameMedia(viewport)||!laidOutOnce){viewport=next;guarded(LakeportAndroidRenderer.this::relayout);}}
            docScroll.measure(exact(w),exact(h));overlay.measure(exact(w),exact(h));
        }
        @Override protected void onLayout(boolean changed,int l,int t,int r,int b){
            docScroll.layout(0,0,r-l,b-t);overlay.layout(0,0,r-l,b-t);
        }
    }
    private final Context ctx; private final LakeportSession session; private final Host host;
    private final RootLayout root; private final FrameScrollView docScroll;private final FrameHorizontalScrollView docHorizontal; private final CssBoxViewGroup docBox,overlay;
    private final Map<Long,NodeView> views=new LinkedHashMap<>();
    private final Map<Long,float[]> scrolls=new LinkedHashMap<>();
    private final long[] interaction={-1,-1,-1,-1,-1};
    private byte[] stylesheet; private ViewportContext viewport; private float density;
    private AndroidFrameMeasurements measurements; private NativeStyleFrame engine;
    private NativeStyleFrame.Frame frame; private NativeDocument doc;
    private NativeCanvasDrawable canvasBackground;
    private Bitmap backdropSceneBitmap;
    private Bitmap activeBackdropBitmap;
    private Matrix activeBackdropFromRoot;
    private boolean restoringScroll,tornDown,suppressWatch,inRelayout,again,laidOutOnce,restylePosted,installing;
    private final Set<Long> valueWrites=new HashSet<>(); private boolean writeAll;
    private final int touchSlop;
    private final LakeportPluginRegistry pluginRegistry;
    private boolean hasRootGeom;
    private double prevRootW,prevRootH,prevRootScrollW,prevRootScrollH;
    private NativeDocument dragDocument; private NativeDocument.Element dragSource;
    private String lastReportedTitle; private boolean titleReported;
    public long relayouts,lastRelayoutMicros,diagnosticCount,unresolvedCssCount;
    public int materialized,culledSkipped,svgShapesSkipped;

    public LakeportAndroidRenderer(Context ctx,LakeportSession session,byte[] stylesheet,ViewportContext vp,Host host){
        this(ctx,session,stylesheet,vp,host,LakeportPluginRegistry.scoped());
    }
    public LakeportAndroidRenderer(Context ctx,LakeportSession session,byte[] stylesheet,ViewportContext vp,Host host,LakeportPluginRegistry pluginRegistry){
        this.ctx=Objects.requireNonNull(ctx);this.session=session;this.host=host;
        this.pluginRegistry=Objects.requireNonNull(pluginRegistry);
        this.stylesheet=Objects.requireNonNull(stylesheet).clone();viewport=vp;density=vp.density;
        measurements=new AndroidFrameMeasurements(ctx.getAssets(),null,density);engine=new NativeStyleFrame(measurements);
        touchSlop=ViewConfiguration.get(ctx).getScaledTouchSlop();root=new RootLayout();
        docScroll=new FrameScrollView(null);docScroll.setFillViewport(false);docScroll.setClipChildren(false);
        docBox=new CssBoxViewGroup(ctx);docBox.setGeometry(this);docBox.setHitTarget(false);
        docHorizontal=new FrameHorizontalScrollView(null);docHorizontal.setFillViewport(false);docHorizontal.setClipChildren(false);
        docHorizontal.addView(docBox,new android.widget.FrameLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT,ViewGroup.LayoutParams.WRAP_CONTENT));
        docScroll.addView(docHorizontal,new android.widget.FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT,ViewGroup.LayoutParams.WRAP_CONTENT));
        overlay=new CssBoxViewGroup(ctx);overlay.setGeometry(this);overlay.setHitTarget(false);
        docScroll.setOnScrollChangeListener((sv,sx,sy,ox,oy)->{if(doc!=null)scrolled(null,doc.root.id,sx,sy,ox,oy);});
        docHorizontal.setOnScrollChangeListener((sv,sx,sy,ox,oy)->{if(doc!=null)scrolled(null,doc.root.id,sx,sy,ox,oy);});
        root.addView(docScroll);root.addView(overlay);
    }
    public View view(){return root;}
    public ViewportContext viewport(){return viewport;}
    public LakeportPluginRegistry pluginRegistry(){return pluginRegistry;}
    public void updateStylesheet(byte[] bytes){
        byte[] previous=stylesheet;stylesheet=Objects.requireNonNull(bytes).clone();
        try{relayout();}catch(RuntimeException failure){stylesheet=previous;throw failure;}
    }
    public void environment(float density,float scale,boolean dark){
        environment(new ViewportContext(viewport.widthDp,viewport.heightDp,density,dark,scale,
            viewport.print,viewport.reducedMotion,viewport.hoverCapable,viewport.pointer,viewport.anyHover,viewport.anyPointer));
    }
    public void environment(ViewportContext next){
        if(tornDown)return;
        if(next.density!=density){
            AndroidFrameMeasurements candidate=new AndroidFrameMeasurements(ctx.getAssets(),null,next.density);
            NativeStyleFrame replacement=new NativeStyleFrame(candidate),previous=engine;
            engine=replacement;measurements=candidate;density=next.density;previous.close();
        }
        viewport=next.withSize(viewport.widthDp,viewport.heightDp);relayout();
    }
    public void hydrate(){if(!tornDown){writeAll=true;relayout();}}
    public void tearDown(){
        if(tornDown)return;tornDown=true;root.removeCallbacks(animationTick);endDrag();resetViews();
        root.setBackground(null);if(canvasBackground!=null){canvasBackground.close();canvasBackground=null;}
        if(doc!=null){doc.close();doc=null;}if(frame!=null){frame.close();frame=null;}engine.close();
    }
    static void detach(View v){if(v!=null&&v.getParent() instanceof ViewGroup)((ViewGroup)v.getParent()).removeView(v);}
    private static void disposeNativeView(NodeView v){
        View nativeView=v.nativeView;LakeportNativeViewFactory factory=v.nativeFactory;
        v.nativeView=null;v.nativeFactory=null;v.appliedNativeProps=null;v.appliedNativeViewType=null;
        detach(nativeView);if(nativeView!=null&&factory!=null)factory.disposeView(nativeView);
    }
    private void dispose(NodeView v){
        v.live=false;v.imgToken++;if(v.imageView!=null)LakeportImageLoader.stopAnimatedIfNeeded(v.imageView.getDrawable());
        if(v.background!=null){v.background.close();v.background=null;}
        disposeNativeView(v);detach(v.outer);v.binding=null;v.el=null;
    }
    public static final class InteractiveSnapshot {
        public final String focusKey;
        public final long focusId;
        public final int selStart, selEnd;
        public final float docScrollX, docScrollY;
        public final Map<String, float[]> scrollsByKey;
        public final Map<Long, float[]> scrollsById;
        InteractiveSnapshot(String focusKey, long focusId, int selStart, int selEnd,
                            float docScrollX, float docScrollY,
                            Map<String, float[]> scrollsByKey, Map<Long, float[]> scrollsById) {
            this.focusKey = focusKey;
            this.focusId = focusId;
            this.selStart = selStart;
            this.selEnd = selEnd;
            this.docScrollX = docScrollX;
            this.docScrollY = docScrollY;
            this.scrollsByKey = scrollsByKey;
            this.scrollsById = scrollsById;
        }
    }

    private static String stableNodeKey(NativeDocument.Element e) {
        if (e == null || e.semantic == null) return null;
        List<?> el = e.semantic.element;
        if (el != null) {
            if (el.size() > 9 && el.get(9) instanceof List<?>) {
                List<?> a11y = (List<?>) el.get(9);
                if (!a11y.isEmpty() && a11y.get(0) instanceof String && !((String) a11y.get(0)).isEmpty())
                    return "id:" + a11y.get(0);
            }
            if (el.size() > 6 && el.get(6) instanceof List<?>) {
                List<?> pres = (List<?>) el.get(6);
                if (pres.size() > 1 && pres.get(1) instanceof List<?>) {
                    for (Object pairObj : (List<?>) pres.get(1)) {
                        if (pairObj instanceof List<?>) {
                            List<?> pair = (List<?>) pairObj;
                            if (pair.size() >= 2 && pair.get(0) instanceof String && pair.get(1) instanceof String) {
                                String k = (String) pair.get(0), val = (String) pair.get(1);
                                if (("key".equals(k) || "id".equals(k) || "data-key".equals(k)) && !val.isEmpty())
                                    return "attr:" + k + ":" + val;
                            }
                        }
                    }
                }
            }
            if (el.size() > 9 && el.get(9) instanceof List<?>) {
                List<?> a11y = (List<?>) el.get(9);
                if (a11y.size() > 3 && a11y.get(3) instanceof String && !((String) a11y.get(3)).isEmpty())
                    return "aria:" + a11y.get(3);
            }
        }
        if (e.semantic.label != null && !e.semantic.label.isEmpty())
            return "label:" + e.semantic.type + ":" + e.semantic.label;
        return null;
    }

    /** True if any live EditText currently has an active IME composing span.
     * HMR coordinators defer disruptive swaps until IME composition commits/ends. */
    public boolean hasActiveComposition() {
        for (NodeView v : views.values()) {
            if (v.live && v.edit != null) {
                Editable text = v.edit.getText();
                if (text != null && BaseInputConnection.getComposingSpanStart(text) != -1) return true;
            }
        }
        return false;
    }

    /** True if any live EditText holds text that diverges from the canonical committed
     * value in the current frame (e.g., an uncommitted native input draft). */
    public boolean hasPendingInputDraft() {
        for (NodeView v : views.values()) {
            if (v.live && v.edit != null && v.el != null) {
                Editable text = v.edit.getText();
                String current = text == null ? "" : text.toString();
                String committed = v.el.semantic == null ? v.el.text : v.el.semantic.value;
                if (committed == null) committed = "";
                if (!committed.equals(current)) return true;
            }
        }
        return false;
    }

    /** True when a disruptive behavior HMR swap should be deferred because a live EditText
     * has an active IME composing span or an uncommitted native input draft. */
    public boolean hasActiveInputDeferral() {
        return hasActiveComposition() || hasPendingInputDraft();
    }

    public InteractiveSnapshot captureInteractiveState() {
        String focusKey = null;
        long focusId = -1;
        int selStart = -1, selEnd = -1;
        for (NodeView v : views.values()) {
            if (!v.live) continue;
            View target = v.edit != null ? v.edit : v.outer;
            if (target != null && target.isFocused()) {
                focusId = v.id;
                focusKey = stableNodeKey(v.el);
                if (v.edit != null) {
                    selStart = v.edit.getSelectionStart();
                    selEnd = v.edit.getSelectionEnd();
                }
                break;
            }
        }
        float docX = docHorizontal != null ? docHorizontal.getScrollX() / density : 0f;
        float docY = docScroll != null ? docScroll.getScrollY() / density : 0f;
        Map<String, float[]> byKey = new LinkedHashMap<>();
        Map<Long, float[]> byId = new LinkedHashMap<>();
        for (NodeView v : views.values()) {
            if (!v.live) continue;
            float sx = v.hs != null ? v.hs.getScrollX() / density : 0f;
            float sy = v.vs != null ? v.vs.getScrollY() / density : 0f;
            float[] recorded = scrolls.get(v.id);
            if (recorded != null) {
                if (v.hs == null) sx = recorded[0];
                if (v.vs == null) sy = recorded[1];
            }
            if (sx != 0f || sy != 0f) {
                float[] xy = new float[]{sx, sy};
                byId.put(v.id, xy);
                String key = stableNodeKey(v.el);
                if (key != null) byKey.put(key, xy);
            }
        }
        return new InteractiveSnapshot(focusKey, focusId, selStart, selEnd, docX, docY, byKey, byId);
    }

    public void restoreInteractiveState(InteractiveSnapshot snap) {
        if (snap == null || tornDown) return;
        boolean restoredScroll = false;
        if (snap.docScrollX != 0f || snap.docScrollY != 0f) {
            scrolls.put(-1L, new float[]{snap.docScrollX, snap.docScrollY});
            if (docHorizontal != null) docHorizontal.scrollTo(Math.round(snap.docScrollX * density), 0);
            if (docScroll != null) docScroll.scrollTo(0, Math.round(snap.docScrollY * density));
            restoredScroll = true;
        }
        NodeView focusTarget = null;
        for (NodeView v : views.values()) {
            if (!v.live) continue;
            String key = stableNodeKey(v.el);
            float[] xy = key != null ? snap.scrollsByKey.get(key) : null;
            if (xy == null) xy = snap.scrollsById.get(v.id);
            if (xy != null) {
                scrolls.put(v.id, new float[]{xy[0], xy[1]});
                if (v.hs != null) v.hs.scrollTo(Math.round(xy[0] * density), 0);
                if (v.vs != null) v.vs.scrollTo(0, Math.round(xy[1] * density));
                restoredScroll = true;
            }
            if (focusTarget == null) {
                if (snap.focusKey != null && snap.focusKey.equals(key)) focusTarget = v;
                else if (snap.focusKey == null && snap.focusId >= 0 && v.id == snap.focusId) focusTarget = v;
            }
        }
        if (focusTarget == null && snap.focusId >= 0) focusTarget = views.get(snap.focusId);
        if (focusTarget != null) {
            View target = focusTarget.edit != null ? focusTarget.edit : focusTarget.outer;
            if (target != null) target.requestFocus();
            if (focusTarget.edit != null && snap.selStart >= 0) {
                int len = focusTarget.edit.getText() != null ? focusTarget.edit.getText().length() : 0;
                int s0 = Math.max(0, Math.min(snap.selStart, len));
                int s1 = Math.max(0, Math.min(snap.selEnd >= 0 ? snap.selEnd : s0, len));
                focusTarget.edit.setSelection(s0, s1);
            }
        }
        if (restoredScroll) postRestyle();
    }

    private void resetViews(){List<NodeView> old=new ArrayList<>(views.values());views.clear();for(NodeView v:old)dispose(v);docBox.removeAllViews();overlay.removeAllViews();}
    @Override public void committed(LakeportSession s,LakeportSession.Commit c){
        if(tornDown||s!=session||session.isRetired())return;
        InteractiveSnapshot hmrSnap=c.remount?captureInteractiveState():null;
        if(c.remount){endDrag();resetViews();scrolls.clear();Arrays.fill(interaction,-1);writeAll=true;}
        for(Wire2.Op op:c.ops)if("createElement".equals(op.type)||("setElement".equals(op.type)&&op.valueWrite!=null&&((Number)op.valueWrite[0]).intValue()==1))valueWrites.add(op.id);
        relayout();
        if(hmrSnap!=null)restoreInteractiveState(hmrSnap);
    }
    @Override public void changed(LakeportSession s){
        if(tornDown||s!=session)return;
        if(s.isRetired()&&(s.terminal==null||s.terminal.startsWith("disposed:")))return;
        if(s.terminal!=null){tearDown();host.failed(s.terminal);}
    }
    private void guarded(Runnable action){
        if(tornDown||session.isRetired()||session.terminal!=null)return;
        try{action.run();}catch(RuntimeException failure){session.dispose("renderer-failure");host.failed("render:"+failure);}
        if(session.terminal!=null&&!(session.isRetired()&&session.terminal.startsWith("disposed:")))host.failed(session.terminal);
    }
    /** This is an admission check on the actual source pin, before any current-generation session API is used. */
    private boolean current(NativeDocument source){
        if(source==null||tornDown||installing||session.isRetired()||session.terminal!=null)return false;
        return source.matches(session.hostEpoch,session.state.generation);
    }
    private NativeDocument.Element eventTarget(NativeDocument.Element e,int kind){
        for(;e!=null;e=e.domParent()){
            if(!e.enabled)return null;
            if(NativeSemantic.allows(e,kind))return e;
            if(kind==7||kind==8||kind==9)return null;
        }return null;
    }
    private android.view.KeyEvent lastElementKeyEvent;
    private boolean emit(NodeView binding,NativeWire.Event event){
        if(!binding.live||binding.binding==null)return false;
        try(NativeDocument captured=(binding.dispatchSource!=null?binding.dispatchSource:binding.binding).deepSnapshot()){
            if(!current(captured))return false;NativeDocument.Element e=eventTarget(captured.element(binding.id),event.kind);
            if(e==null)return false;
            guarded(()->session.event(e.id,event));
            return true;
        }
    }
    private NativeDocument.Element rootMostKeyTarget(NativeDocument source,int kind){
        if(source==null||source.root==null)return null;
        ArrayDeque<NativeDocument.Element> queue=new ArrayDeque<>();
        queue.add(source.root);
        while(!queue.isEmpty()){
            NativeDocument.Element cur=queue.removeFirst();
            if(cur==null)continue;
            if(cur.enabled&&NativeSemantic.allows(cur,kind))return cur;
            List<NativeDocument.Element> kids=cur.children();
            if(kids!=null){for(NativeDocument.Element k:kids)if(k!=null)queue.addLast(k);}
        }
        return null;
    }
    /** Deliver an unhandled Activity hardware key to the root-most subscribed node (BFS). */
    public boolean dispatchFallbackKeyEvent(android.view.KeyEvent event){
        if(event==null||event==lastElementKeyEvent||tornDown||session.isRetired()||session.terminal!=null)return false;
        NativeWire.Event wireEvent=SemanticEvents.buildKeyEvent(event);
        if(wireEvent==null||doc==null)return false;
        try(NativeDocument captured=doc.deepSnapshot()){
            if(!current(captured))return false;
            NativeDocument.Element target=rootMostKeyTarget(captured,wireEvent.kind);
            if(target==null)return false;
            lastElementKeyEvent=event;
            final LakeportSession.Result[] holder=new LakeportSession.Result[1];
            guarded(()->{holder[0]=session.event(target.id,wireEvent);});
            LakeportSession.Result res=holder[0];
            return res!=null&&res.installed()&&res.message!=null&&res.message.header!=null&&!"noCommit".equals(res.message.header.outcome);
        }
    }
    private void input(NodeView binding,String text){
        if(suppressWatch||!binding.live||binding.binding==null)return;
        try(NativeDocument captured=binding.binding.deepSnapshot()){
            if(current(captured)&&binding.el.enabled)guarded(()->session.input(binding.id,text));
        }
    }
    private void pseudo(NodeView v,int slot,boolean on){
        if(!v.live||tornDown||session.isRetired()||session.terminal!=null||v.binding==null||!v.binding.matches(session.hostEpoch,session.state.generation))return;
        long next=on?v.id:interaction[slot]==v.id?-1:interaction[slot];
        if(next!=interaction[slot]){interaction[slot]=next;if(installing)again=true;else postRestyle();}
    }
    private void postRestyle(){
        if(restylePosted||tornDown||session.isRetired())return;restylePosted=true;
        root.post(()->{restylePosted=false;guarded(this::relayout);});
    }
    private void wireEvents(View w,NodeView v){
        SemanticEvents events=new SemanticEvents(density,touchSlop,event->emit(v,event));
        w.setOnKeyListener((x,key,event)->{
            NativeWire.Event wireEvent=SemanticEvents.buildKeyEvent(event);
            if(wireEvent!=null&&emit(v,wireEvent))lastElementKeyEvent=event;
            return false;
        });
        w.setOnGenericMotionListener((x,event)->{if(pointerEnabled(v))events.motion(event);return false;});
        w.setOnTouchListener((x,event)->{
            // Pin the originating frame across all callbacks in this physical sample.
            if(v.binding==null||!v.live)return false;
            try(NativeDocument captured=v.binding.deepSnapshot()){
                if(!current(captured)||v.el.paint.pointer_events_none)return false;
                NativeDocument prior=v.dispatchSource;v.dispatchSource=captured;
                try{events.motion(event);}finally{v.dispatchSource=prior;}
                int a=event.getActionMasked();
                if(a==MotionEvent.ACTION_DOWN){v.downX=event.getX();v.downY=event.getY();int tool=event.getToolType(0);v.pointerDragArmed=tool==MotionEvent.TOOL_TYPE_MOUSE||tool==MotionEvent.TOOL_TYPE_STYLUS;pseudo(v,1,true);}
                else if(a==MotionEvent.ACTION_UP||a==MotionEvent.ACTION_CANCEL){v.pointerDragArmed=false;pseudo(v,1,false);}
                else if(a==MotionEvent.ACTION_MOVE&&v.pointerDragArmed&&DragGeometry.exceedsSlop(event.getX()-v.downX,event.getY()-v.downY,touchSlop)){v.pointerDragArmed=false;return startDrag(v);}
                return false;
            }
        });
        w.setOnHoverListener((x,event)->{int a=event.getActionMasked();if(a==MotionEvent.ACTION_HOVER_ENTER)pseudo(v,0,true);else if(a==MotionEvent.ACTION_HOVER_EXIT)pseudo(v,0,false);if(pointerEnabled(v))events.motion(event);return false;});
        w.setOnFocusChangeListener((x,has)->{pseudo(v,2,has);NativeWire.Event event=new NativeWire.Event();event.kind=has?7:8;emit(v,event);});
        w.setOnLongClickListener(x->startDrag(v));
        w.setOnDragListener((x,event)->onDrag(v,event));
    }
    private NodeView ensure(NativeDocument.Element e){
        String type=("LP_LN_INPUT".equals(e.kind)&&e.children()!=null&&!e.children().isEmpty())?"LP_LN_BOX":e.kind;
        boolean genericButton=NativeSemantic.is(e,NativeSemantic.Kind.BUTTON);
        NodeView v=views.get(e.id);
        if(v!=null&&(!v.type.equals(type)||v.genericButton!=genericButton)){views.remove(e.id);dispose(v);v=null;}
        if(v==null){v=create(e.id,type,genericButton);views.put(e.id,v);}return v;
    }
    private NodeView create(long id,String type,boolean genericButton){
        NodeView v=new NodeView(id,type,genericButton);
        if("LP_LN_TEXT".equals(type)) {v.text=new FrameTextView(v);v.outer=v.text;}
        else if("LP_LN_INPUT".equals(type)){
            InputBox box=new InputBox(v);v.edit=new FrameEditText(v);v.text=v.edit;v.nativeBg=v.edit.getBackground();
            v.error=new TextView(ctx);v.error.setVisibility(View.GONE);v.error.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
            v.edit.setAccessibilityDelegate(new View.AccessibilityDelegate(){
                @Override public void onInitializeAccessibilityNodeInfo(View host,android.view.accessibility.AccessibilityNodeInfo info){
                    super.onInitializeAccessibilityNodeInfo(host,info);
                    if(v.el!=null){
                        populateA11yInfo(info,v.el,false,ctx!=null?ctx.getPackageName():null);
                        String err=v.el.error_text;
                        boolean bad=err!=null&&!err.isEmpty();
                        info.setContentInvalid(bad);
                        if(bad)info.setError(err);
                        if(Build.VERSION.SDK_INT>=26&&v.el.placeholder_display_text!=null&&!v.el.placeholder_display_text.isEmpty()){
                            info.setHintText(v.el.placeholder_display_text);
                        }
                    }
                }
            });
            v.edit.setOnEditorActionListener((tv,actionId,keyEvent)->{
                if(actionId==EditorInfo.IME_ACTION_DONE||actionId==EditorInfo.IME_ACTION_SEND||actionId==EditorInfo.IME_ACTION_SEARCH||actionId==EditorInfo.IME_ACTION_GO){
                    Editable cur=v.edit.getText();
                    if(cur!=null&&android.view.inputmethod.BaseInputConnection.getComposingSpanStart(cur)<0){
                        String committed=v.el==null?"":(v.el.semantic==null?v.el.text:v.el.semantic.value);
                        if(committed==null)committed="";
                        if(!committed.equals(cur.toString()))input(v,cur.toString());
                    }
                    NativeWire.Event down=new NativeWire.Event();down.kind=5;down.key="Enter";down.code="Enter";emit(v,down);
                    NativeWire.Event up=new NativeWire.Event();up.kind=6;up.key="Enter";up.code="Enter";emit(v,up);
                    return false;
                }
                return false;
            });
            v.edit.addTextChangedListener(new TextWatcher(){
                @Override public void beforeTextChanged(CharSequence s,int a,int b,int c){}
                @Override public void onTextChanged(CharSequence s,int a,int b,int c){}
                @Override public void afterTextChanged(Editable text){
                    if(android.view.inputmethod.BaseInputConnection.getComposingSpanStart(text)>=0)return;
                    input(v,text.toString());
                }
            });box.addView(v.edit);box.addView(v.error);v.outer=box;
        }else if("LP_LN_BUTTON".equals(type)&&!genericButton){
            v.button=new FrameButton(v);v.button.setAllCaps(false);v.button.setMinHeight(0);v.button.setMinimumHeight(0);v.button.setMinWidth(0);v.button.setMinimumWidth(0);v.text=v.button;v.nativeBg=v.button.getBackground();v.outer=v.button;
        }else{
            v.box=new FrameBox(v);v.box.setGeometry(this);v.outer=v.box;
        }
        if(v.edit==null){
            v.outer.setAccessibilityDelegate(new View.AccessibilityDelegate(){
                @Override public void onInitializeAccessibilityNodeInfo(View host,android.view.accessibility.AccessibilityNodeInfo info){
                    super.onInitializeAccessibilityNodeInfo(host,info);
                    if(v.el!=null)populateA11yInfo(info,v.el,v.genericButton,ctx!=null?ctx.getPackageName():null);
                }
            });
        }
        v.outer.setTag(v);if(v.edit!=null)v.edit.setTag(v);
        wireEvents(v.edit!=null?v.edit:v.outer,v);return v;
    }
    /** Keyed View tag ID (application resource ID namespace >= 0x02000000) storing raw `data-testid`. */
    public static final int TAG_TEST_ID = 0x7f0e4c50;
    /** Format `data-testid` as an Android `resource-id` (`<package>:id/<testId>`) for uiautomator. */
    static String formatViewIdResourceName(String packageName, String testId) {
        if (testId == null || testId.isEmpty()) return null;
        if (testId.contains(":id/")) return testId;
        if (packageName != null && !packageName.isEmpty()) return packageName + ":id/" + testId;
        return "id/" + testId;
    }
    private static void traceInput(EditText edit,long id,String action){
        if(!android.util.Log.isLoggable("LakeportInput",android.util.Log.DEBUG))return;Editable text=edit.getText();
        android.util.Log.d("LakeportInput","node="+id+" action="+action+" length="+text.length()+" selection="+edit.getSelectionStart()+":"+edit.getSelectionEnd()+" composing="+android.view.inputmethod.BaseInputConnection.getComposingSpanStart(text)+":"+android.view.inputmethod.BaseInputConnection.getComposingSpanEnd(text)+" enabled="+edit.isEnabled());
    }
    static void populateA11yInfo(android.view.accessibility.AccessibilityNodeInfo info,NativeDocument.Element e,boolean genericButton,String packageName){
        populateA11yInfo(info,e!=null?e.semantic:null,genericButton,packageName);
    }
    static void populateA11yInfo(android.view.accessibility.AccessibilityNodeInfo info,NativeDocument.Semantic semantic,boolean genericButton,String packageName){
        String testId=NativeSemantic.testId(semantic);
        if(testId!=null){
            String resName=formatViewIdResourceName(packageName,testId);
            if(resName!=null)info.setViewIdResourceName(resName);
        }
        NativeSemantic.A11y a=NativeSemantic.a11y(semantic);
        boolean isNativeLink=NativeSemantic.kind(semantic)==NativeSemantic.Kind.LINK;
        String role=a!=null&&a.role!=null?a.role:(isNativeLink?"link":null);
        if(role!=null){
            switch(role){
                case "button":case "menuitem":case "menuitemcheckbox":case "menuitemradio":
                    info.setClassName("android.widget.Button");break;
                case "checkbox":info.setClassName("android.widget.CheckBox");break;
                case "radio":info.setClassName("android.widget.RadioButton");break;
                case "switch":info.setClassName("android.widget.Switch");break;
                case "textbox":case "searchbox":info.setClassName("android.widget.EditText");break;
                case "slider":info.setClassName("android.widget.SeekBar");break;
                case "progressbar":info.setClassName("android.widget.ProgressBar");break;
                case "heading":
                    if(Build.VERSION.SDK_INT>=28)info.setHeading(true);
                    break;
                case "link":
                    info.setClassName("android.widget.Button");
                    info.getExtras().putCharSequence("AccessibilityNodeInfo.roleDescription","link");
                    break;
                default:break;
            }
        }else if(genericButton){
            info.setClassName("android.widget.Button");
        }
        if(a==null)return;
        if(a.ariaLabel!=null&&!a.ariaLabel.isEmpty())info.setContentDescription(a.ariaLabel);
        if(Boolean.TRUE.equals(a.ariaDisabled))info.setEnabled(false);
        if(a.ariaSelected!=null)info.setSelected(a.ariaSelected);
        if(a.ariaChecked!=null){
            info.setCheckable(true);
            info.setChecked("true".equals(a.ariaChecked));
            if(Build.VERSION.SDK_INT>=30&&"mixed".equals(a.ariaChecked))info.setStateDescription("mixed");
        }else if(a.ariaPressed!=null){
            info.setCheckable(true);
            info.setChecked("true".equals(a.ariaPressed));
            if(Build.VERSION.SDK_INT>=30&&"mixed".equals(a.ariaPressed))info.setStateDescription("mixed");
        }
        if(a.ariaExpanded!=null){
            info.addAction(a.ariaExpanded
                ?android.view.accessibility.AccessibilityNodeInfo.AccessibilityAction.ACTION_COLLAPSE
                :android.view.accessibility.AccessibilityNodeInfo.AccessibilityAction.ACTION_EXPAND);
            if(Build.VERSION.SDK_INT>=30)info.setStateDescription(a.ariaExpanded?"expanded":"collapsed");
        }
        if(Boolean.TRUE.equals(a.ariaModal)&&Build.VERSION.SDK_INT>=28){
            String paneTitle=a.ariaLabel!=null&&!a.ariaLabel.isEmpty()?a.ariaLabel:(semantic!=null?semantic.label:null);
            if(paneTitle!=null&&!paneTitle.isEmpty())info.setPaneTitle(paneTitle);
        }
    }
    private void openExternalUri(NodeView binding,String safeHref){
        if(safeHref==null||!binding.live||binding.binding==null)return;
        try(NativeDocument captured=binding.binding.deepSnapshot()){
            if(!current(captured)||binding.el==null||!effectiveEnabled(binding.el))return;
            Intent intent=new Intent(Intent.ACTION_VIEW,Uri.parse(safeHref));
            if(!(ctx instanceof Activity))intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            try{
                ctx.startActivity(intent);
            }catch(ActivityNotFoundException|SecurityException failure){
                android.util.Log.w("Lakeport","Unable to open external URI",failure);
            }
        }
    }
    private void applyA11y(View target,NodeView v,NativeDocument.Element e){
        String testId=NativeSemantic.testId(e);
        target.setTag(TAG_TEST_ID,testId);
        if(v.outer!=null&&v.outer!=target)v.outer.setTag(TAG_TEST_ID,testId);
        NativeSemantic.A11y a=NativeSemantic.a11y(e);
        if(a==null){
            v.lastFocusCommand=null;
            if(testId!=null){
                target.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_YES);
            }else if(v.imageView==null){
                target.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_AUTO);
            }
            return;
        }
        if(a.ariaLabel!=null&&!a.ariaLabel.isEmpty())target.setContentDescription(a.ariaLabel);
        if(Boolean.TRUE.equals(a.ariaHidden)){
            target.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS);
        }else if(testId!=null){
            target.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_YES);
        }else if(v.imageView==null){
            target.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_AUTO);
        }
        if(a.ariaLive!=null){
            int mode="assertive".equals(a.ariaLive)?View.ACCESSIBILITY_LIVE_REGION_ASSERTIVE
                :"polite".equals(a.ariaLive)?View.ACCESSIBILITY_LIVE_REGION_POLITE
                :View.ACCESSIBILITY_LIVE_REGION_NONE;
            target.setAccessibilityLiveRegion(mode);
        }
        if(Boolean.TRUE.equals(a.ariaDisabled)){
            target.setEnabled(false);
        }
        if(a.tabIndex!=null&&v.edit==null){
            target.setFocusable(a.tabIndex>=0);
        }
        if(a.focusCommandKind!=null){
            String cmdKey=a.focusCommandKind+":"+(a.focusCommandTargetId!=null?a.focusCommandTargetId:"");
            boolean matches=a.focusCommandTargetId==null||a.focusCommandTargetId.isEmpty()||a.focusCommandTargetId.equals(a.id);
            if(matches&&!cmdKey.equals(v.lastFocusCommand)){
                v.lastFocusCommand=cmdKey;
                if("focus".equals(a.focusCommandKind)){
                    target.setFocusableInTouchMode(true);
                    target.requestFocus();
                }else if("blur".equals(a.focusCommandKind)){
                    target.clearFocus();
                }
            }
        }else{
            v.lastFocusCommand=null;
        }
    }
    private static boolean effectiveEnabled(NativeDocument.Element e){
        if(e==null)return true;
        if(!"LP_LN_TEXT".equals(e.kind))return e.enabled;
        for(NativeDocument.Element p=e.domParent();p!=null;p=p.domParent()){
            if(!"LP_LN_TEXT".equals(p.kind))return p.enabled;
        }
        return true;
    }
    private static String nonEmptyOrNull(String s){return s!=null&&!s.isEmpty()?s:null;}
    private void sync(NodeView v,NativeDocument.Element e,boolean write){
        v.binding=doc;v.el=e;
        if(!e.enabled&&interaction[1]==v.id){interaction[1]=-1;again=true;}
        if(v.edit!=null){
            v.edit.setEnabled(e.enabled);v.edit.setFocusable(e.enabled);v.edit.setFocusableInTouchMode(e.enabled);
            v.edit.setContentDescription(e.semantic==null?null:nonEmptyOrNull(e.semantic.label));
            String error=e.error_text;boolean bad=!error.isEmpty();if(!TextUtils.equals(v.error.getText(),error))v.error.setText(error);v.error.setVisibility(bad?View.VISIBLE:View.GONE);
            if(write){String value=e.semantic==null?e.text:e.semantic.value;if(value==null)value="";
                Editable cur=v.edit.getText();
                boolean focused=v.edit.hasFocus();
                boolean composing=cur!=null&&android.view.inputmethod.BaseInputConnection.getComposingSpanStart(cur)>=0;
                if(!composing&&!value.contentEquals(cur==null?"":cur)){
                    int selStart=v.edit.getSelectionStart();
                    int selEnd=v.edit.getSelectionEnd();
                    traceInput(v.edit,e.id,"before-setText");
                    v.edit.setText(value);
                    if(focused&&selStart>=0&&selEnd>=0){
                        int cs=Math.min(Math.max(0,selStart),value.length());
                        int ce=Math.min(Math.max(0,selEnd),value.length());
                        v.edit.setSelection(cs,ce);
                    }else{
                        v.edit.setSelection(value.length());
                    }
                    traceInput(v.edit,e.id,"after-setText");
                }
            }
            traceInput(v.edit,e.id,write?"write-sync":"preserve-sync");
        }
        if(v.box!=null)ensureScroll(v,e.scroll_y,e.scroll_x);
        boolean enabled=effectiveEnabled(e);
        v.outer.setEnabled(enabled);
        v.outer.setContentDescription(e.semantic!=null&&!"text".equals(e.semantic.type)?nonEmptyOrNull(e.semantic.label):null);
        boolean own=NativeSemantic.allows(e,0)||v.button!=null;
        View target=v.edit!=null?v.edit:v.outer;boolean click=eventTarget(e,0)!=null;
        NativeSemantic.Link link=NativeSemantic.linkOrNull(e);
        final String externalHref=(!click&&link!=null&&enabled)?NativeSemantic.safeExternalHref(link.href):null;
        boolean externalLink=externalHref!=null;
        if(click){
            target.setOnClickListener(x->{NativeWire.Event event=new NativeWire.Event();event.kind=0;emit(v,event);});
        }else if(externalLink){
            target.setOnClickListener(x->openExternalUri(v,externalHref));
        }else{
            target.setOnClickListener(null);
        }
        target.setClickable(!e.paint.pointer_events_none&&(click||externalLink||v.edit!=null));
        if(v.edit==null)target.setFocusable(own||externalLink||NativeSemantic.allows(e,5)||NativeSemantic.allows(e,6)||NativeSemantic.allows(e,7)||NativeSemantic.allows(e,8));
        target.setLongClickable(e.draggable||v.edit!=null);applyA11y(target,v,e);apply(v);
    }
    private static final class NativeMount {
        final long id;final View view;final LakeportNativeViewFactory factory;final String type;final NativeProperties props;final boolean fresh;boolean transferred;
        NativeMount(long id,View view,LakeportNativeViewFactory factory,String type,NativeProperties props,boolean fresh){this.id=id;this.view=view;this.factory=factory;this.type=type;this.props=props;this.fresh=fresh;}
    }
    private static final class NativeViewBackup {
        final NodeView node;final View nativeView;final LakeportNativeViewFactory factory;final String type;final NativeProperties props;
        final boolean propsMutated;
        NativeViewBackup(NodeView node){this(node,false);}
        NativeViewBackup(NodeView node,boolean propsMutated){this.node=node;this.nativeView=node.nativeView;this.factory=node.nativeFactory;this.type=node.appliedNativeViewType;this.props=node.appliedNativeProps;this.propsMutated=propsMutated;}
        void restore(){
            if(node.nativeView!=null&&node.nativeView!=nativeView)detach(node.nativeView);
            if(propsMutated&&nativeView!=null&&factory!=null&&props!=null){
                try{factory.updateView(nativeView,props);}catch(RuntimeException ignored){}
            }
            node.nativeView=nativeView;node.nativeFactory=factory;node.appliedNativeViewType=type;node.appliedNativeProps=props;
        }
        void disposeReplaced(){
            if(nativeView!=null&&nativeView!=node.nativeView&&factory!=null){detach(nativeView);factory.disposeView(nativeView);}
        }
    }
    /** Factory success is established before the C frame suppresses fallback children. */
    private List<NativeMount> stageNativeViews(){
        List<NativeMount> staged=new ArrayList<>();
        try{
            LakeportPluginRegistry registry=this.pluginRegistry;
            for(ViewMirror.Node rootNode:session.mirror.roots())for(ViewMirror.Node node:session.mirror.preorder(rootNode.id)){
                NativeDocument.Semantic semantic=new NativeDocument.Semantic(node);
                String type=NativeSemantic.nativeViewTypeOrNull(semantic);if(type==null)continue;
                LakeportNativeViewFactory factory=registry.getViewFactory(type);if(factory==null)continue;
                NativeProperties props=NativeSemantic.nativeProperties(semantic);NodeView old=views.get(node.id);
                if(old!=null&&old.nativeView!=null&&old.nativeFactory==factory&&type.equals(old.appliedNativeViewType))staged.add(new NativeMount(node.id,old.nativeView,factory,type,props,false));
                else{View view=factory.createView(ctx,props);if(view!=null)staged.add(new NativeMount(node.id,view,factory,type,props,true));}
            }return staged;
        }catch(RuntimeException failure){discardMounts(staged);throw failure;}
    }
    private static void discardMounts(List<NativeMount> staged){for(NativeMount m:staged)if(m.fresh&&!m.transferred)m.factory.disposeView(m.view);}
    private static void discardAllFreshMounts(List<NativeMount> staged){for(NativeMount m:staged)if(m.fresh){detach(m.view);m.factory.disposeView(m.view);m.transferred=false;}}
    private NodeView ensureStaged(NativeDocument.Element e,Map<Long,NodeView> created,Map<Long,NodeView> replaced){
        String type=("LP_LN_INPUT".equals(e.kind)&&e.children()!=null&&!e.children().isEmpty())?"LP_LN_BOX":e.kind;
        boolean genericButton=NativeSemantic.is(e,NativeSemantic.Kind.BUTTON);
        NodeView v=views.get(e.id);
        if(v!=null&&(!v.type.equals(type)||v.genericButton!=genericButton)){replaced.put(e.id,v);v=null;}
        if(v==null){v=create(e.id,type,genericButton);views.put(e.id,v);created.put(e.id,v);}
        return v;
    }
    private void installMountsStaged(List<NativeMount> staged,Set<Long> keep,List<NativeViewBackup> backups){
        Map<Long,NativeMount> byId=new HashMap<>();for(NativeMount m:staged)byId.put(m.id,m);
        for(Long id:keep){
            NodeView v=views.get(id);if(v==null)continue;
            NativeMount m=byId.get(v.id);
            if(m==null){
                if(v.nativeView!=null){
                    backups.add(new NativeViewBackup(v));
                    detach(v.nativeView);
                    v.nativeView=null;v.nativeFactory=null;v.appliedNativeProps=null;v.appliedNativeViewType=null;
                }
                continue;
            }
            if(v.nativeView!=m.view){
                backups.add(new NativeViewBackup(v));
                if(v.nativeView!=null)detach(v.nativeView);
                m.transferred=true;v.nativeView=m.view;v.nativeFactory=m.factory;v.appliedNativeViewType=m.type;v.appliedNativeProps=m.props;
            }else if(!m.props.equals(v.appliedNativeProps)){
                backups.add(new NativeViewBackup(v,true));
                m.factory.updateView(m.view,m.props);v.appliedNativeProps=m.props;
            }
        }
    }
    private long mediaMask(){
        boolean[] bits={!viewport.print,viewport.print,viewport.reducedMotion,!viewport.reducedMotion,viewport.hoverCapable,!viewport.hoverCapable,viewport.pointer==0,viewport.pointer==1,viewport.pointer==2,viewport.anyHover,!viewport.anyHover,viewport.anyPointer==0,(viewport.anyPointer&1)!=0,(viewport.anyPointer&2)!=0};
        long mask=0;for(int i=0;i<bits.length;i++)if(bits[i])mask|=1L<<i;return mask;
    }
    private final Runnable animationTick=()->guarded(this::relayout);
    public void relayout(){
        if(tornDown)return;if(inRelayout){again=true;return;}if(viewport.widthDp<=0||viewport.heightDp<=0)return;
        inRelayout=true;boolean previousWatch=suppressWatch;suppressWatch=true;
        try{do{
            again=false;long start=System.nanoTime(),generation=session.state.generation;
            List<NativeMount> mounts=stageNativeViews();boolean mountsCommitted=false;
            NativeStyleFrame.Frame candidate=null;NativeDocument candidateDoc=null;NativeCanvasDrawable candidateCanvas=null;
            try{
                if(tornDown||generation!=session.state.generation){again=!tornDown;continue;}
                long[] mountIds=new long[mounts.size()];for(int i=0;i<mountIds.length;i++)mountIds[i]=mounts.get(i).id;
                long[] scrollIds=new long[scrolls.size()];float[] scrollXY=new float[scrolls.size()*2];int index=0;
                for(Map.Entry<Long,float[]> entry:scrolls.entrySet()){scrollIds[index]=entry.getKey();scrollXY[index*2]=entry.getValue()[0];scrollXY[index*2+1]=entry.getValue()[1];index++;}
                Wire2.Epoch epoch=session.hostEpoch;
                NativeStyleFrame.Environment environment=new NativeStyleFrame.Environment(viewport.widthDp,viewport.heightDp,density,viewport.fontScale,viewport.dark,mediaMask(),false,viewport.reducedMotion?NativeStyleFrame.MotionPolicy.AT_REST:NativeStyleFrame.MotionPolicy.LIVE,android.os.SystemClock.uptimeMillis());
                candidate=engine.build(session.mirror,stylesheet,environment,new long[]{epoch.owner,epoch.lifetime,epoch.reload},interaction,scrollIds,scrollXY,mountIds,frame);
                candidateDoc=new NativeDocument(candidate);
                candidateCanvas=new NativeCanvasDrawable(candidateDoc,density);
                if(tornDown||generation!=session.state.generation){again=!tornDown;continue;}
                NativeDocument oldDoc=doc;NativeStyleFrame.Frame oldFrame=frame;
                Map<Long,NodeView> created=new LinkedHashMap<>();
                Map<Long,NodeView> replaced=new LinkedHashMap<>();
                List<NodeView> removedViews=new ArrayList<>();
                List<NativeViewBackup> mountBackups=new ArrayList<>();
                boolean committed=false;
                doc=candidateDoc;frame=candidate;installing=true;
                try{
                    Set<Long> keep=new HashSet<>();
                    for(NativeDocument.Element e:doc.allNodes)if(e!=doc.root&&!e.svg_shape){keep.add(e.id);ensureStaged(e,created,replaced);}
                    for(Long id:new ArrayList<>(views.keySet()))if(!keep.contains(id))removedViews.add(views.get(id));
                    installMountsStaged(mounts,keep,mountBackups);
                    boolean anyGeomDirty=!laidOutOnce;
                    for(Long id:keep){
                        NodeView v=views.get(id);if(v==null)continue;
                        NativeDocument.Element e=doc.element(v.id);
                        sync(v,e,!v.initialized||writeAll||valueWrites.contains(e.id));
                        if(v.updateGeometry(e)){
                            anyGeomDirty=true;
                            v.outer.requestLayout();
                            if(v.box!=null)v.box.requestLayout();
                        }
                    }
                    boolean docBoxDirty=place(docBox,doc.root.hostChildren());
                    boolean overlayDirty=place(overlay,doc.fixedLayer);
                    for(Long id:keep){
                        NodeView v=views.get(id);
                        if(v!=null&&v.box!=null&&place(v.box,v.el.hostChildren())){
                            anyGeomDirty=true;
                            v.box.requestLayout();
                        }
                    }
                    boolean rootGeomDirty=!hasRootGeom
                        ||prevRootW!=doc.root.width||prevRootH!=doc.root.height
                        ||prevRootScrollW!=doc.root.scroll_width||prevRootScrollH!=doc.root.scroll_height;
                    applyScrollbarAndOverscroll(docScroll,false,doc.root);applyScrollbarAndOverscroll(docHorizontal,true,doc.root);
                    for(Long id:keep){NodeView v=views.get(id);if(v!=null)v.initialized=true;}
                    materialized=keep.size();culledSkipped=0;svgShapesSkipped=0;
                    valueWrites.clear();writeAll=false;
                    diagnosticCount=frame.diagnosticCount;unresolvedCssCount=frame.unresolvedCssCount;
                    NativeCanvasDrawable oldCanvas=canvasBackground;root.setBackground(candidateCanvas);canvasBackground=candidateCanvas;candidateCanvas=null;
                    if(oldCanvas!=null)oldCanvas.close();
                    host.documentBackground(doc.canvas.backgroundColor);
                    reportTitleIfChanged(doc.currentTitle);
                    hasRootGeom=true;
                    prevRootW=doc.root.width;prevRootH=doc.root.height;
                    prevRootScrollW=doc.root.scroll_width;prevRootScrollH=doc.root.scroll_height;
                    if(rootGeomDirty||docBoxDirty||overlayDirty||anyGeomDirty){
                        docScroll.restore=true;docHorizontal.restore=true;
                        if(rootGeomDirty||docBoxDirty)docBox.requestLayout();
                        if(overlayDirty)overlay.requestLayout();
                        root.requestLayout();
                    }else{
                        root.invalidate();
                    }
                    laidOutOnce=true;
                    relayouts++;lastRelayoutMicros=(System.nanoTime()-start)/1000;
                    committed=true;
                    mountsCommitted=true;
                }catch(RuntimeException|Error failure){
                    // Atomic rollback: restore oldDoc/oldFrame, discard newly-created views/mounts,
                    // restore replaced views and native-view bindings, and re-sync from oldDoc
                    // without overwriting EditText values or closing oldDoc/oldFrame.
                    doc=oldDoc;frame=oldFrame;
                    for(int i=mountBackups.size()-1;i>=0;i--)mountBackups.get(i).restore();
                    discardAllFreshMounts(mounts);
                    for(Map.Entry<Long,NodeView> entry:created.entrySet()){
                        NodeView nv=entry.getValue();
                        if(views.get(entry.getKey())==nv)views.remove(entry.getKey());
                        dispose(nv);
                    }
                    for(Map.Entry<Long,NodeView> entry:replaced.entrySet())views.put(entry.getKey(),entry.getValue());
                    if(oldDoc!=null){
                        for(NodeView v:views.values()){
                            NativeDocument.Element oldEl=oldDoc.element(v.id);
                            if(oldEl!=null){
                                sync(v,oldEl,false);
                                v.updateGeometry(oldEl);
                            }
                        }
                        place(docBox,oldDoc.root.hostChildren());
                        place(overlay,oldDoc.fixedLayer);
                        for(NodeView v:views.values())if(v.box!=null&&v.el!=null)place(v.box,v.el.hostChildren());
                        applyScrollbarAndOverscroll(docScroll,false,oldDoc.root);
                        applyScrollbarAndOverscroll(docHorizontal,true,oldDoc.root);
                        host.documentBackground(oldDoc.canvas.backgroundColor);
                        reportTitleIfChanged(oldDoc.currentTitle);
                    }
                    throw failure;
                }finally{
                    installing=false;
                    if(committed){
                        for(NodeView v:replaced.values())dispose(v);
                        for(NodeView v:removedViews){views.remove(v.id);dispose(v);}
                        for(NativeViewBackup b:mountBackups)b.disposeReplaced();
                        discardMounts(mounts);
                        if(oldDoc!=null)oldDoc.close();
                        if(oldFrame!=null)oldFrame.close();
                        candidateDoc=null;candidate=null;
                    }
                }
                root.removeCallbacks(animationTick);if(frame.animationsRunning())root.postOnAnimation(animationTick);
            }finally{if(candidateCanvas!=null)candidateCanvas.close();if(candidateDoc!=null)candidateDoc.close();if(candidate!=null)candidate.close();if(!mountsCommitted)discardAllFreshMounts(mounts);}
        }while(again&&!tornDown);}finally{inRelayout=false;suppressWatch=previousWatch;}
    }
    private boolean place(CssBoxViewGroup hostView,List<NativeDocument.Element> children){
        boolean mutated=false;
        int i=0;Object tag=hostView.getTag();
        if(tag instanceof NodeView){NodeView v=(NodeView)tag;View embedded=v.nativeView!=null?v.nativeView:v.imageView;
            if(embedded!=null){if(hostView.getChildCount()==0||hostView.getChildAt(0)!=embedded){detach(embedded);hostView.addView(embedded,0);mutated=true;}i++;}}
        for(NativeDocument.Element e:children){if(!e.laid_out)continue;NodeView v=views.get(e.id);if(v==null)continue;View child=v.outer;
            if(i>=hostView.getChildCount()||hostView.getChildAt(i)!=child){detach(child);hostView.addView(child,Math.min(i,hostView.getChildCount()));mutated=true;}i++;}
        while(hostView.getChildCount()>i){hostView.removeViewAt(hostView.getChildCount()-1);mutated=true;}
        return mutated;
    }
    private static boolean hasRadius(NativePaintStyle s){for(double r:s.paint_facts.radii)if(r>0)return true;return false;}
    private float innerRadiusPx(NativeDocument.Element e){double radius=0;for(double r:e.paint_facts.radii)radius=Math.max(radius,r);return (float)Math.max(0,(radius-Math.max(Math.max(e.pad_left,e.pad_right),Math.max(e.pad_top,e.pad_bottom)))*density);}
    private void apply(NodeView v){
        NativeDocument.Element e=v.el;NativePaintStyle s=e.paint;if(v.box!=null)ensureScroll(v,e.scroll_y,e.scroll_x);
        if(v.vs!=null)applyScrollbarAndOverscroll(v.vs,false,e);
        if(v.hs!=null)applyScrollbarAndOverscroll(v.hs,true,e);
        View target=v.paintTarget(),outer=v.outer;outer.setEnabled(effectiveEnabled(e));
        boolean vis=s.finalVisible();
        outer.setVisibility(!e.laid_out?View.GONE:vis||v.box!=null?View.VISIBLE:View.INVISIBLE);
        NativeBackgroundDrawable background=(vis&&(s.author_paint||"LP_APPEARANCE_NONE".equals(s.appearance)||v.nativeBg==null))?new NativeBackgroundDrawable(doc,e,density,!((doc.canvas.suppressHtmlBackground&&e==doc.canvas.positioningBox)||(doc.canvas.suppressBodyBackground&&e==doc.canvas.source))):null;
        NativeBackgroundDrawable old=v.background;v.background=background;target.setBackground(background!=null?background:(vis?v.nativeBg:null));if(old!=null)old.close();
        if(v.button!=null)v.button.setStateListAnimator(null);
        outer.setAlpha((float)s.finalNumber("opacity"));outer.setPivotX((float)e.paint_facts.transform_origin_x*density);outer.setPivotY((float)e.paint_facts.transform_origin_y*density);
        boolean parentPersp=(e.parent()!=null&&e.parent().paint.has_perspective);
        long tfCount=((Number)s.transform.get("count")).longValue();
        double[] resolvedTf=(tfCount>0||s.backface_hidden||parentPersp)?doc.resolveTransform(e.id):null;
        int tfMode=(resolvedTf!=null&&resolvedTf.length>=24)?(int)Math.round(resolvedTf[16]):0;
        if(tfMode!=0){
            v.customTransform=resolvedTf;
            outer.setTranslationX((float)(e.paint_facts.sticky_dx)*density);outer.setTranslationY((float)(e.paint_facts.sticky_dy)*density);
            outer.setScaleX(1f);outer.setScaleY(1f);outer.setRotation(0f);
        }else{
            v.customTransform=null;
            outer.setTranslationX((float)(s.finalNumber("tx")+e.paint_facts.sticky_dx)*density);outer.setTranslationY((float)(s.finalNumber("ty")+e.paint_facts.sticky_dy)*density);
            outer.setScaleX((float)s.finalNumber("sx"));outer.setScaleY((float)s.finalNumber("sy"));outer.setRotation((float)s.finalNumber("deg"));
        }
        if(v.text!=null)applyText(v);
        if(v.box!=null){
            v.box.setHitTarget(vis&&!s.pointer_events_none&&!e.is_pseudo);syncSvg(v);syncImage(v,s,e);
            if(v.nativeView!=null){
                v.nativeView.setEnabled(e.enabled);
                v.nativeView.setVisibility(vis?View.VISIBLE:View.INVISIBLE);
                v.nativeView.setTranslationZ(0f);
                if(hasRadius(s)){
                    final float radPx=innerRadiusPx(e);
                    v.nativeView.setOutlineProvider(new ViewOutlineProvider(){
                        @Override public void getOutline(View view,Outline outline){
                            int w=view.getWidth(),h=view.getHeight();
                            float r=Math.min(radPx,Math.min(w,h)*0.5f);
                            outline.setRoundRect(0,0,w,h,Math.max(0f,r));
                        }
                    });
                    v.nativeView.setClipToOutline(true);
                }else{
                    v.nativeView.setOutlineProvider(ViewOutlineProvider.BOUNDS);
                    v.nativeView.setClipToOutline(false);
                }
                v.box.setDescendantFocusability(e.enabled?ViewGroup.FOCUS_AFTER_DESCENDANTS:ViewGroup.FOCUS_BLOCK_DESCENDANTS);
                if(!e.enabled)v.nativeView.clearFocus();
            }
            boolean clipNative=v.nativeView!=null&&(e.paint_facts.clip_x||e.paint_facts.clip_y||hasRadius(s));
            v.box.setClipChildren(clipNative);v.box.setClipToPadding(clipNative);target.setClipBounds(null);
        }
        applyPointerIcon(target, s);
    }
    private void applyPointerIcon(View view, NativePaintStyle s) {
        if (Build.VERSION.SDK_INT < 24 || view == null || s == null) return;
        int iconType = pointerIconTypeForCss(s.cursor);
        if (iconType >= 0) view.setPointerIcon(PointerIcon.getSystemIcon(ctx, iconType));
        else view.setPointerIcon(null);
    }
    private static int pointerIconTypeForCss(String cursor) {
        if (cursor == null || "LP_CURSOR_AUTO".equals(cursor)) return -1;
        switch (cursor) {
            case "LP_CURSOR_DEFAULT": return PointerIcon.TYPE_ARROW;
            case "LP_CURSOR_NONE": return PointerIcon.TYPE_NULL;
            case "LP_CURSOR_CONTEXT_MENU": return PointerIcon.TYPE_CONTEXT_MENU;
            case "LP_CURSOR_HELP": return PointerIcon.TYPE_HELP;
            case "LP_CURSOR_POINTER": return PointerIcon.TYPE_HAND;
            case "LP_CURSOR_PROGRESS":
            case "LP_CURSOR_WAIT": return PointerIcon.TYPE_WAIT;
            case "LP_CURSOR_CELL": return PointerIcon.TYPE_CELL;
            case "LP_CURSOR_CROSSHAIR": return PointerIcon.TYPE_CROSSHAIR;
            case "LP_CURSOR_TEXT": return PointerIcon.TYPE_TEXT;
            case "LP_CURSOR_VERTICAL_TEXT": return PointerIcon.TYPE_VERTICAL_TEXT;
            case "LP_CURSOR_ALIAS": return PointerIcon.TYPE_ALIAS;
            case "LP_CURSOR_COPY": return PointerIcon.TYPE_COPY;
            case "LP_CURSOR_MOVE":
            case "LP_CURSOR_ALL_SCROLL": return PointerIcon.TYPE_ALL_SCROLL;
            case "LP_CURSOR_NO_DROP":
            case "LP_CURSOR_NOT_ALLOWED": return PointerIcon.TYPE_NO_DROP;
            case "LP_CURSOR_GRAB": return PointerIcon.TYPE_GRAB;
            case "LP_CURSOR_GRABBING": return PointerIcon.TYPE_GRABBING;
            case "LP_CURSOR_COL_RESIZE":
            case "LP_CURSOR_E_RESIZE":
            case "LP_CURSOR_W_RESIZE":
            case "LP_CURSOR_EW_RESIZE": return PointerIcon.TYPE_HORIZONTAL_DOUBLE_ARROW;
            case "LP_CURSOR_ROW_RESIZE":
            case "LP_CURSOR_N_RESIZE":
            case "LP_CURSOR_S_RESIZE":
            case "LP_CURSOR_NS_RESIZE": return PointerIcon.TYPE_VERTICAL_DOUBLE_ARROW;
            case "LP_CURSOR_NE_RESIZE":
            case "LP_CURSOR_SW_RESIZE":
            case "LP_CURSOR_NESW_RESIZE": return PointerIcon.TYPE_TOP_RIGHT_DIAGONAL_DOUBLE_ARROW;
            case "LP_CURSOR_NW_RESIZE":
            case "LP_CURSOR_SE_RESIZE":
            case "LP_CURSOR_NWSE_RESIZE": return PointerIcon.TYPE_TOP_LEFT_DIAGONAL_DOUBLE_ARROW;
            case "LP_CURSOR_ZOOM_IN": return PointerIcon.TYPE_ZOOM_IN;
            case "LP_CURSOR_ZOOM_OUT": return PointerIcon.TYPE_ZOOM_OUT;
            default: return -1;
        }
    }
    private void ensureScroll(NodeView v,boolean y,boolean x){
        if((v.vs!=null)==y&&(v.hs!=null)==x){if(v.vs!=null)((FrameScrollView)v.vs).restore=true;if(v.hs!=null)((FrameHorizontalScrollView)v.hs).restore=true;return;}View old=v.outer;detach(old);detach(v.box);if(v.hs!=null)detach(v.hs);v.vs=null;v.hs=null;
        View content=v.box;
        if(x){HorizontalScrollView s=new FrameHorizontalScrollView(v);s.setFillViewport(false);s.setClipChildren(false);s.setTag(v);s.addView(content);s.setOnScrollChangeListener((a,sx,sy,ox,oy)->scrolled(v,v.id,sx,sy,ox,oy));v.hs=s;content=s;}
        if(y){ScrollView s=new FrameScrollView(v);s.setFillViewport(false);s.setClipChildren(false);s.setNestedScrollingEnabled(true);s.setTag(v);s.addView(content,new android.widget.FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT,ViewGroup.LayoutParams.WRAP_CONTENT));s.setOnScrollChangeListener((a,sx,sy,ox,oy)->scrolled(v,v.id,sx,sy,ox,oy));v.vs=s;content=s;}
        v.outer=content;content.setTag(v);
        if(old!=content){
            old.setBackground(null);
            old.setAccessibilityDelegate(null);
            old.setContentDescription(null);
            old.setTag(TAG_TEST_ID,null);
            old.setOnClickListener(null);
            old.setClickable(false);
            if(content!=v.box){
                v.box.setAccessibilityDelegate(null);
                v.box.setContentDescription(null);
                v.box.setTag(TAG_TEST_ID,null);
                v.box.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
            }
            content.setAccessibilityDelegate(new View.AccessibilityDelegate(){
                @Override public void onInitializeAccessibilityNodeInfo(View host,android.view.accessibility.AccessibilityNodeInfo info){
                    super.onInitializeAccessibilityNodeInfo(host,info);
                    if(v.el!=null)populateA11yInfo(info,v.el,v.genericButton,ctx!=null?ctx.getPackageName():null);
                }
            });
        }
        // Widgets remain the same objects when only overflow changes.
    }
    private void scrolled(NodeView v,long id,int sx,int sy,int oldX,int oldY){
        if(restoringScroll||installing||tornDown||(v!=null&&(!v.live||!current(v.binding))))return;float x=v==null?docHorizontal.getScrollX()/density:v.hs!=null?v.hs.getScrollX()/density:sx/density;
        float y=v==null?docScroll.getScrollY()/density:v.vs!=null?v.vs.getScrollY()/density:sy/density;
        scrolls.put(id,new float[]{x,y});postRestyle();if(v!=null)emit(v,SemanticEvents.scroll(x,y,(sx-oldX)/density,(sy-oldY)/density));
    }
    private void syncSvg(NodeView v){
        NativeDocument.Element e=v.el;
        if(!e.svg_container){if(v.svg!=null){v.box.setForeground(null);v.svg=null;}return;}
        SvgModel.Drawing drawing=SvgModel.resolveTree(e);if(drawing==null)return;svgShapesSkipped+=drawing.skipped;
        if(v.svg==null){v.svg=new SvgDrawable();v.box.setForeground(v.svg);}
        v.svg.set(drawing,density,(float)e.pad_left,(float)e.pad_top,(float)Math.max(0,e.width-e.pad_left-e.pad_right),(float)Math.max(0,e.height-e.pad_top-e.pad_bottom),e.paint.finalVisible());
    }
    private void applyImageObjectFitMatrix(ImageView iv, NativePaintStyle cs, String attrFit) {
        String effectiveFit = cs.object_fit_set ? cssObjectFitName(cs.object_fit) : attrFit;
        Drawable d = iv.getDrawable();
        int vw = iv.getWidth(), vh = iv.getHeight();
        int iw = d != null ? d.getIntrinsicWidth() : 0;
        int ih = d != null ? d.getIntrinsicHeight() : 0;
        if (iw <= 0 || ih <= 0 || vw <= 0 || vh <= 0) {
            ImageView.ScaleType st = LakeportImageLoader.scaleTypeForFit(effectiveFit);
            if (iv.getScaleType() != st) iv.setScaleType(st);
            return;
        }
        float dw = (float) vw, dh = (float) vh, fw = (float) iw, fh = (float) ih;
        float sx, sy;
        String fit = effectiveFit != null ? effectiveFit.trim().toLowerCase(java.util.Locale.ROOT) : "fill";
        switch (fit) {
            case "contain": {
                float sc = Math.min(dw / fw, dh / fh);
                sx = sc; sy = sc;
                break;
            }
            case "cover": {
                float sc = Math.max(dw / fw, dh / fh);
                sx = sc; sy = sc;
                break;
            }
            case "none": {
                sx = density; sy = density;
                break;
            }
            case "scale-down":
            case "scaledown": {
                float contain = Math.min(dw / fw, dh / fh);
                float sc = Math.min(density, contain);
                sx = sc; sy = sc;
                break;
            }
            case "fill":
            default: {
                sx = dw / fw; sy = dh / fh;
                break;
            }
        }
        float rw = fw * sx, rh = fh * sy;
        NativeFrameSnapshot.Record pos = cs.object_position;
        NativeFrameSnapshot.Record pxRec = (NativeFrameSnapshot.Record) pos.get("x");
        NativeFrameSnapshot.Record pyRec = (NativeFrameSnapshot.Record) pos.get("y");
        double posXPx = ((Number) pxRec.get("px")).doubleValue() * density;
        double posXPct = ((Number) pxRec.get("pct")).doubleValue() * 0.01;
        boolean fromRight = (Boolean) pos.get("from_right");
        double posYPx = ((Number) pyRec.get("px")).doubleValue() * density;
        double posYPct = ((Number) pyRec.get("pct")).doubleValue() * 0.01;
        boolean fromBottom = (Boolean) pos.get("from_bottom");
        float ox = (float) (fromRight ? ((dw - rw) - ((dw - rw) * posXPct + posXPx)) : ((dw - rw) * posXPct + posXPx));
        float oy = (float) (fromBottom ? ((dh - rh) - ((dh - rh) * posYPct + posYPx)) : ((dh - rh) * posYPct + posYPx));
        if (iv.getScaleType() != ImageView.ScaleType.MATRIX) iv.setScaleType(ImageView.ScaleType.MATRIX);
        Matrix m = new Matrix();
        m.setScale(sx, sy);
        m.postTranslate(ox, oy);
        iv.setImageMatrix(m);
    }
    private static String cssObjectFitName(String fit) {
        if ("LP_OBJ_FIT_CONTAIN".equals(fit)) return "contain";
        if ("LP_OBJ_FIT_COVER".equals(fit)) return "cover";
        if ("LP_OBJ_FIT_NONE".equals(fit)) return "none";
        if ("LP_OBJ_FIT_SCALE_DOWN".equals(fit)) return "scale-down";
        return "fill";
    }
    private void syncImage(final NodeView v, final NativePaintStyle cs, NativeDocument.Element ln) {
        boolean isImg = v.el != null && v.nativeView == null && (ln == null || !ln.svg_container)
                && NativeSemantic.is(v.el,NativeSemantic.Kind.IMAGE);
        String rawSrc = isImg ? NativeSemantic.image(v.el).src : null;
        final String src = rawSrc != null ? rawSrc.trim() : "";
        if (!isImg || src.isEmpty()) {
            if (v.imageView != null) {
                v.imgToken++;
                LakeportImageLoader.stopAnimatedIfNeeded(v.imageView.getDrawable());
                v.imageView.setImageDrawable(null);
                v.appliedImgSrc = null;
                if (!isImg) {
                    detach(v.imageView);
                    v.imageView = null;
                }
            }
            return;
        }
        if (v.imageView == null) {
            v.imageView = new ImageView(ctx);
            v.imageView.setClickable(false);
            v.imageView.setFocusable(false);
            final ImageView createdIv = v.imageView;
            createdIv.addOnLayoutChangeListener((view, l, t, r, b, ol, ot, or_, ob) -> {
                if (v.el != null && v.imageView == createdIv && (r - l != or_ - ol || b - t != ob - ot)) {
                    String f = NativeSemantic.is(v.el, NativeSemantic.Kind.IMAGE)
                            ? NativeSemantic.image(v.el).fit.name().toLowerCase(java.util.Locale.ROOT).replace('_', '-')
                            : "fill";
                    applyImageObjectFitMatrix(createdIv, v.el.paint, f);
                }
            });
        }
        v.imageView.setVisibility(cs.finalVisible() ? View.VISIBLE : View.INVISIBLE);
        v.imageView.setEnabled(v.el.enabled);
        final String attrFit = NativeSemantic.image(v.el).fit.name().toLowerCase(java.util.Locale.ROOT).replace('_','-');
        applyImageObjectFitMatrix(v.imageView, cs, attrFit);
        String alt = NativeSemantic.image(v.el).alt;
        v.imageView.setContentDescription(alt);
        v.imageView.setImportantForAccessibility(alt != null && !alt.isEmpty()
                ? View.IMPORTANT_FOR_ACCESSIBILITY_YES : View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        if (hasRadius(cs) && ln != null) {
            final float radPx = innerRadiusPx(ln);
            v.imageView.setOutlineProvider(new ViewOutlineProvider() {
                @Override
                public void getOutline(View view, Outline outline) {
                    int w = view.getWidth(), h = view.getHeight();
                    float r = Math.min(radPx, Math.min(w, h) * 0.5f);
                    outline.setRoundRect(0, 0, w, h, Math.max(0f, r));
                }
            });
            v.imageView.setClipToOutline(true);
        } else {
            v.imageView.setOutlineProvider(ViewOutlineProvider.BOUNDS);
            v.imageView.setClipToOutline(false);
        }
        final boolean applyExif = v.el == null || v.el.paint == null || v.el.paint.imageApplyExif();
        final boolean pixelated = v.el != null && v.el.paint != null && v.el.paint.imagePixelated();
        final String loadKey = applyExif ? src : ("noexif:" + src);
        if (!loadKey.equals(v.appliedImgSrc)) {
            v.appliedImgSrc = loadKey;
            final int token = ++v.imgToken;
            final ImageView iv = v.imageView;
            LakeportImageLoader.stopAnimatedIfNeeded(iv.getDrawable());
            iv.setImageDrawable(null);
            LakeportImageLoader.getInstance().load(ctx, src, applyExif, new LakeportImageLoader.Callback() {
                @Override
                public void onLoaded(Bitmap bitmap, Drawable drawable) {
                    if (v.imgToken != token || v.imageView != iv) {
                        LakeportImageLoader.stopAnimatedIfNeeded(drawable);
                        return;
                    }
                    LakeportImageLoader.stopAnimatedIfNeeded(iv.getDrawable());
                    if (drawable != null) {
                        drawable.setFilterBitmap(!pixelated);
                        iv.setImageDrawable(drawable);
                        LakeportImageLoader.startAnimatedIfNeeded(drawable);
                    } else if (bitmap != null) {
                        android.graphics.drawable.BitmapDrawable bd = new android.graphics.drawable.BitmapDrawable(ctx.getResources(), bitmap);
                        bd.setFilterBitmap(!pixelated);
                        iv.setImageDrawable(bd);
                    }
                    if (v.el != null) applyImageObjectFitMatrix(iv, v.el.paint, attrFit);
                }

                @Override
                public void onError(String reason) {
                    if (v.imgToken != token || v.imageView != iv) return;
                    LakeportImageLoader.stopAnimatedIfNeeded(iv.getDrawable());
                    iv.setImageDrawable(null);
                }
            });
        } else if (v.imageView.getDrawable() != null) {
            v.imageView.getDrawable().setFilterBitmap(!pixelated);
        }
    }


    private void configureTextPaint(TextPaint p,NativePaintStyle s){
        dev.lakeport.runtime.layout.AndroidFontEnvironment.ResolvedFont rf=measurements.fonts().resolveFont(s.font_family,Math.toIntExact(s.font_weight),s.italic,0x20);
        float adjFont=(rf.face!=null)?Math.max(0.1f,(float)s.typography.font_css_px*rf.face.sizeAdjust):(float)s.typography.font_css_px;
        p.setTypeface(rf.typeface);
        p.setFakeBoldText(s.font_weight>=600L&&rf.typeface!=null&&!rf.typeface.isBold()&&s.allowsSyntheticWeight());
        p.setTextSkewX(s.italic&&rf.typeface!=null&&!rf.typeface.isItalic()&&s.allowsSyntheticStyle()?-0.25f:0f);
        p.setTextSize(adjFont*density);p.setLetterSpacing((float)(s.letter_spacing/adjFont));p.setColor(s.color);
        p.setFontFeatureSettings(dev.lakeport.runtime.layout.AndroidFrameMeasurements.mergeOpenTypeList(rf.face!=null?rf.face.features:null,s.formattedFontFeatures()));
        if(Build.VERSION.SDK_INT>=26){p.setFontVariationSettings(dev.lakeport.runtime.layout.AndroidFrameMeasurements.mergeOpenTypeList(rf.face!=null?rf.face.variations:null,s.formattedFontVariations()));}
    }
    private android.graphics.Typeface resolvePaletteTypeface(NodeView v, dev.lakeport.runtime.layout.AndroidFontEnvironment.ResolvedFont rf, NativePaintStyle s) {
        android.graphics.Typeface tf = rf.typeface;
        if (s != null && s.font_palette_spec != null && rf.face != null && rf.face.rawSfnt != null && v != null && v.binding != null && v.el != null) {
            Object kindObj = s.font_palette_spec.get("kind");
            if (kindObj != null && !"LP_FONT_PALETTE_NORMAL".equals(kindObj.toString())) {
                Object hashObj = s.font_palette_spec.get("hash");
                long palHash = (hashObj instanceof Number) ? ((Number) hashObj).longValue() : 0L;
                android.graphics.Typeface cached = measurements.fonts().getCachedPaletteTypeface(rf.face, palHash);
                if (cached != null) return cached;
                byte[] patched = v.binding.patchFontPalette(v.el.id, rf.face.rawSfnt);
                if (patched != null) {
                    android.graphics.Typeface ptf = measurements.fonts().putPaletteTypeface(rf.face, palHash, patched);
                    if (ptf != null) return ptf;
                }
            }
        }
        return tf;
    }
    private void applyText(NodeView v){
        NativeDocument.Element e=v.el;NativePaintStyle s=e.paint;TextView tv=v.text;
        dev.lakeport.runtime.layout.AndroidFontEnvironment.ResolvedFont rf=measurements.fonts().resolveFont(s.font_family,Math.toIntExact(s.font_weight),s.italic,0x20);
        android.graphics.Typeface effectiveTf=resolvePaletteTypeface(v,rf,s);
        float adjFont=(rf.face!=null)?Math.max(0.1f,(float)s.typography.font_css_px*rf.face.sizeAdjust):(float)s.typography.font_css_px;
        tv.setTextColor(s.finalColor("color"));tv.setTextSize(TypedValue.COMPLEX_UNIT_PX,adjFont*density);
        tv.setTypeface(effectiveTf);
        float fsaScale=s.computeFontSizeAdjustScale(tv.getPaint(),adjFont*density);
        if(Math.abs(fsaScale-1.0f)>1e-4f){
            adjFont=Math.max(0.1f,adjFont*fsaScale);
            tv.setTextSize(TypedValue.COMPLEX_UNIT_PX,adjFont*density);
        }
        if(s.lang!=null&&!s.lang.isEmpty()){
            tv.setTextLocale(java.util.Locale.forLanguageTag(s.lang));
        }
        if("LP_UBIDI_PLAINTEXT".equals(s.unicode_bidi)){
            tv.setTextDirection(View.TEXT_DIRECTION_FIRST_STRONG);
        }else if(s.direction_rtl){
            tv.setTextDirection(View.TEXT_DIRECTION_RTL);
        }else{
            tv.setTextDirection(View.TEXT_DIRECTION_LTR);
        }
        tv.getPaint().setFakeBoldText(s.font_weight>=600L&&effectiveTf!=null&&!effectiveTf.isBold()&&s.allowsSyntheticWeight());
        tv.getPaint().setTextSkewX(s.italic&&effectiveTf!=null&&!effectiveTf.isItalic()&&s.allowsSyntheticStyle()?-0.25f:0f);
        tv.setFontFeatureSettings(dev.lakeport.runtime.layout.AndroidFrameMeasurements.mergeOpenTypeList(rf.face!=null?rf.face.features:null,s.formattedFontFeatures()));
        if(Build.VERSION.SDK_INT>=26){tv.setFontVariationSettings(dev.lakeport.runtime.layout.AndroidFrameMeasurements.mergeOpenTypeList(rf.face!=null?rf.face.variations:null,s.formattedFontVariations()));}
        tv.setIncludeFontPadding(false);tv.setLetterSpacing((float)(s.letter_spacing/adjFont));
        Paint.FontMetrics fm=tv.getPaint().getFontMetrics();tv.setLineSpacing((float)s.typography.line_height_css_px*density-(fm.descent-fm.ascent),1);
        tv.setBreakStrategy(Layout.BREAK_STRATEGY_SIMPLE);
        tv.setHyphenationFrequency("LP_HYPHENS_AUTO".equals(s.hyphens)?Layout.HYPHENATION_FREQUENCY_NORMAL:Layout.HYPHENATION_FREQUENCY_NONE);
        if(Build.VERSION.SDK_INT>=33){
            int lbStyle="LP_LINE_BREAK_LOOSE".equals(s.line_break)?LineBreakConfig.LINE_BREAK_STYLE_LOOSE
                    :"LP_LINE_BREAK_NORMAL".equals(s.line_break)?LineBreakConfig.LINE_BREAK_STYLE_NORMAL
                    :"LP_LINE_BREAK_STRICT".equals(s.line_break)?LineBreakConfig.LINE_BREAK_STYLE_STRICT
                    :LineBreakConfig.LINE_BREAK_STYLE_NONE;
            tv.setLineBreakStyle(lbStyle);
        }
        if(v.edit==null&&v.button==null){
            boolean selectable="LP_USER_SELECT_TEXT".equals(s.user_select)||"LP_USER_SELECT_ALL".equals(s.user_select);
            if(tv.isTextSelectable()!=selectable)tv.setTextIsSelectable(selectable);
        }
        int flags=tv.getPaintFlags()&~(Paint.UNDERLINE_TEXT_FLAG|Paint.STRIKE_THRU_TEXT_FLAG);
        if(v.edit!=null){
            if((s.decorations_in_effect&1)!=0)flags|=Paint.UNDERLINE_TEXT_FLAG;
            if((s.decorations_in_effect&2)!=0)flags|=Paint.STRIKE_THRU_TEXT_FLAG;
        }
        tv.setPaintFlags(flags);
        String normTa=s.resolvedTextAlign();
        int gravity="LP_TA_CENTER".equals(normTa)?Gravity.CENTER_HORIZONTAL:"LP_TA_RIGHT".equals(normTa)?Gravity.RIGHT:Gravity.LEFT;
        tv.setGravity(gravity|((v.button!=null||(v.edit!=null&&!e.multiline))?Gravity.CENTER_VERTICAL:Gravity.TOP));
        if(v.edit!=null){
            if(Build.VERSION.SDK_INT>=29){
                Drawable cursorDrawable=v.edit.getTextCursorDrawable();
                if(cursorDrawable!=null){
                    int ccol=s.resolveCaretColor();
                    if(!"LP_COLOR_MODE_AUTO".equals(s.caret_color_mode)){
                        cursorDrawable.setColorFilter(new BlendModeColorFilter(ccol,BlendMode.SRC_IN));
                    }else{
                        cursorDrawable.clearColorFilter();
                    }
                }
            }
            if(e.selectionPaint!=null&&e.selectionPaint.author_bg){
                v.edit.setHighlightColor(e.selectionPaint.background_color);
            }else if(s.hasAccentColor()){
                int acc=s.resolveAccentColor();
                v.edit.setHighlightColor((acc&0x00ffffff)|0x55000000);
            }
            String inType=NativeSemantic.inputType(e);
            String autoComplete=NativeSemantic.inputAutoComplete(e);
            String autoCorrect=NativeSemantic.attr(e,"autocorrect");
            String spellCheck=NativeSemantic.attr(e,"spellcheck");
            String submitMode=NativeSemantic.attr(e,"enterkeyhint");
            String cfgKey=e.multiline+"|"+inType+"|"+autoComplete+"|"+autoCorrect+"|"+spellCheck+"|"+submitMode;
            if(!cfgKey.equals(v.inputConfigKey)){
                int it;
                if("password".equalsIgnoreCase(inType)){
                    it=InputType.TYPE_CLASS_TEXT|InputType.TYPE_TEXT_VARIATION_PASSWORD|InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS;
                }else if("email".equalsIgnoreCase(inType)){
                    it=InputType.TYPE_CLASS_TEXT|InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS;
                }else if("number".equalsIgnoreCase(inType)){
                    it=InputType.TYPE_CLASS_NUMBER|InputType.TYPE_NUMBER_FLAG_DECIMAL|InputType.TYPE_NUMBER_FLAG_SIGNED;
                }else if("tel".equalsIgnoreCase(inType)){
                    it=InputType.TYPE_CLASS_PHONE;
                }else if("url".equalsIgnoreCase(inType)){
                    it=InputType.TYPE_CLASS_TEXT|InputType.TYPE_TEXT_VARIATION_URI;
                }else{
                    it=InputType.TYPE_CLASS_TEXT|InputType.TYPE_TEXT_FLAG_CAP_SENTENCES;
                }
                if(e.multiline)it|=InputType.TYPE_TEXT_FLAG_MULTI_LINE;
                boolean noCorrect="off".equalsIgnoreCase(autoCorrect)||"false".equalsIgnoreCase(autoCorrect)
                        ||"false".equalsIgnoreCase(spellCheck)||"off".equalsIgnoreCase(spellCheck);
                if((it&InputType.TYPE_MASK_CLASS)==InputType.TYPE_CLASS_TEXT){
                    if(noCorrect)it|=InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS;
                    else if(!"password".equalsIgnoreCase(inType))it|=InputType.TYPE_TEXT_FLAG_AUTO_CORRECT;
                }
                android.graphics.Typeface prevTf=v.edit.getTypeface();
                v.edit.setInputType(it);
                if(prevTf!=null)v.edit.setTypeface(prevTf);
                v.edit.setSingleLine(!e.multiline);
                if(!e.multiline){
                    int imeAction="search".equalsIgnoreCase(inType)||"search".equalsIgnoreCase(submitMode)?EditorInfo.IME_ACTION_SEARCH
                            :"send".equalsIgnoreCase(submitMode)?EditorInfo.IME_ACTION_SEND
                            :"go".equalsIgnoreCase(submitMode)?EditorInfo.IME_ACTION_GO
                            :"next".equalsIgnoreCase(submitMode)?EditorInfo.IME_ACTION_NEXT
                            :EditorInfo.IME_ACTION_DONE;
                    v.edit.setImeOptions(imeAction|EditorInfo.IME_FLAG_NO_EXTRACT_UI);
                }else{
                    v.edit.setImeOptions(EditorInfo.IME_FLAG_NO_EXTRACT_UI);
                }
                if(Build.VERSION.SDK_INT>=26){
                    String hintKey=autoComplete!=null?autoComplete.trim().toLowerCase(java.util.Locale.ROOT):"";
                    String autofillHint=null;
                    if("off".equals(hintKey)){
                        v.edit.setImportantForAutofill(View.IMPORTANT_FOR_AUTOFILL_NO);
                    }else{
                        if("email".equals(hintKey)||"email".equalsIgnoreCase(inType))autofillHint=View.AUTOFILL_HINT_EMAIL_ADDRESS;
                        else if("username".equals(hintKey))autofillHint=View.AUTOFILL_HINT_USERNAME;
                        else if("current-password".equals(hintKey)||"new-password".equals(hintKey)||"password".equalsIgnoreCase(inType))autofillHint=View.AUTOFILL_HINT_PASSWORD;
                        else if("tel".equals(hintKey)||"tel".equalsIgnoreCase(inType))autofillHint=View.AUTOFILL_HINT_PHONE;
                        else if("name".equals(hintKey))autofillHint=View.AUTOFILL_HINT_NAME;
                        else if("postal-code".equals(hintKey))autofillHint=View.AUTOFILL_HINT_POSTAL_CODE;
                        else if("street-address".equals(hintKey))autofillHint=View.AUTOFILL_HINT_POSTAL_ADDRESS;
                        else if("cc-number".equals(hintKey))autofillHint=View.AUTOFILL_HINT_CREDIT_CARD_NUMBER;
                        if(autofillHint!=null){
                            v.edit.setImportantForAutofill(View.IMPORTANT_FOR_AUTOFILL_YES);
                            v.edit.setAutofillHints(autofillHint);
                        }else{
                            v.edit.setImportantForAutofill(View.IMPORTANT_FOR_AUTOFILL_AUTO);
                        }
                    }
                }
                v.multilineApplied=e.multiline;
                v.inputConfigKey=cfgKey;
            }
            float errBaseFs=(float)s.typography.font_css_px;
            if(!(errBaseFs>0f)||!Float.isFinite(errBaseFs))errBaseFs=16f;
            float errFontPx=errBaseFs*0.8125f*density;
            dev.lakeport.runtime.layout.AndroidFontEnvironment.ResolvedFont erf=measurements.fonts().resolveFont(s.font_family,400,false,0x20);
            v.error.setTextColor(0xffdc2626);v.error.setTypeface(erf.typeface);v.error.setTextSize(TypedValue.COMPLEX_UNIT_PX,errFontPx);v.error.setIncludeFontPadding(false);
            Paint.FontMetrics efm=v.error.getPaint().getFontMetrics();
            v.error.setLineSpacing(errFontPx*1.3f-(efm.descent-efm.ascent),1f);
            v.error.setBreakStrategy(Layout.BREAK_STRATEGY_SIMPLE);
            v.error.setPadding(0,px(3),0,0);
            NativePaintStyle hint=e.placeholderPaint;
            SpannableString value=new SpannableString(e.placeholder_display_text);
            int baseHintColor=(s.finalColor("color")&0x00ffffff)|0x88000000;
            int hintColor=baseHintColor;
            if(hint!=null){
                int rawC=hint.author_color?hint.color:baseHintColor;
                double op=Math.max(0.0,Math.min(1.0,hint.opacity));
                int a=(int)Math.round(((rawC>>>24)&255)*op);
                hintColor=(rawC&0x00ffffff)|(a<<24);
                if(value.length()>0){
                    value.setSpan(new MetricAffectingSpan(){
                        @Override public void updateDrawState(TextPaint p){configureTextPaint(p,hint);}
                        @Override public void updateMeasureState(TextPaint p){configureTextPaint(p,hint);}
                    },0,value.length(),Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
                    if(hint.author_bg){
                        int rawBg=hint.background_color;
                        int bgA=(int)Math.round(((rawBg>>>24)&255)*op);
                        int bgC=(rawBg&0x00ffffff)|(bgA<<24);
                        if(bgA>0)value.setSpan(new BackgroundColorSpan(bgC),0,value.length(),Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
                    }
                }
            }
            v.edit.setHintTextColor(hintColor);v.edit.setHint(value);
        }else{
            boolean nowrap="LP_WS_NOWRAP".equals(s.white_space)||"LP_WS_PRE".equals(s.white_space);
            long effClamp=e.paint_facts.effective_line_clamp>0?e.paint_facts.effective_line_clamp:s.line_clamp;
            tv.setSingleLine(false);tv.setMaxLines(effClamp>0?Math.toIntExact(effClamp):nowrap?1:Integer.MAX_VALUE);
            tv.setHorizontallyScrolling(nowrap&&!s.text_overflow_ellipsis&&effClamp==0);tv.setEllipsize(s.text_overflow_ellipsis||effClamp>0?TextUtils.TruncateAt.END:null);
            boolean preserveTabs="LP_WS_PRE".equals(s.white_space)||"LP_WS_PRE_WRAP".equals(s.white_space)
                    ||"LP_WSC_PRESERVE".equals(s.white_space_collapse)
                    ||"LP_WSC_PRESERVE_SPACES".equals(s.white_space_collapse)
                    ||"LP_WSC_BREAK_SPACES".equals(s.white_space_collapse);
            String effDisplay="LP_LINE_BREAK_AUTO".equals(s.line_break)
                    ?e.display_text
                    :dev.lakeport.runtime.layout.AndroidFrameMeasurements.prepareLineBreak(e.display_text,s.line_break);
            boolean hasTab=effDisplay.indexOf('\t')>=0;
            double contentW=Math.max(0.0,e.width-e.pad_left-e.pad_right);
            float indentCss=(float)s.resolveTextIndentCssPx(contentW);
            float posIndent=indentCss>1e-4f?indentCss:0f;
            boolean hasUR=rf.hasUnicodeRange;
            String shownKey=(hasTab||s.word_spacing!=0||posIndent>0f||hasUR)
                    ?(effDisplay+"\u0000"+s.tab_size+":"+s.tab_size_is_length+":"+preserveTabs+":"+s.word_spacing+":"+s.letter_spacing+":"+s.typography.font_css_px+":"+posIndent+":"+hasUR+":"+s.font_family+":"+s.font_weight+":"+s.italic)
                    :effDisplay;
            if(!shownKey.equals(v.shown)){
                v.shown=shownKey;
                CharSequence rendered=(hasTab||s.word_spacing!=0||posIndent>0f||hasUR)
                        ?dev.lakeport.runtime.layout.AndroidFrameMeasurements.shapeTextWithFontFaces(
                                effDisplay,tv.getPaint(),density,(float)s.word_spacing,
                                (float)s.tab_size,s.tab_size_is_length,preserveTabs,posIndent,
                                measurements.fonts(),s.font_family,(float)s.typography.font_css_px,
                                Math.toIntExact(s.font_weight),s.italic,
                                s.formattedFontFeatures(),s.formattedFontVariations())
                        :effDisplay;
                tv.setText(rendered);
            }
            if((s.decorations_in_effect&7L)!=0||s.text_shadow_count>0||indentCss<-1e-4f||e.selection_end>e.selection_start||s.hasTextEmphasis()||s.hasCustomTextAlignLast())tv.invalidate();
            if(Build.VERSION.SDK_INT>=28)tv.setAccessibilityHeading(s.tag_kind>=8&&s.tag_kind<=10);
        }
        int leading=v.edit==null&&v.button==null?px(Math.max(0,s.typography.half_leading_css_px)):0;
        int padL=px(e.abs_x+e.pad_left)-px(e.abs_x),padR=px(e.abs_x+e.width)-px(e.abs_x+e.width-e.pad_right);
        if(v.edit==null&&e.paint_facts.text_wrap_width>0.5){
            double contentW=Math.max(0,e.width-e.pad_left-e.pad_right);
            if(e.paint_facts.text_wrap_width<contentW-0.125){
                double slack=contentW-e.paint_facts.text_wrap_width;
                if("LP_TA_CENTER".equals(normTa)){int half=px(slack*0.5);padL+=half;padR+=px(slack)-half;}
                else if("LP_TA_RIGHT".equals(normTa)){padL+=px(slack);}
                else{padR+=px(slack);}
            }
        }
        tv.setPadding(padL,px(e.abs_y+e.pad_top)-px(e.abs_y)+leading,padR,px(e.abs_y+e.height-e.error_height)-px(e.abs_y+e.height-e.error_height-e.pad_bottom));
    }
    private boolean startDrag(NodeView v){
        if(v.binding==null||!current(v.binding))return false;NativeDocument.Element e=v.el;
        while(e!=null&&!e.draggable)e=e.domParent();if(e==null||!e.enabled)return false;endDrag();dragDocument=v.binding.deepSnapshot();dragSource=e;interaction[3]=e.id;
        if(!(v.box!=null?v.box:v.outer).startDragAndDrop(ClipData.newPlainText("lakeport-drag",Long.toString(e.drag_payload_id)),new GhostShadow(v.outer,v.downX,v.downY),dragDocument,0)){endDrag();return false;}postRestyle();return true;
    }
    private void endDrag(){interaction[3]=interaction[4]=-1;dragSource=null;if(dragDocument!=null){dragDocument.close();dragDocument=null;}}
    private boolean onDrag(NodeView v,DragEvent event){
        if(dragDocument==null||event.getLocalState()!=dragDocument)return false;
        if(!current(dragDocument)||!current(v.binding)){endDrag();postRestyle();return false;}
        NativeDocument.Element target=v.el;while(target!=null&&!target.drop_target)target=target.domParent();
        switch(event.getAction()){
            case DragEvent.ACTION_DRAG_STARTED:return target!=null;
            case DragEvent.ACTION_DRAG_ENTERED:interaction[4]=target==null?-1:target.id;postRestyle();return true;
            case DragEvent.ACTION_DRAG_EXITED:interaction[4]=-1;postRestyle();return true;
            case DragEvent.ACTION_DROP:
                if(target==null)return false;long payload=dragSource.drag_payload_id,zone=target.drop_zone_id;endDrag();guarded(()->session.drop(payload,zone));postRestyle();return true;
            case DragEvent.ACTION_DRAG_ENDED:endDrag();postRestyle();return true;
            default:return true;
        }
    }
    static final class GhostShadow extends View.DragShadowBuilder {
        private final int touchX, touchY;

        GhostShadow(View v, float x, float y) {
            super(v);
            touchX = Math.max(0, Math.min(v.getWidth() - 1, Math.round(x)));
            touchY = Math.max(0, Math.min(v.getHeight() - 1, Math.round(y)));
        }

        @Override
        public void onProvideShadowMetrics(android.graphics.Point size, android.graphics.Point touch) {
            View v = getView();
            size.set(Math.max(1, v.getWidth()), Math.max(1, v.getHeight()));
            touch.set(touchX, touchY);
        }

        @Override
        public void onDrawShadow(android.graphics.Canvas c) {
            View v = getView();
            int save = c.saveLayerAlpha(0f, 0f, v.getWidth(), v.getHeight(), Math.round(DragGeometry.GHOST_ALPHA * 255f));
            v.draw(c);
            c.restoreToCount(save);
        }
    }


    private int px(double css){double value=Math.floor(css*density+.5);if(!Double.isFinite(value)||value<Integer.MIN_VALUE||value>Integer.MAX_VALUE)throw new IllegalArgumentException("Android pixel coordinate exceeds integer range");return (int)value;}
    private static int exact(int size){if(size<0||size>0x3fffffff)throw new IllegalArgumentException("Android measure extent");return View.MeasureSpec.makeMeasureSpec(size,View.MeasureSpec.EXACTLY);}
    private boolean scrollMode(NodeView v){return v.vs!=null||v.hs!=null;}
    @Override public void ownSize(CssBoxViewGroup h,int[] out){
        if(doc==null){out[0]=out[1]=0;return;}
        if(h==docBox){out[0]=Math.max(px(viewport.widthDp),doc.root.scroll_x?px(doc.root.scroll_width):0);out[1]=Math.max(px(viewport.heightDp),px(doc.root.scroll_height));return;}
        if(h==overlay){out[0]=px(viewport.widthDp);out[1]=px(viewport.heightDp);return;}
        NodeView v=(NodeView)h.getTag();NativeDocument.Element e=v==null?null:v.el;if(e==null||!e.laid_out){out[0]=out[1]=0;return;}
        NativePaintStyle s=e.paint;double width=e.width,height=e.height;
        if(scrollMode(v)){width=Math.max(width-s.border_left-s.border_right,e.scroll_x?e.scroll_width:0);height=Math.max(height-s.border_top-s.border_bottom,e.scroll_y?e.scroll_height:0);}
        out[0]=px(e.abs_x+width)-px(e.abs_x);out[1]=px(e.abs_y+height)-px(e.abs_y);
    }
    @Override public boolean childRect(CssBoxViewGroup hostView,View child,int[] out){
        NodeView hostNode=hostView.getTag() instanceof NodeView?(NodeView)hostView.getTag():null;
        NativeDocument.Element parent=hostNode==null?null:hostNode.el;double ox=parent==null?0:parent.abs_x,oy=parent==null?0:parent.abs_y;
        if(parent!=null&&scrollMode(hostNode)){ox+=parent.paint.border_left;oy+=parent.paint.border_top;}
        if(hostNode!=null&&(child==hostNode.nativeView||child==hostNode.imageView)){
            out[0]=px(parent.abs_x+parent.pad_left)-px(ox);out[1]=px(parent.abs_y+parent.pad_top)-px(oy);
            out[2]=Math.max(out[0],px(parent.abs_x+parent.width-parent.pad_right)-px(ox));out[3]=Math.max(out[1],px(parent.abs_y+parent.height-parent.pad_bottom)-px(oy));return true;
        }
        if(!(child.getTag() instanceof NodeView))return false;NativeDocument.Element e=((NodeView)child.getTag()).el;if(e==null||!e.laid_out)return false;
        out[0]=px(e.abs_x)-px(ox);out[1]=px(e.abs_y)-px(oy);out[2]=px(e.abs_x+e.width)-px(ox);out[3]=px(e.abs_y+e.height)-px(oy);return true;
    }
    private void reportTitleIfChanged(String title){
        if(!titleReported||!Objects.equals(lastReportedTitle,title)){
            titleReported=true;
            lastReportedTitle=title;
            host.onTitleChanged(title);
        }
    }
    public String currentUrl(){return doc==null?null:doc.currentUrl;}
    public String currentTitle(){return doc==null?null:doc.currentTitle;}
    public boolean canGoBack(){return doc!=null&&doc.canGoBack;}
    public int viewCount(){return views.size();}
    public String describe(){return "views "+views.size()+", relayouts "+relayouts+", last "+lastRelayoutMicros+"us, unresolved CSS "+unresolvedCssCount+", "+viewport;}
}
