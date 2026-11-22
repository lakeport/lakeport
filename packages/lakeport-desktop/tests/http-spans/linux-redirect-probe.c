#define _POSIX_C_SOURCE 200809L
#define LAKEPORT_HOST_NO_MAIN 1
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <assert.h>
struct HostApp;
static bool capture(struct HostApp*,uint64_t,uint64_t,uint64_t,const char*);
static bool capture_span(struct HostApp*,uint64_t,uint64_t,uint64_t,const char*,size_t);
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



static LpWireHeader fixture_headers[]={
 {"Authorization","Bearer synthetic-redirect-fixture"},{"Cookie","redirect_fixture=not-a-secret"},
 {"Proxy-Authorization","Basic synthetic-fixture"},{"Host","fixture.invalid"},
 {"Content-Type","application/x-fixture"},{"Content-Encoding","identity"},
 {"Content-Language","en"},{"Content-Location","/old-body"},{"X-Fixture","kept"}};
static size_t fixture(const char *name,const char **method){*method=name;return sizeof(fixture_headers)/sizeof(*fixture_headers);}

static bool done;static char stream_bytes[60001];static size_t stream_length;
static void result(uint64_t tag,uint64_t id,uint64_t code,const char *payload,size_t len){
 LpByteBuf wire;lp_buf_init(&wire);assert(lp_codec_encode_effect_resp(tag,id,code,payload,len,&wire));LpDataPayload decoded;assert(lp_data_decode(wire.data,wire.len,&decoded,NULL,0));const LpDataTerm *p=decoded.term->b->b->b;assert(p->blob_len==len && !memcmp(p->blob,payload,len));if(tag==12){assert(len<=60000-stream_length);memcpy(stream_bytes+stream_length,payload,len);stream_length+=len;lp_data_payload_free(&decoded);lp_buf_free(&wire);return;}if(tag==13 && code==200){payload=stream_bytes;len=stream_length;}
 char *h=NULL,*b=NULL;size_t hn=0,bn=0;assert(tag==11||tag==13);if(tag==11){assert(lp_wire_unpack_pair_n(payload,len,&h,&hn,&b,&bn));}else{b=(char *)malloc(len+1u);assert(b);memcpy(b,payload,len);b[len]=0;bn=len;}size_t encoded_len=0;char *encoded=lp_base64_encode((const uint8_t *)b,bn,&encoded_len);assert(encoded);printf("%llu %zu %s\n",(unsigned long long)code,bn,encoded);fflush(stdout);free(encoded);free(h);free(b);lp_data_payload_free(&decoded);lp_buf_free(&wire);done=true;}

static bool capture_span(HostApp *app,uint64_t tag,uint64_t id,uint64_t code,const char *payload,size_t len){(void)app;result(tag,id,code,payload,len);return true;}
static bool capture(HostApp *app,uint64_t tag,uint64_t id,uint64_t code,const char *payload){return capture_span(app,tag,id,code,payload,strlen(payload));}
int main(int argc,char **argv){const char *ca=getenv("LAKEPORT_TEST_CA");if(ca){GError *error=NULL;GTlsDatabase *db=g_tls_file_database_new(ca,&error);assert(db && !error);g_tls_backend_set_default_database(g_tls_backend_get_default(),db);g_object_unref(db);}assert(argc==3||argc==4);bool is_stream=argc==4;const char *method=NULL;size_t count=fixture(argv[1],&method);char *headers=lp_wire_encode_headers(fixture_headers,count),*a=lp_wire_pack_pair(method,argv[2]),*b=lp_wire_pack_pair(headers,(!strcmp(method,"HEAD")||!strcmp(method,"GET"))?"":"fixture-body");assert(a&&b&&headers);LpEffectReq request={is_stream?13u:12u,1,a,b,strlen(a),strlen(b),true};HostApp app;memset(&app,0,sizeof(app));app.cfg.headless=true;bool admitted=native_http_start(&app,&request,is_stream);free(headers);free(a);free(b);if(!admitted)return 4;
 gint64 until=g_get_monotonic_time()+10*G_TIME_SPAN_SECOND;while(!done && g_get_monotonic_time()<until){NativeAsyncEvent *e=app.http?native_async_take_events(app.http):NULL;while(e){NativeAsyncEvent *next=e->next;assert(e->is_http);result(e->tag,e->req_id,e->code,e->payload,e->payload_len);free(e->payload);free(e);e=next;}g_usleep(1000);}native_http_cleanup(&app);return done?0:3;}
