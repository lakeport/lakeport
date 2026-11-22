#define _POSIX_C_SOURCE 200809L
#define LAKEPORT_HOST_NO_MAIN 1
#include <assert.h>
#include <stdbool.h>
#include <stdint.h>
#include <stddef.h>
struct HostApp;
static bool capture_span(struct HostApp*,uint64_t,uint64_t,uint64_t,const char*,size_t);
static bool capture(struct HostApp*,uint64_t,uint64_t,uint64_t,const char*);
#define LAKEPORT_TEST_EFFECT_RESP_HOOK capture_span
#include "../../linux/lakeport_linux_host.c"
uint32_t lp_open(void) { return 1; }
int32_t lp_reserve(uint32_t h,uint32_t i,uint32_t p,uint32_t held) { (void)h;(void)i;(void)p;(void)held;return 0; }
int32_t lp_release(uint32_t h) { (void)h;return 0; }
/* Stubs for LP2 symbols referenced by unused session helpers in lakeport_linux_host.c */
uint32_t lp_glue_abi(void) { return LP_GLUE_ABI; }
uint32_t lp_wire_schema(void) { return LP_WIRE_SCHEMA; }
int32_t  lp_init(uint32_t handle) { (void)handle; return LP_OK; }
int32_t  lp_dispose(uint32_t handle) { (void)handle; return LP_OK; }
uint32_t lp_lifecycle(uint32_t handle) { (void)handle; return LP_UNINIT; }
uint32_t lp_in_cap(uint32_t handle) { (void)handle; return 65536u; }
uint32_t lp_public_cap(uint32_t handle) { (void)handle; return 65536u; }
uint32_t lp_held_cap(uint32_t handle) { (void)handle; return 65536u; }
uintptr_t lp_in_buf(uint32_t handle) { (void)handle; return 0u; }
int32_t  lp_dispatch(uint32_t handle, uint32_t a, uint32_t b, uint32_t c) { (void)handle; (void)a; (void)b; (void)c; return LP_E_CONTRACT; }
uint32_t lp_call_token(uint32_t handle) { (void)handle; return 0u; }
uintptr_t lp_public_buf(uint32_t handle, uint32_t t) { (void)handle; (void)t; return 0u; }
uint32_t lp_public_len(uint32_t handle, uint32_t t) { (void)handle; (void)t; return 0u; }
uintptr_t lp_held_buf(uint32_t handle, uint32_t t) { (void)handle; (void)t; return 0u; }
uint32_t lp_held_len(uint32_t handle, uint32_t t) { (void)handle; (void)t; return 0u; }





static unsigned acks,quota_errors,duplicate_errors,successes;static bool stream_mode;
static void event(uint64_t tag,uint64_t id,uint64_t code,const char *data,size_t n) {
 if(tag==14){acks++;return;}
 if(tag==13){assert(id==7 && code==0 && n==22 && !memcmp(data,"http_concurrency_limit",22));quota_errors++;return;}
 assert(tag==11);LpByteBuf wire;lp_buf_init(&wire);assert(lp_codec_encode_effect_resp(tag,id,code,data,n,&wire));
 LpDataPayload decoded;assert(lp_data_decode(wire.data,wire.len,&decoded,NULL,0));const LpDataTerm *p=decoded.term->b->b->b;assert(p->blob_len==n && !memcmp(p->blob,data,n));
 char *h=NULL,*b=NULL;size_t hn=0,bn=0;assert(lp_wire_unpack_pair_n(data,n,&h,&hn,&b,&bn));
 if(code==0){if(bn==22 && !memcmp(b,"http_concurrency_limit",22))quota_errors++;else {assert(bn==17 && !memcmp(b,"duplicate_http_id",17));duplicate_errors++;}}
 else {assert(code==200 && bn==2 && !memcmp(b,"ok",2));successes++;}
 free(h);free(b);lp_data_payload_free(&decoded);lp_buf_free(&wire);
}

static bool capture_span(HostApp *a,uint64_t tag,uint64_t id,uint64_t code,const char *p,size_t n){(void)a;event(tag,id,code,p,n);return true;}
static bool capture(HostApp *a,uint64_t tag,uint64_t id,uint64_t code,const char *p){(void)a;event(tag,id,code,p,strlen(p));return true;}
static bool start(HostApp *a,uint64_t id,const char *url){char target[2048];int count=snprintf(target,sizeof(target),"%s?id=%llu",url,(unsigned long long)id);assert(count>0 && (size_t)count<sizeof(target));char *x=lp_wire_pack_pair("GET",target),*y=lp_wire_pack_pair("","");assert(x&&y);LpEffectReq r={stream_mode?13u:12u,id,x,y,strlen(x),strlen(y),true};bool ok=native_http_start(a,&r,stream_mode);free(x);free(y);return ok;}
static bool cancel(HostApp *a,uint64_t target){char text[32];snprintf(text,sizeof(text),"%llu",(unsigned long long)target);LpEffectReq r={14,10000+target,text,"",strlen(text),0,true};return native_http_cancel_span(a,&r);}
static bool malformed_duplicate(HostApp *app,const char *url,bool bad_wire){LpWireHeader h={"Bad Name","fixture"};char *headers=lp_wire_encode_headers(&h,1),*a=lp_wire_pack_pair("GET",url),*b=lp_wire_pack_pair(headers,"");assert(a&&b&&headers);LpEffectReq r={12,1,a,b,strlen(a),strlen(b),true};if(bad_wire){r.arg1="broken";r.arg1_len=6;}bool ok=native_http_start(app,&r,false);free(headers);free(a);free(b);return ok;}

int main(int argc,char **argv){
 assert(argc==3);HostApp app;memset(&app,0,sizeof(app));app.cfg.headless=true;
 if(!strcmp(argv[2],"history-active")){
  assert(start(&app,5000,argv[1]));puts("started1");fflush(stdout);char go[16];assert(fgets(go,sizeof(go),stdin));
  for(uint64_t i=0;i<256;i++){assert(cancel(&app,i));}
  assert(acks==256);
  assert(!cancel(&app,5000) && acks==256 && app.http->admission_closed);
  bool done=false;gint64 until=g_get_monotonic_time()+3*G_TIME_SPAN_SECOND;
  while(!done && g_get_monotonic_time()<until){g_mutex_lock(&app.http->lock);done=g_atomic_int_get(&app.http->reqs->finished);g_mutex_unlock(&app.http->lock);g_usleep(1000);}assert(done);
  assert(!start(&app,5000,argv[1]));native_http_cleanup(&app);puts("history exhaustion physically cancelled active target/noACK PASS");return 0;
 }
 if(!strcmp(argv[2],"reap")){
  for(unsigned i=0;i<64;i++){
   assert(start(&app,100+i,argv[1]));gint64 until=g_get_monotonic_time()+3*G_TIME_SPAN_SECOND;
   while(successes<i+1 && g_get_monotonic_time()<until){native_async_drain_once(&app);g_usleep(1000);}assert(successes==i+1);
   g_mutex_lock(&app.http->lock);size_t retained=0;for(NativeHttpReq *r=app.http->reqs;r;r=r->next)retained++;g_mutex_unlock(&app.http->lock);assert(retained<=2);
  }
  native_http_cleanup(&app);puts("64 actual sequential responses/reaping PASS");return 0;
 }
 if(!strcmp(argv[2],"history")){
  for(uint64_t i=0;i<256;i++){assert(cancel(&app,i));}
  assert(acks==256 && app.http->cancelled_count==256 && !app.http->reqs);
  assert(cancel(&app,0) && acks==257 && app.http->cancelled_count==256);
  assert(!cancel(&app,256) && acks==257 && app.http->admission_closed);
  assert(!start(&app,0,argv[1]) && !start(&app,999,argv[1]) && !app.http->reqs);
  native_http_cleanup(&app);assert(cancel(&app,0) && app.http->cancelled_count==1 && !app.http->admission_closed);native_http_cleanup(&app);puts("history failclosed/reset PASS");return 0;
 }
 for(uint64_t i=1;i<=4;i++){assert(start(&app,i,argv[1]));}
 puts("started4");fflush(stdout);char go[16];assert(fgets(go,sizeof(go),stdin));
 assert(start(&app,5,argv[1]) && quota_errors==1);stream_mode=true;assert(start(&app,7,argv[1]) && quota_errors==2);stream_mode=false;assert(!start(&app,1,argv[1]) && duplicate_errors==0);assert(!malformed_duplicate(&app,argv[1],false));assert(!malformed_duplicate(&app,argv[1],true));
 assert(cancel(&app,1));gint64 until=g_get_monotonic_time()+3*G_TIME_SPAN_SECOND;bool done=false;
 while(!done && g_get_monotonic_time()<until){g_mutex_lock(&app.http->lock);for(NativeHttpReq *r=app.http->reqs;r;r=r->next)if(r->req_id==1)done=g_atomic_int_get(&r->finished);g_mutex_unlock(&app.http->lock);g_usleep(1000);}assert(done);
 assert(start(&app,6,argv[1]));until=g_get_monotonic_time()+3*G_TIME_SPAN_SECOND;
 while(!successes && g_get_monotonic_time()<until){native_async_drain_once(&app);g_usleep(1000);}assert(successes==1);
 for(uint64_t i=2;i<=4;i++){assert(cancel(&app,i));}
 native_http_cleanup(&app);assert(acks==4 && quota_errors==2 && duplicate_errors==0);puts("active4/quota/duplicate/physical-cancel/reuse PASS");return 0;
}
