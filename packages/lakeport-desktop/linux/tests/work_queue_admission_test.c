/* Actual host work queues. Session exports abort; no fabricated application result. */
#define _POSIX_C_SOURCE 200809L
#define LAKEPORT_HOST_NO_MAIN 1
#include <assert.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>
#include <stdio.h>
#include <glib.h>
static bool fail_malloc,fail_realloc,fail_attach,cancel_on_response;
static guint test_attach(GSource *s,GMainContext *c){if(fail_attach){fail_attach=false;return 0;}return g_source_attach(s,c);}
static void *test_malloc(size_t size){if(fail_malloc){fail_malloc=false;return NULL;}return malloc(size);}
static void *test_realloc(void *p,size_t size){if(fail_realloc){fail_realloc=false;return NULL;}return realloc(p,size);}
struct HostApp;
static unsigned response_attempts;
static bool reject_response(struct HostApp *a,uint64_t k,uint64_t r,uint64_t s,const char *p,size_t n);
#define LAKEPORT_TEST_EFFECT_RESP_HOOK reject_response
#define g_source_attach test_attach
#define malloc test_malloc
#define realloc test_realloc
#include "../lakeport_linux_host.c"
#undef g_source_attach
#undef malloc
#undef realloc
static bool reject_response(struct HostApp *a,uint64_t k,uint64_t r,uint64_t s,const char *p,size_t n){(void)a;(void)k;(void)r;(void)s;(void)p;(void)n;response_attempts++;if(cancel_on_response){host_cancel_work_timers(a);GSource *current=g_main_current_source();if(current)g_source_destroy(current);}return false;}
static void no_runtime(void){fputs("unexpected session call in queue admission test\n",stderr);abort();}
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
static void clear_effects(HostApp *app){for(size_t i=0;i<app->queued_effect_count;i++)lp_effect_req_free(&app->queued_effects[i]);free(app->queued_effects);}
int main(void){
 HostApp app={0};app.cfg.headless=true;
 LpEffectReq request={.op_tag=8,.req_id=1,.arg1="light",.arg2="",.arg1_len=5,.arg2_len=0,.arg_lengths_known=true};
 queue_effect_req(&app,&request);assert(!app.terminal&&app.queued_effect_count==1);
 LpEffectReq *held=app.queued_effects;char *arg=held[0].arg1;
 fail_malloc=true;host_process_queued_work(&app,true);
 assert(app.terminal&&app.queued_effect_count==1&&app.queued_effects==held&&held[0].arg1==arg&&!strcmp(arg,"light")&&!response_attempts);
 clear_effects(&app);
 app=(HostApp){0};fail_realloc=true;queue_timer(&app,1,10);
 assert(app.terminal&&!app.pending_timer_count&&!app.pending_timers);
 app=(HostApp){0};app.pending_timer_count=app.pending_timer_cap=SIZE_MAX/sizeof(PendingTimer);
 queue_timer(&app,1,10);assert(app.terminal&&!app.pending_timers&&app.pending_timer_count==SIZE_MAX/sizeof(PendingTimer));
 app=(HostApp){0};app.cfg.headless=true;queue_timer(&app,2,10);PendingTimer *timers=app.pending_timers;
 fail_malloc=true;host_process_queued_work(&app,true);
 assert(app.terminal&&app.pending_timer_count==1&&app.pending_timers==timers&&timers[0].req_id==2&&!response_attempts);free(timers);
 /* Rejected first delivery must still release the remaining owned batch spans. */
 app=(HostApp){0};app.cfg.headless=true;queue_effect_req(&app,&request);request.req_id=2;queue_effect_req(&app,&request);
 host_process_queued_work(&app,true);assert(app.terminal&&!app.queued_effect_count&&response_attempts==1);clear_effects(&app);

 /* Duration is never narrowed to GLib's single-source uint32 interval. */
 app=(HostApp){0};app.cfg.headless=true;
 request=(LpEffectReq){.op_tag=6,.req_id=3,.arg1="4294967303",.arg2="",.arg1_len=10,.arg_lengths_known=true};
 queue_effect_req(&app,&request);host_process_queued_work(&app,false);
 assert(!app.terminal&&app.pending_timer_count==1&&app.pending_timers[0].delay_ms==UINT64_C(4294967303));
 clear_effects(&app);free(app.pending_timers);
 app=(HostApp){0};app.cfg.headless=true;request.arg1="18446744073709551616";request.arg1_len=20;
 queue_effect_req(&app,&request);host_process_queued_work(&app,false);assert(app.terminal&&!app.pending_timer_count);clear_effects(&app);
 /* Failure to attach rolls back source/context ownership, without leaking. */
 app=(HostApp){0};fail_attach=true;assert(!host_schedule_work_timer(&app,1,10));assert(app.terminal&&!app.work_timers);
 app=(HostApp){0};fail_malloc=true;assert(!host_schedule_work_timer(&app,1,10));assert(app.terminal&&!app.work_timers);
 /* Exercise exact chunk progression without waiting forty-nine days. */
 HostApp other={0};app=(HostApp){0};
 assert(host_schedule_work_timer(&app,4,UINT64_C(4294967303)));
 assert(host_schedule_work_timer(&other,5,UINT64_C(4294967303)));
 HostWorkTimer *first=app.work_timers;assert(first->chunk_ms==UINT32_MAX);
 GSource *first_source=g_source_ref(first->source);
 assert(on_host_work_timer(first)==G_SOURCE_REMOVE);
 assert(app.work_timers!=first&&app.work_timers->remaining_ms==8&&app.work_timers->chunk_ms==8&&response_attempts==1);
 g_source_destroy(first_source);g_source_unref(first_source);
 host_cancel_work_timers(&app);assert(!app.work_timers&&other.work_timers);host_cancel_work_timers(&other);assert(!other.work_timers);
 /* Actual GLib callback may synchronously destroy itself during result delivery. */
 app=(HostApp){0};cancel_on_response=true;assert(host_schedule_work_timer(&app,6,0));
 while(!app.terminal)g_main_context_iteration(NULL,true);
 assert(!app.work_timers&&response_attempts==2);cancel_on_response=false;
 /* Cancelled callbacks cannot touch a destroyed owner in a later context iteration. */
 HostApp *gone=calloc(1,sizeof(*gone));assert(gone&&host_schedule_work_timer(gone,7,0));
 host_cancel_work_timers(gone);free(gone);g_usleep(3000);g_main_context_iteration(NULL,false);assert(response_attempts==2);
 puts("PASS owned timer sources: exact uint64/chunks, overflow/attach/allocation refusal, two owners, callback reentry and cancel-before-owner-free");
 puts("PASS actual work queue allocation/capacity refusal preserves pending ownership; terminal delivery releases unexecuted batch without retry");
}
