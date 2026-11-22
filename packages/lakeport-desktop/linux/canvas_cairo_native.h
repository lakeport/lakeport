#ifndef LAKEPORT_CANVAS_CAIRO_NATIVE_H
#define LAKEPORT_CANVAS_CAIRO_NATIVE_H
#include <cairo.h>
/* CSS default geometry only. C owns gradient interpolation; Cairo repeats the
 * uploaded image. Prepare all fallible gradient resources before touching the
 * destination. A resource refusal never clears previously rendered pixels. */
static bool lp_cairo_paint_canvas(cairo_t *cr,LpNativeCanvasView view,float width,float height){
    if(!cr||!isfinite(width)||!isfinite(height)||width<0||height<0||cairo_status(cr)!=CAIRO_STATUS_SUCCESS)return false;
    LpPreparedGradient *prepared=NULL;LpGradientRaster raster={0};
    cairo_surface_t *image=NULL;cairo_pattern_t *pattern=NULL;bool ok=false;
    const LpLayoutNode *source=view.source,*box=view.positioning_box;
    if(source&&source->style.has_gradient){
        if(!box||!isfinite(box->width)||!isfinite(box->height))goto done;
        if(box->width>0&&box->height>0){
            LpValueStatus status=lp_gradient_prepare(source->style.precise_gradient,box->width,box->height,&prepared);
            if(status!=LP_VALUE_OK)goto done;
            if(lp_gradient_raster(prepared,1,0,0,&raster)!=LP_VALUE_OK)goto done;
            if(raster.width>INT_MAX||raster.height>INT_MAX||raster.stride>INT_MAX)goto done;
            image=cairo_image_surface_create_for_data((unsigned char*)raster.pixels,CAIRO_FORMAT_ARGB32,(int)raster.width,(int)raster.height,(int)raster.stride);
            if(cairo_surface_status(image)!=CAIRO_STATUS_SUCCESS)goto done;
            pattern=cairo_pattern_create_for_surface(image);
            if(cairo_pattern_status(pattern)!=CAIRO_STATUS_SUCCESS)goto done;
            cairo_pattern_set_extend(pattern,CAIRO_EXTEND_REPEAT);
            cairo_pattern_set_filter(pattern,CAIRO_FILTER_NEAREST);
            cairo_matrix_t matrix;cairo_matrix_init_translate(&matrix,-box->abs_x,-box->abs_y);
            cairo_pattern_set_matrix(pattern,&matrix);
            if(cairo_pattern_status(pattern)!=CAIRO_STATUS_SUCCESS)goto done;
        }
    }
    cairo_save(cr);
    cairo_rectangle(cr,0,0,width,height);cairo_clip(cr);
    /* Explicit native surface policy; color-scheme UA canvas policy remains a gate. */
    cairo_set_source_rgb(cr,1,1,1);cairo_paint(cr);
    if(source){
        unsigned color=view.background_color;
        cairo_set_source_rgba(cr,((color>>16)&255)/255.,((color>>8)&255)/255.,(color&255)/255.,(color>>24)/255.);
        cairo_paint(cr);
        if(pattern){cairo_set_source(cr,pattern);cairo_paint(cr);}
    }
    cairo_restore(cr);ok=cairo_status(cr)==CAIRO_STATUS_SUCCESS;
done:
    if(pattern)cairo_pattern_destroy(pattern);
    if(image)cairo_surface_destroy(image);
    lp_gradient_raster_free(&raster);lp_gradient_prepared_free(prepared);
    return ok;
}
#endif
