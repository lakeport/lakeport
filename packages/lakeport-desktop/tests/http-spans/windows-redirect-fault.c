#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdio.h>
#include <assert.h>
#include <stdlib.h>
#include <string.h>
#include "effects_win.h"
#include "lp_native_pure.h"

#include <winhttp.h>
static volatile LONG fixture_events,fixture_created;
static HANDLE fixture_event;
static bool fixture_mode(const char *name){const char *mode=getenv("FIXTURE_FAULT");return mode && !strcmp(mode,name);}
static HANDLE fixture_create_event(LPSECURITY_ATTRIBUTES security,BOOL manual,BOOL initial,LPCWSTR name){
 if(fixture_mode("event")){SetLastError(ERROR_NOT_ENOUGH_MEMORY);return NULL;}
 HANDLE event=CreateEventW(security,manual,initial,name);if(event){fixture_event=event;InterlockedIncrement(&fixture_events);InterlockedIncrement(&fixture_created);}return event;
}
static BOOL fixture_close(HANDLE handle){if(handle && handle==fixture_event){fixture_event=NULL;InterlockedDecrement(&fixture_events);}return CloseHandle(handle);}
static WINHTTP_STATUS_CALLBACK fixture_callback(HINTERNET request,WINHTTP_STATUS_CALLBACK callback,DWORD flags,DWORD_PTR reserved){
 if(fixture_mode("callback")){SetLastError(ERROR_NOT_ENOUGH_MEMORY);return WINHTTP_INVALID_STATUS_CALLBACK;}return WinHttpSetStatusCallback(request,callback,flags,reserved);
}
static BOOL fixture_option(HINTERNET request,DWORD option,LPVOID buffer,DWORD count){
 if((fixture_mode("option") && option==WINHTTP_OPTION_MAX_HTTP_AUTOMATIC_REDIRECTS) ||
    (fixture_mode("context") && option==WINHTTP_OPTION_CONTEXT_VALUE)){SetLastError(ERROR_NOT_ENOUGH_MEMORY);return FALSE;}
 return WinHttpSetOption(request,option,buffer,count);
}
static BOOL fixture_header_call(HINTERNET request,LPCWSTR headers,DWORD length,DWORD flags){
 if(fixture_mode("remove") && !wcscmp(headers,L"Authorization:")){SetLastError(ERROR_NOT_ENOUGH_MEMORY);return FALSE;}
 return WinHttpAddRequestHeaders(request,headers,length,flags);
}
static BOOL fixture_receive(HINTERNET request,LPVOID reserved){BOOL result=WinHttpReceiveResponse(request,reserved);DWORD error=GetLastError();if(!result)fprintf(stderr,"receive_native_error=%lu\n",error);SetLastError(error);return result;}
#define WinHttpReceiveResponse fixture_receive
#define CreateEventW fixture_create_event
#define CloseHandle fixture_close
#define WinHttpSetStatusCallback fixture_callback
#define WinHttpSetOption fixture_option
#define WinHttpAddRequestHeaders fixture_header_call
#include "../../windows/effects_win.c"
static LpwAsyncManager async_manager;

static LpWireHeader fixture_headers[]={
 {"Authorization","Bearer synthetic-redirect-fixture"},{"Cookie","redirect_fixture=not-a-secret"},
 {"Proxy-Authorization","Basic synthetic-fixture"},{"Host","fixture.invalid"},
 {"Content-Type","application/x-fixture"},{"Content-Encoding","identity"},
 {"Content-Language","en"},{"Content-Location","/old-body"},{"X-Fixture","kept"}};
static size_t fixture(const char *name,const char **method){*method=name;return sizeof(fixture_headers)/sizeof(*fixture_headers);}

static bool done;
static void result(uint64_t tag,uint64_t id,uint64_t code,const char *payload,size_t len){
 LpByteBuf wire;lp_buf_init(&wire);assert(lp_codec_encode_effect_resp(tag,id,code,payload,len,&wire));LpDataPayload decoded;assert(lp_data_decode(wire.data,wire.len,&decoded,NULL,0));const LpDataTerm *p=decoded.term->b->b->b;assert(p->blob_len==len && !memcmp(p->blob,payload,len));
 char *h=NULL,*b=NULL;size_t hn=0,bn=0;assert(tag==11||tag==13);if(tag==11){assert(lp_wire_unpack_pair_n(payload,len,&h,&hn,&b,&bn));}else{b=(char *)malloc(len+1u);assert(b);memcpy(b,payload,len);b[len]=0;bn=len;}size_t encoded_len=0;char *encoded=lp_base64_encode((const uint8_t *)b,bn,&encoded_len);assert(encoded);printf("%llu %zu %s\n",(unsigned long long)code,bn,encoded);fflush(stdout);free(encoded);free(h);free(b);lp_data_payload_free(&decoded);lp_buf_free(&wire);done=true;}
int main(int argc,char **argv){assert(argc==3||argc==4);bool is_stream=argc==4;const char *method=NULL;size_t count=fixture(argv[1],&method);char *headers=lp_wire_encode_headers(fixture_headers,count),*a=lp_wire_pack_pair(method,argv[2]),*b=lp_wire_pack_pair(headers,(!strcmp(method,"HEAD")||!strcmp(method,"GET"))?"":"fixture-body");assert(a&&b&&headers);LpEffectReq request={is_stream?13u:12u,1,a,b,strlen(a),strlen(b),true};bool admitted=lpw_http_async_execute_request(&async_manager, ".",&request);free(headers);free(a);free(b);if(!admitted)return 4;ULONGLONG until=GetTickCount64()+10000;while(!done && GetTickCount64()<until){LpwAsyncEvent *e=lpw_async_drain(&async_manager);for(LpwAsyncEvent *at=e;at;at=at->next){assert(at->http_span);result(at->tag,at->req_id,at->code,at->payload,at->payload_len);}lpw_async_free_events(e);Sleep(1);}lpw_async_shutdown(&async_manager);fprintf(stderr,"events_open=%ld events_created=%ld\n",fixture_events,fixture_created);assert(fixture_events==0);return done?0:3;}
