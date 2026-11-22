#include "../../lakeport-host/native/web_codec.h"
#include <assert.h>
#include <string.h>
#include <stdio.h>
int main(void) {
 LpWebCodec *a=lp_web_codec_new(),*b=lp_web_codec_new();assert(a&&b);
 uint8_t huge[64];memset(huge,0xff,sizeof huge);
 uint8_t binary[]={0,255,128,0}; char text[]={'a',0,'b'};
 LpDataTerm nat={.tag=LP_TERM_NAT,.nat_le=huge,.nat_len=sizeof huge};
 LpDataTerm blob={.tag=LP_TERM_BYTES,.blob=binary,.blob_len=sizeof binary};
 LpDataTerm pair={.tag=LP_TERM_PAIR,.a=&nat,.b=&blob};
 LpSpanStr s={text,sizeof text};uint32_t words[]={0,UINT32_MAX};
 LpRawRecord r={.tag=19,.numbers=words,.num_count=2,.texts=&s,.text_count=1,.payload=&pair};
 LpRawFrame f={.schema_version=3,.records=&r,.record_count=1};
 uint32_t token=lp_web_codec_encode_raw(a,&f);assert(token);
 const uint8_t *p;size_t n;assert(lp_web_codec_output(a,token,&p,&n));
 LpByteBuf canonical={0};assert(lp_raw_encode(3,&r,1,&canonical));
 assert(n==canonical.len&&!memcmp(p,canonical.data,n));
 LpRawFrame decoded={0};char err[160];assert(lp_web_codec_decode_raw(p,n,&decoded,err,sizeof err));
 assert(decoded.records[0].texts[0].len==3);
 assert(!memcmp(decoded.records[0].texts[0].str,text,3));
 assert(decoded.records[0].payload->a->nat_len==64);
 assert(!memcmp(decoded.records[0].payload->a->nat_le,huge,64));
 assert(!memcmp(decoded.records[0].payload->b->blob,binary,4));
 assert(!lp_web_codec_output(b,token,&p,&n)&&!p&&!n);
 /* Failure is atomic and does not mutate borrowed source bytes. */
 r.num_count=SIZE_MAX;assert(!lp_web_codec_encode_raw(a,&f));r.num_count=2;
 assert(lp_web_codec_output(a,token,&p,&n));assert(n==canonical.len);
 assert(!memcmp(p,canonical.data,n));assert(binary[1]==255&&huge[63]==255);
 uint32_t second=lp_web_codec_encode_raw(a,&decoded);assert(second&&second!=token);
 assert(!lp_web_codec_output(a,token,&p,&n));
 LpDataCode code={.tag=LP_CODE_BYTES};
 LpDataPayload data={.module_epoch_len=1,.module_epoch_le={1},.code=&code,.term=&blob};
 token=lp_web_codec_encode_data(b,&data,err,sizeof err);assert(token);
 assert(lp_web_codec_output(b,token,&p,&n));
 LpDataPayload d={0};assert(lp_web_codec_decode_data(p,n,&d,err,sizeof err));
 assert(d.module_epoch_le[0]==1&&d.term->blob_len==4&&!memcmp(d.term->blob,binary,4));
 LpDataTerm invalid={.tag=LP_TERM_NAT,.nat_le=huge,.nat_len=64};data.term=&invalid;
 assert(!lp_web_codec_encode_data(b,&data,err,sizeof err));
 assert(lp_web_codec_output(b,token,&p,&n));
 /* Standalone Raw handle code retains arbitrary-width Code.named_bytes. */
 LpDataCode named={.tag=LP_CODE_NAMED,.named_bytes=huge,.named_bytes_len=64};
 LpDataTerm handle={.tag=LP_TERM_HANDLE,.h_code=&named};
 for(unsigned i=0;i<6;i++){handle.h_lens[i]=i?1:0;handle.h_nats[i][0]=i;}
 r.payload=&handle;token=lp_web_codec_encode_raw(a,&f);assert(token);
 assert(lp_web_codec_output(a,token,&p,&n));
 LpRawFrame named_frame={0};assert(lp_web_codec_decode_raw(p,n,&named_frame,err,sizeof err));
 const LpDataCode *nc=named_frame.records[0].payload->h_code;
 assert(nc->named_bytes_len==64&&!memcmp(nc->named_bytes,huge,64));
 lp_raw_frame_free(&named_frame);
 lp_data_payload_free(&d);lp_raw_frame_free(&decoded);lp_buf_free(&canonical);
 lp_web_codec_free(a);lp_web_codec_free(b);puts("web codec capability: PASS");
}
