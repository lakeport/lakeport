#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdio.h>
#include <assert.h>
#include <stdlib.h>
#include <stdint.h>
#include <stdbool.h>
#include <string.h>
#include "effects_win.h"
#include "lp_native_pure.h"
typedef struct HostApp {LpEffectReq *queued_effects;size_t queued_effect_count,queued_effect_cap;bool terminal;char terminal_msg[256];} HostApp;
#include "queue_under_test.inc"
static LpwAsyncManager async_manager;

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
 admitted=lpw_http_async_execute_request(&async_manager, ".",&request);
#else
 admitted=native_http_start(&app,&request,false);
#endif
 assert(admitted);lp_effect_req_free(&request);
#ifdef _WIN32
 LpwAsyncEvent *event=NULL;ULONGLONG until=GetTickCount64()+15000;
 while(!event && GetTickCount64()<until){event=lpw_async_drain(&async_manager);if(!event)Sleep(1);}
#else
 NativeAsyncEvent *event=NULL;gint64 until=g_get_monotonic_time()+10*G_TIME_SPAN_SECOND;
 while(!event && g_get_monotonic_time()<until){event=native_async_take_events(app.http);if(!event)g_usleep(1000);}
#endif
 assert(event && event->tag==11 && event->http_span && !event->next);
 save_response(argv[1],"async.resp",event->tag,event->req_id,event->code,event->payload,event->payload_len);
#ifdef _WIN32
 lpw_async_free_events(event);lpw_async_shutdown(&async_manager);
#else
 free(event->payload);free(event);native_http_cleanup(&app);
#endif
 free(app.queued_effects);puts("native decoded actual Lean requests, cloned queue, executed HTTP and encoded responses");return 0;
}
