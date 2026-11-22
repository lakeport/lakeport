/* Exact production host admission segments, with real Reply2/LPST/mirror implementations. */
#include "../lpcss_native.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
typedef struct {LpViewMirror mirror;LpEpoch epoch;uint32_t generation,delivery_commit,next_seq;LpPhase phase;LpReadiness readiness;bool terminal;char terminal_msg[512];} TestHost;
#include "selectors_host_admission.inc"
static int checks,failures;
#define CHECK(v,n) do{checks++;if(!(v)){failures++;printf("not ok %d - %s\n",checks,n);}else printf("ok %d - %s\n",checks,n);}while(0)
static void str(LpByteBuf *b,const char *s,size_t n){lp_buf_push_u16(b,(uint16_t)n);lp_buf_push_bytes(b,(const uint8_t *)s,n);}
static void style(LpByteBuf *b,uint32_t id,const char *s,size_t n){lp_buf_push_u8(b,LP_LPST_OP_UPSERT);lp_buf_push_u32(b,id);lp_buf_push_u8(b,LP_TAG_KIND_DIV);lp_buf_push_u8(b,0);lp_buf_push_u16(b,0);lp_buf_push_u32(b,0);lp_buf_push_u32(b,0);str(b,"",0);str(b,"",0);lp_buf_push_u16(b,0);lp_buf_push_u16(b,1);str(b,"edge",4);str(b,s,n);}
static void packet(LpByteBuf *b,bool nul,bool bad_op) {
 uint32_t header[]={LP_OUTCOME_REMOUNTING,0,99,98,97,42,41,123,LP_PHASE_AWAIT_REMOUNT_ACK,0,0,0,0,0,0,0,0,LP_READY_DRAIN_OBSERVER};uint32_t id=bad_op?99:2;LpSpanStr text={(char *)"new",3};LpRawRecord records[2];memset(records,0,sizeof(records));records[0].tag=LP_TAG_HEADER;records[0].numbers=header;records[0].num_count=18;records[1].tag=bad_op?LP_TAG_SET_TEXT:LP_TAG_CREATE_TEXT;records[1].numbers=&id;records[1].num_count=1;records[1].texts=&text;records[1].text_count=1;
 lp_buf_init(b);lp_raw_encode(LP_SCHEMA_VERSION,records,2,b);size_t offset=b->len;LpByteBuf patch;lp_buf_init(&patch);lp_buf_push_u32(&patch,2);style(&patch,1,"safe",4);const char edge[]={'f','o','o',0,'b','a','r'};style(&patch,2,nul?edge:"safe",nul?sizeof(edge):4);lp_buf_push_bytes(b,patch.data,patch.len);lp_buf_push_u32(b,(uint32_t)offset);lp_buf_push_u32(b,(uint32_t)patch.len);lp_buf_push_u32(b,LP_LPST_VERSION);lp_buf_push_u32(b,LP_LPST_MAGIC);lp_buf_free(&patch);
}
static void init(TestHost *app){memset(app,0,sizeof(*app));lp_mirror_init(&app->mirror);app->epoch=(LpEpoch){1,2,3};app->generation=4;app->next_seq=5;LpReplyOp op;memset(&op,0,sizeof(op));op.kind=LP_OP_CREATE_TEXT;op.id=1;op.value=(char *)"old";op.value_len=3;char error[100];lp_mirror_apply_op(&app->mirror,&op,error,sizeof(error));}
typedef bool (*Admission)(TestHost *,uint8_t *,size_t,uint8_t *,size_t);
static void run(Admission admit,const char *name){printf("# exact production segment: %s\n",name);for(int scenario=0;scenario<4;scenario++){TestHost app;init(&app);LpByteBuf bytes;packet(&bytes,scenario==0,scenario==3);uint8_t *held=(scenario<=1)?calloc(1,1):NULL;bool ok=admit(&app,bytes.data,bytes.len,held,held?1:0);bytes.data=NULL;
 if(scenario==0){CHECK(!ok&&app.terminal&&strstr(app.terminal_msg,"LPST patch decode failed"),"NUL LPST rejected before even malformed held snapshot is decoded");CHECK(app.epoch.owner==1&&app.generation==4&&app.next_seq==5&&lp_mirror_get(&app.mirror,1)&&!lp_mirror_get(&app.mirror,2),"NUL admission rejection preserves host epoch/state and remount/op mirror subjects");}
 else if(scenario==1){CHECK(!ok&&app.terminal&&strstr(app.terminal_msg,"Snapshot decode failed"),"invalid held snapshot releases previously staged valid patch");CHECK(app.epoch.owner==1&&lp_mirror_get(&app.mirror,1),"held decoding failure precedes host state/mirror mutation");}
 else if(scenario==2){LpMirrorNode *node=lp_mirror_get(&app.mirror,2);CHECK(ok&&!app.terminal&&app.epoch.owner==99&&app.generation==42&&!lp_mirror_get(&app.mirror,1)&&node&&node->style&&!strcmp(lp_node_style_attr(node->style,"edge"),"safe"),"valid admission still applies remount, operations and staged style patch");}
 else CHECK(!ok&&app.terminal&&strstr(app.terminal_msg,"ViewMirror apply failed"),"operation failure releases staged patch; no full operation/allocation atomicity claim");
 lp_mirror_free(&app.mirror);}
}
int main(void){run(admit_linux,"Linux");run(admit_windows,"Windows");printf("1..%d\n",checks);return failures?1:0;}
