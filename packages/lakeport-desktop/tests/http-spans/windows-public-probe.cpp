#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "effects_win.h"
#include "lp_native_pure.h"
static unsigned chunks, ends, acks; static size_t received_bytes; static size_t frame_size; static const char *mode;
static void receive_event(uint64_t tag,uint64_t id,uint64_t code,const char *data,size_t n) {
 if(tag==14){assert(id==2 && code==1);acks++;return;}
 assert(id==1);
 LpByteBuf wire;lp_buf_init(&wire);assert(lp_codec_encode_effect_resp(tag,id,code,data,n,&wire));
 LpDataPayload decoded;assert(lp_data_decode(wire.data,wire.len,&decoded,NULL,0));
 const LpDataTerm *p=decoded.term->b->b->b;assert(p->blob_len==n && (!n||!memcmp(p->blob,data,n)));
 lp_data_payload_free(&decoded);lp_buf_free(&wire);
 if(tag==12){assert(code==chunks && n<=48000u);for(size_t at=0;at<n;at++){size_t pos=received_bytes+at,off=pos%frame_size;char num[9];snprintf(num,sizeof(num),"%08u",(unsigned)(pos/frame_size));assert(data[at]==(off<8?num[off]:'x'));}received_bytes+=n;chunks++;}
 else {assert(tag==13);assert(code==(!strcmp(mode,"oversize")?0u:200u));if(!strcmp(mode,"oversize"))assert(n==15 && !memcmp(data,"sse_frame_limit",15));ends++;}
}

int main(int argc,char **argv) {
 assert(argc==5);mode=argv[2];frame_size=(size_t)strtoul(argv[3],NULL,10);unsigned expected=(unsigned)strtoul(argv[4],NULL,10);
 char *a=lp_wire_pack_pair("GET",argv[1]),*b=lp_wire_pack_pair("","");assert(a&&b);
 LpEffectReq req={13,1,a,b,strlen(a),strlen(b),true};assert(lpw_http_async_execute_request(".",&req));free(a);free(b);
 assert(lpw_async_wait(5000));Sleep(300);bool first=true;ULONGLONG until=GetTickCount64()+10000;
 while(!ends && GetTickCount64()<until){
  LpwAsyncEvent *e=lpw_async_drain();size_t count=0,bytes=0;
  for(LpwAsyncEvent *p=e;p;p=p->next){count++;bytes+=p->payload_len;receive_event(p->tag,p->req_id,p->code,p->payload,p->payload_len);}
  if(first && e){assert(count && count<=64 && bytes<=262144);printf("public_batch %zu %zu\n",count,bytes);first=false;}
  lpw_async_free_events(e);Sleep(1);
 }
 lpw_async_shutdown();assert(ends==1 && chunks==expected);printf("complete %u %u\n",chunks,ends);return 0;
}
