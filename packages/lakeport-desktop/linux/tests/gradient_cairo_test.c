#include "../layout_native.h"
#include "../text_pango_native.h"
#include "../lp_shadow_native.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifndef M_PI
#define M_PI 3.14159265358979323846
#endif
#define M_PI_F 3.14159265358979323846f
/* Extracted production helpers, including the actual gradient callback. */
#include "gradient_cairo.inc"

static LpCssStylesheet sheet;
static LpComputedStyle style;
static cairo_surface_t *surface;
static const char *case_name;
static int total, failed, case_failed, gates;
static unsigned max_delta;

static void begin_case(const char *name, const char *class_name, double width,
                       double height, double scale, double phase_x, double phase_y) {
    case_name=name; case_failed=0;
    char *classes[]={(char *)class_name};
    LpNodeStyle record={0}; record.classes=classes; record.class_count=1;
    LpStyleQueryNode node={0}; node.record=&record; node.tag_kind=LP_TAG_KIND_DIV;
    lpcss_cascade_compute(&sheet, &node, NULL, lp_viewport_make(640,480,1,1,false), &style);
    if (!style.has_gradient || !style.precise_gradient) {
        gates++; fprintf(stderr,"GRADIENT_GATE %s missing precise cascade value\n",name);
    }
    surface=cairo_image_surface_create(CAIRO_FORMAT_ARGB32,
        (int)ceil(width*scale+phase_x), (int)ceil(height*scale+phase_y));
    if (cairo_surface_status(surface)!=CAIRO_STATUS_SUCCESS) exit(2);
    cairo_t *cr=cairo_create(surface);
    cairo_set_source_rgb(cr,1,1,1); cairo_paint(cr);
    cairo_scale(cr,scale,scale); cairo_translate(cr,phase_x/scale,phase_y/scale);
    const float radii[4]={0,0,0,0};
    paint_background(cr,&style,(float)width,(float)height,radii);
    if (cairo_status(cr)!=CAIRO_STATUS_SUCCESS) exit(2);
    cairo_destroy(cr); cairo_surface_flush(surface);
}

static void probe(const char *name,int x,int y,uint32_t expected) {
    if(x<0 || y<0 || x>=cairo_image_surface_get_width(surface) || y>=cairo_image_surface_get_height(surface)) exit(2);
    uint32_t actual;
    memcpy(&actual,cairo_image_surface_get_data(surface)+(size_t)y*cairo_image_surface_get_stride(surface)+4*x,4);
    unsigned delta=0;
    for(unsigned i=0;i<4;i++) {
        unsigned a=(actual>>(8*i))&255,b=(expected>>(8*i))&255,d=a>b?a-b:b-a;
        if(d>delta)delta=d;
    }
    total++; if(delta>max_delta)max_delta=delta;
    if(delta>1) {
        failed++; case_failed++;
        printf("FAIL %s/%s expected=%08x actual=%08x delta=%u\n",case_name,name,expected,actual,delta);
    }
}

static void end_case(void) {
    const char *directory=getenv("LAKEPORT_GRADIENT_PNG_DIR");
    if(directory) {
        char path[4096]; int n=snprintf(path,sizeof(path),"%s/%s.png",directory,case_name);
        if(n<0 || (size_t)n>=sizeof(path) || cairo_surface_write_to_png(surface,path)!=CAIRO_STATUS_SUCCESS) exit(2);
    }
    printf("CASE %s failures=%d\n",case_name,case_failed);
    cairo_surface_destroy(surface); lp_computed_style_free(&style);
}
#include "gradient_cases.inc"
int main(int argc,char **argv) {
    if(argc!=2)return 2;
    size_t length=0; char *bytes=jm_read_file(argv[1],&length),error[256];
    if(!bytes || !lpcss_parse((uint8_t *)bytes,length,&sheet,error,sizeof(error))) {
        fprintf(stderr,"actual gradient LPCS decode failed\n"); free(bytes); return 2;
    }
    free(bytes); run_matrix(); lpcss_stylesheet_free(&sheet);
    printf("GRADIENT_CAIRO total=%d failed=%d gates=%d max_delta=%u tolerance=1\n",total,failed,gates,max_delta);
    return failed || gates ? 1 : 0;
}
