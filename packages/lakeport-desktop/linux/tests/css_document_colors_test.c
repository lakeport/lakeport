/* Computed document CSS must survive owning-frame layout independently of any
 * host canvas/clear policy. Empty canonical div tree, no font/paint claim. */
#include "../../../lakeport-host/native/native_style_engine.h"
#include "../layout_native.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "layout_canonical_fixture.h"
static unsigned checks,failures,shapes,metrics_calls,provider_refs;
static const char *subject;static bool dark;
static void check(bool ok,const char *label) {
 checks++;if(!ok)failures++;
 printf("%s %u - %s dark=%u: %s\n",ok?"ok":"not ok",checks,subject,dark,label);
}
static void color(uint32_t actual,uint32_t expected,const char *label) {
 check(actual==expected,label);
 if(actual!=expected)fprintf(stderr,"WITNESS %s dark=%u field=%s actual=%08x checked=%08x\n",subject,dark,label,actual,expected);
}
static bool hold(void *context){(void)context;provider_refs++;return true;}
static void drop(void *context){(void)context;assert(provider_refs);provider_refs--;}
static LpNativeStatus metrics(void *context,const LpNativeFontRequest *r,LpNativeFontMetrics *out,LpNativeError *error) {
 (void)context;(void)error;metrics_calls++;*out=(LpNativeFontMetrics){r->font_css_px*.8f,r->font_css_px*.2f, 0};return LP_NATIVE_READY;
}
static LpNativeStatus no_text(void *context,const LpNativeTextRequest *r,LpNativeShapedText *out,LpNativeError *error) {
 (void)context;(void)r;(void)out;(void)error;shapes++;return LP_NATIVE_MEASUREMENT_FAILED;
}
static unsigned char *read_bytes(const char *path,size_t *size) {
 FILE *f=fopen(path,"rb");assert(f);assert(!fseek(f,0,SEEK_END));long n=ftell(f);assert(n>0);rewind(f);
 unsigned char *p=malloc((size_t)n);assert(p);assert(fread(p,1,(size_t)n,f)==(size_t)n);assert(!fclose(f));*size=(size_t)n;return p;
}
int main(int argc,char **argv) {
 if(argc!=2)return 2;
 const struct {const char *name;uint32_t foreground,background;bool gradient;} cases[]={
  {"default",0xff000000,0,false},{"transparent",0xff123456,0,false},
  {"opaque",0xff123456,0xffabcdef,false},{"gradient",0xff123456,0,true}};
 LpNativeHostCallbacks callbacks={.retain_context=hold,.release_context=drop,.font_metrics=metrics,.measure_text=no_text,.font_environment_id=1};
 LpNativeEngine *engine=NULL;LpNativeError error={0};subject="setup";
 check(lp_native_engine_create(&callbacks,&engine,&error)==LP_NATIVE_READY,"public engine create");
 LpViewMirror mirror;lp_mirror_init(&mirror);
 lc_add(&mirror,LC_CONTAINER,1,-1,NULL,"sample");lc_add(&mirror,LC_CONTAINER,2,1,NULL,"child");
 for(size_t i=0;i<sizeof(cases)/sizeof(cases[0]);i++) {
  subject=cases[i].name;char path[4096];int written=snprintf(path,sizeof(path),"%s/%s.lpcss",argv[1],subject);assert(written>0&&(size_t)written<sizeof(path));
  size_t length;unsigned char *bytes=read_bytes(path,&length);LpCssStylesheet sheet={0};char parse_error[192];
  check(lpcss_parse(bytes,length,&sheet,parse_error,sizeof(parse_error)),"actual compiler LPCS parses for direct checked cascade");
  LpNativeStylesheet *native_sheet=NULL;
  check(lp_native_stylesheet_parse(bytes,length,&native_sheet,&error)==LP_NATIVE_READY,"same actual LPCS parses for owning frame");free(bytes);
  for(unsigned mode=0;mode<2;mode++) {
   dark=mode!=0;LpViewport vp=lp_viewport_make(640,480,1,1,dark);
   LpStyleQueryNode document={.tag_kind=LP_TAG_KIND_DOCUMENT};
   LpStyleQueryNode div={.tag_kind=LP_TAG_KIND_DIV,.style_parent=&document};
   LpStyleQueryNode child={.tag_kind=LP_TAG_KIND_DIV,.style_parent=&div};
   const LpStyleQueryNode *doc_children[]={&div},*div_children[]={&child};
   document.children=doc_children;document.child_count=1;div.children=div_children;div.child_count=1;
   LpComputedStyle css_doc={0},css_div={0},css_child={0};
   check(lpcss_cascade_compute_checked(&sheet,&document,NULL,vp,&css_doc,NULL)==LP_CSS_COMPUTE_OK,"direct checked DOCUMENT cascade succeeds");
   color(css_doc.color,cases[i].foreground,"direct DOCUMENT foreground matches CSS");
   color(css_doc.background_color,cases[i].background,"direct DOCUMENT background matches CSS");
   check(css_doc.has_gradient==cases[i].gradient,"direct DOCUMENT gradient control matches CSS");
   check(lpcss_cascade_compute_checked(&sheet,&div,&css_doc,vp,&css_div,NULL)==LP_CSS_COMPUTE_OK,"direct actual div cascade succeeds");
   check(lpcss_cascade_compute_checked(&sheet,&child,&css_div,vp,&css_child,NULL)==LP_CSS_COMPUTE_OK,"direct nested div cascade succeeds");
   color(css_div.color,css_doc.color,"direct div inherits document foreground");
   color(css_child.color,css_doc.color,"direct nested div inherits document foreground");
   LpNativeFrameRequest request={.host_epoch={42,1,1},.mirror=&mirror,.stylesheet=native_sheet,.viewport=vp,
    .motion_policy=LP_NATIVE_MOTION_AT_REST,.reject_unresolved_css=true};
   LpNativeFrame *frame=NULL;LpNativeFrameReport report={0};
   LpNativeStatus status=lp_native_frame_build(engine,&request,&frame,&report,&error);
   check(status==LP_NATIVE_READY,"checked owning frame publishes");
   check(report.unresolved_css_count==0,"fixture has no unresolved CSS");
   if(frame) {
    const LpLayoutNode *root=lp_native_frame_root(frame),*actual=lp_native_frame_find(frame,1),*nested=lp_native_frame_find(frame,2);
    check(root&&actual&&nested,"document and actual canonical nodes available");
    if(root&&actual&&nested) {
     color(root->style.color,css_doc.color,"frame DOCUMENT style.color preserves checked cascade");
     color(root->style.background_color,css_doc.background_color,"frame DOCUMENT style.background_color preserves checked cascade");
     check(root->style.has_gradient==css_doc.has_gradient,"frame DOCUMENT gradient preserves checked cascade");
     color(actual->style.color,css_div.color,"frame actual div inherited style.color preserves checked cascade");
     color(nested->style.color,css_child.color,"frame nested div inherited style.color preserves checked cascade");
     fprintf(stderr,"CONTROL %s dark=%u direct=%08x frame=%08x div=%08x child=%08x gradient=%u\n",subject,dark,
      css_doc.color,root->style.color,actual->style.color,nested->style.color,root->style.has_gradient);
    }
   }
   lp_native_frame_release(frame);lp_computed_style_free(&css_child);lp_computed_style_free(&css_div);lp_computed_style_free(&css_doc);
  }
  lp_native_stylesheet_release(native_sheet);lpcss_stylesheet_free(&sheet);
 }
 lp_mirror_free(&mirror);lp_native_engine_release(engine);subject="cleanup";
 check(metrics_calls>0&&shapes==0,"deterministic metrics only; no unexpected text shaping");
 check(provider_refs==0,"all owning frame/provider references released");
 printf("1..%u\n# %u checks, %u failures\n",checks,checks,failures);return failures?1:0;
}
