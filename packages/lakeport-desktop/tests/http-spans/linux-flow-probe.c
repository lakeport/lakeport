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




static unsigned chunks, ends, acks; static size_t received_bytes; static size_t frame_size; static const char *mode;
static void receive_event(uint64_t tag,uint64_t id,uint64_t code,const char *data,size_t n) {
 if(tag==14){assert(id==2 && code==1);acks++;return;}
 assert(id==1);
 LpByteBuf wire;lp_buf_init(&wire);assert(lp_codec_encode_effect_resp(tag,id,code,data,n,&wire));
 LpDataPayload decoded;assert(lp_data_decode(wire.data,wire.len,&decoded,NULL,0));
 const LpDataTerm *p=decoded.term->b->b->b;assert(p->blob_len==n && (!n||!memcmp(p->blob,data,n)));
 lp_data_payload_free(&decoded);lp_buf_free(&wire);
 if(tag==12){assert(code==chunks && n<=48000u);for(size_t at=0;at<n;at++){size_t pos=received_bytes+at,off=pos%frame_size;char num[9];snprintf(num,sizeof(num),"%08u",(unsigned)(pos/frame_size));assert(data[at]==(off<8?num[off]:'x'));}received_bytes+=n;chunks++;}
 else {assert(tag==13);assert(code==(!strcmp(mode,"oversize")?0u:200u));if(!strcmp(mode,"oversize"))assert(n==15 && !memcmp(data,"sse_frame_limit",15));ends++;}
}

static bool capture_span(HostApp *a,uint64_t tag,uint64_t id,uint64_t code,const char *p,size_t n){(void)a;receive_event(tag,id,code,p,n);return true;}
static bool capture(HostApp *a,uint64_t tag,uint64_t id,uint64_t code,const char *p){(void)a;receive_event(tag,id,code,p,strlen(p));return true;}
int main(int argc,char **argv) {
 assert(argc==5);mode=argv[2];frame_size=(size_t)strtoul(argv[3],NULL,10);unsigned expected=(unsigned)strtoul(argv[4],NULL,10);
 HostApp app;memset(&app,0,sizeof(app));app.cfg.headless=true;
 char *a=lp_wire_pack_pair("GET",argv[1]),*b=lp_wire_pack_pair("","");assert(a&&b);
 LpEffectReq req={13,1,a,b,strlen(a),strlen(b),true};assert(native_http_start(&app,&req,true));free(a);free(b);
 if(strcmp(mode,"oversize") && strncmp(mode,"boundary",8)) {
  gint64 until=g_get_monotonic_time()+5*G_TIME_SPAN_SECOND;size_t count=0,bytes=0;bool done=false;
  do {g_mutex_lock(&app.http->lock);count=bytes=0;for(NativeAsyncEvent *e=app.http->first;e;e=e->next){count++;bytes+=e->payload_len;}done=g_atomic_int_get(&app.http->reqs->finished);g_mutex_unlock(&app.http->lock);if(count>=64||bytes+frame_size>(2u*LP_DATA_MAX_BYTES))break;g_usleep(1000);}while(g_get_monotonic_time()<until);
  assert(count && count<=64 && bytes<=(2u*LP_DATA_MAX_BYTES) && !done);g_usleep(250000);
  g_mutex_lock(&app.http->lock);size_t count2=0,bytes2=0;for(NativeAsyncEvent *e=app.http->first;e;e=e->next){count2++;bytes2+=e->payload_len;}done=g_atomic_int_get(&app.http->reqs->finished);g_mutex_unlock(&app.http->lock);
  assert(count2==count && bytes2==bytes && !done);printf("paused %zu %zu\n",count,bytes);fflush(stdout);
 }
 if(!strcmp(mode,"shutdown")){gint64 t=g_get_monotonic_time();native_http_cleanup(&app);assert(g_get_monotonic_time()-t<2*G_TIME_SPAN_SECOND);puts("shutdown_woke");return 0;}
 if(!strcmp(mode,"cancel")){LpEffectReq cancel={14,2,"1","",1,0,true};gint64 t=g_get_monotonic_time();assert(native_http_cancel_span(&app,&cancel));native_http_wait_all(&app,2*G_TIME_SPAN_SECOND);native_async_drain_once(&app);native_http_cleanup(&app);assert(acks==1 && !chunks && !ends && g_get_monotonic_time()-t<2*G_TIME_SPAN_SECOND);puts("cancel_woke");return 0;}
 gint64 until=g_get_monotonic_time()+10*G_TIME_SPAN_SECOND;
 while(!ends && g_get_monotonic_time()<until){native_async_drain_once(&app);g_usleep(1000);}
 native_http_cleanup(&app);assert(!app.terminal && ends==1 && chunks==expected);printf("complete %u %u\n",chunks,ends);return 0;
}
