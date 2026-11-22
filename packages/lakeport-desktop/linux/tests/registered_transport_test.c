#define _POSIX_C_SOURCE 200809L
#define LAKEPORT_HOST_NO_MAIN 1

#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stddef.h>

struct HostApp;

static bool transport_capture(struct HostApp *,uint64_t,uint64_t,uint64_t,const char *,size_t);
#define LAKEPORT_TEST_EFFECT_RESP_HOOK transport_capture

static int failure_stage;
static bool fail_once(unsigned stage) {
 if(failure_stage==(int)stage){failure_stage=0;return false;}return true;
}
#define LAKEPORT_TEST_PLUGIN_ASYNC_ALLOC(stage) fail_once(stage)
#include "../lakeport_linux_host.c"

#include <arpa/inet.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <stdatomic.h>
#include <assert.h>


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


#include <poll.h>
extern void lakeport_transport_linux_register(void);
static HostApp *second_app;
static bool transport_capture(HostApp *app,uint64_t tag,uint64_t id,uint64_t code,const char *body,size_t len){
 (void)app;LpByteBuf bytes={0};g_assert_true(lp_codec_encode_effect_resp(tag,id,code,body,len,&bytes));
 LpDataPayload decoded;g_assert_true(lp_data_decode(bytes.data,bytes.len,&decoded,NULL,0));
 const LpDataTerm *p=decoded.term->b->b->b;g_assert_cmpmem(p->blob,p->blob_len,body,len);
 lp_data_payload_free(&decoded);lp_buf_free(&bytes);
 char *number=g_strdup_printf(app==second_app?"B:%" G_GUINT64_FORMAT:"%" G_GUINT64_FORMAT,id),*label=tag==16?g_strdup("ok"):tag==18?g_strdup("event"):g_strdup_printf("%" G_GUINT64_FORMAT,code);
 char *tail=lp_wire_pack_pair(label,body),*wire=lp_wire_pack_pair(number,tail),*encoded=g_base64_encode((guchar*)wire,strlen(wire));puts(encoded);fflush(stdout);g_free(number);g_free(label);free(tail);free(wire);g_free(encoded);return true;
}
#ifdef LAKEPORT_TRANSPORT_TEST
extern char *lakeport_transport_linux_pull_snapshot(const char *);
extern unsigned lakeport_transport_curl_test_slots(void);
static void inspect_transport(LakeportPluginCall token,const char *method,const char *payload,size_t len,void *u){
 (void)len;(void)u;char *result=!strcmp(method,"__test.physicalSlots")?g_strdup_printf("%u",lakeport_transport_curl_test_slots()):lakeport_transport_linux_pull_snapshot(payload);
 if(result){g_assert_true(lakeport_plugin_resolve(token,result,strlen(result)));g_free(result);}else g_assert_true(lakeport_plugin_reject(token,LAKEPORT_PLUGIN_ERR_UNAVAILABLE,"UNKNOWN_STREAM",14));
}
#endif
int main(int argc,char **argv){
 (void)argc;(void)argv;const char *fail=getenv("LP_TEST_COMPLETION_FAIL");failure_stage=fail?atoi(fail):0;bool reported=false;HostApp app={0},b={0};second_app=&b;app.cfg.headless=b.cfg.headless=true;lakeport_transport_linux_register();
#ifdef LAKEPORT_TRANSPORT_TEST
 lakeport_register_plugin("test.inspect",inspect_transport,NULL,NULL,NULL);
#endif
 setvbuf(stdin,NULL,_IONBF,0);char *line=NULL;size_t capacity=0;
 for(;;){struct pollfd p={.fd=0,.events=POLLIN};int ready=poll(&p,1,5);native_async_drain_once(&app);native_async_drain_once(&b);
 if(app.terminal && !reported){
 reported=true;g_assert_null(app.http->first);
 for(size_t i=0;i<g_sub_count;i++)g_assert_true(g_subs[i].app!=&app);
 puts("FAULT_UNKNOWN_OUTCOME");fflush(stdout);
 }
 if(ready<=0)continue;
 if(!(p.revents&POLLIN))break;
 if(getline(&line,&capacity,stdin)<=0)break;
 gsize n=0;guchar *raw=g_base64_decode(line,&n);char *wire=g_strndup((char*)raw,n),*id=NULL,*rest=NULL,*method=NULL,*payload=NULL;
 g_assert_true(lp_wire_unpack_pair(wire,&id,&rest));g_assert_true(lp_wire_unpack_pair(rest,&method,&payload));
 HostApp *owner=&app;char *actual_method=method;if(g_str_has_prefix(method,"B:")){owner=&b;actual_method=method+2;}
 bool sub=g_str_has_prefix(actual_method,"subscribe:");char *pair=lp_wire_pack_pair(g_str_has_prefix(method,"__test.")?"test.inspect":"dev.lakeport.transport",sub?actual_method+10:actual_method);
 LpEffectReq r={.op_tag=sub?17:16,.req_id=g_ascii_strtoull(id,NULL,10),.arg1=pair,.arg1_len=strlen(pair),.arg2=payload,.arg2_len=strlen(payload),.arg_lengths_known=true};execute_plugin_effect(owner,&r);
 free(pair);g_free(raw);g_free(wire);free(id);free(rest);free(method);free(payload);
 }
 free(line);plugin_close(&b);native_http_cleanup(&b);plugin_close(&app);native_http_cleanup(&app);lakeport_clear_registered_plugins();return 0;
}
