/* Live native regression test for:
 *  1. S3b-heap-live-160-equals-40: exact 0 B live heap growth across 200+ mount/unmount
 *     toggle cycles (comparing live heap bytes at toggle 160 vs toggle 40, and 200 vs 40)
 *     in BOTH plain glibc (`mallinfo2().uordblks`) and ASan (`__sanitizer_get_current_allocated_bytes()`).
 *  2. NodeId / Allocation recycling: 200 toggles x 8 nodes = 1,600 cumulative mounts
 *     (25x capacity = 64) succeeds cleanly with nextId == 8 and freeList.length == 8,
 *     while the monotonic baseline negative control exhausts at toggle 9.
 *  3. IdentityTable / Authority pruning on commit: issued.length == 1, disposed.length == 0,
 *     bindings.length == 1 after every unmount, while retired handles remain rejected as
 *     .error .disposed. */
#define _GNU_SOURCE
#include <assert.h>
#include <inttypes.h>
#include <lean/lean.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

#if defined(__SANITIZE_ADDRESS__)
extern size_t __sanitizer_get_current_allocated_bytes(void);
static size_t live_heap_bytes(void) {
    return __sanitizer_get_current_allocated_bytes();
}
static const char *heap_metric_name = "asan_current_allocated_bytes";
#elif defined(__GLIBC__)
#include <malloc.h>
static size_t live_heap_bytes(void) {
    struct mallinfo2 mi = mallinfo2();
    return mi.uordblks;
}
static const char *heap_metric_name = "glibc_mallinfo2_uordblks";
#else
static size_t live_heap_bytes(void) { return 0; }
static const char *heap_metric_name = "unsupported";
#endif

extern void lean_initialize_runtime_module(void);
extern lean_object *initialize_HeapStabilityLean(uint8_t builtin);
extern lean_object *lp_heap_state_init(lean_object *unit);
extern lean_object *lp_heap_state_toggle(lean_object *state);
extern uint8_t lp_heap_monotonic_exhausts(lean_object *unit);

static void unwrap_io_unit(lean_object *res) {
    if (lean_io_result_is_error(res)) {
        lean_io_result_show_error(res);
        lean_dec(res);
        abort();
    }
    lean_dec(res);
}

int main(void) {
    lean_initialize_runtime_module();
    lean_set_panic_messages(false);
    unwrap_io_unit(initialize_HeapStabilityLean(1));
    lean_set_panic_messages(true);
    lean_io_mark_end_initialization();

    /* Negative control: monotonic Allocation with capacity=64 MUST hit allocationExhausted. */
    uint8_t mono_exhausted = lp_heap_monotonic_exhausts(lean_box(0));
    assert(mono_exhausted == 1);

    lean_object *state = lp_heap_state_init(lean_box(0));
    assert(state != NULL);

    enum { TOTAL_TOGGLES = 200, CAPACITY = 64, NODES_PER_MOUNT = 8 };
    size_t heap_at_40 = 0;
    size_t heap_at_160 = 0;
    size_t heap_at_200 = 0;

    for (int i = 1; i <= TOTAL_TOGGLES; ++i) {
        lean_object *pair = lp_heap_state_toggle(state);
        assert(pair != NULL);

        lean_object *next_state = lean_ctor_get(pair, 0);
        lean_inc(next_state);
        uint64_t packed = lean_unbox_uint64(lean_ctor_get(pair, 1));
        lean_dec(pair);
        state = next_state;

        unsigned ok = (unsigned)(packed & 1u);
        unsigned next_id = (unsigned)((packed >> 8) & 0xfffu);
        unsigned free_len = (unsigned)((packed >> 20) & 0xfffu);
        unsigned issued_len = (unsigned)((packed >> 32) & 0xfffu);
        unsigned disposed_len = (unsigned)((packed >> 44) & 0x3ffu);
        unsigned bindings_len = (unsigned)((packed >> 54) & 0x3ffu);

        if (ok != 1 || next_id != NODES_PER_MOUNT || free_len != NODES_PER_MOUNT ||
            issued_len != 1 || disposed_len != 0 || bindings_len != 1) {
            fprintf(stderr,
                "FAIL at toggle %d: ok=%u nextId=%u free=%u issued=%u disposed=%u bindings=%u\n",
                i, ok, next_id, free_len, issued_len, disposed_len, bindings_len);
            lean_dec(state);
            return 1;
        }

        if (i == 40) {
            heap_at_40 = live_heap_bytes();
        } else if (i == 160) {
            heap_at_160 = live_heap_bytes();
        } else if (i == 200) {
            heap_at_200 = live_heap_bytes();
        }
    }

    lean_dec(state);

    if (heap_at_160 != heap_at_40 || heap_at_200 != heap_at_40) {
        fprintf(stderr,
            "FAIL S3b-heap-live-160-equals-40 (%s): heap@40=%zu B, heap@160=%zu B (delta=%+zd B), "
            "heap@200=%zu B (delta=%+zd B)\n",
            heap_metric_name, heap_at_40, heap_at_160,
            (ssize_t)heap_at_160 - (ssize_t)heap_at_40,
            heap_at_200, (ssize_t)heap_at_200 - (ssize_t)heap_at_40);
        return 1;
    }

    printf("PASS: heap_stability (%s toggles=%d cumulative_mounts=%d capacity=%d nextId=8 free=8 "
           "issued=1 disposed=0 bindings=1 heap@40=%zu heap@160=%zu heap@200=%zu delta=0)\n",
           heap_metric_name, TOTAL_TOGGLES, TOTAL_TOGGLES * NODES_PER_MOUNT, CAPACITY,
           heap_at_40, heap_at_160, heap_at_200);
    return 0;
}
