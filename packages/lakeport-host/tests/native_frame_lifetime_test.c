/* Owning-frame tests with actual canonical packets/layout and a deterministic
 * test measurement provider. This does not establish platform font fidelity.
 * CSS allocation-audit test mode is explicit in the runner until CSS is sealed. */
#include "../native/native_style_engine.h"
#include "../native/native_text_internal.h"
#include "../../lakeport-desktop/linux/layout_native.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <limits.h>
#include <pthread.h>
static size_t owned_allocations, fail_owned_at;
static bool refuse_clone, refuse_measurer, refuse_sample;
static void *frame_calloc(size_t n,size_t size){
 if(++owned_allocations==fail_owned_at)return NULL;
 return calloc(n,size);
}
static bool frame_clone(LpViewMirror *out,const LpViewMirror *in,char *err,size_t cap){
 if(refuse_clone){if(cap)snprintf(err,cap,"injected clone refusal");return false;}
 return lp_mirror_clone(out,in,err,cap);
}
static LpTextMeasurer *frame_measurer(const LpNativeHostCallbacks *cb,float scale){
 return refuse_measurer?NULL:lp_measurer_create_callbacks(cb,scale);
}
#define calloc frame_calloc
#define lp_mirror_clone frame_clone
#define lp_measurer_create_callbacks frame_measurer
#include "../native/native_style_engine.c"
#undef calloc
#undef lp_mirror_clone
#undef lp_measurer_create_callbacks

LpCssComputeStatus __real_lpcss_animation_sample_checked(const LpCssStylesheet *,
 const LpComputedStyle *,LpViewport,float,float,double,LpAnimSample *,bool *,const LpCssDiagnosticOptions *);
LpCssComputeStatus __wrap_lpcss_animation_sample_checked(const LpCssStylesheet *sheet,
 const LpComputedStyle *style,LpViewport viewport,float width,float height,double time,
 LpAnimSample *out,bool *resolved,const LpCssDiagnosticOptions *diagnostics){
 if(refuse_sample)return LP_CSS_COMPUTE_RESOURCE_FAILURE;
 return __real_lpcss_animation_sample_checked(sheet,style,viewport,width,height,time,out,resolved,diagnostics);
}
typedef struct {
 atomic_uint refs;
 unsigned calls, fail_call;
 float factor;
 bool fail, reenter, refuse_retain;
 LpNativeEngine *engine;
 LpNativeFrame **slot;
 const LpNativeFrameRequest *request;
} Provider;
#include "../../lakeport-desktop/linux/tests/layout_canonical_fixture.h"
static bool hold(void *p){Provider *provider=p;if(provider->refuse_retain)return false;provider->refs++;return true;}
static void drop(void *p){assert(((Provider *)p)->refs);((Provider *)p)->refs--;}
static LpNativeStatus metrics(void *context,const LpNativeFontRequest *r,LpNativeFontMetrics *m,LpNativeError *err){
 Provider *p=context;p->calls++;
 assert(r->viewport.width_px==640 && r->font_css_px>0);
 if(p->fail||p->calls==p->fail_call){if(err)*err=(LpNativeError){.status=LP_NATIVE_MEASUREMENT_FAILED};return LP_NATIVE_MEASUREMENT_FAILED;}
 *m=(LpNativeFontMetrics){10,2, 0};return LP_NATIVE_READY;
}
static LpNativeStatus measure(void *context,const LpNativeTextRequest *r,LpNativeShapedText *out,LpNativeError *err){
 Provider *p=context;p->calls++;
 assert(r->line_height_css_px==lp_computed_line_height_px(r->style,r->font_css_px));
 assert(r->half_leading_css_px==0.5f*(r->line_height_css_px-10-2));
 if(p->reenter){
  p->reenter=false;LpNativeFrame *old=*p->slot;
  assert(lp_native_frame_build(p->engine,p->request,p->slot,NULL,err)==LP_NATIVE_INVALID_INPUT);
  assert(*p->slot==old);
 }
 if(p->fail)return LP_NATIVE_MEASUREMENT_FAILED;
 float width=(float)r->text.length*p->factor;
 if(width>r->max_width_css_px)width=r->max_width_css_px;
 *out=(LpNativeShapedText){width,12,width,1};return LP_NATIVE_READY;
}
static unsigned char *read_bytes(const char *path,size_t *len){
 FILE *f=fopen(path,"rb");assert(f);assert(!fseek(f,0,SEEK_END));long n=ftell(f);assert(n>=0);rewind(f);
 unsigned char *b=malloc((size_t)n+1);assert(b);assert(fread(b,1,(size_t)n,f)==(size_t)n);fclose(f);*len=(size_t)n;return b;
}
static uint32_t find_input(const LpViewMirror *m){
 for(size_t i=0;i<m->bucket_cap;i++)if(m->buckets[i]&&m->buckets[i]->kind==LP_NODE_INPUT)return m->buckets[i]->id;
 assert(!"missing actual Lean input");return 0;
}
typedef struct { LpNativeFrame *frame;uint32_t input; } Reader;
static void *read_frame(void *context) {
 Reader *reader=context;
 for(unsigned i=0;i<2000;i++) {
  assert(lp_native_frame_retain(reader->frame));
  const LpLayoutNode *node=lp_native_frame_find(reader->frame,reader->input);
  assert(node&&node->record&&lp_native_frame_mirror(reader->frame));
  lp_native_frame_release(reader->frame);
 }
 lp_native_frame_release(reader->frame);return NULL;
}
static void native_mount_test(const char *sheet_path) {
 size_t length;unsigned char *css=read_bytes(sheet_path,&length);
 LpViewMirror mirror;lp_mirror_init(&mirror);
 lc_install(&mirror,100,ct(3,5,R(s("native"),empty())),"","Native",NULL,0,0,0,false);
 lc_add(&mirror,LC_TEXT,101,100,"Fallback","");
 Provider provider={.factor=2};
 LpNativeHostCallbacks cb={.context=&provider,.retain_context=hold,.release_context=drop,.font_metrics=metrics,.measure_text=measure};
 LpNativeEngine *engine=NULL;LpNativeStylesheet *sheet=NULL;LpNativeFrame *slot=NULL;LpNativeError error;
 assert(lp_native_engine_create(&cb,&engine,&error)==LP_NATIVE_READY);
 assert(lp_native_stylesheet_parse(css,length,&sheet,&error)==LP_NATIVE_READY);free(css);
 LpNativeFrameRequest request={.host_epoch={42,1,1},.mirror=&mirror,.stylesheet=sheet,.viewport=lp_viewport_make(640,480,1,1,false)};
 assert(lp_native_frame_build(engine,&request,&slot,NULL,&error)==LP_NATIVE_READY);
 const LpLayoutNode *fallback=lp_native_frame_find(slot,101);assert(fallback&&fallback->laid_out);
 LpNativeFrame *prior=slot;assert(lp_native_frame_retain(prior));
 uint32_t mounts[]={100,100};request.native_mounts=mounts;request.native_mount_count=1;
 assert(lp_native_frame_build(engine,&request,&slot,NULL,&error)==LP_NATIVE_READY);
 const LpLayoutNode *mounted=lp_native_frame_find(slot,100);
 assert(mounted->native_mounted&&!mounted->host_child_count);
 assert(!lp_native_frame_find(slot,101)->laid_out);
 assert(lp_native_frame_find(prior,101)->laid_out&&!lp_native_frame_find(prior,100)->native_mounted);
 assert(mounted->width==lp_native_frame_find(prior,100)->width&&mounted->height==lp_native_frame_find(prior,100)->height);
 LpNativeFrame *installed=slot;request.native_mount_count=2;
 assert(lp_native_frame_build(engine,&request,&slot,NULL,&error)==LP_NATIVE_INVALID_INPUT&&slot==installed);
 request.native_mounts=NULL;request.native_mount_count=0;
 assert(lp_native_frame_build(engine,&request,&slot,NULL,&error)==LP_NATIVE_READY);
 assert(lp_native_frame_find(slot,101)->laid_out);
 lp_mirror_free(&mirror);lp_native_frame_release(prior);lp_native_frame_release(slot);
 lp_native_stylesheet_release(sheet);lp_native_engine_release(engine);assert(!provider.refs);
 puts("PASS native mount snapshot: fallback geometry, immutable suppression, duplicate refusal, restoration");
}
static void animation_test(const char *packet_path,const char *sheet_path){
 size_t plen,slen;unsigned char *packet=read_bytes(packet_path,&plen),*css=read_bytes(sheet_path,&slen);
 LpReplyMessage reply={0};LpViewMirror mirror;lp_mirror_init(&mirror);char error[192];
 assert(lp_reply2_decode(packet,plen,&reply,error,sizeof error));
 assert(lp_mirror_install_reply(&mirror,&reply,true,error,sizeof error));lp_reply2_free(&reply);free(packet);
 uint32_t button=0;bool found=false;
 for(size_t i=0;i<mirror.bucket_cap;i++)if(mirror.buckets[i]&&mirror.buckets[i]->kind==LP_NODE_BUTTON){button=mirror.buckets[i]->id;found=true;break;}
 assert(found);Provider provider={.factor=2};LpNativeHostCallbacks cb={.context=&provider,.retain_context=hold,.release_context=drop,.font_metrics=metrics,.measure_text=measure};
 LpNativeEngine *engine=NULL;LpNativeStylesheet *sheet=NULL;LpNativeFrame *slot=NULL;LpNativeError e;
 assert(lp_native_engine_create(&cb,&engine,&e)==LP_NATIVE_READY);
 assert(lp_native_stylesheet_parse(css,slen,&sheet,&e)==LP_NATIVE_READY);free(css);
 LpNativeFrameRequest r={.host_epoch={42,1,1},.mirror=&mirror,.stylesheet=sheet,.viewport=lp_viewport_make(640,480,1,1,false)};
 assert(lp_native_frame_build(engine,&r,&slot,NULL,&e)==LP_NATIVE_READY);
 const LpLayoutNode *n=lp_native_frame_find(slot,button);assert(n&&n->anim_live&&fabsf(n->anim.opacity)<.001f);
 assert(slot->animation_count&&strlen(slot->animations[0].name)>96);
 r.sample_time_ms=500;assert(lp_native_frame_build(engine,&r,&slot,NULL,&e)==LP_NATIVE_READY);
 assert(fabsf(lp_native_frame_find(slot,button)->anim.opacity-.5f)<.001f);
 LpNativeFrame *held=slot;assert(lp_native_frame_retain(held));
 r.sample_time_ms=600;fail_owned_at=owned_allocations+2;
 assert(lp_native_frame_build(engine,&r,&slot,NULL,&e)==LP_NATIVE_RESOURCE_FAILURE&&slot==held);fail_owned_at=0;
 refuse_sample=true;assert(lp_native_frame_build(engine,&r,&slot,NULL,&e)==LP_NATIVE_RESOURCE_FAILURE&&slot==held);refuse_sample=false;
 provider.fail=true;r.sample_time_ms=700;
 assert(lp_native_frame_build(engine,&r,&slot,NULL,&e)==LP_NATIVE_MEASUREMENT_FAILED&&slot==held);
 provider.fail=false;assert(lp_native_frame_build(engine,&r,&slot,NULL,&e)==LP_NATIVE_READY);
 assert(fabsf(lp_native_frame_find(slot,button)->anim.opacity-.7f)<.001f);
 assert(fabsf(lp_native_frame_find(held,button)->anim.opacity-.5f)<.001f);
 r.host_epoch.reload++;r.sample_time_ms=800;
 assert(lp_native_frame_build(engine,&r,&slot,NULL,&e)==LP_NATIVE_READY);
 assert(fabsf(lp_native_frame_find(slot,button)->anim.opacity)<.001f);
 lp_mirror_free(&mirror);lp_native_stylesheet_release(sheet);lp_native_engine_release(engine);
 lp_native_frame_release(held);lp_native_frame_release(slot);assert(!provider.refs);
 puts("PASS animation ownership: full name, start-time continuity, refused sample preserves clock, retained sample immutable, epoch reset");
}


static void install_flip(LpViewMirror *mirror,uint32_t id,const char *identity,uint64_t duration,const char *classes,bool update) {
 LpDataTerm *term=ct(4,0,R(lc_content(LC_BUTTON,""),s(""),node(LP_TERM_BOOL_TRUE),empty(),none(),
  some(R(s(identity),nat(duration),nat(0))),R(s(classes),empty(),empty()),none(),none()));
 LpElementValue *props=NULL,*policy=NULL;LpElementDecodeContext dc={0};assert(lp_element_props_decode(&dc,term,&props));tf(term);
 term=ct(5,0,unit());assert(lp_element_policy_decode(&dc,term,&policy));tf(term);
 LpReplyOp op={.kind=update?LP_OP_SET_ELEMENT:LP_OP_CREATE_ELEMENT,.id=id,.element=props,.value_write=policy};
 assert(lp_mirror_apply_op(mirror,&op,NULL,0));lp_element_value_free(props);lp_element_value_free(policy);mirror->generation++;
}
static void motion_near(float actual,float expected) {
 if(fabsf(actual-expected)>.002f){fprintf(stderr,"motion value %g expected %g\n",actual,expected);abort();}
}
static void motion_class(LpViewMirror *mirror,const char *classes) {
 lc_install(mirror,100,lc_content(LC_BUTTON,""),classes,"",NULL,0,0,0,true);
 mirror->generation++;
}
static void motion_test(const char *path) {
 size_t length;unsigned char *css=read_bytes(path,&length);
 LpViewMirror mirror;lp_mirror_init(&mirror);lc_add(&mirror,LC_BUTTON,100,-1,"","motion");
 Provider provider={.factor=2};LpNativeHostCallbacks cb={.context=&provider,.retain_context=hold,.release_context=drop,.font_metrics=metrics,.measure_text=measure};
 LpNativeEngine *engine=NULL;LpNativeStylesheet *sheet=NULL;LpNativeFrame *slot=NULL;LpNativeError error;
 assert(lp_native_engine_create(&cb,&engine,&error)==LP_NATIVE_READY);
 assert(lp_native_stylesheet_parse(css,length,&sheet,&error)==LP_NATIVE_READY);free(css);
 LpNativeFrameRequest request={.host_epoch={42,1,1},.mirror=&mirror,.stylesheet=sheet,.viewport=lp_viewport_make(640,480,1,1,false)};
 #define BUILD_AT(ms) do {request.sample_time_ms=(ms);assert(lp_native_frame_build(engine,&request,&slot,NULL,&error)==LP_NATIVE_READY);} while(0)
 #define NODE lp_native_frame_find(slot,100)
 BUILD_AT(0);assert(!lp_native_frame_animations_running(slot));
 motion_class(&mirror,"motion target");BUILD_AT(100);
 assert(slot->transition_count==8);motion_near(NODE->visual.opacity,1);motion_near(NODE->visual.tx,0);
 BUILD_AT(600);motion_near(NODE->visual.opacity,.6f);motion_near(NODE->visual.tx,25);
 assert(NODE->visual.mask==255 && NODE->style.opacity==.2f);
 LpColor half=lp_color_lerp(0xff000000,0xffffffff,.5f);
 assert(NODE->visual.background_color==half && NODE->visual.color==half);
 for(unsigned i=0;i<4;i++)assert(NODE->visual.border_colors[i]==half);
 assert(lp_native_frame_hit_test(slot,110,20,false)==NODE);
 assert(!lp_native_frame_hit_test(slot,5,20,false));
 LpNativeFrame *held=slot;assert(lp_native_frame_retain(held));
 motion_class(&mirror,"motion");BUILD_AT(600);
 motion_near(NODE->visual.opacity,.6f);motion_near(NODE->visual.tx,25);
 BUILD_AT(850);motion_near(NODE->visual.opacity,.8f);motion_near(NODE->visual.tx,12.5f);
 motion_near(lp_native_frame_find(held,100)->visual.opacity,.6f);
 motion_class(&mirror,"motion third");BUILD_AT(850);motion_near(NODE->visual.opacity,.8f);
 BUILD_AT(1350);motion_near(NODE->visual.opacity,.6f);motion_near(NODE->visual.tx,59.375f);
 /* Candidate transition allocation failure cannot advance the installed clocks. */
 motion_class(&mirror,"motion target");LpNativeFrame *prior=slot;
 request.sample_time_ms=1400;fail_owned_at=owned_allocations+2;
 assert(lp_native_frame_build(engine,&request,&slot,NULL,&error)==LP_NATIVE_RESOURCE_FAILURE&&slot==prior);fail_owned_at=0;
 motion_near(NODE->visual.opacity,.6f);
 BUILD_AT(1450);motion_near(NODE->visual.opacity,.56f);
 /* A remounted epoch starts from computed values, never a retired clock. */
 request.host_epoch.reload++;BUILD_AT(1500);motion_near(NODE->visual.opacity,.2f);assert(!slot->transition_count);
 motion_class(&mirror,"motion");request.motion_policy=LP_NATIVE_MOTION_AT_REST;BUILD_AT(1600);
 motion_near(NODE->visual.opacity,1);assert(!slot->transition_count&&!lp_native_frame_animations_running(slot));
 motion_class(&mirror,"motion target");BUILD_AT(1700);motion_near(NODE->visual.opacity,.2f);
 assert(!NODE->visual.mask&&!lp_native_frame_animations_running(slot));
 /* At-rest -> live is a fresh clock domain; there is no obsolete transition. */
 request.motion_policy=LP_NATIVE_MOTION_LIVE;motion_class(&mirror,"motion delay");BUILD_AT(1800);
 motion_class(&mirror,"motion target delay");BUILD_AT(1900);motion_near(NODE->visual.opacity,1);
 BUILD_AT(2099);motion_near(NODE->visual.opacity,1);
 BUILD_AT(2100);motion_near(NODE->visual.opacity,.2f);assert(!slot->transition_count);
 motion_class(&mirror,"motion negative");request.host_epoch.reload++;BUILD_AT(2200);
 motion_class(&mirror,"motion target negative");BUILD_AT(2300);motion_near(NODE->visual.opacity,.8f);
 BUILD_AT(2800);motion_near(NODE->visual.opacity,.4f);
 BUILD_AT(3050);motion_near(NODE->visual.opacity,.2f);assert(!slot->transition_count);
 motion_class(&mirror,"motion zero");BUILD_AT(3100);motion_near(NODE->visual.opacity,1);
 motion_class(&mirror,"motion target zero");BUILD_AT(3200);motion_near(NODE->visual.opacity,.2f);assert(!slot->transition_count);
 /* Transparency does not disable pointer targeting; singular transforms do. */
 request.motion_policy=LP_NATIVE_MOTION_AT_REST;
 motion_class(&mirror,"motion transparent");BUILD_AT(3300);assert(lp_native_frame_hit_test(slot,10,10,false)==NODE);
 motion_class(&mirror,"motion flat");BUILD_AT(3400);assert(!lp_native_frame_hit_test(slot,10,10,false));
 motion_class(&mirror,"motion shift");BUILD_AT(3500);assert(lp_native_frame_hit_test(slot,160,10,false)==NODE);
 assert(!lp_native_frame_hit_test(slot,10,10,false));
 request.motion_policy=(LpNativeMotionPolicy)99;prior=slot;
 assert(lp_native_frame_build(engine,&request,&slot,NULL,&error)==LP_NATIVE_INVALID_INPUT&&slot==prior);
 lp_native_frame_release(held);lp_native_frame_release(slot);lp_native_stylesheet_release(sheet);lp_native_engine_release(engine);lp_mirror_free(&mirror);assert(!provider.refs);
 #undef BUILD_AT
 #undef NODE
 puts("PASS final visuals: eight properties, independent timing, reversal/interruption, delay, zero last-match, atomic failure, epoch/at-rest, transformed transparent hit testing");
}

static void flip_test(const char *path) {
 size_t length;unsigned char *css=read_bytes(path,&length);LpNativeError error;
 LpViewMirror mirror;lp_mirror_init(&mirror);char identity[512];memset(identity,'f',sizeof(identity)-1);identity[sizeof(identity)-1]=0;
 lc_add(&mirror,LC_CONTAINER,200,-1,"","");install_flip(&mirror,100,identity,200,"motion",false);
 LpReplyOp place={.kind=LP_OP_PLACE,.id=100,.has_parent=true,.parent=200,.index=0};assert(lp_mirror_apply_op(&mirror,&place,NULL,0));
 Provider provider={.factor=2};LpNativeHostCallbacks cb={.context=&provider,.retain_context=hold,.release_context=drop,.font_metrics=metrics,.measure_text=measure};
 LpNativeEngine *engine=NULL;LpNativeStylesheet *sheet=NULL;LpNativeFrame *slot=NULL;
 assert(lp_native_engine_create(&cb,&engine,&error)==LP_NATIVE_READY);
 assert(lp_native_stylesheet_parse(css,length,&sheet,&error)==LP_NATIVE_READY);free(css);
 LpNativeFrameRequest request={.host_epoch={42,1,1},.mirror=&mirror,.stylesheet=sheet,.viewport=lp_viewport_make(640,480,1,1,false)};
 #define FLIP_BUILD(ms) do{request.sample_time_ms=(ms);assert(lp_native_frame_build(engine,&request,&slot,NULL,&error)==LP_NATIVE_READY);}while(0)
 FLIP_BUILD(0);assert(slot->flip_count==1&&!lp_native_frame_animations_running(slot));
 install_flip(&mirror,100,identity,200,"motion moved",true);FLIP_BUILD(100);
 const LpLayoutNode *n=lp_native_frame_find(slot,100);motion_near(n->x,100);motion_near(n->visual.tx,-100);
 assert(lp_native_frame_hit_test(slot,10,10,false)==n);
 FLIP_BUILD(200);motion_near(lp_native_frame_find(slot,100)->visual.tx,-50);
 LpNativeFrame *held=slot;assert(lp_native_frame_retain(held));
 install_flip(&mirror,100,identity,200,"motion",true);FLIP_BUILD(200);motion_near(lp_native_frame_find(slot,100)->visual.tx,50);
 FLIP_BUILD(300);motion_near(lp_native_frame_find(slot,100)->visual.tx,25);
 motion_near(lp_native_frame_find(held,100)->visual.tx,-50);
 /* Same identity across a keyed remount continues from the visible old position. */
 LpReplyOp remove={.kind=LP_OP_REMOVE,.id=100};assert(lp_mirror_apply_op(&mirror,&remove,NULL,0));
 install_flip(&mirror,101,identity,200,"motion moved",false);place.id=101;assert(lp_mirror_apply_op(&mirror,&place,NULL,0));
 FLIP_BUILD(300);motion_near(lp_native_frame_find(slot,101)->visual.tx,-75);
 assert(!lp_native_frame_find(slot,100));
 /* Duplicate identities refuse transactionally; no map overwrite or truncation. */
 install_flip(&mirror,102,identity,200,"motion",false);place.id=102;place.index=1;assert(lp_mirror_apply_op(&mirror,&place,NULL,0));
 LpNativeFrame *prior=slot;request.sample_time_ms=350;
 assert(lp_native_frame_build(engine,&request,&slot,NULL,&error)==LP_NATIVE_INVALID_INPUT&&slot==prior);
 install_flip(&mirror,102,"other",UINT64_C(9007199254740992),"motion",true);
 assert(lp_native_frame_build(engine,&request,&slot,NULL,&error)==LP_NATIVE_INVALID_INPUT&&slot==prior);
 install_flip(&mirror,102,"other",200,"motion",true);
 fail_owned_at=owned_allocations+2;assert(lp_native_frame_build(engine,&request,&slot,NULL,&error)==LP_NATIVE_RESOURCE_FAILURE&&slot==prior);fail_owned_at=0;
 FLIP_BUILD(400);motion_near(lp_native_frame_find(slot,101)->visual.tx,-37.5f);
 install_flip(&mirror,102,"other",200,"motion",true);FLIP_BUILD(425);motion_near(lp_native_frame_find(slot,101)->visual.tx,-28.125f);
 request.host_epoch.reload++;FLIP_BUILD(450);motion_near(lp_native_frame_find(slot,101)->visual.tx,0);assert(!lp_native_frame_animations_running(slot));
 request.motion_policy=LP_NATIVE_MOTION_AT_REST;install_flip(&mirror,101,identity,200,"motion",true);FLIP_BUILD(500);
 motion_near(lp_native_frame_find(slot,101)->visual.tx,0);assert(!slot->flip_count&&!lp_native_frame_animations_running(slot));
 lp_native_frame_release(held);lp_native_frame_release(slot);lp_native_stylesheet_release(sheet);lp_native_engine_release(engine);lp_mirror_free(&mirror);assert(!provider.refs);
 #undef FLIP_BUILD
 puts("PASS typed FLIP: long identities, restart from sampled position, keyed remount, duplicate/clock-range/allocation refusal, epoch/at-rest and matching hit geometry");
}
int main(int argc,char **argv){
 assert(argc>=3 && argc<=5);size_t plen,slen;unsigned char *packet=read_bytes(argv[1],&plen),*css=read_bytes(argv[2],&slen);
 char error[192];LpReplyMessage reply={0};LpViewMirror mirror;lp_mirror_init(&mirror);
 assert(lp_reply2_decode(packet,plen,&reply,error,sizeof error));
 assert(lp_mirror_install_reply(&mirror,&reply,true,error,sizeof error));
 lp_reply2_free(&reply);free(packet);
 uint32_t input=find_input(&mirror);
 Provider a={.factor=2},b={.factor=4};
 LpNativeHostCallbacks cb={.context=&a,.retain_context=hold,.release_context=drop,.font_metrics=metrics,.measure_text=measure,.font_environment_id=1};
 LpNativeEngine *engine=NULL,*other=NULL;LpNativeStylesheet *sheet=NULL;LpNativeFrame *slot=NULL,*second=NULL;LpNativeError e;
 assert(lp_native_engine_create(&cb,&engine,&e)==LP_NATIVE_READY);
 cb.context=&b;cb.font_environment_id=2;assert(lp_native_engine_create(&cb,&other,&e)==LP_NATIVE_READY);
 assert(lp_native_stylesheet_parse(css,slen,&sheet,&e)==LP_NATIVE_READY);free(css);
 LpNativeFrameRequest request={.host_epoch={42,1,1},.mirror=&mirror,.stylesheet=sheet,.viewport=lp_viewport_make(640,480,1,1,false)};
 a.engine=engine;a.slot=&slot;a.request=&request;
 assert(lp_native_frame_build(engine,&request,&slot,NULL,&e)==LP_NATIVE_READY);
 assert(slot&&lp_native_frame_root(slot)&&lp_native_frame_find(slot,input));
 assert(lp_native_frame_generation(slot)==mirror.generation);
 for(size_t i=0;i<slot->doc.node_count;i++) {
  const LpLayoutNode *n=slot->doc.all_nodes[i];const LpNativePaintFacts *f=&n->paint_facts;
  assert(f->typography.font_css_px==fmaxf(1,n->style.font_size));
  assert(f->typography.line_height_css_px==lp_computed_line_height_px(&n->style,f->typography.font_css_px));
  assert(f->typography.ascent_css_px==10&&f->typography.descent_css_px==2);
  assert(f->typography.half_leading_css_px==0.5f*(f->typography.line_height_css_px-12));
  assert(f->transform_origin_x==lp_len_resolve(n->style.transform_origin_x,n->width));
  assert(f->transform_origin_y==lp_len_resolve(n->style.transform_origin_y,n->height));
  float dx=0,dy=0;lp_styled_doc_sticky_offset(n,&dx,&dy);assert(f->sticky_dx==dx&&f->sticky_dy==dy);
  assert(f->has_placeholder_typography==(n->placeholder_style!=NULL));
 }
 /* Fault-injection checks below intentionally resubmit identical requests to verify
  * callback/clone/allocation failure preservation on full builds. */
 lp_native_engine_set_fast_path(engine,false);
 unsigned build_calls=a.calls;LpNativeFrame *same=slot;
 LpNativePaintFacts before=slot->doc.root->paint_facts;
 a.fail_call=a.calls+build_calls;
 assert(lp_native_frame_build(engine,&request,&slot,NULL,&e)==LP_NATIVE_MEASUREMENT_FAILED);
 assert(slot==same&&!memcmp(&before,&slot->doc.root->paint_facts,sizeof(before)));a.fail_call=0;
 LpNativeFrame *scaled=NULL;request.viewport.font_scale=2;
 assert(lp_native_frame_build(engine,&request,&scaled,NULL,&e)==LP_NATIVE_READY);
 for(size_t i=0;i<scaled->doc.node_count;i++) {
  const LpLayoutNode *n=scaled->doc.all_nodes[i];
  assert(n->paint_facts.typography.font_css_px==fmaxf(1,n->style.font_size*2));
  if(n->placeholder_style)assert(n->paint_facts.placeholder_typography.line_height_css_px==
    lp_computed_line_height_px(n->placeholder_style,fmaxf(1,n->placeholder_style->font_size*2)));
 }
 lp_native_frame_release(scaled);request.viewport.font_scale=1;
 LpNativeFrame *old=slot;assert(lp_native_frame_retain(old));
 assert(lp_native_frame_document(old)->root==lp_native_frame_root(old));
 a.refuse_retain=true;
 assert(lp_native_engine_create(&engine->callbacks,&engine,&e)==LP_NATIVE_RESOURCE_FAILURE);
 assert(lp_native_frame_build(engine,&request,&slot,NULL,&e)==LP_NATIVE_RESOURCE_FAILURE&&slot==old);
 a.refuse_retain=false;
 request.native_mount_count=1;
 assert(lp_native_frame_build(engine,&request,&slot,NULL,&e)==LP_NATIVE_INVALID_INPUT&&slot==old);
 request.native_mounts=&input;
 assert(lp_native_frame_build(engine,&request,&slot,NULL,&e)==LP_NATIVE_INVALID_INPUT&&slot==old);
 request.native_mounts=NULL;request.native_mount_count=0;
 assert(lp_native_frame_build(other,&request,&second,NULL,&e)==LP_NATIVE_READY);
 assert(a.calls&&b.calls&&a.refs&&b.refs);
 lp_native_frame_release(second);lp_native_engine_release(other);assert(!b.refs);
 /* Every refusal leaves the caller's installed slot and retained old frame intact. */
 fail_owned_at=owned_allocations+1;
 assert(lp_native_frame_build(engine,&request,&slot,NULL,&e)==LP_NATIVE_RESOURCE_FAILURE);assert(slot==old);fail_owned_at=0;
 refuse_clone=true;assert(lp_native_frame_build(engine,&request,&slot,NULL,&e)==LP_NATIVE_SNAPSHOT_CLONE_FAILED);assert(slot==old);refuse_clone=false;
 refuse_measurer=true;assert(lp_native_frame_build(engine,&request,&slot,NULL,&e)==LP_NATIVE_RESOURCE_FAILURE);assert(slot==old);refuse_measurer=false;
 LpNativePaintFacts saved_facts=lp_native_frame_find(old,input)->paint_facts;
 a.fail=true;assert(lp_native_frame_build(engine,&request,&slot,NULL,&e)==LP_NATIVE_MEASUREMENT_FAILED);assert(slot==old);assert(!memcmp(&saved_facts,&lp_native_frame_find(old,input)->paint_facts,sizeof(saved_facts)));a.fail=false;
 unsigned saved=atomic_load(&engine->refs);atomic_store(&engine->refs,UINT_MAX);
 assert(!lp_native_engine_retain(engine));assert(lp_native_frame_build(engine,&request,&slot,NULL,&e)==LP_NATIVE_RESOURCE_FAILURE);assert(slot==old);atomic_store(&engine->refs,saved);
 saved=atomic_load(&sheet->refs);atomic_store(&sheet->refs,UINT_MAX);
 assert(!lp_native_stylesheet_retain(sheet));assert(lp_native_frame_build(engine,&request,&slot,NULL,&e)==LP_NATIVE_RESOURCE_FAILURE);assert(slot==old);atomic_store(&sheet->refs,saved);
 saved=atomic_load(&old->refs);atomic_store(&old->refs,UINT_MAX);assert(!lp_native_frame_retain(old));atomic_store(&old->refs,saved);
 a.reenter=true;assert(lp_native_frame_build(engine,&request,&slot,NULL,&e)==LP_NATIVE_READY);assert(slot!=old);
 /* Each reader receives an owned reference while the sender owns the frame.
  * Parent replaces its slot repeatedly; no reader retains through a raw slot. */
 pthread_t threads[4];Reader readers[4];
 for(size_t i=0;i<4;i++) {
  assert(lp_native_frame_retain(slot));readers[i]=(Reader){slot,input};
  assert(!pthread_create(&threads[i],NULL,read_frame,&readers[i]));
 }
 for(unsigned i=0;i<20;i++)assert(lp_native_frame_build(engine,&request,&slot,NULL,&e)==LP_NATIVE_READY);
 for(size_t i=0;i<4;i++)assert(!pthread_join(threads[i],NULL));
 lp_mirror_free(&mirror);
 assert(!strcmp(lp_mirror_get(lp_native_frame_mirror(old),input)->label,"Opaque field"));
 assert(!strcmp(lp_mirror_get(lp_native_frame_mirror(slot),input)->label,"Opaque field"));
 assert(lp_native_frame_find(old,input)->record);
 lp_native_engine_release(engine);lp_native_stylesheet_release(sheet);assert(a.refs);
 lp_native_frame_release(old);assert(a.refs);lp_native_frame_release(slot);assert(!a.refs);
 native_mount_test(argv[2]);
 if(argc>=4)animation_test(argv[1],argv[3]);
 if(argc>=5){motion_test(argv[4]);flip_test(argv[4]);}
 puts("PASS owning frames: actual packet clone, pinned views, two providers, allocation/clone/text/refcount refusal, reentry and final release");
}
