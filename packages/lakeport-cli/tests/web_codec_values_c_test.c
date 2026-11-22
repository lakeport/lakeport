#include "../../lakeport-host/native/web_codec_values.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>
int main(void) {
 LpWebValues *v=lp_web_values_new(),*other=lp_web_values_new();assert(v&&other);
 uint8_t huge[64];memset(huge,255,sizeof huge);
 uint32_t code=lp_web_values_code(v,LP_CODE_NAMED,0,0,huge,64);assert(code);
 assert(!lp_web_values_get_code(other,code));
 const uint8_t *mags[6]={0};size_t lens[6]={0};
 uint32_t h=lp_web_values_handle(v,code,mags,lens);assert(h);
 assert(!lp_web_values_handle(v,code,mags,lens)); /* consumed */
 const LpDataTerm *t=lp_web_values_get_term(v,h);assert(t&&t->h_code->named_bytes_len==64);
 uint8_t bytes[]={0,255,0};
 uint32_t blob=lp_web_values_term(v,LP_TERM_BYTES,0,0,0,bytes,3,NULL,0);assert(blob);
 bytes[1]=0;assert(lp_web_values_get_term(v,blob)->blob[1]==255);
 assert(!lp_web_values_term(v,LP_TERM_PAIR,blob,blob,0,NULL,0,NULL,0)); /* alias */
 assert(!lp_web_values_term(v,LP_TERM_PAIR,h,UINT32_MAX,0,NULL,0,NULL,0));
 uint32_t pair=lp_web_values_term(v,LP_TERM_PAIR,h,blob,0,NULL,0,NULL,0);assert(pair);
 LpRawRecord r={.payload=(LpDataTerm *)lp_web_values_get_term(v,pair)};
 LpRawFrame frame={.schema_version=3,.records=&r,.record_count=1};
 LpWebCodec *c=lp_web_codec_new();assert(c);
 uint32_t nonce=lp_web_codec_encode_raw(c,&frame);assert(nonce);
 const uint8_t *p;size_t n;assert(lp_web_codec_output(c,nonce,&p,&n));
 LpRawFrame decoded={0};char err[160];assert(lp_web_codec_decode_raw(p,n,&decoded,err,sizeof err));
 assert(decoded.records[0].payload->a->h_code->named_bytes_len==64);
 assert(decoded.records[0].payload->b->blob[1]==255);
 lp_raw_frame_free(&decoded);
 uint8_t invalid[]={0xc0,0x80};
 assert(!lp_web_values_term(v,LP_TERM_STRING,0,0,0,invalid,2,NULL,0));
 uint8_t zero=0;assert(!lp_web_values_term(v,LP_TERM_NAT,0,0,0,&zero,1,NULL,0));
 uint32_t nested=lp_web_values_term(v,LP_TERM_UNIT,0,0,0,NULL,0,NULL,0);assert(nested);
 for(unsigned i=1;i<LP_RAW_MAX_DEPTH;i++) {
  nested=lp_web_values_term(v,LP_TERM_SOME,nested,0,0,NULL,0,NULL,0);assert(nested);
 }
 assert(!lp_web_values_term(v,LP_TERM_SOME,nested,0,0,NULL,0,NULL,0));
 lp_web_values_free(v);lp_web_values_free(other);lp_web_codec_free(c);
 puts("web codec indexed values: PASS");
}
