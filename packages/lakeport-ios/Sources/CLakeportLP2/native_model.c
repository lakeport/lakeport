#include "include/lp2_native_model.h"
#include "../../../lakeport-host/native/web_host.h"
#include <pthread.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <stdio.h>
#include <string.h>

struct LpAppleModel {
    pthread_t owner;
    uint64_t identity;
    LpWebHost *host;
    LpNativeEngine *engine;
    LpNativeStylesheet *styles;
    LpNativeFrame *frame;
    LpViewport viewport;
    LpInteractionState interaction;
    LpScrollState *scrolls;
    size_t scroll_count;
    uint32_t *native_mounts;
    size_t native_mount_count;
    LpAppleClock clock;
    LpByteBuf request;
    bool refused,building,destroying;
};
struct LpAppleStyleCandidate {
    pthread_t owner;
    uint64_t identity,revision;
    LpNativeStylesheet *styles;
    LpNativeFrame *frame;
    LpViewport viewport;
    bool consumed,destroying;
};
static atomic_uint_fast64_t next_identity=1;
static bool on_owner(const LpAppleModel *m){return m&&!m->destroying&&pthread_equal(m->owner,pthread_self());}
static void error_set(LpNativeError *error,LpNativeStatus status,const char *message){
    if(error){error->status=status;error->node_id=-1;snprintf(error->message,sizeof error->message,"%s",message);}
}
static bool bad(char *error,size_t cap,const char *message){if(error&&cap)snprintf(error,cap,"%s",message);return false;}
static uint64_t allocate_identity(void){
    uint_fast64_t id=atomic_load_explicit(&next_identity,memory_order_relaxed);
    while(id&&id<UINT64_MAX){if(atomic_compare_exchange_weak_explicit(&next_identity,&id,id+1,memory_order_relaxed,memory_order_relaxed))return id;}
    return 0;
}
void lpam_free(LpAppleModel *m){
    if(!on_owner(m)||m->building)return;
    m->destroying=true;
    free(m->scrolls);free(m->native_mounts);
    lp_web_host_free(m->host);lp_buf_free(&m->request);lp_native_frame_release(m->frame);
    lp_native_stylesheet_release(m->styles);lp_native_engine_release(m->engine);free(m);
}
static LpAppleModel *create_model(LpEpoch epoch,LpViewport viewport,const uint8_t *bytes,size_t length,LpNativeError *error){
    if(!epoch.reload){error_set(error,LP_NATIVE_INVALID_INPUT,"zero reload epoch");return NULL;}
    LpAppleModel *m=calloc(1,sizeof(*m));if(!m){error_set(error,LP_NATIVE_RESOURCE_FAILURE,"model allocation");return NULL;}
    m->identity=allocate_identity();m->owner=pthread_self();m->clock.epoch=epoch;m->viewport=viewport;
    m->interaction=(LpInteractionState){-1,-1,-1,-1,-1,NULL,0,0};
    m->host=lp_web_host_new();
    if(!m->identity||!m->host||lp_native_stylesheet_parse(bytes,length,&m->styles,error)!=LP_NATIVE_READY){
        if(!m->identity||!m->host)error_set(error,LP_NATIVE_RESOURCE_FAILURE,"model identity or canonical allocation");
        lpam_free(m);return NULL;
    }
    return m;
}
LpAppleModel *lpam_create(LpEpoch epoch,const LpNativeHostCallbacks *callbacks,LpViewport viewport,const uint8_t *bytes,size_t length,LpNativeError *error){
    LpAppleModel *m=create_model(epoch,viewport,bytes,length,error);if(!m)return NULL;
    if(lp_native_engine_create(callbacks,&m->engine,error)!=LP_NATIVE_READY){lpam_free(m);return NULL;}
    return m;
}
LpAppleModel *lpam_candidate(const LpAppleModel *old,uint32_t reload,const uint8_t *bytes,size_t length,LpNativeError *error){
    if(!on_owner(old)||old->clock.epoch.reload==UINT32_MAX||reload!=old->clock.epoch.reload+1){error_set(error,LP_NATIVE_INVALID_INPUT,"candidate owner/epoch refused");return NULL;}
    LpEpoch epoch=old->clock.epoch;epoch.reload=reload;
    LpAppleModel *m=create_model(epoch,old->viewport,bytes,length,error);if(!m)return NULL;
    if(!lp_native_engine_retain(old->engine)){error_set(error,LP_NATIVE_RESOURCE_FAILURE,"engine reference exhaustion");lpam_free(m);return NULL;}
    m->engine=old->engine;return m;
}
bool lpam_clock(const LpAppleModel *m,LpAppleClock *out){if(!on_owner(m)||!out)return false;*out=m->clock;return true;}
static bool begin(LpAppleModel *m){
    if(!on_owner(m)||m->building||m->clock.request_pending)return false;
    lp_buf_free(&m->request);lp_buf_init(&m->request);m->refused=false;return true;
}
static bool encoded(LpAppleModel *m,bool ok){if(ok)m->clock.request_pending=true;return ok;}
bool lpam_prepare_initialize(LpAppleModel *m){return begin(m)&&encoded(m,lp_req2_encode_initialize(m->clock.epoch,m->clock.next_sequence,&m->request));}
bool lpam_prepare_ack(LpAppleModel *m){return begin(m)&&encoded(m,lp_req2_encode_ack(m->clock.epoch,m->clock.next_sequence,m->clock.generation,m->clock.commit,&m->request));}
bool lpam_prepare_drain(LpAppleModel *m){return begin(m)&&encoded(m,lp_req2_encode_drain(m->clock.epoch,m->clock.next_sequence,&m->request));}
bool lpam_prepare_element(LpAppleModel *m,uint32_t serial,const LpElementEvent *event){
    return begin(m)&&event&&encoded(m,lp_req2_encode_element_capture(m->clock.epoch,m->clock.next_sequence,m->clock.generation,serial,event,&m->request));
}
bool lpam_prepare_input(LpAppleModel *m,uint32_t serial,const uint8_t *text,size_t length){
    return lpam_prepare_text_capture(m,serial,LP_CAPTURE_INPUT,0,0,text,length);
}
bool lpam_prepare_text_capture(LpAppleModel *m,uint32_t serial,uint32_t kind,uint32_t sequence,uint32_t origin,const uint8_t *text,size_t length){
    if(kind<1||kind>4||origin>1)return false;
    if(!begin(m)||m->clock.revision==UINT64_MAX||(!text&&length))return false;
    if(!lp_req2_encode_capture(m->clock.epoch,m->clock.next_sequence,m->clock.generation,serial,kind,sequence,origin,(const char *)text,length,&m->request))return false;
    char error[192]={0};
    if(!lp_web_host_observe_input(m->host,serial,m->clock.generation,text,length,error,sizeof error))return false;
    m->clock.revision++;
    return encoded(m,true);
}
bool lpam_prepare_named(LpAppleModel *m,uint32_t message,const uint8_t *bytes,size_t length){
    return begin(m)&&(!length||bytes)&&encoded(m,lp_req2_encode_named(m->clock.epoch,m->clock.next_sequence,message,bytes,length,&m->request));
}
int32_t lpam_named_response_fits(const uint8_t *bytes,size_t length,uint32_t capacity){
    if(length>capacity||length>LP_RAW_MAX_BYTES||(length&&!bytes))return 0;
    LpByteBuf request={0};
    bool ok=lp_req2_encode_named((LpEpoch){UINT32_MAX,UINT32_MAX,UINT32_MAX},UINT32_MAX,UINT32_MAX,bytes,length,&request);
    int32_t result=ok?(request.len<=capacity?1:0):-1;
    lp_buf_free(&request);return result;
}
bool lpam_retry_capacity(LpAppleModel *m){
    if(!on_owner(m)||m->building||m->clock.request_pending||!m->refused)return false;
    const LpRejectX *r=lp_web_host_reject(m->host);if(!r||r->kind!=9)return false;
    m->clock.request_pending=true;return true;
}
bool lpam_cancel_unexecuted_request(LpAppleModel *m){
    if(!on_owner(m)||m->building||!m->clock.request_pending)return false;
    m->clock.request_pending=false;return true;
}
const uint8_t *lpam_request_bytes(const LpAppleModel *m,size_t *length){
    if(!on_owner(m)||!m->clock.request_pending||!length)return NULL;
    *length=m->request.len;return m->request.data;
}
bool lpam_accept(LpAppleModel *m,int32_t status,const uint8_t *pub,size_t pub_len,const uint8_t *held,size_t held_len,char *error,size_t cap){
    if(!on_owner(m)||m->building||!m->clock.request_pending||(status!=1&&status!=2))return bad(error,cap,"native packet owner/request/status refused");
    if(m->clock.revision==UINT64_MAX)return bad(error,cap,"native model revision exhausted");
    if(!lp_web_host_accept(m->host,pub,pub_len,held,held_len,status==1,m->clock.epoch,m->clock.next_sequence,error,cap))return false;
    m->clock.request_pending=false;m->refused=status==1;m->clock.revision++;
    if(status==2){
        const LpReplyMessage *r=lp_web_host_reply(m->host);
        m->clock.next_sequence=r->header.next_transport_seq;m->clock.generation=r->header.generation;
        m->clock.commit=r->header.host_delivery_commit;m->clock.phase=(uint32_t)r->header.phase;
        m->clock.readiness=(uint32_t)r->header.readiness;m->clock.accepted=true;
    }
    return true;
}
bool lpam_reject(const LpAppleModel *m,LpRejectX *out){
    if(!on_owner(m)||!m->refused||!out)return false;
    const LpRejectX *r=lp_web_host_reject(m->host);if(!r)return false;*out=*r;return true;
}
size_t lpam_command_count(const LpAppleModel *m){const LpReplyMessage *r=on_owner(m)&&!m->refused?lp_web_host_reply(m->host):NULL;return r?r->presented_count:0;}
const uint8_t *lpam_command(const LpAppleModel *m,size_t index,size_t *length,uint32_t *commit,uint32_t *command_index){
    const LpReplyMessage *r=on_owner(m)&&!m->refused?lp_web_host_reply(m->host):NULL;
    if(!r||index>=r->presented_count||!length||!commit||!command_index)return NULL;
    const LpPresented *p=&r->presented[index];*length=p->len;*commit=p->commit_id;*command_index=p->index;return p->bytes;
}
bool lpam_has_held_commands(const LpAppleModel *m){
    const LpSnapshot *s=on_owner(m)?lp_web_host_snapshot(m->host):NULL;return s&&s->image_count;
}
size_t lpam_held_command_count(const LpAppleModel *m){
    const LpSnapshot *s=on_owner(m)?lp_web_host_snapshot(m->host):NULL;return s?s->image_count:0;
}
const uint8_t *lpam_held_command(const LpAppleModel *m,size_t index,size_t *length){
    const LpSnapshot *s=on_owner(m)?lp_web_host_snapshot(m->host):NULL;
    if(!s||index>=s->image_count||!length)return NULL;
    *length=s->images[index].len;return s->images[index].bytes;
}
bool lpam_has_native_views(const LpAppleModel *m){
    if(!on_owner(m))return true;
    const LpViewMirror *mirror=lp_web_host_mirror(m->host);
    for(size_t i=0;i<mirror->bucket_cap;i++){const LpMirrorNode *n=mirror->buckets[i];if(n&&n->element&&lp_element_attr(n->element,"viewType"))return true;}
    return false;
}
bool lpam_has_input_drafts(const LpAppleModel *m){
    if(!on_owner(m))return true;
    const LpViewMirror *mirror=lp_web_host_mirror(m->host);
    for(size_t i=0;i<mirror->bucket_cap;i++){
        const LpMirrorNode *n=mirror->buckets[i];if(!n||n->kind!=LP_NODE_INPUT)continue;
        /* Read the canonical, checked DTO through its public projection API.
         * This is not a Lean object/constructor layout access. */
        LpElementContentKind kind;LpElementString committed={0};
        if(!lp_element_props_kind(n->element,&kind)||kind!=LP_CONTENT_INPUT||
           !lp_element_value_string(lp_element_value_at(lp_element_value_at(n->element,0),1),&committed)||
           committed.length!=n->value_len||(committed.length&&memcmp(committed.data,n->value,committed.length)))return true;
    }
    return false;
}
static LpNativeStatus build(LpAppleModel *m,LpNativeStylesheet *styles,LpViewport viewport,double sample,LpNativeMotionPolicy motion,LpNativeFrame **out,LpNativeError *error){
    if(!on_owner(m)||m->building||!m->clock.accepted){error_set(error,LP_NATIVE_INVALID_INPUT,"native model not ready for frame");return LP_NATIVE_INVALID_INPUT;}
    const LpViewMirror *mirror=lp_web_host_mirror(m->host);
    uint32_t *valid_mounts=NULL;
    size_t valid_mount_count=0;
    if(m->native_mount_count>0&&m->native_mounts&&mirror){
        valid_mounts=(uint32_t *)malloc(m->native_mount_count*sizeof(uint32_t));
        if(!valid_mounts){error_set(error,LP_NATIVE_RESOURCE_FAILURE,"native mount filter allocation");return LP_NATIVE_RESOURCE_FAILURE;}
        for(size_t i=0;i<m->native_mount_count;i++){
            uint32_t mid=m->native_mounts[i];
            const LpMirrorNode *mn=lp_mirror_get((LpViewMirror *)mirror,mid);
            LpElementContentKind ck=LP_CONTENT_CONTAINER;
            if(!mn||!mn->element||!lp_element_props_kind(mn->element,&ck)||ck!=LP_CONTENT_NATIVE_VIEW)continue;
            bool dup=false;
            for(size_t j=0;j<valid_mount_count;j++){if(valid_mounts[j]==mid){dup=true;break;}}
            if(!dup)valid_mounts[valid_mount_count++]=mid;
        }
    }
    LpNativeFrameRequest request={.host_epoch=m->clock.epoch,.mirror=mirror,.stylesheet=styles,
        .viewport=viewport,.interaction=&m->interaction,
        .scrolls=m->scrolls,.scroll_count=m->scroll_count,
        .native_mounts=valid_mounts,.native_mount_count=valid_mount_count,
        .sample_time_ms=sample,.motion_policy=motion};
    LpNativeFrameReport report={0};m->building=true;
    LpNativeStatus status=lp_native_frame_build(m->engine,&request,out,&report,error);
    m->building=false;
    free(valid_mounts);
    return status;
}
LpNativeStatus lpam_build_frame(LpAppleModel *m,double sample,LpNativeMotionPolicy motion,LpNativeError *error){
    if(!on_owner(m)){error_set(error,LP_NATIVE_INVALID_INPUT,"frame owner refused");return LP_NATIVE_INVALID_INPUT;}
    return build(m,m->styles,m->viewport,sample,motion,&m->frame,error);
}
LpNativeFrame *lpam_acquire_frame(const LpAppleModel *m){return on_owner(m)&&lp_native_frame_retain(m->frame)?m->frame:NULL;}
static LpAppleStyleCandidate *prepare_style(LpAppleModel *m,LpNativeStylesheet *styles,LpViewport viewport,double sample,LpNativeMotionPolicy motion,LpNativeError *error){
    if(!on_owner(m)||m->building||m->clock.request_pending||m->clock.revision==UINT64_MAX){error_set(error,LP_NATIVE_INVALID_INPUT,"style candidate owner/revision refused");return NULL;}
    LpAppleStyleCandidate *candidate=calloc(1,sizeof(*candidate));
    if(!candidate){error_set(error,LP_NATIVE_RESOURCE_FAILURE,"style candidate allocation");return NULL;}
    candidate->owner=pthread_self();candidate->identity=m->identity;candidate->revision=m->clock.revision;candidate->viewport=viewport;
    if(!lp_native_stylesheet_retain(styles)){error_set(error,LP_NATIVE_RESOURCE_FAILURE,"stylesheet reference exhaustion");free(candidate);return NULL;}
    candidate->styles=styles;
    if(m->frame){if(!lp_native_frame_retain(m->frame)){error_set(error,LP_NATIVE_RESOURCE_FAILURE,"frame reference exhaustion");lpam_free_styles(candidate);return NULL;}candidate->frame=m->frame;}
    if(build(m,styles,viewport,sample,motion,&candidate->frame,error)!=LP_NATIVE_READY){lpam_free_styles(candidate);return NULL;}
    return candidate;
}
LpAppleStyleCandidate *lpam_prepare_styles(LpAppleModel *m,const uint8_t *bytes,size_t length,double sample,LpNativeMotionPolicy motion,LpNativeError *error){
    if(!on_owner(m)){error_set(error,LP_NATIVE_INVALID_INPUT,"style candidate owner refused");return NULL;}
    LpNativeStylesheet *styles=NULL;if(lp_native_stylesheet_parse(bytes,length,&styles,error)!=LP_NATIVE_READY)return NULL;
    LpAppleStyleCandidate *candidate=prepare_style(m,styles,m->viewport,sample,motion,error);lp_native_stylesheet_release(styles);return candidate;
}
LpAppleStyleCandidate *lpam_prepare_viewport(LpAppleModel *m,LpViewport viewport,double sample,LpNativeMotionPolicy motion,LpNativeError *error){
    if(!on_owner(m)){error_set(error,LP_NATIVE_INVALID_INPUT,"viewport candidate owner refused");return NULL;}
    return prepare_style(m,m->styles,viewport,sample,motion,error);
}
LpAppleStyleCandidate *lpam_prepare_relayout(LpAppleModel *m,double sample,LpNativeMotionPolicy motion,LpNativeError *error){
    if(!on_owner(m)){error_set(error,LP_NATIVE_INVALID_INPUT,"relayout candidate owner refused");return NULL;}
    return prepare_style(m,m->styles,m->viewport,sample,motion,error);
}
bool lpam_set_interaction(LpAppleModel *m,int64_t hover_id,int64_t active_id,int64_t focus_id,int64_t dragging_id,int64_t drop_over_id){
    if(!on_owner(m)||m->building)return false;
    m->interaction.hover_id=hover_id;
    m->interaction.active_id=active_id;
    m->interaction.focus_id=focus_id;
    m->interaction.dragging_id=dragging_id;
    m->interaction.drop_over_id=drop_over_id;
    return true;
}
bool lpam_set_scroll(LpAppleModel *m,int64_t node_id,float scroll_x,float scroll_y){
    if(!on_owner(m)||m->building)return false;
    for(size_t i=0;i<m->scroll_count;i++){
        if(m->scrolls[i].node_id==node_id){
            m->scrolls[i].scroll_x=scroll_x;
            m->scrolls[i].scroll_y=scroll_y;
            return true;
        }
    }
    if(m->scroll_count>=SIZE_MAX/sizeof(*m->scrolls))return false;
    LpScrollState *next=(LpScrollState *)realloc(m->scrolls,(m->scroll_count+1)*sizeof(*next));
    if(!next)return false;
    m->scrolls=next;
    m->scrolls[m->scroll_count++]=(LpScrollState){.node_id=node_id,.scroll_x=scroll_x,.scroll_y=scroll_y};
    return true;
}
bool lpam_clear_scrolls(LpAppleModel *m){
    if(!on_owner(m)||m->building)return false;
    free(m->scrolls);m->scrolls=NULL;m->scroll_count=0;
    return true;
}
bool lpam_set_native_mounts(LpAppleModel *m,const uint32_t *ids,size_t count){
    if(!on_owner(m)||m->building||(count&&!ids))return false;
    if(count==0){free(m->native_mounts);m->native_mounts=NULL;m->native_mount_count=0;return true;}
    if(count>SIZE_MAX/sizeof(uint32_t))return false;
    uint32_t *copy=(uint32_t *)malloc(count*sizeof(uint32_t));
    if(!copy)return false;
    memcpy(copy,ids,count*sizeof(uint32_t));
    free(m->native_mounts);
    m->native_mounts=copy;
    m->native_mount_count=count;
    return true;
}
LpNativeFrame *lpam_acquire_style_frame(const LpAppleStyleCandidate *candidate){return candidate&&pthread_equal(candidate->owner,pthread_self())&&!candidate->consumed&&lp_native_frame_retain(candidate->frame)?candidate->frame:NULL;}
bool lpam_commit_styles(LpAppleModel *m,LpAppleStyleCandidate *candidate){
    if(!on_owner(m)||m->building||!candidate||!pthread_equal(candidate->owner,pthread_self())||candidate->consumed||candidate->identity!=m->identity||candidate->revision!=m->clock.revision||m->clock.request_pending||m->clock.revision==UINT64_MAX)return false;
    m->building=true;
    LpNativeFrame *old_frame=m->frame;LpNativeStylesheet *old_styles=m->styles;
    m->frame=candidate->frame;m->styles=candidate->styles;m->viewport=candidate->viewport;m->clock.revision++;
    candidate->frame=NULL;candidate->styles=NULL;candidate->consumed=true;
    lp_native_frame_release(old_frame);lp_native_stylesheet_release(old_styles);m->building=false;return true;
}
void lpam_free_styles(LpAppleStyleCandidate *candidate){
    if(!candidate||!pthread_equal(candidate->owner,pthread_self())||candidate->destroying)return;
    candidate->destroying=true;candidate->consumed=true;
    LpNativeFrame *frame=candidate->frame;LpNativeStylesheet *styles=candidate->styles;
    candidate->frame=NULL;candidate->styles=NULL;
    lp_native_frame_release(frame);lp_native_stylesheet_release(styles);free(candidate);
}
