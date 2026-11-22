#define _POSIX_C_SOURCE 200809L
#include <gtk/gtk.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include "lp2_wire_native.h"
typedef struct HostApp { struct NativeWsManager *ws; unsigned closed; bool disposed; } HostApp;
static bool test_record_text(HostApp *, uint64_t, uint64_t, uint64_t, const char *);
static bool host_send_effect_resp(HostApp *, uint64_t, uint64_t, uint64_t, const char *, size_t);
static void host_process_queued_work(HostApp *app,bool immediate){(void)app;(void)immediate;}
static void host_relayout_and_redraw(HostApp *app){(void)app;}
#include "native_ws.h"
static const char *mode;static gint64 begun;static unsigned counter=2;
static void command(HostApp *app,uint64_t op,uint64_t req,const char *text){LpEffectReq r={op,req,"1",(char *)text,1,strlen(text),true};native_ws_execute(app,&r);}
static void pressure(HostApp *app){char *body=g_strnfill(65000,'x');command(app,10,counter++,body);g_free(body);}
static gboolean cancel_pressure(gpointer data){HostApp *app=data;gint64 start=g_get_monotonic_time();command(app,11,1000,"cancelled");fprintf(stderr,"CANCEL_ADMISSION_MS %lld\n",(long long)((g_get_monotonic_time()-start)/1000));return G_SOURCE_REMOVE;}
static gboolean dispose_pressure(gpointer data){HostApp *app=data;gint64 start=g_get_monotonic_time();native_ws_cleanup(app);app->disposed=true;fprintf(stderr,"DISPOSE_ADMISSION_MS %lld\n",(long long)((g_get_monotonic_time()-start)/1000));return G_SOURCE_REMOVE;}
static bool host_send_effect_resp(HostApp *app,uint64_t tag,uint64_t id,uint64_t code,const char *text,size_t text_len){
 if(app->disposed){fprintf(stderr,"STALE_CALLBACK\n");exit(9);}
 LpByteBuf encoded;lp_buf_init(&encoded);g_assert_true(lp_codec_encode_effect_resp(tag,id,code,text,text_len,&encoded));
 LpDataPayload decoded;g_assert_true(lp_data_decode(encoded.data,encoded.len,&decoded,NULL,0));
 const LpDataTerm *payload=decoded.term->b->b->b;g_assert_cmpuint(payload->blob_len,==,text_len);if(text_len)g_assert_cmpmem(payload->blob,payload->blob_len,text,text_len);
 lp_data_payload_free(&decoded);lp_buf_free(&encoded);
 char *body=g_base64_encode((const guchar *)text,text_len);printf("%llu %llu %llu %s\n",(unsigned long long)tag,(unsigned long long)id,(unsigned long long)code,body);g_free(body);fflush(stdout);
 if(tag==10){app->closed++;fprintf(stderr,"TERMINAL_MS %lld\n",(long long)((g_get_monotonic_time()-begun)/1000));}
 if(tag==7 && !strncmp(mode,"binary:",7))command(app,15,2,mode+7);
 if(tag==15 && !strncmp(mode,"binary:",7))command(app,11,3,"done");
 if(tag==7 && !strcmp(mode,"sends"))for(unsigned i=0;i<6;i++){char text[20];int length=snprintf(text,sizeof(text),"seq-%u",i);g_assert_cmpint(length,>,0);g_assert_cmpuint((unsigned)length,<,sizeof(text));char *b64=g_base64_encode((const guchar *)text,(size_t)length);command(app,i%2?15:10,i+2,i%2?b64:text);g_free(b64);}
 if(tag==7 && !strcmp(mode,"queue"))for(unsigned i=0;i<256 && !app->closed;i++)pressure(app);
 if(tag==7 && (!strcmp(mode,"pressure") || !strcmp(mode,"cancel-pressure") || !strcmp(mode,"dispose-pressure"))){
  g_socket_set_option(g_socket_connection_get_socket(app->ws->connections->connection),SOL_SOCKET,SO_SNDBUF,1024,NULL);
  begun=g_get_monotonic_time();pressure(app);
  if(!strcmp(mode,"cancel-pressure"))g_timeout_add(100,cancel_pressure,app);
  if(!strcmp(mode,"dispose-pressure"))g_timeout_add(100,dispose_pressure,app);
 }
 if(tag==9 && !strcmp(mode,"pressure"))pressure(app);
 if(tag==7 && !strcmp(mode,"dispose-reentrant")){gint64 start=g_get_monotonic_time();native_ws_cleanup(app);app->disposed=true;fprintf(stderr,"DISPOSE_ADMISSION_MS %lld\n",(long long)((g_get_monotonic_time()-start)/1000));}
 return true;
}
static bool test_record_text(HostApp *app,uint64_t tag,uint64_t id,uint64_t code,const char *text){return host_send_effect_resp(app,tag,id,code,text,strlen(text));}

int main(int argc,char **argv){
 if(argc!=3)return 2;
 mode=argv[2];HostApp app={0};begun=g_get_monotonic_time();
 LpEffectReq r={9,1,argv[1],"",strlen(argv[1]),0,true};native_ws_execute(&app,&r);
 gint64 end=g_get_monotonic_time()+15*G_TIME_SPAN_SECOND;
 while(!app.closed && !app.disposed && g_get_monotonic_time()<end){while(g_main_context_iteration(NULL,FALSE)){}g_usleep(1000);}
 bool disposed=app.disposed;native_ws_cleanup(&app);
 for(unsigned i=0;i<250;i++){while(g_main_context_iteration(NULL,FALSE)){}g_usleep(1000);}
 return disposed?app.closed!=0:app.closed!=1;
}
