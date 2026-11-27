#if defined(__linux__) && !defined(_GNU_SOURCE)
#define _GNU_SOURCE 1
#endif
#define LP_INTERNAL_SHIM 1

#ifndef LP_ROOT_INIT
#error "bind -DLP_ROOT_INIT=initialize_<RootModule> (e.g. initialize_Entry2BringupRoot)"
#endif
#ifndef LP_ROOT_CREATE
#define LP_ROOT_CREATE lakeport_create
#endif
#ifndef LP_ROOT_STEP
#define LP_ROOT_STEP lakeport_step
#endif

#include <stddef.h>
#include <stdint.h>
#include <string.h>
#include <stdlib.h>

#if defined(__EMSCRIPTEN__)
#if defined(__EMSCRIPTEN_PTHREADS__) || defined(__EMSCRIPTEN_WASM_WORKERS__) || defined(__EMSCRIPTEN_SHARED_MEMORY__)
#error "lakeport_runtime.c does not support threaded or shared-memory Emscripten builds (__EMSCRIPTEN_PTHREADS__ / __EMSCRIPTEN_WASM_WORKERS__ / __EMSCRIPTEN_SHARED_MEMORY__); Lakeport selects the threadless compiled Lean Wasm route"
#endif
/* Threadless Emscripten Wasm: single execution thread, no shared memory. */
typedef int lp_mutex_t;
typedef int lp_cond_t;
#define LP_MUTEX_INIT 0
#define LP_COND_INIT 0
static inline void lp_mutex_init(lp_mutex_t *m) { *m = 0; }
static inline void lp_mutex_destroy(lp_mutex_t *m) { (void)m; }
static inline void lp_mutex_lock(lp_mutex_t *m) { (void)m; }
static inline void lp_mutex_unlock(lp_mutex_t *m) { (void)m; }
static inline void lp_cond_wait(lp_cond_t *c, lp_mutex_t *m) { (void)c; (void)m; }
static inline void lp_cond_broadcast(lp_cond_t *c) { (void)c; }
#elif defined(_WIN32)
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>
typedef SRWLOCK lp_mutex_t;
typedef CONDITION_VARIABLE lp_cond_t;
#define LP_MUTEX_INIT SRWLOCK_INIT
#define LP_COND_INIT CONDITION_VARIABLE_INIT
static inline void lp_mutex_init(lp_mutex_t *m) { InitializeSRWLock(m); }
static inline void lp_mutex_destroy(lp_mutex_t *m) { (void)m; }
static inline void lp_mutex_lock(lp_mutex_t *m) { AcquireSRWLockExclusive(m); }
static inline void lp_mutex_unlock(lp_mutex_t *m) { ReleaseSRWLockExclusive(m); }
static inline void lp_cond_wait(lp_cond_t *c, lp_mutex_t *m) { SleepConditionVariableSRW(c, m, INFINITE, 0); }
static inline void lp_cond_broadcast(lp_cond_t *c) { WakeAllConditionVariable(c); }
#else
#include <pthread.h>
typedef pthread_mutex_t lp_mutex_t;
typedef pthread_cond_t lp_cond_t;
#define LP_MUTEX_INIT PTHREAD_MUTEX_INITIALIZER
#define LP_COND_INIT PTHREAD_COND_INITIALIZER
static inline void lp_mutex_init(lp_mutex_t *m) { pthread_mutex_init(m, NULL); }
static inline void lp_mutex_destroy(lp_mutex_t *m) { pthread_mutex_destroy(m); }
static inline void lp_mutex_lock(lp_mutex_t *m) { pthread_mutex_lock(m); }
static inline void lp_mutex_unlock(lp_mutex_t *m) { pthread_mutex_unlock(m); }
static inline void lp_cond_wait(lp_cond_t *c, lp_mutex_t *m) { pthread_cond_wait(c, m); }
static inline void lp_cond_broadcast(lp_cond_t *c) { pthread_cond_broadcast(c); }
#endif

#if !defined(__STDC_NO_ATOMICS__) && !defined(_MSC_VER)
#include <stdatomic.h>
typedef _Atomic int lp_atomic_int;
static inline int lp_atomic_load_int(lp_atomic_int *p) { return atomic_load_explicit(p, memory_order_acquire); }
static inline void lp_atomic_store_int(lp_atomic_int *p, int v) { atomic_store_explicit(p, v, memory_order_release); }
#elif defined(_WIN32)
/* Win32 InterlockedCompareExchange / InterlockedExchange provide full memory barriers
 * (seq_cst, strictly satisfying acquire/release) across x86, x64, and ARM64 under MSVC
 * and non-C11-atomics Windows toolchains. */
typedef volatile LONG lp_atomic_int;
static inline int lp_atomic_load_int(lp_atomic_int *p) { return (int)InterlockedCompareExchange(p, 0, 0); }
static inline void lp_atomic_store_int(lp_atomic_int *p, int v) { (void)InterlockedExchange(p, (LONG)v); }
#elif defined(__ATOMIC_ACQUIRE) && defined(__ATOMIC_RELEASE)
typedef int lp_atomic_int;
static inline int lp_atomic_load_int(const lp_atomic_int *p) { return __atomic_load_n(p, __ATOMIC_ACQUIRE); }
static inline void lp_atomic_store_int(lp_atomic_int *p, int v) { __atomic_store_n(p, v, __ATOMIC_RELEASE); }
#else
#error "lakeport_runtime.c requires C11 <stdatomic.h>, Win32 Interlocked atomics, or compiler __atomic builtins; non-atomic volatile fallback is forbidden"
#endif

#include "lakeport.h"
#if defined(__EMSCRIPTEN__) || defined(LP_WEB_HOST)
#define LP_HAS_WEB_HOST 1
#include "../../lakeport-host/native/web_host.h"
#include "../../lakeport-host/native/web_codec_values.h"
struct RuntimeCodec;
static void codec_destroy(struct RuntimeCodec *);
#endif

#ifdef __EMSCRIPTEN__
#include <emscripten/emscripten.h>
#define LP_EXPORT EMSCRIPTEN_KEEPALIVE
#else
#define LP_EXPORT
#endif

/* Root symbols when rebound away from the lp2.h defaults (identical prototypes). */
lean_object *LP_ROOT_CREATE(lean_object *unit);
lean_object *LP_ROOT_STEP(lean_object *ctx, lean_object *req, uint32_t publicCap,
                           uint32_t heldCap);
/* Runtime entry points not declared by lean.h (lean_set_exit_on_panic and
 * lean_io_mark_end_initialization are). */
void lean_initialize_runtime_module(void);
#if !defined(__EMSCRIPTEN__)
void lean_initialize_thread(void);
void lean_finalize_thread(void);

/* Foreign-thread Lean runtime lifecycle & mimalloc TLS teardown serialization:
 *  - Every non-Wasm thread entering Lean calls lean_initialize_thread() once (populating
 *    Lean's TLS small-object heap cache) and lean_finalize_thread() on thread exit.
 *  - libleanshared is built without ThreadSanitizer instrumentation, so mimalloc's internal
 *    C++ std::atomic metadata slot handoff between _mi_meta_free (in mi_pthread_done on
 *    thread exit) and _mi_theap_init (in lean_initialize_thread on a sibling thread) is
 *    invisible to TSan unless ordered via an instrumented mutex.
 *  - On glibc/Linux pthreads, __call_tls_dtors (__cxa_thread_atexit_impl) runs immediately
 *    before __nptl_deallocate_tsd (which runs libleanshared's key-0 mi_pthread_done and then
 *    lp_lean_tsd_post_dtor), allowing g_lean_thread_lock to bracket both
 *    lean_finalize_thread() and mi_pthread_done() with zero TSan suppressions. */
static lp_mutex_t g_lean_thread_lock = LP_MUTEX_INIT;
#if defined(_WIN32)
static INIT_ONCE g_lean_fls_once = INIT_ONCE_STATIC_INIT;
static DWORD g_lean_fls_slot = FLS_OUT_OF_INDEXES;
static __declspec(thread) int g_tls_lean_ready = 0;

static VOID WINAPI lp_lean_fls_dtor(PVOID val) {
    if (!val) return;
    lp_mutex_lock(&g_lean_thread_lock);
    lean_finalize_thread();
    lp_mutex_unlock(&g_lean_thread_lock);
}

static BOOL CALLBACK lp_lean_fls_init_cb(PINIT_ONCE once, PVOID param, PVOID *ctx) {
    (void)once; (void)param; (void)ctx;
    g_lean_fls_slot = FlsAlloc(lp_lean_fls_dtor);
    return TRUE;
}

static void lp_lean_thread_register_current_locked(int call_init_thread) {
    if (g_tls_lean_ready) return;
    InitOnceExecuteOnce(&g_lean_fls_once, lp_lean_fls_init_cb, NULL, NULL);
    if (call_init_thread) lean_initialize_thread();
    g_tls_lean_ready = 1;
    if (g_lean_fls_slot != FLS_OUT_OF_INDEXES) FlsSetValue(g_lean_fls_slot, (PVOID)1);
}

static inline void lp_lean_thread_ensure(void) {
    if (g_tls_lean_ready) return;
    lp_mutex_lock(&g_lean_thread_lock);
    lp_lean_thread_register_current_locked(1);
    lp_mutex_unlock(&g_lean_thread_lock);
}
#else
#if defined(__GLIBC__) && defined(__linux__)
#include <sys/syscall.h>
#include <unistd.h>
extern int __cxa_thread_atexit_impl(void (*dtor)(void *), void *obj, void *dso_symbol);
extern void *__dso_handle __attribute__((weak));
#endif
static pthread_once_t g_lean_tsd_once = PTHREAD_ONCE_INIT;
static pthread_key_t g_lean_post_key;
static int g_lean_post_key_ok = 0;
static _Thread_local int g_tls_lean_ready = 0;
static _Thread_local int g_tls_holding_thread_lock = 0;

static void lp_lean_tsd_post_dtor(void *val) {
    (void)val;
    if (g_tls_holding_thread_lock) {
        g_tls_holding_thread_lock = 0;
        lp_mutex_unlock(&g_lean_thread_lock);
    } else {
        lp_mutex_lock(&g_lean_thread_lock);
        lean_finalize_thread();
        lp_mutex_unlock(&g_lean_thread_lock);
    }
}

#if defined(__GLIBC__) && defined(__linux__)
static void lp_lean_tls_pre_dtor(void *arg) {
    (void)arg;
    if (g_lean_post_key_ok && pthread_getspecific(g_lean_post_key) != NULL) {
        lp_mutex_lock(&g_lean_thread_lock);
        lean_finalize_thread();
        if ((pid_t)syscall(SYS_gettid) == getpid()) {
            pthread_setspecific(g_lean_post_key, NULL);
            lp_mutex_unlock(&g_lean_thread_lock);
        } else {
            g_tls_holding_thread_lock = 1;
        }
    }
}
#endif

static void lp_lean_tsd_init_once(void) {
    if (pthread_key_create(&g_lean_post_key, lp_lean_tsd_post_dtor) == 0) {
        g_lean_post_key_ok = 1;
    }
}

static void lp_lean_thread_register_current_locked(int call_init_thread) {
    if (g_tls_lean_ready) return;
    pthread_once(&g_lean_tsd_once, lp_lean_tsd_init_once);
    if (call_init_thread) lean_initialize_thread();
    g_tls_lean_ready = 1;
    if (g_lean_post_key_ok) {
        pthread_setspecific(g_lean_post_key, (void *)1);
#if defined(__GLIBC__) && defined(__linux__)
        __cxa_thread_atexit_impl(lp_lean_tls_pre_dtor, NULL, &__dso_handle);
#endif
    }
}

static inline void lp_lean_thread_ensure(void) {
    if (g_tls_lean_ready) return;
    lp_mutex_lock(&g_lean_thread_lock);
    lp_lean_thread_register_current_locked(1);
    lp_mutex_unlock(&g_lean_thread_lock);
}
#endif
#else
static inline void lp_lean_thread_register_current_locked(int call_init_thread) { (void)call_init_thread; }
static inline void lp_lean_thread_ensure(void) {}
#endif

#define LP_REFUSAL_FRAME_BYTES 56u
typedef struct Instance {
 lp_mutex_t lock;
 uint32_t id, lifecycle, token, packet_token, pub_len, held_len;
 uint32_t input_cap, public_cap, held_cap;
 int32_t sticky_init_status, packet_status;
 lp_atomic_int busy;
 uint32_t refs;
 int unlinking;
 lean_object *context;
 lean_object **abandoned;
 size_t abandoned_len, abandoned_cap;
 uint8_t *input_buf, *pub_buf, *held_buf;
 size_t pub_dirty, held_dirty;
#ifdef LP_HAS_WEB_HOST
 struct RuntimeCodec *codec;
 LpWebHost *web;
 uint32_t web_token;
 LpEpoch web_epoch;
 uint32_t web_seq;
 bool web_request_valid;
 uint32_t json_nonce;
 LpByteBuf json;
#endif
 struct Instance *next;
} Instance;
static lp_mutex_t g_registry_lock = LP_MUTEX_INIT;
static lp_mutex_t g_module_lock = LP_MUTEX_INIT;
static lp_cond_t g_module_cond = LP_COND_INIT;
static Instance *registry;
static uint32_t last_id;
static int module_state; /* 0 = uninit, 1 = ready, -1 = failed, 2 = initializing */

static void lp_destroy_instance(Instance *s) {
 if (!s) return;
 if ((s->context != NULL && !lean_is_scalar(s->context)) || s->abandoned_len > 0) {
  lp_lean_thread_ensure();
 }
 if (s->context != NULL && !lean_is_scalar(s->context)) {
  lean_dec(s->context);
  s->context = NULL;
 }
 for (size_t i = 0; i < s->abandoned_len; i++) {
  lean_object *obj = s->abandoned[i];
  if (obj != NULL && !lean_is_scalar(obj)) lean_dec(obj);
 }
 free(s->abandoned);
 s->abandoned = NULL;
 s->abandoned_len = 0;
 s->abandoned_cap = 0;
#ifdef LP_HAS_WEB_HOST
 codec_destroy(s->codec); s->codec = NULL;
 lp_web_host_free(s->web); s->web = NULL;
 lp_buf_free(&s->json);
#endif
 free(s->input_buf);
 free(s->pub_buf);
 free(s->held_buf);
 lp_mutex_destroy(&s->lock);
 free(s);
}

static Instance *lp_acquire(uint32_t id) {
 lp_mutex_lock(&g_registry_lock);
 Instance *found = NULL;
 for (Instance *s = registry; s; s = s->next) {
  if (s->id == id) {
   s->refs++;
   found = s;
   break;
  }
 }
 lp_mutex_unlock(&g_registry_lock);
 return found;
}

static void lp_unpin(Instance *s) {
 if (!s) return;
 int should_destroy = 0;
 lp_mutex_lock(&g_registry_lock);
 if (s->refs > 0 && --s->refs == 0) should_destroy = 1;
 lp_mutex_unlock(&g_registry_lock);
 if (should_destroy) lp_destroy_instance(s);
}

LP_EXPORT uint32_t lp_open(void) {
 Instance *s = calloc(1, sizeof(*s));
 if (!s) return 0;
 lp_mutex_init(&s->lock);
 lp_atomic_store_int(&s->busy, 0);
 s->refs = 1;
 lp_mutex_lock(&g_registry_lock);
 if (last_id == UINT32_MAX) {
  lp_mutex_unlock(&g_registry_lock);
  lp_mutex_destroy(&s->lock);
  free(s);
  return 0;
 }
 s->id = ++last_id;
 s->next = registry;
 registry = s;
 uint32_t id = s->id;
 lp_mutex_unlock(&g_registry_lock);
 return id;
}
/* ---- Optional test hooks (compiled out unless -DLP_TEST_HOOKS) --------------------------- */
#ifdef LP_TEST_HOOKS
/* Test-only reentry sites (scratch binaries only; never part of a production build). */
#define LP_SITE_INIT_AFTER_ROOT_INIT 1u
#define LP_SITE_INIT_AFTER_CREATE 2u
#define LP_SITE_DISPATCH_PRE_STEP 3u
#define LP_SITE_DISPATCH_POST_STEP 4u
#define LP_SITE_DISPATCH_POST_COPY 5u
#define LP_SITE_DISPATCH_PRE_PUBLISH 6u
#define LP_SITE_DISPOSE_AFTER_RELEASE 7u
typedef void (*lp_test_hook_fn)(uint32_t site);
void lp_test_set_hook(lp_test_hook_fn fn);
void lp_test_set_kind_override(int32_t kind);
void lp_test_set_token(uint32_t handle, uint32_t token);
static lp_test_hook_fn g_test_hook = NULL;
static int32_t g_test_kind_override = -1;
static int32_t g_reserve_fail_after = -1;
LP_EXPORT void lp_test_fail_reserve_after(int32_t successful_allocations) { g_reserve_fail_after = successful_allocations; }
LP_EXPORT void lp_test_set_hook(lp_test_hook_fn fn) { g_test_hook = fn; }
LP_EXPORT void lp_test_set_kind_override(int32_t kind) { g_test_kind_override = kind; }
LP_EXPORT void lp_test_set_token(uint32_t handle, uint32_t token) {
 Instance *s = lp_acquire(handle);
 if (!s) return;
 lp_mutex_lock(&s->lock);
 s->token = token;
 lp_mutex_unlock(&s->lock);
 lp_unpin(s);
}
#define LP_HOOK(site)                                                                              \
    do {                                                                                            \
        if (g_test_hook != NULL) g_test_hook(site);                                                 \
    } while (0)
#else
#define LP_HOOK(site) ((void)0)
#endif

/* ---- Internal helpers (caller holds s->lock) ----------------------------------------------- */
static void lp_invalidate_outputs_locked(Instance *s) {
#ifdef LP_HAS_WEB_HOST
    lp_buf_free(&s->json);
#endif
    s->packet_token = 0;
    s->packet_status = 0;
    s->pub_len = 0;
    s->held_len = 0;
    if (s->pub_dirty != 0) memset(s->pub_buf, 0, s->pub_dirty);
    if (s->held_dirty != 0) memset(s->held_buf, 0, s->held_dirty);
    s->pub_dirty = 0;
    s->held_dirty = 0;
}

static void lp_retire_locked(Instance *s) {
#ifdef LP_HAS_WEB_HOST
    codec_destroy(s->codec); s->codec = NULL;
    lp_web_host_free(s->web); s->web = NULL; s->web_token = 0;
    lp_buf_free(&s->json);
#endif
    s->lifecycle = LP_RETIRED;
    lp_invalidate_outputs_locked(s);
}

static void lp_abandon_one_locked(Instance *s, lean_object *obj) {
    if (obj == NULL || lean_is_scalar(obj)) return;
    if (s->abandoned_len == s->abandoned_cap) {
        size_t next_cap = s->abandoned_cap ? s->abandoned_cap * 2 : 8;
        if (next_cap > SIZE_MAX / sizeof(lean_object *)) return;
        lean_object **next_arr = (lean_object **)realloc(s->abandoned, next_cap * sizeof(lean_object *));
        if (!next_arr) return;
        s->abandoned = next_arr;
        s->abandoned_cap = next_cap;
    }
    s->abandoned[s->abandoned_len++] = obj;
}

static void lp_abandon_locked(Instance *s, lean_object *a, lean_object *b) {
    /* Park references for deterministic reclamation in lp_release once the retired call frame unwinds. */
    lp_abandon_one_locked(s, a);
    lp_abandon_one_locked(s, b);
}

/* Reentry while busy: retire the instance; the outer frame observes it at its next guard. */
static int32_t lp_reentered_locked(Instance *s) {
    lp_retire_locked(s);
    return LP_E_RETIRED;
}

static int lp_retired_mid_call_locked(Instance *s) { return s->lifecycle == LP_RETIRED; }

/* Abandon-and-return path for a retirement observed mid-dispatch (outer frame, holds s->lock). */
static int32_t lp_dispatch_retired_locked(Instance *s, lean_object *a, lean_object *b) {
    lp_abandon_locked(s, a, b);
    lp_invalidate_outputs_locked(s);
    lp_atomic_store_int(&s->busy, 0);
    return LP_E_RETIRED;
}

/* Contract violation: abandon references, sticky RETIRED (holds s->lock). */
static int32_t lp_dispatch_contract_locked(Instance *s, lean_object *stepped) {
    lp_abandon_locked(s, stepped, NULL);
    lp_retire_locked(s);
    lp_atomic_store_int(&s->busy, 0);
    return LP_E_CONTRACT;
}

static int lp_valid_byte_array(lean_object *a) {
    return a != NULL && !lean_is_scalar(a) && lean_ptr_tag(a) == LeanScalarArray &&
           lean_sarray_elem_size(a) == 1 && lean_sarray_size(a) <= lean_sarray_capacity(a);
}

/* ---- Metadata (heap-free, callback-free, any lifecycle) ------------------------------------ */
LP_EXPORT uint32_t lp_glue_abi(void) { return LP_GLUE_ABI; }
LP_EXPORT uint32_t lp_wire_schema(void) { return LP_WIRE_SCHEMA; }
LP_EXPORT uint32_t lp_ptr_bytes(void) { return (uint32_t)sizeof(void *); }
LP_EXPORT uint32_t lp_in_cap(uint32_t handle) {
 Instance *s = lp_acquire(handle); if (!s) return 0;
 lp_mutex_lock(&s->lock); uint32_t v = s->input_cap; lp_mutex_unlock(&s->lock);
 lp_unpin(s); return v;
}
LP_EXPORT uint32_t lp_public_cap(uint32_t handle) {
 Instance *s = lp_acquire(handle); if (!s) return 0;
 lp_mutex_lock(&s->lock); uint32_t v = s->public_cap; lp_mutex_unlock(&s->lock);
 lp_unpin(s); return v;
}
LP_EXPORT uint32_t lp_held_cap(uint32_t handle) {
 Instance *s = lp_acquire(handle); if (!s) return 0;
 lp_mutex_lock(&s->lock); uint32_t v = s->held_cap; lp_mutex_unlock(&s->lock);
 lp_unpin(s); return v;
}
LP_EXPORT uint32_t lp_min_public_cap(void) { return LP_MIN_PUBLIC_CAP; }

LP_EXPORT uintptr_t lp_in_buf(uint32_t handle) {
 Instance *s = lp_acquire(handle); if (!s) return 0;
 lp_mutex_lock(&s->lock); uintptr_t v = s->unlinking ? 0u : (uintptr_t)s->input_buf; lp_mutex_unlock(&s->lock);
 lp_unpin(s); return v;
}
/* There is no BUSY state: observing the lifecycle while busy retires the instance. */
LP_EXPORT uint32_t lp_lifecycle(uint32_t handle) {
 Instance *s = lp_acquire(handle); if (!s) return 0;
 lp_mutex_lock(&s->lock);
 if (lp_atomic_load_int(&s->busy)) (void)lp_reentered_locked(s);
 uint32_t v = s->lifecycle;
 lp_mutex_unlock(&s->lock);
 lp_unpin(s);
 return v;
}

LP_EXPORT uint32_t lp_call_token(uint32_t handle) {
 Instance *s = lp_acquire(handle); if (!s) return 0;
 lp_mutex_lock(&s->lock); uint32_t v = s->token; lp_mutex_unlock(&s->lock);
 lp_unpin(s); return v;
}

/* ---- Init (single shot) -------------------------------------------------------------------- */
static int32_t lp_init_fail_locked(Instance *s, int32_t status) {
    if (lp_retired_mid_call_locked(s)) {
        lp_atomic_store_int(&s->busy, 0);
        return LP_E_RETIRED;
    }
#ifdef LP_HAS_WEB_HOST
    codec_destroy(s->codec); s->codec = NULL;
#endif
    s->sticky_init_status = status;
    s->lifecycle = LP_INIT_FAILED;
    lp_atomic_store_int(&s->busy, 0);
    return status;
}

LP_EXPORT int32_t lp_init(uint32_t handle) {
    Instance *s = lp_acquire(handle);
    if (!s) return LP_E_INVALID_HANDLE;
    lean_object *res;
    lean_object *created;
    lean_object *ctx;
    unsigned tag;
    int need_module_init = 0;

    lp_mutex_lock(&s->lock);
    if (s->unlinking) {
        lp_mutex_unlock(&s->lock);
        lp_unpin(s);
        return LP_E_INVALID_HANDLE;
    }
    if (lp_atomic_load_int(&s->busy)) {
        int32_t r = lp_reentered_locked(s);
        lp_mutex_unlock(&s->lock);
        lp_unpin(s);
        return r;
    }
    switch (s->lifecycle) {
    case LP_UNINIT: break;
    case LP_READY: lp_mutex_unlock(&s->lock); lp_unpin(s); return LP_E_ALREADY_READY;
    case LP_INIT_FAILED: {
        int32_t st = s->sticky_init_status;
        lp_mutex_unlock(&s->lock);
        lp_unpin(s);
        return st;
    }
    case LP_DISPOSED: lp_mutex_unlock(&s->lock); lp_unpin(s); return LP_E_DISPOSED;
    default: lp_mutex_unlock(&s->lock); lp_unpin(s); return LP_E_RETIRED;
    }

    lp_atomic_store_int(&s->busy, 1);
    lp_invalidate_outputs_locked(s);
    lp_mutex_unlock(&s->lock);

    lp_mutex_lock(&g_module_lock);
    while (module_state == 2) lp_cond_wait(&g_module_cond, &g_module_lock);
    if (module_state < 0) {
        lp_mutex_unlock(&g_module_lock);
        lp_mutex_lock(&s->lock);
        int32_t st = lp_init_fail_locked(s, LP_E_INIT_FAILED);
        lp_mutex_unlock(&s->lock);
        lp_unpin(s);
        return st;
    }
    if (module_state == 0) {
        module_state = 2;
        need_module_init = 1;
    }
    lp_mutex_unlock(&g_module_lock);

    if (need_module_init) {
#if !defined(__EMSCRIPTEN__)
        lp_mutex_lock(&g_lean_thread_lock);
#endif
        lean_initialize_runtime_module();
        lp_lean_thread_register_current_locked(1);
#if !defined(__EMSCRIPTEN__)
        lp_mutex_unlock(&g_lean_thread_lock);
#endif
        lean_set_exit_on_panic(true); /* before the root initializer: no default-value continuation */
        res = LP_ROOT_INIT(1);
        LP_HOOK(LP_SITE_INIT_AFTER_ROOT_INIT);
        lp_mutex_lock(&s->lock);
        if (lp_retired_mid_call_locked(s)) {
            lp_abandon_locked(s, res, NULL);
            lp_atomic_store_int(&s->busy, 0);
            lp_mutex_unlock(&s->lock);
            lp_mutex_lock(&g_module_lock);
            module_state = -1;
            lp_cond_broadcast(&g_module_cond);
            lp_mutex_unlock(&g_module_lock);
            lp_unpin(s);
            return LP_E_RETIRED;
        }
        lp_mutex_unlock(&s->lock);
        if (lean_io_result_is_error(res)) {
            /* Never retried: the generated initializer latches _G_initialized before its imports. The
             * error is not printed (initializer errors never go to JS stdout). */
            lean_dec(res);
            lp_mutex_lock(&g_module_lock);
            module_state = -1;
            lp_cond_broadcast(&g_module_cond);
            lp_mutex_unlock(&g_module_lock);
            lp_mutex_lock(&s->lock);
            int32_t st = lp_init_fail_locked(s, LP_E_INIT_FAILED);
            lp_mutex_unlock(&s->lock);
            lp_unpin(s);
            return st;
        }
        lean_dec(res);
        lean_io_mark_end_initialization();
        lp_mutex_lock(&g_module_lock);
        module_state = 1;
        lp_cond_broadcast(&g_module_cond);
        lp_mutex_unlock(&g_module_lock);
    }

    lp_lean_thread_ensure();
    created = LP_ROOT_CREATE(lean_box(0));
    LP_HOOK(LP_SITE_INIT_AFTER_CREATE);
    lp_mutex_lock(&s->lock);
    if (lp_retired_mid_call_locked(s)) {
        lp_abandon_locked(s, created, NULL);
        lp_atomic_store_int(&s->busy, 0);
        lp_mutex_unlock(&s->lock);
        lp_unpin(s);
        return LP_E_RETIRED;
    }
    if (created == NULL || lean_is_scalar(created) || !lean_is_ctor(created) || lean_ctor_num_objs(created) != 1 ||
        lean_object_byte_size(created) < sizeof(lean_ctor_object) + sizeof(void *)) {
        lp_abandon_locked(s, created, NULL);
        lp_retire_locked(s);
        lp_atomic_store_int(&s->busy, 0);
        lp_mutex_unlock(&s->lock);
        lp_unpin(s);
        return LP_E_CONTRACT;
    }
    tag = lean_ptr_tag(created);
    if (tag == LP_EXCEPT_ERROR_TAG) {
        lean_object *stage = lean_ctor_get(created, 0);
        int32_t status;
        if (!lean_is_scalar(stage)) {
            lp_abandon_locked(s, created, NULL);
            lp_retire_locked(s);
            lp_atomic_store_int(&s->busy, 0);
            lp_mutex_unlock(&s->lock);
            lp_unpin(s);
            return LP_E_CONTRACT;
        }
        switch (lean_unbox(stage)) {
        case LP_STAGE_MOUNT: status = LP_E_CONTEXT_MOUNT; break;
        case LP_STAGE_GENESIS: status = LP_E_CONTEXT_GENESIS; break;
        default:
            lp_abandon_locked(s, created, NULL);
            lp_retire_locked(s);
            lp_atomic_store_int(&s->busy, 0);
            lp_mutex_unlock(&s->lock);
            lp_unpin(s);
            return LP_E_CONTRACT;
        }
        lp_mutex_unlock(&s->lock);
        lean_dec(created);
        lp_mutex_lock(&s->lock);
        int32_t st = lp_init_fail_locked(s, status);
        lp_mutex_unlock(&s->lock);
        lp_unpin(s);
        return st;
    }
    if (tag != LP_EXCEPT_OK_TAG) {
        lp_abandon_locked(s, created, NULL);
        lp_retire_locked(s);
        lp_atomic_store_int(&s->busy, 0);
        lp_mutex_unlock(&s->lock);
        lp_unpin(s);
        return LP_E_CONTRACT;
    }
    ctx = lean_ctor_get(created, 0);
    if (ctx == NULL || lean_is_scalar(ctx)) {
        lp_abandon_locked(s, created, NULL);
        lp_retire_locked(s);
        lp_atomic_store_int(&s->busy, 0);
        lp_mutex_unlock(&s->lock);
        lp_unpin(s);
        return LP_E_CONTRACT;
    }
    lp_mutex_unlock(&s->lock);
    lean_inc(ctx);     /* borrow under the live parent, then own */
    lean_dec(created); /* release the Except once (benign no-op if persistent) */
    lp_mutex_lock(&s->lock);
    s->context = ctx;
    s->token = 0;
    if (!lp_retired_mid_call_locked(s)) s->lifecycle = LP_READY;
    lp_atomic_store_int(&s->busy, 0);
    int32_t init_res = lp_retired_mid_call_locked(s) ? LP_E_RETIRED : LP_OK;
    lp_mutex_unlock(&s->lock);
    lp_unpin(s);
    return init_res;
}

/* ---- Dispose ------------------------------------------------------------------------------- */
LP_EXPORT int32_t lp_dispose(uint32_t handle) {
    Instance *s = lp_acquire(handle);
    if (!s) return LP_E_INVALID_HANDLE;
    lean_object *ctx;
    lp_mutex_lock(&s->lock);
    if (lp_atomic_load_int(&s->busy)) {
        int32_t r = lp_reentered_locked(s);
        lp_mutex_unlock(&s->lock);
        lp_unpin(s);
        return r;
    }
    switch (s->lifecycle) {
    case LP_READY: break;
    case LP_UNINIT: lp_mutex_unlock(&s->lock); lp_unpin(s); return LP_E_NOT_READY;
    case LP_INIT_FAILED: {
        int32_t st = s->sticky_init_status;
        lp_mutex_unlock(&s->lock);
        lp_unpin(s);
        return st;
    }
    case LP_DISPOSED: lp_mutex_unlock(&s->lock); lp_unpin(s); return LP_E_DISPOSED;
    default: lp_mutex_unlock(&s->lock); lp_unpin(s); return LP_E_RETIRED;
    }
    lp_atomic_store_int(&s->busy, 1);
    lp_invalidate_outputs_locked(s); /* outputs invalid before the held context is released */
#ifdef LP_HAS_WEB_HOST
    codec_destroy(s->codec); s->codec = NULL;
    lp_web_host_free(s->web); s->web = NULL; s->web_token = 0;
    lp_buf_free(&s->json);
#endif
    ctx = s->context;
    s->context = NULL;
    lp_mutex_unlock(&s->lock);

    if (ctx != NULL && !lean_is_scalar(ctx)) {
        lp_lean_thread_ensure();
        lean_dec(ctx);
    }
    LP_HOOK(LP_SITE_DISPOSE_AFTER_RELEASE);

    lp_mutex_lock(&s->lock);
    if (lp_retired_mid_call_locked(s)) {
        lp_atomic_store_int(&s->busy, 0);
        lp_mutex_unlock(&s->lock);
        lp_unpin(s);
        return LP_E_RETIRED;
    }
    s->lifecycle = LP_DISPOSED;
    lp_atomic_store_int(&s->busy, 0);
    lp_mutex_unlock(&s->lock);
    lp_unpin(s);
    return LP_OK;
}

/* ---- Dispatch ------------------------------------------------------------------------------ */
LP_EXPORT int32_t lp_dispatch(uint32_t handle, uint32_t inputLength, uint32_t publicCap, uint32_t heldCap) {
    Instance *s = lp_acquire(handle);
    if (!s) return LP_E_INVALID_HANDLE;
    lean_object *req;
    lean_object *ctx;
    lean_object *stepped;
    lean_object *next;
    lean_object *pub;
    lean_object *held;
    unsigned kind;
    size_t pub_size;
    size_t held_size;
    int32_t status;

    lp_mutex_lock(&s->lock);
    if (lp_atomic_load_int(&s->busy)) {
        int32_t r = lp_reentered_locked(s);
        lp_mutex_unlock(&s->lock);
        lp_unpin(s);
        return r;
    }
    switch (s->lifecycle) {
    case LP_READY: break;
    case LP_UNINIT: lp_mutex_unlock(&s->lock); lp_unpin(s); return LP_E_NOT_READY;
    case LP_INIT_FAILED: {
        int32_t st = s->sticky_init_status;
        lp_mutex_unlock(&s->lock);
        lp_unpin(s);
        return st;
    }
    case LP_DISPOSED: lp_mutex_unlock(&s->lock); lp_unpin(s); return LP_E_DISPOSED;
    default: lp_mutex_unlock(&s->lock); lp_unpin(s); return LP_E_RETIRED;
    }

    /* Passed the busy guard in READY: invalidate the previous packet, zero previously published
     * ranges and advance the token BEFORE preflight and before any Lean operation. */
    lp_atomic_store_int(&s->busy, 1);
    lp_invalidate_outputs_locked(s);
    if (s->token == UINT32_MAX) { /* never wraps: retire once with -10, later calls get -7 */
        lp_retire_locked(s);
        lp_atomic_store_int(&s->busy, 0);
        lp_mutex_unlock(&s->lock);
        lp_unpin(s);
        return LP_E_TOKEN_EXHAUSTED;
    }
    s->token += 1u;

    /* Root.allowed_of_runtime_preflight_u32: no Lean allocation/refcount before preflight. */
    if (inputLength > s->input_cap) {
        lp_atomic_store_int(&s->busy, 0);
        lp_mutex_unlock(&s->lock);
        lp_unpin(s);
        return LP_E_BAD_INPUT_LENGTH;
    }
    if (publicCap < LP_MIN_PUBLIC_CAP || publicCap > s->public_cap ||
        publicCap > LP_MAX_FRAME_BYTES || heldCap > LP_MAX_FRAME_BYTES || heldCap > s->held_cap) {
        lp_atomic_store_int(&s->busy, 0);
        lp_mutex_unlock(&s->lock);
        lp_unpin(s);
        return LP_E_BAD_CAPS;
    }

#ifdef LP_HAS_WEB_HOST
    s->web_request_valid = false;
    LpRawFrame web_request = {0};
    if (lp_raw_decode(s->input_buf, inputLength, &web_request, NULL, 0)) {
      if (web_request.schema_version == LP_SCHEMA_VERSION && web_request.record_count == 1 && web_request.records[0].num_count >= 4) {
        uint32_t *n = web_request.records[0].numbers;
        s->web_epoch = (LpEpoch){n[0], n[1], n[2]}; s->web_seq = n[3]; s->web_request_valid = true;
      }
      lp_raw_frame_free(&web_request);
    }
#endif
    lp_mutex_unlock(&s->lock);

    LP_HOOK(LP_SITE_DISPATCH_PRE_STEP);
    lp_mutex_lock(&s->lock);
    if (lp_retired_mid_call_locked(s)) {
        int32_t r = lp_dispatch_retired_locked(s, NULL, NULL);
        lp_mutex_unlock(&s->lock);
        lp_unpin(s);
        return r;
    }
    ctx = s->context;
    lp_mutex_unlock(&s->lock);

    lp_lean_thread_ensure();
    req = lean_alloc_sarray(1, (size_t)inputLength, (size_t)inputLength);
    if (inputLength != 0) {
        lp_mutex_lock(&s->lock);
        if (lp_retired_mid_call_locked(s)) {
            int32_t r = lp_dispatch_retired_locked(s, req, NULL);
            lp_mutex_unlock(&s->lock);
            lp_unpin(s);
            return r;
        }
        memcpy(lean_sarray_cptr(req), s->input_buf, (size_t)inputLength);
        lp_mutex_unlock(&s->lock);
    }
    lean_inc(ctx); /* keep the prior context: step consumes its ctx argument */
    stepped = LP_ROOT_STEP(ctx, req, publicCap, heldCap);

    LP_HOOK(LP_SITE_DISPATCH_POST_STEP);
    lp_mutex_lock(&s->lock);
    if (lp_retired_mid_call_locked(s)) {
        int32_t r = lp_dispatch_retired_locked(s, stepped, NULL);
        lp_mutex_unlock(&s->lock);
        lp_unpin(s);
        return r;
    }

    /* Heap-free tripwire on the flat Stepped image: ctor(0, 3, 1). */
    if (stepped == NULL || lean_is_scalar(stepped) || lean_ptr_tag(stepped) != LP_STEPPED_TAG ||
        lean_ctor_num_objs(stepped) != LP_STEPPED_NUM_OBJS ||
        lean_object_byte_size(stepped) < sizeof(lean_ctor_object) + LP_STEPPED_KIND_OFFSET + sizeof(uint8_t)) {
        int32_t r = lp_dispatch_contract_locked(s, stepped);
        lp_mutex_unlock(&s->lock);
        lp_unpin(s);
        return r;
    }
    next = lean_ctor_get(stepped, LP_STEPPED_NEXT);
    pub = lean_ctor_get(stepped, LP_STEPPED_PUB);
    held = lean_ctor_get(stepped, LP_STEPPED_HELD);
    kind = lean_ctor_get_uint8(stepped, (unsigned)LP_STEPPED_KIND_OFFSET);
#ifdef LP_TEST_HOOKS
    if (g_test_kind_override >= 0) {
        kind = (unsigned)g_test_kind_override;
        g_test_kind_override = -1;
    }
#endif
    if (!lp_valid_byte_array(pub) || !lp_valid_byte_array(held)) {
        int32_t r = lp_dispatch_contract_locked(s, stepped);
        lp_mutex_unlock(&s->lock);
        lp_unpin(s);
        return r;
    }
    pub_size = lean_sarray_size(pub); /* widened size_t lengths, compared before any narrowing */
    held_size = lean_sarray_size(held);

    switch (kind) {
    case LP_KIND_UNDECODED:
    case LP_KIND_REFUSED:
        if (pub_size != LP_REFUSAL_FRAME_BYTES || held_size != 0) {
            int32_t r = lp_dispatch_contract_locked(s, stepped);
            lp_mutex_unlock(&s->lock);
            lp_unpin(s);
            return r;
        }
        status = LP_FRAME_REFUSED;
        break;
    case LP_KIND_INSTALLED:
        if (pub_size < 1 || pub_size > (size_t)publicCap || pub_size > s->public_cap ||
            held_size > (size_t)heldCap || held_size > s->held_cap || next == NULL ||
            lean_is_scalar(next)) {
            int32_t r = lp_dispatch_contract_locked(s, stepped);
            lp_mutex_unlock(&s->lock);
            lp_unpin(s);
            return r;
        }
        status = LP_FRAME_INSTALLED;
        break;
    case LP_KIND_TERMINAL:
        if (pub_size != 0 || held_size != 0) {
            int32_t r = lp_dispatch_contract_locked(s, stepped);
            lp_mutex_unlock(&s->lock);
            lp_unpin(s);
            return r;
        }
        /* Clean return from an Entry2 internal fault: park returned reference for lp_release reclamation. */
        lp_abandon_locked(s, stepped, NULL);
        lp_retire_locked(s);
        lp_atomic_store_int(&s->busy, 0);
        lp_mutex_unlock(&s->lock);
        lp_unpin(s);
        return LP_E_TERMINAL;
    default: /* preflight(0) is impossible after the C preflight; > 4 is not a ResultClass */
    {
        int32_t r = lp_dispatch_contract_locked(s, stepped);
        lp_mutex_unlock(&s->lock);
        lp_unpin(s);
        return r;
    }
    }

    /* Copy public then held into C-owned buffers; nothing is published until both complete. */
    if (pub_size != 0) {
        s->pub_dirty = pub_size;
        memcpy(s->pub_buf, lean_sarray_cptr(pub), pub_size);
    }
    if (held_size != 0) {
        s->held_dirty = held_size;
        memcpy(s->held_buf, lean_sarray_cptr(held), held_size);
    }
    lp_mutex_unlock(&s->lock);

    LP_HOOK(LP_SITE_DISPATCH_POST_COPY);
    lp_mutex_lock(&s->lock);
    if (lp_retired_mid_call_locked(s)) {
        int32_t r = lp_dispatch_retired_locked(s, stepped, NULL);
        lp_mutex_unlock(&s->lock);
        lp_unpin(s);
        return r;
    }

    if (kind == LP_KIND_INSTALLED) {
        lean_object *old = s->context;
        s->context = NULL; /* handoff form while callback-capable releases run */
        lp_mutex_unlock(&s->lock);
        lean_inc(next);   /* retain the candidate before its parent is released */
        lean_dec(stepped);
        if (old != NULL && !lean_is_scalar(old)) lean_dec(old);
        lp_mutex_lock(&s->lock);
        s->context = next;
        lp_mutex_unlock(&s->lock);
    } else {
        /* Refused/undecoded: returned next is the exact prior (Root.stepWith_next_of_not_installed);
         * discard it with its parent and keep the original reference. */
        lp_mutex_unlock(&s->lock);
        lean_dec(stepped);
    }

    LP_HOOK(LP_SITE_DISPATCH_PRE_PUBLISH);
    lp_mutex_lock(&s->lock);
    if (lp_retired_mid_call_locked(s)) {
        int32_t r = lp_dispatch_retired_locked(s, NULL, NULL);
        lp_mutex_unlock(&s->lock);
        lp_unpin(s);
        return r;
    }

    s->pub_len = (uint32_t)pub_size;
    s->held_len = (uint32_t)held_size;
    s->packet_status = status;
    s->packet_token = s->token;
    lp_atomic_store_int(&s->busy, 0);
    lp_mutex_unlock(&s->lock);
    lp_unpin(s);
    return status;
}

/* ---- Token-checked packet getters (heap-free, callback-free) ------------------------------- */
static int lp_packet_valid_locked(Instance *s, uint32_t token) {
    return token != 0 && s->packet_token != 0 && token == s->packet_token && token == s->token &&
           s->lifecycle == LP_READY && !lp_atomic_load_int(&s->busy);
}

LP_EXPORT int32_t lp_output_status(uint32_t handle, uint32_t token) {
    Instance *s = lp_acquire(handle);
    if (!s) return LP_E_INVALID_HANDLE;
    lp_mutex_lock(&s->lock);
    int32_t r;
    if (s->lifecycle == LP_UNINIT) r = LP_E_NOT_READY;
    else if (!lp_packet_valid_locked(s, token)) r = LP_E_STALE_TOKEN;
    else r = s->packet_status;
    lp_mutex_unlock(&s->lock);
    lp_unpin(s);
    return r;
}

LP_EXPORT uint32_t lp_public_len(uint32_t handle, uint32_t token) {
    Instance *s = lp_acquire(handle);
    if (!s) return 0;
    lp_mutex_lock(&s->lock);
    uint32_t v = lp_packet_valid_locked(s, token) ? s->pub_len : 0u;
    lp_mutex_unlock(&s->lock);
    lp_unpin(s);
    return v;
}

LP_EXPORT uint32_t lp_held_len(uint32_t handle, uint32_t token) {
    Instance *s = lp_acquire(handle);
    if (!s) return 0;
    lp_mutex_lock(&s->lock);
    uint32_t v = lp_packet_valid_locked(s, token) ? s->held_len : 0u;
    lp_mutex_unlock(&s->lock);
    lp_unpin(s);
    return v;
}

LP_EXPORT uintptr_t lp_public_buf(uint32_t handle, uint32_t token) {
    Instance *s = lp_acquire(handle);
    if (!s) return 0;
    lp_mutex_lock(&s->lock);
    uintptr_t v = lp_packet_valid_locked(s, token) ? (uintptr_t)s->pub_buf : 0u;
    lp_mutex_unlock(&s->lock);
    lp_unpin(s);
    return v;
}

LP_EXPORT uintptr_t lp_held_buf(uint32_t handle, uint32_t token) {
    Instance *s = lp_acquire(handle);
    if (!s) return 0;
    lp_mutex_lock(&s->lock);
    /* held length 0 has pointer 0 */
    uintptr_t v = (lp_packet_valid_locked(s, token) && s->held_len != 0) ? (uintptr_t)s->held_buf : 0u;
    lp_mutex_unlock(&s->lock);
    lp_unpin(s);
    return v;
}

static void *reserve_alloc(size_t bytes) {
#ifdef LP_TEST_HOOKS
 if (g_reserve_fail_after == 0) { g_reserve_fail_after = -1; return NULL; }
 if (g_reserve_fail_after > 0) --g_reserve_fail_after;
#endif
 return malloc(bytes);
}
LP_EXPORT int32_t lp_reserve(uint32_t handle, uint32_t input, uint32_t public, uint32_t held) {
 Instance *s = lp_acquire(handle);
 if (!s) return LP_E_INVALID_HANDLE;
 lp_mutex_lock(&s->lock);
 if (s->unlinking) {
  lp_mutex_unlock(&s->lock);
  lp_unpin(s);
  return LP_E_INVALID_HANDLE;
 }
 if (lp_atomic_load_int(&s->busy)) {
  int32_t r = lp_reentered_locked(s);
  lp_mutex_unlock(&s->lock);
  lp_unpin(s);
  return r;
 }
 if (s->lifecycle != LP_UNINIT && s->lifecycle != LP_READY) {
  lp_mutex_unlock(&s->lock);
  lp_unpin(s);
  return LP_E_NOT_READY;
 }
 if (public < LP_MIN_PUBLIC_CAP || input > LP_MAX_FRAME_BYTES || public > LP_MAX_FRAME_BYTES || held > LP_MAX_FRAME_BYTES) {
  lp_mutex_unlock(&s->lock);
  lp_unpin(s);
  return LP_E_BAD_CAPS;
 }
 if ((uint64_t)input + public + held > SIZE_MAX) {
  lp_mutex_unlock(&s->lock);
  lp_unpin(s);
  return LP_E_BAD_CAPS;
 }
 uint8_t *i = input ? reserve_alloc(input) : NULL;
 uint8_t *p = reserve_alloc(public);
 uint8_t *h = held ? reserve_alloc(held) : NULL;
 if ((input && !i) || !p || (held && !h)) {
  free(i); free(p); free(h);
  lp_mutex_unlock(&s->lock);
  lp_unpin(s);
  return LP_E_ALLOCATION;
 }
 lp_invalidate_outputs_locked(s);
 free(s->input_buf); free(s->pub_buf); free(s->held_buf);
 s->input_buf = i; s->pub_buf = p; s->held_buf = h;
 s->input_cap = input; s->public_cap = public; s->held_cap = held;
 lp_mutex_unlock(&s->lock);
 lp_unpin(s);
 return LP_OK;
}
LP_EXPORT int32_t lp_release(uint32_t handle) {
 Instance *s = lp_acquire(handle);
 if (!s) return LP_E_INVALID_HANDLE;
 lp_mutex_lock(&s->lock);
 if (lp_atomic_load_int(&s->busy)) {
  int32_t r = lp_reentered_locked(s);
  lp_mutex_unlock(&s->lock);
  lp_unpin(s);
  return r;
 }
 if (s->lifecycle != LP_UNINIT && s->lifecycle != LP_DISPOSED &&
     s->lifecycle != LP_INIT_FAILED && s->lifecycle != LP_RETIRED) {
  lp_mutex_unlock(&s->lock);
  lp_unpin(s);
  return LP_E_NOT_READY;
 }
 if (s->unlinking) {
  lp_mutex_unlock(&s->lock);
  lp_unpin(s);
  return LP_E_INVALID_HANDLE;
 }
 s->unlinking = 1;
 lp_mutex_unlock(&s->lock);

 lp_mutex_lock(&g_registry_lock);
 Instance **link = &registry;
 while (*link && *link != s) link = &(*link)->next;
 if (*link == s) {
  *link = s->next;
  s->next = NULL;
  if (s->refs > 0) s->refs--;
 }
 lp_mutex_unlock(&g_registry_lock);

 /* Release caller's pin; once all active pins finish, lp_destroy_instance cleanly
  * decrements s->context and all quarantined s->abandoned Lean objects and frees buffers. */
 lp_unpin(s);
 return LP_OK;
}

/* No context pointer is accepted from JS; only the live registry handle and
 * the token for the actual installed C-owned packet can authorize mutation. */
#ifdef LP_HAS_WEB_HOST
LP_EXPORT int32_t lp_web_observe_input(uint32_t handle, uint32_t id, uint32_t gen, uint32_t len) {
 Instance *s = lp_acquire(handle); if (!s) return LP_E_INVALID_HANDLE;
 lp_mutex_lock(&s->lock);
 if (lp_atomic_load_int(&s->busy)) { int32_t r = lp_reentered_locked(s); lp_mutex_unlock(&s->lock); lp_unpin(s); return r; }
 if (s->lifecycle != LP_READY || !s->web || len > s->input_cap) { lp_mutex_unlock(&s->lock); lp_unpin(s); return LP_E_CONTRACT; }
 int32_t r = lp_web_host_observe_input(s->web, id, gen, s->input_buf, len, NULL, 0) ? LP_OK : LP_E_CONTRACT;
 lp_mutex_unlock(&s->lock); lp_unpin(s); return r;
}
LP_EXPORT int32_t lp_web_accept(uint32_t handle, uint32_t token) {
 Instance *s = lp_acquire(handle); if (!s) return LP_E_INVALID_HANDLE;
 lp_mutex_lock(&s->lock);
 if (lp_atomic_load_int(&s->busy)) { int32_t r = lp_reentered_locked(s); lp_mutex_unlock(&s->lock); lp_unpin(s); return r; }
 lp_buf_free(&s->json);
 if (!lp_packet_valid_locked(s, token)) { lp_mutex_unlock(&s->lock); lp_unpin(s); return LP_E_STALE_TOKEN; }
 if (s->web_token == token) { lp_mutex_unlock(&s->lock); lp_unpin(s); return LP_OK; }
 if (!s->web_request_valid && s->packet_status != LP_FRAME_REFUSED) { lp_mutex_unlock(&s->lock); lp_unpin(s); return LP_E_CONTRACT; }
 if (!s->web) { s->web = lp_web_host_new(); if (!s->web) { lp_mutex_unlock(&s->lock); lp_unpin(s); return LP_E_ALLOCATION; } }
 if (!lp_web_host_accept(s->web, s->pub_buf, s->pub_len, s->held_buf, s->held_len,
     s->packet_status == LP_FRAME_REFUSED, s->web_epoch, s->web_seq, NULL, 0)) { lp_mutex_unlock(&s->lock); lp_unpin(s); return LP_E_CONTRACT; }
 s->web_token = token;
 lp_mutex_unlock(&s->lock); lp_unpin(s); return LP_OK;
}

LP_EXPORT uint32_t lp_web_project(uint32_t handle, uint32_t kind, uint32_t arg) {
 Instance *s = lp_acquire(handle); if (!s) return 0;
 lp_mutex_lock(&s->lock);
 if (lp_atomic_load_int(&s->busy)) { lp_reentered_locked(s); lp_mutex_unlock(&s->lock); lp_unpin(s); return 0; }
 lp_buf_free(&s->json);
 if (s->lifecycle != LP_READY || !s->web || s->json_nonce == UINT32_MAX) { lp_mutex_unlock(&s->lock); lp_unpin(s); return 0; }
 if (kind == 0 && (!lp_packet_valid_locked(s, arg) || s->web_token != arg)) { lp_mutex_unlock(&s->lock); lp_unpin(s); return 0; }
 if (kind > 4 || (kind >= 2 && arg)) { lp_mutex_unlock(&s->lock); lp_unpin(s); return 0; }
 if (!lp_web_host_project(s->web, kind, arg, &s->json)) { lp_mutex_unlock(&s->lock); lp_unpin(s); return 0; }
 uint32_t nonce = ++s->json_nonce;
 lp_mutex_unlock(&s->lock); lp_unpin(s); return nonce;
}
LP_EXPORT uintptr_t lp_web_json_ptr(uint32_t handle, uint32_t nonce) {
 Instance *s = lp_acquire(handle); if (!s) return 0;
 lp_mutex_lock(&s->lock);
 uintptr_t v = !lp_atomic_load_int(&s->busy) && s->lifecycle == LP_READY && nonce && nonce == s->json_nonce ? (uintptr_t)s->json.data : 0;
 lp_mutex_unlock(&s->lock); lp_unpin(s); return v;
}
LP_EXPORT uint32_t lp_web_json_len(uint32_t handle, uint32_t nonce) {
 Instance *s = lp_acquire(handle); if (!s) return 0;
 lp_mutex_lock(&s->lock);
 uint32_t v = !lp_atomic_load_int(&s->busy) && s->lifecycle == LP_READY && nonce && nonce == s->json_nonce ? (uint32_t)s->json.len : 0;
 lp_mutex_unlock(&s->lock); lp_unpin(s); return v;
}
#endif

#ifdef LP_HAS_WEB_HOST
#include "web_codec_runtime.inc"
#endif

/* Development-only canonical-domain transfer. No Lean pointers cross instances.
 * Generated roots supply these hooks; older/non-application roots refuse. */
#if defined(__GNUC__) || defined(__clang__)
extern lean_object *lakeport_checkpoint(lean_object *) __attribute__((weak));
extern lean_object *lakeport_restore(lean_object *, uint32_t) __attribute__((weak));
LP_EXPORT int32_t lp_hmr_save(uint32_t handle) {
    Instance *s = lp_acquire(handle);
    if (!s) return -1;
    lp_mutex_lock(&s->lock);
    if (lp_atomic_load_int(&s->busy)) {
        int32_t r = lp_reentered_locked(s);
        lp_mutex_unlock(&s->lock);
        lp_unpin(s);
        return r;
    }
    if (s->lifecycle != LP_READY || !lakeport_checkpoint) {
        lp_mutex_unlock(&s->lock);
        lp_unpin(s);
        return -1;
    }
    lp_atomic_store_int(&s->busy, 1);
    lean_object *ctx = s->context;
    lp_mutex_unlock(&s->lock);

    lp_lean_thread_ensure();
    lean_inc(ctx);
    lean_object *bytes = lakeport_checkpoint(ctx);

    lp_mutex_lock(&s->lock);
    if (lp_retired_mid_call_locked(s)) {
        int32_t r = lp_dispatch_retired_locked(s, bytes, NULL);
        lp_mutex_unlock(&s->lock);
        lp_unpin(s);
        return r;
    }
    size_t n = lean_sarray_size(bytes);
    /* Empty is a valid application encoding (for example Unit). Only negative
     * return values denote refusal. Do not touch an unallocated zero-cap buffer. */
    if (n > s->input_cap || n > INT32_MAX) {
        lp_atomic_store_int(&s->busy, 0);
        lp_mutex_unlock(&s->lock);
        lean_dec(bytes);
        lp_unpin(s);
        return -1;
    }
    if (n) memcpy(s->input_buf, lean_sarray_cptr(bytes), n);
    lp_atomic_store_int(&s->busy, 0);
    lp_mutex_unlock(&s->lock);
    lean_dec(bytes);
    lp_unpin(s);
    return (int32_t)n;
}
LP_EXPORT int32_t lp_hmr_restore(uint32_t handle, uint32_t length, uint32_t reload) {
    Instance *s = lp_acquire(handle);
    if (!s) return -1;
    lp_mutex_lock(&s->lock);
    if (lp_atomic_load_int(&s->busy)) {
        int32_t r = lp_reentered_locked(s);
        lp_mutex_unlock(&s->lock);
        lp_unpin(s);
        return r;
    }
    if (s->lifecycle != LP_READY || s->token != 0 ||
        !reload || length > s->input_cap || !lakeport_restore) {
        lp_mutex_unlock(&s->lock);
        lp_unpin(s);
        return -1;
    }
    lp_atomic_store_int(&s->busy, 1);
    lp_mutex_unlock(&s->lock);

    lp_lean_thread_ensure();
    lean_object *bytes = lean_alloc_sarray(1, length, length);
    if (length) {
        lp_mutex_lock(&s->lock);
        if (lp_retired_mid_call_locked(s)) {
            int32_t r = lp_dispatch_retired_locked(s, bytes, NULL);
            lp_mutex_unlock(&s->lock);
            lp_unpin(s);
            return r;
        }
        memcpy(lean_sarray_cptr(bytes), s->input_buf, length);
        lp_mutex_unlock(&s->lock);
    }
    lean_object *result = lakeport_restore(bytes, reload);

    lp_mutex_lock(&s->lock);
    if (lp_retired_mid_call_locked(s)) {
        int32_t r = lp_dispatch_retired_locked(s, result, NULL);
        lp_mutex_unlock(&s->lock);
        lp_unpin(s);
        return r;
    }
    if (lean_is_scalar(result)) {
        lp_atomic_store_int(&s->busy, 0);
        lp_mutex_unlock(&s->lock);
        lp_unpin(s);
        return -1;
    }
    lean_object *old = s->context;
    s->context = NULL;
    lp_mutex_unlock(&s->lock);

    lean_object *ctx = lean_ctor_get(result, 0);
    lean_inc(ctx);
    lean_dec(result);
    if (old != NULL && !lean_is_scalar(old)) lean_dec(old);

    lp_mutex_lock(&s->lock);
    s->context = ctx;
    int32_t restore_res = lp_retired_mid_call_locked(s) ? LP_E_RETIRED : 0;
    lp_atomic_store_int(&s->busy, 0);
    lp_mutex_unlock(&s->lock);
    lp_unpin(s);
    return restore_res;
}
#else
LP_EXPORT int32_t lp_hmr_save(uint32_t handle) { (void)handle; return -1; }
LP_EXPORT int32_t lp_hmr_restore(uint32_t handle, uint32_t length, uint32_t reload) { (void)handle; (void)length; (void)reload; return -1; }
#endif
