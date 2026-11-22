package dev.lakeport.runtime.ui;

import android.graphics.*;
import android.graphics.drawable.Drawable;
import dev.lakeport.runtime.NativeFrameSnapshot;

/** C-selected canvas background. Gradient interpolation stays in the pinned C frame.
 * Prepares fallible raster/bitmap resources before installation or destination painting.
 * Default CSS geometry/repeat only; white is the explicit native surface policy. */
public final class NativeCanvasDrawable extends Drawable implements AutoCloseable {
    private final NativeDocument pin;
    private final int background;
    private final Paint paint=new Paint();
    private Bitmap bitmap;
    private BitmapShader shader;
    private boolean closed;
    private int alpha=255;
    private ColorFilter filter;

    public NativeCanvasDrawable(NativeDocument document,float density) {
        if(!Float.isFinite(density)||density<=0)throw new IllegalArgumentException("canvas density");
        pin=document.deepSnapshot();background=pin.canvas.backgroundColor;
        try {
            NativeDocument.Element source=pin.canvas.source,box=pin.canvas.positioningBox;
            if(box==null)throw new IllegalArgumentException("missing C canvas positioning box");
            if(source!=null&&source.paint.has_gradient&&box.width>0&&box.height>0){
                if(source.paint.precise_gradient==null)throw new IllegalArgumentException("missing C canvas gradient");
                NativeFrameSnapshot.Raster raster=source.paint.precise_gradient.raster(box.width,box.height,density,0,0);
                if(raster.width>0&&raster.height>0){
                    bitmap=NativeRasterBitmap.create(raster);
                    shader=new BitmapShader(bitmap,Shader.TileMode.REPEAT,Shader.TileMode.REPEAT);
                    Matrix matrix=new Matrix();matrix.setScale((float)(density/raster.scale),(float)(density/raster.scale));
                    matrix.postTranslate((float)((box.abs_x+raster.x)*density),(float)((box.abs_y+raster.y)*density));
                    shader.setLocalMatrix(matrix);
                }
            }
        }catch(RuntimeException|Error failure){close();throw failure;}
    }
    @Override public synchronized void draw(Canvas canvas) {
        if(closed||getBounds().isEmpty())return;
        Rect bounds=getBounds();int save=canvas.save();
        try {
            canvas.clipRect(bounds);
            if(alpha!=255)canvas.saveLayerAlpha(new RectF(bounds),alpha);
            paint.reset();paint.setColorFilter(filter);paint.setColor(Color.WHITE);canvas.drawRect(bounds,paint);
            paint.setColor(background);canvas.drawRect(bounds,paint);
            if(shader!=null){paint.setColor(Color.WHITE);paint.setShader(shader);paint.setFilterBitmap(false);canvas.drawRect(bounds,paint);paint.setShader(null);}
        }finally{canvas.restoreToCount(save);}
    }
    @Override public synchronized void close(){
        if(!closed){closed=true;paint.setShader(null);shader=null;if(bitmap!=null){bitmap.recycle();bitmap=null;}pin.close();}
    }
    @Override public void setAlpha(int value){alpha=Math.max(0,Math.min(255,value));invalidateSelf();}
    @Override public void setColorFilter(ColorFilter value){filter=value;invalidateSelf();}
    @Override @SuppressWarnings("deprecation") public int getOpacity(){return PixelFormat.TRANSLUCENT;}
}
