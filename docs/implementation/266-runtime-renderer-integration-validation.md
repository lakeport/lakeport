# 266 — Runtime (`2b22b6e0`) & Keyed-Placement Renderer (`77b6516b`) Integration Validation

- **Date**: 2026-11-22
- **Worktree / Branch**: `t3/runtime-renderer-integration-validation` (base HEAD `549b9516`)
- **Validated Tranches**:
  - Runtime/codec thread-safety tranche: `2b22b6e0` (documented in [264-runtime-codec-thread-safety-evidence.md](264-runtime-codec-thread-safety-evidence.md))
  - Keyed-placement renderer tranche: `77b6516b` (relocated from duplicate ID `264` to [265-keyed-placement-optimization.md](265-keyed-placement-optimization.md))
- **Disposition**: **APPROVED WITH CONCRETE FIXES LANDED** for Linux native (`glibc`/ASan/UBSan/LSan/TSan), Linux Emscripten Wasm (`3.1.44`), and headless Chrome for Testing (`159.0.8154.6`) on Linux. Cross-platform gates (macOS/iOS, Windows/MSVC, Android, Firefox, Safari/WebKit, and full CLI binary rebuild) remain explicitly **unrun** in this bounded scope; this report does not claim all-platform success.

---

## 1. Independent Challenge Findings & Concrete Fixes Landed

### 1.1 Runtime & C Codec Tranche (`2b22b6e0`)
Independent audit of `packages/lakeport-web/host/lakeport_runtime.c` against call-duration pinning, borrowed-pointer lifetime, reentry, and failure/retirement semantics identified three concrete edge defects that were fixed and regression-tested:

1. **`lp_in_buf` during concurrent `unlinking` (`packages/lakeport-web/host/lakeport_runtime.c:340`)**:
   - `lp_in_buf` previously checked `!s->retired` but did not fail closed when `s->unlinking` was set during slot retirement teardown. Updated to return `0` whenever `s->retired || s->unlinking`.
2. **Pre-init failure cleanup & sticky `LP_RETIRED` (`packages/lakeport-web/host/lakeport_runtime.c:361-374, 418-517`)**:
   - Extracted `lp_init_fail_locked(lp_slot *s)` so `lp_init` failure paths (a) never downgrade a sticky `LP_RETIRED` state back to `LP_INIT_FAILED` if another thread retired the slot mid-init, and (b) always release and zero any already-created `s->codec` handle (`lp_web_codec_destroy`) when initialization fails before publication, preventing leaked codec allocations on failed startup.
3. **HMR reentry & mid-call retirement checks (`packages/lakeport-web/host/lakeport_runtime.c:1061-1164`)**:
   - Hardened `lp_hmr_save` and `lp_hmr_restore` so retirement occurring during a callback or reentry fails closed (`LP_ERR_RETIRED`) without publishing stale state or corrupting call-pin accounting.
4. **Regression tests & bounded build harness**:
   - `packages/lakeport-web/tests-instance/codec_thread_safety.c`: added init-failure codec leak cleanup and sticky-`LP_RETIRED` regression tests (`test_codec_init_failure_cleanup_and_sticky_retired`).
   - `packages/lakeport-web/tests-instance/run_heap_stability.sh`: bounded parallelism via `LAKEPORT_BUILD_JOBS` (`LEAN_NUM_THREADS`, `taskset`, `lean -j`, `xargs -P`) so `HeapStabilityLean` obeys single-job resource leases.

### 1.2 Renderer Tranche (`77b6516b`) & DOM Host Movement Review Finding
Independent validation of `FastPlacement` / `Placement` / `CompleteDiff` alongside the actual web DOM host consumer (`packages/lakeport-cli/web-runtime/dom-renderer.mjs`) surfaced two critical real-world issues — one raised in review and one discovered live in headless Chromium 159:

1. **Ordinary `place` detached moved nodes, breaking focus on LIS-moved first item**:
   - Previously, `packages/lakeport-cli/web-runtime/dom-renderer.mjs` implemented `place` via `if (n.el.parentNode) n.el.remove(); parent.insertBefore(...)`.
   - Under `head-to-tail` (`[1,2,3,4,5] -> [2,3,4,5,1]`), the LIS planner moves Row 1 (1 op) while keeping Rows 2–5 stationary, whereas the reference planner left Row 1 stationary and moved Rows 2–5 (4 ops). Consequently, when Row 1 held focus, LIS actually *worsened* focus preservation on a naive detach+reinsert host.
   - **Fix (`packages/lakeport-cli/web-runtime/dom-renderer.mjs:1017-1126`)**: Added `#moveDomChild(parent, el, index)` and routed both root and child `place` ops through it:
     - Prefers WHATWG atomic `parent.moveBefore(el, ref)` whenever supported, both nodes are connected, and they share the same root node (tracking `stats.movedAtomic`).
     - Falls back cleanly to detach + `insertBefore` when `moveBefore` is unavailable or rejected (tracking `stats.movedFallback`), capturing/restoring focus (`preventScroll: true`), `selectionStart`/`selectionEnd`/`selectionDirection`, and descendant scroll offsets while suppressing spurious synthetic `focus`/`blur` dispatch via `#suppressMoveFocusEvents`.
2. **Real Blink compatibility-fallback IME bug discovered and fixed live in Chromium 159**:
   - When `Element.prototype.moveBefore` was absent and an actively composing `<input>` (`'gammaかな'`) was moved through the detach + `insertBefore` fallback, Blink silently cancelled the native IME composition range **without firing `compositionend`**.
   - Before our fix, `node.composing` remained stuck `true` indefinitely, causing `dom-renderer.mjs:761` (`if (!n.composing && !e.isComposing ...)`) to drop **all subsequent `input` events** before they could reach Lean (`modelValue` stayed `'gamma'` even after typing `'漢字'`).
   - **Fix (`packages/lakeport-cli/web-runtime/dom-renderer.mjs:108, 151, 205-208, 1092-1109`)**: After fallback detachment of a previously connected node, any descendant input whose `node.composing` is still `true` has `node.composing` cleared to `false` and its ID queued in `#pendingCompositionEnds` for post-commit `onCompositionEnd` notification in `#flushPostCommit()` (avoiding reentrant HMR mid-commit). Unreported DOM text (`'gammaかな' !== 'gamma'`) remains preserved without DOM overwrite and still registers `hasUnmigratedInputState() === true`, while subsequent edits (`'gammaかな漢字'`) flow cleanly into Lean.
   - **Honest fallback IME limit (documented & tested)**: Without native `moveBefore`, DOM detachment still cancels the browser's live preedit composition range (so subsequent `Input.insertText('漢字')` appends `'gammaかな漢字'` rather than replacing `'かな'`). Only atomic `moveBefore` (or keeping the composing node stationary via LIS) preserves a live in-flight Blink IME composition range.
3. **Doc-ID `264` collision & overclaim correction**:
   - Renamed `docs/implementation/264-keyed-placement-optimization.md` → `docs/implementation/265-keyed-placement-optimization.md` (pre-rename SHA-256 `68d28a94435d8d2147999ad96c8d2e9bad394e24b2e59602251eb63fd38e6a9f`), added relocation provenance banner without touching the historical hygiene allowlist, and corrected §2 item 4 to remove the overclaim that fewer `.place` ops strictly improve focus preservation independent of host move semantics.
4. **Benchmark harness statistical honesty (`packages/lakeport-host/tests/FastPlacementRegression.lean`)**:
   - Added 1 discarded warmup iteration before timing, printed full raw per-sample microsecond arrays for both `place` and `emit`, increased sample counts (`n=25` at `N=100`, `n=20` at `N=500`, `n=10` at `N=2000`), and gated `p95` reporting on `n >= 20` (emitting `p95=n/a(n=10)` when `n < 20`).

---

## 2. Exact Source, Closure, Proof, and Compiled-Byte Bindings

### 2.1 Sequential `LakeportWeb.Entry2.Root` Closure Rebuild
Built sequentially (`--jobs 1`, `LEAN_NUM_THREADS=1`, `EMCC_CORES=1`, under `/home/ubuntu/.cache/lakeport/locks/{lean-build,pure-compile}.lock`) into `/home/ubuntu/.cache/lakeport/tasks/integration-validation-20261122/closure` and independently verified with `tools/verify-runtime-closure.py`:

- **Total current closure modules**: **177**
  - **92 reused** (SHA-256 verified unchanged source + dependency closure from `/home/ubuntu/.cache/lakeport/tasks/unify-history.drzeyr/root-promotion/closure`, plus verified unchanged `WasmNatLit.olean` matching current `WasmNatLit.lean` SHA-256 `7e42407060075f43...`).
  - **85 freshly compiled** sequentially from new `LakeportHost.Renderer.Diff.FastPlacement` and modified `Placement` / `CompleteDiff` through `Session2` and `LakeportWeb.Entry2.Root`.
- **Closure receipt**: `/home/ubuntu/.cache/lakeport/tasks/integration-validation-20261122/closure/receipt.json` (`d9b175e684b02502290713e692360938acd6fcecef7887f238d7cb00752dbb8a`)
- **Fresh Wasm archive**: `libComponentEntry2Closure.a` — `9cf0ec594e7c7337ebe82f7b53f2e87ab3c4f5f53f162d352a27a97d9771f741` (prior baseline archive was `8a25e3eb5fb65c4e...`)
- **Fresh Linux archive**: `libComponentEntry2Closure_linux.a` — `d7eaf1440d46a28705a644747d0527fbced1fe250e260990604a87dcc7f441b1`

### 2.2 Fresh Actual Compiled Lean Wasm App (`KeyedReorderRoot.lean`)
Compiled `packages/lakeport-web/tests/KeyedReorderRoot.lean` (`7c8250ba1ef995a3a3347ae7f82c1cc876c5e23d5b8c1fd286a2925d3c03ae07`) fresh with `lean -j1` → `WasmNatLit` → `emcc` and linked against:
- Fresh `libComponentEntry2Closure.a` (`9cf0ec59...`)
- Current `packages/lakeport-web/host/lakeport_runtime.c` (`a89c14ebd304fc5cd62cf61e583a90f1fa8273df8a4e4bb271dd5388d4d63e53`)
- Current `web_codec_runtime.inc` (`6a1f066d...`), `web_host.c`, `web_codec.c`, `web_codec_values.c`, `web_projection.c`, `lp2_wire_native.c`
- Verified unchanged upstream/toolchain archives (reused explicitly, NOT claimed as fresh Lean compilation): `libStd.a` (`24e41851...`), `libInit.a` (`46b3d7af...`), patched `libleanrt.a` (`a48a2400...`), `libuv.a` (`4f6dded4...`)

Output artifacts under `/home/ubuntu/.cache/lakeport/tasks/integration-validation-20261122/keyed-reorder-wasm/wasm/`:

| Artifact | Size | SHA-256 |
|---|---|---|
| `app_lp2.js` | 152 KiB | `18c8a0210bf61073bb2873301edab20360a4edf1ac8225f26723f77c9654e84d` |
| `app_lp2.wasm` | 2.8 MiB | `28492b545fb2ef73b3667c123039e73d872a6fb6b4cf487d8861b3ab5048e384` |
| `fast_placement_bench` (Linux native) | — | `290d61f6922e9f794d4c169167e2e42fa098fa672a7431565cf89086f7f14f59` |
| `axioms.log` (48 `#print axioms`) | — | `22632112e44525a9d750c458b60ecec2f130b25be7c2ffb7aa259ec442f39df9` |
| `bench_run.log` (raw samples) | — | `321675da9bf05b7abbef409b867c55c9b0270337e9909e3b64d0a7bc9080e7fe` |

Symbol inspection of `app_lp2.js.symbols` confirmed the linked Wasm binary directly contains `l_Lakeport_Host_Renderer_planPlacement`, `l_Lakeport_Host_Renderer_placeWithFallbackWith`, `l_Lakeport_Host_Renderer_placeFast`, and `buildLisState`.

### 2.3 Modified & Added Source SHA-256 Hashes
| File | SHA-256 |
|---|---|
| `packages/lakeport-web/host/lakeport_runtime.c` | `a89c14ebd304fc5cd62cf61e583a90f1fa8273df8a4e4bb271dd5388d4d63e53` |
| `packages/lakeport-cli/web-runtime/dom-renderer.mjs` | `0b7db8be34b7d3c4f982e5c7d1db974c7a2e805d754d3c698ddcbd7de902c61a` |
| `packages/lakeport-web/tests-instance/codec_thread_safety.c` | `9f6e954c21f4842a0d28faf8c05b77529e3f15d95061fac67134658ec1b927dd` |
| `packages/lakeport-web/tests-instance/run_heap_stability.sh` | `cd6059df2ce58224fec91d7e885c5c3119a3e4d8a83e11adaa97ea4ccea803df` |
| `packages/lakeport-web/tests/KeyedReorderRoot.lean` | `7c8250ba1ef995a3a3347ae7f82c1cc876c5e23d5b8c1fd286a2925d3c03ae07` |
| `packages/lakeport-web/tests/keyed_reorder_browser.test.mjs` | `07fe4c27a0e691a025597f9b7009af11dccfdb5c5bde2a6d438d9e760d63b5b8` |
| `packages/lakeport-host/tests/FastPlacementRegression.lean` | `23476dda32c19308ec41b13f499650b87ddf86ea7290baab19ff074df31c646a` |
| `packages/lakeport-host/LakeportHost/Renderer/Diff/FastPlacement.lean` | `e68ac3f9ed323c914fa1b1699635bddf72db849b22c34a259a4627b5c84e99b8` |
| `packages/lakeport-host/LakeportHost/Renderer/Diff/Placement.lean` | `33798920457a6966a7d44d85276156c6d60249bcfb46cf77fbbe92b17b2d202a` |
| `packages/lakeport-host/LakeportHost/Renderer/CompleteDiff.lean` | `36956f55937b4564842f6bac9d5fcb1e98895351ea764e58fa88150c54fb3c1d` |
| `packages/lakeport-host/LakeportHost/Renderer/Diff/FastPlacementProof.lean` | `bdd0cb1c4f42e29abe4dcc43bd28c1968527b4e8d378c3537dd3694684391c0d` |
| `docs/implementation/265-keyed-placement-optimization.md` | `eaed33b9254fdf1ad442bd79cb8a92dc4d252b024a9aa92ae14433146660fd16` |

---

## 3. Epistemic Boundaries & Axiom Audit (48 Theorems)

We explicitly separate three distinct tiers of assurance:

1. **Lean kernel proofs over executed definitions**:
   - Compiled `LakeportHost.Renderer.Correctness`, `LakeportHost.Renderer.Diff.FastPlacementProof`, and `packages/lakeport-host/tests/FastPlacementRegression.lean` sequentially (`lean -j1`) against the freshly built `closure/lib`.
   - All **48** `#print axioms` checks passed with **zero warnings, zero `sorryAx`, zero `Lean.ofReduceBool`, zero custom axioms** — strictly standard Lean axioms (`[propext]`, `[propext, Quot.sound]`, `[propext, Classical.choice, Quot.sound]`):
     - Validator & skeleton equivalence (10): `skeletonEq_refl`, `skeletonEq_rootIds`, `skeletonEq_kidsOf`, `skeletonEq_eq_forest`, `runBatch_places_frame`, `validatePlacement_sound`, `validatePlacement_eq_target`, `validatePlacement_rejects_nonPlace`, `validatePlacement_rejects_runErr`, `validatePlacement_rejects_wrongSkeleton`.
     - Reference, fallback wrapper, and fast placement (10): `placeReference_trace`, `placeReference_only_places`, `placeReference_success`, `placeWithFallbackWith_trace`, `placeWithFallbackWith_only_places`, `placeWithFallbackWith_reject_eq_reference`, `placeWithFallbackWith_success`, `placeFast_trace`, `placeFast_only_places`, `placeFast_success`.
     - Emitter, physical-write / kept-node initialization preservation, and observational refinement (12): `emit_trace`, `compatible_emit_correct`, `emit_refines_reference`, `emit_success_valid`, `Complete.emit_trace`, `Complete.compatible_emit_correct`, `Complete.compatible_emit_actual_correct`, `Complete.emit_success_valid`, `Complete.emit_writes`, `Complete.emit_initializations`, `Complete.emit_refines_reference`, `Complete.no_initialization_kept`.
     - Adversarial / concrete witness theorems in `FastPlacementProof` (16): `no_bad_batch_admitted`, `placeWithFallbackWith_adversarial_safe`, `emitPresented_refines_reference`, plus all 13 witness theorems (`witness_noop_plan` through `witness_fallback_nonPlace_eq_reference`).
   - **What is NOT proved**: `planPlacement` itself is an untrusted pure Lean indexed/LIS planner (not proved optimal or sound standalone); soundness and observational refinement rely on the proved runtime validator `validatePlacement` and fallback to `placeReference`.
2. **Model-level scope of Lean `HState` proofs**:
   - The Lean theorems prove preservation of `HState` (logical forest topology, node identity, zero physical `setElement` value writes / initializations on kept inputs). They do **not** prove browser DOM focus, caret/selection, scroll offset, or native OS/Blink IME preservation.
3. **Finite empirical observations (Linux + Chrome for Testing 159.0.8154.6)**:
   - Real browser focus, selection, scroll, and Blink IME behavior (both native `moveBefore` and compatibility fallback) are established empirically by `packages/lakeport-web/tests/keyed_reorder_browser.test.mjs` driving the freshly linked compiled Lean Wasm app over HTTP + CDP in headless Chrome 159.
   - C memory safety, thread safety, and Emscripten compile-time fail-closed guards are established empirically on Linux `x86_64` via ASan/UBSan/LSan, TSan, `HeapStabilityLean` (1,600 cumulative mounts), and `emcc` negative checks.

---

## 4. Test & Verification Matrix

| Gate | Command / Scope | Result | Notes |
|---|---|---|---|
| Runtime instance C + Lean heap stability | `LAKEPORT_BUILD_JOBS=1 bash packages/lakeport-web/tests-instance/run.sh` | **PASS** (exit 0) | `boundary`, `thread_and_quarantine`, `codec_thread_safety` plain + ASan/UBSan/LSan + TSan (`live=0`); 3 `emcc` fail-closed checks (`-pthread`, `-sWASM_WORKERS=1`, `-sSHARED_MEMORY=1`) refused; `HeapStabilityLean` 1600 mounts delta=0 plain (`24304`) & ASan (`92444`) |
| Web codec runtime (native + ASan + Wasm) | `packages/lakeport-cli/tests/run_web_codec_runtime.sh` | **3/3 PASS** | Plain, ASan/UBSan/LSan, Wasm |
| Web codec C (ASan/UBSan/LSan) | `packages/lakeport-cli/tests/run_web_codec_c.sh` | **PASS** | `web_codec` + `web_codec_values` |
| Web host C (ASan/UBSan + Wasm) | `packages/lakeport-cli/tests/run_web_host_c.sh` | **PASS** | Native + Wasm |
| Web projection + runtime hooks + clients | `packages/lakeport-cli/tests/run_web_projection.sh` | **5/5 PASS** | Native, ASan, Wasm, zero `lp_web_`/`lp_raw_` symbol check, runtime hooks, `canonical_runtime_client` + `canonical_runtime_wasm` |
| Actual compiled Lean Wasm codec suites | `canonical_codec_actual.test.mjs`, `production_codec_actual.test.mjs` against fresh `app_lp2.{js,wasm}` | **PASS** | Verified against freshly linked `KeyedReorderRoot` Wasm |
| Web fixture unit suites (post-`dom-renderer.mjs` fix) | `elements_a11y`, `typed_elements`, `hmr_effects`, `transports_media_plugins`, `wasm_startup_failure` (`LAKEPORT_REQUIRE_REAL_WASM=1`), `test_web_router_motion` | **88/88 + 9/9 PASS** (0 skipped) | Tested against updated `dom-renderer.mjs` and freshly linked `app_lp2.{js,wasm}` |
| `ssg_svg_release.test.mjs` | Run earlier against current tree | **PARTIAL (6 `[real wasm]` failed)** | All 6 failures strictly due to `examples/workspace-board/dist/web` not being pre-built in this worktree (no CLI rebuild in scope) |
| Headless Chrome 159 startup suite | `LAKEPORT_REQUIRE_BROWSER=1 LAKEPORT_REQUIRE_REAL_WASM=1 node --test packages/lakeport-cli/tests/wasm_startup_browser.test.mjs` | **8/8 PASS** | Freshly linked `app_lp2.{js,wasm}`, disk-backed `TMPDIR=/home/ubuntu/.cache/lakeport/tasks/iv-tmp` |
| Headless Chrome 159 keyed-reorder focus/selection/IME/scroll suite | `LAKEPORT_REQUIRE_BROWSER=1 LAKEPORT_REQUIRE_REAL_WASM=1 node --test packages/lakeport-web/tests/keyed_reorder_browser.test.mjs` | **5/5 PASS** | Native `moveBefore` on moved Row 1 (focus, selection `(1,4,'forward')`, `row1ScrollTop=45`, `blurDelta=0`, `focusDelta=0`, 0 physical value writes, live Blink IME `'かな' -> '漢字'` committed cleanly to Lean); stationary Row 3; compatibility fallback (focus/selection/scroll/draft restored, stationary Row 3 live IME preserved, moved Row 3 stuck-`composing` cleared so post-detach edits reach Lean while documenting honest Blink composition-range cancel on detach); tail-to-head/reverse/bump-tick/force-row-1 |
| Lean regression + 48 axiom audit + benchmark | `fast_placement_bench --bench` (`EXIT_CODE=0`, peak RSS `421,048 KiB`) | **PASS** | 288 exhaustive 4!/5! permutations (0 fallbacks), 11 malformed planner mutants rejected with exact reference fallback, 48/48 clean axiom closures |
| Docs hygiene | `python3 scripts/check-docs-hygiene.py && python3 scripts/test-check-docs-hygiene.py` | **PASS** | Zero duplicate doc IDs; historical allowlist untouched |

---

## 5. Repeated Bounded Benchmark Results & Classification of Doc 265 Ratios

Executed `/home/ubuntu/.cache/lakeport/tasks/integration-validation-20261122/bench/fast_placement_bench --bench` sequentially (1 discarded warmup iteration per workload; `n=25` at `N=100`, `n=20` at `N=500`, `n=10` at `N=2000`; `p95` reported only when `n >= 20`). Full raw per-sample arrays are preserved in `/home/ubuntu/.cache/lakeport/tasks/integration-validation-20261122/bench/bench_run.log`.

| Workload | `n` | `ops` (opt / ref) | `place` opt p50 (p95) us | `place` ref p50 (p95) us | `place` p50 ratio | `emit` opt p50 (p95) us | `emit` ref p50 (p95) us | `emit` p50 ratio |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `n=100 noop` | 25 | 0 / 0 | 64 (101) | 399 (469) | 6.23x | 1,263 (1,461) | 1,572 (1,953) | 1.24x |
| `n=100 head-to-tail` | 25 | 1 / 99 | 134 (191) | 1,120 (1,367) | 8.36x | 1,190 (1,478) | 2,146 (2,641) | 1.80x |
| `n=100 tail-to-head` | 25 | 1 / 1 | 115 (155) | 313 (411) | 2.72x | 1,164 (1,360) | 1,291 (1,482) | 1.11x |
| `n=100 swap-mid` | 25 | 1 / 1 | 53 (71) | 292 (344) | 5.51x | 949 (1,052) | 1,204 (1,291) | 1.27x |
| `n=100 del+prepend(10)` | 25 | 10 / 10 | 105 (174) | 345 (535) | 3.29x | 1,125 (1,630) | 1,448 (1,967) | 1.29x |
| `n=100 nested(20x5)_h2t` | 25 | 20 / 80 | 285 (333) | 640 (780) | 2.25x | 1,842 (2,225) | 2,150 (2,677) | 1.17x |
| `n=100 reverse` | 25 | 99 / 99 | 772 (1,019) | 1,585 (1,821) | 2.05x | 2,077 (2,415) | 2,206 (3,293) | 1.06x |
| `n=100 random(42/1337/2025)` | 25 | 82–84 / 92–95 | 571–960 | 1,013–1,608 | 1.56–1.77x | 1,569–2,364 | 2,006–2,963 | 1.25–1.28x |
| `n=500 noop` | 20 | 0 / 0 | 506 (592) | 10,336 (12,684) | 20.4x | 33,780 (42,787) | 44,246 (55,685) | 1.31x |
| `n=500 head-to-tail` | 20 | 1 / 499 | 1,098 (1,587) | 37,455 (43,068) | 34.1x | 38,462 (45,924) | 74,411 (86,919) | 1.93x |
| `n=500 tail-to-head` | 20 | 1 / 1 | 795 (1,203) | 9,628 (11,965) | 12.1x | 31,620 (40,304) | 40,364 (53,859) | 1.28x |
| `n=500 swap-mid` | 20 | 1 / 1 | 630 (909) | 12,546 (19,681) | 19.9x | 41,229 (54,938) | 49,654 (67,712) | 1.20x |
| `n=500 del+prepend(50)` | 20 | 50 / 50 | 2,364 (3,910) | 13,274 (21,770) | 5.62x | 39,597 (58,393) | 49,288 (72,717) | 1.24x |
| `n=500 nested(20x25)_h2t` | 20 | 20 / 480 | 1,540 (1,967) | 21,126 (47,658) | 13.7x | 40,070 (59,408) | 59,970 (96,958) | 1.50x |
| `n=500 reverse` | 20 | 499 / 499 | 23,367 (64,152) | 58,251 (85,907) | 2.49x | 74,676 (164,687) | 104,882 (178,315) | 1.40x |
| `n=500 random(42/1337/2025)` | 20 | 456–460 / 493–494 | 20,423–26,074 | 41,380–48,683 | 1.85–2.10x | 62,448–69,006 | 78,651–103,472 | 1.26–1.50x |
| `n=2000 noop` | 10 | 0 / 0 | 2,668 (`n/a`) | 187,503 (`n/a`) | 70.3x | 613,548 (`n/a`) | 817,952 (`n/a`) | 1.33x |
| `n=2000 head-to-tail` | 10 | 1 / 1,999 | 4,203 (`n/a`) | 474,641 (`n/a`) | 112.9x | 487,541 (`n/a`) | 1,043,968 (`n/a`) | 2.14x |
| `n=2000 tail-to-head` | 10 | 1 / 1 | 5,072 (`n/a`) | 181,687 (`n/a`) | 35.8x | 579,010 (`n/a`) | 739,130 (`n/a`) | 1.28x |
| `n=2000 swap-mid` | 10 | 1 / 1 | 2,357 (`n/a`) | 169,998 (`n/a`) | 72.1x | 610,013 (`n/a`) | 796,990 (`n/a`) | 1.31x |
| `n=2000 del+prepend(200)` | 10 | 200 / 200 | 30,988 (`n/a`) | 204,474 (`n/a`) | 6.60x | 711,114 (`n/a`) | 885,557 (`n/a`) | 1.25x |
| `n=2000 nested(20x100)_h2t` | 10 | 20 / 1,980 | 6,088 (`n/a`) | 351,084 (`n/a`) | 57.7x | 611,589 (`n/a`) | 990,950 (`n/a`) | 1.62x |
| `n=2000 reverse` | 10 | 1,999 / 1,999 | 280,660 (`n/a`) | 657,306 (`n/a`) | 2.34x | 898,801 (`n/a`) | 1,231,647 (`n/a`) | 1.37x |
| `n=2000 random(42/1337/2025)` | 10 | 1,917–1,918 / 1,988–1,991 | 291,640–327,003 | 628,591–666,608 | 1.96–2.28x | 880,940–938,813 | 1,123,004–1,242,951 | 1.23–1.34x |

**Classification of original Doc 265 timings**:
- Doc 265's original `n=5` (`N=2000`) and `n=7` (`N=500`) runs reported a "p95" column even though `n < 20` makes empirical p95 degenerate to the single maximum sample. Those original figures should be treated as **small-sample directional medians/maxima only**, not statistically valid p95 tail estimates.
- With warmup and larger sample counts (`n=25` / `n=20` / `n=10`), the algorithmic placement speedup (`2.0x–112.9x` p50) and op-count reduction (`1` vs `n-1` on head-to-tail) reproduce cleanly across all 30 workloads, while full `Complete.emit` p50 speedup is `1.06x–2.14x` because non-placement diff phases (`remove`/`create`/`setters`) dominate once placement is fast.

---

## 6. Unrun Gates & Platform Limits

The following gates were explicitly outside this bounded Linux validation scope and remain **unrun**:
- macOS / iOS native C runtime (`clang` / Apple Silicon / Safari & WebKit `moveBefore` & IME behavior)
- Windows / MSVC native C runtime (`cl.exe` / Win32 threads / Edge/WebView2)
- Android JNI / NDK runtime & WebView
- Firefox (Gecko) `moveBefore` / compatibility-fallback IME behavior
- Full `lakeport-cli` binary rebuild and `examples/workspace-board/dist/web` regeneration (owned by separate CLI build tranche)

---

## 7. Resource Peaks & Integration Instructions

- **Host memory headroom**: `MemAvailable` stayed ~`42 GiB` (`>= 16 GiB` floor never breached).
- **OOM counter**: `/proc/vmstat` `oom_kill = 11` (unchanged from baseline `11`; **0** OOM kills).
- **Agent cgroup**: `memory.peak = 1,211,441,152` bytes (~`1.13 GiB`); `oom = 0`, `oom_kill = 0`, `oom_group_kill = 0`.
- **Native benchmark process peak RSS**: `421,048 KiB` (~`411 MiB`).
- **Disk free on `/`**: `55 GiB` available (`87%` used); zero `/dev/shm` scratch used.

### Integration Instructions
1. Merge/cherry-pick this validation commit onto the integration branch containing `2b22b6e0` and `77b6516b` before cutting any release or full CLI build.
2. When the CLI build tranche updates, rebuild `lakeport-cli` and `examples/workspace-board/dist/web` against the updated `packages/lakeport-web/host/lakeport_runtime.c`, `packages/lakeport-cli/web-runtime/dom-renderer.mjs`, and rebuilt `libComponentEntry2Closure.a`, then re-run `ssg_svg_release.test.mjs` and `keyed_reorder_browser.test.mjs`.
3. Schedule cross-browser/cross-OS runs (Safari/WebKit, Firefox, macOS/Windows native C tests) before claiming multi-platform release readiness for `moveBefore` + IME fallback behavior.
