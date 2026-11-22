#include "../layout_native.h"
#include "../text_pango_native.h"
#include "../lp_native_pure.h"
#include "../lp_shadow_native.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
#ifndef M_PI
#define M_PI 3.14159265358979323846
#endif
#define M_PI_F 3.14159265358979323846f
#include "shadow_cairo.inc"
static cairo_surface_t *surface;static const char *case_name;static int total,failed,case_failed;static unsigned max_delta;
static void begin_case(const char *name,LpComputedStyle *cs,float w,float h,float *radii,int dpr,float origin_x,float origin_y) {
 case_name=name;case_failed=0;surface=cairo_image_surface_create(CAIRO_FORMAT_ARGB32,360*dpr,240*dpr);
 cairo_t *cr=cairo_create(surface);cairo_set_source_rgb(cr,1,1,1);cairo_paint(cr);cairo_scale(cr,dpr,dpr);cairo_translate(cr,origin_x,origin_y);
 paint_outer_shadows(cr,cs,w,h,radii);paint_background(cr,cs,w,h,radii);paint_inset_shadows(cr,cs,w,h,radii);paint_borders(cr,cs,w,h,radii);
 cairo_destroy(cr);cairo_surface_flush(surface);
}
static void probe(const char *name,int x,int y,uint32_t expected) {
 uint32_t actual;memcpy(&actual,cairo_image_surface_get_data(surface)+y*cairo_image_surface_get_stride(surface)+4*x,4);
 unsigned delta=0;for(unsigned k=0;k<4;k++){unsigned a=(actual>>(8*k))&255,b=(expected>>(8*k))&255,d=a>b?a-b:b-a;if(d>delta)delta=d;}
 total++;if(delta>max_delta)max_delta=delta;
 if(delta>1){failed++;case_failed++;printf("FAIL %s/%s expected=%08x actual=%08x delta=%u\n",case_name,name,expected,actual,delta);}
}
static void end_case(const char *directory) {char path[4096];snprintf(path,sizeof(path),"%s/%s.png",directory,case_name);if(cairo_surface_write_to_png(surface,path)!=CAIRO_STATUS_SUCCESS)exit(2);cairo_surface_destroy(surface);printf("CASE %s failures=%d\n",case_name,case_failed);}
#include "shadow_cases.inc"
int main(int argc,char **argv){if(argc!=2)return 2;run_matrix(argv[1]);printf("SHADOW_SAMPLES total=%d failed=%d max_delta=%u tolerance=1\n",total,failed,max_delta);return failed?1:0;}
