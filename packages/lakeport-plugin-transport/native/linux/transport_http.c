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
#include "lakeport_plugin.h"
#include "lp_native_pure.h"
#include <glib.h>
#include <dlfcn.h>
#include <stdlib.h>
#include <string.h>

/* Existing v1 wire, trusted system libcurl TLS/network glue. No host rewrites,
 * credential bypass or detached unbounded workers. Four physical slots remain
 * reserved until curl returns, even after an immediate local cancellation. */
static CurlAPI api;
static GMutex pool_lock;
static GMutex slot_lock;
static guint physical_slots;
static GHashTable *operations;
static gsize initialized;
static void initialize(void) {
    if(g_once_init_enter(&initialized)) {
        operations=g_hash_table_new(g_str_hash,g_str_equal);
        api.library=dlopen("libcurl.so.4",RTLD_NOW|RTLD_LOCAL);
        gboolean loaded=api.library!=NULL;
#define LOAD(field,symbol) do { void *address=api.library?dlsym(api.library,symbol):NULL; _Static_assert(sizeof(api.field)==sizeof(address),"POSIX function pointer ABI"); memcpy(&api.field,&address,sizeof(address)); if(!address)loaded=FALSE; } while(0)
        LOAD(global_init,"curl_global_init"); LOAD(version_info,"curl_version_info"); LOAD(easy_init,"curl_easy_init");
        LOAD(setopt,"curl_easy_setopt"); LOAD(perform,"curl_easy_perform"); LOAD(getinfo,"curl_easy_getinfo"); LOAD(cleanup,"curl_easy_cleanup");
        LOAD(append,"curl_slist_append"); LOAD(free_headers,"curl_slist_free_all");
#undef LOAD
        if(loaded) {
            const curl_version_info_data *version=api.version_info(CURLVERSION_NOW);
            gboolean http=FALSE,https=FALSE;
            if(version&&version->protocols)for(const char *const *p=version->protocols;*p;p++){
                if(!strcmp(*p,"http"))http=TRUE;
                if(!strcmp(*p,"https"))https=TRUE;
            }
            api.available=version && version->version_num>=0x075500 &&
                http&&https&&(version->features&CURL_VERSION_SSL) && (version->features&CURL_VERSION_THREADSAFE) && api.global_init(CURL_GLOBAL_DEFAULT)==CURLE_OK;
        }
        g_once_init_leave(&initialized,1);
    }
}
CurlAPI *lakeport_transport_curl_api(void){initialize();return &api;}
gboolean lakeport_transport_curl_slot_acquire(void){
    g_mutex_lock(&slot_lock);gboolean admitted=physical_slots<4;
    if(admitted)physical_slots++;
    g_mutex_unlock(&slot_lock);return admitted;
}
void lakeport_transport_curl_slot_release(void){g_mutex_lock(&slot_lock);g_assert(physical_slots>0);physical_slots--;g_mutex_unlock(&slot_lock);}
#ifdef LAKEPORT_TRANSPORT_TEST
unsigned lakeport_transport_curl_test_slots(void){g_mutex_lock(&slot_lock);unsigned slots=physical_slots;g_mutex_unlock(&slot_lock);return slots;}
#endif
typedef struct {
    gint refs,cancelled;
    GMutex lock;
    gboolean settled,follow,location;
    uint64_t request_id;
    char *fields[9];
    guint8 *request_body;
    gsize request_bytes,limit;
    gint64 deadline;
    long status;
    GByteArray *body;
    GString *headers;
    int failure;
    const char *message;
    struct curl_slist *request_headers;
} Operation;
static void release(Operation *op) {
    if(!g_atomic_int_dec_and_test(&op->refs))return;
    for(int i=0;i<9;i++)g_free(op->fields[i]);
    g_free(op->request_body);if(op->body)g_byte_array_unref(op->body);if(op->headers)g_string_free(op->headers,TRUE);
    if(op->request_headers)api.free_headers(op->request_headers);
    g_mutex_clear(&op->lock);g_free(op);
}
static void settle(Operation *op,int code,const char *result) {
    g_mutex_lock(&op->lock);gboolean emit=!op->settled;op->settled=TRUE;
    if(code==0&&g_atomic_int_get(&op->cancelled)){code=5;result="CANCELLED_UNKNOWN_OUTCOME";}
    else if(code==0&&g_get_monotonic_time()>=op->deadline){code=6;result="TIMEOUT_UNKNOWN_OUTCOME";}
    g_mutex_unlock(&op->lock);
    if(emit){
        if(op->fields[0]){g_mutex_lock(&pool_lock);if(g_hash_table_lookup(operations,op->fields[0])==op)g_hash_table_remove(operations,op->fields[0]);g_mutex_unlock(&pool_lock);}
        if(code)lakeport_plugin_reject(op->request_id, (LakeportPluginErrorCode)code, result, strlen(result));else lakeport_plugin_resolve(op->request_id, result, strlen(result));
    }
}
static gboolean ascii_id(const char *s) {
    size_t n=strlen(s);if(n<1||n>64)return FALSE;
    for(size_t i=0;i<n;i++)if(!g_ascii_isalnum(s[i])&&s[i]!='_'&&s[i]!='-')return FALSE;
    return TRUE;
}
static gboolean positive(const char *s,guint64 max,guint64 *value) {
    if(*s<'1'||*s>'9')return FALSE;
    guint64 n=0;
    for(;*s;s++){if(*s<'0'||*s>'9'||n>(max-(guint)(*s-'0'))/10)return FALSE;n=n*10+(guint)(*s-'0');}
    if(n>max)return FALSE;
    *value=n;return TRUE;
}
static gboolean method(const char *s) {
    const char *allowed[]={"GET","HEAD","POST","PUT","PATCH","DELETE","OPTIONS"};
    for(size_t i=0;i<G_N_ELEMENTS(allowed);i++)if(!strcmp(s,allowed[i]))return TRUE;
    return FALSE;
}
static gboolean header_key(const char *s) {
    if(!*s)return FALSE;
    for(;*s;s++)if(!g_ascii_isalnum(*s)&&!strchr("!#$%&'*+.^_`|~-",*s))return FALSE;
    return TRUE;
}
static gboolean sensitive(const char *key) {
    const char *names[]={"cookie","cookie2","host","content-length","connection","transfer-encoding","authorization","proxy-authorization"};
    for(size_t i=0;i<G_N_ELEMENTS(names);i++)if(!g_ascii_strcasecmp(key,names[i]))return TRUE;
    return FALSE;
}
static gboolean parse(Operation *op,const char *payload) {
    if(!payload||strlen(payload)>1047552||!g_utf8_validate(payload,-1,NULL))return FALSE;
    const char *rest=payload;
    for(int i=0;i<8;i++){const char *next=NULL;if(!lp_wire_unesc_seg(rest,&op->fields[i],&next))return FALSE;rest=next;}
    op->fields[8]=g_strdup(rest);
    guint64 timeout=0,limit=0;
    if(!ascii_id(op->fields[0])||!method(op->fields[1])||!positive(op->fields[5],300000,&timeout)||!positive(op->fields[6],8388608,&limit))return FALSE;
    op->limit=(gsize)limit;op->deadline=g_get_monotonic_time()+(gint64)timeout*1000;
    if(strcmp(op->fields[7],"follow")&&strcmp(op->fields[7],"error")){op->failure=4;op->message="v1 redirect policy unavailable";return FALSE;}
    if(strcmp(op->fields[8],"omit")){op->failure=4;op->message="v1 requires isolated omit cookies";return FALSE;}
    op->follow=!strcmp(op->fields[7],"follow");
    GError *error=NULL;GUri *uri=g_uri_parse(op->fields[2],G_URI_FLAGS_ENCODED,&error);
    if(!uri){g_clear_error(&error);return FALSE;}
    const char *scheme=g_uri_get_scheme(uri);
    gboolean valid=scheme&&(!g_ascii_strcasecmp(scheme,"http")||!g_ascii_strcasecmp(scheme,"https"))&&g_uri_get_host(uri)&&*g_uri_get_host(uri)&&!g_uri_get_userinfo(uri);
    g_uri_unref(uri);if(!valid)return FALSE;
    op->request_body=g_base64_decode(op->fields[4],&op->request_bytes);
    char *canonical=g_base64_encode(op->request_body,op->request_bytes);valid=!strcmp(canonical,op->fields[4]);g_free(canonical);
    if(!valid||op->request_bytes>op->limit||((!strcmp(op->fields[1],"GET")||!strcmp(op->fields[1],"HEAD"))&&op->request_bytes))return FALSE;
    LpWireHeader *headers=NULL;size_t count=0;
    if(!lp_wire_decode_headers(op->fields[3],&headers,&count))return FALSE;
    valid=count<=128;
    for(size_t i=0;valid&&i<count;i++){
        valid=header_key(headers[i].key)&&!strchr(headers[i].val,'\r')&&!strchr(headers[i].val,'\n');
        if(sensitive(headers[i].key)){op->failure=4;op->message="v1 rejects ambient/security-sensitive headers";valid=FALSE;}
        if(valid){char *header=g_strdup_printf("%s: %s",headers[i].key,headers[i].val);struct curl_slist *next=api.append(op->request_headers,header);g_free(header);if(!next)valid=FALSE;else op->request_headers=next;}
    }
    lp_wire_free_headers(headers,count);return valid;
}
gboolean lakeport_transport_curl_request(const char *payload,TransportCurlRequest *out,int *code,const char **message){
    initialize();
    if(!api.available){*code=4;*message="TLS/thread-safe system libcurl>=7.85 unavailable";return FALSE;}
    Operation *storage=g_new0(Operation,1);storage->refs=1;
    if(!parse(storage,payload)){*code=storage->failure?storage->failure:3;*message=storage->message?storage->message:"invalid bounded HTTP request";release(storage);return FALSE;}
    *out=(TransportCurlRequest){storage->fields[1],storage->fields[2],storage->request_body,storage->request_bytes,storage->limit,storage->deadline,storage->follow,storage->request_headers,storage};
    return TRUE;
}
void lakeport_transport_curl_request_free(TransportCurlRequest *request){if(request->storage){release(request->storage);request->storage=NULL;}}
static size_t body_received(char *bytes,size_t size,size_t count,void *context) {
    Operation *op=context;if(size&&count>G_MAXSIZE/size)return 0;gsize n=size*count;
    if(g_atomic_int_get(&op->cancelled))return 0;
    if(n>op->limit-op->body->len){op->failure=6;op->message="RESPONSE_LIMIT";return 0;}
    if(n>785664-op->body->len){op->failure=6;op->message="RESPONSE_WIRE_LIMIT";return 0;}
    g_byte_array_append(op->body,(guint8*)bytes,(guint)n);return n;
}
static size_t header_received(char *bytes,size_t size,size_t count,void *context) {
    Operation *op=context;if(size&&count>G_MAXSIZE/size)return 0;gsize n=size*count;
    if(n>1047552){op->failure=6;op->message="RESPONSE_HEADERS_LIMIT";return 0;}
    char *line=g_strndup(bytes,n);g_strchomp(line);
    if(g_str_has_prefix(line,"HTTP/")){
        char *space=strchr(line,' ');op->status=space?strtol(space+1,NULL,10):0;
        op->location=FALSE;g_string_truncate(op->headers,0);g_byte_array_set_size(op->body,0);g_free(line);return n;
    }
    if(!*line){g_free(line);return n;}
    char *colon=strchr(line,':');
    if(!colon){g_free(line);op->failure=6;op->message="INVALID_HTTP_HEADER";return 0;}
    *colon=0;char *value=colon+1;while(*value==' '||*value=='\t')value++;
    if(!header_key(line)||!g_utf8_validate(value,-1,NULL)||strchr(value,'\r')||strchr(value,'\n')){g_free(line);op->failure=6;op->message="INVALID_HTTP_HEADER";return 0;}
    if(!g_ascii_strcasecmp(line,"location")){
        op->location=TRUE;
        if(op->status>=300&&op->status<=399&&op->follow&&strcmp(op->fields[1],"GET")&&strcmp(op->fields[1],"HEAD")){
            g_free(line);op->failure=4;op->message="mutation redirect unavailable";return 0;
        }
    }
    if(g_ascii_strcasecmp(line,"set-cookie")){
        char *tail=lp_wire_pack_pair(value,""),*wire=lp_wire_pack_pair(line,tail);free(tail);
        if(!wire||strlen(wire)>1047552-op->headers->len){free(wire);g_free(line);op->failure=6;op->message="RESPONSE_HEADERS_LIMIT";return 0;}
        g_string_append(op->headers,wire);free(wire);
    }
    g_free(line);return n;
}
static int progress(void *context,curl_off_t total_in,curl_off_t in,curl_off_t total_out,curl_off_t out) {
    (void)total_in;(void)in;(void)total_out;(void)out;Operation *op=context;
    if(g_atomic_int_get(&op->cancelled))return 1;
    if(g_get_monotonic_time()>=op->deadline){op->failure=6;op->message="TIMEOUT_UNKNOWN_OUTCOME";return 1;}
    return 0;
}
static gpointer run(gpointer context) {
    Operation *op=context;CURL *easy=api.easy_init();CURLcode result=CURLE_FAILED_INIT;
    op->body=g_byte_array_new();op->headers=g_string_new(NULL);
    gint64 remaining=(op->deadline-g_get_monotonic_time())/1000;
    if(easy&&remaining>0&&!g_atomic_int_get(&op->cancelled)){
#define SET(option,value) do { if(api.setopt(easy,option,value)!=CURLE_OK){op->failure=4;op->message="system curl option unavailable";goto cleanup;} } while(0)
        SET(CURLOPT_URL,op->fields[2]);SET(CURLOPT_PROTOCOLS_STR,"http,https");
        SET(CURLOPT_REDIR_PROTOCOLS_STR,!g_ascii_strncasecmp(op->fields[2],"https:",6)?"https":"http,https");
        SET(CURLOPT_FOLLOWLOCATION,op->follow?1L:0L);SET(CURLOPT_MAXREDIRS,10L);
        SET(CURLOPT_SSL_VERIFYPEER,1L);SET(CURLOPT_SSL_VERIFYHOST,2L);SET(CURLOPT_NETRC,(long)CURL_NETRC_IGNORED);
        SET(CURLOPT_DISALLOW_USERNAME_IN_URL,1L);
        SET(CURLOPT_PROXY,"");SET(CURLOPT_UNRESTRICTED_AUTH,0L);SET(CURLOPT_NOSIGNAL,1L);
        SET(CURLOPT_TIMEOUT_MS,(long)remaining);SET(CURLOPT_CONNECTTIMEOUT_MS,(long)remaining);
        SET(CURLOPT_HTTPHEADER,op->request_headers);SET(CURLOPT_ACCEPT_ENCODING,"");
        SET(CURLOPT_WRITEFUNCTION,body_received);SET(CURLOPT_WRITEDATA,op);SET(CURLOPT_HEADERFUNCTION,header_received);SET(CURLOPT_HEADERDATA,op);
        SET(CURLOPT_XFERINFOFUNCTION,progress);SET(CURLOPT_XFERINFODATA,op);SET(CURLOPT_NOPROGRESS,0L);
        if(!strcmp(op->fields[1],"HEAD"))SET(CURLOPT_NOBODY,1L);
        if(strcmp(op->fields[1],"GET")&&strcmp(op->fields[1],"HEAD")){
            SET(CURLOPT_POSTFIELDS,op->request_body);SET(CURLOPT_POSTFIELDSIZE_LARGE,(curl_off_t)op->request_bytes);
        }
        SET(CURLOPT_CUSTOMREQUEST,op->fields[1]);result=api.perform(easy);
    }else if(remaining<=0){op->failure=6;op->message="TIMEOUT_UNKNOWN_OUTCOME";}
cleanup:
    if(g_atomic_int_get(&op->cancelled))settle(op,5,"CANCELLED_UNKNOWN_OUTCOME");
    else if(op->failure)settle(op,op->failure,op->message);
    else if(result!=CURLE_OK)settle(op,6,result==CURLE_OPERATION_TIMEDOUT?"TIMEOUT_UNKNOWN_OUTCOME":"NETWORK_OR_TLS_FAILURE_UNKNOWN_OUTCOME");
    else if(!op->follow&&op->location&&op->status>=300&&op->status<=399)settle(op,6,"REDIRECT_DISALLOWED_UNKNOWN_OUTCOME");
    else{
        char *url=NULL;long status=0;api.getinfo(easy,CURLINFO_EFFECTIVE_URL,&url);api.getinfo(easy,CURLINFO_RESPONSE_CODE,&status);
        if(status<100||status>599){settle(op,6,"INVALID_HTTP_STATUS");goto after_response;}
        char *body=g_base64_encode(op->body->data,op->body->len),*tail=lp_wire_pack_pair(op->headers->str,body);
        char *middle=lp_wire_pack_pair(url?url:"",tail),*status_text=g_strdup_printf("%ld",status),*wire=lp_wire_pack_pair(status_text,middle);
        if(wire&&strlen(wire)<=1047552&&g_utf8_validate(wire,-1,NULL))settle(op,0,wire);else settle(op,6,"RESPONSE_WIRE_LIMIT");
        g_free(body);free(tail);free(middle);g_free(status_text);free(wire);
    }
after_response:
    if(easy)api.cleanup(easy);
    g_mutex_lock(&pool_lock);if(g_hash_table_lookup(operations,op->fields[0])==op)g_hash_table_remove(operations,op->fields[0]);g_mutex_unlock(&pool_lock);
    lakeport_transport_curl_slot_release();release(op);return NULL;
#undef SET
}
static void invoke(uint64_t id,const char *name,const char *payload,size_t payload_len,void *unused) {
    if((payload_len&&!payload)||strlen(payload?payload:"")!=payload_len){lakeport_plugin_reject(id,LAKEPORT_PLUGIN_ERR_INVALID_ARGS,"NUL_IN_JSON_PAYLOAD",19);return;}
    (void)unused;initialize();
    if(lakeport_transport_linux_v2_invoke(id,name,payload))return;
    if(lakeport_transport_linux_pull_invoke(id,name,payload))return;
    if(!strcmp(name,"capabilities.v1")){lakeport_plugin_resolve(id, api.available?"http-binary.v1":"", strlen(api.available?"http-binary.v1":""));return;}
    if(!strcmp(name,"capabilities.scoped.stream.v2")){lakeport_plugin_resolve(id, "", strlen(""));return;}
    if(!strcmp(name,"cancel.v1")){
        g_mutex_lock(&pool_lock);Operation *op=g_hash_table_lookup(operations,payload);if(op){g_atomic_int_inc(&op->refs);g_atomic_int_set(&op->cancelled,1);}g_mutex_unlock(&pool_lock);
        if(op){settle(op,5,"CANCELLED_UNKNOWN_OUTCOME");release(op);}lakeport_plugin_resolve(id, op?"1":"0", strlen(op?"1":"0"));return;
    }
    if(strcmp(name,"request.v1")){lakeport_plugin_reject(id, LAKEPORT_PLUGIN_ERR_NOT_IMPLEMENTED, "unknown transport version/method", strlen("unknown transport version/method"));return;}
    if(!api.available){lakeport_plugin_reject(id, LAKEPORT_PLUGIN_ERR_UNAVAILABLE, "TLS/thread-safe system libcurl>=7.85 unavailable", strlen("TLS/thread-safe system libcurl>=7.85 unavailable"));return;}
    Operation *op=g_new0(Operation,1);op->refs=1;op->request_id=id;
    if(!parse(op,payload)){settle(op,op->failure?op->failure:3,op->message?op->message:"invalid bounded HTTP request");release(op);return;}
    g_mutex_lock(&pool_lock);
    if(g_hash_table_contains(operations,op->fields[0])||!lakeport_transport_curl_slot_acquire()){
        gboolean duplicate=g_hash_table_contains(operations,op->fields[0]);g_mutex_unlock(&pool_lock);settle(op,duplicate?3:4,duplicate?"duplicate active request id":"HTTP concurrency limit");release(op);return;
    }
    g_hash_table_insert(operations,op->fields[0],op);g_mutex_unlock(&pool_lock);
    GError *error=NULL;GThread *thread=g_thread_try_new("lakeport-http",run,op,&error);
    if(thread)g_thread_unref(thread);
    else{g_mutex_lock(&pool_lock);if(g_hash_table_lookup(operations,op->fields[0])==op)g_hash_table_remove(operations,op->fields[0]);g_mutex_unlock(&pool_lock);lakeport_transport_curl_slot_release();settle(op,4,"HTTP worker unavailable");g_clear_error(&error);release(op);}
}
void lakeport_transport_linux_register(void) {
    lakeport_register_plugin("dev.lakeport.transport",invoke,lakeport_transport_linux_subscribe,lakeport_transport_linux_unsubscribe,NULL);
}
