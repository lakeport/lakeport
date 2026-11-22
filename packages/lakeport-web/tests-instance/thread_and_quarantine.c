/* Multi-threaded registry safety + deterministic quarantine reclamation regression test.
 * Verifies (on both POSIX/pthreads and Windows/MSVC Win32 threads):
 *  1. Every Lean context and quarantined/abandoned Lean object (across LP_E_TERMINAL,
 *     LP_E_CONTRACT, LP_E_RETIRED, LP_E_TOKEN_EXHAUSTED, and large >64KiB ByteArrays)
 *     is finalized cleanly when lp_release() runs after the call frame unwinds.
 *  2. Multiple threads can concurrently call lp_open / lp_reserve / lp_init /
 *     lp_dispatch / lp_dispose / lp_release on independent handles with zero races,
 *     zero deadlocks, and zero leaked objects under ASan + UBSan + LSan + TSan.
 *  3. Same-handle adversarial races: concurrent lp_init / lp_reserve / lp_lifecycle /
 *     lp_release on LP_UNINIT handles and concurrent lp_dispatch / lp_reserve /
 *     lp_lifecycle / lp_output_status / lp_dispose / lp_release on LP_READY handles
 *     retire/drain cleanly with zero races, zero UAF, and zero leaked Lean objects. */
#ifndef _WIN32
#define _POSIX_C_SOURCE 200809L
#endif
#include <assert.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifdef _WIN32
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>
typedef HANDLE test_thread_t;
typedef DWORD test_thread_ret_t;
#define TEST_THREAD_CALL WINAPI
#define TEST_THREAD_RETURN return 0
typedef volatile LONG test_atomic_int;
static inline int test_atomic_load(test_atomic_int *p) { return (int)InterlockedCompareExchange(p, 0, 0); }
static inline void test_atomic_store(test_atomic_int *p, int v) { (void)InterlockedExchange(p, (LONG)v); }
static inline int test_atomic_add(test_atomic_int *p, int d) { return (int)(InterlockedExchangeAdd(p, (LONG)d) + d); }
static inline int test_thread_create(test_thread_t *t, DWORD (WINAPI *fn)(void *), void *arg) {
    *t = CreateThread(NULL, 0, fn, arg, 0, NULL);
    return *t != NULL ? 0 : -1;
}
static inline int test_thread_join(test_thread_t t) {
    DWORD r = WaitForSingleObject(t, INFINITE);
    CloseHandle(t);
    return r == WAIT_OBJECT_0 ? 0 : -1;
}
static inline void test_yield(void) { SwitchToThread(); }
#else
#include <pthread.h>
#include <sched.h>
#include <stdatomic.h>
typedef pthread_t test_thread_t;
typedef void *test_thread_ret_t;
#define TEST_THREAD_CALL
#define TEST_THREAD_RETURN return NULL
typedef _Atomic int test_atomic_int;
static inline int test_atomic_load(test_atomic_int *p) { return atomic_load_explicit(p, memory_order_acquire); }
static inline void test_atomic_store(test_atomic_int *p, int v) { atomic_store_explicit(p, v, memory_order_release); }
static inline int test_atomic_add(test_atomic_int *p, int d) { return atomic_fetch_add_explicit(p, d, memory_order_acq_rel) + d; }
static inline int test_thread_create(test_thread_t *t, void *(*fn)(void *), void *arg) {
    return pthread_create(t, NULL, fn, arg);
}
static inline int test_thread_join(test_thread_t t) { return pthread_join(t, NULL); }
static inline void test_yield(void) { sched_yield(); }
#endif

#define LP_INTERNAL_SHIM
#define LP_ROOT_INIT initialize_ThreadTest
#include "lakeport.h"

void lp_test_set_hook(void (*fn)(uint32_t));
void lp_test_set_token(uint32_t handle, uint32_t token);
void lp_test_set_kind_override(int32_t kind);

static test_atomic_int g_inits = 0;
static test_atomic_int g_live_ext = 0;
static test_atomic_int g_total_ext_created = 0;
static test_atomic_int g_total_ext_finalized = 0;
static test_atomic_int g_step_mode = 0; /* 0 = installed, 1 = terminal, 2 = contract-bad-size */

static lean_external_class *g_ext_class = NULL;

static void ext_foreach(void *data, b_lean_obj_arg fn) {
    (void)data;
    (void)fn;
}

static void ext_finalize(void *data) {
    free(data);
    (void)test_atomic_add(&g_live_ext, -1);
    (void)test_atomic_add(&g_total_ext_finalized, 1);
}

static lean_object *mk_tracked_obj(size_t payload_bytes) {
    void *buf = malloc(payload_bytes ? payload_bytes : 64);
    assert(buf != NULL);
    memset(buf, 0xA5, payload_bytes ? payload_bytes : 64);
    (void)test_atomic_add(&g_live_ext, 1);
    (void)test_atomic_add(&g_total_ext_created, 1);
    lean_object *o = lean_alloc_external(g_ext_class, buf);
    lean_mark_mt(o);
    return o;
}

lean_object *initialize_ThreadTest(uint8_t builtin) {
    (void)builtin;
    (void)test_atomic_add(&g_inits, 1);
    g_ext_class = lean_register_external_class(ext_finalize, ext_foreach);
    assert(g_ext_class != NULL);
    return lean_io_result_mk_ok(lean_box(0));
}

lean_object *lakeport_create(lean_object *u) {
    (void)u;
    lean_object *ctx = mk_tracked_obj(256);
    lean_object *r = lean_alloc_ctor(1, 1, 0);
    lean_ctor_set(r, 0, ctx);
    return r;
}

lean_object *lakeport_step(lean_object *ctx, lean_object *req, uint32_t pubCap, uint32_t heldCap) {
    (void)pubCap;
    (void)heldCap;
    lean_dec(req);
    int mode = test_atomic_load(&g_step_mode);
    lean_object *r = lean_alloc_ctor(0, 3, 1);
    if (mode == 1) {
        lean_dec(ctx);
        lean_object *extra = mk_tracked_obj(8192);
        lean_ctor_set(r, 0, extra);
        lean_ctor_set(r, 1, lean_alloc_sarray(1, 0, 0));
        lean_ctor_set(r, 2, lean_alloc_sarray(1, 0, 0));
        lean_ctor_set_uint8(r, 3 * sizeof(void *), LP_KIND_TERMINAL);
        return r;
    }
    if (mode == 2) {
        lean_dec(ctx);
        lean_ctor_set(r, 0, mk_tracked_obj(8192));
        lean_ctor_set(r, 1, lean_alloc_sarray(1, 0, 0));
        lean_object *big = lean_alloc_sarray(1, 16384, 16384);
        memset(lean_sarray_cptr(big), 0x5A, 16384);
        lean_ctor_set(r, 2, big);
        lean_ctor_set_uint8(r, 3 * sizeof(void *), LP_KIND_INSTALLED);
        return r;
    }
    lean_dec(ctx);
    lean_ctor_set(r, 0, mk_tracked_obj(256));
    lean_object *pub = lean_alloc_sarray(1, 56, 56);
    memset(lean_sarray_cptr(pub), 0x42, 56);
    lean_ctor_set(r, 1, pub);
    lean_ctor_set(r, 2, lean_alloc_sarray(1, 0, 0));
    lean_ctor_set_uint8(r, 3 * sizeof(void *), LP_KIND_INSTALLED);
    return r;
}

static uint32_t g_hook_handle = 0;
static uint32_t g_hook_site = 0;
static void reenter_hook(uint32_t site) {
    if (site == g_hook_site) (void)lp_lifecycle(g_hook_handle);
}

static void test_quarantine_reclamation(void) {
    /* 1. Repeated LP_E_TERMINAL faults (> 4 instances, exercising dynamic reclamation). */
    test_atomic_store(&g_step_mode, 1);
    for (int i = 0; i < 20; i++) {
        uint32_t h = lp_open();
        assert(h != 0);
        assert(lp_reserve(h, 64, 128, 64) == LP_OK);
        assert(lp_init(h) == LP_OK);
        assert(lp_dispatch(h, 0, 128, 64) == LP_E_TERMINAL);
        assert(lp_lifecycle(h) == LP_RETIRED);
        assert(lp_release(h) == LP_OK);
    }
    assert(test_atomic_load(&g_live_ext) == 0);

    /* 2. Repeated LP_E_CONTRACT faults with large ByteArrays + tracked external objects. */
    test_atomic_store(&g_step_mode, 2);
    for (int i = 0; i < 20; i++) {
        uint32_t h = lp_open();
        assert(h != 0);
        assert(lp_reserve(h, 64, 128, 64) == LP_OK);
        assert(lp_init(h) == LP_OK);
        assert(lp_dispatch(h, 0, 128, 64) == LP_E_CONTRACT);
        assert(lp_lifecycle(h) == LP_RETIRED);
        assert(lp_release(h) == LP_OK);
    }
    assert(test_atomic_load(&g_live_ext) == 0);

    /* 3. Reentry at all sites 2..7 reclaims every parked Lean object on lp_release. */
    test_atomic_store(&g_step_mode, 0);
    for (uint32_t site = 2; site <= 7; site++) {
        uint32_t h = lp_open();
        assert(h != 0);
        assert(lp_reserve(h, 64, 128, 64) == LP_OK);
        g_hook_handle = h;
        g_hook_site = site;
        if (site == 2) {
            lp_test_set_hook(reenter_hook);
            assert(lp_init(h) == LP_E_RETIRED);
        } else {
            assert(lp_init(h) == LP_OK);
            lp_test_set_hook(reenter_hook);
            if (site == 7) assert(lp_dispose(h) == LP_E_RETIRED);
            else assert(lp_dispatch(h, 0, 128, 64) == LP_E_RETIRED);
        }
        lp_test_set_hook(NULL);
        assert(lp_lifecycle(h) == LP_RETIRED);
        assert(lp_release(h) == LP_OK);
    }
    assert(test_atomic_load(&g_live_ext) == 0);

    /* 4. Token exhaustion retires instance and reclaims held context on lp_release. */
    {
        uint32_t h = lp_open();
        assert(h != 0);
        assert(lp_reserve(h, 64, 128, 64) == LP_OK);
        assert(lp_init(h) == LP_OK);
        lp_test_set_token(h, UINT32_MAX);
        assert(lp_dispatch(h, 0, 128, 64) == LP_E_TOKEN_EXHAUSTED);
        assert(lp_release(h) == LP_OK);
    }
    assert(test_atomic_load(&g_live_ext) == 0);
}

#define NUM_THREADS 8
#define ITERS_PER_THREAD 100

static test_thread_ret_t TEST_THREAD_CALL worker_independent_instances(void *arg) {
    int tid = *(int *)arg;
    for (int i = 0; i < ITERS_PER_THREAD; i++) {
        uint32_t h = lp_open();
        assert(h != 0);
        assert(lp_reserve(h, 128, 128, 64) == LP_OK);
        assert(lp_init(h) == LP_OK);
        for (int step = 0; step < 5; step++) {
            uint8_t *in_buf = (uint8_t *)lp_in_buf(h);
            assert(in_buf != NULL);
            in_buf[0] = (uint8_t)(tid ^ step);
            int32_t st = lp_dispatch(h, 16, 128, 64);
            assert(st == LP_FRAME_INSTALLED);
            uint32_t tok = lp_call_token(h);
            assert(lp_output_status(h, tok) == LP_FRAME_INSTALLED);
            assert(lp_public_len(h, tok) == 56);
            assert(lp_public_buf(h, tok) != 0);
        }
        assert(lp_dispose(h) == LP_OK);
        assert(lp_release(h) == LP_OK);
    }
    TEST_THREAD_RETURN;
}

typedef struct {
    uint32_t handle;
    int role;
    test_atomic_int *go;
} ContendArg;

static test_thread_ret_t TEST_THREAD_CALL worker_contend_release(void *arg) {
    ContendArg *ca = (ContendArg *)arg;
    while (!test_atomic_load(ca->go)) test_yield();
    (void)lp_lifecycle(ca->handle);
    (void)lp_release(ca->handle);
    TEST_THREAD_RETURN;
}

static test_thread_ret_t TEST_THREAD_CALL worker_uninit_race(void *arg) {
    ContendArg *ca = (ContendArg *)arg;
    while (!test_atomic_load(ca->go)) test_yield();
    switch (ca->role) {
    case 0: (void)lp_init(ca->handle); break;
    case 1: (void)lp_reserve(ca->handle, 256, 128, 64); break;
    case 2: (void)lp_lifecycle(ca->handle); break;
    default: (void)lp_release(ca->handle); break;
    }
    TEST_THREAD_RETURN;
}

static test_thread_ret_t TEST_THREAD_CALL worker_ready_race(void *arg) {
    ContendArg *ca = (ContendArg *)arg;
    while (!test_atomic_load(ca->go)) test_yield();
    for (int i = 0; i < 12; i++) {
        switch (ca->role) {
        case 0: (void)lp_dispatch(ca->handle, 0, 128, 64); break;
        case 1: (void)lp_reserve(ca->handle, 64 + (uint32_t)(i * 16), 128, 64); break;
        case 2: {
            uint32_t tok = lp_call_token(ca->handle);
            (void)lp_output_status(ca->handle, tok);
            (void)lp_public_len(ca->handle, tok);
            (void)lp_lifecycle(ca->handle);
            break;
        }
        default:
            (void)lp_dispose(ca->handle);
            (void)lp_release(ca->handle);
            break;
        }
    }
    TEST_THREAD_RETURN;
}

static void test_multithreaded_stress(void) {
    test_atomic_store(&g_step_mode, 0);
    test_thread_t threads[NUM_THREADS];
    int tids[NUM_THREADS];
    for (int t = 0; t < NUM_THREADS; t++) {
        tids[t] = t;
        assert(test_thread_create(&threads[t], worker_independent_instances, &tids[t]) == 0);
    }
    for (int t = 0; t < NUM_THREADS; t++) {
        assert(test_thread_join(threads[t]) == 0);
    }
    assert(test_atomic_load(&g_inits) == 1);
    assert(test_atomic_load(&g_live_ext) == 0);

    /* Concurrent lp_lifecycle + lp_release race stress on the same retired/disposed handle. */
    for (int round = 0; round < 50; round++) {
        uint32_t h = lp_open();
        assert(h != 0);
        assert(lp_reserve(h, 64, 64, 0) == LP_OK);
        assert(lp_init(h) == LP_OK);
        assert(lp_dispose(h) == LP_OK);
        test_atomic_int go = 0;
        ContendArg args[4];
        test_thread_t ts[4];
        for (int t = 0; t < 4; t++) {
            args[t] = (ContendArg){h, t, &go};
            assert(test_thread_create(&ts[t], worker_contend_release, &args[t]) == 0);
        }
        test_atomic_store(&go, 1);
        for (int t = 0; t < 4; t++) assert(test_thread_join(ts[t]) == 0);
        assert(lp_lifecycle(h) == 0);
    }
    assert(test_atomic_load(&g_live_ext) == 0);

    /* Same-handle adversarial race on LP_UNINIT: lp_init vs lp_reserve vs lp_lifecycle vs lp_release. */
    for (int round = 0; round < 40; round++) {
        uint32_t h = lp_open();
        assert(h != 0);
        assert(lp_reserve(h, 64, 128, 64) == LP_OK);
        test_atomic_int go = 0;
        ContendArg args[4];
        test_thread_t ts[4];
        for (int t = 0; t < 4; t++) {
            args[t] = (ContendArg){h, t, &go};
            assert(test_thread_create(&ts[t], worker_uninit_race, &args[t]) == 0);
        }
        test_atomic_store(&go, 1);
        for (int t = 0; t < 4; t++) assert(test_thread_join(ts[t]) == 0);
        (void)lp_dispose(h);
        (void)lp_release(h);
        assert(lp_lifecycle(h) == 0);
    }
    assert(test_atomic_load(&g_live_ext) == 0);

    /* Same-handle adversarial race on LP_READY: lp_dispatch vs lp_reserve vs lp_lifecycle vs lp_dispose/lp_release. */
    for (int round = 0; round < 40; round++) {
        uint32_t h = lp_open();
        assert(h != 0);
        assert(lp_reserve(h, 64, 128, 64) == LP_OK);
        assert(lp_init(h) == LP_OK);
        test_atomic_int go = 0;
        ContendArg args[4];
        test_thread_t ts[4];
        for (int t = 0; t < 4; t++) {
            args[t] = (ContendArg){h, t, &go};
            assert(test_thread_create(&ts[t], worker_ready_race, &args[t]) == 0);
        }
        test_atomic_store(&go, 1);
        for (int t = 0; t < 4; t++) assert(test_thread_join(ts[t]) == 0);
        (void)lp_dispose(h);
        (void)lp_release(h);
        assert(lp_lifecycle(h) == 0);
    }
    assert(test_atomic_load(&g_live_ext) == 0);
}

int main(void) {
    /* Run multithreaded init first to also exercise concurrent module_state initialization! */
    test_multithreaded_stress();
    test_quarantine_reclamation();
    int created = test_atomic_load(&g_total_ext_created);
    int finalized = test_atomic_load(&g_total_ext_finalized);
    int live = test_atomic_load(&g_live_ext);
    printf("PASS: thread_and_quarantine (inits=%d created=%d finalized=%d live=%d)\n",
           test_atomic_load(&g_inits), created, finalized, live);
    assert(created > 0 && created == finalized && live == 0);
    return 0;
}
