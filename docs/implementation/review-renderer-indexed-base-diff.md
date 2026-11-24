# Independent Review: Renderer Indexed Base-Diff Optimization (`1eff0fd4` / `cfbd5b19`)

- **Date:** 2026-11-22
- **Review Branch / Integration Base:** `t3/review-renderer-base-diff` at `58e80f81803a3b91e439528e643f19d144df8c36` (containing root cherry-pick `cfbd5b19a9fea55afd0d84d3d6510828b20c64bb` of `1eff0fd4b48bc27dcdde9eb9191c8b866ad4de50`, parent `9e46a7d93fa63ed7e95f96fa3f217947185d9cca`)
- **Author Implementation Note:** [`renderer-indexed-initial-diff-optimization.md`](renderer-indexed-initial-diff-optimization.md)
- **Related Evidence:** [`lean-proof-audit-continuation.md`](lean-proof-audit-continuation.md), [`web-wasm-browser-hmr-reacceptance.md`](web-wasm-browser-hmr-reacceptance.md)

## Executive Disposition

| Gate / Layer | Disposition | Summary |
|---|---|---|
| Static source, theorem statements, refinement, C wiring, raw axiom/benchmark logs | **APPROVE (no renderer defects found)** | Pure total Lean `Std.TreeMap` index, unconditional first-lookup & `emitFastCore_spec` proofs, zero weakened pre-existing theorems, zero forbidden keywords, verified C call-chain wiring and raw 39/39 benchmark sample parity. Minor non-blocking perf/stack/test-coverage observations recorded below. |
| Offline proof-audit receipts & `58e80f81` sandbox canary | **PASS (offline)** | Confirmed `scheduler.json` still `verified: true` (`6/6`), `renderer_fast_placement.json` rightly `STALE_SOURCE_SHA256` on `CompleteDiff.lean`, fresh static inventory (`221` Entry2+Style modules, `0` `Lean.*` imports), and `10/10` offline rejecting canaries PASS including deterministic `58e80f81` `sandbox_fail_closed`. |
| Live 6-kernel proof delta, 221-module Entry2+Style closure build, Wasm/Node/Chrome re-acceptance, comparable native/Wasm bench | **UNRUN (`LOCK_BUSY_REFUSAL`, exit `3`)** | Explicit non-blocking lock refusal on `/home/ubuntu/.cache/lakeport/locks/pure-compile.lock` (held by sibling `flock` PID `1085288`). Per strict guard policy: zero wait/poll loops, zero lock bypass, zero uncompiled `.lean` edits committed, and zero relabeling of prior receipts as current. |

> **Explicit Proof & Runtime Trust Boundary:** Lean kernel proofs and independent 6-kernel NDJSON replay check Lean logical definitions and exact axiom closures (`[propext, Classical.choice, Quot.sound]`). They do **not** establish Lean-to-C codegen (`lean -c`), `WasmNatLit` lowering, `leanc`/`emcc`/LLVM compilation, `libleanshared`/`libleanrt`, C mirror/codec shims, browser JS/DOM adapters, or OS/device behavior. No universal framework, performance, or physical-device claims are made from this review.

---

## 1. Exact Source, Toolchain & Retained Artifact Digests

All optimization files in `58e80f81` match `1eff0fd4` in `/home/ubuntu/.t3/worktrees/lakeport/t3-d4c94eb3` byte-for-byte (`diff -u` empty). Historical artifacts under `/home/ubuntu/.cache/lakeport/tasks/{renderer-index-opt,proof-audit,proof-audit-cont,integration-validation-20261122,web-acceptance-20261122,web-reacceptance-20261122}` and `/home/ubuntu/shm-offload-20261110/lakeport-contract-toolchain-ubuntu` were inspected read-only and never modified.

| Artifact | Path | Bytes | SHA-256 | Status / Role |
|---|---|---:|---|---|
| `BaseIndex.lean` (new) | [`packages/lakeport-host/LakeportHost/Renderer/Diff/BaseIndex.lean`](../../packages/lakeport-host/LakeportHost/Renderer/Diff/BaseIndex.lean) | `33,771` | `ba952ea4f786f513f2f6f5d49a2a9fe842e4e079fba9a2f1498c7cf980bcf36d` | Matches `1eff0fd4`; unmodified |
| `CompleteDiff.lean` (updated) | [`packages/lakeport-host/LakeportHost/Renderer/CompleteDiff.lean`](../../packages/lakeport-host/LakeportHost/Renderer/CompleteDiff.lean) | `93,411` | `6cb3940bc78974af42a8fc785804f9d6010e25bd00b72372ecec43ce987e173a` | Matches `1eff0fd4`; unmodified |
| `FastInitialRegression.lean` (new) | [`packages/lakeport-host/tests/FastInitialRegression.lean`](../../packages/lakeport-host/tests/FastInitialRegression.lean) | `28,078` | `ab9d02ad6c18089b58b072f537460a26242fefe0e37b127a757e40a985507a2d` | Matches `1eff0fd4`; unmodified (no uncompiled edits committed) |
| `FastPlacement.lean` | [`packages/lakeport-host/LakeportHost/Renderer/Diff/FastPlacement.lean`](../../packages/lakeport-host/LakeportHost/Renderer/Diff/FastPlacement.lean) | `18,993` | `e68ac3f9ed323c914fa1b1699635bddf72db849b22c34a259a4627b5c84e99b8` | Unchanged from `7639fbb7` |
| `FastPlacementProof.lean` | [`packages/lakeport-host/LakeportHost/Renderer/Diff/FastPlacementProof.lean`](../../packages/lakeport-host/LakeportHost/Renderer/Diff/FastPlacementProof.lean) | `10,483` | `bdd0cb1c4f42e29abe4dcc43bd28c1968527b4e8d378c3537dd3694684391c0d` | Unchanged from `7639fbb7` |
| `Placement.lean` | [`packages/lakeport-host/LakeportHost/Renderer/Diff/Placement.lean`](../../packages/lakeport-host/LakeportHost/Renderer/Diff/Placement.lean) | `47,051` | `33798920457a6966a7d44d85276156c6d60249bcfb46cf77fbbe92b17b2d202a` | Unchanged from `7639fbb7` |
| `Correctness.lean` | [`packages/lakeport-host/LakeportHost/Renderer/Correctness.lean`](../../packages/lakeport-host/LakeportHost/Renderer/Correctness.lean) | `7,406` | `0d9fc82c37d24250f57780da0fcf2adfcfad3c8c2652b58542fd6e4a11cc7861` | Unchanged from `7639fbb7` |
| Pinned Lean `4.35.0` binary | `/home/ubuntu/shm-offload-20261110/lakeport-contract-toolchain-ubuntu/lean-4.35.0-linux/bin/lean` | `9,024` | `bf8d54e4714cc4b03d3f6bb34c83b7202b87e49c8bfcbff6895c085bb90ceb38` | Pinned `4.35.0` (`eb6cafb7`) |
| Author `BaseIndex.c` (read-only) | `/home/ubuntu/.cache/lakeport/tasks/renderer-index-opt/c/LakeportHost.Renderer.Diff.BaseIndex.c` | `131,171` | `60d064e3b76010fb2b4b8893fcb67bea9dbb6249d8570662cc860f7017f8a0c6` | Inspected read-only |
| Author `CompleteDiff.c` (read-only) | `/home/ubuntu/.cache/lakeport/tasks/renderer-index-opt/c/LakeportHost.Renderer.CompleteDiff.c` | `120,028` | `d81b4fccecbd8694161d3f271a557c498f37993c57a180fbcb39986f9d7e2772` | Inspected read-only |
| Author `BaseIndex.olean` (read-only) | `/home/ubuntu/.cache/lakeport/tasks/renderer-index-opt/lib/LakeportHost/Renderer/Diff/BaseIndex.olean` | `1,585,608` | `90a5199396b55f4a7b09ef28598a6f55feeb478f2d1641701f5dd7882e7efa7c` | Inspected read-only |
| Author `CompleteDiff.olean` (read-only) | `/home/ubuntu/.cache/lakeport/tasks/renderer-index-opt/lib/LakeportHost/Renderer/CompleteDiff.olean` | `2,677,840` | `cdb45892a8a6e8be24ce2a9437e16529bdd0b479e99f9419e296c6d4963e7c1e` | Inspected read-only |
| Author native archive (read-only) | `/home/ubuntu/.cache/lakeport/tasks/renderer-index-opt/build/libOptimizedClosure.a` | `13,199,292` | `578e1b8cfc279ea358ed80347d501ad0e68f086c1d663de852f962ccf875c7ba` | Confirmed 11/11 native symbols via `nm` |
| Root JS `boot.mjs` | [`packages/lakeport-cli/web-runtime/boot.mjs`](../../packages/lakeport-cli/web-runtime/boot.mjs) | `97,339` | `8e6d279f180e801f57f67c7c8c443a747e5e1e31849974d00c80f26aff3515f1` | Matches `8f3dcaac` |
| Root JS `dom-renderer.mjs` | [`packages/lakeport-cli/web-runtime/dom-renderer.mjs`](../../packages/lakeport-cli/web-runtime/dom-renderer.mjs) | `91,543` | `6bb71feb7700e555a505a8061a49b350105ae832f64060223aa9213ae7c1ac19` | Matches `8f3dcaac` |
| Borrowed `d287` CLI binary | `/home/ubuntu/.t3/worktrees/lakeport/t3-2449a4b1/packages/lakeport-cli/bin/lakeport` | `89,298,744` | `f042717e9e6ed3ed0fb7042c44c8ccee98f70739158f4c256fc3406f2f1ffd33` | Read-only borrow (`cliSourceSha = d287d7ee...`, NOT `HEAD`) |
| Native v1 CLI build receipt | `/home/ubuntu/.cache/lakeport/tasks/cli-scheduling-review/evidence/cli-build-receipt.json` | `12,824` | `d2757d52759ca8a3fe3cfecf57338dd31342a870a95c59c9fae83fc9fb17d9d1` | Read-only provenance reference |
| Stale 220-module closure receipt | `/home/ubuntu/.cache/lakeport/tasks/web-acceptance-20261122/closure/receipt.json` | `1,671,344` | `84559092de021aff6cfac27ee0db9ffa3931bf4d0f32d37a2aedb1f35ec4f1a8` | Stale for `58e80f81` (`CompleteDiff` changed, `BaseIndex` added) |
| Stale 220-module Wasm archive | `/home/ubuntu/.cache/lakeport/tasks/web-acceptance-20261122/closure/archives/libComponentEntry2Closure.a` | `9,693,690` | `d8392de4ff0e0b6d7e6c40f7d511b135a76e92b9196e540894ad9ed4f3de58dd` | Old renderer only |
| Stale 220-module Linux archive | `/home/ubuntu/.cache/lakeport/tasks/web-acceptance-20261122/closure/archives/libComponentEntry2Closure_linux.a` | `14,937,684` | `0e02f6e728477221e7779e623de45ee34dd068940bb0c2dc423b24e7fac4d1a7` | Confirmed `nm` lacks all 10 new symbols |
| Prior `workspace-board` Wasm | `/home/ubuntu/.cache/lakeport/tasks/web-reacceptance-20261122/workspace-board/dist/web/wasm/app_lp2.wasm` | `1,713,982` | `0527cdf93f8e4ac788d7d99e554ae485d27b9ebaffea26b958d8e14372ee65de` | Baseline only (`has_emitFastCore_or_BaseIndex=False`) |
| Prior `KeyedReorderRoot` Wasm | `/home/ubuntu/.cache/lakeport/tasks/integration-validation-20261122/keyed-reorder-wasm/wasm/app_lp2.wasm` | `2,934,244` | `28492b545fb2ef73b3667c123039e73d872a6fb6b4cf487d8861b3ab5048e384` | Baseline only (`has_emitFastCore_or_BaseIndex=False`) |

---

## 2. Static Source, Proof-Statement & Refinement Audit

### 2.1 Verified Properties & Correctness Checks

1. **Zero forbidden trust/escape keywords:** Grep across `BaseIndex.lean`, `CompleteDiff.lean`, and `FastInitialRegression.lean` confirms zero occurrences of `sorry`, `admit`, `axiom`, `partial`, `unsafe`, `implemented_by`, `extern`, `csimp`, `native_decide`, `ofReduceBool`, or `trustCompiler`.
2. **Zero weakened pre-existing theorems:** Full `git show cfbd5b19 -- packages/lakeport-host/LakeportHost/Renderer/CompleteDiff.lean` confirms zero pre-existing theorem statements were altered or weakened; only proof bodies of `emit_trace`, `compatible_emit_correct`, `compatible_emit_actual_correct`, `emit_writes`, and `emit_initializations` replaced `unfold emit` with `rw [emit_eq_unoptimized]`.
3. **Unconditional first-lookup indexing (including duplicate-ID forests):** `NodeId` wraps a single field `serial : Nat` (`Reference.lean:6-9`). `indexForest` performs pre-order `Std.TreeMap.insertIfNew id.serial props`, and `indexForest_getElem?` / `indexForest_contains` prove unconditional equivalence to `HostForest.propsOf` and `HostForest.contains` on every `HostForest` (including malformed duplicate-ID forests). `nodup_of_indexForestCount_size_eq` and `nodup_of_indexAndLabels_size_eq` soundly certify `f.ids.Nodup` from `idx.size = count`.
4. **Exact equivalence vs refinement distinction:**
   - `Complete.initialFast_eq` proves unconditional equality `initialFast = initialReference`.
   - `Complete.emitFastCore_spec` (`_fst`, `_snd`) proves unconditional equality of both the emitted initial ops and the evaluated base state (`runBatch old initialReference`) across valid, malformed, duplicate-ID, and allocation-exhausted states.
   - `Complete.emit_eq_unoptimized` equates active `Complete.emit` to the prior emitter **with `placeFast`** (from `9e46a7d9`), **not** older left-to-right `Complete.emitReference`. Observational refinement against `Complete.emitReference` on all `Compatible` transitions (matching final `HState`, `physicalWrites`, and `physicalInitializations`) is separately proved by `Complete.emit_refines_reference` and `emitPresented_refines_reference`.
5. **Physical-semantic separation & no false fallback:**
   - The no-op shortcut in `emitFastCore` (`CompleteDiff.lean:694`) requires all four predicates `sameOldNew && sameSemOld && samePhysOld && oldNoDup`. Divergent `physical` or `semantic` forests or duplicate-ID `old` forests never falsely trigger no-op pruning.
   - `propsDiffFast_eq` preserves separate `semantic` (`semChanged`) and `physical` (`physVal`) lookups, reusing `oldIdx` only when `forestEq` proves exact equality.
   - On every valid `Compatible old new` transition, `HValid old`, `KeptClosed old.forest new.forest` (`RemoveCreate.lean:19`), contiguous fresh serials (`old.nextId + fresh.length ≤ old.capacity ∧ checkSerialRange`), `newNoDup`, and `keptKindsOk` all hold, so valid inputs do not suffer false fallbacks. On malformed or exhaustion inputs, `emitFastCore` fails closed to exact `runBatch`.
6. **Generated C call-chain & native symbol binding (author build read-only inspection):**
   - `Presentation.c:1133` calls `l_Lakeport_Host_Renderer_emitPresented___redArg` -> `CompleteDiff.c:3499` calls `l_Lakeport_Host_Renderer_Complete_emit` -> `CompleteDiff.c:2638` calls `l_Lakeport_Host_Renderer_Complete_emitFastCore`.
   - `nm -g --defined-only` confirms all 11 expected symbols (`Complete_emit`, `Complete_emitFastCore`, `Complete_initialFast`, `Complete_propsDiffFast`, `Complete_setKeptCheckedRev`, `indexForestCount`, `indexAndLabels`, `removeAbsentRev`, `freshLabelsRev`, `trimCheckedIndexed`, `updatePropsIndexed`) are defined in `libOptimizedClosure.a`, while the 10 new symbols are absent from the stale 220-module Linux archive.

### 2.2 Asymptotic Caveats, Operational Observations & Non-Blocking Findings

1. **`O(1)` duplicate test only after `O(N log N)` index build:** Checking `oldIdx.size == oldRes.count` is `O(1)` via `Std.TreeMap`'s cached size, **only after** `indexForestCount old.forest` builds the `O(N log N)` `TreeMap`. Even on `noop` (`old = new = semantic = physical`), `emitFastCore` still builds `oldIdx` (`O(N log N)`) because unconditional equality to `initialReference` requires ruling out duplicate IDs in `old`.
2. **Whole `Complete.emit` is not `O(N log N)` under `Θ(N)` placement moves:** `FastPlacement.validatePlacement` executes `runBatch base ops` (`O(|placeOps| * N)`), so `reverse` (`1,999` place ops) and `random-42` (`1,918` place ops) remain dominated by `placeFast` (`272–304 ms` vs `2.7–4.0 ms` in `emitFastCore` at `N = 2000`).
3. **Property/vector byte comparison costs:** `forestEq` compares full `Host.Props` structurally (including strings and element attribute/style vectors). In 4-way-divergent forests where differences occur near the end, `emitFastCore` can perform up to 5 `forestEq` scans before building `semIdx`/`physIdx`, in addition to per-node `before != after` checks in `propsDiffFast`.
4. **Minor redundant allocation in `CompleteDiff.lean:740-751` (non-defect):** When `fresh` is non-empty **and** `setOps.length > 4 && newNoDup && keptClosed && keptKindsOk`, `afterCreate.forest` eagerly computes `concatSiblings trimmed (ofLeafList fresh)` and then discards it to compute `concatSiblings (updatePropsIndexed newIdx trimmed) (ofLeafList fresh)`. Correctness is unaffected; lazily computing `afterCreate.forest` only on the non-`updatePropsIndexed` branches is a minor optional cleanup.
5. **Non-tail-recursive sibling traversal stack depth (operational note):** Direct inspection of generated C (`BaseIndex.c:2881`, `3564`, `3845`) confirms `trimCheckedIndexed`, `concatSiblings`, and `updatePropsIndexed` recurse non-tail-recursively on sibling `rest` chains (matching existing `HostForest.trim`/`changeProps`/`append`). This runs cleanly at `N = 2000`, but very large flat sibling lists on bounded Wasm stacks merit monitoring.
6. **Test-suite coverage gap in `FastInitialRegression.lean` (non-blocking follow-up):** All adversarial cases in `FastInitialRegression.lean` have `≤ 2` nodes and do not exercise the `setOps.length > 4` branch with `keptKindsOk = false` (element-to-element `mountKey` mismatch returning `.error .wrongKind`), `keptClosed = false` (editing `> 4` kept descendants of a removed parent returning `.error .missingTarget`), `newNoDup = false` (`> 4` setters with duplicate IDs in `new`), or combined `remOps ≠ [] ∧ fresh ≠ [] ∧ setOps.length > 4`. While `emitFastCore_spec` already proves all branches unconditionally in the kernel, adding these 4 witnesses + runtime checks in a compiled follow-up is recommended (deliberately NOT committed uncompiled while `pure-compile.lock` is busy).

---

## 3. Raw Author Axiom & Benchmark Artifact Verification

### 3.1 Author Axiom Logs (Read-Only Re-Parse)

Independent Python parsing of `/home/ubuntu/.cache/lakeport/tasks/renderer-index-opt/{fast_initial_axioms.log,existing_tests_typecheck.log}` confirms:
- `fast_initial_axioms.log`: **46** `#print axioms` subjects (`35` library + `11` local `rfl` witnesses), **0** non-standard axioms (all subsets of `[propext, Classical.choice, Quot.sound]`).
- `existing_tests_typecheck.log`: **173** subjects (`170` with standard axioms + `3` zero-axiom declarations across the 17 pre-existing test files, including all 48 `FastPlacementRegression` subjects), **0** non-standard axioms.
- Total: **219** Lean 4.35.0 `#print axioms` subjects audited by the author, **0** forbidden axioms. (Independent 6-kernel NDJSON replay remains UNRUN below due to `LOCK_BUSY_REFUSAL`.)

### 3.2 Author Native `-O2` Microbenchmark Raw Sample Verification

Independent Python parsing of `/home/ubuntu/.cache/lakeport/tasks/renderer-index-opt/bench_{opt,base_100_500,base_2000_a,base_2000_b,base_2000_c}.log` and `diff -u` between `FastInitialRegression.lean` and `BaselineBench.lean` confirms:
- **39 / 39** workload×size cases (`N ∈ {100, 500, 2000}`, 13 workloads, `warmup = 2`, `n = 20`) match between baseline and optimized harness definitions, with **0 op/result mismatches**, **0 raw-sample recomputation mismatches** against `RAW_OPT_FULL_US` / `RAW_BASE_FULL_US`, and **0 median or p95 regressions**.
- Note on statistic definition: `FastInitialRegression.lean:392` computes `medUs = s[n / 2]` (upper-median, 11th of 20 sorted values) and `p95 = s[18]` (19th of 20). Cross-checking against interpolated median `(s[9] + s[10]) / 2` at `N = 2000` gives closely matching ratios (`noop`: `110.08x` vs `109.87x`; `text-edit-1`: `64.99x` vs `65.08x`; `text-edit-100pct`: `104.69x` vs `104.80x`; `reverse`: `2.42x` vs `2.42x`; `random-42`: `2.03x` vs `2.04x`).
- **Scope caveat:** These numbers are **shared-host native Lean C `-O2` microbenchmarks only** (under active cache management after root's 8 GiB reclaim at `22:54:20Z` including `~0.89 GiB` swap). They are **not** final benchmark figures, **not** browser/Wasm/app measurements, and **not** comparable across hosts.

---

## 4. Proof-Audit Delta & 221-Module Closure Static Analysis at `58e80f81`

### 4.1 Offline Proof-Audit Verification & Canaries

Retained pure-Python task evidence lives under `/home/ubuntu/.cache/lakeport/tasks/review-renderer-base-diff-20261122/proof-audit-evidence/` (`inventory.json`, `source-manifest.json`, `canaries.json`):
- `verify_receipt.py --require-transitive-sources .../bundles/scheduler.json`: **PASS** (`rc=0`, `verified: true`, `6/6` kernels, `0` errors).
- `verify_receipt.py --require-transitive-sources .../bundles/renderer_fast_placement.json`: **EXPECTED STALE** (`rc=1`, `verified: false`, `STALE_SOURCE_SHA256` on `CompleteDiff.lean`: receipt `36956f55...` vs disk `6cb3940b...`). Preserved untouched.
- `inventory.py` at `58e80f81`: **30** Lean packages, **977** Lean files, **6,861** static theorems (`6,699` public + `162` private), **221** `runtime_closure_library` modules (`2,265` theorems), **0** `Lean.*` runtime imports (`source-manifest.json` SHA-256 `6e59809ac83f288bdb02a018a95615cd830673d76f4a00020a175e8801acdad6`).
- `run_canaries.py --offline-only --control-receipt .../bundles/scheduler.json`: **10/10 PASS** (`all_canaries_rejected_as_expected: true`), including the deterministic `58e80f81` `sandbox_fail_closed` canary (`audit_probe_evidence: "deterministic_unavailable_fixture_not_live_sandbox"`, `audit_rc: 1`, `verify_receipt_error_codes: ["FAIL_CLOSED_SANDBOX_REQUIRED"]`). On this VM, live `bwrap` unprivileged userns remains unavailable (`apparmor_restrict_unprivileged_userns = 1`); no host sysctl changes were attempted.

### 4.2 Exact 221-Module Entry2+Style Closure Delta (vs Stale 220-Module Receipt `84559092...`)

Pure-Python dependency traversal over `LakeportWeb.Entry2.Root` + `LakeportStyle` at `58e80f81`:
- **Total Entry2+Style modules:** **221** (old receipt had `220`; `0` `Lean.*` runtime imports).
- **Reusable unchanged modules** (exact `source_sha256` + transitive `dependency_sha256` match against `/home/ubuntu/.cache/lakeport/tasks/web-acceptance-20261122/closure/receipt.json`, where all `c/`, `w32/`, `obj/`, `native/obj/plain/`, and `.olean` files remain intact): **137**.
- **Modules requiring rebuild (84 total):**
  - **1 new:** `LakeportHost.Renderer.Diff.BaseIndex`
  - **1 directly changed:** `LakeportHost.Renderer.CompleteDiff`
  - **82 transitively dirty reverse dependencies:** `LakeportHost.Renderer.Presentation`, `LakeportHost.Renderer.TextInvariant`, `LakeportWeb.Session2.*`, `LakeportWeb.Wire2.*`, `LakeportWeb.Entry2.*`, `LakeportStyle.App`, `LakeportStyle`.
- **Stale closure checks:**
  - `tools/verify-runtime-closure.py .../integration-validation-20261122/closure/receipt.json`: **FAIL** (`rc=1`, `FileNotFoundError` because emitted `c/` was pruned).
  - `tools/verify-runtime-closure.py .../web-acceptance-20261122/closure/receipt.json`: verifies `220` modules only against its recorded old worktree paths; `d287` strict CLI matcher (`packages/lakeport-cli/src/LakeportCli/Build/LeanCompile.lean:85`) checks current checkout `source_sha256` and must reject the old receipt against `58e80f81` `CompleteDiff.lean`.

---

## 5. Commands Executed, Results & Resource Telemetry

### Resource Guard Telemetry (Measured)
- **Host `MemAvailable`:** `45.93 – 46.06 GiB` (`>= 16 GiB` guard met; Swap `13.75 / 16.00 GiB` free).
- **Finite ancestor cgroup (`app-t3code-agents.slice`, `max = 55.78 GiB`):** raw headroom **`18.05 – 18.10 GiB`** (`>= 16 GiB` guard met; `< 20 GiB` preferred closure kickoff threshold; **`oom_kill = 11` unchanged**, 0 new OOM kills).
- **Disk free (`/home/ubuntu/.cache/lakeport/tasks`):** **`45.16 GiB`** (`>= 10 GiB` guard met).
- **Lock state observed at launch boundary:** `/home/ubuntu/.cache/lakeport/locks/pure-compile.lock` held exclusively (`FLOCK WRITE`) by PID `1085288` (`flock`).

| Command / Gate | Result | Details |
|---|---|---|
| `diff -u` against `/home/ubuntu/.t3/worktrees/lakeport/t3-d4c94eb3` (`1eff0fd4`) & `sha256sum` | **PASS** | All 3 files byte-identical to `1eff0fd4` |
| Forbidden-keyword scan & `git show cfbd5b19` statement diff | **PASS** | 0 forbidden keywords, 0 weakened theorems |
| Raw author log audit (`fast_initial_axioms.log`, `existing_tests_typecheck.log`, `bench_*.log`, `nm`, `CompleteDiff.c`/`Presentation.c`) | **PASS** | 219/219 standard axioms; 39/39 benchmark raw-sample parity; 11/11 symbols & C call chain verified |
| `python3 tools/proof-audit/verify_receipt.py --require-transitive-sources .../bundles/scheduler.json` | **PASS** (`rc=0`) | `verified: true`, `6/6` kernels |
| `python3 tools/proof-audit/verify_receipt.py --require-transitive-sources .../bundles/renderer_fast_placement.json` | **EXPECTED FAIL** (`rc=1`) | `STALE_SOURCE_SHA256` on `CompleteDiff.lean` |
| `python3 tools/proof-audit/inventory.py --out-dir .../review-renderer-base-diff-20261122/proof-audit-evidence` | **PASS** (`rc=0`) | 977 files, 6,861 theorems, 221 runtime closure modules, 0 `Lean.*` imports |
| `python3 tools/proof-audit/run_canaries.py --offline-only --control-receipt .../bundles/scheduler.json` | **PASS** (`rc=0`) | `10/10` offline canaries rejected as expected incl. deterministic `58e80f81` sandbox canary |
| `python3 tools/verify-runtime-closure.py .../integration-validation-20261122/closure/receipt.json` | **EXPECTED FAIL** (`rc=1`) | Emitted `c/` pruned |
| Bounded 6-kernel renderer proof delta (`BaseIndex`, `CompleteDiff`, `FastPlacement`, `FastPlacementProof`, `Placement`, `Correctness`, 48+46 subjects) | **UNRUN (`rc=3`)** | `LOCK_BUSY_REFUSAL acquiring pure-compile.lock` (PID `1085288`); no wait/poll loop |
| Coherent 221-module Entry2+Style closure build (137 reused + 84 rebuilt, retaining all `c/`/`.olean`/archives) | **UNRUN** | Blocked by `pure-compile.lock` contention (also raw cgroup headroom `18.10 GiB < 20 GiB` preferred kickoff) |
| Fresh `workspace-board` / `KeyedReorderRoot` Wasm build with `d287` CLI + Node/SSG/codec + Chrome startup/keyed/CDP-IME + comparable native/Wasm diff bench | **UNRUN** | Depends on coherent 221-module closure & free compile locks |
| Strict docs hygiene (`scripts/check-docs-hygiene.py --strict-baseline --check-fragments` & `scripts/test-check-docs-hygiene.py`) | **PASS** (`rc=0`) | Scanned `274` markdown files, `880` relative links (`715` valid), `0` new missing links, `0` new duplicate prefixes; `7/7` tests PASS |

---

## 6. Exact Smallest Follow-Up When `pure-compile.lock` Clears

Run sequentially (one process at a time, `-j1` / `EMCC_CORES=1`, per-child RSS `<= 3 GiB`, only after verifying host `MemAvailable >= 16 GiB`, finite cgroup headroom `>= 16 GiB` [`>= 20 GiB` preferred for closure kickoff], `oom_kill = 11` unchanged, disk `>= 10 GiB`, and non-blocking `pure-compile.lock -> lean-build.lock` free):

1. **Optional small test enhancement (before replay/closure):** Add the 4 `setOps.length > 4` guard-refusal & combined `rem+fresh+gt4` kernel witnesses + runtime checks to `packages/lakeport-host/tests/FastInitialRegression.lean` and typecheck with pinned Lean `4.35.0`.
2. **Priority 6-kernel proof delta (renderer only; leave remaining 11 packages / 375 `lakeport-session` modules to the quiescent full proof wave):**
   - Compile & 6-kernel replay (`leanchecker`, `leanchecker-paranoid`, `lean4lean`, `nanoda_bin`, `con-leche`, `con-ron`) over exact `BaseIndex`, `FastPlacement`, `FastPlacementProof`, `Placement`, `CompleteDiff`, `Correctness` + `FastInitialRegression` witnesses (borrowing unchanged oleans read-only from `/home/ubuntu/.cache/lakeport/tasks/proof-audit/olean`), covering all 48 prior `FastPlacementRegression` + all 46+ `FastInitialRegression` subjects, with exact transitive source closure and alpha statement digests.
   - Offline-verify the new bundle receipt via `python3 tools/proof-audit/verify_receipt.py --require-transitive-sources <new-receipt.json>`.
3. **Coherent 221-module Entry2+Style closure build (disk-backed under `/home/ubuntu/.cache/lakeport/tasks/`):**
   - Reuse the 137 hash-verified unchanged modules from `/home/ubuntu/.cache/lakeport/tasks/web-acceptance-20261122/closure` (verifying exact `source_sha256` + transitive `dependency_sha256` + `tools_sha256`), rebuild the 84 dirty modules (`BaseIndex`, `CompleteDiff`, and 82 reverse deps), retain ALL `c/`, `.olean`, `w32/`, `obj/`, `native/obj/plain/`, `libComponentEntry2Closure.a`, `libComponentEntry2Closure_linux.a`, and `receipt.json` (do NOT prune `c/`), and verify with `python3 tools/verify-runtime-closure.py <new-closure>/receipt.json`.
4. **Web Wasm & bounded Chrome re-acceptance (after compile/checker settles):**
   - Using read-only borrowed `d287` CLI (`f042717e...`, preserving `cliSourceSha = d287d7ee...`) explicitly bound to this checkout (`LAKEPORT_REPO`, `LAKEPORT_CLI_DIR`, own toolchain overlay pointing to the new 221-module closure), rebuild `workspace-board` and `KeyedReorderRoot` Wasm, verify `bootstrap_workspace_board_dist.mjs --check-only --require-receipt --require-repo-parity`, confirm `emitFastCore`/`BaseIndex` linkage symbols and zero mixed archives, run real-Wasm Node codec/SSG/unit suites + bounded serialized Chrome startup/keyed/CDP-IME tests, and optionally run a tiny comparable old-vs-new real-Wasm diff benchmark on identical app source (labeling all shared-host timings non-final).
