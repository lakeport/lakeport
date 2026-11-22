/* Real Lean instances + shared canonical protocol/style/layout + real Pango.
 * This is a Linux host receipt, not an Apple renderer/signing receipt. */
#include "../../Sources/CLakeportLP2/include/lp2_native_instance.h"
#include "../../Sources/CLakeportLP2/include/lp2_native_model.h"
#include "../../../lakeport-desktop/linux/text_pango_native.h"
#include <assert.h>
#include <limits.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct { atomic_uint refs; LpTextMeasurer *tm; LpNativeHostCallbacks base;bool fail; } Provider;
static bool provider_retain(void *context){
    Provider *p=context;unsigned n=atomic_load(&p->refs);
    while(n&&n<UINT_MAX){if(atomic_compare_exchange_weak(&p->refs,&n,n+1))return true;}return false;
}
static void provider_release(void *context){Provider *p=context;if(atomic_fetch_sub(&p->refs,1)==1){lp_measurer_destroy(p->tm);free(p);}}
static LpNativeStatus metrics(void *context,const LpNativeFontRequest *r,LpNativeFontMetrics *out,LpNativeError *e){
    Provider *p=context;if(p->fail)return LP_NATIVE_MEASUREMENT_FAILED;return p->base.font_metrics(p->base.context,r,out,e);
}
static LpNativeStatus measure(void *context,const LpNativeTextRequest *r,LpNativeShapedText *out,LpNativeError *e){
    Provider *p=context;if(p->fail)return LP_NATIVE_MEASUREMENT_FAILED;return p->base.measure_text(p->base.context,r,out,e);
}
static uint8_t *read_file(const char *path,size_t *length){
    FILE *f=fopen(path,"rb");assert(f);assert(!fseek(f,0,SEEK_END));long n=ftell(f);assert(n>0);rewind(f);
    uint8_t *bytes=malloc((size_t)n);assert(bytes);assert(fread(bytes,1,(size_t)n,f)==(size_t)n);assert(!fclose(f));*length=(size_t)n;return bytes;
}
static LpAppleInstance instance(void){LpAppleInstance id=lpai_open();assert(id);assert(!lpai_reserve(id,65536,262144,262144));assert(!lpai_init(id));return id;}
static LpAppleInstance module(const char *path){char error[256]={0};LpAppleInstance id=lpai_open_module(path,error,sizeof error);if(!id)fprintf(stderr,"%s\n",error);assert(id);assert(!lpai_reserve(id,65536,262144,262144));assert(!lpai_init(id));return id;}
static void dispatch(LpAppleInstance id,LpAppleModel *m){
    size_t length=0;const uint8_t *request=lpam_request_bytes(m,&length);assert(request);
    assert(lpai_write_input(id,request,(uint32_t)length)==length);int32_t status=lpai_dispatch(id,(uint32_t)length,262144,262144);assert(status==2);
    uint32_t token=lpai_call_token(id),pn=lpai_public_len(id,token),hn=lpai_held_len(id,token);
    uint8_t *pub=malloc(pn?pn:1),*held=malloc(hn?hn:1);assert(pub&&held);
    assert(lpai_read_public(id,token,pub,pn)==pn);assert(lpai_read_held(id,token,held,hn)==hn);
    char error[256]={0};bool ok=lpam_accept(m,status,pub,pn,held,hn,error,sizeof error);if(!ok)fprintf(stderr,"%s\n",error);assert(ok);
    assert(!lpam_command_count(m)&&!lpam_has_held_commands(m));free(pub);free(held);
}
static void finish(LpAppleInstance id,LpAppleModel *m,bool build){
    LpAppleClock c={0};assert(lpam_clock(m,&c));
    if(build){LpNativeError e={0};LpNativeStatus s=lpam_build_frame(m,0,LP_NATIVE_MOTION_AT_REST,&e);if(s)fprintf(stderr,"frame: %s\n",e.message);assert(s==LP_NATIVE_READY);}
    for(unsigned i=0;c.phase!=LP_PHASE_IDLE&&i<8;i++){assert(lpam_prepare_ack(m));dispatch(id,m);assert(lpam_clock(m,&c));}
    assert(c.phase==LP_PHASE_IDLE);
}
static bool frame_count(const LpNativeFrame *frame,const char *value){
    const LpViewMirror *mirror=lp_native_frame_mirror(frame);
    for(size_t i=0;i<mirror->bucket_cap;i++){const LpMirrorNode *n=mirror->buckets[i];if(n&&n->kind==LP_NODE_TEXT&&n->value&&!strcmp(n->value,value))return true;}return false;
}
static void count_is(LpAppleModel *m,const char *value){LpNativeFrame *f=lpam_acquire_frame(m);assert(f&&frame_count(f,value));lp_native_frame_release(f);}
static LpColor background(const LpNativeFrame *frame){
    const LpViewMirror *mirror=lp_native_frame_mirror(frame);
    for(size_t i=0;i<mirror->bucket_cap;i++){const LpMirrorNode *n=mirror->buckets[i];if(n&&!n->has_parent){const LpLayoutNode *layout=lp_native_frame_find(frame,n->id);assert(layout&&layout->width>0&&layout->height>0);return layout->visual.background_color;}}abort();
}
static void click(LpAppleInstance id,LpAppleModel *m){
    LpNativeFrame *f=lpam_acquire_frame(m);const LpViewMirror *mirror=lp_native_frame_mirror(f);uint32_t button=UINT32_MAX;
    for(size_t i=0;i<mirror->bucket_cap;i++){const LpMirrorNode *n=mirror->buckets[i];if(n&&n->kind==LP_NODE_BUTTON&&n->label&&!strcmp(n->label,"Increment"))button=n->id;}
    lp_native_frame_release(f);assert(button!=UINT32_MAX);LpElementEvent event={.kind=LP_EVENT_CLICK};assert(lpam_prepare_element(m,button,&event));dispatch(id,m);finish(id,m,true);
}
static void *foreign(void *pointer){LpAppleModel *m=pointer;LpAppleClock clock={0};LpNativeError error={0};assert(!lpam_clock(m,&clock));assert(!lpam_prepare_drain(m));assert(lpam_build_frame(m,0,LP_NATIVE_MOTION_AT_REST,&error)==LP_NATIVE_INVALID_INPUT);lpam_free(m);return NULL;}
int main(int argc,char **argv){
    assert(argc==6);size_t wn=0,bn=0;uint8_t *white=read_file(argv[3],&wn),*blue=read_file(argv[4],&bn);
    Provider *provider=calloc(1,sizeof(*provider));assert(provider);atomic_init(&provider->refs,1);
    LpPangoFontDirectory directory={argv[5],false};LpPangoFontConfig config={false,&directory,1};size_t missing=0;
    assert(lp_measurer_create(1,1,&config,&provider->tm,&missing)==LP_PANGO_READY&&!missing);provider->base=lp_measurer_pango_callbacks(provider->tm);
    LpNativeHostCallbacks callbacks={.context=provider,.retain_context=provider_retain,.release_context=provider_release,.font_metrics=metrics,.measure_text=measure,.font_environment_id=provider->base.font_environment_id};
    LpNativeError error={0};LpAppleModel *old=lpam_create((LpEpoch){42,1,1},&callbacks,lp_viewport_make(1280,800,1,1,false),white,wn,&error);assert(old);
    LpAppleInstance live=instance();assert(lpam_prepare_initialize(old));dispatch(live,old);finish(live,old,true);click(live,old);click(live,old);count_is(old,"2");
    LpNativeFrame *old_lease=lpam_acquire_frame(old);assert(old_lease&&background(old_lease)==0xffffffffu);
    LpAppleStyleCandidate *styles=lpam_prepare_styles(old,blue,bn,0,LP_NATIVE_MOTION_AT_REST,&error);assert(styles);
    LpNativeFrame *blue_lease=lpam_acquire_style_frame(styles);assert(blue_lease&&background(blue_lease)==0xff123456u);count_is(old,"2");
    assert(lpam_commit_styles(old,styles));assert(!lpam_commit_styles(old,styles));lpam_free_styles(styles);assert(background(old_lease)==0xffffffffu);
    uint8_t *checkpoint=NULL;uint32_t checkpoint_len=0;assert(!lpai_checkpoint(live,&checkpoint,&checkpoint_len));
    LpAppleInstance bad=module(argv[2]);LpAppleModel *bad_model=lpam_candidate(old,2,blue,bn,&error);assert(bad_model);
    assert(lpai_restore(bad,checkpoint,checkpoint_len,2)!=0);lpai_free_bytes(checkpoint);assert(!lpai_close(bad));lpam_free(bad_model);click(live,old);count_is(old,"3");
    styles=lpam_prepare_styles(old,white,wn,0,LP_NATIVE_MOTION_AT_REST,&error);assert(styles);click(live,old);count_is(old,"4");assert(!lpam_commit_styles(old,styles));lpam_free_styles(styles);
    provider->fail=true;assert(!lpam_prepare_styles(old,white,wn,0,LP_NATIVE_MOTION_AT_REST,&error));provider->fail=false;count_is(old,"4");assert(frame_count(blue_lease,"2"));
    assert(!lpam_prepare_styles(old,(const uint8_t *)"broken",6,0,LP_NATIVE_MOTION_AT_REST,&error));count_is(old,"4");
    LpAppleInstance failed=module(argv[1]);LpAppleModel *failed_model=lpam_candidate(old,2,blue,bn,&error);assert(failed_model);assert(!lpai_checkpoint(live,&checkpoint,&checkpoint_len));assert(!lpai_restore(failed,checkpoint,checkpoint_len,2));lpai_free_bytes(checkpoint);
    assert(lpam_prepare_initialize(failed_model));dispatch(failed,failed_model);provider->fail=true;assert(lpam_build_frame(failed_model,0,LP_NATIVE_MOTION_AT_REST,&error)!=LP_NATIVE_READY);provider->fail=false;
    assert(!lpam_acquire_frame(failed_model));assert(!lpai_close(failed));lpam_free(failed_model);click(live,old);count_is(old,"5");
    pthread_t thread;assert(!pthread_create(&thread,NULL,foreign,old));assert(!pthread_join(thread,NULL));count_is(old,"5");
    LpAppleInstance next=module(argv[1]);LpAppleModel *candidate=lpam_candidate(old,2,blue,bn,&error);assert(candidate);assert(!lpai_checkpoint(live,&checkpoint,&checkpoint_len));assert(!lpai_restore(next,checkpoint,checkpoint_len,2));lpai_free_bytes(checkpoint);
    assert(lpam_prepare_initialize(candidate));dispatch(next,candidate);finish(next,candidate,true);count_is(candidate,"5");
    assert(!lpai_close(live));lpam_free(old);assert(frame_count(old_lease,"2")&&background(old_lease)==0xffffffffu);assert(frame_count(blue_lease,"2")&&background(blue_lease)==0xff123456u);
    click(next,candidate);count_is(candidate,"7");assert(!lpai_close(next));lpam_free(candidate);
    lp_native_frame_release(old_lease);lp_native_frame_release(blue_lease);provider_release(provider);free(white);free(blue);
    puts("PASS actual Lean + shared C/Pango owning frames: retained5->new7, staged CSS, incompatible/stale/style/measurement refusal, old frame leases survive retirement; Apple UI/signing unrun");return 0;
}
