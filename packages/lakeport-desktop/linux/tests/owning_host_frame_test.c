#define _POSIX_C_SOURCE 200809L
#include "../text_pango_native.h"
#include <assert.h>
static LpTextMeasurer *test_pango_create(float d,float s){LpTextMeasurer *tm=NULL;assert(lp_measurer_create(d,s,NULL,&tm,NULL)==LP_PANGO_READY);return tm;}
#define LAKEPORT_HOST_NO_MAIN 1
#include "../lakeport_linux_host.c"
#include <assert.h>
static void no_runtime(void){fputs("unexpected session call in frame-only test\n",stderr);abort();}
uint32_t lp_open(void){no_runtime();return 0;}
int32_t lp_reserve(uint32_t h,uint32_t i,uint32_t p,uint32_t b){(void)h;(void)i;(void)p;(void)b;no_runtime();return LP_E_CONTRACT;}
int32_t lp_release(uint32_t h){(void)h;no_runtime();return LP_E_CONTRACT;}
uint32_t lp_glue_abi(void){no_runtime();return 0;}
uint32_t lp_wire_schema(void){no_runtime();return 0;}
uint32_t lp_ptr_bytes(void){no_runtime();return 0;}
uint32_t lp_in_cap(uint32_t h){(void)h;no_runtime();return 0;}
uint32_t lp_public_cap(uint32_t h){(void)h;no_runtime();return 0;}
uint32_t lp_held_cap(uint32_t h){(void)h;no_runtime();return 0;}
uintptr_t lp_in_buf(uint32_t h){(void)h;no_runtime();return 0;}
uint32_t lp_lifecycle(uint32_t h){(void)h;no_runtime();return 0;}
int32_t lp_init(uint32_t h){(void)h;no_runtime();return LP_E_CONTRACT;}
int32_t lp_dispose(uint32_t h){(void)h;no_runtime();return LP_E_CONTRACT;}
int32_t lp_dispatch(uint32_t h,uint32_t a,uint32_t b,uint32_t c){(void)h;(void)a;(void)b;(void)c;no_runtime();return LP_E_CONTRACT;}
uint32_t lp_call_token(uint32_t h){(void)h;no_runtime();return 0;}
uint32_t lp_public_len(uint32_t h,uint32_t t){(void)h;(void)t;no_runtime();return 0;}
uint32_t lp_held_len(uint32_t h,uint32_t t){(void)h;(void)t;no_runtime();return 0;}
uintptr_t lp_public_buf(uint32_t h,uint32_t t){(void)h;(void)t;no_runtime();return 0;}
uintptr_t lp_held_buf(uint32_t h,uint32_t t){(void)h;(void)t;no_runtime();return 0;}
int32_t lp_output_status(uint32_t h,uint32_t t){(void)h;(void)t;no_runtime();return LP_E_CONTRACT;}
uint32_t lp_min_public_cap(void){no_runtime();return 0;}
int main(int argc,char **argv) {
 assert(argc==2);
 HostApp app={0}; app.cfg.headless=true;app.cfg.anim_time_ms=-1;
 app.inter=(LpInteractionState){-1,-1,-1,-1,-1,NULL,0,0};
 app.vp=(LpViewport){.width_px=320,.height_px=240,.density=1,.font_scale=1};
 lp_mirror_init(&app.mirror);
 app.measurer=test_pango_create(1,1);assert(app.measurer);
 LpNativeHostCallbacks cb=lp_measurer_pango_callbacks(app.measurer);LpNativeError error={0};
 assert(lp_native_engine_create(&cb,&app.engine,&error)==LP_NATIVE_READY);
 size_t css_len=0;uint8_t *css=read_entire_file(argv[1],&css_len);assert(css);
 assert(lp_native_stylesheet_parse(css,css_len,&app.styles,&error)==LP_NATIVE_READY);free(css);
 host_layout(&app);assert(!app.terminal && app.frame);
 LpNativeFrame *old=app.frame;assert(lp_native_frame_retain(old));
 const LpStyledDocument *pinned_document=lp_native_frame_document(old);
 LpTextMeasurer *second=test_pango_create(1,1);
 assert(lp_measurer_pango_callbacks(second).font_environment_id!=cb.font_environment_id);
 LpComputedStyle second_style;lp_computed_style_init(&second_style);
 LpTextMetrics second_metrics={0};
 assert(lp_measurer_measure_span(second,(LpElementString){(const unsigned char *)"independent",11},&second_style,100,0,&second_metrics,&error)==LP_NATIVE_READY);
 lp_computed_style_free(&second_style);lp_measurer_destroy(second);
 assert(lp_native_frame_document(old)==pinned_document);
 {
  HOST_READ(&app);
  assert(host_set_scroll(&app,-1,20,30));host_layout(&app);
  assert(!app.terminal && app.frame!=old && host_frame(&app)==old);
  assert(lp_native_frame_mirror(old)!=&app.mirror);
 }
 assert(host_frame(&app)==app.frame);
 size_t count=0;const LpScrollState *scroll=lp_native_frame_scrolls(app.frame,&count);
 assert(count==1 && scroll[0].scroll_x==20 && scroll[0].scroll_y==30);
 LpNativeFrame *before=app.frame;
 app.vp.width_px=NAN;host_layout(&app);
 assert(app.terminal && app.frame==before);
 lp_mirror_free(&app.mirror);
 assert(lp_native_frame_document(old));
 lp_native_frame_release(old);lp_native_frame_release(app.frame);
 lp_native_stylesheet_release(app.styles);lp_native_engine_release(app.engine);lp_measurer_destroy(app.measurer);free(app.input_scrolls);
 puts("PASS actual host owning frames: pinned relayout, scroll snapshot, source lifetime, failed publication terminal/prior identity");
}
