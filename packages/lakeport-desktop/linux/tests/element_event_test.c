/* Foreign codec checks only; these do not execute compiled Lean. */
#include "../lp2_wire_native.h"
#include <assert.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static void kind(const LpDataTerm *t,unsigned k){uint64_t n;assert(t&&t->tag==LP_TERM_CTOR);assert(lp_nat_to_u64(t->nat_le,t->nat_len,&n)&&n==2);assert(lp_nat_to_u64(t->nat2_le,t->nat2_len,&n)&&n==k);}
int main(void){
 LpPointerData contacts[2]={{.pointer_id=UINT64_MAX,.x=INT64_MIN,.y=INT64_MAX,.buttons=3,.pressure=1000,.modifiers={true,true,false,true}},{.pointer_id=2,.x=-1,.y=0}};
 for(unsigned k=0;k<17;k++){
  LpElementEvent e={.kind=(LpElementEventKind)k};
  if(k>=1&&k<=4)e.data.pointer=contacts[0];
  if(k==5||k==6){e.data.key.key="a\0z";e.data.key.key_len=3;e.data.key.code="KeyA";e.data.key.code_len=4;e.data.key.repeat=true;}
  if(k>=10&&k<=13){e.data.touch.contacts=contacts;e.data.touch.count=2;}
  if(k>=14){e.data.gesture.x=INT64_MIN;e.data.gesture.delta_x=-7;e.data.gesture.scale=1000;}
  LpByteBuf b={0};assert(lp_req2_encode_element_capture((LpEpoch){1,2,3},4,5,6,&e,&b));
  LpRawFrame f;assert(lp_raw_decode(b.data,b.len,&f,NULL,0));assert(f.record_count==1);LpRawRecord *r=f.records;
  assert(r->tag==0x2408&&r->num_count==7&&r->numbers[5]==5&&r->numbers[6]==6);kind(r->payload,k);
  if(k==0||k==7||k==8)assert(r->payload->a->tag==LP_TERM_UNIT);
  if(k==5||k==6){const LpDataTerm *key=r->payload->a->a;assert(key->tag==LP_TERM_STRING&&key->blob_len==3&&!memcmp(key->blob,"a\0z",3));}
  if(k>=10&&k<=13){
   LpElementDecodeContext context={0};LpElementValue *decoded=NULL;
   assert(lp_element_event_decode(&context,r->payload,&decoded));
   const LpElementValue *touches=lp_element_value_at(decoded,1);
   assert(touches&&touches->kind==LP_ELEMENT_VECTOR&&touches->as.vector.count==2);
   const LpElementValue *first=lp_element_value_at(touches,0),*second=lp_element_value_at(touches,1);
   const LpElementValue *first_id=lp_element_value_at(first,0),*second_id=lp_element_value_at(second,0);
   uint64_t id;assert(lp_nat_to_u64(first_id->as.span.ptr,first_id->as.span.len,&id)&&id==UINT64_MAX);
   assert(lp_nat_to_u64(second_id->as.span.ptr,second_id->as.span.len,&id)&&id==2);
   const LpElementValue *x=lp_element_value_at(first,1);
   assert(x->as.span.negative&&lp_nat_to_u64(x->as.span.ptr,x->as.span.len,&id)&&id==INT64_MAX);
   lp_element_value_free(decoded);
  }
  lp_raw_frame_free(&f);lp_buf_free(&b);
 }
 LpByteBuf b={0};assert(lp_buf_push_u8(&b,42));LpElementEvent invalid={.kind=(LpElementEventKind)17};assert(!lp_req2_encode_element_capture((LpEpoch){0},0,0,0,&invalid,&b));assert(b.len==1&&b.data[0]==42);
 invalid.kind=LP_EVENT_TOUCH_START;invalid.data.touch.contacts=contacts;invalid.data.touch.count=SIZE_MAX;assert(!lp_req2_encode_element_capture((LpEpoch){0},0,0,0,&invalid,&b));assert(b.len==1);
 invalid.kind=LP_EVENT_KEY_DOWN;invalid.data.key.key="\xff";invalid.data.key.key_len=1;invalid.data.key.code="";invalid.data.key.code_len=0;assert(!lp_req2_encode_element_capture((LpEpoch){0},0,0,0,&invalid,&b));assert(b.len==1);lp_buf_free(&b);
 char *large=malloc(LP_DATA_MAX_BYTES);assert(large);memset(large,'x',LP_DATA_MAX_BYTES);large[65001]=0;
 assert(lp_codec_encode_effect_resp(16,9,0,large,100000,&b));LpDataPayload p;assert(lp_data_decode(b.data,b.len,&p,NULL,0));assert(p.term->b->b->b->blob_len==100000&&!memcmp(p.term->b->b->b->blob,large,100000));lp_data_payload_free(&p);lp_buf_free(&b);
 assert(lp_codec_encode_effect_resp(16,9,0,"",0,&b));size_t overhead=b.len;lp_buf_free(&b);
 assert(lp_codec_encode_effect_resp(16,9,0,large,LP_DATA_MAX_BYTES-overhead,&b));assert(b.len==LP_DATA_MAX_BYTES);lp_buf_free(&b);
 assert(lp_buf_push_u8(&b,42));assert(!lp_codec_encode_effect_resp(16,9,0,large,LP_DATA_MAX_BYTES-overhead+1,&b));assert(b.len==1&&b.data[0]==42);lp_buf_free(&b);free(large);
 puts("element_event_test PASS all17 DTO capture, NUL, signed64, explicit depth/UTF8 refusal and atomic exact 1MiB effects");
}
