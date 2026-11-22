// Resource policy: canonical effects admit 1048576 bytes; reserve 1024
// bytes for LPDT/plugin metadata. Scoped base64 reads reserve another 512
// bytes: wire permits 785280 decoded bytes; the 1MiB owner queue divided
// across four handles permits 262144, so advertised reads use their minimum.
// Owner/queue caps
// remain independent; exceeding a budget refuses the whole operation.
/* Linux SDK completion false is final: a live admission/resource failure
 * latches the owning host terminal fault; revoked tokens simply refuse.
 * Finished operation storage can be released on either result. Never retry.
 * See lakeport-desktop/linux/ASYNC-TOKEN-CONTRACT.md. */
#include "transport_curl.h"
#include "transport_json.h"
#include "lakeport_plugin.h"
#include "lp_native_pure.h"
#include <stdlib.h>
#include <string.h>

/* Demand is signalled to curl's owning worker. No cross-thread curl pause/close,
 * unbounded push queue or helper thread per read. Four physical shared leases. */
typedef struct {int code;const char *message;guint64 order;} PullFailure;
typedef struct Owner Owner;
typedef struct Pull Pull;
struct Owner {
    gint refs,closed;
    uint64_t subscription;
    char *epoch;
    GHashTable *resources,*failures;
    guint64 failure_order;
};
static void owner_release(Owner *owner);
static char *scoped_opened(Pull *op,const char *url);
static char *scoped_chunk(Pull *op,guint64 offset,gboolean eof,const char *body);
static gboolean scoped_invoke(uint64_t request,const char *method,const char *payload);
static void owner_remember(Owner*,const char*,int,const char*);

struct Pull {
    gint refs;
    GMutex gate;
    GCond demand;
    char *id,*public_id;
    Owner *owner;
    TransportCurlRequest request;
    CurlAPI *api;
    CURL *easy;
    uint64_t open_req,read_req;
    gsize max_read,buffer_offset;
    GByteArray *buffer;
    gsize max_buffer;
    guint64 body_callbacks;
    GString *headers;
    guint64 received,delivered;
    long status;
    gboolean location,opened,closed,opening,pending;
    int failure;
    const char *message;
};
static GMutex registry_gate;
static GHashTable *streams,*failures,*owners,*subscriptions;
static guint64 failure_order;
static gsize initialized;
static void initialize(void){
    if(g_once_init_enter(&initialized)){
        streams=g_hash_table_new(g_str_hash,g_str_equal);failures=g_hash_table_new_full(g_str_hash,g_str_equal,g_free,g_free);
        owners=g_hash_table_new(g_str_hash,g_str_equal);subscriptions=g_hash_table_new(g_int64_hash,g_int64_equal);
        g_once_init_leave(&initialized,1);
    }
}
static void release(Pull *op){
    if(!g_atomic_int_dec_and_test(&op->refs))return;
    lakeport_transport_curl_request_free(&op->request);if(op->owner)owner_release(op->owner);g_free(op->public_id);g_free(op->id);g_byte_array_unref(op->buffer);g_string_free(op->headers,TRUE);
    g_cond_clear(&op->demand);g_mutex_clear(&op->gate);g_free(op);
}
static Pull *find(const char *id){
    g_mutex_lock(&registry_gate);Pull *op=g_hash_table_lookup(streams,id);if(op)g_atomic_int_inc(&op->refs);g_mutex_unlock(&registry_gate);return op;
}
static void remember(const char *id,int code,const char *message){
    PullFailure *failure=g_new(PullFailure,1);*failure=(PullFailure){code,message,++failure_order};g_hash_table_replace(failures,g_strdup(id),failure);
    if(g_hash_table_size(failures)>16){
        GHashTableIter iterator;gpointer key,value,oldest=NULL;guint64 order=G_MAXUINT64;g_hash_table_iter_init(&iterator,failures);
        while(g_hash_table_iter_next(&iterator,&key,&value)){PullFailure *f=value;if(f->order<order){oldest=key;order=f->order;}}
        if(oldest)g_hash_table_remove(failures,oldest);
    }
}
static void retire(Pull *op,int code,const char *message,gboolean retain){
    uint64_t opening=0,reading=0;gboolean had_open=FALSE,had_read=FALSE;
    g_mutex_lock(&op->gate);
    if(op->closed){g_mutex_unlock(&op->gate);return;}
    op->closed=TRUE;op->failure=code;op->message=message;opening=op->open_req;reading=op->read_req;had_open=op->opening;had_read=op->pending;op->opening=op->pending=FALSE;
    g_byte_array_set_size(op->buffer,0);g_cond_broadcast(&op->demand);g_mutex_unlock(&op->gate);
    g_mutex_lock(&registry_gate);if(op->owner){
        if(g_hash_table_lookup(op->owner->resources,op->public_id)==op)g_hash_table_remove(op->owner->resources,op->public_id);
        if(retain&&code&&!had_open&&!g_atomic_int_get(&op->owner->closed))owner_remember(op->owner,op->public_id,code,message);
    }else{if(g_hash_table_lookup(streams,op->id)==op)g_hash_table_remove(streams,op->id);if(retain&&code)remember(op->id,code,message);}g_mutex_unlock(&registry_gate);
    if(had_open)lakeport_plugin_reject(opening, (LakeportPluginErrorCode)code, message, strlen(message));
    if(had_read)lakeport_plugin_reject(reading, (LakeportPluginErrorCode)code, message, strlen(message));
}
static gboolean live(Pull *op){
    g_mutex_lock(&op->gate);gboolean closed=op->closed;g_mutex_unlock(&op->gate);
    if(closed)return FALSE;
    if(op->owner&&g_atomic_int_get(&op->owner->closed)){retire(op,5,"OWNER_REVOKED_UNKNOWN_OUTCOME",FALSE);return FALSE;}
    if(g_get_monotonic_time()>=op->request.deadline){retire(op,6,"TIMEOUT_UNKNOWN_OUTCOME",TRUE);return FALSE;}
    return TRUE;
}
static gboolean await_demand(Pull *op,gboolean drained){
    g_mutex_lock(&op->gate);
    while(!op->closed&&((drained&&op->buffer_offset<op->buffer->len)||!op->pending)){
        if(!g_cond_wait_until(&op->demand,&op->gate,op->request.deadline))break;
    }
    g_mutex_unlock(&op->gate);return live(op);
}
static char *chunk_locked(Pull *op){
    gsize count=MIN(op->max_read,op->buffer->len-op->buffer_offset);
    char *body=g_base64_encode(op->buffer->data+op->buffer_offset,count),*tail=lp_wire_pack_pair("0",body),*at=g_strdup_printf("%" G_GUINT64_FORMAT,op->delivered),*wire=lp_wire_pack_pair(at,tail);
    if(op->owner){free(wire);wire=scoped_chunk(op,op->delivered,FALSE,body);}
    if(wire){op->buffer_offset+=count;op->delivered+=count;}g_free(body);free(tail);g_free(at);return wire;
}
static int progress(void *context,curl_off_t ti,curl_off_t i,curl_off_t to,curl_off_t o){(void)ti;(void)i;(void)to;(void)o;return live(context)?0:1;}
static gboolean key_valid(const char *key){
    if(!*key)return FALSE;
    for(;*key;key++)if(!g_ascii_isalnum(*key)&&!strchr("!#$%&'*+.^_`|~-",*key))return FALSE;
    return TRUE;
}
static size_t header_received(char *data,size_t size,size_t count,void *context){
    Pull *op=context;if(size&&count>G_MAXSIZE/size)return 0;gsize n=size*count;
    if(n>1047552){retire(op,6,"RESPONSE_HEADERS_LIMIT",TRUE);return 0;}
    if(!live(op))return 0;
    if(op->opened)return n; /* v1 exposes initial headers, not a trailer API. */
    char *line=g_strndup(data,n);g_strchomp(line);
    if(g_str_has_prefix(line,"HTTP/")){
        char *space=strchr(line,' ');op->status=space?strtol(space+1,NULL,10):0;op->location=FALSE;op->received=0;g_string_truncate(op->headers,0);g_free(line);return n;
    }
    if(!*line){
        g_free(line);
        if(op->status>=100&&op->status<200)return n;
        if(op->location&&op->status>=300&&op->status<=399){
            if(!op->request.follow){retire(op,6,"REDIRECT_DISALLOWED_UNKNOWN_OUTCOME",TRUE);return 0;}
            if(strcmp(op->request.method,"GET")&&strcmp(op->request.method,"HEAD")){retire(op,4,"mutation redirect unavailable",TRUE);return 0;}
            return n;
        }
        if(op->status<100||op->status>599){retire(op,6,"INVALID_HTTP_STATUS",TRUE);return 0;}
        char *url=NULL;op->api->getinfo(op->easy,CURLINFO_EFFECTIVE_URL,&url);
        char *tail=lp_wire_pack_pair(url?url:"",op->headers->str),*status=g_strdup_printf("%ld",op->status),*middle=lp_wire_pack_pair(status,tail),*wire=lp_wire_pack_pair(op->id,middle);
        free(tail);g_free(status);free(middle);
        if(op->owner){free(wire);wire=scoped_opened(op,url?url:"");}
        if(!wire||strlen(wire)>1047552||!g_utf8_validate(wire,-1,NULL)){free(wire);retire(op,6,"RESPONSE_HEADERS_LIMIT",TRUE);return 0;}
        g_mutex_lock(&op->gate);
        if(g_get_monotonic_time()>=op->request.deadline){g_mutex_unlock(&op->gate);free(wire);retire(op,6,"TIMEOUT_UNKNOWN_OUTCOME",TRUE);return 0;}
        if(op->owner&&g_atomic_int_get(&op->owner->closed)){g_mutex_unlock(&op->gate);free(wire);retire(op,5,"OWNER_REVOKED_UNKNOWN_OUTCOME",FALSE);return 0;}
        gboolean emit=!op->closed&&op->opening;uint64_t req=op->open_req;
        if(emit){op->opening=FALSE;op->opened=TRUE;}g_mutex_unlock(&op->gate);
        if(emit && !lakeport_plugin_resolve(req, wire, strlen(wire))){free(wire);retire(op,6,"HOST_COMPLETION_UNKNOWN_OUTCOME",FALSE);return 0;}
        free(wire);
        return emit&&await_demand(op,FALSE)?n:0;
    }
    char *colon=strchr(line,':');
    if(!colon){g_free(line);retire(op,6,"INVALID_HTTP_HEADER",TRUE);return 0;}
    *colon=0;char *value=colon+1;while(*value==' '||*value=='\t')value++;
    if(!key_valid(line)||!g_utf8_validate(value,-1,NULL)||strchr(value,'\r')||strchr(value,'\n')){g_free(line);retire(op,6,"INVALID_HTTP_HEADER",TRUE);return 0;}
    if(!g_ascii_strcasecmp(line,"location"))op->location=TRUE;
    if(g_ascii_strcasecmp(line,"set-cookie")){
        char *tail=lp_wire_pack_pair(value,""),*wire=lp_wire_pack_pair(line,tail);free(tail);
        if(!wire||strlen(wire)>1047552-op->headers->len){free(wire);g_free(line);retire(op,6,"RESPONSE_HEADERS_LIMIT",TRUE);return 0;}
        g_string_append(op->headers,wire);free(wire);
    }
    g_free(line);return n;
}
static size_t body_received(char *data,size_t size,size_t count,void *context){
    Pull *op=context;if(size&&count>G_MAXSIZE/size)return 0;gsize n=size*count;
    g_mutex_lock(&op->gate);op->body_callbacks++;g_mutex_unlock(&op->gate);
    if(!live(op))return 0;
    if(n>131072){retire(op,6,"STREAM_BUFFER_LIMIT",TRUE);return 0;}
    if(n>op->request.limit-op->received){retire(op,6,"RESPONSE_LIMIT",TRUE);return 0;}
    op->received+=n;
    if(!op->opened)return n; /* discarded intermediate redirect body */
    if(!n)return 0;
    if(!await_demand(op,TRUE))return 0;
    g_mutex_lock(&op->gate);
    if(op->closed||(op->owner&&g_atomic_int_get(&op->owner->closed))){g_mutex_unlock(&op->gate);retire(op,5,"OWNER_REVOKED_UNKNOWN_OUTCOME",FALSE);return 0;}
    if(g_get_monotonic_time()>=op->request.deadline){g_mutex_unlock(&op->gate);retire(op,6,"TIMEOUT_UNKNOWN_OUTCOME",TRUE);return 0;}
    g_byte_array_set_size(op->buffer,0);g_byte_array_append(op->buffer,(guint8*)data,(guint)n);op->buffer_offset=0;
    op->max_buffer=MAX(op->max_buffer,n);
    uint64_t request=op->read_req;char *wire=chunk_locked(op);if(wire)op->pending=FALSE;g_mutex_unlock(&op->gate);
    if(!wire){retire(op,6,"BINARY_ENCODING_FAILURE",TRUE);return 0;}
    gboolean admitted=lakeport_plugin_resolve(request, wire, strlen(wire));free(wire);
    if(!admitted){retire(op,6,"HOST_COMPLETION_UNKNOWN_OUTCOME",FALSE);return 0;}
    return await_demand(op,TRUE)?n:0;
}
static gpointer run(gpointer context){
    Pull *op=context;CurlAPI *api=op->api;op->easy=api->easy_init();CURLcode result=CURLE_FAILED_INIT;
    gint64 remaining=(op->request.deadline-g_get_monotonic_time())/1000;
    if(op->easy&&remaining>0&&live(op)){
#define SET(option,value) do { if(api->setopt(op->easy,option,value)!=CURLE_OK){retire(op,4,"system curl option unavailable",TRUE);goto cleanup;} } while(0)
        SET(CURLOPT_URL,op->request.url);SET(CURLOPT_PROTOCOLS_STR,"http,https");SET(CURLOPT_REDIR_PROTOCOLS_STR,!g_ascii_strncasecmp(op->request.url,"https:",6)?"https":"http,https");
        SET(CURLOPT_FOLLOWLOCATION,op->request.follow?1L:0L);SET(CURLOPT_MAXREDIRS,10L);
        SET(CURLOPT_SSL_VERIFYPEER,1L);SET(CURLOPT_SSL_VERIFYHOST,2L);SET(CURLOPT_NETRC,(long)CURL_NETRC_IGNORED);SET(CURLOPT_DISALLOW_USERNAME_IN_URL,1L);
        SET(CURLOPT_PROXY,"");SET(CURLOPT_UNRESTRICTED_AUTH,0L);SET(CURLOPT_NOSIGNAL,1L);SET(CURLOPT_TIMEOUT_MS,(long)remaining);SET(CURLOPT_CONNECTTIMEOUT_MS,(long)remaining);
        SET(CURLOPT_HTTPHEADER,op->request.headers);SET(CURLOPT_ACCEPT_ENCODING,"");
        SET(CURLOPT_HEADERFUNCTION,header_received);SET(CURLOPT_HEADERDATA,op);SET(CURLOPT_WRITEFUNCTION,body_received);SET(CURLOPT_WRITEDATA,op);
        SET(CURLOPT_XFERINFOFUNCTION,progress);SET(CURLOPT_XFERINFODATA,op);SET(CURLOPT_NOPROGRESS,0L);
        if(!strcmp(op->request.method,"HEAD"))SET(CURLOPT_NOBODY,1L);
        if(strcmp(op->request.method,"GET")&&strcmp(op->request.method,"HEAD")){SET(CURLOPT_POSTFIELDS,op->request.body);SET(CURLOPT_POSTFIELDSIZE_LARGE,(curl_off_t)op->request.body_length);}
        SET(CURLOPT_CUSTOMREQUEST,op->request.method);result=api->perform(op->easy);
    }else if(remaining<=0)retire(op,6,"TIMEOUT_UNKNOWN_OUTCOME",TRUE);
cleanup:
    if(result==CURLE_OK&&live(op)){
        g_mutex_lock(&op->gate);
        if(op->closed||(op->owner&&g_atomic_int_get(&op->owner->closed))){g_mutex_unlock(&op->gate);retire(op,5,"OWNER_REVOKED_UNKNOWN_OUTCOME",FALSE);goto done;}
        gboolean pending=op->pending,opened=op->opened;uint64_t request=op->read_req;op->pending=FALSE;guint64 offset=op->delivered;g_mutex_unlock(&op->gate);
        if(opened){
            retire(op,0,"",FALSE);
            if(pending){char *at=g_strdup_printf("%" G_GUINT64_FORMAT,offset),*wire=op->owner?scoped_chunk(op,offset,TRUE,""):lp_wire_pack_pair(at,"1|");g_free(at);if(wire){lakeport_plugin_resolve(request, wire, strlen(wire));free(wire);}else lakeport_plugin_reject(request, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, "BINARY_ENCODING_FAILURE", strlen("BINARY_ENCODING_FAILURE"));}
        }else retire(op,6,"INVALID_HTTP_RESPONSE",TRUE);
    }else retire(op,6,result==CURLE_OPERATION_TIMEDOUT?"TIMEOUT_UNKNOWN_OUTCOME":"NETWORK_OR_TLS_FAILURE_UNKNOWN_OUTCOME",TRUE);
done:
    if(op->easy)api->cleanup(op->easy);
    lakeport_transport_curl_slot_release();release(op);return NULL;
#undef SET
}
/* Subscription registry is the authority. Private scoped core handles never
 * enter the v1 lookup table. Every live operation retains its owner lease. */
static void owner_release(Owner *owner){
    if(!g_atomic_int_dec_and_test(&owner->refs))return;
    g_hash_table_destroy(owner->resources);g_hash_table_destroy(owner->failures);g_free(owner->epoch);g_free(owner);
}
static Owner *owner_find(const char *epoch){
    g_mutex_lock(&registry_gate);Owner *owner=g_hash_table_lookup(owners,epoch);
    if(owner&&!g_atomic_int_get(&owner->closed))g_atomic_int_inc(&owner->refs);else owner=NULL;
    g_mutex_unlock(&registry_gate);return owner;
}
static void owner_remember(Owner *owner,const char *id,int code,const char *message){
    PullFailure *failure=g_new(PullFailure,1);*failure=(PullFailure){code,message,++owner->failure_order};g_hash_table_replace(owner->failures,g_strdup(id),failure);
    if(g_hash_table_size(owner->failures)>16){
        GHashTableIter iterator;gpointer key,value,oldest=NULL;guint64 order=G_MAXUINT64;g_hash_table_iter_init(&iterator,owner->failures);
        while(g_hash_table_iter_next(&iterator,&key,&value)){PullFailure *known=value;if(known->order<order){oldest=key;order=known->order;}}
        if(oldest)g_hash_table_remove(owner->failures,oldest);
    }
}
static void owner_close(Owner *owner){
    GPtrArray *retired=g_ptr_array_new();g_mutex_lock(&registry_gate);
    if(g_atomic_int_get(&owner->closed)){g_mutex_unlock(&registry_gate);g_ptr_array_unref(retired);return;}
    g_atomic_int_set(&owner->closed,1);g_hash_table_remove(owners,owner->epoch);g_hash_table_remove(subscriptions,&owner->subscription);
    GHashTableIter iterator;gpointer value;g_hash_table_iter_init(&iterator,owner->resources);
    while(g_hash_table_iter_next(&iterator,NULL,&value)){Pull *op=value;g_atomic_int_inc(&op->refs);g_ptr_array_add(retired,op);}
    g_hash_table_remove_all(owner->resources);g_hash_table_remove_all(owner->failures);g_mutex_unlock(&registry_gate);
    for(guint i=0;i<retired->len;i++){Pull *op=g_ptr_array_index(retired,i);retire(op,5,"OWNER_REVOKED_UNKNOWN_OUTCOME",FALSE);release(op);}
    g_ptr_array_unref(retired);owner_release(owner); /* registry lease */
}
void lakeport_transport_linux_unsubscribe(uint64_t id,void *context){
    (void)context;initialize();
    if(lakeport_transport_linux_v2_unsubscribe(id))return;
    g_mutex_lock(&registry_gate);Owner *owner=g_hash_table_lookup(subscriptions,&id);if(owner)g_atomic_int_inc(&owner->refs);g_mutex_unlock(&registry_gate);
    if(owner){owner_close(owner);owner_release(owner);}
}
void lakeport_transport_linux_subscribe(uint64_t id,const char *event,const char *payload,size_t payload_len,void *context){
    if((payload_len&&!payload)||strlen(payload?payload:"")!=payload_len){lakeport_plugin_reject(id,LAKEPORT_PLUGIN_ERR_INVALID_ARGS,"NUL_IN_JSON_PAYLOAD",19);return;}
    (void)context;initialize();
    if(event&&lakeport_transport_linux_v2_subscribe(id,event,payload))return;
    if(!event||strcmp(event,"owner.stream.v2")){lakeport_plugin_reject(id, LAKEPORT_PLUGIN_ERR_NOT_IMPLEMENTED, "unknown transport event", strlen("unknown transport event"));return;}
    if(payload&&*payload){lakeport_plugin_reject(id, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "OWNER_SESSION_EXPECTS_EMPTY_CONFIG", strlen("OWNER_SESSION_EXPECTS_EMPTY_CONFIG"));return;}
    if(!lakeport_transport_curl_api()->available||!transport_json_api()->available){lakeport_plugin_reject(id, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, "SCOPED_STREAM_UNAVAILABLE", strlen("SCOPED_STREAM_UNAVAILABLE"));return;}
    Owner *owner=g_new0(Owner,1);owner->refs=2;owner->subscription=id;owner->epoch=g_uuid_string_random();owner->resources=g_hash_table_new(g_str_hash,g_str_equal);owner->failures=g_hash_table_new_full(g_str_hash,g_str_equal,g_free,g_free);
    g_mutex_lock(&registry_gate);gboolean full=g_hash_table_size(owners)>=4,duplicate=g_hash_table_contains(subscriptions,&id),collision=g_hash_table_contains(owners,owner->epoch);
    if(!full&&!duplicate&&!collision){g_hash_table_insert(owners,owner->epoch,owner);g_hash_table_insert(subscriptions,&owner->subscription,owner);}g_mutex_unlock(&registry_gate);
    if(full||duplicate||collision){owner_release(owner);owner_release(owner);lakeport_plugin_reject(id, duplicate?LAKEPORT_PLUGIN_ERR_INVALID_ARGS:LAKEPORT_PLUGIN_ERR_UNAVAILABLE, duplicate?"DUPLICATE_OWNER_SUBSCRIPTION":"OWNER_SESSION_LIMIT", strlen(duplicate?"DUPLICATE_OWNER_SUBSCRIPTION":"OWNER_SESSION_LIMIT"));return;}
    TransportJSON *api=transport_json_api();struct json_object *event_object=api->object();transport_json_add_text(event_object,"schema","lakeport.http.owner/2");transport_json_add_text(event_object,"ownerEpoch",owner->epoch);
    api->add(event_object,"maxHandles",api->integer(4));api->add(event_object,"maxReadBytes",api->integer(262144));api->add(event_object,"maxBufferedBytes",api->integer(1048576));char *wire=transport_json_output(event_object);
    if(!wire||!lakeport_plugin_emit_event(id, wire, strlen(wire)))owner_close(owner);
    g_free(wire);owner_release(owner);
}
static char *scoped_opened(Pull *op,const char *url){
    TransportJSON *api=transport_json_api();struct json_object *out=api->object(),*descriptor=api->object(),*headers=api->array();
    char *rest=g_strdup(op->headers->str);const char *mime="application/octet-stream";char *content_type=NULL;
    while(*rest){
        char *key=NULL,*tail=NULL,*value=NULL,*next=NULL;
        if(!lp_wire_unpack_pair(rest,&key,&tail)||!lp_wire_unpack_pair(tail,&value,&next)){free(key);free(tail);free(value);free(next);g_free(rest);api->put(out);api->put(descriptor);api->put(headers);g_free(content_type);return NULL;}
        struct json_object *pair=api->array();api->append(pair,transport_json_text(key));api->append(pair,transport_json_text(value));api->append(headers,pair);
        if(!g_ascii_strcasecmp(key,"content-type")&&*value&&strlen(value)<=255&&!strchr(value,'\r')&&!strchr(value,'\n')){g_free(content_type);content_type=g_strdup(value);mime=content_type;}
        free(key);free(tail);free(value);g_free(rest);rest=next;
    }
    g_free(rest);transport_json_add_text(descriptor,"schema","lakeport.resource/1");transport_json_add_text(descriptor,"ownerEpoch",op->owner->epoch);transport_json_add_text(descriptor,"id",op->public_id);transport_json_add_text(descriptor,"kind","stream");transport_json_add_text(descriptor,"mime",mime);g_free(content_type);api->add(descriptor,"byteLength",NULL);
    transport_json_add_text(out,"schema","lakeport.http.opened/2");api->add(out,"resource",descriptor);api->add(out,"status",api->integer(op->status));transport_json_add_text(out,"url",url);api->add(out,"headers",headers);return transport_json_output(out);
}
static char *scoped_chunk(Pull *op,guint64 offset,gboolean eof,const char *body){
    TransportJSON *api=transport_json_api();struct json_object *out=api->object();transport_json_add_text(out,"schema","lakeport.resource.chunk/1");transport_json_add_text(out,"ownerEpoch",op->owner->epoch);transport_json_add_text(out,"id",op->public_id);api->add(out,"offset",api->integer((int64_t)offset));transport_json_add_text(out,"dataBase64",body);api->add(out,"eof",api->boolean(eof));return transport_json_output(out);
}
static gboolean scoped_invoke(uint64_t request,const char *method,const char *payload){
    if(!strcmp(method,"capabilities.scoped.stream.v2")){lakeport_plugin_resolve(request, lakeport_transport_curl_api()->available&&transport_json_api()->available?"http-pull-owned.v2":"", strlen(lakeport_transport_curl_api()->available&&transport_json_api()->available?"http-pull-owned.v2":""));return TRUE;}
    gboolean opening=!strcmp(method,"open.scoped.stream.v2"),reading=!strcmp(method,"read.scoped.stream.v2"),releasing=!strcmp(method,"release.scoped.stream.v2");
    if(!opening&&!reading&&!releasing)return FALSE;
    if(!lakeport_transport_curl_api()->available||!transport_json_api()->available){lakeport_plugin_reject(request, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, "SCOPED_STREAM_UNAVAILABLE", strlen("SCOPED_STREAM_UNAVAILABLE"));return TRUE;}
    const char *const open_keys[]={"ownerEpoch","request"},*const read_keys[]={"ownerEpoch","id","offset","maxBytes"},*const release_keys[]={"ownerEpoch","id"};
    struct json_object *input=opening?transport_json_parse(payload,"lakeport.http.open/2",open_keys,2):reading?transport_json_parse(payload,"lakeport.resource.read/1",read_keys,4):transport_json_parse(payload,"lakeport.resource.release/1",release_keys,2);
    const char *epoch=input?transport_json_string(input,"ownerEpoch"):NULL,*raw=opening&&input?transport_json_string(input,"request"):NULL,*key=!opening&&input?transport_json_string(input,"id"):NULL;
    guint64 offset=0,count=0;gboolean valid=epoch&&(opening?raw!=NULL:key!=NULL)&&(!reading||(transport_json_integer(input,"offset",&offset)&&transport_json_integer(input,"maxBytes",&count)&&count>=1&&count<=262144));
    if(!valid){if(input)transport_json_api()->put(input);lakeport_plugin_reject(request, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "INVALID_SCOPED_JSON_OR_SHAPE", strlen("INVALID_SCOPED_JSON_OR_SHAPE"));return TRUE;}
    Owner *owner=owner_find(epoch);
    if(!owner){transport_json_api()->put(input);lakeport_plugin_reject(request, LAKEPORT_PLUGIN_ERR_CANCELLED, "UNKNOWN_OR_REVOKED_OWNER", strlen("UNKNOWN_OR_REVOKED_OWNER"));return TRUE;}
    if(opening){
        TransportCurlRequest spec={0};int error=0;const char *message=NULL;
        if(!lakeport_transport_curl_request(raw,&spec,&error,&message)){transport_json_api()->put(input);owner_release(owner);lakeport_plugin_reject(request, (LakeportPluginErrorCode)error, message, strlen(message));return TRUE;}
        Pull *op=g_new0(Pull,1);op->refs=1;op->owner=owner;op->id=g_uuid_string_random();op->public_id=g_uuid_string_random();op->request=spec;op->api=lakeport_transport_curl_api();op->open_req=request;op->opening=TRUE;op->buffer=g_byte_array_new();op->headers=g_string_new(NULL);transport_json_api()->put(input);
        g_mutex_lock(&registry_gate);
        if(g_atomic_int_get(&owner->closed)){error=5;message="OWNER_REVOKED_UNKNOWN_OUTCOME";}
        else if(g_hash_table_size(owner->resources)>=4||g_hash_table_contains(owner->resources,op->public_id)||!lakeport_transport_curl_slot_acquire()){error=4;message="OWNER_RESOURCE_OR_PHYSICAL_LIMIT";}
        else g_hash_table_insert(owner->resources,op->public_id,op);
        g_mutex_unlock(&registry_gate);
        if(error){release(op);lakeport_plugin_reject(request, (LakeportPluginErrorCode)error, message, strlen(message));return TRUE;}
        GError *thread_error=NULL;GThread *thread=g_thread_try_new("lakeport-owned-pull",run,op,&thread_error);
        if(thread)g_thread_unref(thread);else{retire(op,4,"STREAM_WORKER_UNAVAILABLE",FALSE);lakeport_transport_curl_slot_release();release(op);g_clear_error(&thread_error);}return TRUE;
    }
    g_mutex_lock(&registry_gate);Pull *op=g_hash_table_lookup(owner->resources,key);if(op)g_atomic_int_inc(&op->refs);g_mutex_unlock(&registry_gate);
    if(releasing){
        gboolean had=op!=NULL;if(op){retire(op,5,"RESOURCE_RELEASED_UNKNOWN_OUTCOME",FALSE);release(op);}
        g_mutex_lock(&registry_gate);g_hash_table_remove(owner->failures,key);g_mutex_unlock(&registry_gate);transport_json_api()->put(input);owner_release(owner);lakeport_plugin_resolve(request, had?"1":"0", strlen(had?"1":"0"));return TRUE;
    }
    if(!op){
        PullFailure failure={4,"UNKNOWN_OR_RELEASED_RESOURCE",0};g_mutex_lock(&registry_gate);PullFailure *known=g_hash_table_lookup(owner->failures,key);
        if(g_atomic_int_get(&owner->closed))failure=(PullFailure){5,"UNKNOWN_OR_REVOKED_OWNER",0};else if(known){failure=*known;g_hash_table_remove(owner->failures,key);}g_mutex_unlock(&registry_gate);
        transport_json_api()->put(input);owner_release(owner);lakeport_plugin_reject(request, (LakeportPluginErrorCode)failure.code, failure.message, strlen(failure.message));return TRUE;
    }
    transport_json_api()->put(input);int error=0;const char *message=NULL;gboolean timeout=FALSE;char *wire=NULL;
    g_mutex_lock(&op->gate);
    if(op->closed||g_atomic_int_get(&owner->closed)){error=5;message="OWNER_REVOKED_OR_RESOURCE_RELEASED";}
    else if(op->opening||op->pending||offset!=op->delivered){error=3;message="INVALID_OFFSET_OR_PENDING_READ";}
    else if(g_get_monotonic_time()>=op->request.deadline){error=6;message="TIMEOUT_UNKNOWN_OUTCOME";timeout=TRUE;}
    else{op->read_req=request;op->max_read=(gsize)count;op->pending=TRUE;if(op->buffer_offset<op->buffer->len){wire=chunk_locked(op);if(wire)op->pending=FALSE;}g_cond_broadcast(&op->demand);}
    g_mutex_unlock(&op->gate);
    if(timeout)retire(op,6,message,TRUE);
    if(error)lakeport_plugin_reject(request, (LakeportPluginErrorCode)error, message, strlen(message));
    if(wire){gboolean admitted=lakeport_plugin_resolve(request, wire, strlen(wire));g_free(wire);if(!admitted)retire(op,6,"HOST_COMPLETION_UNKNOWN_OUTCOME",FALSE);}
    release(op);owner_release(owner);return TRUE;
}

gboolean lakeport_transport_linux_pull_invoke(uint64_t request,const char *method,const char *payload){
    initialize();CurlAPI *api=lakeport_transport_curl_api();if(!payload)payload="";
    if(scoped_invoke(request,method,payload))return TRUE;
    if(!strcmp(method,"capabilities.stream.v1")){lakeport_plugin_resolve(request, api->available?"http-pull.v1":"", strlen(api->available?"http-pull.v1":""));return TRUE;}
    if(!strcmp(method,"open.stream.v1")){
        if(!api->available){lakeport_plugin_reject(request, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, "system pull HTTP unavailable", strlen("system pull HTTP unavailable"));return TRUE;}
        TransportCurlRequest spec={0};int code=0;const char *message=NULL;
        if(!lakeport_transport_curl_request(payload,&spec,&code,&message)){lakeport_plugin_reject(request, (LakeportPluginErrorCode)code, message, strlen(message));return TRUE;}
        if(!lakeport_transport_curl_slot_acquire()){lakeport_transport_curl_request_free(&spec);lakeport_plugin_reject(request, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, "STREAM_HANDLE_LIMIT", strlen("STREAM_HANDLE_LIMIT"));return TRUE;}
        Pull *op=g_new0(Pull,1);op->refs=1;op->id=g_uuid_string_random();op->request=spec;op->api=api;op->open_req=request;op->opening=TRUE;op->buffer=g_byte_array_new();op->headers=g_string_new(NULL);
        g_mutex_lock(&registry_gate);g_hash_table_insert(streams,op->id,op);g_mutex_unlock(&registry_gate);
        GError *error=NULL;GThread *thread=g_thread_try_new("lakeport-pull",run,op,&error);
        if(thread)g_thread_unref(thread);
        else{retire(op,4,"STREAM_WORKER_UNAVAILABLE",FALSE);lakeport_transport_curl_slot_release();release(op);g_clear_error(&error);}
        return TRUE;
    }
    if(!strcmp(method,"read.stream.v1")){
        char *id=NULL,*amount=NULL;
        if(strlen(payload)>256||!lp_wire_unpack_pair(payload,&id,&amount)){free(id);free(amount);lakeport_plugin_reject(request, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "invalid read wire", strlen("invalid read wire"));return TRUE;}
        guint64 count=0;gboolean valid=*amount>='1'&&*amount<='9';
        for(const char *p=amount;valid&&*p;p++){if(*p<'0'||*p>'9'||count>262144/10)valid=FALSE;else count=count*10+(guint)(*p-'0');}
        if(!valid||count<1||count>262144){free(id);free(amount);lakeport_plugin_reject(request, LAKEPORT_PLUGIN_ERR_INVALID_ARGS, "read maxBytes must be1...262144", strlen("read maxBytes must be1...262144"));return TRUE;}
        Pull *op=find(id);free(amount);
        if(!op){
            PullFailure failure={4,"UNKNOWN_OR_RETIRED_STREAM",0};g_mutex_lock(&registry_gate);PullFailure *known=g_hash_table_lookup(failures,id);if(known){failure=*known;g_hash_table_remove(failures,id);}g_mutex_unlock(&registry_gate);
            free(id);lakeport_plugin_reject(request, (LakeportPluginErrorCode)failure.code, failure.message, strlen(failure.message));return TRUE;
        }
        free(id);
        if(!live(op)){
            g_mutex_lock(&op->gate);int failure=op->failure?op->failure:4;const char *message=op->message&&*op->message?op->message:"UNKNOWN_OR_RETIRED_STREAM";g_mutex_unlock(&op->gate);
            release(op);lakeport_plugin_reject(request, (LakeportPluginErrorCode)failure, message, strlen(message));return TRUE;
        }
        g_mutex_lock(&op->gate);
        if(g_get_monotonic_time()>=op->request.deadline){g_mutex_unlock(&op->gate);retire(op,6,"TIMEOUT_UNKNOWN_OUTCOME",TRUE);release(op);lakeport_plugin_reject(request, LAKEPORT_PLUGIN_ERR_RUNTIME_ERROR, "TIMEOUT_UNKNOWN_OUTCOME", strlen("TIMEOUT_UNKNOWN_OUTCOME"));return TRUE;}
        if(op->closed||!op->opened||op->pending){gboolean pending=op->pending;g_mutex_unlock(&op->gate);release(op);lakeport_plugin_reject(request, pending?LAKEPORT_PLUGIN_ERR_INVALID_ARGS:LAKEPORT_PLUGIN_ERR_UNAVAILABLE, pending?"ONE_PENDING_READ_PER_STREAM":"STREAM_NOT_OPEN", strlen(pending?"ONE_PENDING_READ_PER_STREAM":"STREAM_NOT_OPEN"));return TRUE;}
        op->read_req=request;op->max_read=(gsize)count;op->pending=TRUE;
        char *wire=NULL;if(op->buffer_offset<op->buffer->len){wire=chunk_locked(op);op->pending=FALSE;}
        g_cond_broadcast(&op->demand);g_mutex_unlock(&op->gate);
        if(wire){gboolean admitted=lakeport_plugin_resolve(request, wire, strlen(wire));free(wire);if(!admitted)retire(op,6,"HOST_COMPLETION_UNKNOWN_OUTCOME",FALSE);}release(op);return TRUE;
    }
    if(!strcmp(method,"close.stream.v1")){
        Pull *op=find(payload);if(op){retire(op,5,"CANCELLED_UNKNOWN_OUTCOME",FALSE);release(op);}
        g_mutex_lock(&registry_gate);g_hash_table_remove(failures,payload);g_mutex_unlock(&registry_gate);lakeport_plugin_resolve(request, op?"1":"0", strlen(op?"1":"0"));return TRUE;
    }
    return FALSE;
}
#ifdef LAKEPORT_TRANSPORT_TEST
char *lakeport_transport_linux_pull_snapshot(const char *id){
    initialize();Pull *op=find(id);if(!op)return NULL;
    g_mutex_lock(&op->gate);
    char *snapshot=g_strdup_printf("%" G_GSIZE_FORMAT "|%" G_GSIZE_FORMAT "|%" G_GUINT64_FORMAT "|%" G_GUINT64_FORMAT "|%u",
        op->buffer->len-op->buffer_offset,op->max_buffer,op->body_callbacks,op->delivered,op->pending?1u:0u);
    g_mutex_unlock(&op->gate);release(op);return snapshot;
}
#endif
