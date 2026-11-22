/* Actual compiled Lean modules + current shared C codec/mirror. This runs the
 * Apple byte-bridge C source on the host; it is not Mach-O/signing/UI evidence. */
#include "../../Sources/CLakeportLP2/include/lp2_native_instance.h"
#include "../../../lakeport-host/native/web_host.h"
#include "../../../lakeport-web/host/lakeport.h"
#include <assert.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
typedef struct {
    LpAppleInstance id;
    LpWebHost *host;
    LpEpoch epoch;
    uint32_t seq,generation,commit;
    LpPhase phase;
} App;
static void receive(App *app,LpByteBuf *request){
    assert(lpai_write_input(app->id,request->data,(uint32_t)request->len)==request->len);
    uint32_t before=lpai_call_token(app->id);
    assert(lpai_dispatch(app->id,(uint32_t)request->len,262144,262144)==LP_FRAME_INSTALLED);
    uint32_t token=lpai_call_token(app->id);assert(token==before+1);
    if(before)assert(lpai_read_public(app->id,before,NULL,0)==UINT32_MAX);
    uint32_t pub_len=lpai_public_len(app->id,token),held_len=lpai_held_len(app->id,token);
    uint8_t *pub=malloc(pub_len?pub_len:1),*held=malloc(held_len?held_len:1);assert(pub&&held);
    assert(lpai_read_public(app->id,token,pub,pub_len)==pub_len);
    assert(lpai_read_held(app->id,token,held,held_len)==held_len);
    char error[256]={0};
    assert(lp_web_host_accept(app->host,pub,pub_len,held,held_len,false,app->epoch,app->seq,error,sizeof error));
    const LpReplyMessage *reply=lp_web_host_reply(app->host);assert(reply&&!reply->presented_count);
    const LpSnapshot *snapshot=lp_web_host_snapshot(app->host);assert(!snapshot||!snapshot->image_count);
    app->seq=reply->header.next_transport_seq;app->generation=reply->header.generation;
    app->commit=reply->header.host_delivery_commit;app->phase=reply->header.phase;
    free(pub);free(held);lp_buf_free(request);
}
static void acknowledge(App *app){
    for(int i=0;(app->phase==LP_PHASE_AWAIT_ACK||app->phase==LP_PHASE_AWAIT_REMOUNT_ACK)&&i<8;i++){
        LpByteBuf request={0};assert(lp_req2_encode_ack(app->epoch,app->seq,app->generation,app->commit,&request));receive(app,&request);
    }
    assert(app->phase==LP_PHASE_IDLE);
}
static App opened(LpAppleInstance id,uint32_t reload){
    assert(id&&lpai_glue_abi(id)==5&&lpai_wire_schema(id)==3&&lpai_ptr_bytes(id)==8&&lpai_min_public_cap(id)==56);
    assert(lpai_reserve(id,65536,262144,262144)==LP_OK);assert(lpai_init(id)==LP_OK);
    App app={.id=id,.host=lp_web_host_new(),.epoch={42,1,reload}};assert(app.host);return app;
}
static void start(App *app){LpByteBuf request={0};assert(lp_req2_encode_initialize(app->epoch,app->seq,&request));receive(app,&request);acknowledge(app);}
static void click(App *app){
    const LpViewMirror *mirror=lp_web_host_mirror(app->host);uint32_t button=UINT32_MAX;
    for(size_t i=0;i<mirror->bucket_cap;i++){const LpMirrorNode *n=mirror->buckets[i];if(n&&n->kind==LP_NODE_BUTTON&&n->label&&!strcmp(n->label,"Increment"))button=n->id;}
    assert(button!=UINT32_MAX);LpByteBuf request={0};LpElementEvent event={.kind=LP_EVENT_CLICK};
    assert(lp_req2_encode_element_capture(app->epoch,app->seq,app->generation,button,&event,&request));receive(app,&request);acknowledge(app);
}
static void count_is(App *app,const char *expected){
    const LpViewMirror *mirror=lp_web_host_mirror(app->host);int found=0;
    for(size_t i=0;i<mirror->bucket_cap;i++){const LpMirrorNode *n=mirror->buckets[i];if(n&&n->kind==LP_NODE_TEXT&&n->value&&!strcmp(n->value,expected))found=1;}
    assert(found);
}
static void close_app(App *app){assert(lpai_close(app->id)==LP_OK);lp_web_host_free(app->host);}
static void *foreign(void *pointer){
    LpAppleInstance id=*(LpAppleInstance *)pointer;
    assert(!lpai_call_token(id));
    assert(lpai_dispose(id)==LP_E_INVALID_HANDLE);
    assert(lpai_close(id)==LP_E_INVALID_HANDLE);
    LpAppleInstance own=lpai_open();
    assert(own!=0&&own!=id);
    assert(lpai_close(own)==LP_OK);
    return NULL;
}
int main(int argc,char **argv){
    assert(argc==3);char error[256]={0};
    App old=opened(lpai_open(),1);start(&old);click(&old);click(&old);count_is(&old,"2");
    pthread_t thread;assert(!pthread_create(&thread,NULL,foreign,&old.id));assert(!pthread_join(thread,NULL));count_is(&old,"2");
    if(!strcmp(argv[1],"production")){
        assert(!lpai_open_module(argv[2],error,sizeof error));assert(strstr(error,"disabled"));click(&old);count_is(&old,"3");close_app(&old);
        puts("PASS production bridge refuses module loading; real Lean builtin remains active");return 0;
    }
    uint8_t *checkpoint=NULL;uint32_t length=0;assert(lpai_checkpoint(old.id,&checkpoint,&length)==LP_OK);
    App bad=opened(lpai_open_module(argv[2],error,sizeof error),2);
    assert(lpai_restore(bad.id,checkpoint,length,2)!=LP_OK);close_app(&bad);lpai_free_bytes(checkpoint);
    click(&old);count_is(&old,"3");assert(lpai_checkpoint(old.id,&checkpoint,&length)==LP_OK);
    App next=opened(lpai_open_module(argv[1],error,sizeof error),2);
    assert(lpai_restore(next.id,checkpoint,length,2)==LP_OK);lpai_free_bytes(checkpoint);start(&next);count_is(&next,"3");
    LpAppleInstance stale=old.id;close_app(&old);assert(lpai_close(stale)==LP_E_INVALID_HANDLE);
    assert(lpai_dispatch(stale,0,262144,262144)==LP_E_INVALID_HANDLE);click(&next);count_is(&next,"5");
    LpByteBuf request={0};assert(lp_req2_encode_drain((LpEpoch){42,1,1},next.seq,&request));
    assert(lpai_write_input(next.id,request.data,(uint32_t)request.len)==request.len);
    assert(lpai_dispatch(next.id,(uint32_t)request.len,262144,262144)==LP_FRAME_REFUSED);lp_buf_free(&request);
    uint8_t refused[56];uint32_t token=lpai_call_token(next.id);assert(lpai_read_public(next.id,token,refused,sizeof refused)==sizeof refused);
    LpRejectX reject={0};assert(lp_rejectx_decode(refused,sizeof refused,&reject,error,sizeof error));assert(reject.kind==0&&reject.code==1);
    close_app(&next);puts("PASS native byte bridge: actual Lean +1->+2, retained3->5, incompatible retains old, stale ID/epoch/token and foreign thread refusal");
    return 0;
}
