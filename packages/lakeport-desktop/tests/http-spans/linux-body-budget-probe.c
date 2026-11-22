#define _POSIX_C_SOURCE 200809L
#define LAKEPORT_HOST_NO_MAIN 1
#include <gio/gio.h>
#include <stdio.h>
#include <stdint.h>
#include <stdlib.h>
#include <assert.h>
static uint64_t input_bytes;
static gssize tracked_read(GInputStream *in,void *data,gsize length,GCancellable *cancel,GError **err){gssize n=g_input_stream_read(in,data,length,cancel,err);if(n>0)input_bytes+=(uint64_t)n;return n;}
#define g_input_stream_read tracked_read
#include "../../linux/lakeport_linux_host.c"
#undef g_input_stream_read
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





int main(int argc,char **argv){assert(argc==4);size_t limit=(size_t)strtoul(argv[2],NULL,10);bool image=!strcmp(argv[3],"image");uint64_t status=0;uint8_t *body=NULL;size_t n=0;char err[128]={0};bool ok;

 if(image)ok=gio_http_exchange("GET",argv[1],NULL,0,NULL,0,NULL,NULL,&status,NULL,NULL,&body,&n,err,sizeof(err));
 else ok=gio_http_exchange_limited("GET",argv[1],NULL,0,NULL,0,NULL,NULL,limit,&status,NULL,NULL,&body,&n,err,sizeof(err));

 char *hash=g_compute_checksum_for_data(G_CHECKSUM_SHA256,body,n);assert(hash);
 printf("{\"received\":%s,\"serverStatus\":%llu,\"bodyBytes\":%zu,\"nativeInputBytes\":%llu,\"error\":\"%s\",\"sha256\":\"%s\"}\n",ok?"true":"false",(unsigned long long)status,n,(unsigned long long)input_bytes,err,hash);g_free(hash);g_free(body);return 0;}
