#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <assert.h>
#include <stdio.h>
static HANDLE WINAPI fail_create(LPSECURITY_ATTRIBUTES a,SIZE_T b,LPTHREAD_START_ROUTINE c,LPVOID d,DWORD e,LPDWORD f){(void)a;(void)b;(void)c;(void)d;(void)e;(void)f;SetLastError(ERROR_NOT_ENOUGH_MEMORY);return NULL;}
#define CreateThread fail_create
#include "../../windows/effects_win.c"
static LpwAsyncManager async_manager;
#undef CreateThread
int main(void){unsigned errors=0;char *a=lp_wire_pack_pair("GET","http://127.0.0.1:1/not-sent"),*b=lp_wire_pack_pair("","");assert(a&&b);
 for(uint64_t op=12;op<=13;op++){LpEffectReq r={op,op,a,b,strlen(a),strlen(b),true};assert(lpw_http_async_execute_request(&async_manager, ".",&r));LpwAsyncEvent *e=lpw_async_drain(&async_manager);for(LpwAsyncEvent *p=e;p;p=p->next){assert(p->code==0);assert((p->tag==11 && p->payload_len==13 && !memcmp(p->payload,"|thread_error",13)) || (p->tag==13 && p->payload_len==12 && !memcmp(p->payload,"thread_error",12)));errors++;}lpw_async_free_events(e);}
 free(a);free(b);assert(errors==2);lpw_async_shutdown(&async_manager);puts("thread allocation failure is status0, no silent completion PASS");return 0;}
