#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdio.h>
#include <assert.h>
#include <stdlib.h>
#include <string.h>
#include "effects_win.h"
#include "lp_native_pure.h"
static LpwAsyncManager async_manager;
int main(int argc,char **argv){
 if(argc!=3) return 2;
 const char mixed[]={ '\xEF','\xBB','\xBF','A',0,'|','\\','B','\xF0','\x9F','\x99','\x82' };
 LpEffectReq r={strcmp(argv[1],"failure")?2:1,1,argv[2],(char *)(uintptr_t)mixed,strlen(argv[2]),sizeof(mixed),true};
 uint64_t status=0;char *body=NULL;size_t n=0;
 if(!strcmp(argv[1],"request")) {
  size_t an=0,bn=0;char *a=lp_wire_pack_pair_n("POST",4,argv[2],strlen(argv[2]),&an);char *b=lp_wire_pack_pair_n("",0,mixed,sizeof(mixed),&bn);
  LpEffectReq request={12,1,a,b,an,bn,true};bool admitted=lpw_http_async_execute_request(&async_manager, ".",&request);free(a);free(b);assert(admitted);
  LpwAsyncEvent *event=NULL;ULONGLONG until=GetTickCount64()+45000;
  while(!event && GetTickCount64()<until){event=lpw_async_drain(&async_manager);if(!event)Sleep(1);}
  if(!event){fprintf(stderr,"TEST_WAIT_EXPIRED inflight%d\n",lpw_async_has_inflight_http(&async_manager));lpw_async_shutdown(&async_manager);return 3;}
  fprintf(stderr,"EVENT tag%llu span%d len%zu next%d\n",(unsigned long long)event->tag,event->http_span,event->payload_len,event->next!=NULL);
  assert(event && event->tag==11 && event->http_span && !event->next);
  LpByteBuf queue_wire;lp_buf_init(&queue_wire);assert(lp_codec_encode_effect_resp(event->tag,event->req_id,event->code,event->payload,event->payload_len,&queue_wire));
  LpDataPayload decoded_event;assert(lp_data_decode(queue_wire.data,queue_wire.len,&decoded_event,NULL,0));const LpDataTerm *queued_payload=decoded_event.term->b->b->b;
  char *headers=NULL;size_t headers_len=0;assert(lp_wire_unpack_pair_n((const char *)queued_payload->blob,queued_payload->blob_len,&headers,&headers_len,&body,&n));
  free(headers);status=event->code;lp_data_payload_free(&decoded_event);lp_buf_free(&queue_wire);lpw_async_free_events(event);lpw_async_shutdown(&async_manager);
 } else if(!lpw_http_execute_request(".",&r,&status,&body,&n))return 4;
 LpByteBuf wire;lp_buf_init(&wire);assert(lp_codec_encode_effect_resp(1,1,status,body,n,&wire));
 LpDataPayload decoded;assert(lp_data_decode(wire.data,wire.len,&decoded,NULL,0));const LpDataTerm *payload=decoded.term->b->b->b;
 assert(payload->blob_len==n && (!n || !memcmp(payload->blob,body,n)));
 size_t encoded_len=0;char *encoded=lp_base64_encode(payload->blob,payload->blob_len,&encoded_len);assert(encoded);
 printf("%llu %zu %s\n",(unsigned long long)status,n,encoded);
 free(encoded);free(body);lp_data_payload_free(&decoded);lp_buf_free(&wire);return 0;
}
