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
    for(size_t i=0;i<mirror->bucket_cap;i++){
        const LpMirrorNode *n=mirror->buckets[i];if(!n||!n->element)continue;
        LpElementContentKind ck=LP_CONTENT_CONTAINER;
        if((lp_element_props_kind(n->element,&ck)&&ck==LP_CONTENT_NATIVE_VIEW)||lp_element_attr(n->element,"viewType"))return true;
    }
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
static bool ascii_ieq(const char *a,const char *b){
    if(!a||!b)return a==b;
    while(*a&&*b){
        unsigned char ca=(unsigned char)*a++,cb=(unsigned char)*b++;
        if(ca>='A'&&ca<='Z')ca=(unsigned char)(ca+('a'-'A'));
        if(cb>='A'&&cb<='Z')cb=(unsigned char)(cb+('a'-'A'));
        if(ca!=cb)return false;
    }
    return *a=='\0'&&*b=='\0';
}
static const char *hmr_node_key(const LpMirrorNode *n,size_t *out_len){
    if(out_len)*out_len=0;
    if(!n)return NULL;
    if(n->element){
        const LpElementValue *lc=lp_element_value_at(lp_element_value_at(n->element,10),2);
        LpElementString ks={0};
        if(lp_element_value_string(lp_element_value_at(lc,0),&ks)&&ks.data&&ks.length>0&&!memchr(ks.data,'\0',ks.length)){
            if(out_len)*out_len=ks.length;
            return (const char *)ks.data;
        }
        const char *attrs[]={"id","data-key","key","name","aria-label"};
        for(size_t i=0;i<sizeof(attrs)/sizeof(attrs[0]);i++){
            const char *k=lp_element_attr(n->element,attrs[i]);
            if((!k||!*k)&&n->style)k=lp_node_style_attr(n->style,attrs[i]);
            if(k&&*k){if(out_len)*out_len=strlen(k);return k;}
        }
    }else if(n->style){
        const char *attrs[]={"id","data-key","key","name","aria-label"};
        for(size_t i=0;i<sizeof(attrs)/sizeof(attrs[0]);i++){
            const char *k=lp_node_style_attr(n->style,attrs[i]);
            if(k&&*k){if(out_len)*out_len=strlen(k);return k;}
        }
    }
    if(n->label&&n->label_len>0&&!memchr(n->label,'\0',n->label_len)){
        if(out_len)*out_len=n->label_len;
        return n->label;
    }
    return NULL;
}
static bool hmr_key_eq(const char *a,size_t alen,const char *b,size_t blen){
    return a&&b&&alen>0&&alen==blen&&memcmp(a,b,alen)==0;
}
static size_t hmr_count_key(const LpViewMirror *mirror,const char *key,size_t key_len){
    if(!mirror||!key||!key_len)return 0;
    size_t count=0;
    for(size_t i=0;i<mirror->bucket_cap;i++){
        const LpMirrorNode *n=mirror->buckets[i];if(!n)continue;
        size_t nlen=0;const char *nk=hmr_node_key(n,&nlen);
        if(hmr_key_eq(nk,nlen,key,key_len))count++;
    }
    return count;
}
static const LpMirrorNode *hmr_find_unique_by_key(const LpViewMirror *mirror,const char *key,size_t key_len){
    if(!mirror||!key||!key_len)return NULL;
    const LpMirrorNode *hit=NULL;
    for(size_t i=0;i<mirror->bucket_cap;i++){
        const LpMirrorNode *n=mirror->buckets[i];if(!n)continue;
        size_t nlen=0;const char *nk=hmr_node_key(n,&nlen);
        if(hmr_key_eq(nk,nlen,key,key_len)){
            if(hit)return NULL;
            hit=n;
        }
    }
    return hit;
}
static int64_t hmr_resolve_node(const LpViewMirror *old_mirror,const LpViewMirror *new_mirror,int64_t old_id){
    if(old_id<0||!old_mirror||!new_mirror)return -1;
    const LpMirrorNode *old_node=lp_mirror_get((LpViewMirror *)old_mirror,(uint32_t)old_id);
    if(!old_node)return -1;
    size_t klen=0;const char *old_key=hmr_node_key(old_node,&klen);
    if(old_key&&klen>0){
        if(hmr_count_key(old_mirror,old_key,klen)!=1)return -1;
        const LpMirrorNode *cand=hmr_find_unique_by_key(new_mirror,old_key,klen);
        return (cand&&cand->kind==old_node->kind)?(int64_t)cand->id:-1;
    }
    const LpMirrorNode *same_id=lp_mirror_get((LpViewMirror *)new_mirror,(uint32_t)old_id);
    size_t slen=0;
    if(same_id&&same_id->kind==old_node->kind&&!hmr_node_key(same_id,&slen))return (int64_t)same_id->id;
    return -1;
}
static bool hmr_is_native_view_node(const LpMirrorNode *mn){
    if(!mn||!mn->element)return false;
    LpElementContentKind ck=LP_CONTENT_CONTAINER;
    return (lp_element_props_kind(mn->element,&ck)&&ck==LP_CONTENT_NATIVE_VIEW)||lp_element_attr(mn->element,"viewType")!=NULL;
}
static bool hmr_input_is_text_control(const LpMirrorNode *mn){
    if(!mn||mn->kind!=LP_NODE_INPUT)return false;
    const char *t=mn->element?lp_element_attr(mn->element,"type"):NULL;
    if((!t||!*t)&&mn->style)t=lp_node_style_attr(mn->style,"type");
    if(t&&*t){
        const char *non_text[]={"checkbox","radio","range","color","file","hidden","button","submit","reset"};
        for(size_t i=0;i<sizeof(non_text)/sizeof(non_text[0]);i++){
            if(ascii_ieq(t,non_text[i]))return false;
        }
    }
    return true;
}
static bool hmr_input_is_readonly(const LpMirrorNode *mn){
    if(!mn)return false;
    if(mn->element){
        const LpElementValue *content=lp_element_value_at(mn->element,0);
        const LpElementValue *extras=lp_element_value_at(content,5);
        if(extras&&extras->kind==LP_ELEMENT_VECTOR){
            const LpElementValue *ro=lp_element_value_at(extras,7);
            if(ro&&ro->kind==LP_ELEMENT_BOOL&&ro->as.boolean)return true;
        }
        const char *ra=lp_element_attr(mn->element,"readOnly");
        if(!ra)ra=lp_element_attr(mn->element,"readonly");
        if(ra&&!(ascii_ieq(ra,"false")||strcmp(ra,"0")==0))return true;
    }
    if(mn->style){
        const char *ra=lp_node_style_attr(mn->style,"readOnly");
        if(!ra)ra=lp_node_style_attr(mn->style,"readonly");
        if(ra&&!(ascii_ieq(ra,"false")||strcmp(ra,"0")==0))return true;
    }
    return false;
}
static bool hmr_input_is_multiline(const LpMirrorNode *mn){
    if(!mn)return false;
    if(mn->element){
        const LpElementValue *content=lp_element_value_at(mn->element,0);
        uint32_t mode_tag=0;
        if(lp_element_value_tag(lp_element_value_at(content,4),&mode_tag))return mode_tag!=0u;
    }
    return mn->style&&((mn->style->flags&LP_LPST_FLAG_MULTILINE)!=0||mn->style->tag_kind==LP_TAG_KIND_TEXTAREA);
}
static bool hmr_input_is_password(const LpMirrorNode *mn){
    if(!mn||mn->kind!=LP_NODE_INPUT||hmr_input_is_multiline(mn))return false;
    const char *t=mn->element?lp_element_attr(mn->element,"type"):NULL;
    if((!t||!*t)&&mn->style)t=lp_node_style_attr(mn->style,"type");
    if(t&&ascii_ieq(t,"password"))return true;
    if(mn->element){
        const LpElementValue *extras=lp_element_value_at(lp_element_value_at(mn->element,0),5);
        uint32_t it_tag=0;
        if(extras&&extras->kind==LP_ELEMENT_VECTOR&&lp_element_value_tag(lp_element_value_at(extras,0),&it_tag)&&it_tag==1u)return true;
    }
    return false;
}
static const char *hmr_input_type_str(const LpMirrorNode *mn){
    if(hmr_input_is_multiline(mn))return "textarea";
    if(hmr_input_is_password(mn))return "password";
    const char *t=(mn&&mn->element)?lp_element_attr(mn->element,"type"):NULL;
    if((!t||!*t)&&mn&&mn->style)t=lp_node_style_attr(mn->style,"type");
    return (t&&*t)?t:"text";
}
bool lpam_frame_node_hmr_key(const LpNativeFrame *frame,int64_t node_id,char *key_out,size_t key_cap,bool *out_unique){
    if(out_unique)*out_unique=false;
    if(!frame||node_id<0||!key_out||key_cap<2)return false;
    const LpLayoutNode *ln=lp_native_frame_find(frame,node_id);
    const LpViewMirror *mirror=lp_native_frame_mirror(frame);
    if(!ln||!mirror)return false;
    const LpMirrorNode *mn=lp_mirror_get((LpViewMirror *)mirror,ln->mirror_id);
    size_t klen=0;const char *key=hmr_node_key(mn,&klen);
    if(!key||!klen||klen>=key_cap)return false;
    memcpy(key_out,key,klen);key_out[klen]='\0';
    if(out_unique)*out_unique=(hmr_count_key(mirror,key,klen)==1);
    return true;
}
bool lpam_validate_live_native_views(const LpAppleModel *m,char *error,size_t cap){
    if(!on_owner(m))return bad(error,cap,"native-view validation owner refused");
    const LpViewMirror *mirror=lp_web_host_mirror(m->host);
    for(size_t i=0;i<mirror->bucket_cap;i++){
        const LpMirrorNode *mn=mirror->buckets[i];
        if(!hmr_is_native_view_node(mn))continue;
        LpElementContentKind ck=LP_CONTENT_CONTAINER;
        const char *vt=lp_element_attr(mn->element,"viewType");
        if(!lp_element_props_kind(mn->element,&ck)||ck!=LP_CONTENT_NATIVE_VIEW||!vt||!*vt||!lp_element_native_properties(mn->element)){
            return bad(error,cap,"HMR refused: invalid live native-view properties");
        }
        size_t klen=0;const char *key=hmr_node_key(mn,&klen);
        if(!key||!klen||hmr_count_key(mirror,key,klen)!=1){
            return bad(error,cap,"HMR refused: mounted native-view requires a unique key");
        }
    }
    return true;
}
bool lpam_stage_replacement_state(const LpAppleModel *old_m,LpAppleModel *cand_m,char *error,size_t cap){
    if(!on_owner(old_m)||!on_owner(cand_m)||cand_m->building)return bad(error,cap,"replacement staging owner refused");
    if(!lpam_validate_live_native_views(old_m,error,cap))return false;
    const LpViewMirror *old_mirror=lp_web_host_mirror(old_m->host);
    const LpViewMirror *cand_mirror=lp_web_host_mirror(cand_m->host);
    for(size_t i=0;i<old_mirror->bucket_cap;i++){
        const LpMirrorNode *old_mn=old_mirror->buckets[i];
        if(!hmr_is_native_view_node(old_mn))continue;
        const char *old_vt=lp_element_attr(old_mn->element,"viewType");
        size_t klen=0;const char *key=hmr_node_key(old_mn,&klen);
        const LpMirrorNode *cand=hmr_find_unique_by_key(cand_mirror,key,klen);
        if(!cand||!cand->element)return bad(error,cap,"HMR native-view handoff refused: native-view removed or has duplicate target key");
        LpElementContentKind ck=LP_CONTENT_CONTAINER;
        const char *cand_vt=lp_element_attr(cand->element,"viewType");
        if(!lp_element_props_kind(cand->element,&ck)||ck!=LP_CONTENT_NATIVE_VIEW||!cand_vt||strcmp(old_vt,cand_vt)!=0||!lp_element_native_properties(cand->element)){
            return bad(error,cap,"HMR native-view handoff refused: native-view changed viewType or kind");
        }
    }
    for(size_t i=0;i<cand_mirror->bucket_cap;i++){
        const LpMirrorNode *cand=cand_mirror->buckets[i];
        if(!hmr_is_native_view_node(cand))continue;
        LpElementContentKind ck=LP_CONTENT_CONTAINER;
        const char *vt=lp_element_attr(cand->element,"viewType");
        if(!lp_element_props_kind(cand->element,&ck)||ck!=LP_CONTENT_NATIVE_VIEW||!vt||!*vt||!lp_element_native_properties(cand->element)){
            return bad(error,cap,"HMR native-view handoff refused: invalid candidate native-view");
        }
        size_t klen=0;const char *key=hmr_node_key(cand,&klen);
        if(!key||!klen||hmr_count_key(cand_mirror,key,klen)!=1){
            return bad(error,cap,"HMR native-view handoff refused: candidate native-view requires a unique key");
        }
    }
    free(cand_m->native_mounts);cand_m->native_mounts=NULL;cand_m->native_mount_count=0;
    if(old_m->native_mount_count>0&&old_m->native_mounts){
        uint32_t *mapped=(uint32_t *)malloc(old_m->native_mount_count*sizeof(uint32_t));
        if(!mapped)return bad(error,cap,"HMR native-view mount staging allocation failed");
        size_t mcount=0;
        for(size_t i=0;i<old_m->native_mount_count;i++){
            const LpMirrorNode *old_mn=lp_mirror_get((LpViewMirror *)old_mirror,old_m->native_mounts[i]);
            if(!hmr_is_native_view_node(old_mn))continue;
            size_t klen=0;const char *key=hmr_node_key(old_mn,&klen);
            const LpMirrorNode *cand=hmr_find_unique_by_key(cand_mirror,key,klen);
            if(!cand){free(mapped);return bad(error,cap,"HMR native-view handoff refused: mounted native-view missing in candidate");}
            bool dup=false;
            for(size_t j=0;j<mcount;j++){if(mapped[j]==cand->id){dup=true;break;}}
            if(!dup)mapped[mcount++]=cand->id;
        }
        cand_m->native_mounts=mapped;cand_m->native_mount_count=mcount;
    }
    cand_m->interaction.focus_id=hmr_resolve_node(old_mirror,cand_mirror,old_m->interaction.focus_id);
    cand_m->interaction.hover_id=hmr_resolve_node(old_mirror,cand_mirror,old_m->interaction.hover_id);
    free(cand_m->scrolls);cand_m->scrolls=NULL;cand_m->scroll_count=0;
    if(old_m->scroll_count>0&&old_m->scrolls){
        LpScrollState *mapped_scrolls=(LpScrollState *)malloc(old_m->scroll_count*sizeof(*mapped_scrolls));
        if(!mapped_scrolls)return bad(error,cap,"HMR scroll staging allocation failed");
        size_t scount=0;
        for(size_t i=0;i<old_m->scroll_count;i++){
            int64_t nid=hmr_resolve_node(old_mirror,cand_mirror,old_m->scrolls[i].node_id);
            if(nid<0)continue;
            bool dup=false;
            for(size_t j=0;j<scount;j++){
                if(mapped_scrolls[j].node_id==nid){
                    mapped_scrolls[j].scroll_x=old_m->scrolls[i].scroll_x;
                    mapped_scrolls[j].scroll_y=old_m->scrolls[i].scroll_y;
                    dup=true;break;
                }
            }
            if(!dup)mapped_scrolls[scount++]=(LpScrollState){.node_id=nid,.scroll_x=old_m->scrolls[i].scroll_x,.scroll_y=old_m->scrolls[i].scroll_y};
        }
        cand_m->scrolls=mapped_scrolls;cand_m->scroll_count=scount;
    }
    return true;
}
static bool hmr_node_has_mirror_draft(const LpMirrorNode *n,LpElementString *committed_out){
    LpElementContentKind kind=LP_CONTENT_CONTAINER;LpElementString committed={0};
    if(!n||n->kind!=LP_NODE_INPUT||!n->element||!lp_element_props_kind(n->element,&kind)||kind!=LP_CONTENT_INPUT||
       !lp_element_value_string(lp_element_value_at(lp_element_value_at(n->element,0),1),&committed))return true;
    if(committed_out)*committed_out=committed;
    return committed.length!=n->value_len||(committed.length&&memcmp(committed.data,n->value,committed.length)!=0);
}
bool lpam_validate_live_input_drafts(const LpAppleModel *m,char *error,size_t cap){
    if(!on_owner(m))return bad(error,cap,"input draft validation owner refused");
    const LpViewMirror *mirror=lp_web_host_mirror(m->host);
    for(size_t i=0;i<mirror->bucket_cap;i++){
        const LpMirrorNode *mn=mirror->buckets[i];
        if(!mn||mn->kind!=LP_NODE_INPUT)continue;
        LpElementString committed={0};
        if(!hmr_node_has_mirror_draft(mn,&committed))continue;
        if(!mn->enabled||hmr_input_is_readonly(mn)||!hmr_input_is_text_control(mn)||(mn->value_len&&(!mn->value||memchr(mn->value,'\0',mn->value_len)))){
            return bad(error,cap,"HMR refused: unmigrated draft on disabled, readOnly, or non-text input");
        }
        size_t klen=0;const char *key=hmr_node_key(mn,&klen);
        if(!key||!klen||hmr_count_key(mirror,key,klen)!=1){
            return bad(error,cap,"HMR refused: active input draft requires a unique key");
        }
    }
    return true;
}
size_t lpam_collect_mirror_draft_ids(const LpAppleModel *m,uint32_t *out_ids,size_t max_ids){
    if(!on_owner(m))return 0;
    const LpViewMirror *mirror=lp_web_host_mirror(m->host);
    size_t count=0;
    for(size_t i=0;i<mirror->bucket_cap;i++){
        const LpMirrorNode *mn=mirror->buckets[i];
        if(!mn||mn->kind!=LP_NODE_INPUT)continue;
        if(!hmr_node_has_mirror_draft(mn,NULL))continue;
        if(out_ids&&count<max_ids)out_ids[count]=mn->id;
        count++;
    }
    return count;
}
bool lpam_inspect_input_control(const LpAppleModel *m,uint32_t node_id,
                                char *key_out,size_t key_cap,
                                const uint8_t **committed_out,size_t *committed_len,
                                const uint8_t **mirror_out,size_t *mirror_len,
                                bool *multiline_out,bool *password_out,
                                char *type_out,size_t type_cap,
                                char *error,size_t err_cap){
    if(!on_owner(m)||!key_out||key_cap<2||!type_out||type_cap<2)return bad(error,err_cap,"invalid input inspection arguments");
    const LpViewMirror *mirror=lp_web_host_mirror(m->host);
    const LpMirrorNode *mn=lp_mirror_get((LpViewMirror *)mirror,node_id);
    LpElementContentKind kind=LP_CONTENT_CONTAINER;LpElementString committed={0};
    if(!mn||mn->kind!=LP_NODE_INPUT||!mn->element||!lp_element_props_kind(mn->element,&kind)||kind!=LP_CONTENT_INPUT||
       !lp_element_value_string(lp_element_value_at(lp_element_value_at(mn->element,0),1),&committed)){
        return bad(error,err_cap,"HMR refused: invalid input node in live mirror");
    }
    if(!mn->enabled||hmr_input_is_readonly(mn)||!hmr_input_is_text_control(mn)){
        return bad(error,err_cap,"HMR refused: unmigrated draft on disabled, readOnly, or non-text input");
    }
    size_t klen=0;const char *key=hmr_node_key(mn,&klen);
    if(!key||!klen||klen>=key_cap||hmr_count_key(mirror,key,klen)!=1){
        return bad(error,err_cap,"HMR refused: active input draft requires a unique key");
    }
    const char *it=hmr_input_type_str(mn);
    size_t it_len=strlen(it);
    if(it_len>=type_cap)return bad(error,err_cap,"HMR refused: input type exceeds capacity");
    memcpy(key_out,key,klen);key_out[klen]='\0';
    memcpy(type_out,it,it_len+1);
    if(committed_out)*committed_out=committed.data;
    if(committed_len)*committed_len=committed.data?committed.length:0;
    if(mirror_out)*mirror_out=(const uint8_t *)(mn->value?mn->value:"");
    if(mirror_len)*mirror_len=mn->value?mn->value_len:0;
    if(multiline_out)*multiline_out=hmr_input_is_multiline(mn);
    if(password_out)*password_out=hmr_input_is_password(mn);
    return true;
}
bool lpam_prepare_draft_target(const LpAppleModel *cand_m,const char *key,
                               bool expected_multiline,const char *expected_type,
                               uint32_t *target_id_out,char *error,size_t err_cap){
    if(!on_owner(cand_m)||!key||!*key||!expected_type||!target_id_out)return bad(error,err_cap,"invalid candidate draft target arguments");
    const LpViewMirror *cand_mirror=lp_web_host_mirror(cand_m->host);
    const LpMirrorNode *cand=hmr_find_unique_by_key(cand_mirror,key,strlen(key));
    if(!cand)return bad(error,err_cap,"HMR input draft handoff refused: input missing or ambiguous in candidate");
    if(cand->kind!=LP_NODE_INPUT||!cand->enabled||hmr_input_is_readonly(cand)||!hmr_input_is_text_control(cand)||
       hmr_input_is_multiline(cand)!=expected_multiline||!ascii_ieq(hmr_input_type_str(cand),expected_type)){
        return bad(error,err_cap,"HMR input draft handoff refused: input changed kind, type, or editability");
    }
    *target_id_out=cand->id;
    return true;
}
bool lpam_verify_draft_applied(const LpAppleModel *cand_m,const char *key,
                               const uint8_t *expected_bytes,size_t expected_len,
                               bool expected_multiline,const char *expected_type,
                               char *error,size_t err_cap){
    if(!on_owner(cand_m)||!key||!*key||!expected_type||(expected_len&&!expected_bytes))return bad(error,err_cap,"invalid candidate draft verification arguments");
    const LpViewMirror *cand_mirror=lp_web_host_mirror(cand_m->host);
    const LpMirrorNode *after=hmr_find_unique_by_key(cand_mirror,key,strlen(key));
    if(!after||after->kind!=LP_NODE_INPUT||!after->enabled||hmr_input_is_readonly(after)||!hmr_input_is_text_control(after)||
       hmr_input_is_multiline(after)!=expected_multiline||!ascii_ieq(hmr_input_type_str(after),expected_type)||
       after->value_len!=expected_len||(expected_len>0&&(!after->value||memcmp(after->value,expected_bytes,expected_len)!=0))){
        return bad(error,err_cap,"HMR input draft handoff refused: candidate altered or dropped input draft");
    }
    return true;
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
