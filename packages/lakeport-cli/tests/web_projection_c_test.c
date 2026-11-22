#pragma GCC diagnostic ignored "-Wreturn-type"
#define packet fixture_packet
#define main web_host_baseline_main
#include "web_host_c_test.c"
#undef main
#undef packet
/* Include the serializer to test arbitrary-width values and depth directly,
 * independently of the wire fixture builder. */
#include "../../lakeport-host/native/web_host.c"
#include "../../lakeport-host/native/web_projection.c"
static bool contains(const void*p,size_t n,const char*s,size_t k){for(size_t i=0;i+k<=n;i++)if(!memcmp((const char*)p+i,s,k))return true;return false;}
int main(void){
 web_host_baseline_main();
 LpWebHost*c=lp_web_host_new();LpByteBuf p={0},out={0};fixture_packet(&p,0,false);
 assert(lp_web_host_accept(c,p.data,p.len,NULL,0,false,(LpEpoch){7,8,9},0,NULL,0));
 assert(lp_web_host_project(c,0,0,&out));assert(contains(out.data,out.len,"\"noCommit\":null",15));
 assert(lp_web_host_project(c,1,17,&out));assert(contains(out.data,out.len,"a\\u0000b",8));
 assert(lp_web_host_project(c,1,123,&out)&&out.len==4&&!memcmp(out.data,"null",4));
 assert(lp_web_host_project(c,2,0,&out));assert(out.len==15&&!memcmp(out.data,"[17,4000000000]",15));
 assert(lp_web_host_project(c,4,0,&out)&&out.len==2);
 bool success=false;for(size_t f=1;f<100;f++){lp_wire_test_fail_allocation(f);bool ok=lp_web_host_project(c,0,0,&out);lp_wire_test_fail_allocation(0);if(ok){success=true;break;}assert(!out.data&&!out.len);}assert(success);
 uint8_t wide[256];memset(wide,255,sizeof wide);J j={.ok=true};decimal(&j,wide,sizeof wide,false);assert(j.ok&&j.b.len==619);lp_buf_free(&j.b);
 LpElementValue v={.kind=LP_ELEMENT_INTEGER,.as.span={.ptr=wide,.len=1,.negative=true}};j=(J){.ok=true};value(&j,&v);assert(j.ok&&j.b.len==6&&!memcmp(j.b.data,"\"-256\"",6));lp_buf_free(&j.b);
 LpDataCode *codes=calloc(4097,sizeof(*codes));assert(codes);for(size_t i=0;i<4096;i++){codes[i].tag=LP_CODE_LIST;codes[i].a=&codes[i+1];}codes[4096].tag=LP_CODE_NAMED;codes[4096].named_bytes=wide;codes[4096].named_bytes_len=256;j=(J){.ok=true};code(&j,codes);assert(j.ok&&j.b.len>50000);lp_buf_free(&j.b);free(codes);
 for(uint32_t seq=1;seq<=10000;seq++){uint32_t h[18]={0,2,7,8,9,1,1,seq+1,0,0,0,0,0,0,0,0,1,0};LpRawRecord r={.tag=LP_TAG_HEADER,.numbers=h,.num_count=18};lp_buf_free(&p);assert(lp_raw_encode(3,&r,1,&p));assert(lp_web_host_accept(c,p.data,p.len,NULL,0,false,(LpEpoch){7,8,9},seq,NULL,0));assert(lp_web_host_project(c,0,0,&out));}

 LpReplyMessage full={.has_metadata=true,.metadata={.kind=LP_METADATA_APP,.disposition=LP_DISPOSITION_REJECTED,.has_diagnostic=true,.diagnostic={.category=LP_DIAGNOSTIC_SUBSCRIPTION,.detail=9,.step=12,.subject=LP_SUBJECT_OLD_LIVE,.tentative_index=42,.old_live={.graph_epoch=1,.module_epoch=2,.namespace_id=3,.owner=4,.index=5,.generation=6}}}};
 LpDataCode named={.tag=LP_CODE_NAMED,.named_bytes=wide,.named_bytes_len=256};full.metadata.diagnostic.old_live.output_code=&named;
 j=(J){.ok=true};metadata(&j,&full);assert(j.ok&&contains(j.b.data,j.b.len,"\"graph_epoch\":1",15)&&contains(j.b.data,j.b.len,"\"has_diagnostic\":true",21));lp_buf_free(&j.b);
 uint8_t binary[]={0,255,128,1};LpReplyOp op={.kind=LP_OP_SET_ELEMENT,.id=17,.enabled=true,.has_parent=true,.parent=4000000000u,.index=9,.label="label",.label_len=5,.value="physical",.value_len=8,.error="",.element=&v,.value_write=NULL};LpPresented pres={.commit_id=8,.index=2,.bytes=binary,.len=4};LpBlob blob={binary,4};
 LpWebHost synth={.accepted=true,.reply=full,.snapshot={.host_epoch={7,8,9},.request_seq=3,.generation=4,.presentation_commit=5,.app_commit=6,.count=1,.image_bytes=4,.images=&blob,.image_count=1}};
 synth.reply.header=(LpReplyHeader){.outcome=LP_OUTCOME_NO_COMMIT,.no_commit_reason=2,.epoch={7,8,9},.generation=4,.host_delivery_commit=5,.next_transport_seq=4,.phase=LP_PHASE_AWAIT_ACK,.released_through=2,.held={true,6,1},.undispatched={true,7,2},.input_consumed=true,.readiness=LP_READY_DRAIN_OBSERVER};
 synth.reply.has_app_info=true;synth.reply.app_info=(LpReplyAppInfo){LP_APP_COORDINATOR,binary,4};synth.reply.ops=&op;synth.reply.op_count=1;synth.reply.presented=&pres;synth.reply.presented_count=1;
 assert(lp_web_host_project(&synth,0,0,&out));assert(contains(out.data,out.len,"[1,[0,255,128,1]]",17));assert(contains(out.data,out.len,"\"imageBytes\":4",14));assert(contains(out.data,out.len,"\"noCommit\":\"observationOnly\"",28));
 synth.refused=true;synth.reject=(LpRejectX){9,2,4000000,5000000,true};assert(lp_web_host_project(&synth,0,0,&out));assert(contains(out.data,out.len,"[9,2,4000000,5000000]",21));
 lp_web_projection_fail_allocation(1);j=(J){.ok=true};decimal(&j,wide,256,false);assert(!j.ok);lp_buf_free(&j.b);
 lp_web_projection_fail_allocation(1);j=(J){.ok=true};code(&j,&named);assert(!j.ok);lp_buf_free(&j.b);lp_web_projection_fail_allocation(0);
 lp_buf_free(&out);lp_buf_free(&p);lp_web_host_free(c);puts("projection: spans, sparse roots, absent nodes, allocation rollback, exact integers, Code4096/name2048, 10000 sequence passed");return 0;
}
