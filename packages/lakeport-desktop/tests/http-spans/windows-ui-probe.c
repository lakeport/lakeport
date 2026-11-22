#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <assert.h>
#include <stdio.h>
#include "../../windows/effects_win.c"
static LpwAsyncManager async_manager;

int main(void) {
 for(unsigned i=0;i<64;i++) {
  char id[24];snprintf(id,sizeof(id),"%u",i+1);
  LpEffectReq r={14,1000+i,id,"",strlen(id),0,true};assert(lpw_http_async_execute_request(&async_manager, ".",&r));
 }
 assert(async_manager.g_http_queued_count==64 && async_manager.g_http_queued_bytes==0);
 LpEffectReq overflow={14,2000,"65","",2,0,true};ULONGLONG start=GetTickCount64();
 assert(!lpw_http_async_execute_request(&async_manager, ".",&overflow));assert(GetTickCount64()-start<1000);
 assert(async_manager.g_http_queued_count==64 && async_manager.g_http_queued_bytes==0);
 assert(lpw_async_enqueue(&async_manager, 16,9999,0,"plugin",6,false));assert(async_manager.g_http_queued_count==64);
 LpwAsyncEvent *e=lpw_async_drain(&async_manager);unsigned count=0;for(LpwAsyncEvent *at=e;at;at=at->next)count++;
 assert(count==65 && !async_manager.g_http_queued_count && !async_manager.g_http_queued_bytes);lpw_async_free_events(e);
 /* A cancellation ACK whose own ID was previously cancelled still obeys cap. */
 for(unsigned i=0;i<64;i++)assert(lpw_async_enqueue(&async_manager, 14,1,0,"",0,false));
 assert(!lpw_async_enqueue(&async_manager, 14,1,0,"",0,false));
 lpw_async_shutdown(&async_manager);puts("UI overflow nonblocking; plugin policy separate; cancelled-ACK cap PASS");return 0;
}
