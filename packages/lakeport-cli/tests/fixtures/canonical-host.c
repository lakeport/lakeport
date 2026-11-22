/* Test-only standalone canonical C bridge. Not the Lean kernel/runtime ABI. */
#include "../../../lakeport-host/native/web_host.h"
#include <emscripten.h>
static LpByteBuf output;
static char error[512];
EMSCRIPTEN_KEEPALIVE LpWebHost *fixture_new(void){return lp_web_host_new();}
EMSCRIPTEN_KEEPALIVE void fixture_free(LpWebHost *h){lp_web_host_free(h);}
EMSCRIPTEN_KEEPALIVE const char *fixture_error(void){return error;}
EMSCRIPTEN_KEEPALIVE int fixture_accept(LpWebHost *h,const uint8_t *p,unsigned n,const uint8_t *held,unsigned hn,int refused,unsigned owner,unsigned lifetime,unsigned reload,unsigned seq){return lp_web_host_accept(h,p,n,held,hn,refused,(LpEpoch){owner,lifetime,reload},seq,error,sizeof error);}
EMSCRIPTEN_KEEPALIVE const char *fixture_query(LpWebHost *h,unsigned kind,unsigned id){lp_buf_free(&output);if(!lp_web_host_project(h,kind,id,&output))return 0;return (const char *)output.data;}
EMSCRIPTEN_KEEPALIVE unsigned fixture_size(void){return output.len;}
EMSCRIPTEN_KEEPALIVE int fixture_observe(LpWebHost *h,unsigned id,unsigned gen,const uint8_t *p,unsigned n){return lp_web_host_observe_input(h,id,gen,p,n,error,sizeof error);}
