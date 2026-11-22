#define _POSIX_C_SOURCE 200809L
#include <stdlib.h>
#include <string.h>
static int fail_realloc, fail_clone;
static void *config_test_realloc(void *p,size_t n){return fail_realloc?NULL:realloc(p,n);}
static char *config_test_strdup(const char *p){return fail_clone?NULL:strdup(p);}
#define realloc config_test_realloc
#define strdup config_test_strdup
#define LAKEPORT_HOST_NO_MAIN
#include "../lakeport_linux_host.c"
#include <assert.h>
static void no_runtime(void){fputs("unexpected session call in config-only test\n",stderr);abort();}
uint32_t lp_open(void){no_runtime();return 0;}
int32_t lp_reserve(uint32_t h,uint32_t i,uint32_t p,uint32_t b){(void)h;(void)i;(void)p;(void)b;no_runtime();return LP_E_CONTRACT;}
int32_t lp_release(uint32_t h){(void)h;no_runtime();return LP_E_CONTRACT;}
uint32_t lp_glue_abi(void){no_runtime();return 0;}
uint32_t lp_wire_schema(void){no_runtime();return 0;}
uint32_t lp_ptr_bytes(void){no_runtime();return 0;}
uint32_t lp_in_cap(uint32_t h){(void)h;no_runtime();return 0;}
uint32_t lp_public_cap(uint32_t h){(void)h;no_runtime();return 0;}
uint32_t lp_held_cap(uint32_t h){(void)h;no_runtime();return 0;}
uintptr_t lp_in_buf(uint32_t h){(void)h;no_runtime();return 0;}
uint32_t lp_lifecycle(uint32_t h){(void)h;no_runtime();return 0;}
int32_t lp_init(uint32_t h){(void)h;no_runtime();return LP_E_CONTRACT;}
int32_t lp_dispose(uint32_t h){(void)h;no_runtime();return LP_E_CONTRACT;}
int32_t lp_dispatch(uint32_t h,uint32_t a,uint32_t b,uint32_t c){(void)h;(void)a;(void)b;(void)c;no_runtime();return LP_E_CONTRACT;}
uint32_t lp_call_token(uint32_t h){(void)h;no_runtime();return 0;}
uint32_t lp_public_len(uint32_t h,uint32_t t){(void)h;(void)t;no_runtime();return 0;}
uint32_t lp_held_len(uint32_t h,uint32_t t){(void)h;(void)t;no_runtime();return 0;}
uintptr_t lp_public_buf(uint32_t h,uint32_t t){(void)h;(void)t;no_runtime();return 0;}
uintptr_t lp_held_buf(uint32_t h,uint32_t t){(void)h;(void)t;no_runtime();return 0;}
int32_t lp_output_status(uint32_t h,uint32_t t){(void)h;(void)t;no_runtime();return LP_E_CONTRACT;}
uint32_t lp_min_public_cap(void){no_runtime();return 0;}
int main(void) {
 HostConfig c={0}; uint32_t n;
 assert(config_uint("4294967295",&n)&&n==UINT32_MAX);
 const char *bad[]={"4294967296","-1","+1","01","1x",""," 1"};
 for(size_t i=0;i<sizeof(bad)/sizeof(*bad);i++) assert(!config_uint(bad[i],&n));
 assert(push_cli_action(&c,ACT_CLICK_TEXT,0,"exact"));
 assert(c.action_count==1&&!strcmp(c.actions[0].text,"exact"));
 fail_clone=1;assert(!push_cli_action(&c,ACT_INPUT_SERIAL,2,"lost"));fail_clone=0;assert(c.action_count==1);
 size_t oldcap=c.action_cap;c.action_cap=c.action_count;fail_realloc=1;assert(!push_cli_action(&c,ACT_DRAG_DROP,2,NULL));fail_realloc=0;c.action_cap=oldcap;assert(c.action_count==1);
 size_t count=c.action_count,cap=c.action_cap;c.action_count=c.action_cap=SIZE_MAX;
 assert(!push_cli_action(&c,ACT_DRAG_DROP,1,NULL));
 c.action_count=count;c.action_cap=cap; assert(c.actions[0].serial2==0);
 config_free(&c);
 char *dir=resolve_exe_dir(NULL);assert(dir&&dir[0]=='/');free(dir);
 char *path=config_path(dir=resolve_exe_dir(NULL),"lakeport-app.json"); free(dir);
 FILE *fp=fopen(path,"wb");assert(fp);
 fputs("{\"schema\":\"lakeport.linux-app/2\",\"name\":\"",fp);for(int i=0;i<600;i++)fputc('a',fp);
 fputs("\",\"title\":\"Unicode \\u263a\",\"bundleId\":\"dev.test\",\"hostEpoch\":[4294967295,1,2],\"publicCap\":262144,\"heldCap\":262144,\"width\":800,\"height\":600,\"stylesheet\":\"bundle.lpcss\"}",fp);assert(!fclose(fp));
 char *argv[]={"test","--smoke"};
 assert(parse_cli(2,argv,&c));assert(strlen(c.app_name)==600);assert(!strcmp(c.title,"Unicode ☺"));assert(c.epoch.owner==UINT32_MAX);config_free(&c);
 const char *flags[]={"--bogus","--width","--width", "--epoch", "--scroll", "--anim-time-ms"};
 const char *vals[]={NULL,NULL,"4294967296","4294967296,1,1","x","nan"};
 for(size_t i=0;i<6;i++){char *av[]={"test",(char *)flags[i],(char *)vals[i]};assert(!parse_cli(vals[i]?3:2,av,&c));config_free(&c);}
 fp=fopen(path,"wb");assert(fp);fputs("{",fp);assert(!fclose(fp));assert(!parse_cli(2,argv,&c));config_free(&c);
 assert(!unlink(path));free(path);
 assert(!parse_cli(2,argv,&c));config_free(&c);
 puts("PASS host config exact boundaries");return 0;
}
