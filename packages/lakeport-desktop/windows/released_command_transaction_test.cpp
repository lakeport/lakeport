/* Actual host install path and canonical codecs, synthetic ABI packet transport.
 * No Lean application execution or OS network conformance claim. */
#define LAKEPORT_HOST_NO_MAIN 1
#define LAKEPORT_HOST_NO_BUILTIN_RUNTIME 1
#include "lakeport_windows_host.cpp"
#include <assert.h>
static uint8_t input[128];
static LpByteBuf packet;
static LpByteBuf held_packet;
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
static LpDevRuntimeApi make_test_runtime_api(void){
 LpDevRuntimeApi api={};
 api.module_abi=LP_DEV_MODULE_ABI;
 api.struct_bytes=sizeof(LpDevRuntimeApi);
 api.reserve=lp_reserve;
 api.in_cap=lp_in_cap;
 api.public_cap=lp_public_cap;
 api.held_cap=lp_held_cap;
 api.in_buf=lp_in_buf;
 api.dispatch=lp_dispatch;
 api.call_token=lp_call_token;
 api.public_len=lp_public_len;
 api.held_len=lp_held_len;
 api.public_buf=lp_public_buf;
 api.held_buf=lp_held_buf;
 return api;
}
static void make_packet(unsigned mode,bool release){
 uint32_t header[]={1,0,42,1,1,8,99,3,1,0,1,99,mode?(mode==3?2u:1u):0u,0,0,0,1,0};
 uint32_t id[]={2};LpSpanStr text={"candidate",9};
 /* Packed single byte ff is structurally valid Raw but not a Data envelope. */
 uint32_t presented[]={99,0,1,255};
 // Independently assembled canonical KV write envelope: binary value a\0b.
 uint8_t command[]={'L','P','D','T',1,0,0,0,1,0,0,0,1,
 6,2,6,2,6,4,4,8,3,1,0,0,0,4,8,3,1,0,0,0,77,8,6,
 1,0,0,0,'k',6,3,0,0,0,'a',0,'b'};
 if(mode==5)command[12]=2; // unknown module epoch
 if(mode==6){command[26]=10;command[40]='7';}
 if(mode==7)command[26]=10; // invalid connection ID must still refuse canonically // real WS send shape, admitted for the real HWND-independent executor
 uint32_t good[3+(sizeof(command)+3)/4]={99,0,sizeof(command)};
 for(size_t j=0;j<sizeof(command);j++)good[3+j/4]|=(uint32_t)command[j]<<(8*(j%4));
 LpRawRecord records[4]={};
 records[0].tag=LP_TAG_HEADER;records[0].numbers=header;records[0].num_count=18;
 records[1].tag=LP_TAG_CREATE_TEXT;records[1].numbers=id;records[1].num_count=1;records[1].texts=&text;records[1].text_count=1;
 records[2].tag=LP_TAG_PRESENTED;records[2].numbers=presented;records[2].num_count=4;
 const uint8_t save[]={'L','P','D','T',1,0,0,0,0,0,0,0,2,3,1,0,0,0,7};
 uint32_t saved[8]={99,0,sizeof(save)};
 for(size_t j=0;j<sizeof(save);j++)saved[3+j/4]|=(uint32_t)save[j]<<(8*(j%4));
 size_t n=2;
 if(mode==1)n=3;
 if(mode>=2){records[2].numbers=good;records[2].num_count=sizeof(good)/sizeof(*good);n=3;}
 if(mode==3){presented[1]=1;records[3].tag=LP_TAG_PRESENTED;records[3].numbers=presented;records[3].num_count=4;n=4;}
 if(mode==4){records[2].numbers=saved;records[2].num_count=8;}
 if(release){
  header[0]=LP_OUTCOME_PRESENTED;header[7]=4;header[8]=LP_PHASE_IDLE;
  header[9]=99;header[10]=header[11]=header[12]=0;
  // Presentation releases commands; semantic view operations belong to commit.
  records[1]=records[2];if(n==4)records[2]=records[3];
  assert(lp_raw_encode(LP_SCHEMA_VERSION,records,n-1,&packet));
 }else{
  assert(lp_raw_encode(LP_SCHEMA_VERSION,records,2,&packet));
  const unsigned count=mode?(mode==3?2u:1u):0u;
  uint32_t snapshot[]={42,1,1,2,8,99,0,count,count*(uint32_t)sizeof(command)};
  LpRawRecord held[3]={};held[0].tag=LP_TAG_SNAP_HEADER;
  held[0].numbers=snapshot;held[0].num_count=9;
  for(unsigned j=0;j<count;j++){held[j+1].tag=LP_TAG_SNAP_IMAGE;
   held[j+1].numbers=good+2;held[j+1].num_count=sizeof(good)/sizeof(*good)-2;}
  assert(lp_raw_encode(LP_SCHEMA_VERSION,held,count+1,&held_packet));
 }
}

static void free_config_test(HostConfig *c){free(c->app_name);free(c->title);free(c->bundle_id);for(size_t i=0;i<c->action_count;i++)free(c->actions[i].text);free(c->actions);}
static void config_tests(){
 const std::string base="{\"schema\":\"lakeport.windows-app/2\",\"stylesheet\":\"bundle.lpcss\",\"name\":\""+std::string(4097,'n')+"\",\"title\":\"escaped \\uD83D\\uDE80 \\\" \\\\\",\"bundleId\":\""+std::string(2049,'b')+"\",\"hostEpoch\":[4294967295,1,1],\"publicCap\":2147483647,\"heldCap\":0,\"width\":1280,\"height\":800}";
 HostConfig c={};assert(parse_app_metadata(&c,base.data(),base.size()));assert(strlen(c.app_name)==4097&&strlen(c.bundle_id)==2049&&c.epoch.owner==UINT32_MAX);assert(strstr(c.title,"\xf0\x9f\x9a\x80"));free_config_test(&c);
 const char *bad[]={"{", "{}", "{\"name\":\"a\",\"name\":\"b\"}","{\"name\\u0000evil\":\"x\"}"};
 for(auto b:bad){HostConfig t={};assert(!parse_app_metadata(&t,b,strlen(b)));free_config_test(&t);}
 const char *from[]={"4294967295","4294967295","1280","800"};const char *to[]={"4294967296","-1","2147483648","1.0"};
 for(size_t i=0;i<4;i++){auto b=base;auto pos=b.find(from[i]);assert(pos!=std::string::npos);b.replace(pos,strlen(from[i]),to[i]);HostConfig t={};assert(!parse_app_metadata(&t,b.data(),b.size()));free_config_test(&t);}
 for(const char *capacity:{"2147483648","55"}){auto b=base;auto pos=b.find("\"publicCap\":2147483647");assert(pos!=std::string::npos);b.replace(pos,strlen("\"publicCap\":2147483647"),std::string("\"publicCap\":")+capacity);HostConfig bad={};assert(!parse_app_metadata(&bad,b.data(),b.size()));free_config_test(&bad);}
 uint32_t n;assert(decimal_u32("4294967295",10,&n)&&n==UINT32_MAX);for(auto b:{"4294967296","-1","1x","","+1"})assert(!decimal_u32(b,strlen(b),&n));
 HostConfig t={};std::string text(65537,'x');for(unsigned i=0;i<33;i++)assert(push_cli_action(&t,ACT_INPUT_SERIAL,UINT32_MAX,text.c_str()));assert(t.action_count==33);for(size_t i=0;i<t.action_count;i++)assert(strlen(t.actions[i].text)==text.size()&&!memcmp(t.actions[i].text,text.data(),text.size()));free_config_test(&t);
 puts("PASS strict exact Windows metadata and action ownership, Unicode, duplicates, NUL keys, numeric bounds");
}
int main(void){
 config_tests();
 const LpDevRuntimeApi test_api = make_test_runtime_api();
 for(unsigned malformed=0;malformed<8;malformed++){
  HostApp app={0};app.runtime=&test_api;app.runtime_handle=1;app.cfg.headless=true;app.pub_cap=4096;
  app.epoch=LpEpoch{42,1,1};app.generation=7;app.delivery_commit=10;app.next_seq=2;
  lp_mirror_init(&app.mirror);app.mirror.generation=7;
  char err[128];LpReplyOp create={};create.kind=LP_OP_CREATE_TEXT;create.id=1;create.value=(char*)"old";create.value_len=3;
  assert(lp_mirror_apply_op(&app.mirror,&create,err,sizeof err));
  LpMirrorNode *old=lp_mirror_get(&app.mirror,1);make_packet(malformed,false);
  assert(host_dispatch_raw(&app,NULL,0,true));
  assert(app.generation==8&&app.delivery_commit==99&&app.next_seq==3);
  assert(app.mirror.count==2&&!strcmp(lp_mirror_get(&app.mirror,2)->value,"candidate"));
  assert(!app.queued_effect_count); // Held images never execute before ack.
  old=lp_mirror_get(&app.mirror,1); // Exact accepted state after transactional commit.
  LpMirrorNode *committed=lp_mirror_get(&app.mirror,2);
  lp_buf_free(&packet);lp_buf_free(&held_packet);
  bool accepted=true;
  if(malformed){make_packet(malformed,true);accepted=host_dispatch_raw(&app,NULL,0,true);}
  if(malformed==1 || (malformed>=3 && malformed<=5) || malformed==7){
   assert(!accepted&&app.terminal&&strstr(app.terminal_msg,"released command refused"));
   assert(app.generation==8&&app.delivery_commit==99&&app.next_seq==3);
   assert(app.mirror.generation==8&&app.mirror.count==2&&lp_mirror_get(&app.mirror,1)==old);
   assert(!strcmp(old->value,"old")&&lp_mirror_get(&app.mirror,2)==committed);
   assert(!app.queued_effect_count&&!app.pending_timer_count);
  }else{
   assert(accepted&&!app.terminal&&app.generation==8&&app.delivery_commit==99&&app.next_seq==(malformed?4u:3u));
   assert(app.mirror.count==2&&!strcmp(lp_mirror_get(&app.mirror,2)->value,"candidate"));
  }
  if(malformed==6){assert(app.queued_effect_count==1 && app.queued_effects[0].op_tag==10);}
  if(malformed==2){assert(app.queued_effect_count==1 && app.queued_effects[0].op_tag==4);
   assert(app.queued_effects[0].arg2_len==3 && !memcmp(app.queued_effects[0].arg2,"a\0b",3));}
  for(size_t j=0;j<app.queued_effect_count;j++)lp_effect_req_free(&app.queued_effects[j]);
  free(app.queued_effects);lp_mirror_free(&app.mirror);lp_buf_free(&packet);
 }
 // Real asynchronous WinHTTP executor without HWND: loopback refusal, no fabricated host response.
 LpwWs *ws=lpw_ws_create(NULL);assert(ws);
 LpEffectReq connect={};connect.op_tag=9;connect.req_id=901;
 connect.arg1=(char *)"ws://127.0.0.1:1/";connect.arg1_len=strlen(connect.arg1);
 connect.arg2=(char *)"";connect.arg_lengths_known=true;
 assert(lpw_ws_execute_request(ws,&connect));
 LpwWsEvent *events=NULL;
 for(unsigned poll=0;poll<500 && !events;poll++){events=lpw_ws_drain(ws);if(!events)Sleep(10);}
 assert(events && events->id==901 && events->tag==10 && events->code!=1000);
 while(events){auto *next=events->next;free(events->text);free(events);events=next;}
 lpw_ws_destroy(ws);
 puts("PASS real HWND-independent WebSocket connection refusal completion (WinHTTP loopback, no send)");
 puts("PASS actual host command admission before mirror/header publication: malformed refusal preserves exact prior mirror, generation, delivery and sequence; valid control installs");
}
