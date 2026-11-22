/* Actual host install path and canonical codecs, synthetic ABI packet transport.
 * No Lean application execution or OS network conformance claim. */
#define _POSIX_C_SOURCE 200809L
#define LAKEPORT_HOST_NO_MAIN 1
#include "../lakeport_linux_host.c"
#include <assert.h>
static uint8_t input[128];
static LpByteBuf packet;
static LpByteBuf held_packet;
uint32_t lp_open(void){abort();}
int32_t lp_release(uint32_t h){(void)h;abort();}
uint32_t lp_glue_abi(void){return LP_GLUE_ABI;}
uint32_t lp_wire_schema(void){return LP_WIRE_SCHEMA;}
uint32_t lp_ptr_bytes(void){return (uint32_t)sizeof(void *);}
uint32_t lp_lifecycle(uint32_t h){(void)h;abort();}
int32_t lp_init(uint32_t h){(void)h;abort();}
int32_t lp_dispose(uint32_t h){(void)h;abort();}
int32_t lp_output_status(uint32_t h,uint32_t t){(void)h;(void)t;return LP_OK;}
uint32_t lp_min_public_cap(void){return LP_MIN_PUBLIC_CAP;}
uint32_t lp_in_cap(uint32_t h){(void)h;return sizeof input;}
uint32_t lp_public_cap(uint32_t h){(void)h;return 4096;}
uint32_t lp_held_cap(uint32_t h){(void)h;return 4096;}
int32_t lp_reserve(uint32_t h,uint32_t i,uint32_t p,uint32_t b){(void)h;(void)i;(void)p;(void)b;abort();}
uintptr_t lp_in_buf(uint32_t h){(void)h;return (uintptr_t)input;}
int32_t lp_dispatch(uint32_t h,uint32_t a,uint32_t b,uint32_t c){(void)h;(void)a;(void)b;(void)c;return LP_FRAME_INSTALLED;}
uint32_t lp_call_token(uint32_t h){(void)h;return 1;}
uint32_t lp_public_len(uint32_t h,uint32_t t){(void)h;(void)t;assert(packet.len<=UINT32_MAX);return (uint32_t)packet.len;}
uint32_t lp_held_len(uint32_t h,uint32_t t){(void)h;(void)t;return (uint32_t)held_packet.len;}
uintptr_t lp_public_buf(uint32_t h,uint32_t t){(void)h;(void)t;return (uintptr_t)packet.data;}
uintptr_t lp_held_buf(uint32_t h,uint32_t t){(void)h;(void)t;return (uintptr_t)held_packet.data;}
static void make_packet(bool malformed_command){
 uint32_t header[]={1,0,42,1,1,8,99,3,1,0,1,99,0,0,0,0,1,0};
 uint32_t id[]={2};LpSpanStr text={"candidate",9};
 /* Packed single byte ff is structurally valid Raw but not a Data envelope. */
 uint32_t presented[]={99,0,1,255};
 LpRawRecord records[]={
  {.tag=LP_TAG_HEADER,.numbers=header,.num_count=18},
  {.tag=LP_TAG_CREATE_TEXT,.numbers=id,.num_count=1,.texts=&text,.text_count=1},
  {.tag=LP_TAG_PRESENTED,.numbers=presented,.num_count=4}};
 if(malformed_command){
  header[0]=LP_OUTCOME_PRESENTED;header[8]=LP_PHASE_IDLE;header[9]=99;
  header[10]=header[11]=0;
  records[1]=records[2];
 }else{
  uint32_t snapshot[]={42,1,1,2,8,99,0,0,0};
  LpRawRecord record={.tag=LP_TAG_SNAP_HEADER,.numbers=snapshot,.num_count=9};
  assert(lp_raw_encode(LP_SCHEMA_VERSION,&record,1,&held_packet));
 }
 assert(lp_raw_encode(LP_SCHEMA_VERSION,records,2,&packet));
}
int main(void){
 for(unsigned malformed=0;malformed<2;malformed++){
  HostApp app={0};app.runtime_handle=1;app.cfg.headless=true;app.pub_cap=4096;
  app.epoch=(LpEpoch){42,1,1};app.generation=7;app.delivery_commit=10;app.next_seq=2;
  lp_mirror_init(&app.mirror);app.mirror.generation=7;
  char err[128];LpReplyOp create={.kind=LP_OP_CREATE_TEXT,.id=1,.value="old",.value_len=3};
  assert(lp_mirror_apply_op(&app.mirror,&create,err,sizeof err));
  LpMirrorNode *old=lp_mirror_get(&app.mirror,1);make_packet(malformed);
  bool accepted=host_dispatch_raw(&app,NULL,0,true);
  if(malformed){
   assert(!accepted&&app.terminal&&strstr(app.terminal_msg,"released command refused"));
   assert(app.generation==7&&app.delivery_commit==10&&app.next_seq==2);
   assert(app.mirror.generation==7&&app.mirror.count==1&&lp_mirror_get(&app.mirror,1)==old);
   assert(!strcmp(old->value,"old")&&!lp_mirror_get(&app.mirror,2));
   assert(!app.queued_effect_count&&!app.pending_timer_count&&!app.work_timers);
  }else{
   assert(accepted&&!app.terminal&&app.generation==8&&app.delivery_commit==99&&app.next_seq==3);
   assert(app.mirror.count==2&&!strcmp(lp_mirror_get(&app.mirror,2)->value,"candidate"));
  }
  lp_mirror_free(&app.mirror);lp_buf_free(&packet);lp_buf_free(&held_packet);
 }
 puts("PASS actual host command admission before mirror/header publication: malformed refusal preserves exact prior mirror, generation, delivery and sequence; valid control installs");
}
