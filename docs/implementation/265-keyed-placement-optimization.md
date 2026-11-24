# 265: Validated Indexed/LIS Keyed-Child Placement Optimization

> **Relocation record**: Relocated from unpublished `docs/implementation/264-keyed-placement-optimization.md` (pre-rename SHA256: `68d28a94435d8d2147999ad96c8d2e9bad394e24b2e59602251eb63fd38e6a9f`) to `docs/implementation/265-keyed-placement-optimization.md` to resolve the unpublished doc-ID `264` collision with `docs/implementation/264-runtime-codec-thread-safety-evidence.md`. All original measured receipts and timings below are preserved verbatim (see `266-runtime-renderer-integration-validation.md` for independent integration re-verification and sample-size classification).

## Summary

This bounded change optimizes keyed-child placement in `lakeport-host` with **no app source changes** and **no edits to C runtime/codec, JS boot, CLI, workflows, Apple, or brand files**. It activates automatically on every production renderer diff path (`Complete.emit` / `emitPresented` / `prepareView` / `prepareViewChecked` and `Renderer.emit` / `prepareRemount` / `Session2.prepareInitial`) while preserving all proven semantic, physical-write, initialization, resource-exhaustion, and atomicity contracts.

At `N = 2000` (compiled Lean 4.35.0 C `-O2` native binary, 0 fallbacks, `11.50 MiB` peak RSS):
- **Head-to-tail rotation (`[0..N-1] -> [1..N-1, 0]`):** placement drops from **`458,023 us` to `4,325 us`** (**105.9x** speedup), end-to-end `Complete.emit` drops from **`1,151,928 us` to `608,098 us`** (**1.89x**), and emitted `.place` ops drop from **`1,999` to `1`** (preserving DOM identity/focus on 1,999 stationary siblings).
- **No-op (`[0..N-1] -> [0..N-1]`):** placement drops from **`115,472 us` to `1,330 us`** (**86.8x** speedup), end-to-end `Complete.emit` drops from **`624,484 us` to `504,995 us`** (**1.24x**).
- **Nested multi-container rotation (`20 × 100` head-to-tail):** placement drops from **`280,020 us` to `6,087 us`** (**46.0x**), end-to-end `Complete.emit` drops from **`808,187 us` to `517,412 us`** (**1.56x**), ops drop from **`1,980` to `20`**.
- **Reverse & multi-seed random (`seeds 42, 1337, 2025`):** placement is **1.64x–1.85x faster** and end-to-end `Complete.emit` is **1.21x–1.51x faster**, with **zero regressions** across all 30 tested workload/size pairs (`N = 100, 500, 2000`).

---

## 1. Runtime Caller Binding & Automatic Activation

No app source or caller signature changes are required because activation sits directly inside the two core diff emitters:

1. **Incremental view updates:**
   - `packages/lakeport-web/LakeportWeb/Session2/Prepare.lean:30,54` (`prepareNoCommit`, `prepareDecision`)
   - → `packages/lakeport-host/LakeportHost/Renderer/TextInvariant.lean:780` (`prepareViewChecked`)
   - → `packages/lakeport-host/LakeportHost/Renderer/Presentation.lean:216` (`prepareView`)
   - → `packages/lakeport-host/LakeportHost/Renderer/CompleteDiff.lean:954` (`emitPresented`)
   - → **`Complete.emit`** (`CompleteDiff.lean:552`) → **`placeFast`** (`Diff/Placement.lean:640`)
2. **Initial mount & remount recovery:**
   - `packages/lakeport-web/LakeportWeb/Session2/Render.lean:26` (`prepareInitial`)
   - `packages/lakeport-web/LakeportWeb/Session2/Recovery.lean:18` → `prepareRemountChecked` → `Presentation.lean:248` (`prepareRemount`)
   - → **`Renderer.emit`** (`Diff/Placement.lean:651`) → **`placeFast`** (`Diff/Placement.lean:640`)

---

## 2. Observability Audit & Counterexample Verification

### Observable Guarantees
Auditing `CompleteDiff.lean`, `Diff/Placement.lean`, `Presentation.lean`, `TextInvariant.lean`, `Correctness.lean`, `Candidate.lean`, `Session2/RendererGuarantees.lean`, and `dom-renderer.mjs:978-1030`:
- **No theorem or host contract promises a specific raw `Host.Op.place` trace.**
- The promised guarantees are:
  1. Valid batch execution to the exact target `HState` (`emit_trace`, `compatible_emit_correct`, `compatible_emit_actual_correct`, `emit_success_valid`),
  2. Exact ordered `physicalWrites` footprint (`Complete.emit_writes`) and `physicalInitializations` footprint (`Complete.emit_initializations`, `Complete.no_initialization_kept`),
  3. Allocation-exhaustion-only refusal and atomic prior-state retention on error,
  4. Native/DOM focus, selection, scroll, and IME behavior *(integration validation correction)*: reducing `.place` ops from `N-1` to `1` does **not** universally improve focus under destructive DOM removal/reinsertion (`n.el.remove(); parent.insertBefore(...)`). Specifically, on head-to-tail `[A, B, ..., N] -> [B, ..., N, A]`, the reference left-to-right planner leaves `A` stationary and moves `B..N`, whereas LIS leaves `B..N` stationary and moves `A`; thus under destructive DOM moves, LIS preserves focus/selection/scroll/IME on `B..N` (which reference blurred) **but blurs a focused first item `A`** (which reference kept stationary). Preserving focus/selection/scroll across both moved and stationary items requires state-preserving DOM movement in `packages/lakeport-cli/web-runtime/dom-renderer.mjs` (`#moveDomChild`): preferring WHATWG atomic `parent.moveBefore` where supported (which preserves focus, selection, scroll offsets, and live IME composition across DOM reorder) and falling back to detach/`insertBefore` with focus, selection, and scroll restoration when `moveBefore` is unavailable or rejected (honest limit: the non-`moveBefore` fallback preserves uncommitted `el.value` and restores focus/selection/scroll, but cannot keep a native browser IME composition session open across DOM detachment). Lean `HState` proofs alone do not establish browser focus or IME behavior; real-browser verification is a separate gate.
- Existing kernel `by decide` unit tests in `packages/lakeport-host/tests/RendererLayerB.lean:22-23` (`[i1, i2] -> [i2, i1]` emitting `[.place i2 (some i0) 0]` and no-op emitting `[]`) are preserved verbatim by standard patience-sorting LIS tie-breaking.

### Counterexample Verification Against Unmerged Research Note
Read-only research commit `1eec665872c7423e00f0b02f1b997d3a90f21850` (`docs/research/15-compiler-runtime-wasm-performance.md`, A2) illustrated moving the tail element to index `0` as an `O(N)` op-count case for the existing left-to-right algorithm. Both kernel-checked witnesses (`FastPlacementProof.witness_tailToHead_reference_is_one`, `FastPlacementProof.witness_headToTail_reference_nonminimal`) and runtime measurements refute that illustration and confirm the real asymmetry:
- **Tail-to-head (`[0..N-1] -> [N-1, 0..N-2]`):** existing left-to-right `fixList` emits **`1` op** (not `O(N)`), though it still spends `O(N^2)` CPU (`149 ms` at `N = 2000`) scanning `siblingsAt` and `List.getElem?`.
- **Head-to-tail (`[0..N-1] -> [1..N-1, 0]`):** existing left-to-right `fixList` emits **`N - 1` ops** (`1,999` ops, `458 ms` at `N = 2000`), whereas optimal LIS placement emits **`1` op** (`4.3 ms`).

### Baseline Profile Breakdown & Next Hotspot
Profiling baseline `Complete.emit` (`N = 2000`, native C `-O2`, `11.38 MiB` peak RSS) revealed two distinct quadratic costs:
1. **Placement (`fixChildren` + `fixList`):** `140 ms` (`noop`) to `552 ms` (`reverse`) / `513 ms` (`head-to-tail`), due to `O(N^2)` `HostForest.siblingsAt` + `List.getElem?` per element plus non-minimal moves. **Addressed in this change.**
2. **Initial phase (`removeAbsent ++ createFresh ++ setKept`):** `547–632 ms` at `N = 2000` (`O(N^2)` via linear `HostForest.contains` / `HostForest.propsOf` per node). `RemoveCreate.lean` and `Setters.lean` are outside this task's bounded ownership and are left untouched; indexing `initial` is the clear next follow-up hotspot for end-to-end `Complete.emit` latency.

---

## 3. Architecture & Exact Proof Boundary

### Files Added / Modified
- **NEW** [`packages/lakeport-host/LakeportHost/Renderer/Diff/FastPlacement.lean`](file:///home/ubuntu/.t3/worktrees/lakeport/t3-0e045eb6/packages/lakeport-host/LakeportHost/Renderer/Diff/FastPlacement.lean):
  - `skeletonEq` (linear `HostForest` shape/ID equality without `Props` comparison) + `skeletonEq_refl`, `skeletonEq_rootIds`, `skeletonEq_kidsOf`, `skeletonEq_eq_forest`.
  - `isPlaceBool` + `isPlaceBool_eq_true_iff`, `all_isPlaceBool_iff`.
  - `runBatch_places_frame` (any valid all-`IsPlace` batch preserves `HValid`, `epoch`, `nextId`, `capacity`, `contains`, `propsOf`).
  - `validatePlacement`: checks `ops.all isPlaceBool`, executes actual pure `runBatch base ops`, and checks `skeletonEq done.forest target.forest`.
  - `planPlacement`: total, kernel-reducible pure Lean planner using single-pass `Std.TreeMap` indexing, exact-equality fast path, common prefix/suffix trimming, `O(k log k)` patience-sorting LIS, and a `Nat` Fenwick tree for exact post-detach move indices (handling same-parent reorder, fresh node insertion, deletions, nested containers, root permutations, and cross-parent reparenting).
- **MODIFIED** [`packages/lakeport-host/LakeportHost/Renderer/Diff/Placement.lean`](file:///home/ubuntu/.t3/worktrees/lakeport/t3-0e045eb6/packages/lakeport-host/LakeportHost/Renderer/Diff/Placement.lean):
  - Retains `fixList`, `fixChildren`, and all existing theorems intact as `placeReference` and `emitReference`.
  - Adds `placeWithFallbackWith`, `placeFast := placeWithFallbackWith planPlacement`, and wires `Renderer.emit` to `placeFast`.
  - Proves `placeReference_*`, `placeWithFallbackWith_*`, `placeFast_*`, `emit_trace`, `compatible_emit_correct`, `emit_refines_reference`, and `emit_success_valid` over the actual executed definitions.
- **MODIFIED** [`packages/lakeport-host/LakeportHost/Renderer/CompleteDiff.lean`](file:///home/ubuntu/.t3/worktrees/lakeport/t3-0e045eb6/packages/lakeport-host/LakeportHost/Renderer/CompleteDiff.lean):
  - Retains `Complete.emitReference` and wires `Complete.emit` to `placeFast`.
  - Re-proves `Complete.emit_trace`, `Complete.compatible_emit_correct`, `Complete.compatible_emit_actual_correct`, `Complete.emit_success_valid`, `Complete.emit_writes`, `Complete.emit_initializations`, `Complete.no_initialization_kept`, and adds `Complete.emit_refines_reference`.
- **NEW** [`packages/lakeport-host/LakeportHost/Renderer/Diff/FastPlacementProof.lean`](file:///home/ubuntu/.t3/worktrees/lakeport/t3-0e045eb6/packages/lakeport-host/LakeportHost/Renderer/Diff/FastPlacementProof.lean):
  - Proves `no_bad_batch_admitted`, `placeWithFallbackWith_adversarial_safe`, `emitPresented_refines_reference`.
  - Provides kernel-checked (`by decide`) productive witnesses over actual `planPlacement`, `validatePlacement`, `Renderer.emit`, `Complete.emit` (no-op, head-to-tail 1-op vs reference 3-op, tail-to-head 1-op vs reference 1-op, root permutation, reparenting) and adversarial rejection/fallback witnesses (non-place injection, setText injection, bad index, truncated batch, cycle).
- **NEW** [`packages/lakeport-host/tests/FastPlacementRegression.lean`](file:///home/ubuntu/.t3/worktrees/lakeport/t3-0e045eb6/packages/lakeport-host/tests/FastPlacementRegression.lean):
  - `#print axioms` audit of 48 theorems, exhaustive `4!` and `5!` container/root permutation checks (288 cases), multi-seed randomized/nested/reparenting tests, 11 deliberate malformed planner mutants, and `--bench` harness.

### Explicit Proof vs Empirical Distinction
- **Kernel-proved over actual executed definitions (zero `sorry`, standard axioms only):**
  - `validatePlacement` never admits a non-place op, failing batch, or wrong-skeleton result (`validatePlacement_sound`, `validatePlacement_rejects_*`, `no_bad_batch_admitted`).
  - Under `PlacementInvariant base target ∧ HValid target`, any batch admitted by `validatePlacement` transitions `base` to the exact `target` `HState` (`validatePlacement_eq_target`).
  - For **any** untrusted planner (including adversarial planners), `placeWithFallbackWith` always succeeds to exact `target` with only `IsPlace` ops, and on rejection equals exact `placeReference` (`placeWithFallbackWith_success`, `placeWithFallbackWith_reject_eq_reference`, `placeWithFallbackWith_adversarial_safe`). This fallback is strictly to the proved pure Lean reference path, never JS/remote substitution.
  - Active `Renderer.emit`, `Complete.emit`, and `emitPresented` satisfy all existing correctness, validity, actual-replica convergence, physical write/initialization footprint, and reference observational-refinement theorems (`emit_refines_reference`, `Complete.emit_refines_reference`, `emitPresented_refines_reference`).
  - Concrete productive witnesses and rejection witnesses over actual executed definitions are kernel-checked by `decide`.
- **NOT universally proved (intentionally untrusted, gated by proved validator):**
  - `planPlacement` itself is not universally proved to succeed or emit minimum-length batches for all forests. Its productivity (0% fallback rate on valid inputs, LIS-minimal op counts) and speedup are established by concrete kernel witnesses plus empirical regression/benchmark measurements below.

### Axiom Closure Audit
Verified via `#print axioms` in `FastPlacementRegression.lean` (Lean 4.35.0):
- Zero `sorryAx`, zero `Lean.ofReduceBool`, zero custom axioms.
- Every audited theorem depends only on a subset of Lean's standard core axioms: `[propext]`, `[propext, Quot.sound]`, or `[propext, Classical.choice, Quot.sound]`.

---

## 4. Verification Commands & Results

All Lean compilation ran sequentially (1 Lean process at a time) using pinned Lean 4.35.0 with disk-backed scratch under `/home/ubuntu/.cache/lakeport/tasks/keyed-placement-opt` (never `/dev/shm`; `MemAvailable` observed at `43–48 GiB`, disk free `66–67 GiB`).

### Tests & Typechecks Passed
- Sequential compilation of all `lakeport-core` (5 modules) and `lakeport-host` (28 modules including new `FastPlacement` & `FastPlacementProof`): **PASS (exit 0)**.
- Typecheck of all 13 existing `packages/lakeport-host/tests/*.lean` files (including `RendererLayerB.lean` kernel `by decide` checks, `CompleteRenderer.lean`, `RendererCorrectness.lean`, `PhysicalWritePolicy.lean`, `ElementProduction.lean`, `UndispatchedAdmission.lean`, `UnifiedCore.lean`): **PASS (exit 0)**.
- Native C `-O2` execution of existing runtime tests (`CompleteRenderer`, `PhysicalWritePolicy`, `ElementProduction`): **PASS (exit 0)**.
- Native C `-O2` execution of `FastPlacementRegression --bench`:
  - `PASS exhaustive 4! and 5! container + root permutations (288 cases, 0 fallbacks)`
  - `PASS head-to-tail (opt=1 vs ref=n-1) and tail-to-head (opt=1, ref=1)`
  - `PASS reverse, multi-seed random, and insert/delete/splice`
  - `PASS nested multi-container and cross-parent/root<->child reparenting`
  - `PASS all 11 malformed planner mutants rejected with exact reference fallback`
  - `PASS invalid/duplicate target rejection and atomic error behavior`
  - Peak RSS: **`11,776 KiB` (`11.50 MiB`)**, Wall time: `123.385 s` (dominated by repeated reference `N=2000` runs).

### Benchmark Summary (Native Lean C `-O2`, `admitted=true` on 100% of cases)

| Size | Workload | `opt` ops | `ref` ops | Placement p50 / p95 (`us`) opt | Placement p50 / p95 (`us`) ref | Place speedup (p50) | `Complete.emit` p50 (`us`) opt | `Complete.emit` p50 (`us`) ref | Emit speedup (p50) |
|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|
| 100 | `noop` | 0 | 0 | 40 / 45 | 197 / 218 | 4.93x | 884 | 1,026 | 1.16x |
| 100 | `head-to-tail` | 1 | 99 | 89 / 126 | 657 / 747 | 7.38x | 966 | 1,503 | 1.56x |
| 100 | `tail-to-head` | 1 | 1 | 78 / 89 | 194 / 217 | 2.49x | 929 | 1,048 | 1.13x |
| 100 | `swap-mid` | 1 | 1 | 43 / 66 | 192 / 283 | 4.47x | 858 | 1,030 | 1.20x |
| 100 | `del+prepend(10)` | 10 | 10 | 78 / 104 | 224 / 271 | 2.87x | 967 | 1,115 | 1.15x |
| 100 | `nested(20x5)_h2t` | 20 | 80 | 140 / 164 | 336 / 371 | 2.40x | 1,035 | 1,258 | 1.22x |
| 100 | `reverse` | 99 | 99 | 503 / 710 | 761 / 1,055 | 1.51x | 1,311 | 1,623 | 1.24x |
| 100 | `random(seed=42)` | 84 | 94 | 430 / 464 | 664 / 700 | 1.54x | 1,294 | 1,526 | 1.18x |
| 100 | `random(seed=1337)` | 84 | 95 | 451 / 537 | 683 / 781 | 1.51x | 1,302 | 1,606 | 1.23x |
| 100 | `random(seed=2025)` | 82 | 92 | 599 / 652 | 962 / 1,038 | 1.61x | 1,832 | 2,128 | 1.16x |
| 500 | `noop` | 0 | 0 | 388 / 460 | 6,327 / 7,969 | 16.31x | 32,517 | 38,875 | 1.20x |
| 500 | `head-to-tail` | 1 | 499 | 734 / 867 | 19,279 / 22,886 | 26.27x | 26,444 | 43,506 | 1.65x |
| 500 | `tail-to-head` | 1 | 1 | 574 / 701 | 5,207 / 7,218 | 9.07x | 24,079 | 30,614 | 1.27x |
| 500 | `swap-mid` | 1 | 1 | 251 / 646 | 4,217 / 10,482 | 16.80x | 20,084 | 36,434 | 1.81x |
| 500 | `del+prepend(50)` | 50 | 50 | 1,605 / 2,039 | 8,764 / 10,871 | 5.46x | 36,322 | 41,674 | 1.15x |
| 500 | `nested(20x25)_h2t` | 20 | 480 | 1,360 / 1,508 | 16,438 / 18,925 | 12.09x | 27,850 | 49,942 | 1.79x |
| 500 | `reverse` | 499 | 499 | 11,396 / 13,467 | 21,650 / 25,601 | 1.90x | 38,979 | 48,839 | 1.25x |
| 500 | `random(seed=42)` | 459 | 493 | 12,911 / 13,584 | 20,833 / 24,926 | 1.61x | 35,223 | 53,915 | 1.53x |
| 500 | `random(seed=1337)` | 460 | 493 | 11,534 / 13,714 | 22,553 / 24,544 | 1.96x | 33,757 | 43,386 | 1.29x |
| 500 | `random(seed=2025)` | 456 | 494 | 14,676 / 15,183 | 24,886 / 28,315 | 1.70x | 42,787 | 56,042 | 1.31x |
| 2000 | `noop` | 0 | 0 | 1,330 / 1,480 | 115,472 / 124,429 | **86.82x** | 504,995 | 624,484 | 1.24x |
| 2000 | `head-to-tail` | **1** | **1,999** | 4,325 / 5,109 | 458,023 / 622,460 | **105.90x** | 608,098 | 1,151,928 | **1.89x** |
| 2000 | `tail-to-head` | 1 | 1 | 4,653 / 5,477 | 149,267 / 187,443 | **32.08x** | 612,799 | 753,288 | 1.23x |
| 2000 | `swap-mid` | 1 | 1 | 2,068 / 2,211 | 130,333 / 134,253 | **63.02x** | 573,824 | 716,714 | 1.25x |
| 2000 | `del+prepend(200)` | 200 | 200 | 21,891 / 27,223 | 151,311 / 169,897 | **6.91x** | 579,733 | 710,409 | 1.23x |
| 2000 | `nested(20x100)_h2t` | **20** | **1,980** | 6,087 / 6,222 | 280,020 / 284,986 | **46.00x** | 517,412 | 808,187 | **1.56x** |
| 2000 | `reverse` | 1,999 | 1,999 | 276,256 / 277,970 | 509,404 / 604,599 | **1.84x** | 729,082 | 1,098,974 | **1.51x** |
| 2000 | `random(seed=42)` | 1,918 | 1,990 | 270,149 / 279,708 | 484,242 / 524,000 | **1.79x** | 839,566 | 1,048,120 | 1.25x |
| 2000 | `random(seed=1337)` | 1,917 | 1,988 | 266,603 / 279,162 | 492,492 / 533,562 | **1.85x** | 838,881 | 1,209,751 | 1.44x |
| 2000 | `random(seed=2025)` | 1,917 | 1,991 | 306,354 / 335,136 | 502,269 / 518,578 | **1.64x** | 952,101 | 1,149,740 | 1.21x |

Raw per-iteration placement sample arrays (`RAW_PLACE_OPT_US` / `RAW_PLACE_REF_US`) are emitted directly by `FastPlacementRegression --bench`.

---

## 5. Unrun Gates & Integration Instructions

### Unrun Gates (Not Claimed Passed)
- `lakeport-web` / `Session2` Lean closure rebuild (intentionally deferred per bounded single-package instructions until parent grants integration).
- Compiled Lean Wasm bundle build and browser/DOM runtime conformance & focus-preservation tests.
- Native host (C/Apple/Linux/Android) integration & CLI closure builds.

### Integration Instructions for Parent
1. Cherry-pick or merge the bounded commit from branch `t3/optimize-keyed-placement`.
2. Optionally link `docs/implementation/264-keyed-placement-optimization.md` in `docs/implementation/README.md` (not edited by this task).
3. Run bounded downstream verification sequentially (`lakeport-host` → `lakeport-web` → Wasm build → browser/DOM conformance tests, including a focused `<input>` head-to-tail keyed list rotation check).
4. Optional follow-up task: index `removeAbsent` / `createFresh` / `setKept` (`initial` phase, 547–632 ms at `N = 2000`) once `RemoveCreate.lean` and `Setters.lean` are opened for optimization.
