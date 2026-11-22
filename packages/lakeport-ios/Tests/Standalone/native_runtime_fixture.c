#include "native_runtime_fixture.h"
#include "../../../lakeport-host/native/web_host.h"
#include <stdlib.h>
#include <string.h>
struct LpaiRuntimeFixture {
    LpWebHost *host;
    LpEpoch epoch,sent_epoch;
    uint32_t seq,sent_seq,generation,commit;
    LpPhase phase;
    LpByteBuf request;
    char error[256];
};
LpaiRuntimeFixture *lpai_fixture_new(uint32_t reload){
    LpaiRuntimeFixture *f=calloc(1,sizeof(*f));if(!f)return NULL;
    f->host=lp_web_host_new();if(!f->host){free(f);return NULL;}
    f->epoch=(LpEpoch){42,1,reload};return f;
}
void lpai_fixture_free(LpaiRuntimeFixture *f){if(f){lp_web_host_free(f->host);lp_buf_free(&f->request);free(f);}}
const uint8_t *lpai_fixture_request(LpaiRuntimeFixture *f,uint32_t action,size_t *length){
    if(!f||!length)return NULL;
    lp_buf_free(&f->request);lp_buf_init(&f->request);f->sent_epoch=f->epoch;f->sent_seq=f->seq;
    bool ok=false;
    if(action==0)ok=lp_req2_encode_initialize(f->epoch,f->seq,&f->request);
    else if(action==1)ok=lp_req2_encode_ack(f->epoch,f->seq,f->generation,f->commit,&f->request);
    else if(action==2){
        const LpViewMirror *m=lp_web_host_mirror(f->host);uint32_t button=UINT32_MAX;
        for(size_t i=0;i<m->bucket_cap;i++){const LpMirrorNode *n=m->buckets[i];if(n&&n->kind==LP_NODE_BUTTON&&n->label&&!strcmp(n->label,"Increment"))button=n->id;}
        if(button==UINT32_MAX)return NULL;
        LpElementEvent event={.kind=LP_EVENT_CLICK};
        ok=lp_req2_encode_element_capture(f->epoch,f->seq,f->generation,button,&event,&f->request);
    } else if(action==3)ok=lp_req2_encode_drain(f->epoch,f->seq,&f->request);
    else if(action==4){f->sent_epoch.reload=1;ok=lp_req2_encode_drain(f->sent_epoch,f->seq,&f->request);}
    if(!ok)return NULL;
    *length=f->request.len;return f->request.data;
}
int lpai_fixture_accept(LpaiRuntimeFixture *f,int32_t status,const uint8_t *pub,size_t pub_len,const uint8_t *held,size_t held_len){
    if(!f||(status!=1&&status!=2))return 0;
    if(!lp_web_host_accept(f->host,pub,pub_len,held,held_len,status==1,f->sent_epoch,f->sent_seq,f->error,sizeof f->error))return 0;
    if(status==1){const LpRejectX *r=lp_web_host_reject(f->host);return r&&r->kind==0&&r->code==1;}
    const LpReplyMessage *r=lp_web_host_reply(f->host);const LpSnapshot *s=lp_web_host_snapshot(f->host);
    if(!r||r->presented_count||(s&&s->image_count))return 0;
    f->seq=r->header.next_transport_seq;f->generation=r->header.generation;
    f->commit=r->header.host_delivery_commit;f->phase=r->header.phase;return 1;
}
uint32_t lpai_fixture_phase(const LpaiRuntimeFixture *f){return f?(uint32_t)f->phase:UINT32_MAX;}
int lpai_fixture_count_is(const LpaiRuntimeFixture *f,const char *expected){
    if(!f||!expected)return 0;
    const LpViewMirror *m=lp_web_host_mirror(f->host);
    for(size_t i=0;i<m->bucket_cap;i++){const LpMirrorNode *n=m->buckets[i];if(n&&n->kind==LP_NODE_TEXT&&n->value&&!strcmp(n->value,expected))return 1;}
    return 0;
}
const char *lpai_fixture_error(const LpaiRuntimeFixture *f){return f?f->error:"missing fixture";}
