# Pure-Lean Indexed Initial Diff & Base-State Optimization

## Summary

Following the keyed placement optimization ([265-keyed-placement-optimization.md](265-keyed-placement-optimization.md)) and runtime integration validation ([266-runtime-renderer-integration-validation.md](266-runtime-renderer-integration-validation.md)), the remaining measured hotspot in `Complete.emit` was the initial phase before `placeFast`:

1. **Initial op planning (`initialReference`)**: `removeAbsent`, `createFresh`, and `Complete.setKept` scanned `HostForest.labels` linearly per node via `HostForest.contains` and `HostForest.propsOf` (`O(N^2)`), taking `~426–767 ms` median at `N = 2000` (even on no-ops).
2. **Initial base-state evaluation (`runBatch old initial`)**: Applying `k` initial ops sequentially took `O(k * N)`, adding `~230 ms` median at `N = 2000` on 100% text edits (`text-edit-100pct`) and `~34 ms` on 10% delete+prepend (`del+prepend-10pct`).

This change introduces once-built `Std.TreeMap Nat Host.Props` forest indexes, cached label extraction, duplicate-free no-op pruning, and an exact `O(N log N)` base-state evaluator wired directly into `Complete.emit` (and therefore automatically active for `emitPresented`, `prepareView`, and `prepareViewChecked` with zero application source changes and unchanged `emit`/`Op`/`HState`/physical-policy interfaces).

## Owned Changes & Source Digests

| File | Role | SHA-256 |
| --- | --- | --- |
| [`packages/lakeport-host/LakeportHost/Renderer/Diff/BaseIndex.lean`](../../packages/lakeport-host/LakeportHost/Renderer/Diff/BaseIndex.lean) | New once-built `PropsIndex` (`Std.TreeMap Nat Host.Props`), unconditional first-lookup proofs, `O(1)` duplicate detection, linear label extraction, indexed `removeAbsentRev`/`freshLabelsRev`/`trimCheckedIndexed`/`updatePropsIndexed` | `ba952ea4f786f513f2f6f5d49a2a9fe842e4e079fba9a2f1498c7cf980bcf36d` |
| [`packages/lakeport-host/LakeportHost/Renderer/CompleteDiff.lean`](../../packages/lakeport-host/LakeportHost/Renderer/CompleteDiff.lean) | `initialReference`, `propsDiffFast`, `setKeptCheckedRev`, `setKept_self_of_nodup`, `emitFastCore`, `initialFast`, wired directly into `Complete.emit` with unconditional equivalence proofs | `6cb3940bc78974af42a8fc785804f9d6010e25bd00b72372ecec43ce987e173a` |
| [`packages/lakeport-host/tests/FastInitialRegression.lean`](../../packages/lakeport-host/tests/FastInitialRegression.lean) | 46 new axiom subjects (35 theorems + 11 kernel-checked `rfl` witnesses), exhaustive `4!`/`5!` reference comparisons, threshold & adversarial suite, and bounded `--bench` harness | `ab9d02ad6c18089b58b072f537460a26242fefe0e37b127a757e40a985507a2d` |

Unmodified boundaries: `FastPlacement.lean`, `Placement.lean`, `Forest.lean`, C/JS/CLI/other packages, CI workflows, and `tools/proof-audit/` were not modified.

## Activated Call Chain & Verified Generated C Bindings

Production call chain (no `csimp`, no `implemented_by`, no `unsafe`, no JS/remote fallback):

1. `prepareView` / `prepareViewChecked` (`LakeportHost.Renderer.Presentation.c:1133`) calls `l_Lakeport_Host_Renderer_emitPresented___redArg`.
2. `emitPresented` (`LakeportHost.Renderer.CompleteDiff.c:3517`) calls `l_Lakeport_Host_Renderer_Complete_emit`.
3. `Complete.emit` (`LakeportHost.Renderer.CompleteDiff.c:2633–2639`) calls `l_Lakeport_Host_Renderer_Complete_emitFastCore`, then `l_Lakeport_Host_Renderer_placeFast`.
4. `Complete.emitFastCore` calls:
   - `l_Lakeport_Host_Renderer_indexForestCount` (builds `oldIdx` once via pre-order `insertIfNew` and checks `oldIdx.size == count` in `O(1)` for `old.ids.Nodup`)
   - `l_Lakeport_Host_Renderer_forestEq` (short-circuiting structural equality to prune duplicate-free no-ops and share `oldIdx`/`newIdx` across identical `semantic`/`physical` forests)
   - `l_Lakeport_Host_Renderer_indexAndLabels` (single pass for `newIdx`, `newNoDup`, and cached `newLabels`)
   - `l_Lakeport_Host_Renderer_removeAbsentRev`, `l_Lakeport_Host_Renderer_freshLabelsRev`, `l_Lakeport_Host_Renderer_Complete_setKeptCheckedRev`, `l_Lakeport_Host_Renderer_Complete_propsDiffFast`
   - `l_Lakeport_Host_Renderer_trimCheckedIndexed`, `concatSiblings`/`ofLeafList`, and `l_Lakeport_Host_Renderer_updatePropsIndexed` (when linear validity/freshness/kind checks pass; fails closed to `runBatch` otherwise).

All 11 native symbols (`Complete_emit`, `Complete_emitFastCore`, `Complete_initialFast`, `Complete_propsDiffFast`, `Complete_setKeptCheckedRev`, `indexForestCount`, `indexAndLabels`, `removeAbsentRev`, `freshLabelsRev`, `trimCheckedIndexed`, `updatePropsIndexed`) were confirmed bound in the `-O2` native binary via `nm`.

## Formal Proof Summary & Axiom Audit

All theorems are kernel-checked over the **actual executed definitions** (no disconnected model, zero `sorry`, zero custom axioms, zero `native_decide`, zero `Lean.ofReduceBool`, zero `Lean.trustCompiler`):

- **Unconditional first-lookup indexing (including duplicate-ID malformed forests)**:
  - `indexForest_getElem?`: `(indexForest f)[id.serial]? = f.propsOf id`
  - `indexForest_contains`: `(indexForest f).contains id.serial = f.contains id`
  - `nodup_of_indexForestCount_size_eq` & `nodup_of_indexAndLabels_size_eq`: `idx.size = count → f.ids.Nodup`
- **Unconditional exact equivalence of executed initial phase & base-state evaluation**:
  - `Complete.initialFast_eq`: `initialFast semantic physical old new = initialReference semantic physical old new`
  - `Complete.emitFastCore_spec` (`_fst`, `_snd`):
    - `(emitFastCore semantic physical old new).1 = initialReference semantic physical old.forest new.forest`
    - `(emitFastCore semantic physical old new).2 = runBatch old (initialReference semantic physical old.forest new.forest)`
  - `Complete.emit_eq_unoptimized`: `Complete.emit` is unconditionally equal to `runBatch old initial >>= placeFast · new`
- **End-to-end refinement, physical policy, and allocation-exhaustion-only refusal**:
  - `Complete.emit_trace`, `Complete.compatible_emit_correct`, `Complete.compatible_emit_actual_correct`, `Complete.emit_writes`, `Complete.emit_initializations`, `Complete.emit_refines_reference`, `emitPresented_correct`, `emitPresented_actual_correct`, `prepareViewChecked_success_of_reconcile`, `prepareViewChecked_error_only_exhaustion`.
- **Kernel-checked witnesses (`FastInitialRegression.lean`, proved by definitional reduction `rfl`)**:
  - Productive: noop, text value edit, input value edit (`physicalWrites`), input physical-baseline-differs-from-semantic-with-same-modeled-old, input physical-matches-preserves, root + nested insert/delete + reparent (`physicalInitializations` and `physicalWrites`).
  - Malformed / refusal: duplicate-ID first-lookup preservation (proving duplicate-ID forests do not falsely trigger no-op pruning), `nextId > capacity`, broken `KeptClosed`, kept-node kind mismatch, and `allocationExhausted` refusal.
- **Axiom audit**:
  - All 17 existing test files under `packages/lakeport-host/tests/*.lean` (173 printed axiom subjects, including all 48 subjects in `FastPlacementRegression.lean`) + `FastInitialRegression.lean` (46 printed axiom subjects) = **219 axiom subjects verified**, **0 non-standard axioms** (strictly subsets of `[propext, Classical.choice, Quot.sound]`).
- **Delta proof replay notice**: Proof audit owner 249 ([lean-proof-audit-replay.md](lean-proof-audit-replay.md)) replayed older renderer source (`9e46a7d9` and earlier). A fresh proof-audit delta replay over this commit is required after integration; this change does not pretend 249 has already checked the new source.

## Bounded Native Lean C `-O2` Benchmarks (Before vs After)

- **Baseline (`9e46a7d9`)**: Compiled and linked against the verified unchanged closure at `/home/ubuntu/.cache/lakeport/tasks/integration-validation-20261122/closure/{lib,archives/libComponentEntry2Closure_linux.a}` (50/50 module SHA-256 verified against `9e46a7d9`).
- **Optimized**: Same Lean 4.35.0 toolchain (`leanc -O2`), with only `BaseIndex`, `CompleteDiff`, and its reverse-dependency cone rebuilt into `/home/ubuntu/.cache/lakeport/tasks/renderer-index-opt/build/libOptimizedClosure.a`.
- **Methodology**: `warmup = 2`, `n = 20` raw samples per workload for median and p95 (`p95` = 19th sorted sample of 20; raw per-sample arrays recorded in `/home/ubuntu/.cache/lakeport/tasks/renderer-index-opt/bench_{opt,base_*}.log`). Executed sequentially (1 process at a time, guarded by `MemAvailable >= 16 GiB`, cgroup headroom `>= 16 GiB`, `pure-compile.lock -> lean-build.lock`). Peak benchmark RSS: `12.1–14.5 MB`.
- **Result summary**: `39 / 39` workload×size cases (`N ∈ {100, 500, 2000}`, 13 workloads) produced exact matching op counts/results with **0 regressions** (every workload sped up in both median and p95).

### `N = 2000` Phase Breakdown & Full `Complete.emit` (`warmup = 2, n = 20`, microseconds)

| Workload (`N = 2000`) | Ops (`init`/`place`) | Base `init` med | Opt `initFast` med | Base `runBatch` med | Opt `emitFastCore` med | Opt `placeFast` med | Base full med / p95 | Opt full med / p95 | Full speedup (med / p95) |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `noop` | `0 / 0` | 468,947 | 1,907 | 0 | 1,932 | 2,327 | 461,545 / 530,936 | 4,193 / 4,575 | **110.1x / 116.1x** |
| `text-edit-1` | `1 / 0` | 462,380 | 4,432 | 160 | 4,655 | 2,315 | 448,309 / 572,283 | 6,898 / 7,411 | **65.0x / 77.2x** |
| `text-edit-10pct` | `200 / 0` | 486,944 | 3,526 | 24,333 | 3,807 | 1,900 | 494,944 / 574,821 | 5,655 / 7,830 | **87.5x / 73.4x** |
| `text-edit-100pct` | `2000 / 0` | 489,484 | 4,560 | 229,783 | 4,586 | 2,261 | 750,235 / 855,271 | 7,166 / 9,373 | **104.7x / 91.3x** |
| `input-edit-10pct` | `200 / 0` | 767,054 | 12,260 | 26,666 | 13,463 | 2,250 | 788,174 / 893,142 | 15,271 / 20,228 | **51.6x / 44.2x** |
| `input-phys-diff-same-old-10pct` | `200 / 0` | 761,589 | 11,467 | 24,645 | 14,294 | 2,234 | 790,317 / 935,051 | 14,516 / 25,441 | **54.4x / 36.8x** |
| `input-4way-diff-10pct` | `200 / 0` | 740,944 | 13,074 | 24,432 | 13,751 | 2,210 | 753,429 / 903,904 | 16,497 / 21,401 | **45.7x / 42.2x** |
| `head-to-tail` | `0 / 1` | 497,051 | 4,580 | 0 | 4,562 | 5,236 | 486,486 / 585,592 | 10,062 / 10,763 | **48.4x / 54.4x** |
| `del+prepend-10pct` | `400 / 200` | 439,819 | 4,554 | 34,217 | 4,719 | 30,158 | 522,210 / 617,173 | 35,329 / 43,926 | **14.8x / 14.1x** |
| `nested-reparent-add-del` | `40 / 20` | 469,683 | 3,237 | 3,874 | 4,567 | 6,488 | 460,037 / 543,126 | 11,090 / 12,605 | **41.5x / 43.1x** |
| `reverse` | `0 / 1999` | 459,416 | 2,953 | 0 | 2,672 | 272,050 | 674,591 / 795,974 | 278,698 / 347,575 | **2.42x / 2.29x** |
| `random-42` | `0 / 1918` | 458,966 | 4,151 | 0 | 3,961 | 303,840 | 658,798 / 776,463 | 324,110 / 370,840 | **2.03x / 2.09x** |
| `alloc-exhausted` | `1 / err` | 425,955 | 4,166 | 83 | 4,349 | 0 | 432,897 / 561,253 | 4,359 / 4,749 | **99.3x / 118.2x** |

### `N = 100` & `N = 500` Full `Complete.emit` Summary (`warmup = 2, n = 20`, microseconds)

| Workload | `N = 100` Base med / p95 | `N = 100` Opt med / p95 | `N = 100` Speedup | `N = 500` Base med / p95 | `N = 500` Opt med / p95 | `N = 500` Speedup |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `noop` | 1,426 / 1,515 | 111 / 139 | 12.85x | 25,433 / 35,019 | 627 / 910 | 40.56x |
| `text-edit-1` | 1,376 / 1,484 | 135 / 193 | 10.19x | 24,815 / 35,655 | 1,311 / 1,712 | 18.93x |
| `text-edit-10pct` | 904 / 938 | 183 / 234 | 4.94x | 25,653 / 32,423 | 1,907 / 2,124 | 13.45x |
| `text-edit-100pct` | 2,053 / 2,143 | 206 / 241 | 9.97x | 53,448 / 59,538 | 1,648 / 2,148 | 32.43x |
| `input-edit-10pct` | 1,592 / 1,689 | 479 / 734 | 3.32x | 57,885 / 66,791 | 4,143 / 4,321 | 13.97x |
| `input-phys-diff-same-old-10pct` | 1,579 / 1,819 | 705 / 749 | 2.24x | 57,032 / 67,256 | 4,260 / 5,964 | 13.39x |
| `input-4way-diff-10pct` | 1,604 / 1,721 | 386 / 653 | 4.16x | 44,996 / 61,527 | 4,079 / 4,905 | 11.03x |
| `head-to-tail` | 943 / 993 | 301 / 327 | 3.13x | 26,859 / 41,193 | 1,790 / 2,130 | 15.01x |
| `del+prepend-10pct` | 1,058 / 1,145 | 309 / 346 | 3.42x | 36,179 / 41,252 | 3,132 / 3,610 | 11.55x |
| `nested-reparent-add-del` | 1,043 / 1,089 | 503 / 533 | 2.07x | 33,467 / 41,655 | 2,757 / 2,938 | 12.14x |
| `reverse` | 1,422 / 1,806 | 1,069 / 1,261 | 1.33x | 49,663 / 67,439 | 21,058 / 22,773 | 2.36x |
| `random-42` | 1,464 / 1,582 | 1,136 / 1,198 | 1.29x | 48,770 / 58,271 | 21,519 / 22,952 | 2.27x |
| `alloc-exhausted` | 828 / 926 | 150 / 158 | 5.52x | 35,099 / 37,954 | 866 / 927 | 40.53x |

## Honest Complexity Limits, Risks & Deferred Integration Gates

- **Placement validation remains `O(|placeOps| * N)`**: `FastPlacement.validatePlacement` executes `runBatch base cand`, so `Complete.emit` is **not** whole `O(n log n)` when `Θ(N)` placement moves occur (`reverse` and `random-42` at `N = 2000` still spend `272–304 ms` in `placeFast` vs `2.7–4.0 ms` in `emitFastCore`). Optimizing placement validation itself is a separate future boundary (`FastPlacement.lean` was intentionally untouched).
- **Native microbenchmark scope**: These timings measure pure native Lean C `-O2` execution of `Complete.emit`; they are **not** browser/Wasm/app FPS measurements.
- **Trusted compiler boundary**: Kernel proofs cover Lean's logical definitions; native/Wasm execution relies on Lean 4.35.0's C code generator (`lean -c`), runtime (`libleanshared`), and `leanc -O2` (`clang`/LLVM). Generated C was inspected directly to verify `Complete.emit` invokes `emitFastCore` without `csimp` or FFI shims.
- **Unrun / deferred integration gates**: Wasm compilation, browser/DOM integration tests, full CLI/native-host builds, and final proof-audit replay (delta over 249) were intentionally not run in this bounded task and remain required downstream integration gates.
