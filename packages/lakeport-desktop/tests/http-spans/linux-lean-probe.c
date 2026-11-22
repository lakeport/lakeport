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

static void load_request(HostApp *app,const char *dir,const char *name,LpEffectReq *out) {
 char path[4096];int used=snprintf(path,sizeof(path),"%s/%s",dir,name);assert(used>0 && (size_t)used<sizeof(path));
 FILE *f=fopen(path,"rb");assert(f);assert(!fseek(f,0,SEEK_END));long size=ftell(f);assert(size>0 && size<=LP_DATA_MAX_BYTES);assert(!fseek(f,0,SEEK_SET));
 uint8_t *bytes=(uint8_t *)malloc((size_t)size);assert(bytes && fread(bytes,1,(size_t)size,f)==(size_t)size);assert(!fclose(f));
 LpEffectReq decoded;assert(lp_codec_decode_effect_req(bytes,(size_t)size,&decoded));free(bytes);
 queue_effect_req(app,&decoded);lp_effect_req_free(&decoded);assert(!app->terminal && app->queued_effect_count==1);
 *out=app->queued_effects[0];app->queued_effect_count=0;assert(out->arg_lengths_known);
}
static void save_response(const char *dir,const char *name,uint64_t tag,uint64_t id,uint64_t status,const char *body,size_t len) {
 LpByteBuf bytes;lp_buf_init(&bytes);assert(lp_codec_encode_effect_resp(tag,id,status,body,len,&bytes));
 char path[4096];int used=snprintf(path,sizeof(path),"%s/%s",dir,name);assert(used>0 && (size_t)used<sizeof(path));FILE *f=fopen(path,"wb");assert(f && fwrite(bytes.data,1,bytes.len,f)==bytes.len);assert(!fclose(f));lp_buf_free(&bytes);
}
int main(int argc,char **argv) {
 if(argc!=2)return 2;
 HostApp app;memset(&app,0,sizeof(app));
#ifndef _WIN32
 app.cfg.headless=true;
#endif
 LpEffectReq request;load_request(&app,argv[1],"sync.req",&request);
 uint64_t status=0;char *body=NULL;size_t len=0;
#ifdef _WIN32
 bool admitted=lpw_http_execute_request(".",&request,&status,&body,&len);
#else
 bool admitted=execute_http_effect_span(&app,&request,&status,&body,&len);
#endif
 assert(admitted);save_response(argv[1],"sync.resp",1,request.req_id,status,body,len);free(body);lp_effect_req_free(&request);
 load_request(&app,argv[1],"async.req",&request);
#ifdef _WIN32
 admitted=lpw_http_async_execute_request(".",&request);
#else
 admitted=native_http_start(&app,&request,false);
#endif
 assert(admitted);lp_effect_req_free(&request);
#ifdef _WIN32
 LpwAsyncEvent *event=NULL;ULONGLONG until=GetTickCount64()+15000;
 while(!event && GetTickCount64()<until){event=lpw_async_drain();if(!event)Sleep(1);}
#else
 NativeAsyncEvent *event=NULL;gint64 until=g_get_monotonic_time()+10*G_TIME_SPAN_SECOND;
 while(!event && g_get_monotonic_time()<until){event=native_async_take_events(app.http);if(!event)g_usleep(1000);}
#endif
 assert(event && event->tag==11 && event->is_http && !event->next);
 save_response(argv[1],"async.resp",event->tag,event->req_id,event->code,event->payload,event->payload_len);
#ifdef _WIN32
 lpw_async_free_events(event);lpw_async_shutdown();
#else
 free(event->payload);free(event);native_http_cleanup(&app);
#endif
 free(app.queued_effects);puts("native decoded actual Lean requests, cloned queue, executed HTTP and encoded responses");return 0;
}

static bool capture_exact(struct HostApp *app,uint64_t tag,uint64_t id,uint64_t code,const char *p,size_t n){
 LpByteBuf b={0};assert(lp_codec_encode_effect_resp(tag,id,code,p,n,&b));lp_buf_free(&b);return capture(app,tag,id,code,p);
}
