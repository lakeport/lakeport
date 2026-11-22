#include "../../lakeport-host/native/web_host.h"
#define node fixture_term_node
#include "../../lakeport-desktop/linux/tests/complete_element_fixture.h"
#undef node
#include <assert.h>
#include <stdio.h>
#include <string.h>
static void packet(LpByteBuf *b,uint32_t seq,bool badop) {
 LpDataTerm *div=props(ct(3,0,nat(0)),none());
 uint32_t h[18]={3,0,7,8,9,1,1,seq+1,2,0,0,0,0,0,0,0,1,0};
 uint32_t a[]={4000000000u},t[]={17},place[]={17,0,0,0},invalid[]={123};
 char text[]={'a',0,'b',(char)0xf0,(char)0x9f,(char)0x98,(char)0x80};
 LpSpanStr span={text,sizeof(text)};
 LpRawRecord r[]={
  {.tag=LP_TAG_HEADER,.numbers=h,.num_count=18},
  {.tag=LP_TAG_CREATE_ELEMENT,.numbers=a,.num_count=1,.payload=div},
  {.tag=LP_TAG_CREATE_TEXT,.numbers=t,.num_count=1,.texts=&span,.text_count=1},
  {.tag=LP_TAG_PLACE,.numbers=place,.num_count=4},
  {.tag=LP_TAG_REMOVE,.numbers=invalid,.num_count=1}};
 assert(lp_raw_encode(3,r,badop?5:4,b));tf(div);
}
static void snapshot_clocks(void) {
 for(unsigned variant=0;variant<2;variant++) {
  LpWebHost *host=lp_web_host_new();assert(host);
  uint32_t h[18]={1,0,7,8,9,2,41,1,1,0,1,41,0,0,0,0,1,0};
  uint32_t s[9]={7,8,9,0,2,41,variant?UINT32_MAX:0,0,0};
  LpRawRecord header={.tag=LP_TAG_HEADER,.numbers=h,.num_count=18};
  LpRawRecord snapshot={.tag=LP_TAG_SNAP_HEADER,.numbers=s,.num_count=9};
  LpByteBuf pub={0},held={0};char err[128];
  assert(lp_raw_encode(3,&header,1,&pub));assert(lp_raw_encode(3,&snapshot,1,&held));
  assert(lp_web_host_accept(host,pub.data,pub.len,held.data,held.len,false,(LpEpoch){7,8,9},0,err,sizeof err));
  assert(lp_web_host_snapshot(host)->app_commit==s[6]);
  const LpReplyMessage *accepted=lp_web_host_reply(host);
  h[7]=2;s[3]=1;s[5]=42;lp_buf_free(&pub);lp_buf_free(&held);
  assert(lp_raw_encode(3,&header,1,&pub));assert(lp_raw_encode(3,&snapshot,1,&held));
  assert(!lp_web_host_accept(host,pub.data,pub.len,held.data,held.len,false,(LpEpoch){7,8,9},1,err,sizeof err));
  assert(lp_web_host_reply(host)==accepted);
  s[5]=41;h[11]=42;lp_buf_free(&pub);lp_buf_free(&held);
  assert(lp_raw_encode(3,&header,1,&pub));assert(lp_raw_encode(3,&snapshot,1,&held));
  assert(!lp_web_host_accept(host,pub.data,pub.len,held.data,held.len,false,(LpEpoch){7,8,9},1,err,sizeof err));
  assert(lp_web_host_reply(host)==accepted);
  lp_buf_free(&pub);lp_buf_free(&held);lp_web_host_free(host);
 }
}
static void no_commit_snapshot_binding(void) {
 LpEpoch ep={7,8,9};char error[128];
 LpReplyMessage reply={0};reply.op_count=1;
 reply.header=(LpReplyHeader){.outcome=LP_OUTCOME_NO_COMMIT,.epoch=ep,
  .generation=3,.host_delivery_commit=41,.next_transport_seq=5,
  .phase=LP_PHASE_AWAIT_ACK,.released_through=41,
  .held={.present=true,.commit_id=41,.count=0},.input_consumed=true,
  .readiness=LP_READY_ACCEPT_EXTERNAL};
 assert(lp_reply_validate_binding(&reply,NULL,ep,4,error,sizeof error));
 reply.header.held.count=1;assert(!lp_reply_validate_binding(&reply,NULL,ep,4,error,sizeof error));reply.header.held.count=0;
 reply.header.held.commit_id=42;assert(!lp_reply_validate_binding(&reply,NULL,ep,4,error,sizeof error));reply.header.held.commit_id=41;
 reply.header.phase=LP_PHASE_IDLE;assert(!lp_reply_validate_binding(&reply,NULL,ep,4,error,sizeof error));reply.header.phase=LP_PHASE_AWAIT_ACK;
 reply.op_count=0;assert(!lp_reply_validate_binding(&reply,NULL,ep,4,error,sizeof error));reply.op_count=1;
 reply.presented_count=1;assert(!lp_reply_validate_binding(&reply,NULL,ep,4,error,sizeof error));reply.presented_count=0;
 assert(!lp_reply_validate_binding(&reply,NULL,ep,3,error,sizeof error));
 assert(!lp_reply_validate_binding(&reply,NULL,(LpEpoch){7,8,10},4,error,sizeof error));
 LpSnapshot snapshot={.host_epoch=ep,.request_seq=4,.generation=3,.presentation_commit=41,.count=0};
 assert(!lp_reply_validate_binding(&reply,&snapshot,ep,4,error,sizeof error));
 reply.header.outcome=LP_OUTCOME_COMMITTED;
 assert(!lp_reply_validate_binding(&reply,NULL,ep,4,error,sizeof error));
 assert(lp_reply_validate_binding(&reply,&snapshot,ep,4,error,sizeof error));
 snapshot.request_seq=3;assert(!lp_reply_validate_binding(&reply,&snapshot,ep,4,error,sizeof error));snapshot.request_seq=4;
 snapshot.generation=2;assert(!lp_reply_validate_binding(&reply,&snapshot,ep,4,error,sizeof error));snapshot.generation=3;
 snapshot.presentation_commit=42;assert(!lp_reply_validate_binding(&reply,&snapshot,ep,4,error,sizeof error));snapshot.presentation_commit=41;
 snapshot.count=1;assert(!lp_reply_validate_binding(&reply,&snapshot,ep,4,error,sizeof error));snapshot.count=0;
 assert(lp_reply_validate_binding(&reply,&snapshot,ep,4,error,sizeof error));
}
int main(void) {
 snapshot_clocks();
 no_commit_snapshot_binding();
 LpWebHost *a=lp_web_host_new(),*b=lp_web_host_new(); assert(a&&b);
 LpByteBuf p={0}; packet(&p,0,false); char err[256]; LpEpoch ep={7,8,9};
 assert(lp_web_host_accept(a,p.data,p.len,NULL,0,false,ep,0,err,sizeof(err)));
 assert(lp_web_host_reply(a)->header.next_transport_seq==1);
 const LpViewMirror *m=lp_web_host_mirror(a); assert(m->count==2);
 assert(m->root_count==2 && m->root_ids[0]==17 && m->root_ids[1]==4000000000u);
 const LpMirrorNode *t=lp_mirror_get(m,17); assert(t&&t->value_len==7&&t->value[1]==0);
 assert(lp_web_host_mirror(b)->count==0);
 const LpReplyMessage *old=lp_web_host_reply(a);
 assert(!lp_web_host_accept(a,p.data,p.len,NULL,0,false,ep,0,err,sizeof(err)));
 assert(lp_web_host_reply(a)==old && lp_mirror_get(m,17)==t);
 p.data[8]=2; assert(!lp_web_host_accept(b,p.data,p.len,NULL,0,false,ep,0,err,sizeof(err))); p.data[8]=3;
 lp_wire_test_fail_allocation(0);
 assert(lp_web_host_accept(b,p.data,p.len,NULL,0,false,ep,0,err,sizeof(err)));
 size_t allocations=lp_wire_test_allocation_attempts();assert(allocations);
 lp_web_host_free(b);b=lp_web_host_new();assert(b);
 for(size_t fail=1;fail<=allocations;++fail){
  lp_wire_test_fail_allocation(fail);
  bool ok=lp_web_host_accept(b,p.data,p.len,NULL,0,false,ep,0,err,sizeof(err));
  lp_wire_test_fail_allocation(0);
  assert(!ok);assert(lp_web_host_mirror(b)->count==0&&!lp_web_host_reply(b));
 }
 assert(lp_web_host_accept(b,p.data,p.len,NULL,0,false,ep,0,err,sizeof(err)));
 assert(lp_web_host_mirror(b)->count==2);
 lp_web_host_free(b); b=lp_web_host_new(); assert(b);
 lp_buf_free(&p); packet(&p,0,true);
 assert(!lp_web_host_accept(b,p.data,p.len,NULL,0,false,ep,0,err,sizeof(err)));
 assert(lp_web_host_mirror(b)->count==0);
 lp_web_host_free(a); lp_web_host_free(b); lp_buf_free(&p);
 puts("web host: isolation, sparse IDs, root order, NUL/Unicode, stale sequence, old schema, allocation rollback and invalid operation rollback passed");
}
