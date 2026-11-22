#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdio.h>
#include <assert.h>
#include <stdlib.h>
#include <string.h>
#include "effects_win.h"
#include "lp_native_pure.h"
static LpwAsyncManager async_manager;
static void emit_wire(uint64_t tag,uint64_t id,uint64_t code,const char *payload,size_t len) {
 LpByteBuf wire;lp_buf_init(&wire);assert(lp_codec_encode_effect_resp(tag,id,code,payload,len,&wire));
 LpDataPayload decoded;assert(lp_data_decode(wire.data,wire.len,&decoded,NULL,0));const LpDataTerm *p=decoded.term->b->b->b;
 assert(p->blob_len==len && (!len || !memcmp(p->blob,payload,len)));
 size_t encoded_len=0;char *b64=lp_base64_encode(p->blob,p->blob_len,&encoded_len);printf("%llu %llu %s\n",(unsigned long long)tag,(unsigned long long)code,b64);fflush(stdout);free(b64);lp_data_payload_free(&decoded);lp_buf_free(&wire);
}
int main(int argc,char **argv) {
 if(argc<2 || argc>3)return 2;
 char *a=lp_wire_pack_pair(argc==3?argv[2]:"GET",argv[1]),*b=lp_wire_pack_pair("","");assert(a&&b);
 LpEffectReq r={13,1,a,b,strlen(a),strlen(b),true};assert(lpw_http_async_execute_request(&async_manager, ".",&r));free(a);free(b);
 unsigned ends=0;ULONGLONG until=GetTickCount64()+10000;
 while(!ends && GetTickCount64()<until) {
  LpwAsyncEvent *e=lpw_async_drain(&async_manager);
  for(LpwAsyncEvent *at=e;at;at=at->next){assert(at->http_span);emit_wire(at->tag,at->req_id,at->code,at->payload,at->payload_len);if(at->tag==13)ends++;}
  lpw_async_free_events(e);Sleep(1);
 }
 lpw_async_shutdown(&async_manager);return ends==1?0:3;
}
