#define _POSIX_C_SOURCE 200809L
#define LAKEPORT_HOST_NO_MAIN 1
#include <stdio.h>
#include <stdint.h>
#include <unistd.h>
static uint64_t file_bytes;
static size_t tracked_fread(void *p,size_t size,size_t count,FILE *file){size_t n=fread(p,size,count,file);file_bytes+=(uint64_t)(n*size);return n;}
static ssize_t tracked_read(int fd,void *p,size_t count){ssize_t n=read(fd,p,count);if(n>0)file_bytes+=(uint64_t)n;return n;}
#define fread tracked_fread
#define read tracked_read
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <assert.h>
struct HostApp;
static bool capture(struct HostApp*,uint64_t,uint64_t,uint64_t,const char*);
#define LAKEPORT_TEST_EFFECT_RESP_HOOK capture_exact
static bool capture_exact(struct HostApp*,uint64_t,uint64_t,uint64_t,const char*,size_t);
#include "../../linux/lakeport_linux_host.c"
#undef fread
#undef read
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
static int probe_main(int argc,char **argv){
 if(argc!=3) { return 2; }
 HostApp app;memset(&app,0,sizeof(app));app.cfg.headless=true;
 const char mixed[]={ '\xEF','\xBB','\xBF','A',0,'|','\\','B','\xF0','\x9F','\x99','\x82',0 };
 char *body=NULL;uint64_t status=0;
 if(!strcmp(argv[1],"request")){
  size_t an=0,bn=0;char *a=lp_wire_pack_pair_n("POST",4,argv[2],strlen(argv[2]),&an);char *b=lp_wire_pack_pair_n("",0,mixed,sizeof(mixed)-1,&bn);
  LpEffectReq r={12,1,a,b,an,bn,true};native_http_start(&app,&r,false);free(a);free(b);
  NativeAsyncEvent *event=NULL;
  gint64 until=g_get_monotonic_time()+5*G_TIME_SPAN_SECOND;
  while(!event && g_get_monotonic_time()<until){event=native_async_take_events(app.http);if(!event)g_usleep(1000);}
  if(!event){native_http_cleanup(&app);return 3;}
  assert(event->tag==11 && event->is_http && !event->next);
  LpByteBuf wire;lp_buf_init(&wire);assert(lp_codec_encode_effect_resp(event->tag,event->req_id,event->code,event->payload,event->payload_len,&wire));
  LpDataPayload decoded;assert(lp_data_decode(wire.data,wire.len,&decoded,NULL,0));const LpDataTerm *encoded_payload=decoded.term->b->b->b;
  assert(encoded_payload->blob_len==event->payload_len && !memcmp(encoded_payload->blob,event->payload,event->payload_len));
  char *headers=NULL;size_t header_len=0,count=0;assert(lp_wire_unpack_pair_n((const char *)encoded_payload->blob,encoded_payload->blob_len,&headers,&header_len,&body,&count));
  status=event->code;free(headers);free(event->payload);free(event);lp_data_payload_free(&decoded);lp_buf_free(&wire);native_http_cleanup(&app);
  char *encoded=g_base64_encode((const guchar*)body,count);printf("%llu %zu %s\n",(unsigned long long)status,count,encoded);g_free(encoded);free(body);return 0;
 }else { LpEffectReq req={strcmp(argv[1],"failure")?2:1,1,argv[2],(char *)(uintptr_t)mixed,strlen(argv[2]),sizeof(mixed)-1,true};size_t count=0;
 if(!execute_http_effect_span(&app,&req,&status,&body,&count))return 4;
 char *encoded=g_base64_encode((const guchar*)body,count);printf("%llu %zu %s\n",(unsigned long long)status,count,encoded);g_free(encoded);free(body);return 0; }
 size_t n=body?strlen(body):0;char *b64=g_base64_encode((const guchar*)(body?body:""),n);printf("%llu %zu %s\n",(unsigned long long)status,n,b64);g_free(b64);free(body);return 0;
}

int main(int argc,char **argv){int rc=probe_main(argc,argv);fprintf(stderr,"native_file_bytes=%llu\n",(unsigned long long)file_bytes);return rc;}

static bool capture_exact(struct HostApp *app,uint64_t tag,uint64_t id,uint64_t code,const char *p,size_t n){
 LpByteBuf b={0};assert(lp_codec_encode_effect_resp(tag,id,code,p,n,&b));lp_buf_free(&b);return capture(app,tag,id,code,p);
}
