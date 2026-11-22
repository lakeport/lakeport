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

int main(void) {
 HostApp app;memset(&app,0,sizeof(app));app.cfg.headless=true;
 uint64_t status=0;char *response=NULL;size_t len=0;
 LpEffectReq r={1,1,"",NULL,0,0,false};
 assert(!execute_http_effect_span(&app,&r,&status,&response,&len));assert(!app.http);
 r.arg_lengths_known=true;assert(execute_http_effect_span(&app,&r,&status,&response,&len));assert(status==400 && !app.http);free(response);
 r.arg1_len=1;r.arg1=NULL;assert(!execute_http_effect_span(&app,&r,&status,&response,&len));assert(!app.http);
 r.arg1="x";r.arg1_len=SIZE_MAX;assert(!execute_http_effect_span(&app,&r,&status,&response,&len));assert(!app.http);
 r.arg1_len=1;r.arg2_len=SIZE_MAX;assert(!execute_http_effect_span(&app,&r,&status,&response,&len));assert(!app.http);
 r.op_tag=12;r.arg1_len=0;r.arg2_len=0;r.arg_lengths_known=false;
 assert(!native_http_start(&app,&r,false));assert(!app.http);
 r.arg_lengths_known=true;r.op_tag=999;assert(!native_http_start(&app,&r,false));assert(!app.http);
 r.op_tag=13;assert(!native_http_start(&app,&r,false));assert(!app.http);
 r.op_tag=12;r.arg1_len=SIZE_MAX;assert(!native_http_start(&app,&r,false));assert(!app.http);
 r.op_tag=14;r.arg1="1";r.arg1_len=1;r.arg2_len=0;r.arg_lengths_known=false;
 assert(!native_http_cancel_span(&app,&r));assert(!app.http);
 r.arg_lengths_known=true;const char nul[]={'1',0,'2'};r.arg1=(char *)(uintptr_t)nul;r.arg1_len=sizeof(nul);assert(!native_http_cancel_span(&app,&r));assert(!app.http);
 r.arg1="18446744073709551616";r.arg1_len=20;assert(!native_http_cancel_span(&app,&r));assert(!app.http);
 r.arg1="+1";r.arg1_len=2;assert(!native_http_cancel_span(&app,&r));assert(!app.http);
 r.arg1="";r.arg1_len=0;assert(!native_http_cancel_span(&app,&r));assert(!app.http);
 puts("PASS known-empty distinct from unknown; null/overflow/opcode/cancel NUL/sign/overflow reject without IO");return 0;
}

static bool capture_exact(struct HostApp *app,uint64_t tag,uint64_t id,uint64_t code,const char *p,size_t n){
 LpByteBuf b={0};assert(lp_codec_encode_effect_resp(tag,id,code,p,n,&b));lp_buf_free(&b);return capture(app,tag,id,code,p);
}
