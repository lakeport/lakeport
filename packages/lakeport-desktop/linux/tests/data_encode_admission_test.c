#include "../lp2_wire_native.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static void data_refused_as(const LpDataPayload *payload,const char *reason) {
  LpByteBuf out={0};assert(lp_buf_push_u8(&out,42));
  uint8_t *pointer=out.data;size_t capacity=out.cap;char error[96]={0};
  assert(!lp_data_encode(payload,&out,error,sizeof error));
  if(reason)assert(!strcmp(error,reason));
  assert(*error&&out.data==pointer&&out.cap==capacity&&out.len==1&&out.data[0]==42);
  lp_buf_free(&out);
}
static void data_refused(const LpDataPayload *payload) {data_refused_as(payload,NULL);}
static void raw_refused(const LpRawRecord *record,size_t count) {
  LpByteBuf out={0};assert(lp_buf_push_u8(&out,42));
  uint8_t *pointer=out.data;size_t capacity=out.cap;
  assert(!lp_raw_encode(3,record,count,&out));
  assert(out.data==pointer&&out.cap==capacity&&out.len==1&&out.data[0]==42);lp_buf_free(&out);
}
static void roundtrip(const LpDataPayload *payload,size_t expected) {
  LpByteBuf out={0};char error[96];LpDataPayload decoded={0};
  assert(lp_data_encode(payload,&out,error,sizeof error));
  assert(out.len==expected&&lp_data_decode(out.data,out.len,&decoded,error,sizeof error));
  LpByteBuf again={0};assert(lp_data_encode(&decoded,&again,error,sizeof error));
  assert(out.len==again.len&&!memcmp(out.data,again.data,out.len));
  lp_buf_free(&again);lp_buf_free(&out);lp_data_payload_free(&decoded);
}
int main(void) {
  LpDataCode codes[33]={{0}};LpDataTerm terms[513]={{0}};
  LpDataPayload payload={.code=codes,.term=terms};
  roundtrip(&payload,14);
  for(unsigned i=0;i<32;i++) {codes[i].tag=LP_CODE_OPTION;codes[i].a=&codes[i+1];terms[i].tag=LP_TERM_SOME;terms[i].a=&terms[i+1];}
  data_refused_as(&payload,"data.tooDeep");payload.code=&codes[1];payload.term=&terms[1];roundtrip(&payload,76);
  codes[0].a=&codes[0];payload.code=codes;data_refused(&payload);
  codes[0]=(LpDataCode){.tag=LP_CODE_STRING};payload.term=terms;
  terms[0]=(LpDataTerm){.tag=LP_TERM_SOME,.a=terms};data_refused(&payload);
  unsigned char magnitude[17]={1};magnitude[16]=1;
  codes[0].tag=LP_CODE_NAT;terms[0]=(LpDataTerm){.tag=LP_TERM_NAT,.nat_le=magnitude,.nat_len=17};data_refused_as(&payload,"data.natTooWide");
  terms[0].nat_len=2;data_refused_as(&payload,"data.nonCanonicalNat");terms[0].nat_len=1;roundtrip(&payload,19);
  payload.module_epoch_len=17;data_refused(&payload);payload.module_epoch_len=1;data_refused(&payload);payload.module_epoch_len=0;
  codes[0]=(LpDataCode){.tag=LP_CODE_NAMED,.named_bytes=magnitude,.named_bytes_len=17};terms[0]=(LpDataTerm){0};data_refused(&payload);
  codes[0].named_bytes_len=1;roundtrip(&payload,19);
  codes[0]=(LpDataCode){.tag=LP_CODE_UNIT};terms[0]=(LpDataTerm){.tag=LP_TERM_HANDLE,.h_code=codes};terms[0].h_lens[0]=17;data_refused(&payload);
  terms[0].h_lens[0]=0;roundtrip(&payload,39);
  unsigned char invalid[]={0xc0,0x80};codes[0].tag=LP_CODE_STRING;
  terms[0]=(LpDataTerm){.tag=LP_TERM_STRING,.blob=invalid,.blob_len=2};data_refused_as(&payload,"data.malformedUTF8");
  terms[0].blob=NULL;data_refused(&payload);
  terms[0].blob=(unsigned char *)"a\0\xf0\x9f\x98\x80";terms[0].blob_len=6;roundtrip(&payload,24);
  unsigned char *large=malloc(LP_DATA_MAX_BYTES);assert(large);memset(large,'x',LP_DATA_MAX_BYTES);
  terms[0].blob=large;terms[0].blob_len=LP_DATA_MAX_BYTES-18;roundtrip(&payload,LP_DATA_MAX_BYTES);
  terms[0].blob_len++;data_refused_as(&payload,"data.tooLarge");terms[0].blob_len=SIZE_MAX;data_refused_as(&payload,"data.tooLarge");
  terms[0].tag=LP_TERM_BYTES;data_refused(&payload);
  terms[0].tag=(LpTermTag)256;data_refused(&payload);terms[0]=(LpDataTerm){0};codes[0].tag=(LpCodeTag)256;data_refused(&payload);
  /* Structural Raw has its separate depth512 and wider natural domain. */
  LpRawRecord record={.tag=38,.payload=terms};
  for(unsigned i=0;i<512;i++)terms[i]=(LpDataTerm){.tag=LP_TERM_SOME,.a=&terms[i+1]};
  terms[512]=(LpDataTerm){0};raw_refused(&record,1);
  record.payload=&terms[1];LpByteBuf raw={0};assert(lp_raw_encode(3,&record,1,&raw));
  LpRawFrame frame={0};assert(lp_raw_decode(raw.data,raw.len,&frame,NULL,0));lp_raw_frame_free(&frame);lp_buf_free(&raw);
  record.payload=terms;terms[0]=(LpDataTerm){.tag=LP_TERM_NAT,.nat_le=magnitude,.nat_len=17};
  assert(lp_raw_encode(3,&record,1,&raw));assert(lp_raw_decode(raw.data,raw.len,&frame,NULL,0));lp_raw_frame_free(&frame);lp_buf_free(&raw);
  terms[0]=(LpDataTerm){.tag=LP_TERM_SOME,.a=terms};raw_refused(&record,1);
  terms[0]=(LpDataTerm){.tag=LP_TERM_NAT,.nat_le=(uint8_t *)(uintptr_t)1,.nat_len=LP_RAW_MAX_BYTES};raw_refused(&record,1);
  record=(LpRawRecord){.tag=38,.num_count=SIZE_MAX};raw_refused(&record,1);raw_refused(&record,SIZE_MAX);
  LpSpanStr text={.str="x",.len=SIZE_MAX};record=(LpRawRecord){.tag=38,.texts=&text,.text_count=1};raw_refused(&record,1);
  text.str=(char *)invalid;text.len=sizeof invalid;raw_refused(&record,1);
  /* Every candidate/output allocation failure preserves exact prior output. */
  codes[0]=(LpDataCode){.tag=LP_CODE_STRING};terms[0]=(LpDataTerm){.tag=LP_TERM_STRING,.blob=large,.blob_len=100000};
  payload.code=codes;payload.term=terms;size_t failures=0;
  for(size_t fail=0;fail<16;fail++) {
    lp_wire_test_fail_allocation(0);LpByteBuf out={0};assert(lp_buf_push_u8(&out,42));uint8_t *prior=out.data;size_t capacity=out.cap;
    lp_wire_test_fail_allocation(fail);bool ok=lp_data_encode(&payload,&out,NULL,0);
    size_t attempts=lp_wire_test_allocation_attempts();
    if(fail&&fail<=attempts){assert(!ok&&out.data==prior&&out.cap==capacity&&out.len==1&&out.data[0]==42);failures++;}
    else assert(ok&&out.data[0]==42);
    lp_wire_test_fail_allocation(0);lp_buf_free(&out);
    if(fail>attempts)break;
  }
  assert(failures>=3);free(large);
  puts("PASS bounded atomic Data/Raw writers: exact limits, cycles, UTF8/NUL, spans, canonical widths, allocation failures");
}
