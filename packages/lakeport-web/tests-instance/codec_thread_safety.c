/* Adversarial multi-threaded web codec + runtime registry safety regression test.
 * Compiled with -DLP_WEB_HOST -DLP_TEST_HOOKS against real libleanshared and the
 * real C web codec/host/projection implementation (synthetic C test root).
 *
 * Portable across POSIX (pthreads + C11 atomics) and Windows/MSVC (Win32 threads
 * + Interlocked atomics).
 *
 * Verifies:
 *  1. Concurrent multi-instance isolation: 8 threads each exclusively owning
 *     handles perform full data-payload + raw-frame encode/decode/span/reset/
 *     dispatch/dispose/release loops with exact byte verification and zero leaks.
 *  2. Same-handle adversarial races (LP_UNINIT and LP_READY): concurrent threads
 *     racing codec build/encode/decode/get/span/ptr/len against lp_codec_reset,
 *     lp_reserve (input_buf reallocation), lp_dispatch, lp_dispose, and lp_release
 *     on the SAME handle with zero data races (TSan), zero UAF/overflow (ASan/UBSan),
 *     and zero leaked codec or Lean objects (LSan + external finalizer accounting).
 *  3. Stale IDs, stale nonces, cross-handle isolation, invalid/released handles,
 *     and retired handles (LP_E_TERMINAL / LP_E_CONTRACT) fail closed across all
 *     15 lp_codec_* exports.
 *  4. Reentry into lp_codec_* while busy at sites 2..7 retires the instance,
 *     destroys codec state, returns 0 from the codec call and LP_E_RETIRED from
 *     the outer frame, and reclaims all objects on lp_release. */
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
#define LP_WEB_HOST 1
#define LP_ROOT_INIT initialize_CodecThreadTest
#include "lakeport.h"
#include "web_codec.h"

void lp_test_set_hook(void (*fn)(uint32_t));

static test_atomic_int g_inits = 0;
static test_atomic_int g_live_ext = 0;
static test_atomic_int g_total_ext_created = 0;
static test_atomic_int g_total_ext_finalized = 0;
static test_atomic_int g_step_mode = 0; /* 0 = installed, 1 = terminal, 2 = contract */
static test_atomic_int g_create_fail = 0; /* 0 = ok, 1 = mount error */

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

static lean_object *mk_tracked_obj(size_t bytes) {
    void *buf = malloc(bytes ? bytes : 64);
    assert(buf != NULL);
    memset(buf, 0x5C, bytes ? bytes : 64);
    (void)test_atomic_add(&g_live_ext, 1);
    (void)test_atomic_add(&g_total_ext_created, 1);
    lean_object *o = lean_alloc_external(g_ext_class, buf);
    lean_mark_mt(o);
    return o;
}

lean_object *initialize_CodecThreadTest(uint8_t builtin) {
    (void)builtin;
    (void)test_atomic_add(&g_inits, 1);
    g_ext_class = lean_register_external_class(ext_finalize, ext_foreach);
    assert(g_ext_class != NULL);
    return lean_io_result_mk_ok(lean_box(0));
}

lean_object *lakeport_create(lean_object *u) {
    (void)u;
    if (test_atomic_load(&g_create_fail)) {
        lean_object *e = lean_alloc_ctor(LP_EXCEPT_ERROR_TAG, 1, 0);
        lean_ctor_set(e, 0, lean_box(LP_STAGE_MOUNT));
        return e;
    }
    lean_object *r = lean_alloc_ctor(1, 1, 0);
    lean_ctor_set(r, 0, mk_tracked_obj(128));
    return r;
}

lean_object *lakeport_step(lean_object *ctx, lean_object *req, uint32_t pubCap, uint32_t heldCap) {
    (void)pubCap;
    (void)heldCap;
    lean_dec(req);
    int mode = test_atomic_load(&g_step_mode);
    lean_object *r = lean_alloc_ctor(0, 3, 1);
    lean_dec(ctx);
    if (mode == 1) {
        lean_ctor_set(r, 0, mk_tracked_obj(256));
        lean_ctor_set(r, 1, lean_alloc_sarray(1, 0, 0));
        lean_ctor_set(r, 2, lean_alloc_sarray(1, 0, 0));
        lean_ctor_set_uint8(r, 3 * sizeof(void *), LP_KIND_TERMINAL);
        return r;
    }
    if (mode == 2) {
        lean_ctor_set(r, 0, mk_tracked_obj(256));
        lean_ctor_set(r, 1, lean_alloc_sarray(1, 0, 0));
        lean_ctor_set(r, 2, lean_alloc_sarray(1, 0, 0));
        lean_ctor_set_uint8(r, 3 * sizeof(void *), LP_KIND_INSTALLED);
        return r;
    }
    lean_ctor_set(r, 0, mk_tracked_obj(128));
    lean_object *pub = lean_alloc_sarray(1, 56, 56);
    memset(lean_sarray_cptr(pub), 0x33, 56);
    lean_ctor_set(r, 1, pub);
    lean_ctor_set(r, 2, lean_alloc_sarray(1, 0, 0));
    lean_ctor_set_uint8(r, 3 * sizeof(void *), LP_KIND_INSTALLED);
    return r;
}

static void assert_all_codec_exports_refuse(uint32_t h) {
    assert(lp_codec_reset(h) == 0);
    assert(lp_codec_code(h, LP_CODE_NAT, 0, 0, 0, 0) == 0);
    assert(lp_codec_term(h, LP_TERM_UNIT, 0, 0, 0, 0, 0, 0) == 0);
    assert(lp_codec_handle(h, 1, 0, 102) == 0);
    assert(lp_codec_data(h, 1, 2, 0, 0) == 0);
    assert(lp_codec_frame(h, 3) == 0);
    assert(lp_codec_record(h, 1, 0) == 0);
    assert(lp_codec_number(h, 7) == 0);
    assert(lp_codec_text(h, 0, 0) == 0);
    assert(lp_codec_raw(h) == 0);
    assert(lp_codec_decode(h, 0, 0) == 0);
    assert(lp_codec_get(h, 1, 0, 0) == 0);
    assert(lp_codec_span(h, 1, 0, 0) == 0);
    assert(lp_codec_ptr(h, 1) == 0);
    assert(lp_codec_len(h, 1) == 0);
}

/* ---- 1. Stale IDs, stale nonces, cross-handle isolation, retired/invalid handles ---- */
static void test_stale_and_isolation(void) {
    assert_all_codec_exports_refuse(0);
    assert_all_codec_exports_refuse(0xdeadbeefu);

    uint32_t a = lp_open(), b = lp_open();
    assert(a != 0 && b != 0 && a != b);
    assert(lp_reserve(a, 1024, 128, 64) == LP_OK);
    assert(lp_reserve(b, 1024, 128, 64) == LP_OK);

    uint8_t *in_a = (uint8_t *)lp_in_buf(a);
    uint8_t *in_b = (uint8_t *)lp_in_buf(b);
    assert(in_a != NULL && in_b != NULL && in_a != in_b);

    in_a[0] = 0x2A;
    uint32_t ca = lp_codec_code(a, LP_CODE_NAT, 0, 0, 0, 0);
    uint32_t ta = lp_codec_term(a, LP_TERM_NAT, 0, 0, 0, 1, 0, 0);
    assert(ca != 0 && ta != 0);
    uint32_t na = lp_codec_data(a, ca, ta, 0, 0);
    assert(na != 0);
    uintptr_t pa = lp_codec_ptr(a, na);
    uint32_t la = lp_codec_len(a, na);
    assert(pa != 0 && la > 0);

    in_b[0] = 0x77;
    uint32_t cb = lp_codec_code(b, LP_CODE_NAT, 0, 0, 0, 0);
    uint32_t tb = lp_codec_term(b, LP_TERM_NAT, 0, 0, 0, 1, 0, 0);
    assert(cb != 0 && tb != 0);
    uint32_t nb = lp_codec_data(b, cb, tb, 0, 0);
    assert(nb != 0);

    /* Cross-handle isolation: resetting a must not disturb b's nodes or output nonce. */
    assert(lp_codec_reset(a) > na);
    assert(lp_codec_ptr(a, na) == 0 && lp_codec_len(a, na) == 0);
    assert(lp_codec_get(a, ca, 0, 0) == 0 && lp_codec_get(a, ta, 0, 0) == 0);
    assert(lp_codec_data(a, ca, ta, 0, 0) == 0);
    /* New IDs on a strictly exceed stale IDs. */
    uint32_t ca2 = lp_codec_code(a, LP_CODE_NAT, 0, 0, 0, 0);
    assert(ca2 > ta);

    /* b is completely intact and decodes its own payload to 0x77. */
    uintptr_t pb = lp_codec_ptr(b, nb);
    uint32_t lb = lp_codec_len(b, nb);
    assert(pb != 0 && lb > 0 && lb <= 1024);
    memcpy(in_b, (const void *)pb, lb);
    uint32_t db = lp_codec_decode(b, 1, lb);
    assert(db != 0 && lp_codec_get(b, db, 0, 0) == 5);
    uint32_t dt = lp_codec_get(b, db, 3, 0);
    assert(dt != 0 && lp_codec_get(b, dt, 1, 0) == LP_TERM_NAT);
    uint32_t sb = lp_codec_span(b, dt, 0, 0);
    assert(sb != 0 && lp_codec_len(b, sb) == 1 && *(const uint8_t *)lp_codec_ptr(b, sb) == 0x77);
    /* Previous nonce nb on b is now stale. */
    assert(lp_codec_ptr(b, nb) == 0 && lp_codec_len(b, nb) == 0);

    assert(lp_release(a) == LP_OK);
    assert(lp_release(b) == LP_OK);
    assert_all_codec_exports_refuse(a);
    assert_all_codec_exports_refuse(b);

    /* Retired handles (LP_E_TERMINAL and LP_E_CONTRACT) refuse all codec exports and leak nothing. */
    for (int mode = 1; mode <= 2; mode++) {
        test_atomic_store(&g_step_mode, mode);
        uint32_t h = lp_open();
        assert(h != 0);
        assert(lp_reserve(h, 256, 128, 64) == LP_OK);
        assert(lp_init(h) == LP_OK);
        assert(lp_codec_code(h, LP_CODE_NAT, 0, 0, 0, 0) != 0);
        int32_t expected = (mode == 1) ? LP_E_TERMINAL : LP_E_CONTRACT;
        assert(lp_dispatch(h, 0, 128, 64) == expected);
        assert(lp_lifecycle(h) == LP_RETIRED);
        assert_all_codec_exports_refuse(h);
        assert(lp_release(h) == LP_OK);
    }
    test_atomic_store(&g_step_mode, 0);
    assert(test_atomic_load(&g_live_ext) == 0);
}

/* ---- 2. Reentry into lp_codec_* while busy at sites 2..7 ---- */
static uint32_t g_reenter_handle = 0;
static uint32_t g_reenter_site = 0;
static uint32_t g_reenter_op = 0;
static uint32_t g_reenter_node = 0;
static uint32_t g_reenter_nonce = 0;
static uint32_t g_reenter_observed = 12345;

static void codec_reenter_hook(uint32_t site) {
    if (site != g_reenter_site) return;
    switch (g_reenter_op % 8u) {
    case 0: g_reenter_observed = lp_codec_reset(g_reenter_handle); break;
    case 1: g_reenter_observed = lp_codec_code(g_reenter_handle, LP_CODE_NAT, 0, 0, 0, 0); break;
    case 2: g_reenter_observed = lp_codec_raw(g_reenter_handle); break;
    case 3: g_reenter_observed = lp_codec_decode(g_reenter_handle, 0, 0); break;
    case 4: g_reenter_observed = lp_codec_get(g_reenter_handle, g_reenter_node, 0, 0); break;
    case 5: g_reenter_observed = lp_codec_span(g_reenter_handle, g_reenter_node, 0, 0); break;
    case 6: g_reenter_observed = (uint32_t)lp_codec_ptr(g_reenter_handle, g_reenter_nonce); break;
    default: g_reenter_observed = lp_codec_len(g_reenter_handle, g_reenter_nonce); break;
    }
}

static void test_codec_reentry(void) {
    test_atomic_store(&g_step_mode, 0);
    for (uint32_t site = 2; site <= 7; site++) {
        for (uint32_t op = 0; op < 8; op++) {
            uint32_t h = lp_open();
            assert(h != 0);
            assert(lp_reserve(h, 256, 128, 64) == LP_OK);
            uint8_t *in = (uint8_t *)lp_in_buf(h);
            assert(in != NULL);
            in[0] = 9;
            uint32_t c = lp_codec_code(h, LP_CODE_NAT, 0, 0, 0, 0);
            uint32_t t = lp_codec_term(h, LP_TERM_NAT, 0, 0, 0, 1, 0, 0);
            uint32_t n = lp_codec_data(h, c, t, 0, 0);
            assert(c != 0 && t != 0 && n != 0);

            g_reenter_handle = h;
            g_reenter_site = site;
            g_reenter_op = op;
            g_reenter_node = t;
            g_reenter_nonce = n;
            g_reenter_observed = 12345;

            if (site == 2) {
                lp_test_set_hook(codec_reenter_hook);
                assert(lp_init(h) == LP_E_RETIRED);
            } else {
                assert(lp_init(h) == LP_OK);
                lp_test_set_hook(codec_reenter_hook);
                if (site == 7) assert(lp_dispose(h) == LP_E_RETIRED);
                else assert(lp_dispatch(h, 0, 128, 64) == LP_E_RETIRED);
            }
            lp_test_set_hook(NULL);
            assert(g_reenter_observed == 0);
            assert(lp_lifecycle(h) == LP_RETIRED);
            assert_all_codec_exports_refuse(h);
            assert(lp_release(h) == LP_OK);
        }
    }
    /* Init failure after pre-init codec allocation: destroys codec state, refuses exports, leaks nothing. */
    {
        test_atomic_store(&g_create_fail, 1);
        uint32_t h = lp_open();
        assert(h != 0);
        assert(lp_reserve(h, 256, 128, 64) == LP_OK);
        assert(lp_codec_code(h, LP_CODE_NAT, 0, 0, 0, 0) != 0);
        assert(lp_init(h) == LP_E_CONTEXT_MOUNT);
        assert(lp_lifecycle(h) == LP_INIT_FAILED);
        assert_all_codec_exports_refuse(h);
        assert(lp_release(h) == LP_OK);

        /* Reentry during a failing lp_init must keep sticky LP_RETIRED (never downgrade to LP_INIT_FAILED). */
        uint32_t h2 = lp_open();
        assert(h2 != 0);
        assert(lp_reserve(h2, 256, 128, 64) == LP_OK);
        uint32_t c2 = lp_codec_code(h2, LP_CODE_NAT, 0, 0, 0, 0);
        assert(c2 != 0);
        g_reenter_handle = h2;
        g_reenter_site = 2;
        g_reenter_op = 1;
        g_reenter_node = c2;
        g_reenter_nonce = 0;
        g_reenter_observed = 12345;
        lp_test_set_hook(codec_reenter_hook);
        assert(lp_init(h2) == LP_E_RETIRED);
        lp_test_set_hook(NULL);
        assert(g_reenter_observed == 0);
        assert(lp_lifecycle(h2) == LP_RETIRED);
        assert_all_codec_exports_refuse(h2);
        assert(lp_release(h2) == LP_OK);
        test_atomic_store(&g_create_fail, 0);
    }
    assert(test_atomic_load(&g_live_ext) == 0);
}

/* ---- 3. Concurrent multi-instance codec isolation (exclusive per-thread handles) ---- */
#define ISOLATION_THREADS 8
#define ISOLATION_ITERS 40

static test_thread_ret_t TEST_THREAD_CALL worker_codec_isolation(void *arg) {
    int tid = *(int *)arg;
    uint8_t scratch[512];
    for (int i = 0; i < ISOLATION_ITERS; i++) {
        uint32_t h = lp_open();
        assert(h != 0);
        assert(lp_reserve(h, 1024, 128, 64) == LP_OK);
        assert(lp_init(h) == LP_OK);

        uint8_t val = (uint8_t)(((tid + 1) * 17 + i) | 1);
        uint8_t *in = (uint8_t *)lp_in_buf(h);
        assert(in != NULL);
        in[0] = val;

        uint32_t c = lp_codec_code(h, LP_CODE_NAT, 0, 0, 0, 0);
        uint32_t t = lp_codec_term(h, LP_TERM_NAT, 0, 0, 0, 1, 0, 0);
        assert(c != 0 && t != 0);
        uint32_t n = lp_codec_data(h, c, t, 0, 0);
        assert(n != 0);
        uintptr_t p = lp_codec_ptr(h, n);
        uint32_t len = lp_codec_len(h, n);
        assert(p != 0 && len > 0 && len <= sizeof(scratch));
        memcpy(scratch, (const void *)p, len);

        /* Copy back to input_buf and decode; verify round-trip matches our thread's byte. */
        memcpy(in, scratch, len);
        uint32_t d = lp_codec_decode(h, 1, len);
        assert(d != 0 && lp_codec_get(h, d, 0, 0) == 5);
        uint32_t dt = lp_codec_get(h, d, 3, 0);
        assert(dt != 0 && lp_codec_get(h, dt, 1, 0) == LP_TERM_NAT);
        uint32_t sp = lp_codec_span(h, dt, 0, 0);
        assert(sp != 0 && lp_codec_len(h, sp) == 1);
        assert(*(const uint8_t *)lp_codec_ptr(h, sp) == val);

        /* Raw frame build + encode + decode round-trip. */
        assert(lp_codec_frame(h, 3) == 1);
        assert(lp_codec_record(h, 0x2404u, t) == 1);
        uint32_t num = (uint32_t)(tid * 1000 + i);
        assert(lp_codec_number(h, num) == 1);
        in[0] = (uint8_t)('A' + (tid % 26));
        in[1] = (uint8_t)('0' + (i % 10));
        assert(lp_codec_text(h, 0, 2) == 1);
        uint32_t rn = lp_codec_raw(h);
        assert(rn != 0);
        uintptr_t rp = lp_codec_ptr(h, rn);
        uint32_t rlen = lp_codec_len(h, rn);
        assert(rp != 0 && rlen > 0 && rlen <= sizeof(scratch));
        memcpy(scratch, (const void *)rp, rlen);
        memcpy(in, scratch, rlen);
        uint32_t rd = lp_codec_decode(h, 0, rlen);
        assert(rd != 0 && lp_codec_get(h, rd, 1, 0) == 3 && lp_codec_get(h, rd, 6, 0) == 1);
        uint32_t rr = lp_codec_get(h, rd, 2, 0);
        assert(rr != 0 && lp_codec_get(h, rr, 1, 0) == 0x2404u);
        assert(lp_codec_get(h, rr, 5, 0) == num);
        uint32_t ts = lp_codec_span(h, rr, 0, 0);
        assert(ts != 0 && lp_codec_len(h, ts) == 2);
        const uint8_t *tp = (const uint8_t *)lp_codec_ptr(h, ts);
        assert(tp[0] == (uint8_t)('A' + (tid % 26)) && tp[1] == (uint8_t)('0' + (i % 10)));

        /* Interleave dispatch + reset + dispose + release. */
        assert(lp_dispatch(h, 0, 128, 64) == LP_FRAME_INSTALLED);
        assert(lp_codec_reset(h) > ts);
        assert(lp_dispose(h) == LP_OK);
        assert(lp_release(h) == LP_OK);
    }
    TEST_THREAD_RETURN;
}

/* ---- 4. Same-handle adversarial races ---- */
typedef struct {
    uint32_t handle;
    int role;
    int is_ready;
    test_atomic_int *go;
    test_atomic_int *last_code;
    test_atomic_int *last_term;
    test_atomic_int *last_node;
    test_atomic_int *last_nonce;
} RaceArg;

static test_thread_ret_t TEST_THREAD_CALL worker_same_handle_race(void *arg) {
    RaceArg *ra = (RaceArg *)arg;
    uint32_t h = ra->handle;
    while (!test_atomic_load(ra->go)) test_yield();

    for (int i = 0; i < 40; i++) {
        switch (ra->role) {
        case 0: {
            /* Builder / encoder hammering code, term, handle, data, frame, record, number, text, raw. */
            uint32_t c = lp_codec_code(h, LP_CODE_NAT, 0, 0, 0, 0);
            if (c) test_atomic_store(ra->last_code, (int)c);
            uint32_t t = lp_codec_term(h, LP_TERM_NAT, 0, 0, 0, 1, 0, 0);
            if (t) test_atomic_store(ra->last_term, (int)t);
            uint32_t nc = lp_codec_code(h, LP_CODE_NAMED, 0, 0, 0, 4);
            (void)lp_codec_handle(h, nc, 0, 102);
            uint32_t n = lp_codec_data(h, c ? c : (uint32_t)test_atomic_load(ra->last_code),
                                       t ? t : (uint32_t)test_atomic_load(ra->last_term), 0, 0);
            if (n) test_atomic_store(ra->last_nonce, (int)n);
            (void)lp_codec_frame(h, 3);
            (void)lp_codec_record(h, 0x2404u, t);
            (void)lp_codec_number(h, (uint32_t)i);
            (void)lp_codec_text(h, 0, 0);
            uint32_t rn = lp_codec_raw(h);
            if (rn) test_atomic_store(ra->last_nonce, (int)rn);
            break;
        }
        case 1: {
            /* Decoder / inspector hammering decode, get, span, ptr, len (never dereferencing unleased ptr). */
            uint32_t d0 = lp_codec_decode(h, 0, 32);
            if (d0) test_atomic_store(ra->last_node, (int)d0);
            uint32_t d1 = lp_codec_decode(h, 1, 32);
            if (d1) test_atomic_store(ra->last_node, (int)d1);
            uint32_t id = (uint32_t)test_atomic_load(ra->last_node);
            if (!id) id = (uint32_t)test_atomic_load(ra->last_term);
            (void)lp_codec_get(h, id, 0, 0);
            (void)lp_codec_get(h, id, 1, 0);
            (void)lp_codec_get(h, id, 2, 0);
            (void)lp_codec_get(h, id, 3, 0);
            uint32_t sp = lp_codec_span(h, id, 0, 0);
            if (sp) test_atomic_store(ra->last_nonce, (int)sp);
            uint32_t nonce = (uint32_t)test_atomic_load(ra->last_nonce);
            (void)lp_codec_ptr(h, nonce);
            (void)lp_codec_len(h, nonce);
            break;
        }
        case 2: {
            /* Mutator hammering lp_codec_reset and lp_reserve (reallocating input_buf!). */
            if ((i & 1) == 0) (void)lp_codec_reset(h);
            else (void)lp_reserve(h, 128u + (uint32_t)((i % 8) * 64), 128, 64);
            break;
        }
        default: {
            /* Lifecycle / terminator hammering lp_dispatch (when ready), lp_lifecycle, lp_dispose, lp_release. */
            if (i < 15) {
                if (ra->is_ready) (void)lp_dispatch(h, 0, 128, 64);
                else (void)lp_lifecycle(h);
            } else if (i == 15) {
                if (ra->is_ready) (void)lp_dispose(h);
                (void)lp_release(h);
            } else {
                /* Post-dispose/release hammering to exercise stale-handle rejection under contention. */
                (void)lp_codec_reset(h);
                (void)lp_codec_code(h, LP_CODE_NAT, 0, 0, 0, 0);
                (void)lp_codec_ptr(h, (uint32_t)test_atomic_load(ra->last_nonce));
                (void)lp_release(h);
            }
            break;
        }
        }
    }
    TEST_THREAD_RETURN;
}

static void test_same_handle_adversarial_races(void) {
    test_atomic_store(&g_step_mode, 0);
    for (int is_ready = 0; is_ready <= 1; is_ready++) {
        for (int round = 0; round < 30; round++) {
            uint32_t h = lp_open();
            assert(h != 0);
            assert(lp_reserve(h, 256, 128, 64) == LP_OK);
            uint8_t *in = (uint8_t *)lp_in_buf(h);
            assert(in != NULL);
            memset(in, 0, 256);
            in[0] = 0x41;
            if (is_ready) assert(lp_init(h) == LP_OK);

            test_atomic_int go = 0;
            test_atomic_int last_code = 0;
            test_atomic_int last_term = 0;
            test_atomic_int last_node = 0;
            test_atomic_int last_nonce = 0;

            RaceArg args[4];
            test_thread_t ts[4];
            for (int t = 0; t < 4; t++) {
                args[t] = (RaceArg){h, t, is_ready, &go, &last_code, &last_term, &last_node, &last_nonce};
                assert(test_thread_create(&ts[t], worker_same_handle_race, &args[t]) == 0);
            }
            test_atomic_store(&go, 1);
            for (int t = 0; t < 4; t++) assert(test_thread_join(ts[t]) == 0);

            /* Drain handle cleanly if terminator thread raced ahead/behind. */
            (void)lp_dispose(h);
            (void)lp_release(h);
            assert(lp_lifecycle(h) == 0);
            assert_all_codec_exports_refuse(h);
        }
    }
    assert(test_atomic_load(&g_live_ext) == 0);
}

int main(void) {
    /* 1. Multi-instance concurrent isolation first (also exercises concurrent module init). */
    {
        test_thread_t threads[ISOLATION_THREADS];
        int tids[ISOLATION_THREADS];
        for (int t = 0; t < ISOLATION_THREADS; t++) {
            tids[t] = t;
            assert(test_thread_create(&threads[t], worker_codec_isolation, &tids[t]) == 0);
        }
        for (int t = 0; t < ISOLATION_THREADS; t++) {
            assert(test_thread_join(threads[t]) == 0);
        }
        assert(test_atomic_load(&g_inits) == 1);
        assert(test_atomic_load(&g_live_ext) == 0);
    }

    /* 2. Stale IDs/nonces, cross-handle isolation, invalid/retired handles. */
    test_stale_and_isolation();

    /* 3. Reentry into lp_codec_* at sites 2..7. */
    test_codec_reentry();

    /* 4. Same-handle adversarial races across LP_UNINIT and LP_READY. */
    test_same_handle_adversarial_races();

    int created = test_atomic_load(&g_total_ext_created);
    int finalized = test_atomic_load(&g_total_ext_finalized);
    int live = test_atomic_load(&g_live_ext);
    printf("PASS: codec_thread_safety (inits=%d created=%d finalized=%d live=%d)\n",
           test_atomic_load(&g_inits), created, finalized, live);
    assert(created > 0 && created == finalized && live == 0);
    return 0;
}
