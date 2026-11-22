#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdio.h>
#include <assert.h>
#include <stdlib.h>
#include <string.h>
#include "effects_win.h"
static LpwAsyncManager async_manager;
int main(void) {
 uint64_t status=0;char *body=NULL;size_t n=0;
 LpEffectReq r={1,1,(char *)"",NULL,0,0,false};
 assert(!lpw_http_execute_request(".",&r,&status,&body,&n));
 /* Implicit-length entrypoints were removed. The checked APIs refuse unknown spans. */
 LpEffectReq unknown={.op_tag=12,.req_id=1,.arg1="GET|http://127.0.0.1/",.arg2="|",.arg1_len=21,.arg2_len=1,.arg_lengths_known=false};
 assert(!lpw_http_async_execute_request(&async_manager,".",&unknown));
 assert(!lpw_async_has_inflight_http(&async_manager) && !lpw_async_drain(&async_manager));
 r.arg_lengths_known=true;assert(lpw_http_execute_request(".",&r,&status,&body,&n));assert(status==400);free(body);
 r.arg1=NULL;r.arg1_len=1;assert(!lpw_http_execute_request(".",&r,&status,&body,&n));
 r.arg1=(char *)"x";r.arg1_len=SIZE_MAX;assert(!lpw_http_execute_request(".",&r,&status,&body,&n));
 r.op_tag=12;r.arg1_len=1;r.arg_lengths_known=false;assert(!lpw_http_async_execute_request(&async_manager, ".",&r));
 r.arg_lengths_known=true;r.arg1_len=SIZE_MAX;assert(!lpw_http_async_execute_request(&async_manager, ".",&r));
 r.op_tag=999;r.arg1_len=0;assert(!lpw_http_async_execute_request(&async_manager, ".",&r));
 r.op_tag=14;r.arg1=(char *)"1";r.arg1_len=1;r.arg_lengths_known=false;assert(!lpw_http_async_execute_request(&async_manager, ".",&r));
 r.arg_lengths_known=true;const char nul[]={'1',0,'2'};r.arg1=(char *)(uintptr_t)nul;r.arg1_len=sizeof(nul);assert(!lpw_http_async_execute_request(&async_manager, ".",&r));
 r.arg1=(char *)"18446744073709551616";r.arg1_len=20;assert(!lpw_http_async_execute_request(&async_manager, ".",&r));
 r.arg1=(char *)"+1";r.arg1_len=2;assert(!lpw_http_async_execute_request(&async_manager, ".",&r));
 r.arg1=(char *)"";r.arg1_len=0;assert(!lpw_http_async_execute_request(&async_manager, ".",&r));
 assert(!lpw_async_has_inflight_http(&async_manager) && !lpw_async_drain(&async_manager));
 puts("PASS Windows native unknown/null/overflow/opcode/cancel NUL/sign/overflow admission, no IO");return 0;
}
