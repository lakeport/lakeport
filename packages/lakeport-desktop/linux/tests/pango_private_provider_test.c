#define _POSIX_C_SOURCE 200809L
#include "../text_pango_native.h"
#include <assert.h>
#include <pango/pangofc-font.h>
#include <pango/pangofc-fontmap.h>
#include <fontconfig/fontconfig.h>
#include <limits.h>
#include <math.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static int deny_allocation;
void *__real_malloc(size_t);
void *__real_calloc(size_t,size_t);
void *__wrap_malloc(size_t n){if(deny_allocation){deny_allocation=0;return NULL;}return __real_malloc(n);}
void *__wrap_calloc(size_t n,size_t m){if(deny_allocation){deny_allocation=0;return NULL;}return __real_calloc(n,m);}
static void *release_reader(void *p){lp_measurer_destroy(p);return NULL;}
int main(int argc,char **argv){
 assert(argc==4);
 LpTextMeasurer *a=NULL,*b=NULL;size_t absent=0;
 deny_allocation=1;
 assert(lp_measurer_create(1,1,NULL,&a,NULL)==LP_PANGO_RESOURCE_FAILURE&&a==NULL);
 LpPangoFontDirectory missing={"/nonexistent-lakeport-font-bundle",true};
 LpPangoFontConfig cfg={true,&missing,1};
 assert(lp_measurer_create(1,1,&cfg,&a,&absent)==LP_PANGO_READY&&absent==1);
 LpNativeHostCallbacks ca=lp_measurer_pango_callbacks(a);
 assert(lp_measurer_create(1,1,NULL,&b,NULL)==LP_PANGO_READY);
 assert(ca.font_environment_id!=lp_measurer_pango_callbacks(b).font_environment_id);
 PangoLayout *pa=lp_measurer_pango_layout(a),*pb=lp_measurer_pango_layout(b);
 assert(pango_context_get_font_map(pango_layout_get_context(pa))!=pango_context_get_font_map(pango_layout_get_context(pb)));
 /* Weak witnesses must clear even when the final owner is a reader. */
 gpointer map_witness=pango_context_get_font_map(pango_layout_get_context(pa));
 gpointer context_witness=pango_layout_get_context(pa);
 g_object_add_weak_pointer(G_OBJECT(map_witness),&map_witness);
 g_object_add_weak_pointer(G_OBJECT(context_witness),&context_witness);
 LpTextMeasurer *regular=NULL,*bold=NULL;
 LpPangoFontDirectory rd={argv[1],false},bd={argv[2],false},bad={argv[3],false};
 LpPangoFontConfig rc={false,&rd,1},bc={false,&bd,1},badc={false,&bad,1};
 assert(lp_measurer_create(1,1,&rc,&regular,NULL)==LP_PANGO_READY);
 assert(lp_measurer_create(1,1,&bc,&bold,NULL)==LP_PANGO_READY);
 PangoLayout *rl=lp_measurer_pango_layout(regular),*bl=lp_measurer_pango_layout(bold);
 PangoFontDescription *desc=pango_font_description_from_string("DejaVu Sans 16");
 PangoFont *rf=pango_context_load_font(pango_layout_get_context(rl),desc);
 PangoFont *bf=pango_context_load_font(pango_layout_get_context(bl),desc);
 assert(rf&&bf);FcChar8 *rfile=NULL,*bfile=NULL;
 assert(FcPatternGetString(pango_fc_font_get_pattern(PANGO_FC_FONT(rf)),FC_FILE,0,&rfile)==FcResultMatch);
 assert(FcPatternGetString(pango_fc_font_get_pattern(PANGO_FC_FONT(bf)),FC_FILE,0,&bfile)==FcResultMatch);
 assert(strstr((char *)rfile,argv[1])&&strstr((char *)bfile,argv[2]));
 assert(strcmp((char *)rfile,(char *)bfile));
 g_object_unref(rf);g_object_unref(bf);pango_font_description_free(desc);
 g_object_unref(rl);g_object_unref(bl);lp_measurer_destroy(regular);lp_measurer_destroy(bold);
 assert(lp_measurer_create(1,1,&badc,&regular,NULL)==LP_PANGO_INVALID_FONT&&regular==NULL);
 LpComputedStyle style;lp_computed_style_init(&style);
 free(style.font_family);style.font_family=malloc(2049);assert(style.font_family);
 memset(style.font_family,'X',2048);style.font_family[2048]=0;
 assert(lp_measurer_configure_pango(a,pa,"hello",5,&style,100,0,NULL,NULL,NULL)==LP_NATIVE_READY);
 const char *family=pango_font_description_get_family(pango_layout_get_font_description(pa));
 assert(strlen(family)>2048&&!memcmp(family,style.font_family,2048));
 PangoRectangle painted;pango_layout_get_extents(pa,NULL,&painted);
 LpNativeShapedText measured={0};
 float half=0;
 assert(lp_measurer_configure_pango(a,pa,"hello",5,&style,100,0,&half,NULL,NULL)==LP_NATIVE_READY);
 LpNativeTextRequest request={.text={(const unsigned char *)"hello",5},.style=&style,.max_width_css_px=100,.half_leading_css_px=half};
 assert(ca.measure_text(a,&request,&measured,NULL)==LP_NATIVE_READY);
 assert(fabsf(measured.logical_width_css_px-(float)painted.width/PANGO_SCALE)<0.001f);
 cairo_surface_t *surface=cairo_image_surface_create(CAIRO_FORMAT_ARGB32,200,80);
 cairo_t *cr=cairo_create(surface);cairo_set_source_rgb(cr,1,1,1);cairo_paint(cr);
 cairo_set_source_rgb(cr,0,0,0);pango_cairo_show_layout(cr,pa);
 assert(cairo_status(cr)==CAIRO_STATUS_SUCCESS);
 cairo_surface_flush(surface);unsigned char *pixels=cairo_image_surface_get_data(surface);
 bool ink=false;for(int i=0;i<200*80*4;i+=4)if(pixels[i]<250){ink=true;break;}assert(ink);
 cairo_destroy(cr);cairo_surface_destroy(surface);
 deny_allocation=1;
 assert(lp_measurer_configure_pango(a,pa,"hello",5,&style,100,0,NULL,NULL,NULL)==LP_NATIVE_RESOURCE_FAILURE);
 PangoRectangle before,after;pango_layout_get_extents(pa,NULL,&before);
 g_object_unref(pb);lp_measurer_destroy(b);
 pango_layout_get_extents(pa,NULL,&after);assert(!memcmp(&before,&after,sizeof(before)));
 assert(lp_measurer_configure_pango(a,pa,"a\0b",3,&style,100,0,NULL,NULL,NULL)==LP_NATIVE_UNSUPPORTED_NUL);
 style.letter_spacing=INFINITY;
 assert(lp_measurer_configure_pango(a,pa,"x",1,&style,100,0,NULL,NULL,NULL)==LP_NATIVE_INVALID_INPUT);
 g_object_unref(pa);lp_computed_style_free(&style);
 assert(ca.retain_context(a));lp_measurer_destroy(a);
 pthread_t reader;assert(!pthread_create(&reader,NULL,release_reader,a));assert(!pthread_join(reader,NULL));
 assert(!map_witness&&!context_witness);
 /* Repeated private app-font lifetimes amplify config-reference leaks in LSan. */
 for(int i=0;i<32;i++) {
   assert(lp_measurer_create(1,1,&rc,&regular,NULL)==LP_PANGO_READY);
   PangoLayout *layout=lp_measurer_pango_layout(regular);
   LpComputedStyle repeated;lp_computed_style_init(&repeated);
   assert(lp_measurer_configure_pango(regular,layout,"repeat",6,&repeated,100,0,NULL,NULL,NULL)==LP_NATIVE_READY);
   PangoRectangle extent;pango_layout_get_extents(layout,NULL,&extent);
   assert(extent.width>0);g_object_unref(layout);lp_computed_style_free(&repeated);
   assert(!pthread_create(&reader,NULL,release_reader,regular));assert(!pthread_join(reader,NULL));
 }
 missing.optional_missing=false;
 assert(lp_measurer_create(1,1,&cfg,&a,NULL)==LP_PANGO_MISSING_DIRECTORY&&a==NULL);
 puts("PASS private maps, long exact family, immutable metrics, typed refusal, reader release");
}
