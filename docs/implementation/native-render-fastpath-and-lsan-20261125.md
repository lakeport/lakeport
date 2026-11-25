# Native Render Incremental Fast Path & Fontconfig LSan Teardown (2026-11-25)

This document records the design, fail-closed invariants, differential verification,
paired microbenchmark evidence, and strict zero-suppression LSan verification for:

1. The fail-closed incremental native render fast path and stage profiler in
   [`native_style_engine.c`](../../packages/lakeport-host/native/native_style_engine.c)
   and [`layout_native.c`](../../packages/lakeport-desktop/linux/layout_native.c).
2. Explicit process-global Linux text-stack teardown (`lp_native_text_shutdown`) in
   [`text_pango_native.c`](../../packages/lakeport-desktop/linux/text_pango_native.c),
   eliminating `fontconfig_init_lsan.supp` from all Linux native test runners.

---

## 1. Architecture & Public API Additions

All existing C ABI signatures in `native_style_engine.h`, `layout_native.h`,
`lp2_wire_native.h`, and `text_pango_native.h` remain unchanged and backward-compatible.

### 1.1 Monotonic Mirror Revision (`LpViewMirror.revision`)

[`lp2_wire_native.h`](../../packages/lakeport-host/native/lp2_wire_native.h) and
[`lp2_wire_native.c`](../../packages/lakeport-host/native/lp2_wire_native.c) add a
process-unique, atomically incremented `uint64_t revision` field to `LpViewMirror`.
Every mutation entry point bumps `mirror->revision`:

- `lp_mirror_init` / `lp_mirror_reset`
- `lp_mirror_apply_op` (successful structural/attribute/text op)
- `lp_mirror_install_reply`
- `lp_mirror_clone`
- `lp_mirror_observe_input`

This gives `lp_native_frame_build` an O(1) proof that neither mirror topology nor any
control text/attribute value changed since the cached frame was built, without scanning
the mirror or cloning it on fast-path hits.

### 1.2 Three Fail-Closed Incremental Fast Paths

`LpNativeEngine` caches the last committed `LpNativeFrame *` together with a request
fingerprint (mirror pointer, `mirror->revision`, `mirror->generation`, stylesheet
pointer & version, viewport dimensions/scale/dark-mode, host epoch, non-hover
interaction state, selection array, scroll snapshot, and motion/animation status).

Before taking any fast path, the engine enforces global fail-closed gates:

- Fast path enabled (`lp_native_engine_fast_path_enabled(engine) == true`)
- Cached frame exists and is compatible with `req->host_epoch`, `req->mirror`,
  `req->mirror->revision`, `req->mirror->generation`, `req->stylesheet`,
  `req->viewport`, `req->selections`, and all non-hover `LpInteractionState` fields
  (`focus_id`, `active_id`, `pressed_id`, `target_id`, `checked_ids`, `dir`)
- `diag == NULL` (requests asking for a diagnostics sink always rebuild so every
  diagnostic callback fires identically)
- No active CSS transitions, animations, view transitions, or FLIP transition inputs
  (`motion_policy == LP_NATIVE_MOTION_AT_REST`, `!last->animations_running`,
  `!last->view_transition_active`, `!has_flip_state`)
- `sample_time_ms` matches the cached frame whenever time-dependent state could exist

When those gates hold, three fast paths are evaluated in order:

1. **Path 1 — Exact No-Op Frame Reuse (`noop_hits`)**
   - Condition: `hover_id` and `scrolls[0..scroll_count)` are bit-for-bit identical to
     the cached frame.
   - Action: Atomically retain and return the cached `LpNativeFrame *` with zero mirror
     cloning, zero selector matching, and zero layout/text shaping.

2. **Path 2 — In-Place Scroll-Only Update (`scroll_only_hits`)**
   - Condition: `hover_id` unchanged, scroll vector changed, caller holds the sole
     external reference (`last_frame->refs == 1` aside from the engine cache, ensuring
     no aliasing mutation of another retained snapshot), and the cached frame has:
     - `!has_scroll_driven_anim` (no `animation-timeline: scroll()/view()`)
     - `!has_anchor_positioned_nodes` (no CSS Anchor Positioning `position-anchor`)
     - `!stylesheet->has_scroll_state_queries` (no `@container scroll-state(...)`)
   - Action: Calls `lp_styled_doc_update_scrolls_inplace(...)` in
     [`layout_native.c`](../../packages/lakeport-desktop/linux/layout_native.c) using
     cached `scroll_nodes` and `sticky_nodes` pointer arrays recorded during the full
     build. Re-applies the exact same `compute_scroll_bounds` clamping and
     `lp_scroll_snap_resolve` logic and refreshes `paint_facts.sticky_{dx,dy}` in
     `O(scroll_nodes + sticky_nodes)` time.

3. **Path 3 — Conservative Non-Matching Hover Fast Path (`hover_state_hits`)**
   - Condition: `scrolls` unchanged (or simultaneously handled when scroll-eligible),
     `hover_id` changed from `built_hover_id` to `new_hover_id`, and stylesheet
     pre-indexing proves no active `:hover` rule can change match outcome on the
     symmetric-difference ancestor chain `Delta(built_hover_id, new_hover_id)`.
   - Pre-indexing on `LpNativeStylesheet` build extracts:
     - All rules containing `:hover` (including negated `:not(:hover)` and relational
       `:has(...:hover)` selectors)
     - A conservative `has_scoped_hover` flag (`@scope` rules containing `:hover`
       immediately fail closed to full rebuild)
   - On hover transition:
     - If the stylesheet contains zero `:hover` rules, always hits fast path.
     - Otherwise computes `Delta = Ancestors(built_hover_id) XOR Ancestors(new_hover_id)`
       and tests every media-active `:hover` rule against nodes in `Delta` (and fails
       closed whenever a `:has(...:hover)` rule could match any ancestor of `Delta`).
     - If no `:hover` rule is affected, updates the cached interaction hover ID in place
       (requiring exclusive ownership if mutating frame metadata, or reusing cleanly)
       with zero mirror clone or layout.

### 1.3 Fail-Closed Invariant Matrix

| Trigger / Condition | Expected Path | Verified By |
|---|---|---|
| Identical request, at rest | Path 1 (`noop_hits`) | `native_render_fastpath_test.c` |
| Scroll change, `refs == 1`, plain/sticky/scroll-snap tree | Path 2 (`scroll_only_hits`) | `native_render_fastpath_test.c` |
| Scroll change while caller holds extra `lp_native_frame_retain` (`refs > 1`) | Full rebuild (no aliasing mutation) | `native_render_fastpath_test.c` |
| Scroll change with `animation-timeline: scroll()/view()` | Full rebuild | `native_render_fastpath_test.c` |
| Scroll change with CSS anchor-positioned node (`position-anchor`) | Full rebuild | `native_render_fastpath_test.c` |
| Scroll change with `@container scroll-state(...)` in stylesheet | Full rebuild | `native_style_engine.c` index gate |
| Hover move between non-`:hover` nodes or siblings inside already-hovered ancestor | Path 3 (`hover_state_hits`) | `native_render_fastpath_test.c` |
| Hover entering/leaving `.btn:hover`, `.card:hover`, `.chip:not(:hover)`, `.row:has(.item:hover)` | Full rebuild | `native_render_fastpath_test.c` |
| Hover matching an active `@media`-gated `:hover` rule | Full rebuild | `native_render_fastpath_test.c` |
| Hover with `@scope` `:hover` rule in stylesheet | Full rebuild | `native_style_engine.c` index gate |
| `lp_mirror_observe_input`, `lp_mirror_apply_op`, `lp_mirror_reset` | Full rebuild (`revision` mismatch) | `native_render_fastpath_test.c` |
| Focus / active / checked / selection / viewport / dark-mode / stylesheet change | Full rebuild | `native_render_fastpath_test.c` + 160-step fuzz |
| Non-NULL diagnostics sink or `lp_native_engine_set_fast_path(eng, false)` | Full rebuild | `native_render_fastpath_test.c`, `native_frame_lifetime_test.c` |

### 1.4 Stage Profiler & Fast-Path Toggle API

Added to [`native_style_engine.h`](../../packages/lakeport-host/native/native_style_engine.h):

```c
typedef struct {
    uint64_t frames_total;
    uint64_t fast_path_hits;
    uint64_t full_rebuilds;
    uint64_t clone_ns;
    uint64_t style_layout_ns;
    uint64_t scroll_only_hits;
    uint64_t hover_state_hits;
    uint64_t noop_hits;
} LpNativeFrameStats;

void lp_native_engine_stats(const LpNativeEngine *engine, LpNativeFrameStats *out);
void lp_native_engine_stats_reset(LpNativeEngine *engine);
void lp_native_engine_set_fast_path(LpNativeEngine *engine, bool enabled);
bool lp_native_engine_fast_path_enabled(const LpNativeEngine *engine);
```

Fault-injection unit tests that intentionally replay identical failing requests
(`packages/lakeport-host/tests/native_frame_lifetime_test.c`,
`packages/lakeport-desktop/windows/owning_frame_dwrite_test.c`) explicitly disable the
fast path via `lp_native_engine_set_fast_path(engine, false)` before fault-injection
blocks so their identical-request error-path assertions remain deterministic.

---

## 2. Paired Microbenchmark Results (500-Node & 2,000-Node Trees)

Built with `gcc -std=c11 -O2 -Wall -Wextra -Werror` via
[`run_native_render_fastpath_tests.sh`](../../packages/lakeport-desktop/linux/tests/run_native_render_fastpath_tests.sh).
Every scenario executes **200 paired iterations** (5 warmup iterations discarded) on an
uncontested CPU, comparing `fast_eng` (fast path enabled) against `ref_eng` (fast path
disabled via `lp_native_engine_set_fast_path(ref_eng, false)`) back-to-back per
iteration. Stage breakdown (`Clone avg`, `Style+Layout avg`) is reported directly from
`LpNativeFrameStats` on `ref_eng`.

Raw evidence logs are archived under
`/home/ubuntu/.cache/lakeport/tasks/wave3-subagent-3c/fastpath-test/evidence/`.

### 2.1 500-Node Realistic Tree (`actual_layout_nodes=505`, `mirror_nodes=501`)

| Scenario | Full p50 (µs) | Full p95 (µs) | Fast p50 (µs) | Fast p95 (µs) | Speedup (p50) | Clone avg (µs) | Style+Layout avg (µs) |
|---|---:|---:|---:|---:|---:|---:|---:|
| `noop` | 113,913.03 | 156,527.32 | 2.69 | 4.75 | **42,362.6x** | 4,212.84 | 106,531.66 |
| `scroll_only` | 102,249.13 | 148,140.81 | 6.53 | 11.34 | **15,656.0x** | 4,053.83 | 100,394.03 |
| `hover_nonmatch` | 107,364.54 | 144,931.25 | 11.91 | 23.73 | **9,016.2x** | 4,015.01 | 99,249.74 |
| `full_edit` | 114,336.42 | 161,714.59 | 114,529.52 | 167,729.66 | **1.0x** | 4,912.07 | 107,976.34 |

### 2.2 2,000-Node Realistic Tree (`actual_layout_nodes=2005`, `mirror_nodes=2001`)

| Scenario | Full p50 (µs) | Full p95 (µs) | Fast p50 (µs) | Fast p95 (µs) | Speedup (p50) | Clone avg (µs) | Style+Layout avg (µs) |
|---|---:|---:|---:|---:|---:|---:|---:|
| `noop` | 534,977.21 | 770,179.74 | 2.69 | 4.58 | **198,802.4x** | 33,839.64 | 500,184.06 |
| `scroll_only` | 633,712.48 | 1,609,986.72 | 7.26 | 15.14 | **87,336.3x** | 52,040.04 | 701,037.25 |
| `hover_nonmatch` | 546,319.71 | 802,736.93 | 12.55 | 22.82 | **43,538.4x** | 35,282.01 | 512,278.39 |
| `full_edit` | 506,739.95 | 666,604.65 | 516,606.88 | 658,911.33 | **1.0x** | 34,386.52 | 453,725.88 |

### 2.3 Key Scaling Observations

- Full rebuilds scale roughly linearly with node count (~110 ms at 505 nodes to ~535 ms
  at 2,005 nodes), dominated by style/layout/text shaping (~93% of frame time) and
  mirror cloning (~4–7%).
- Fast-path latencies stay constant / sub-linear as tree size quadruples:
  - `noop`: `2.69 µs` at 505 nodes vs `2.69 µs` at 2,005 nodes (`O(1)`)
  - `scroll_only`: `6.53 µs` at 505 nodes vs `7.26 µs` at 2,005 nodes
    (`O(scroll_nodes + sticky_nodes)`)
  - `hover_nonmatch`: `11.91 µs` at 505 nodes vs `12.55 µs` at 2,005 nodes
    (`O(depth * active_hover_rules)`)
- `full_edit` exhibits no measurable regression (`1.0x`), confirming the fingerprint and
  hover-index checks add negligible overhead on cache misses.

---

## 3. Fontconfig 320-Byte LSan Shutdown Leak Fix

### 3.1 Root Cause & Before-State Reproduction

When Linux native tests initialize PangoCairo/Fontconfig (`FcInit`) and exit without
releasing Cairo's static font-map/FT caches and Fontconfig's process-global XML config
caches (`FcFini()`), LeakSanitizer reports a deterministic **320-byte leak in 3
allocations** (256 bytes direct in 1 object + 64 bytes indirect in 2 objects) rooted in
`FcInit -> XML_ParseBuffer` inside `libfontconfig.so.1`.

Previously, two test runners masked this leak via
`LSAN_OPTIONS="suppressions=.../fontconfig_init_lsan.supp"`:
- [`run_structural_layout_tests.sh`](../../packages/lakeport-desktop/linux/tests/run_structural_layout_tests.sh)
- [`run_native_text_extraction_tests.sh`](../../packages/lakeport-desktop/linux/tests/run_native_text_extraction_tests.sh)

Reproducing the before-state with `run_fontconfig_init_leak_repro.sh` (or running
`structural_layout_test` / `native_text_extraction_test` with `LP_SKIP_FC_FINI=1` and
`unset LSAN_OPTIONS`) reproduces the exact 320-byte / 3-allocation leak.

### 3.2 Fix

1. Added `lp_native_text_shutdown(void)` to
   [`text_pango_native.h`](../../packages/lakeport-desktop/linux/text_pango_native.h)
   and [`text_pango_native.c`](../../packages/lakeport-desktop/linux/text_pango_native.c).
   When all live Lakeport Pango measurers have been destroyed (`lp_pango_live_providers == 0`),
   it calls `cairo_debug_reset_static_data()` followed by `lp_pango_global_shutdown()`.
2. Guarded `FcFini()` inside `lp_pango_global_shutdown()` with a static
   `lp_fc_initialized` flag so `lp_native_text_shutdown()` is strictly idempotent and
   safe to call both mid-process (followed by re-initialization) and at process exit.
3. Wired `lp_native_text_shutdown()` into:
   - [`structural_layout_test.c`](../../packages/lakeport-desktop/linux/tests/structural_layout_test.c)
   - [`native_text_extraction_test.c`](../../packages/lakeport-desktop/linux/tests/native_text_extraction_test.c)
   - [`lsan_pango_teardown_test.c`](../../packages/lakeport-desktop/linux/tests/lsan_pango_teardown_test.c)
     (expanded to exercise Cairo image-surface `pango_cairo_show_layout` paint,
     mid-process shutdown & re-initialization, and repeated idempotent final teardown)
   - [`native_render_fastpath_test.c`](../../packages/lakeport-desktop/linux/tests/native_render_fastpath_test.c)
4. Removed `fontconfig_init_lsan.supp` from both `run_structural_layout_tests.sh` and
   `run_native_text_extraction_tests.sh`, replacing it with explicit
   `unset LSAN_OPTIONS` and `ASAN_OPTIONS=detect_leaks=1:abort_on_error=1 UBSAN_OPTIONS=halt_on_error=1`.
   Zero test runners in the repository now reference `fontconfig_init_lsan.supp`.

### 3.3 Before / After LSan Comparison

| Metric | Before (without teardown / `LP_SKIP_FC_FINI=1`) | After (`lp_native_text_shutdown()`) |
|---|---|---|
| Leaked bytes (`libfontconfig.so.1` `FcInit` / `XML_ParseBuffer`) | **320 bytes** (256 B direct, 64 B indirect) in 3 allocations | **0 bytes** in 0 allocations |
| LSan suppression files active in Linux test runners | `fontconfig_init_lsan.supp` in 2 runners | **0 suppressions** (`unset LSAN_OPTIONS`) |
| `ASAN_OPTIONS` / `UBSAN_OPTIONS` | `detect_leaks=1` with suppression | `detect_leaks=1:abort_on_error=1` / `halt_on_error=1` |

---

## 4. Verification Summary

All suites below were compiled with `-Wall -Wextra -Werror` and executed with strict
ASan/UBSan/LSan (`unset LSAN_OPTIONS`, `detect_leaks=1`) with **0 failures and 0 bytes
leaked**:

| Suite / Command | Result | Notes |
|---|---|---|
| `bash packages/lakeport-desktop/linux/tests/run_native_render_fastpath_tests.sh` | **PASS (2,728 checks, 0 failures)** | Targeted equivalence + fail-closed invariants + 160-step randomized fuzz (`fast_hits=78 [noop=28 scroll=30 hover=20] full=82`), strict LSan clean |
| `bash packages/lakeport-desktop/linux/tests/run_lsan_pango_teardown_tests.sh` | **PASS** | 4 lifecycle cycles + Cairo paint + mid-process shutdown/re-init + idempotent teardown, 0 suppressions |
| `bash packages/lakeport-desktop/linux/tests/run_structural_layout_tests.sh` | **PASS (10/10)** | Strict `detect_leaks=1:abort_on_error=1`, 0 suppressions |
| `bash packages/lakeport-desktop/linux/tests/run_native_text_extraction_tests.sh` | **PASS** | Strict 0-suppression LSan + platform-free C11 compile (`native_text.c`, `native_style_engine.c`, `layout_native.c`) + C++17 header compile |
| `bash packages/lakeport-desktop/linux/tests/run_selectors_native_tests.sh` | **PASS (360/360)** | Full selector conformance |
| `CC=clang bash packages/lakeport-desktop/linux/tests/run_layout_native_tests.sh` | **PASS (207/207)** | Full layout conformance under Clang ASan/UBSan |
| `bash packages/lakeport-desktop/linux/tests/run_placeholder_native_tests.sh` | **PASS (116/116)** | Strict `detect_leaks=1`, 0 suppressions |
| `python3 scripts/check-docs-hygiene.py --strict-baseline --check-fragments` | **PASS** | Exit 0, zero new broken links or fragments |
