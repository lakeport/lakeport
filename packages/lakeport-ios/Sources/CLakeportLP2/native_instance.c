#include "include/lp2_native_instance.h"
#include "../../../lakeport-host/native/dev/runtime_module.h"
#include "../../../lakeport-web/host/lakeport.h"
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#if defined(LP_APPLE_NATIVE_DEV)
#include <sys/stat.h>
#endif

_Static_assert(sizeof(void *)==8,"Apple native byte bridge requires native 64-bit pointers");
enum {
    LPAI_SLOT_BITS = 10,
    LPAI_MAX_INSTANCES = 1 << LPAI_SLOT_BITS,
    LPAI_SLOT_MASK = LPAI_MAX_INSTANCES - 1,
    LPAI_MAX_MODULES = 64
};
#define LPAI_GEN_MAX ((UINT32_C(1) << (32 - LPAI_SLOT_BITS)) - 1u)
typedef struct {
    const LpDevRuntimeApi *api;
    uint32_t handle;
    uint32_t generation;
    pthread_t owner;
    LpDevModule module;
    size_t module_bytes;
    int owns_module;
    int in_use;
} Instance;
static Instance instances[LPAI_MAX_INSTANCES];
static uint32_t next_generation = 1;
static pthread_mutex_t instances_mutex = PTHREAD_MUTEX_INITIALIZER;
#if defined(LP_APPLE_NATIVE_DEV)
static size_t active_module_count, active_module_bytes;
#endif
static int lookup_owned(LpAppleInstance id, Instance *out) {
    if (!id || !out || (id >> 32) != 0) return 0;
    uint32_t slot = (uint32_t)(id & LPAI_SLOT_MASK);
    uint32_t gen = (uint32_t)(id >> LPAI_SLOT_BITS);
    if (!gen) return 0;
    pthread_mutex_lock(&instances_mutex);
    const Instance *inst = &instances[slot];
    int ok = inst->in_use && inst->generation == gen && inst->handle != 0 &&
             pthread_equal(inst->owner, pthread_self());
    if (ok) *out = *inst;
    pthread_mutex_unlock(&instances_mutex);
    return ok;
}
static int api_valid(const LpDevRuntimeApi *api){
    if(!api||api->module_abi!=LP_DEV_MODULE_ABI||api->struct_bytes!=sizeof(*api))return 0;
#define LPAI_CHECK(ret,name,args) if(!api->name)return 0;
    LP_DEV_RUNTIME_FUNCTIONS(LPAI_CHECK)
#undef LPAI_CHECK
    return api->glue_abi()==LP_GLUE_ABI&&api->wire_schema()==LP_WIRE_SCHEMA&&api->ptr_bytes()==sizeof(void *)&&api->min_public_cap()==LP_MIN_PUBLIC_CAP;
}
static int find_free_slot_locked(uint32_t *out_slot){
    for(uint32_t i=0;i<LPAI_MAX_INSTANCES;i++){
        if(!instances[i].in_use){*out_slot=i;return 1;}
    }
    return 0;
}
static LpAppleInstance open_api_owned(const LpDevRuntimeApi *api,LpDevModule *module,size_t bytes){
    if(!api_valid(api))return 0;
    uint32_t slot=0;
    pthread_t self=pthread_self();
    pthread_mutex_lock(&instances_mutex);
    if(next_generation>LPAI_GEN_MAX||!find_free_slot_locked(&slot)){
        pthread_mutex_unlock(&instances_mutex);
        return 0;
    }
    memset(&instances[slot],0,sizeof(instances[slot]));
    instances[slot].in_use=1;
    instances[slot].owner=self;
    pthread_mutex_unlock(&instances_mutex);

    uint32_t h=api->open();
    if(!h){
        pthread_mutex_lock(&instances_mutex);
        memset(&instances[slot],0,sizeof(instances[slot]));
        pthread_mutex_unlock(&instances_mutex);
        return 0;
    }

    pthread_mutex_lock(&instances_mutex);
    if(next_generation>LPAI_GEN_MAX){
        memset(&instances[slot],0,sizeof(instances[slot]));
        pthread_mutex_unlock(&instances_mutex);
        (void)api->release(h);
        return 0;
    }
    uint32_t gen=next_generation++;
    Instance *inst=&instances[slot];
    inst->api=api;
    inst->handle=h;
    inst->generation=gen;
    inst->owner=self;
    inst->in_use=1;
    if(module&&module->library){
        inst->module=*module;
        inst->module_bytes=bytes;
        inst->owns_module=1;
    }
    pthread_mutex_unlock(&instances_mutex);
    return ((LpAppleInstance)gen<<LPAI_SLOT_BITS)|(LpAppleInstance)slot;
}
LpAppleInstance lpai_open(void){
    return open_api_owned(lp_dev_module_api(),NULL,0);
}
#if defined(LP_APPLE_NATIVE_DEV)
static LpAppleInstance module_error(char *error,size_t cap,const char *message){
    if(error&&cap)snprintf(error,cap,"%s",message);
    return 0;
}
#endif
LpAppleInstance lpai_open_module(const char *path,char *error,size_t cap){
#if !defined(LP_APPLE_NATIVE_DEV)
    (void)path;if(error&&cap)snprintf(error,cap,"native generation loading is disabled in this host");return 0;
#else
    struct stat info;
    if(!path||path[0]!='/'||lstat(path,&info)||!S_ISREG(info.st_mode)||(info.st_mode&0222)||info.st_size<=0||info.st_size>32*1024*1024)
        return module_error(error,cap,"module must be an immutable regular absolute file within the 32MiB limit");
    size_t bytes=(size_t)info.st_size;
    pthread_mutex_lock(&instances_mutex);
    uint32_t free_slot=0;
    if(next_generation>LPAI_GEN_MAX||!find_free_slot_locked(&free_slot)||active_module_count>=LPAI_MAX_MODULES){
        pthread_mutex_unlock(&instances_mutex);
        return module_error(error,cap,"native instance/module active budget exhausted");
    }
    if(bytes>128*1024*1024-active_module_bytes){
        pthread_mutex_unlock(&instances_mutex);
        return module_error(error,cap,"native module active byte budget exhausted");
    }
    active_module_count++;
    active_module_bytes+=bytes;
    pthread_mutex_unlock(&instances_mutex);

    LpDevModule loaded={0};
    if(!lp_dev_module_load(path,&loaded,error,cap)){
        pthread_mutex_lock(&instances_mutex);
        if(active_module_count)active_module_count--;
        if(active_module_bytes>=bytes)active_module_bytes-=bytes;
        pthread_mutex_unlock(&instances_mutex);
        return 0;
    }
    LpAppleInstance id=open_api_owned(loaded.api,&loaded,bytes);
    if(!id){
        (void)lp_dev_module_unload(&loaded);
        pthread_mutex_lock(&instances_mutex);
        if(active_module_count)active_module_count--;
        if(active_module_bytes>=bytes)active_module_bytes-=bytes;
        pthread_mutex_unlock(&instances_mutex);
        return module_error(error,cap,"native module instance creation refused");
    }
    return id;
#endif
}
int32_t lpai_close(LpAppleInstance id){
    if(!id||(id>>32)!=0)return LP_E_INVALID_HANDLE;
    uint32_t slot=(uint32_t)(id&LPAI_SLOT_MASK);
    uint32_t gen=(uint32_t)(id>>LPAI_SLOT_BITS);
    if(!gen)return LP_E_INVALID_HANDLE;
    Instance old={0};
    pthread_mutex_lock(&instances_mutex);
    Instance *s=&instances[slot];
    if(!s->in_use||s->generation!=gen||!s->handle||!pthread_equal(s->owner,pthread_self())){
        pthread_mutex_unlock(&instances_mutex);
        return LP_E_INVALID_HANDLE;
    }
    old=*s;
    memset(s,0,sizeof(*s)); /* revoke before calling any runtime code */
    pthread_mutex_unlock(&instances_mutex);

    int32_t status=LP_OK;
    if(old.api->lifecycle(old.handle)==LP_READY){
        status=old.api->dispose(old.handle);
        if(status!=LP_OK){
            (void)old.api->release(old.handle);
            if(old.owns_module){
                (void)lp_dev_module_unload(&old.module);
#if defined(LP_APPLE_NATIVE_DEV)
                pthread_mutex_lock(&instances_mutex);
                if(active_module_count)active_module_count--;
                if(active_module_bytes>=old.module_bytes)active_module_bytes-=old.module_bytes;
                pthread_mutex_unlock(&instances_mutex);
#endif
            }
            return status;
        }
    }
    status=old.api->release(old.handle);
    if(old.owns_module){
        (void)lp_dev_module_unload(&old.module);
#if defined(LP_APPLE_NATIVE_DEV)
        pthread_mutex_lock(&instances_mutex);
        if(active_module_count)active_module_count--;
        if(active_module_bytes>=old.module_bytes)active_module_bytes-=old.module_bytes;
        pthread_mutex_unlock(&instances_mutex);
#endif
    }
    return status;
}
int32_t lpai_reserve(LpAppleInstance id,uint32_t in,uint32_t pub,uint32_t held){
    Instance s;return lookup_owned(id,&s)?s.api->reserve(s.handle,in,pub,held):LP_E_INVALID_HANDLE;
}
#define LPAI_META(name) uint32_t lpai_##name(LpAppleInstance id){Instance s;return lookup_owned(id,&s)?s.api->name():0;}
LPAI_META(glue_abi) LPAI_META(wire_schema) LPAI_META(ptr_bytes) LPAI_META(min_public_cap)
#undef LPAI_META
#define LPAI_GET(name) uint32_t lpai_##name(LpAppleInstance id){Instance s;return lookup_owned(id,&s)?s.api->name(s.handle):0;}
LPAI_GET(in_cap) LPAI_GET(public_cap) LPAI_GET(held_cap) LPAI_GET(call_token)
#undef LPAI_GET
uint32_t lpai_lifecycle(LpAppleInstance id){Instance s;return lookup_owned(id,&s)?s.api->lifecycle(s.handle):LP_DISPOSED;}
#define LPAI_CALL(name) int32_t lpai_##name(LpAppleInstance id){Instance s;return lookup_owned(id,&s)?s.api->name(s.handle):LP_E_INVALID_HANDLE;}
LPAI_CALL(init) LPAI_CALL(dispose)
#undef LPAI_CALL
int32_t lpai_dispatch(LpAppleInstance id,uint32_t len,uint32_t pub,uint32_t held){Instance s;return lookup_owned(id,&s)?s.api->dispatch(s.handle,len,pub,held):LP_E_INVALID_HANDLE;}
int32_t lpai_output_status(LpAppleInstance id,uint32_t token){Instance s;return lookup_owned(id,&s)?s.api->output_status(s.handle,token):LP_E_INVALID_HANDLE;}
uint32_t lpai_public_len(LpAppleInstance id,uint32_t token){Instance s;return lookup_owned(id,&s)?s.api->public_len(s.handle,token):0;}
uint32_t lpai_held_len(LpAppleInstance id,uint32_t token){Instance s;return lookup_owned(id,&s)?s.api->held_len(s.handle,token):0;}
uint32_t lpai_write_input(LpAppleInstance id,const uint8_t *bytes,uint32_t len){
    Instance s;if(!lookup_owned(id,&s)||len>s.api->in_cap(s.handle)||(len&&!bytes))return UINT32_MAX;
    if(len){uintptr_t pointer=s.api->in_buf(s.handle);if(!pointer)return UINT32_MAX;memcpy((void *)pointer,bytes,len);}
    return len;
}
static uint32_t read_packet(LpAppleInstance id,uint32_t token,uint8_t *out,uint32_t cap,int held){
    Instance s;if(!lookup_owned(id,&s))return UINT32_MAX;
    int32_t status=s.api->output_status(s.handle,token);
    if(status!=LP_FRAME_INSTALLED&&status!=LP_FRAME_REFUSED)return UINT32_MAX;
    uint32_t len=held?s.api->held_len(s.handle,token):s.api->public_len(s.handle,token);
    uint32_t reserved=held?s.api->held_cap(s.handle):s.api->public_cap(s.handle);
    if(len>cap||len>reserved||(len&&!out))return UINT32_MAX;
    if(len){uintptr_t pointer=held?s.api->held_buf(s.handle,token):s.api->public_buf(s.handle,token);
        if(!pointer)return UINT32_MAX;
        memcpy(out,(const void *)pointer,len);}
    return s.api->output_status(s.handle,token)==status?len:UINT32_MAX;
}
uint32_t lpai_read_public(LpAppleInstance id,uint32_t token,uint8_t *out,uint32_t cap){return read_packet(id,token,out,cap,0);}
uint32_t lpai_read_held(LpAppleInstance id,uint32_t token,uint8_t *out,uint32_t cap){return read_packet(id,token,out,cap,1);}
int32_t lpai_checkpoint(LpAppleInstance id,uint8_t **out,uint32_t *length){
    Instance s;if(!lookup_owned(id,&s)||!out||!length)return LP_E_INVALID_HANDLE;
    int32_t n=s.api->hmr_save(s.handle);
    if(n<0||(uint32_t)n>s.api->in_cap(s.handle))return LP_E_CONTRACT;
    uint8_t *copy=malloc(n?(size_t)n:1);if(!copy)return LP_E_ALLOCATION;
    if(n){uintptr_t pointer=s.api->in_buf(s.handle);if(!pointer){free(copy);return LP_E_CONTRACT;}memcpy(copy,(const void *)pointer,(size_t)n);}
    *out=copy;*length=(uint32_t)n;return LP_OK;
}
int32_t lpai_restore(LpAppleInstance id,const uint8_t *bytes,uint32_t length,uint32_t reload){
    Instance s;if(!lookup_owned(id,&s))return LP_E_INVALID_HANDLE;
    if(!reload||lpai_write_input(id,bytes,length)!=length)return LP_E_BAD_INPUT_LENGTH;
    return s.api->hmr_restore(s.handle,length,reload);
}
void lpai_free_bytes(uint8_t *bytes){free(bytes);}
