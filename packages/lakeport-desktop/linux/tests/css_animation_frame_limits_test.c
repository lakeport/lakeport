/* Actual LPCS timing limits through the public checked owning-frame boundary.
 * Empty canonical element; deterministic test metrics, no font/paint claim. */
#include "../../../lakeport-host/native/native_style_engine.h"
#include "../layout_native.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "layout_canonical_fixture.h"

static unsigned checks,failures;
static void check(bool ok,const char *message) {
 checks++;if(!ok)failures++;
 printf("%s %u - %s\n",ok?"ok":"not ok",checks,message);
}
typedef struct { unsigned refs,metrics,shapes; } Provider;
static bool hold(void *context) { ((Provider *)context)->refs++;return true; }
static void drop(void *context) { Provider *p=context;assert(p->refs);p->refs--; }
static LpNativeStatus metrics(void *context,const LpNativeFontRequest *request,
 LpNativeFontMetrics *out,LpNativeError *error) {
 (void)error;((Provider *)context)->metrics++;
 *out=(LpNativeFontMetrics){request->font_css_px*.8f,request->font_css_px*.2f, 0};return LP_NATIVE_READY;
}
static LpNativeStatus no_text(void *context,const LpNativeTextRequest *request,
 LpNativeShapedText *out,LpNativeError *error) {
 (void)request;(void)out;(void)error;((Provider *)context)->shapes++;return LP_NATIVE_MEASUREMENT_FAILED;
}
typedef struct {
 LpCssDiagnosticCode code;LpCssDiagnosticPhase phase;LpCssDeclarationRef source;
 bool evaluated;char original_property[128],original_value[512],property[128],value[512],target[80];
} Event;
typedef struct { Event events[128];size_t count;bool overflow; } Collector;
static void copy_text(char *out,size_t cap,const char *text,Collector *c) {
 if(text&&strlen(text)>=cap)c->overflow=true;
 snprintf(out,cap,"%s",text?text:"");
}
static void collect(const LpCssDiagnostic *d,void *context) {
 Collector *c=context;if(c->count>=128){c->overflow=true;return;}
 Event *e=&c->events[c->count++];
 *e=(Event){.code=d->code,.phase=d->phase,.source=d->source,.evaluated=d->conditions_evaluated};
 copy_text(e->original_property,sizeof(e->original_property),d->original_property,c);
 copy_text(e->original_value,sizeof(e->original_value),d->original_value,c);
 copy_text(e->property,sizeof(e->property),d->property,c);copy_text(e->value,sizeof(e->value),d->value,c);
 copy_text(e->target,sizeof(e->target),d->target,c);
 /* Do not retain d, d->node, or borrowed strings beyond this callback. */
 fprintf(stderr,"diagnostic code=%u phase=%u source=%u/%u/%u/%u original=%s:%s computed=%s:%s\n",
  e->code,e->phase,e->source.kind,e->source.container_index,e->source.section_index,
  e->source.declaration_index,e->original_property,e->original_value,e->property,e->value);
}
static bool event_matches(const Collector *c,LpCssDiagnosticCode code,LpCssSourceKind kind,
 uint32_t container,uint32_t section,uint32_t declaration,const char *original,const char *computed) {
 if(c->count!=1)return false;
 LpCssDiagnosticPhase expected_phase=code==LP_CSS_DIAG_RESOURCE_FAILURE&&kind==LP_CSS_SOURCE_RULE
  ?LP_CSS_PHASE_ADMISSION:LP_CSS_PHASE_WINNER;
 for(size_t i=0;i<c->count;i++) {
  const Event *e=&c->events[i];
  if(e->code==code&&e->phase==expected_phase&&e->source.kind==kind&&
   e->source.container_index==container&&e->source.section_index==section&&
   e->source.declaration_index==declaration&&e->evaluated&&
   !strcmp(e->original_property,"animation-timing-function")&&!strcmp(e->original_value,original)&&
   !strcmp(e->property,"animation-timing-function")&&!strcmp(e->value,computed)&&
   !strcmp(e->target,"css-frame-limits"))return true;
 }
 return false;
}
static void set_class(LpViewMirror *mirror,const char *classes) {
 lc_install(mirror,1,lc_content(LC_CONTAINER,NULL),classes,"",NULL,0,0,0,true);
 mirror->generation++;
}
static bool opacity(const LpNativeFrame *frame,float expected) {
 const LpLayoutNode *node=lp_native_frame_find(frame,1);
 return node&&node->anim_live&&node->anim.has_opacity&&fabsf(node->anim.opacity-expected)<.00001f;
}
static LpNativeStatus build(LpNativeEngine *engine,LpNativeFrameRequest *request,
 LpNativeFrame **slot,Collector *collector,LpNativeFrameReport *report,LpNativeError *error) {
 memset(collector,0,sizeof(*collector));memset(report,0,sizeof(*report));memset(error,0,sizeof(*error));
 LpNativeStatus status=lp_native_frame_build(engine,request,slot,report,error);
 check(!collector->overflow,"diagnostic copies fit owned buffers");return status;
}
static unsigned char *read_bytes(const char *path,size_t *size) {
 FILE *f=fopen(path,"rb");assert(f);assert(!fseek(f,0,SEEK_END));long n=ftell(f);assert(n>0);rewind(f);
 unsigned char *bytes=malloc((size_t)n);assert(bytes);assert(fread(bytes,1,(size_t)n,f)==(size_t)n);
 assert(!fclose(f));*size=(size_t)n;return bytes;
}
int main(int argc,char **argv) {
 if(argc!=2)return 2;
 size_t size;unsigned char *bytes=read_bytes(argv[1],&size);
 LpNativeError error={0};LpNativeStylesheet *sheet=NULL;LpNativeEngine *engine=NULL;LpNativeFrame *slot=NULL;
 Provider provider={0};LpNativeHostCallbacks callbacks={.context=&provider,.retain_context=hold,.release_context=drop,
  .font_metrics=metrics,.measure_text=no_text,.font_environment_id=1};
 check(lp_native_engine_create(&callbacks,&engine,&error)==LP_NATIVE_READY,"public engine create");
 check(lp_native_stylesheet_parse(bytes,size,&sheet,&error)==LP_NATIVE_READY,"actual timing fixture parses");
 /* Display the fixture's independent retained keyframe record positions. */
 LpCssStylesheet parsed={0};char parse_error[192];assert(lpcss_parse(bytes,size,&parsed,parse_error,sizeof(parse_error)));
 for(uint32_t k=0;k<parsed.keyframes_count;k++)for(uint16_t stop=0;stop<parsed.keyframes[k].stop_count;stop++)
  for(uint16_t d=0;d<parsed.keyframes[k].stops[stop].decl_count;d++) {
   const LpCssDecl *decl=&parsed.keyframes[k].stops[stop].decls[d];
   fprintf(stderr,"fixture KF %u/%u/%u %s %s:%s\n",k,stop,d,parsed.keyframes[k].name,decl->property,decl->raw_value);
  }
 lpcss_stylesheet_free(&parsed);free(bytes);
 if(!sheet||!engine)return 2;
 LpViewMirror mirror;lp_mirror_init(&mirror);lc_add(&mirror,LC_CONTAINER,1,-1,NULL,"safe");
 Collector collector={0};LpNativeFrameReport report={0};
 LpNativeFrameRequest request={.host_epoch={42,1,1},.mirror=&mirror,.stylesheet=sheet,
  .viewport=lp_viewport_make(640,480,1,1,false),.motion_policy=LP_NATIVE_MOTION_LIVE,
  .reject_unresolved_css=true,.diagnostics={collect,&collector,"css-frame-limits"}};
 check(build(engine,&request,&slot,&collector,&report,&error)==LP_NATIVE_READY,"safe frame publishes at 0ms");
 check(slot&&opacity(slot,0),"initial safe sample opacity zero");
 check(report.unresolved_css_count==0&&collector.count==0,"safe initial frame has no unresolved diagnostic");
 LpNativeFrame *initial=slot;check(lp_native_frame_retain(initial),"reader retains initial safe frame");
 const struct { const char *classes,*original;uint32_t rule,decl; } huge[]={
  {"safe huge","steps(2147483648, end)",3,2},{"safe huge-var","var(--timing)",6,3}};
 for(size_t i=0;i<sizeof(huge)/sizeof(huge[0]);i++) {
  set_class(&mirror,huge[i].classes);request.sample_time_ms=250;
  check(build(engine,&request,&slot,&collector,&report,&error)==LP_NATIVE_RESOURCE_FAILURE,"oversized timing refuses with Native RESOURCE");
  check(slot==initial&&opacity(slot,0),"resource refusal preserves exact prior slot/sample");
  check(event_matches(&collector,LP_CSS_DIAG_RESOURCE_FAILURE,LP_CSS_SOURCE_RULE,huge[i].rule,UINT32_MAX,
   huge[i].decl,huge[i].original,huge[i].original),"resource diagnostic retains exact RULE admission ref and original timing");
  check(report.unresolved_css_count>0,"resource refusal is reported");
 }
 set_class(&mirror,"safe");request.sample_time_ms=500;
 check(build(engine,&request,&slot,&collector,&report,&error)==LP_NATIVE_READY,"safe restore publishes at 500ms");
 check(opacity(slot,.5f),"failed candidates preserve original start clock");
 LpNativeFrame *half=slot;check(lp_native_frame_retain(half),"reader retains half-time frame");
 const struct { const char *classes,*original;uint32_t keyframe; } keyframes[]={
  {"safe keyframe-huge","steps(2147483648, end)",1},{"safe keyframe-var","var(--timing)",2}};
 for(size_t i=0;i<sizeof(keyframes)/sizeof(keyframes[0]);i++) {
  set_class(&mirror,keyframes[i].classes);request.sample_time_ms=600;
  check(build(engine,&request,&slot,&collector,&report,&error)==LP_NATIVE_RESOURCE_FAILURE,"keyframe sampler refuses oversized timing");
  check(slot==half&&opacity(slot,.5f),"sampler refusal preserves prior frame");
  check(event_matches(&collector,LP_CSS_DIAG_RESOURCE_FAILURE,LP_CSS_SOURCE_KEYFRAME,keyframes[i].keyframe,0,1,
   keyframes[i].original,keyframes[i].original),"sampler retains exact KF winner ref and original timing");
  check(strstr(error.message,"animation sample")!=NULL,"keyframe resource refusal originates after sampler");
 }
 set_class(&mirror,"safe unmodeled-step-math");request.sample_time_ms=650;
 check(build(engine,&request,&slot,&collector,&report,&error)==LP_NATIVE_CSS_POLICY_REJECTED,"unmodeled steps(calc()) refuses strict CSS policy");
 check(slot==half&&opacity(slot,.5f),"unmodeled rule preserves slot");
 check(event_matches(&collector,LP_CSS_DIAG_UNSUPPORTED_LOWERING,LP_CSS_SOURCE_RULE,22,UINT32_MAX,0,
  "steps(calc(2 + 2), end)","steps(calc(2 + 2), end)"),"unsupported step-math exact source/value retained");
 set_class(&mirror,"safe unmodeled-cubic-math");request.sample_time_ms=700;
 check(build(engine,&request,&slot,&collector,&report,&error)==LP_NATIVE_CSS_POLICY_REJECTED,"unmodeled cubic-bezier(calc()) refuses strict CSS policy");
 check(slot==half&&opacity(slot,.5f),"unmodeled cubic-math preserves slot");
 check(event_matches(&collector,LP_CSS_DIAG_UNSUPPORTED_LOWERING,LP_CSS_SOURCE_RULE,23,UINT32_MAX,1,
  "cubic-bezier(calc(.1 + .1), .3, .7, .8)","cubic-bezier(calc(.1 + .1), .3, .7, .8)"),"unsupported cubic-math exact source/value retained");
 set_class(&mirror,"safe");request.sample_time_ms=750;
 check(build(engine,&request,&slot,&collector,&report,&error)==LP_NATIVE_READY,"safe restore after refusals publishes");
 check(opacity(slot,.75f),"refusal preserves original clock (750ms)");
 {
  LpNativeFrame *prior=slot;check(lp_native_frame_retain(prior),"hold prior before linear() modeled check");
  set_class(&mirror,"safe unmodeled-linear");request.sample_time_ms=770;
  check(build(engine,&request,&slot,&collector,&report,&error)==LP_NATIVE_READY,"modeled linear(0, 1) publishes cleanly under strict policy");
  check(slot!=prior&&report.unresolved_css_count==0&&collector.count==0,"modeled linear(0, 1) has zero unresolved diagnostics");
  lp_native_frame_release(prior);
  prior=slot;check(lp_native_frame_retain(prior),"hold prior before keyframe linear() modeled check");
  set_class(&mirror,"safe keyframe-unmodeled");request.sample_time_ms=780;
  check(build(engine,&request,&slot,&collector,&report,&error)==LP_NATIVE_READY,"modeled keyframe linear(0, 1) publishes cleanly under strict policy");
  check(slot!=prior&&report.unresolved_css_count==0&&collector.count==0,"modeled keyframe linear(0, 1) has zero unresolved diagnostics");
  lp_native_frame_release(prior);
 }
 request.reject_unresolved_css=false;
 for(unsigned k=0;k<2;k++) {
  set_class(&mirror,k?"safe unmodeled-cubic-math":"safe unmodeled-step-math");request.sample_time_ms=800+k*25;
  LpNativeFrame *prior=slot;check(lp_native_frame_retain(prior),"hold old slot while comparing replacement identity");
  check(build(engine,&request,&slot,&collector,&report,&error)==LP_NATIVE_READY,"explicit permissive policy publishes fallback candidate");
  check(slot!=prior&&report.unresolved_css_count>0,"permissive fallback exposes unresolved warning");
  check(event_matches(&collector,LP_CSS_DIAG_UNSUPPORTED_LOWERING,LP_CSS_SOURCE_RULE,
   k?23:22,UINT32_MAX,k?1:0,
   k?"cubic-bezier(calc(.1 + .1), .3, .7, .8)":"steps(calc(2 + 2), end)",
   k?"cubic-bezier(calc(.1 + .1), .3, .7, .8)":"steps(calc(2 + 2), end)"),
   "permissive fallback retains exact unsupported easing diagnostic (not modeled support)");
  lp_native_frame_release(prior);
 }
 lp_mirror_free(&mirror);lp_native_stylesheet_release(sheet);lp_native_engine_release(engine);lp_native_frame_release(slot);
 check(opacity(initial,0)&&opacity(half,.5f),"old frames readable after mirror/sheet/engine/current owners released");
 const LpLayoutNode *node=lp_native_frame_find(half,1);
 check(node&&node->style.font_family&&!strcmp(node->style.font_family,"Ahem, monospace"),"retained old frame owns stylesheet strings");
 check(lp_native_frame_mirror(half)&&lp_native_frame_document(half),"retained mirror/document views remain available");
 check(provider.refs>0,"retained readers own provider lifetime");
 lp_native_frame_release(initial);lp_native_frame_release(half);
 check(provider.refs==0,"final reader releases provider exactly");
 check(event_matches(&collector,LP_CSS_DIAG_UNSUPPORTED_LOWERING,LP_CSS_SOURCE_RULE,23,UINT32_MAX,1,
  "cubic-bezier(calc(.1 + .1), .3, .7, .8)","cubic-bezier(calc(.1 + .1), .3, .7, .8)"),"owned diagnostic copy readable after all frame/stylesheet owners released");
 check(provider.metrics>0&&provider.shapes==0,"deterministic metrics used and unexpected text shaping absent");
 printf("1..%u\n# %u checks, %u failures\n",checks,checks,failures);return failures?1:0;
}
