/* Current complete schema3 transport/mirror regressions. Historical assertion
 * mapping is recorded in the parent migration receipt; no old DTO aliases. */
#include "../lp2_wire_native.h"
#include "complete_element_fixture.h"
#include <stdio.h>
static LpDataTerm **field_slot(LpDataTerm *term,unsigned index) {
 LpDataTerm *record=term->a;while(index--){assert(record&&record->tag==LP_TERM_PAIR);record=record->b;}
 assert(record&&record->tag==LP_TERM_PAIR);return &record->a;
}
static void replace_field(LpDataTerm *term,unsigned index,LpDataTerm *value) {
 LpDataTerm **slot=field_slot(term,index);tf(*slot);*slot=value;
}
static LpElementValue *decode_props(const LpDataTerm *term) {
 LpElementDecodeContext context={0};LpElementValue *out=NULL;
 assert(lp_element_props_decode(&context,term,&out));return out;
}
static void refuse_props(const LpDataTerm *term) {
 LpElementDecodeContext context={0};LpElementValue *out=NULL;
 assert(!lp_element_props_decode(&context,term,&out)&&!out);
}
static const LpElementValue *first_native_value(const LpElementValue *value) {
 return lp_element_value_at(lp_element_value_at(lp_element_native_properties(value),0),1);
}
int main(void) {
 LpDataTerm *term=props(ct(3,1,unit()),none());replace_field(term,1,s("Save"));
 uint32_t id=1;LpRawRecord record={.tag=LP_TAG_CREATE_ELEMENT,.numbers=&id,.num_count=1,.payload=term};
 LpByteBuf b={0};LpRawFrame frame={0};LpReplyMessage reply={0};LpViewMirror m;LpElementValue *v;
 assert(lp_raw_encode(3,&record,1,&b)&&b.data[4]==2);
 assert(lp_raw_frame_extent(b.data,b.len)==(int64_t)b.len);
 assert(lp_raw_decode(b.data,b.len,&frame,NULL,0));v=decode_props(frame.records[0].payload);
 LpReplyOp op={.kind=LP_OP_CREATE_ELEMENT,.id=1,.element=v};lp_mirror_init(&m);
 assert(lp_mirror_apply_op(&m,&op,NULL,0));lp_element_value_free(v);lp_raw_frame_free(&frame);
 assert(!strcmp(lp_mirror_get(&m,1)->label,"Save"));lp_mirror_free(&m);
 size_t flag=32;b.data[flag]=2;assert(!lp_raw_decode(b.data,b.len,&frame,NULL,0));b.data[flag]=1;
 uint8_t saved=b.data[flag+4];b.data[flag+4]=255;assert(!lp_raw_decode(b.data,b.len,&frame,NULL,0));b.data[flag+4]=saved;
 assert(lp_buf_push_u32(&b,0));assert(!lp_raw_decode(b.data,b.len,&frame,NULL,0));b.len-=4;
 b.data[b.len-1]=255;assert(!lp_raw_decode(b.data,b.len,&frame,NULL,0));lp_buf_free(&b);
 record.payload=NULL;assert(lp_raw_encode(3,&record,1,&b));assert(lp_raw_decode(b.data,b.len,&frame,NULL,0));
 assert(!frame.records[0].payload);lp_raw_frame_free(&frame);b.data[4]=1;assert(!lp_raw_decode(b.data,b.len,&frame,NULL,0));lp_buf_free(&b);
 LpDataTerm *bindings[]={R(nat(0),unit()),R(nat(0),unit())};replace_field(term,3,seq(bindings,2));refuse_props(term);
 replace_field(term,3,seq((LpDataTerm *[]){R(nat(0),unit())},1));v=decode_props(term);assert(lp_element_props_subscribed(v,LP_EVENT_CLICK));lp_element_value_free(v);
 replace_field(term,3,seq((LpDataTerm *[]){R(nat(20),unit()),R(nat(26),unit())},2));v=decode_props(term);assert(lp_element_props_subscribed(v,20)&&lp_element_props_subscribed(v,26));lp_element_value_free(v);
 replace_field(term,3,seq((LpDataTerm *[]){R(nat(27),unit())},1));refuse_props(term);replace_field(term,3,empty());
 replace_field(term,4,some(R(s("/p?a=&a=2#fragment"),node(LP_TERM_BOOL_TRUE))));v=decode_props(term);
 const LpElementValue *router=lp_element_value_at(v,4);assert(lp_element_value_at(router,1)->as.boolean);lp_element_value_free(v);
 LpDataTerm **router_slot=field_slot(term,4);tf((*router_slot)->a->b->a);(*router_slot)->a->b->a=nat(0);refuse_props(term);tf(term);
 const uint8_t nul_text[]={'a',0,'b',0xf0,0x9f,0x98,0x80};
 for(unsigned string_case=0;string_case<2;string_case++) {
  LpDataTerm *value;
  uint8_t magnitude[200];memset(magnitude,255,sizeof magnitude);
  if(string_case)value=nv(3,strn(nul_text,sizeof nul_text));
  else {LpDataTerm *integer=node(LP_TERM_INT_NONNEG);integer->nat_le=malloc(sizeof magnitude);assert(integer->nat_le);memcpy(integer->nat_le,magnitude,sizeof magnitude);integer->nat_len=sizeof magnitude;value=nv(2,integer);}
  term=props(ct(3,5,R(s("Native"),seq((LpDataTerm *[]){pair(s("value"),value)},1))),none());
  record.payload=term;assert(lp_raw_encode(3,&record,1,&b));tf(term);
  assert(lp_raw_decode(b.data,b.len,&frame,NULL,0));v=decode_props(frame.records[0].payload);
  const LpElementValue *span=lp_element_value_at(first_native_value(v),1);
  assert(span->kind==(string_case?LP_ELEMENT_STRING:LP_ELEMENT_INTEGER));
  assert(span->as.span.len==(string_case?sizeof nul_text:sizeof magnitude));
  assert(!memcmp(span->as.span.ptr,string_case?nul_text:magnitude,span->as.span.len));
  if(!string_case)assert(!span->as.span.negative);
  op.element=v;lp_mirror_init(&m);assert(lp_mirror_apply_op(&m,&op,NULL,0));
  lp_element_value_free(v);lp_raw_frame_free(&frame);lp_buf_free(&b);
  LpViewMirror cloned={0};assert(lp_mirror_clone(&cloned,&m,NULL,0));lp_mirror_free(&m);m=cloned;
  span=lp_element_value_at(first_native_value(lp_mirror_get(&m,1)->element),1);
  assert(span->as.span.len==(string_case?sizeof nul_text:sizeof magnitude));
  assert(!memcmp(span->as.span.ptr,string_case?nul_text:magnitude,span->as.span.len));lp_mirror_free(&m);
 }
 uint32_t header_numbers[18]={3,0,42,1,1,1,1,1,2,0,0,0,0,0,0,0,1,0};
 term=props(ct(3,1,unit()),none());LpDataTerm *update=pair(term,ct(5,0,unit()));
 LpRawRecord records[3]={{.tag=LP_TAG_HEADER,.numbers=header_numbers,.num_count=18},
  {.tag=LP_TAG_CREATE_ELEMENT,.numbers=&id,.num_count=1,.payload=term},
  {.tag=LP_TAG_SET_ELEMENT,.numbers=&id,.num_count=1,.payload=update}};
 assert(lp_raw_encode(3,records,3,&b));assert(lp_reply2_decode(b.data,b.len,&reply,NULL,0));assert(reply.op_count==2);
 assert(reply.ops[0].kind==LP_OP_CREATE_ELEMENT&&reply.ops[1].kind==LP_OP_SET_ELEMENT);
 lp_reply2_free(&reply);lp_buf_free(&b);tf(update);
 /* Retired control tags explicitly refuse, even with their formerly valid shapes. */
 LpSpanStr texts[3]={{.str=(char*)nul_text,.len=sizeof(nul_text)}, {.str="",.len=0}, {.str=(char*)nul_text,.len=sizeof(nul_text)}};
 uint32_t nums[3]={2,1,1};
 LpRawRecord ops[]={{.tag=LP_TAG_HEADER,.numbers=header_numbers,.num_count=18},{.numbers=nums,.texts=texts}};
 const uint32_t retired[]={0x2611,0x2612,0x2613,0x2617,0x2618,0x2619};
 const size_t nc[]={2,3,1,2,3,1},tc[]={1,3,0,1,2,1};
 for(size_t i=0;i<6;i++){
  ops[1].tag=retired[i];ops[1].num_count=nc[i];ops[1].text_count=tc[i];
  assert(lp_raw_encode(3,ops,2,&b));assert(!lp_reply2_decode(b.data,b.len,&reply,NULL,0));lp_buf_free(&b);
 }
 /* Complete typed input carries exact label/value spans and explicit writes. */
 term=props(ct(3,2,R(strn(nul_text,sizeof nul_text),unit(),none(),s(""),nat(0))),none());
 replace_field(term,1,strn(nul_text,sizeof nul_text));update=pair(term,ct(5,1,strn(nul_text,sizeof nul_text)));
 records[1].payload=term;records[2].payload=update;
 assert(lp_raw_encode(3,records,3,&b));assert(lp_reply2_decode(b.data,b.len,&reply,NULL,0));lp_mirror_init(&m);
 for(size_t i=0;i<reply.op_count;i++){assert(reply.ops[i].label_len==sizeof nul_text&&reply.ops[i].value_len==sizeof nul_text);assert(lp_mirror_apply_op(&m,&reply.ops[i],NULL,0));}
 lp_reply2_free(&reply);lp_buf_free(&b);tf(update);
 LpViewMirror cloned={0};assert(lp_mirror_clone(&cloned,&m,NULL,0));lp_mirror_free(&m);m=cloned;
 assert(lp_mirror_get(&m,1)->label_len==sizeof nul_text&&!memcmp(lp_mirror_get(&m,1)->label,nul_text,sizeof nul_text));
 assert(lp_mirror_get(&m,1)->value_len==sizeof nul_text&&!memcmp(lp_mirror_get(&m,1)->value,nul_text,sizeof nul_text));lp_mirror_free(&m);
 /* Anonymous text create/replacement retains exact embedded-NUL spans. */
 lp_mirror_init(&m);nums[0]=3;ops[1].numbers=nums;ops[1].num_count=1;ops[1].text_count=1;
 for(int update=0;update<2;update++){
  ops[1].tag=update?LP_TAG_SET_TEXT:LP_TAG_CREATE_TEXT;
  assert(lp_raw_encode(3,ops,2,&b));assert(lp_reply2_decode(b.data,b.len,&reply,NULL,0));
  assert(lp_mirror_apply_op(&m,&reply.ops[0],NULL,0));lp_reply2_free(&reply);lp_buf_free(&b);
  LpMirrorNode *node=lp_mirror_get(&m,3);assert(!node->element&&node->kind==LP_NODE_TEXT);
  assert(node->value_len==sizeof(nul_text)&&!memcmp(node->value,nul_text,sizeof(nul_text)));
 }
 lp_mirror_reset(&m);assert(!lp_mirror_get(&m,3));lp_mirror_free(&m);
 puts("typed element wire/mirror: passed");return 0;
}
