#include "lp2_wire_native.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
static void check(const char *s,size_t n){
 LpByteBuf out;lp_buf_init(&out);assert(lp_codec_encode_effect_resp(8,1,0,s,n,&out));
 LpDataPayload p;assert(lp_data_decode(out.data,out.len,&p,NULL,0));
 const LpDataTerm *t=p.term->b->b->b;assert(t->tag==LP_TERM_STRING && t->blob_len==n && (!n || !memcmp(t->blob,s,n)));
 lp_data_payload_free(&p);lp_buf_free(&out);
}
int main(void){
 const char mixed[]={ '\xEF','\xBB','\xBF','A',0,'|','\\','B','\xF0','\x9F','\x99','\x82' };
 const unsigned char golden[]={0x4c,0x50,0x44,0x54,0x01,0,0,0,0x01,0,0,0,0x01,0x06,0x02,0x06,0x02,0x06,0x02,0x04,0x08,0x03,0x01,0,0,0,0x08,0x08,0x03,0x01,0,0,0,0x01,0x08,0x03,0,0,0,0,0x06,0x0c,0,0,0,0xef,0xbb,0xbf,0x41,0,0x7c,0x5c,0x42,0xf0,0x9f,0x99,0x82};
 LpByteBuf out;lp_buf_init(&out);assert(lp_codec_encode_effect_resp(8,1,0,mixed,sizeof(mixed),&out));assert(out.len==sizeof(golden) && !memcmp(out.data,golden,sizeof(golden)));lp_buf_free(&out);
 check(NULL,0);check(mixed,sizeof(mixed));
 char ascii[128];for(unsigned i=0;i<sizeof(ascii);i++)ascii[i]=(char)i;check(ascii,sizeof(ascii));
 char *large=malloc(LP_DATA_MAX_BYTES);assert(large);memset(large,'x',LP_DATA_MAX_BYTES);large[32499]=0;check(large,65000);check(large,65001);check(large,100000);
 const char *bad[]={"\xC0\xAF","\xED\xA0\x80","\xF4\x90\x80\x80","\xE2\x82","\x80"};const size_t len[]={2,3,4,2,1};
 for(unsigned i=0;i<5;i++){lp_buf_init(&out);assert(!lp_codec_encode_effect_resp(8,1,0,bad[i],len[i],&out));assert(out.len==0);lp_buf_free(&out);}
 lp_buf_init(&out);assert(!lp_codec_encode_effect_resp(8,1,0,large,LP_DATA_MAX_BYTES,&out));assert(out.len==0);
 assert(!lp_codec_encode_effect_resp(8,1,0,NULL,1,&out));assert(!lp_codec_encode_effect_resp(8,1,0,large,SIZE_MAX,&out));assert(!lp_codec_encode_effect_resp(8,1,0,"",0,NULL));lp_buf_free(&out);free(large);
 puts("response-span PASS independent fixed Wire2 golden, NUL/BOM/allASCII/boundary and malformed/bounds");return 0;
}
