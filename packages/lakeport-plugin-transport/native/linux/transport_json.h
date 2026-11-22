// Resource policy: canonical effects admit 1048576 bytes; reserve 1024
// bytes for LPDT/plugin metadata. Scoped base64 reads reserve another 512
// bytes: wire permits 785280 decoded bytes; the 1MiB owner queue divided
// across four handles permits 262144, so advertised reads use their minimum.
// Owner/queue caps
// remain independent; exceeding a budget refuses the whole operation.
#ifndef LAKEPORT_TRANSPORT_JSON_H
#define LAKEPORT_TRANSPORT_JSON_H
#include "vendor/json-c/json.h"
#include <glib.h>
#include <dlfcn.h>
#include <math.h>
#include <string.h>

typedef struct {
    void *library;
    int (*version)(void);
    struct json_tokener *(*tokener_new)(int);
    void (*tokener_free)(struct json_tokener*);
    void (*flags)(struct json_tokener*,int);
    struct json_object *(*parse)(struct json_tokener*,const char*,int);
    enum json_tokener_error (*error)(struct json_tokener*);
    size_t (*end)(struct json_tokener*);
    enum json_type (*type)(const struct json_object*);
    int (*length)(const struct json_object*);
    json_bool (*get)(const struct json_object*,const char*,struct json_object**);
    const char *(*string)(struct json_object*);
    int (*string_length)(const struct json_object*);
    double (*number)(const struct json_object*);
    int (*put)(struct json_object*);
    struct json_object *(*object)(void),*(*array)(void),*(*new_string)(const char*,int),*(*integer)(int64_t),*(*boolean)(json_bool);
    int (*add)(struct json_object*,const char*,struct json_object*);
    int (*append)(struct json_object*,struct json_object*);
    size_t (*array_len)(const struct json_object*);
    struct json_object *(*array_get)(const struct json_object*,size_t);
    const char *(*serialize)(struct json_object*,int);
    gboolean available;
} TransportJSON;
static TransportJSON transport_json;
static gsize transport_json_once;
static TransportJSON *transport_json_api(void){
    if(g_once_init_enter(&transport_json_once)){
        TransportJSON *api=&transport_json;api->library=dlopen("libjson-c.so.5",RTLD_NOW|RTLD_LOCAL);
        if(api->library){
#define LOAD(field,symbol) do {void *address=dlsym(api->library,symbol);if(!address)goto ready;_Static_assert(sizeof(api->field)==sizeof(address),"POSIX dlsym function pointer size");memcpy(&api->field,&address,sizeof(address));}while(0)
            LOAD(version,"json_c_version_num");LOAD(tokener_new,"json_tokener_new_ex");LOAD(tokener_free,"json_tokener_free");LOAD(flags,"json_tokener_set_flags");
            LOAD(parse,"json_tokener_parse_ex");LOAD(error,"json_tokener_get_error");LOAD(end,"json_tokener_get_parse_end");LOAD(type,"json_object_get_type");
            LOAD(length,"json_object_object_length");LOAD(get,"json_object_object_get_ex");LOAD(string,"json_object_get_string");LOAD(string_length,"json_object_get_string_len");LOAD(number,"json_object_get_double");LOAD(put,"json_object_put");
            LOAD(object,"json_object_new_object");LOAD(array,"json_object_new_array");LOAD(new_string,"json_object_new_string_len");LOAD(integer,"json_object_new_int64");LOAD(boolean,"json_object_new_boolean");
            LOAD(add,"json_object_object_add");LOAD(append,"json_object_array_add");LOAD(array_len,"json_object_array_length");LOAD(array_get,"json_object_array_get_idx");LOAD(serialize,"json_object_to_json_string_ext");
            api->available=api->version()>=0x000f00;
#undef LOAD
        }
ready: g_once_init_leave(&transport_json_once,1);
    }
    return &transport_json;
}
static const char *transport_json_string(struct json_object *object,const char *key){
    TransportJSON *api=transport_json_api();struct json_object *value=NULL;
    if(!api->get(object,key,&value)||api->type(value)!=json_type_string)return NULL;
    const char *text=api->string(value);int length=api->string_length(value);
    return text&&length>=0&&(gsize)length==strlen(text)&&g_utf8_validate(text,length,NULL)?text:NULL;
}
static gboolean transport_json_integer(struct json_object *object,const char *key,guint64 *out){
    TransportJSON *api=transport_json_api();struct json_object *value=NULL;
    if(!api->get(object,key,&value)||(api->type(value)!=json_type_int&&api->type(value)!=json_type_double))return FALSE;
    double number=api->number(value);
    if(!isfinite(number)||number<0||number>9007199254740991.0)return FALSE;
    guint64 integer=(guint64)number;if((double)integer!=number)return FALSE;*out=integer;return TRUE;
}
static struct json_object *transport_json_parse(const char *raw,const char *schema,const char *const *keys,gsize count){
    TransportJSON *api=transport_json_api();if(!api->available||!raw)return NULL;gsize length=strlen(raw);
    if(length>1047552||!g_utf8_validate(raw,(gssize)length,NULL))return NULL;
    struct json_tokener *tokener=api->tokener_new(16);if(!tokener)return NULL;
    api->flags(tokener,JSON_TOKENER_STRICT|JSON_TOKENER_VALIDATE_UTF8);
    struct json_object *object=api->parse(tokener,raw,(int)length+1);gsize end=api->end(tokener);
    gboolean valid=api->error(tokener)==json_tokener_success&&object&&api->type(object)==json_type_object;
    api->tokener_free(tokener);
    for(gsize at=end;valid&&at<length;at++)if(raw[at]!=' '&&raw[at]!='\t'&&raw[at]!='\r'&&raw[at]!='\n')valid=FALSE;
    if(valid)valid=api->length(object)==(int)count+1;
    const char *tag=valid?transport_json_string(object,"schema"):NULL;if(!tag||strcmp(tag,schema))valid=FALSE;
    for(gsize i=0;valid&&i<count;i++){struct json_object *value=NULL;if(!api->get(object,keys[i],&value))valid=FALSE;}
    if(!valid){if(object)api->put(object);return NULL;}return object;
}
static struct json_object *transport_json_text(const char *text){return transport_json_api()->new_string(text,(int)strlen(text));}
static void transport_json_add_text(struct json_object *object,const char *key,const char *text){transport_json_api()->add(object,key,transport_json_text(text));}
static char *transport_json_output(struct json_object *object){
    TransportJSON *api=transport_json_api();if(!object)return NULL;const char *raw=api->serialize(object,JSON_C_TO_STRING_PLAIN|JSON_C_TO_STRING_NOSLASHESCAPE);
    char *copy=raw&&strlen(raw)<=1047552&&g_utf8_validate(raw,-1,NULL)?g_strdup(raw):NULL;api->put(object);return copy;
}
#endif
