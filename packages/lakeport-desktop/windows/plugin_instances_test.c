#include <assert.h>
#include <stdio.h>
#define LP_PLUGIN_TEST
#include "effects_win.c"
static LakeportPluginCall captured, cancelled;
static size_t captured_len;
static char captured_bytes[4];
static void invoke(LakeportPluginCall c,const char *m,const char *p,size_t n,void *u){(void)m;(void)u;captured=c;captured_len=n;if(n<=sizeof(captured_bytes)&&n)memcpy(captured_bytes,p,n);}
static void cancel(LakeportPluginCall c,void *u){(void)u;cancelled=c;assert(!lakeport_plugin_emit_event(c,"x",1));}
static LakeportPluginCall start(LpwPluginOwner *o,uint64_t role){
 LpEffectReq r={0};r.op_tag=role;r.req_id=7;r.arg1="test|m";r.arg1_len=6;r.arg2="";
 assert(lpw_plugin_execute(o,&r));return captured;
}
static HANDLE worker_started;
static DWORD WINAPI worker(void *p){LakeportPluginCall c=*(LakeportPluginCall *)p;assert(lakeport_plugin_emit_event(c,"x",1));SetEvent(worker_started);for(int i=0;i<10000;i++)lakeport_plugin_emit_event(c,"x",1);return 0;}
#ifdef LP_TEST_TRANSPORT
extern void lakeport_transport_windows_register(void);
static void transport_test(void) {
 lakeport_transport_windows_register();
 for(int role=16;role<=17;role++)for(int stage=1;stage<=3;stage++){
  LpwPluginOwner failed={0},healthy={0};LpEffectReq f={0};f.op_tag=role;f.req_id=7;
  f.arg1=role==17?"dev.lakeport.transport|owner.stream.v2":"dev.lakeport.transport|capabilities.v1";f.arg1_len=strlen(f.arg1);f.arg2="";
  g_plugin_fail_stage=stage;assert(lpw_plugin_execute(&failed,&f));g_plugin_fail_stage=0;
  assert(lpw_plugin_faulted(&failed));assert(!lpw_plugin_drain(&failed));
  assert(lpw_plugin_execute(&healthy,&f));assert(!lpw_plugin_faulted(&healthy));
  LpwAsyncEvent *e=lpw_plugin_drain(&healthy);assert(e&&e->tag==(role==17?18:16));lpw_async_free_events(e);lpw_plugin_close(&healthy);
 }
 puts("PASS real registered transport owner callback codec/queue/payload admission failures");
 LpwPluginOwner a={0},b={0};
 LpEffectReq r={0};r.op_tag=16;r.req_id=7;r.arg1="dev.lakeport.transport|capabilities.v1";r.arg1_len=strlen(r.arg1);r.arg2="";
 assert(lpw_plugin_execute(&a,&r));assert(lpw_plugin_execute(&b,&r));
 LpwAsyncEvent *x=lpw_plugin_drain(&a),*y=lpw_plugin_drain(&b);assert(x&&y&&x->req_id==7&&y->req_id==7&&x!=y);lpw_async_free_events(x);lpw_async_free_events(y);
 r.op_tag=17;r.arg1="dev.lakeport.transport|unknown";r.arg1_len=strlen(r.arg1);assert(lpw_plugin_execute(&a,&r));x=lpw_plugin_drain(&a);assert(x&&x->tag==17);lpw_async_free_events(x);
 r.arg1="dev.lakeport.transport|owner.stream.v2";r.arg1_len=strlen(r.arg1);assert(lpw_plugin_execute(&a,&r));assert(lpw_plugin_execute(&b,&r));
 x=lpw_plugin_drain(&a);y=lpw_plugin_drain(&b);assert(x&&y);printf("registered owner.stream.v2 response tags: %llu %llu\n",(unsigned long long)x->tag,(unsigned long long)y->tag);assert(x->tag==18&&y->tag==18);lpw_async_free_events(x);lpw_async_free_events(y);
 lpw_plugin_close(&a);lpw_plugin_close(&b);puts("PASS registered transport callbacks through real registry (capabilities and unknown subscription)");
}
#endif
static void resource_test(void){
 LpwPluginOwner a={0},b={0};LakeportPluginCall x=start(&a,16),y=start(&b,16);
 assert(lakeport_plugin_bind_resource(x,cancel,NULL));assert(lakeport_plugin_resolve(x,"ok",2));
 assert(!lakeport_plugin_resolve(x,"retry",5));lpw_async_free_events(lpw_plugin_drain(&a));
 LakeportPluginCall fault=start(&a,16);g_plugin_fail_stage=2;assert(!lakeport_plugin_resolve(fault,"x",1));g_plugin_fail_stage=0;
 assert(lpw_plugin_faulted(&a));assert(cancelled==x);assert(!lakeport_plugin_retire_resource(x));
 assert(lakeport_plugin_bind_resource(y,cancel,NULL));assert(lakeport_plugin_resolve(y,"ok",2));
 assert(lakeport_plugin_retire_resource(y));assert(!lakeport_plugin_retire_resource(y));lpw_plugin_close(&b);
 puts("PASS consumed producer authority revoked on owner terminal; explicit retirement no cap leak");
}
static void manager_test(void){
 LpwAsyncManager a={0},b={0};
 assert(lpw_async_enqueue(&a,11,7,200,"|a",2,false));
 assert(lpw_async_enqueue(&b,11,7,200,"|b",2,false));
 LpwAsyncEvent *x=lpw_async_drain(&a),*y=lpw_async_drain(&b);
 assert(x&&y&&!memcmp(x->payload,"|a",2)&&!memcmp(y->payload,"|b",2));lpw_async_free_events(x);lpw_async_free_events(y);
 assert(!lpw_async_enqueue(&a,11,7,200,"\xFF",1,false));assert(lpw_async_faulted(&a));
 assert(!lpw_async_enqueue(&a,11,7,200,"|retry",6,false));assert(!lpw_async_faulted(&b));
 assert(lpw_async_enqueue(&b,11,7,200,"|ok",3,false));lpw_async_free_events(lpw_async_drain(&b));
 lpw_async_shutdown(&a);lpw_async_shutdown(&b);
 puts("PASS explicit built-in HTTP manager same-wire isolation, terminal codec admission, no retry");
}
static void fault_test(void){
 for(int stage=1;stage<=4;stage++){
  LpwPluginOwner a={0},b={0};
  LakeportPluginCall x=start(&a,16), sub=start(&a,17), y=start(&b,16);
  assert(!lakeport_plugin_emit_event(x,"x",1));assert(!a.completion_fault);
  assert(!lakeport_plugin_resolve(x,NULL,1));assert(!a.completion_fault);
  g_plugin_fail_stage=stage<4?stage:0;
  assert(!lakeport_plugin_resolve(x,stage==4?"\xFF":"x",1));g_plugin_fail_stage=0;
  assert(!lakeport_plugin_resolve(x,"retry",5));assert(!lakeport_plugin_emit_event(sub,"x",1));
  assert(lpw_plugin_faulted(&a));assert(a.closed);assert(!lpw_plugin_drain(&a));
  AcquireSRWLockExclusive(&g_sdk_lock);for(LpwPluginCap *c=g_calls;c;c=c->next)assert(c->owner!=&a);ReleaseSRWLockExclusive(&g_sdk_lock);
  assert(lakeport_plugin_resolve(y,"ok",2));assert(!lpw_plugin_faulted(&b));lpw_async_free_events(lpw_plugin_drain(&b));lpw_plugin_close(&b);
 }
 puts("PASS completion codec/queue/payload fault terminal, no retry, cap revocation, healthy second owner");
}
int main(void){
#ifdef LP_TEST_TRANSPORT
 transport_test();
#endif
 assert(lakeport_register_plugin("test",invoke,invoke,cancel,NULL));
 resource_test();manager_test();fault_test();
 LpwPluginOwner a={0},b={0};
 LpEffectReq span={0};span.op_tag=16;span.req_id=8;span.arg1="test|m";span.arg1_len=6;char raw[3]={'a',0,'b'};span.arg2=raw;span.arg2_len=3;assert(lpw_plugin_execute(&a,&span));assert(captured_len==3&&!memcmp(captured_bytes,raw,3));assert(lakeport_plugin_resolve(captured,"",0));lpw_async_free_events(lpw_plugin_drain(&a));
 LakeportPluginCall x=start(&a,16),y=start(&b,17);assert(x&&y&&x!=y);
 assert(!lakeport_plugin_emit_event(x,"x",1));assert(!lakeport_plugin_resolve(y,"x",1));
 assert(!lakeport_plugin_resolve(x,NULL,1));assert(!lakeport_plugin_resolve(0,"x",1));

 assert(lakeport_plugin_resolve(x,"a\0b",3));assert(!lakeport_plugin_resolve(x,"x",1));
 assert(lakeport_plugin_emit_event(y,"\xE2\x98\x83",3));assert(lakeport_plugin_emit_event(y,"x",1));
 LpwAsyncEvent *e=lpw_plugin_drain(&a);assert(e&&e->req_id==7&&e->payload_len==3&&!e->next);lpw_async_free_events(e);
 e=lpw_plugin_drain(&b);assert(e&&e->code==0&&e->next&&e->next->code==1);lpw_async_free_events(e);
 AcquireSRWLockExclusive(&g_sdk_lock);g_calls->seq=UINT64_MAX;ReleaseSRWLockExclusive(&g_sdk_lock);assert(!lakeport_plugin_emit_event(y,"x",1));
 lpw_plugin_close(&a);assert(!lakeport_plugin_reject(x,0,"",0));a=(LpwPluginOwner){0};assert(start(&a,16)>y);
 AcquireSRWLockExclusive(&g_sdk_lock);for(LpwPluginCap *c=g_calls;c;c=c->next)if(c->token==y)c->seq=0;ReleaseSRWLockExclusive(&g_sdk_lock);worker_started=CreateEventW(NULL,TRUE,FALSE,NULL);
 HANDLE t=CreateThread(NULL,0,worker,&y,0,NULL);assert(t);WaitForSingleObject(worker_started,INFINITE);lpw_plugin_close(&b);WaitForSingleObject(t,INFINITE);CloseHandle(t);CloseHandle(worker_started);assert(cancelled==y);assert(!lakeport_plugin_emit_event(y,"x",1));
 lpw_plugin_close(&a);a=(LpwPluginOwner){0};
 LakeportPluginCall z=start(&a,17);assert(lakeport_plugin_reject(z,LAKEPORT_PLUGIN_ERR_CANCELLED,"cancel",6));assert(!lakeport_plugin_emit_event(z,"x",1));
 lpw_plugin_close(&a);a=(LpwPluginOwner){0};
 LpEffectReq fail={0};fail.op_tag=16;fail.req_id=7;fail.arg1="test|m";fail.arg1_len=6;fail.arg2="";
 g_plugin_fail_alloc=true;uint64_t before=g_next_call;assert(!lpw_plugin_execute(&a,&fail));assert(g_next_call==before);g_plugin_fail_alloc=false;
 LakeportPluginCall big=start(&a,16);char *large=(char *)malloc(70000);assert(large);memset(large,'a',70000);assert(lakeport_plugin_resolve(big,large,70000));free(large);
 LpwAsyncEvent *largeEvent=lpw_plugin_drain(&a);assert(largeEvent&&largeEvent->payload_len==70000);lpw_async_free_events(largeEvent);
 LakeportPluginCall sub=start(&a,17);fail.op_tag=17;assert(!lpw_plugin_execute(&a,&fail));
 fail.op_tag=18;fail.arg1="7";fail.arg1_len=1;assert(lpw_plugin_execute(&a,&fail));assert(cancelled==sub);assert(!lakeport_plugin_emit_event(sub,"x",1));
 lpw_plugin_close(&a);g_next_call=UINT64_MAX;a=(LpwPluginOwner){0};assert(start(&a,16)==UINT64_MAX);assert(lakeport_plugin_resolve(captured,"",0));
 LpEffectReq r={0};r.op_tag=16;r.arg1="test|m";r.arg1_len=6;r.arg2="";assert(!lpw_plugin_execute(&a,&r));lpw_plugin_close(&a);
 puts("PASS plugin instance ownership, spans, roles, duplicate, close race, reinit, exhaustion");return 0;
}
