#define _POSIX_C_SOURCE 200809L
#define LAKEPORT_HOST_NO_MAIN 1
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <assert.h>
struct HostApp;
static bool capture(struct HostApp*,uint64_t,uint64_t,uint64_t,const char*);
#define LAKEPORT_TEST_EFFECT_RESP_HOOK capture_exact
static bool capture_exact(struct HostApp*,uint64_t,uint64_t,uint64_t,const char*,size_t);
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



static bool finished;static uint64_t result_status;static char *result;
static bool capture(HostApp *app,uint64_t tag,uint64_t id,uint64_t status,const char *text){
 (void)app;(void)id;if(tag==11){finished=true;result_status=status;result=strdup(text);}return true;
}
static void emit_wire(uint64_t tag,uint64_t id,uint64_t code,const char *payload,size_t len) {
 LpByteBuf wire;lp_buf_init(&wire);assert(lp_codec_encode_effect_resp(tag,id,code,payload,len,&wire));
 LpDataPayload decoded;assert(lp_data_decode(wire.data,wire.len,&decoded,NULL,0));const LpDataTerm *p=decoded.term->b->b->b;
 assert(p->blob_len==len && (!len || !memcmp(p->blob,payload,len)));
 char *b64=g_base64_encode(p->blob,p->blob_len);printf("%llu %llu %s\n",(unsigned long long)tag,(unsigned long long)code,b64);fflush(stdout);g_free(b64);lp_data_payload_free(&decoded);lp_buf_free(&wire);
}
int main(int argc,char **argv) {
 if(argc<2 || argc>3)return 2;
 HostApp app;memset(&app,0,sizeof(app));app.cfg.headless=true;
 char *a=lp_wire_pack_pair(argc==3?argv[2]:"GET",argv[1]),*b=lp_wire_pack_pair("","");assert(a&&b);
 LpEffectReq r={13,1,a,b,strlen(a),strlen(b),true};assert(native_http_start(&app,&r,true));free(a);free(b);
 unsigned ends=0;gint64 until=g_get_monotonic_time()+10*G_TIME_SPAN_SECOND;
 while(!ends && g_get_monotonic_time()<until) {
  NativeAsyncEvent *e=native_async_take_events(app.http);
  while(e){NativeAsyncEvent *next=e->next;assert(e->is_http);emit_wire(e->tag,e->req_id,e->code,e->payload,e->payload_len);if(e->tag==13)ends++;g_free(e->payload);g_free(e);e=next;}
  g_usleep(1000);
 }
 native_http_cleanup(&app);return ends==1?0:3;
}

static bool capture_exact(struct HostApp *app,uint64_t tag,uint64_t id,uint64_t code,const char *p,size_t n){
 LpByteBuf b={0};assert(lp_codec_encode_effect_resp(tag,id,code,p,n,&b));lp_buf_free(&b);return capture(app,tag,id,code,p);
}
