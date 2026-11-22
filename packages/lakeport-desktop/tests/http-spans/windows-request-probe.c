#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdio.h>
#include <assert.h>
#include <stdlib.h>
#include <string.h>
#include "effects_win.h"
#include "lp_native_pure.h"
#include "request-fixtures.h"
static LpwAsyncManager async_manager;
static bool done;
static void result(uint64_t tag,uint64_t id,uint64_t code,const char *payload,size_t len){
 LpByteBuf wire;lp_buf_init(&wire);assert(lp_codec_encode_effect_resp(tag,id,code,payload,len,&wire));LpDataPayload decoded;assert(lp_data_decode(wire.data,wire.len,&decoded,NULL,0));const LpDataTerm *p=decoded.term->b->b->b;assert(p->blob_len==len && !memcmp(p->blob,payload,len));
 char *h=NULL,*b=NULL;size_t hn=0,bn=0;assert(tag==11||tag==13);if(tag==11){assert(lp_wire_unpack_pair_n(payload,len,&h,&hn,&b,&bn));}else{b=(char *)malloc(len+1u);assert(b);memcpy(b,payload,len);b[len]=0;bn=len;}size_t encoded_len=0;char *encoded=lp_base64_encode((const uint8_t *)b,bn,&encoded_len);assert(encoded);printf("%llu %zu %s\n",(unsigned long long)code,bn,encoded);fflush(stdout);free(encoded);free(h);free(b);lp_data_payload_free(&decoded);lp_buf_free(&wire);done=true;}
int main(int argc,char **argv){assert(argc==3||argc==4);bool is_stream=argc==4;const char *method=NULL;size_t count=fixture(argv[1],&method);char *headers=lp_wire_encode_headers(fixture_headers,count),*a=lp_wire_pack_pair(method,argv[2]),*b=lp_wire_pack_pair(headers,"fixture-body");assert(a&&b&&headers);LpEffectReq request={is_stream?13u:12u,1,a,b,strlen(a),strlen(b),true};bool admitted=lpw_http_async_execute_request(&async_manager, ".",&request);free(headers);free(a);free(b);if(!admitted)return 4;ULONGLONG until=GetTickCount64()+10000;while(!done && GetTickCount64()<until){LpwAsyncEvent *e=lpw_async_drain(&async_manager);for(LpwAsyncEvent *at=e;at;at=at->next){assert(at->http_span);result(at->tag,at->req_id,at->code,at->payload,at->payload_len);}lpw_async_free_events(e);Sleep(1);}lpw_async_shutdown(&async_manager);return done?0:3;}
