#define _POSIX_C_SOURCE 200809L
#include <gtk/gtk.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "lp2_wire_native.h"
typedef struct HostApp { struct NativeWsManager *ws; unsigned closed; } HostApp;
static bool test_record_text(HostApp *, uint64_t, uint64_t, uint64_t, const char *);
static bool host_send_effect_resp(HostApp *, uint64_t, uint64_t, uint64_t, const char *, size_t);
static void host_process_queued_work(HostApp *app, bool immediate) { (void)app;(void)immediate; }
static void host_relayout_and_redraw(HostApp *app) { (void)app; }
#include "native_ws.h"
static const char *mode;
static bool host_send_effect_resp(HostApp *app,uint64_t tag,uint64_t id,uint64_t code,const char *text,size_t text_len) {
 LpByteBuf encoded;lp_buf_init(&encoded);g_assert_true(lp_codec_encode_effect_resp(tag,id,code,text,text_len,&encoded));
 LpDataPayload decoded;g_assert_true(lp_data_decode(encoded.data,encoded.len,&decoded,NULL,0));
 const LpDataTerm *payload=decoded.term->b->b->b;g_assert_cmpuint(payload->blob_len,==,text_len);if(text_len)g_assert_cmpmem(payload->blob,payload->blob_len,text,text_len);
 lp_data_payload_free(&decoded);lp_buf_free(&encoded);
 char *body=g_base64_encode((const guchar *)text,text_len);
 printf("%llu %llu %llu %s\n",(unsigned long long)tag,(unsigned long long)id,(unsigned long long)code,body);g_free(body);fflush(stdout);
 if(tag==10) app->closed++;
 if(tag==7 && !strcmp(mode,"clientclose")) { LpEffectReq r={11,2,"1","cancelled",1,9,true};native_ws_execute(app,&r); }
 return true;
}
static bool test_record_text(HostApp *app,uint64_t tag,uint64_t id,uint64_t code,const char *text){return host_send_effect_resp(app,tag,id,code,text,strlen(text));}

int main(int argc,char **argv) {
 if(argc!=3) return 2;
 mode=argv[2];HostApp app={0};
 const char *ca=getenv("WS_TEST_CA");
 if(ca) { GTlsDatabase *db=g_tls_file_database_new(ca,NULL);if(!db)return 6;g_tls_backend_set_default_database(g_tls_backend_get_default(),db);g_object_unref(db); }
 unsigned rounds=!strcmp(mode,"reconnect")?12:1;
 if (!strcmp(mode,"quota")) {
  for(unsigned i=0;i<5;i++) { LpEffectReq r={9,i+1,argv[1],"",strlen(argv[1]),0,true};native_ws_execute(&app,&r); }
  gint64 until=g_get_monotonic_time()+5*G_TIME_SPAN_SECOND;
  while(app.closed<5 && g_get_monotonic_time()<until) { while(g_main_context_iteration(NULL,FALSE)) {} g_usleep(1000); }
  native_ws_cleanup(&app);return app.closed==5?0:5;
 }
 for(unsigned i=0;i<rounds;i++) {
  LpEffectReq r={9,i+1,argv[1],"",strlen(argv[1]),0,true};native_ws_execute(&app,&r);
  if(!strcmp(mode,"burst")) g_usleep(400000);
  gint64 end=g_get_monotonic_time()+5*G_TIME_SPAN_SECOND;
  while(app.closed<=i && g_get_monotonic_time()<end) { while(g_main_context_iteration(NULL,FALSE)) {} g_usleep(1000); }
  if(app.closed<=i) { native_ws_cleanup(&app);return 3; }
  g_usleep(20000);
 }
 while(g_main_context_iteration(NULL,FALSE)) {}
 if(app.ws && (app.ws->queued_count>64 || app.ws->queued_bytes>1049100)) return 4;
 native_ws_cleanup(&app);return 0;
}
