#define _POSIX_C_SOURCE 200809L
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <assert.h>
#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include "effects_win.h"
#include "lp_native_pure.h"
#else
#include <gtk/gtk.h>
#endif
#include "lp2_wire_native.h"
typedef struct HostApp {
#ifdef _WIN32
 LpwWs *ws;
#else
 struct NativeWsManager *ws;
#endif
 unsigned closed;bool terminal,close_pending,sent_ready;unsigned close_ticks;char terminal_msg[128];
 LpEffectReq *queued_effects;size_t queued_effect_count,queued_effect_cap;
} HostApp;
static bool host_send_effect_resp(HostApp *,uint64_t,uint64_t,uint64_t,const char *,size_t);
#ifndef _WIN32
static void host_process_queued_work(HostApp *app,bool immediate){(void)app;(void)immediate;}
static void host_relayout_and_redraw(HostApp *app){(void)app;}
#include "native_ws.h"
#endif
#include "queue_under_test.inc"
static const char *mode;
static void encoded_request(HostApp *app,const uint8_t *bytes,size_t n){
 LpEffectReq decoded;assert(lp_codec_decode_effect_req(bytes,n,&decoded));
 size_t before=app->queued_effect_count;queue_effect_req(app,&decoded);lp_effect_req_free(&decoded);assert(!app->terminal && app->queued_effect_count==before+1);
 LpEffectReq queued=app->queued_effects[before];app->queued_effect_count=before;
#ifdef _WIN32
 bool admitted=lpw_ws_execute_request(app->ws,&queued);
#else
 bool admitted=native_ws_execute(app,&queued);
#endif
 lp_effect_req_free(&queued);assert(admitted);
}
static void file_request(HostApp *app,const char *path){
 assert(path);FILE *f=fopen(path,"rb");assert(f);assert(!fseek(f,0,SEEK_END));long size=ftell(f);assert(size>=0 && size<=LP_DATA_MAX_BYTES);assert(!fseek(f,0,SEEK_SET));
 uint8_t *bytes=(uint8_t *)malloc(size?(size_t)size:1);assert(bytes);assert(fread(bytes,1,(size_t)size,f)==(size_t)size);assert(!fclose(f));encoded_request(app,bytes,(size_t)size);free(bytes);
}
static void raw_request(HostApp *app,uint64_t op,uint64_t id,const char *a,size_t an,const char *b,size_t bn){
 LpDataCode nat,txt,args,tail,code;memset(&nat,0,sizeof(nat));memset(&txt,0,sizeof(txt));memset(&args,0,sizeof(args));memset(&tail,0,sizeof(tail));memset(&code,0,sizeof(code));
 nat.tag=LP_CODE_NAT;txt.tag=LP_CODE_STRING;args.tag=LP_CODE_PROD;args.a=&txt;args.b=&txt;tail.tag=LP_CODE_PROD;tail.a=&nat;tail.b=&args;code.tag=LP_CODE_PROD;code.a=&nat;code.b=&tail;
 LpDataTerm ot,it,at,bt,pairargs,pairtail,term;memset(&ot,0,sizeof(ot));memset(&it,0,sizeof(it));memset(&at,0,sizeof(at));memset(&bt,0,sizeof(bt));memset(&pairargs,0,sizeof(pairargs));memset(&pairtail,0,sizeof(pairtail));memset(&term,0,sizeof(term));
 uint8_t op_nat[LP_DATA_MAX_NAT_BYTES],id_nat[LP_DATA_MAX_NAT_BYTES];ot.nat_le=op_nat;it.nat_le=id_nat;
 ot.tag=LP_TERM_NAT;ot.nat_len=lp_u64_to_nat(op,ot.nat_le);it.tag=LP_TERM_NAT;it.nat_len=lp_u64_to_nat(id,it.nat_le);
 at.tag=LP_TERM_STRING;at.blob=(uint8_t *)(uintptr_t)a;at.blob_len=an;bt.tag=LP_TERM_STRING;bt.blob=(uint8_t *)(uintptr_t)b;bt.blob_len=bn;
 pairargs.tag=LP_TERM_PAIR;pairargs.a=&at;pairargs.b=&bt;pairtail.tag=LP_TERM_PAIR;pairtail.a=&it;pairtail.b=&pairargs;term.tag=LP_TERM_PAIR;term.a=&ot;term.b=&pairtail;
 LpDataPayload data;memset(&data,0,sizeof(data));data.module_epoch_le[0]=1;data.module_epoch_len=1;data.code=&code;data.term=&term;
 LpByteBuf wire;lp_buf_init(&wire);assert(lp_data_encode(&data,&wire,NULL,0));
 encoded_request(app,wire.data,wire.len);lp_buf_free(&wire);
}

static bool host_send_effect_resp(HostApp *app,uint64_t tag,uint64_t id,uint64_t code,const char *bytes,size_t n){
 LpByteBuf encoded;lp_buf_init(&encoded);assert(lp_codec_encode_effect_resp(tag,id,code,bytes,n,&encoded));
 LpDataPayload p;assert(lp_data_decode(encoded.data,encoded.len,&p,NULL,0));const LpDataTerm *body=p.term->b->b->b;
 assert(body->tag==LP_TERM_STRING && body->blob_len==n && (!n || !memcmp(body->blob,bytes,n)));
#ifdef _WIN32
 size_t used=0;char *b64=lp_base64_encode(body->blob,n,&used);
#else
 char *b64=g_base64_encode(body->blob,n);
#endif
 printf("%llu %llu %llu %s\n",(unsigned long long)tag,(unsigned long long)id,(unsigned long long)code,b64);fflush(stdout);free(b64);
 const char *save=tag==8?getenv("WS_SPAN_RESPONSE_PATH"):(tag==10?getenv("WS_SPAN_CLOSE_RESPONSE_PATH"):NULL);
 if(save){FILE *f=fopen(save,"wb");assert(f);assert(fwrite(encoded.data,1,encoded.len,f)==encoded.len);assert(!fclose(f));}
 lp_data_payload_free(&p);lp_buf_free(&encoded);
 if(tag==10)app->closed++;
 if(tag==9 && id==2)app->sent_ready=true;
 if(tag==7 && !strcmp(mode,"lean"))file_request(app,getenv("WS_SPAN_SEND_PATH"));
 if(tag==8 && !strcmp(mode,"lean"))app->close_pending=true;
 if(tag==7 && !strcmp(mode,"send-text-nul")){
  const char data[]={ '\xEF','\xBB','\xBF','A',0,'|','\\','B','\xF0','\x9F','\x99','\x82' };raw_request(app,10,2,"1",1,data,sizeof(data));
 }
 if(tag==7 && !strcmp(mode,"send-boundary-nul")){
  char *data=(char *)malloc(65000);assert(data);memset(data,'x',65000);data[32499]=0;memcpy(data+64996,"\xF0\x9F\x99\x82",4);raw_request(app,10,2,"1",1,data,65000);free(data);
 }
 if(tag==7 && !strcmp(mode,"send-large-nul")){
  char *data=malloc(100001);assert(data);memset(data,'x',65000);data[65000]=0;memset(data+65001,'y',34996);memcpy(data+99997,"\xF0\x9F\x99\x82",4);raw_request(app,10,2,"1",1,data,100001);free(data);
 }
 if(tag==7 && !strcmp(mode,"send-close-nul")){const char reason[]={'A',0,'B'};raw_request(app,11,2,"1",1,reason,sizeof(reason));}
 if(tag==8 && (!strcmp(mode,"send-text-nul") || !strcmp(mode,"send-boundary-nul") || !strcmp(mode,"send-large-nul")))raw_request(app,11,3,"1",1,"done",4);
 if(tag==7 && !strcmp(mode,"send-empty-binary"))raw_request(app,15,2,"1",1,NULL,0);
 if(tag==15 && !strcmp(mode,"send-empty-binary"))raw_request(app,11,3,"1",1,"done",4);
 return true;
}
#ifndef _WIN32
#endif
static void tick(HostApp *app){
#ifdef _WIN32
 LpwWsEvent *e=lpw_ws_drain(app->ws);while(e){LpwWsEvent *next=e->next;host_send_effect_resp(app,e->tag,e->id,e->code,e->text,e->text_len);free(e->text);free(e);e=next;}Sleep(1);
#else
 (void)app;while(g_main_context_iteration(NULL,FALSE)){}g_usleep(1000);
#endif
 if(app->close_pending && app->sent_ready && ++app->close_ticks>=3){
#ifndef _WIN32
  NativeWs *c=app->ws->connections;g_mutex_lock(&c->write_lock);bool writing=c->writing;g_mutex_unlock(&c->write_lock);if(writing)return;
#endif
  app->close_pending=false;file_request(app,getenv("WS_SPAN_CLOSE_PATH"));
 }
}
static void cleanup(HostApp *app){
#ifdef _WIN32
 lpw_ws_destroy(app->ws);
#else
 native_ws_cleanup(app);
#endif
 for(size_t i=0;i<app->queued_effect_count;i++) {
  lp_effect_req_free(&app->queued_effects[i]);
 }
 free(app->queued_effects);
}
int main(int argc,char **argv){
 if(argc!=3)return 2;
 HostApp app;memset(&app,0,sizeof(app));mode=argv[2];
#ifdef _WIN32
 app.ws=lpw_ws_create(NULL);assert(app.ws);
#endif
 if(!strcmp(mode,"lean"))file_request(&app,getenv("WS_SPAN_CONNECT_PATH"));
 else raw_request(&app,9,1,argv[1],strlen(argv[1]),NULL,0);
#ifdef _WIN32
 ULONGLONG end=GetTickCount64()+15000;while(!app.closed && GetTickCount64()<end)tick(&app);
#else
 gint64 end=g_get_monotonic_time()+15*G_TIME_SPAN_SECOND;while(!app.closed && g_get_monotonic_time()<end)tick(&app);
#endif
 tick(&app);cleanup(&app);return app.closed==1?0:3;
}
