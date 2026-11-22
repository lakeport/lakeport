#define _POSIX_C_SOURCE 200809L
#include "../text_pango_native.h"
#include <assert.h>
static LpTextMeasurer *test_pango_create(float d,float s){LpTextMeasurer *tm=NULL;assert(lp_measurer_create(d,s,NULL,&tm,NULL)==LP_PANGO_READY);return tm;}
/* Actual Cairo painter consuming an owning production frame, not patched nodes. */
#define LAKEPORT_HOST_NO_MAIN 1
#include "../lakeport_linux_host.c"
#include "layout_canonical_fixture.h"
#include <assert.h>
/* Painting links host callback addresses, but this fixture never executes an
 * application/session. Every accidental runtime call aborts instead of returning
 * fabricated success. Real Chat runtime evidence is a separate build/PNG gate. */
static void no_runtime(void){fputs("unexpected session call in pixel-only test\n",stderr);abort();}
uint32_t lp_open(void){no_runtime();return 0;}
int32_t lp_release(uint32_t h){(void)h;no_runtime();return LP_E_CONTRACT;}
uint32_t lp_glue_abi(void){no_runtime();return 0;}
uint32_t lp_wire_schema(void){no_runtime();return 0;}
uint32_t lp_ptr_bytes(void){no_runtime();return 0;}
uint32_t lp_lifecycle(uint32_t h){(void)h;no_runtime();return 0;}
int32_t lp_init(uint32_t h){(void)h;no_runtime();return LP_E_CONTRACT;}
int32_t lp_dispose(uint32_t h){(void)h;no_runtime();return LP_E_CONTRACT;}
int32_t lp_output_status(uint32_t h,uint32_t t){(void)h;(void)t;no_runtime();return LP_E_CONTRACT;}
uint32_t lp_min_public_cap(void){no_runtime();return 0;}
uint32_t lp_in_cap(uint32_t h){(void)h;no_runtime();return 0;}
uint32_t lp_public_cap(uint32_t h){(void)h;no_runtime();return 0;}
uint32_t lp_held_cap(uint32_t h){(void)h;no_runtime();return 0;}
int32_t lp_reserve(uint32_t h,uint32_t i,uint32_t p,uint32_t b){(void)h;(void)i;(void)p;(void)b;no_runtime();return LP_E_CONTRACT;}
uintptr_t lp_in_buf(uint32_t h){(void)h;no_runtime();return 0;}
int32_t lp_dispatch(uint32_t h,uint32_t a,uint32_t b,uint32_t c){(void)h;(void)a;(void)b;(void)c;no_runtime();return LP_E_CONTRACT;}
uint32_t lp_call_token(uint32_t h){(void)h;no_runtime();return 0;}
uint32_t lp_public_len(uint32_t h,uint32_t t){(void)h;(void)t;no_runtime();return 0;}
uint32_t lp_held_len(uint32_t h,uint32_t t){(void)h;(void)t;no_runtime();return 0;}
uintptr_t lp_public_buf(uint32_t h,uint32_t t){(void)h;(void)t;no_runtime();return 0;}
uintptr_t lp_held_buf(uint32_t h,uint32_t t){(void)h;(void)t;no_runtime();return 0;}
static uint32_t pixel(cairo_surface_t *surface,int x,int y) {
 cairo_surface_flush(surface);return ((uint32_t *)(cairo_image_surface_get_data(surface)+y*cairo_image_surface_get_stride(surface)))[x];
}
static void color_near(uint32_t actual,uint32_t expected) {
 for(unsigned shift=0;shift<32;shift+=8)if(abs((int)((actual>>shift)&255)-(int)((expected>>shift)&255))>2){fprintf(stderr,"paint pixel %08x expected %08x\n",actual,expected);abort();}
}
int main(int argc,char **argv) {
 assert(argc==3);HostApp app={0};app.cfg.headless=true;app.cfg.anim_time_ms=-1;
 app.inter=(LpInteractionState){-1,-1,-1,-1,-1,NULL,0,0};app.vp=lp_viewport_make(640,480,1,1,false);lp_mirror_init(&app.mirror);
 app.measurer=test_pango_create(1,1);assert(app.measurer);
 LpNativeHostCallbacks cb=lp_measurer_pango_callbacks(app.measurer);LpNativeError error;
 assert(lp_native_engine_create(&cb,&app.engine,&error)==LP_NATIVE_READY);
 size_t length;uint8_t *css=read_entire_file(argv[1],&length);assert(css);
 assert(lp_native_stylesheet_parse(css,length,&app.styles,&error)==LP_NATIVE_READY);free(css);
 lc_add(&app.mirror,LC_TEXT,100,-1,"A","motion");
 LpNativeFrameRequest request={.host_epoch={42,1,1},.mirror=&app.mirror,.stylesheet=app.styles,.viewport=app.vp,.interaction=&app.inter};
 assert(lp_native_frame_build(app.engine,&request,&app.frame,NULL,&error)==LP_NATIVE_READY);
 lc_install(&app.mirror,100,lc_content(LC_TEXT,"A"),"motion target colored","A",NULL,0,0,0,true);app.mirror.generation++;
 request.sample_time_ms=100;assert(lp_native_frame_build(app.engine,&request,&app.frame,NULL,&error)==LP_NATIVE_READY);
 request.sample_time_ms=600;assert(lp_native_frame_build(app.engine,&request,&app.frame,NULL,&error)==LP_NATIVE_READY);
 cairo_surface_t *surface=cairo_image_surface_create(CAIRO_FORMAT_ARGB32,160,60);assert(cairo_surface_status(surface)==CAIRO_STATUS_SUCCESS);
 cairo_t *cr=cairo_create(surface);{HOST_READ(&app);assert(host_reader.held);paint_node_rec(&app,cr,lp_native_frame_find(app.frame,100));}
 assert(cairo_status(cr)==CAIRO_STATUS_SUCCESS);cairo_destroy(cr);
 color_near(pixel(surface,5,20),0);color_near(pixel(surface,40,20),0x994d4d4d);
 const LpLayoutNode *painted=lp_native_frame_find(app.frame,100);
 assert(painted->width==104 && painted->height==44); /* authored content-box + 2px borders */
 int right=(int)(painted->visual.tx+painted->width)-1,bottom=(int)painted->height-1;
 color_near(pixel(surface,75,1),0x994d0000);color_near(pixel(surface,right,20),0x99004d00);
 color_near(pixel(surface,75,bottom),0x9900004d);color_near(pixel(surface,25,20),0x994d4d00);
 bool red_text=false;for(int y=8;y<32;y++)for(int x=27;x<right-1;x++){uint32_t p=pixel(surface,x,y);if(((p>>16)&255)>((p>>8)&255)+10 && ((p>>16)&255)>(p&255)+10)red_text=true;}
 assert(red_text);assert(cairo_surface_write_to_png(surface,argv[2])==CAIRO_STATUS_SUCCESS);cairo_surface_destroy(surface);
 lp_native_frame_release(app.frame);lp_native_stylesheet_release(app.styles);lp_native_engine_release(app.engine);lp_measurer_destroy(app.measurer);lp_mirror_free(&app.mirror);
 puts("PASS actual Cairo frame paint: sampled opacity/background/foreground/four border colors/transform, immutable computed target");
}
