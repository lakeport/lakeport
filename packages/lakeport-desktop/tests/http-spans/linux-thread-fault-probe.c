#define _POSIX_C_SOURCE 200809L
#define LAKEPORT_HOST_NO_MAIN 1
#include <assert.h>
#include <stdbool.h>
#include <stdint.h>
#include <stddef.h>
struct HostApp;
static bool capture_span(struct HostApp*,uint64_t,uint64_t,uint64_t,const char*,size_t);
static bool capture(struct HostApp*,uint64_t,uint64_t,uint64_t,const char*);
#define LAKEPORT_TEST_EFFECT_RESP_HOOK capture_span
#include <pthread.h>
#include <errno.h>
static int fail_create(pthread_t *t,const pthread_attr_t *attr,void *(*f)(void *),void *a){(void)t;(void)attr;(void)f;(void)a;return EAGAIN;}
#define pthread_create fail_create
#include "../../linux/lakeport_linux_host.c"
#undef pthread_create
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





static unsigned errors;
static bool capture_span(HostApp *a,uint64_t tag,uint64_t id,uint64_t code,const char *p,size_t n){(void)a;(void)id;assert(code==0);assert((tag==11 && n==13 && !memcmp(p,"|thread_error",13)) || (tag==13 && n==12 && !memcmp(p,"thread_error",12)));errors++;return true;}
static bool capture(HostApp *a,uint64_t tag,uint64_t id,uint64_t code,const char *p){return capture_span(a,tag,id,code,p,strlen(p));}
int main(void){HostApp app;memset(&app,0,sizeof(app));app.cfg.headless=true;char *a=lp_wire_pack_pair("GET","http://127.0.0.1:1/not-sent"),*b=lp_wire_pack_pair("","");assert(a&&b);for(uint64_t op=12;op<=13;op++){LpEffectReq r={op,op,a,b,strlen(a),strlen(b),true};assert(native_http_start(&app,&r,op==13));}free(a);free(b);assert(errors==2);native_http_cleanup(&app);puts("thread allocation failure is status0, no silent completion PASS");return 0;}
