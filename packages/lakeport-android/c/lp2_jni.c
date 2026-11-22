/*
 * JNI bridge to the per-instance lakeport.h ABI 5, wire schema 3.
 * The same source builds Android and Linux host-JVM libraries. Requests reserve
 * instance-owned buffers; replies are copied into fresh Java byte arrays after
 * token/status/span validation and before the next call. Calls to one handle
 * are serialized; distinct handles have independent state.
 */
#include <jni.h>
#include <stdint.h>
#include <string.h>

#include "lakeport.h"
#include "../../lakeport-host/native/dev/runtime_module.h"
#ifdef LP_NATIVE_DEV
#include <pthread.h>
#include <sys/stat.h>
#endif


_Static_assert(sizeof(void *) == 8, "64-bit ABI");
_Static_assert(sizeof(jint) == 4, "jint");

#define LP2_JNI_CLASS(name) Java_dev_lakeport_runtime_Lp2Native_##name



/* Built-in handles remain ABI handles. Module instances use never-reused high-bit
 * route IDs, so a callback holding a released generation cannot reach a new one.
 * Calls to each instance are serialized by its owning session, as for ABI handles.
 * Dynamic generations are confined to the first development owner thread.
 * The mutex protects route metadata, not concurrent runtime use/release. Loaded code stays mapped until process exit. */
static const LpDevRuntimeApi builtin_api = {
    LP_DEV_MODULE_ABI, sizeof(LpDevRuntimeApi),
#define LP_JNI_BIND(ret,name,args) .name = lp_##name,
    LP_DEV_RUNTIME_FUNCTIONS(LP_JNI_BIND)
#undef LP_JNI_BIND
};
#ifdef LP_NATIVE_DEV
#define LP_JNI_MODULE_LIMIT 64u
#define LP_JNI_SLOT_MASK 63u
#define LP_JNI_GEN_SHIFT 6u
#define LP_JNI_GEN_MAX ((UINT32_C(1) << 25) - 1u)
#define LP_JNI_ROUTE_BIT UINT32_C(0x80000000)
static struct {
    LpDevModule module;
    uint32_t handle;
    uint32_t generation;
    uint64_t bytes;
    pthread_t owner;
    int in_use;
} routes[LP_JNI_MODULE_LIMIT];
static uint32_t next_route_gen = 1u;
static uint32_t active_route_count;
static uint64_t retained_module_bytes;
static pthread_mutex_t route_lock = PTHREAD_MUTEX_INITIALIZER;
#endif
static const LpDevRuntimeApi *jni_runtime(uint32_t *handle) {
    (void)handle;
#ifdef LP_NATIVE_DEV
    if (*handle & LP_JNI_ROUTE_BIT) {
        uint32_t raw = (*handle & ~LP_JNI_ROUTE_BIT);
        uint32_t slot = raw & LP_JNI_SLOT_MASK;
        uint32_t gen = raw >> LP_JNI_GEN_SHIFT;
        const LpDevRuntimeApi *api = &builtin_api;
        pthread_mutex_lock(&route_lock);
        *handle = 0;
        if (gen != 0 && slot < LP_JNI_MODULE_LIMIT && routes[slot].in_use &&
            routes[slot].generation == gen && routes[slot].handle &&
            pthread_equal(routes[slot].owner, pthread_self())) {
            *handle = routes[slot].handle;
            api = routes[slot].module.api;
        }
        pthread_mutex_unlock(&route_lock);
        return api;
    }
#endif
    return &builtin_api;
}
static void jni_fail(JNIEnv *env, const char *kind, const char *error) {
    jclass cls = (*env)->FindClass(env, kind);
    if (cls) (*env)->ThrowNew(env, cls, error);
}
JNIEXPORT jint JNICALL LP2_JNI_CLASS(openModule)(JNIEnv *env, jclass cls, jstring path) {
    (void)cls;
#ifdef LP_NATIVE_DEV
    if (!path) { jni_fail(env,"java/lang/IllegalArgumentException","missing module path"); return 0; }
    const char *utf = (*env)->GetStringUTFChars(env,path,NULL);
    if (!utf) return 0;
    struct stat facts;
    if (stat(utf,&facts) != 0 || !S_ISREG(facts.st_mode) || facts.st_size < 0 || facts.st_size > 32*1024*1024) {
        (*env)->ReleaseStringUTFChars(env,path,utf);
        jni_fail(env,"java/lang/IllegalStateException","native module missing or exceeds 32MiB limit"); return 0;
    }
    uint64_t mod_bytes = (uint64_t)facts.st_size;
    pthread_mutex_lock(&route_lock);
    uint32_t slot = LP_JNI_MODULE_LIMIT;
    for (uint32_t i = 0; i < LP_JNI_MODULE_LIMIT; i++) {
        if (!routes[i].in_use) { slot = i; break; }
    }
    if (slot == LP_JNI_MODULE_LIMIT || next_route_gen > LP_JNI_GEN_MAX ||
        retained_module_bytes + mod_bytes > 128*1024*1024) {
        pthread_mutex_unlock(&route_lock);
        (*env)->ReleaseStringUTFChars(env,path,utf);
        jni_fail(env,"java/lang/IllegalStateException","native generation retention bound reached"); return 0;
    }
    uint32_t gen = next_route_gen++;
    routes[slot].in_use = 1;
    routes[slot].generation = gen;
    routes[slot].bytes = mod_bytes;
    routes[slot].handle = 0;
    routes[slot].owner = pthread_self();
    memset(&routes[slot].module, 0, sizeof(routes[slot].module));
    active_route_count++;
    retained_module_bytes += mod_bytes;
    pthread_mutex_unlock(&route_lock);

    LpDevModule module = {0}; char error[512];
    int ok = lp_dev_module_load(utf,&module,error,sizeof(error));
    (*env)->ReleaseStringUTFChars(env,path,utf);
    if (!ok) {
        pthread_mutex_lock(&route_lock);
        retained_module_bytes -= routes[slot].bytes;
        active_route_count--;
        memset(&routes[slot], 0, sizeof(routes[slot]));
        pthread_mutex_unlock(&route_lock);
        jni_fail(env,"java/lang/IllegalStateException",error); return 0;
    }
    uint32_t h = module.api->open();
    if (!h || module.api->reserve(h,65536,1048576,1048576) != LP_OK) {
        if (h) module.api->release(h);
        (void)lp_dev_module_unload(&module);
        pthread_mutex_lock(&route_lock);
        retained_module_bytes -= routes[slot].bytes;
        active_route_count--;
        memset(&routes[slot], 0, sizeof(routes[slot]));
        pthread_mutex_unlock(&route_lock);
        jni_fail(env,"java/lang/IllegalStateException","module instance allocation failed"); return 0;
    }
    pthread_mutex_lock(&route_lock);
    routes[slot].module = module;
    routes[slot].handle = h;
    pthread_mutex_unlock(&route_lock);
    return (jint)(LP_JNI_ROUTE_BIT | (gen << LP_JNI_GEN_SHIFT) | slot);
#else
    (void)path;
    jni_fail(env,"java/lang/UnsupportedOperationException","native code loading requires a development host"); return 0;
#endif
}
JNIEXPORT jint JNICALL LP2_JNI_CLASS(release)(JNIEnv *env,jclass cls,jint external) {
    (void)env; (void)cls;
    uint32_t h=(uint32_t)external; const LpDevRuntimeApi *api=jni_runtime(&h);
    int32_t status=api->release(h);
#ifdef LP_NATIVE_DEV
    if(status==LP_OK && ((uint32_t)external & LP_JNI_ROUTE_BIT)) {
        uint32_t raw=((uint32_t)external & ~LP_JNI_ROUTE_BIT);
        uint32_t slot=raw & LP_JNI_SLOT_MASK;
        uint32_t gen=raw >> LP_JNI_GEN_SHIFT;
        LpDevModule to_unload={0};
        pthread_mutex_lock(&route_lock);
        if (slot < LP_JNI_MODULE_LIMIT && routes[slot].in_use && routes[slot].generation == gen) {
            to_unload = routes[slot].module;
            retained_module_bytes -= routes[slot].bytes;
            active_route_count--;
            memset(&routes[slot], 0, sizeof(routes[slot]));
        }
        pthread_mutex_unlock(&route_lock);
        (void)lp_dev_module_unload(&to_unload);
    }
#endif
    return status;
}
JNIEXPORT jbyteArray JNICALL LP2_JNI_CLASS(checkpoint)(JNIEnv *env,jclass cls,jint external) {
    (void)cls;
    uint32_t h=(uint32_t)external; const LpDevRuntimeApi *api=jni_runtime(&h);
    int32_t n=api->hmr_save(h);
    if(n<0 || (uint32_t)n>api->in_cap(h)) {
        jni_fail(env,"java/lang/IllegalStateException","canonical checkpoint unavailable"); return NULL;
    }
    jbyteArray out=(*env)->NewByteArray(env,n);
    if(out && n) (*env)->SetByteArrayRegion(env,out,0,n,(const jbyte *)api->in_buf(h));
    return out;
}
JNIEXPORT jint JNICALL LP2_JNI_CLASS(restore)(JNIEnv *env,jclass cls,jint external,jbyteArray bytes,jlong reload) {
    (void)cls;
    uint32_t h=(uint32_t)external; const LpDevRuntimeApi *api=jni_runtime(&h);
    if(!bytes || reload<1 || reload>UINT32_MAX) return LP_E_BAD_INPUT_LENGTH;
    jsize n=(*env)->GetArrayLength(env,bytes);
    if((uint32_t)n>api->in_cap(h)) return LP_E_BAD_INPUT_LENGTH;
    if(n) (*env)->GetByteArrayRegion(env,bytes,0,n,(jbyte *)api->in_buf(h));
    if((*env)->ExceptionCheck(env)) return LP_E_BAD_INPUT_LENGTH;
    return api->hmr_restore(h,(uint32_t)n,(uint32_t)reload);
}

/* Indices of the int[] meta array returned by dispatch0 (mirrored in Lp2Native.java). */
enum {
    M_STATUS = 0,          /* lp_dispatch return value */
    M_TOKEN_BEFORE,        /* lp_call_token(handle) before the call */
    M_TOKEN,               /* lp_call_token(handle) after the call */
    M_OUT_STATUS_BEFORE,   /* lp_output_status(handle, token) before copying */
    M_OUT_STATUS_AFTER,    /* lp_output_status(handle, token) after copying */
    M_PUBLIC_LEN,          /* lp_public_len(handle, token) */
    M_HELD_LEN,            /* lp_held_len(handle, token) */
    M_LIFECYCLE,           /* lp_lifecycle(handle) after the call */
    M_PUBLIC_PTR_OK,       /* adapter public pointer non-NULL */
    M_HELD_PTR_OK,         /* adapter held pointer non-NULL */
    M_STALE_NEXT_STATUS,   /* lp_output_status(handle, token + 1): must be -9 */
    M_PREV_STATUS,         /* lp_output_status(handle, tokenBefore) after the call: -9 unless tokenBefore==0 */
    M_COUNT
};

#define JNI_INT0(name, expr)                                                                        \
    JNIEXPORT jint JNICALL LP2_JNI_CLASS(name)(JNIEnv * env, jclass cls, jint handle) {                         \
        (void)env;                                                                                  \
        (void)cls; uint32_t local=(uint32_t)handle; const LpDevRuntimeApi *api=jni_runtime(&local); handle=(jint)local;                                                                    \
        return (jint)(expr);                                                                        \
    }

JNIEXPORT jint JNICALL LP2_JNI_CLASS(open)(JNIEnv *env, jclass cls) { (void)env;(void)cls; uint32_t h=lp_open(); if(h && (h>=UINT32_C(0x80000000) || lp_reserve(h,65536,1048576,1048576)!=0)) {lp_release(h);return 0;} return (jint)h; }
JNI_INT0(glueAbi, api->glue_abi())
JNI_INT0(wireSchema, api->wire_schema())
JNI_INT0(ptrBytes, api->ptr_bytes())
JNI_INT0(inCap, api->in_cap(handle))
JNI_INT0(publicCap, api->public_cap(handle))
JNI_INT0(heldCap, api->held_cap(handle))
JNI_INT0(minPublicCap, api->min_public_cap())
JNI_INT0(lifecycle, api->lifecycle(handle))
JNI_INT0(callToken, api->call_token(handle))
JNI_INT0(init, api->init(handle))
JNI_INT0(dispose, api->dispose(handle))

JNIEXPORT jint JNICALL LP2_JNI_CLASS(outputStatus)(JNIEnv *env, jclass cls, jint handle, jint token) {
    uint32_t local=(uint32_t)handle; const LpDevRuntimeApi *api=jni_runtime(&local); handle=(jint)local;
    (void)env;
    (void)cls;
    return (jint)api->output_status(handle, (uint32_t)token);
}

JNIEXPORT jint JNICALL LP2_JNI_CLASS(publicLen)(JNIEnv *env, jclass cls, jint handle, jint token) {
    uint32_t local=(uint32_t)handle; const LpDevRuntimeApi *api=jni_runtime(&local); handle=(jint)local;
    (void)env;
    (void)cls;
    return (jint)api->public_len(handle, (uint32_t)token);
}

/* Native ABI facts for the status line / receipt: {sizeof(void*), adapter input ptr non-NULL}. */
JNIEXPORT jintArray JNICALL LP2_JNI_CLASS(nativeFacts)(JNIEnv *env, jclass cls, jint handle) {
    uint32_t local=(uint32_t)handle; const LpDevRuntimeApi *api=jni_runtime(&local); handle=(jint)local;
    jint facts[2];
    jintArray out;
    (void)cls;
    facts[0] = (jint)sizeof(void *);
    facts[1] = (uint8_t *)api->in_buf(handle) != NULL ? 1 : 0;
    out = (*env)->NewIntArray(env, 2);
    if (out != NULL) (*env)->SetIntArrayRegion(env, out, 0, 2, facts);
    return out;
}

static uint32_t read_public(const LpDevRuntimeApi *api, uint32_t h, uint32_t t, uint8_t *dst, uint32_t cap) {
 uint32_t n=api->public_len(h,t); if(api->output_status(h,t)<0 || n>cap) return UINT32_MAX;
 if(n) memcpy(dst,(void *)api->public_buf(h,t),n);
 return n;
}
static uint32_t read_held(const LpDevRuntimeApi *api, uint32_t h, uint32_t t, uint8_t *dst, uint32_t cap) {
 uint32_t n=api->held_len(h,t); if(api->output_status(h,t)<0 || n>cap) return UINT32_MAX;
 if(n) memcpy(dst,(void *)api->held_buf(h,t),n);
 return n;
}
/* Allocate a Java byte[len] and fill it through the token-checked reader (never a 32-bit offset). */
static jbyteArray read_bytes(const LpDevRuntimeApi *api, JNIEnv *env, uint32_t handle, int held, uint32_t token, uint32_t len, int *ok) {
    jbyteArray out = (*env)->NewByteArray(env, (jsize)len);
    uint32_t got;
    *ok = 0;
    if (out == NULL) return NULL;
    if (len == 0) {
        got = held ? read_held(api, handle, token, NULL, 0) : read_public(api, handle, token, NULL, 0);
    } else {
        jbyte *dst = (*env)->GetPrimitiveArrayCritical(env, out, NULL);
        if (dst == NULL) return NULL;
        got = held ? read_held(api, handle, token, (uint8_t *)dst, len) : read_public(api, handle, token, (uint8_t *)dst, len);
        (*env)->ReleasePrimitiveArrayCritical(env, out, dst, 0);
    }
    *ok = got == len ? 1 : 0;
    return out;
}

/*
 * dispatch0(request, publicCap, heldCap) -> Object[3] { int[M_COUNT] meta, byte[] public, byte[] held }
 * Returns null only when the JVM could not allocate (pending OutOfMemoryError) or the request is
 * longer than the instance-reported input capacity AND larger than the buffer (never copied past it:
 * an over-long request is passed with its true length so the shim's own preflight answers -2).
 */
JNIEXPORT jobjectArray JNICALL LP2_JNI_CLASS(dispatch0)(JNIEnv *env, jclass cls, jint handle, jbyteArray request,
                                                         jint publicCap, jint heldCap) {
    uint32_t local=(uint32_t)handle; const LpDevRuntimeApi *api=jni_runtime(&local); handle=(jint)local;
    jint meta[M_COUNT];
    jsize reqLen;
    uint32_t inCap, tb, tok, pl = 0, hl = 0;
    int32_t st, os_before, os_after;
    int pub_ok, held_ok;
    const uint8_t *pp, *hp;
    jbyteArray pubArr, heldArr;
    jintArray metaArr;
    jobjectArray result;
    jclass objCls;
    (void)cls;

    memset(meta, 0, sizeof meta);
    reqLen = request != NULL ? (*env)->GetArrayLength(env, request) : 0;
    if ((*env)->ExceptionCheck(env)) return NULL;
    tb = api->call_token(handle);
    int32_t reservation = LP_OK;
    uint32_t requested_public = (uint32_t)publicCap, requested_held = (uint32_t)heldCap;
    if ((uint32_t)reqLen > api->in_cap(handle) || requested_public > api->public_cap(handle) || requested_held > api->held_cap(handle)) {
        uint32_t input = (uint32_t)reqLen > api->in_cap(handle) ? (uint32_t)reqLen : api->in_cap(handle);
        uint32_t public = requested_public > api->public_cap(handle) ? requested_public : api->public_cap(handle);
        uint32_t held = requested_held > api->held_cap(handle) ? requested_held : api->held_cap(handle);
        reservation = api->reserve(handle, input, public, held);
    }
    inCap = api->in_cap(handle);
    /* Copy at most the buffer size; the shim refuses longer lengths before touching the buffer. */
    if (reservation == LP_OK && reqLen != 0 && (uint32_t)reqLen <= inCap) {
        (*env)->GetByteArrayRegion(env, request, 0, reqLen, (jbyte *)(uint8_t *)api->in_buf(handle));
        if ((*env)->ExceptionCheck(env)) return NULL;
    }

    st = reservation == LP_OK ? api->dispatch(handle, (uint32_t)reqLen, requested_public, requested_held) : reservation;
    tok = api->call_token(handle);
    os_before = api->output_status(handle, tok);
    pub_ok = 0;
    held_ok = 0;
    if (st == LP_FRAME_REFUSED || st == LP_FRAME_INSTALLED) {
        pl = api->public_len(handle, tok);
        hl = api->held_len(handle, tok);
        pp = (const uint8_t *)api->public_buf(handle, tok);
        hp = (const uint8_t *)api->held_buf(handle, tok);
    } else {
        pp = NULL;
        hp = NULL;
    }
    /* Recorded for the receipt only (0 on a PIC build); never used to read. */
    /* Copy both buffers through lp2_read_public / lp2_read_held before any further LP2 call. */
    if (pp != NULL) {
        pubArr = read_bytes(api, env, handle, 0, tok, pl, &pub_ok);
        heldArr = pubArr != NULL ? read_bytes(api, env, handle, 1, tok, hl, &held_ok) : NULL;
    } else {
        pubArr = (*env)->NewByteArray(env, 0);
        heldArr = pubArr != NULL ? (*env)->NewByteArray(env, 0) : NULL;
        pl = 0;
        hl = 0;
    }
    if (pubArr == NULL || heldArr == NULL) return NULL;
    os_after = api->output_status(handle, tok);

    meta[M_STATUS] = (jint)st;
    meta[M_TOKEN_BEFORE] = (jint)tb;
    meta[M_TOKEN] = (jint)tok;
    meta[M_OUT_STATUS_BEFORE] = (jint)os_before;
    meta[M_OUT_STATUS_AFTER] = (jint)os_after;
    meta[M_PUBLIC_LEN] = (jint)pl;
    meta[M_HELD_LEN] = (jint)hl;
    meta[M_LIFECYCLE] = (jint)api->lifecycle(handle);
    meta[M_PUBLIC_PTR_OK] = (pp != NULL && pub_ok) ? 1 : 0;
    meta[M_HELD_PTR_OK] = (hp != NULL && held_ok) ? 1 : 0;
    meta[M_STALE_NEXT_STATUS] = (jint)api->output_status(handle, tok + 1u);
    meta[M_PREV_STATUS] = tb != 0 ? (jint)api->output_status(handle, tb) : (jint)LP_E_STALE_TOKEN;

    metaArr = (*env)->NewIntArray(env, M_COUNT);
    if (metaArr == NULL) return NULL;
    (*env)->SetIntArrayRegion(env, metaArr, 0, M_COUNT, meta);
    objCls = (*env)->FindClass(env, "java/lang/Object");
    if (objCls == NULL) return NULL;
    result = (*env)->NewObjectArray(env, 3, objCls, NULL);
    if (result == NULL) return NULL;
    (*env)->SetObjectArrayElement(env, result, 0, metaArr);
    (*env)->SetObjectArrayElement(env, result, 1, pubArr);
    (*env)->SetObjectArrayElement(env, result, 2, heldArr);
    return result;
}
