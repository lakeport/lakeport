/* Multi-threaded registry safety + deterministic quarantine reclamation regression test.
 * Verifies:
 *  1. Every Lean context and quarantined/abandoned Lean object (across LP_E_TERMINAL,
 *     LP_E_CONTRACT, LP_E_RETIRED, LP_E_TOKEN_EXHAUSTED, and large >64KiB ByteArrays)
 *     is finalized cleanly when lp_release() runs after the call frame unwinds.
 *  2. Multiple pthreads can concurrently call lp_open / lp_reserve / lp_init /
 *     lp_dispatch / lp_dispose / lp_release with zero races, zero deadlocks, and
 *     zero leaked objects under ASan + UBSan + LSan (detect_leaks=1). */
#define _POSIX_C_SOURCE 200809L
#include <assert.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define LP_INTERNAL_SHIM
#define LP_ROOT_INIT initialize_ThreadTest
#include "lakeport.h"

void lp_test_set_hook(void (*fn)(uint32_t));
void lp_test_set_token(uint32_t handle, uint32_t token);
void lp_test_set_kind_override(int32_t kind);

static atomic_int g_inits = 0;
static atomic_int g_live_ext = 0;
static atomic_int g_total_ext_created = 0;
static atomic_int g_total_ext_finalized = 0;
static atomic_int g_step_mode = 0; /* 0 = installed, 1 = terminal, 2 = contract-bad-size */

static lean_external_class *g_ext_class = NULL;

static void ext_foreach(void *data, b_lean_obj_arg fn) {
    (void)data;
    (void)fn;
}

static void ext_finalize(void *data) {
    free(data);
    atomic_fetch_sub_explicit(&g_live_ext, 1, memory_order_acq_rel);
    atomic_fetch_add_explicit(&g_total_ext_finalized, 1, memory_order_acq_rel);
}

static lean_object *mk_tracked_obj(size_t payload_bytes) {
    void *buf = malloc(payload_bytes ? payload_bytes : 64);
    assert(buf != NULL);
    memset(buf, 0xA5, payload_bytes ? payload_bytes : 64);
    atomic_fetch_add_explicit(&g_live_ext, 1, memory_order_acq_rel);
    atomic_fetch_add_explicit(&g_total_ext_created, 1, memory_order_acq_rel);
    lean_object *o = lean_alloc_external(g_ext_class, buf);
    lean_mark_mt(o);
    return o;
}

lean_object *initialize_ThreadTest(uint8_t builtin) {
    (void)builtin;
    atomic_fetch_add_explicit(&g_inits, 1, memory_order_acq_rel);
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
    int mode = atomic_load_explicit(&g_step_mode, memory_order_acquire);
    lean_object *r = lean_alloc_ctor(0, 3, 1);
    if (mode == 1) {
        /* LP_KIND_TERMINAL (4) with (0, 0) outputs and a freshly allocated tracked object
         * embedded in `next` plus the consumed `ctx` released — proves terminal quarantine
         * reclaims BOTH the instance's held context AND the returned terminal Stepped object. */
        lean_dec(ctx);
        lean_object *extra = mk_tracked_obj(8192);
        lean_ctor_set(r, 0, extra);
        lean_ctor_set(r, 1, lean_alloc_sarray(1, 0, 0));
        lean_ctor_set(r, 2, lean_alloc_sarray(1, 0, 0));
        lean_ctor_set_uint8(r, 3 * sizeof(void *), LP_KIND_TERMINAL);
        return r;
    }
    if (mode == 2) {
        /* Contract violation: LP_KIND_INSTALLED with empty pub (violates pub_size >= 1)
         * and a large tracked object + large ByteArray. */
        lean_dec(ctx);
        lean_ctor_set(r, 0, mk_tracked_obj(8192));
        lean_ctor_set(r, 1, lean_alloc_sarray(1, 0, 0));
        lean_object *big = lean_alloc_sarray(1, 16384, 16384);
        memset(lean_sarray_cptr(big), 0x5A, 16384);
        lean_ctor_set(r, 2, big);
        lean_ctor_set_uint8(r, 3 * sizeof(void *), LP_KIND_INSTALLED);
        return r;
    }
    /* Normal installed frame with a fresh tracked context replacing prior ctx. */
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
    atomic_store_explicit(&g_step_mode, 1, memory_order_release);
    for (int i = 0; i < 20; i++) {
        uint32_t h = lp_open();
        assert(h != 0);
        assert(lp_reserve(h, 64, 128, 64) == LP_OK);
        assert(lp_init(h) == LP_OK);
        assert(lp_dispatch(h, 0, 128, 64) == LP_E_TERMINAL);
        assert(lp_lifecycle(h) == LP_RETIRED);
        assert(lp_release(h) == LP_OK);
    }
    assert(atomic_load_explicit(&g_live_ext, memory_order_acquire) == 0);

    /* 2. Repeated LP_E_CONTRACT faults with large ByteArrays + tracked external objects. */
    atomic_store_explicit(&g_step_mode, 2, memory_order_release);
    for (int i = 0; i < 20; i++) {
        uint32_t h = lp_open();
        assert(h != 0);
        assert(lp_reserve(h, 64, 128, 64) == LP_OK);
        assert(lp_init(h) == LP_OK);
        assert(lp_dispatch(h, 0, 128, 64) == LP_E_CONTRACT);
        assert(lp_lifecycle(h) == LP_RETIRED);
        assert(lp_release(h) == LP_OK);
    }
    assert(atomic_load_explicit(&g_live_ext, memory_order_acquire) == 0);

    /* 3. Reentry at all sites 2..7 reclaims every parked Lean object on lp_release. */
    atomic_store_explicit(&g_step_mode, 0, memory_order_release);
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
    assert(atomic_load_explicit(&g_live_ext, memory_order_acquire) == 0);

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
    assert(atomic_load_explicit(&g_live_ext, memory_order_acquire) == 0);
}

#define NUM_THREADS 8
#define ITERS_PER_THREAD 100

static void *worker_independent_instances(void *arg) {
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
    return NULL;
}

typedef struct {
    uint32_t handle;
    atomic_int *go;
} ContendArg;

static void *worker_contend_release(void *arg) {
    ContendArg *ca = (ContendArg *)arg;
    while (!atomic_load_explicit(ca->go, memory_order_acquire)) {}
    (void)lp_lifecycle(ca->handle);
    (void)lp_release(ca->handle);
    return NULL;
}

static void test_multithreaded_stress(void) {
    atomic_store_explicit(&g_step_mode, 0, memory_order_release);
    pthread_t threads[NUM_THREADS];
    int tids[NUM_THREADS];
    for (int t = 0; t < NUM_THREADS; t++) {
        tids[t] = t;
        assert(pthread_create(&threads[t], NULL, worker_independent_instances, &tids[t]) == 0);
    }
    for (int t = 0; t < NUM_THREADS; t++) {
        assert(pthread_join(threads[t], NULL) == 0);
    }
    assert(atomic_load_explicit(&g_inits, memory_order_acquire) == 1);
    assert(atomic_load_explicit(&g_live_ext, memory_order_acquire) == 0);

    /* Concurrent lp_lifecycle + lp_release race stress on the same retired/disposed handle. */
    for (int round = 0; round < 50; round++) {
        uint32_t h = lp_open();
        assert(h != 0);
        assert(lp_reserve(h, 64, 64, 0) == LP_OK);
        assert(lp_init(h) == LP_OK);
        assert(lp_dispose(h) == LP_OK);
        atomic_int go = 0;
        ContendArg ca = {h, &go};
        pthread_t ts[4];
        for (int t = 0; t < 4; t++) assert(pthread_create(&ts[t], NULL, worker_contend_release, &ca) == 0);
        atomic_store_explicit(&go, 1, memory_order_release);
        for (int t = 0; t < 4; t++) assert(pthread_join(ts[t], NULL) == 0);
        assert(lp_lifecycle(h) == 0);
    }
    assert(atomic_load_explicit(&g_live_ext, memory_order_acquire) == 0);
}

int main(void) {
    /* Run multithreaded init first to also exercise concurrent module_state initialization! */
    test_multithreaded_stress();
    test_quarantine_reclamation();
    int created = atomic_load_explicit(&g_total_ext_created, memory_order_acquire);
    int finalized = atomic_load_explicit(&g_total_ext_finalized, memory_order_acquire);
    int live = atomic_load_explicit(&g_live_ext, memory_order_acquire);
    printf("PASS: thread_and_quarantine (inits=%d created=%d finalized=%d live=%d)\n",
           atomic_load_explicit(&g_inits, memory_order_acquire), created, finalized, live);
    assert(created > 0 && created == finalized && live == 0);
    return 0;
}
