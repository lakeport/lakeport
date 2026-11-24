# Indexed Renderer Proof Replay, 221-Module SDK Closure, and Wasm/Browser Acceptance

**Date:** 2026-11-23  
**Base Commit:** `c7268ef6aba5b84d2d4d4810854ad4e4ccad9e62`  
**Branch:** `t3/indexed-renderer-proof-replay`  
**Task Artifact Root (disk-backed):** `/home/ubuntu/.cache/lakeport/tasks/renderer-221-replay-20261123`  
**Status:** Gates 1–5 executed and verified; downstream cross-host/CLI-manifest/OS-IME/final-n=100 gates remain external and explicitly open.

---

## 1. Scope and Provenance Boundaries

This execution run completes the indexed-renderer proof replay (`BaseIndex` + `CompleteDiff`), coherent current 221-module Entry2+Style SDK/runtime closure, real Wasm/Node/browser acceptance against that new 221-module closure, bounded comparable native and Wasm diff benchmarks + Wasm `-sSTACK_SIZE=1048576` stress testing, and the `lakeport-plugin-storage` proof-audit delta, while preserving strict provenance and artifact boundaries:

- **No stale 220-module or 219-module artifacts are labeled current.** Prior 220-module archives/browser receipts and the archived Linux candidate `3cf45530` (219-module SDK receipt) are strictly separated from the new 221-module closure (`receipt.json` SHA-256 `7c1c9858ac3733be7618f75ea1ada8f9a3fd211770c0c1638cf3778d395d32cd`).
- **Borrowed CLI boundary is explicitly separated.** Real Wasm app builds used the borrowed CLI binary `/home/ubuntu/.t3/worktrees/lakeport/t3-3cd206b3/packages/lakeport-cli/bin/lakeport` (SHA-256 `5038da1970b2674e30740ab8680ad4fc87c86f4639ae94bc8707ba05f87ef350`), whose prior build receipt `/home/ubuntu/.cache/lakeport/tasks/cli-final-gates-20261122/cli-build-receipt-v2.json` (SHA-256 `bd6a062c0b7293307fada42e70271df203d85f319957b85c1a00430119484fc7`) recorded its build against the earlier 220-module SDK. Zero git diff was verified between `2fc63f994cee405019a9b581ee23be10899bfc10` and `c7268ef6aba5b84d2d4d4810854ad4e4ccad9e62` across CLI inputs and web runtime assets. The borrowed CLI was pointed at the new 221-module closure solely via an explicit task overlay config (`toolchain.json` SHA-256 `7addafcff59e83e93d8b01708a4a197a64cf6dcb0e712493ed0d8eafed73fd0f`). No prior CLI receipt was forged or relabeled.
- **Original historical proof-audit evidence is untouched.** All files under `tools/proof-audit/evidence/{audit-summary.json,bundles/,canaries.json,continuation-7639fbb7/,inventory.json,packages/,source-manifest.json,test-harnesses.json}` and `/home/ubuntu/.cache/lakeport/tasks/{proof-audit,proof-audit-cont,renderer-221-execution-20261123,web-acceptance-20261122,web-reacceptance-20261122}` were preserved byte-for-byte.
- **No `bwrap` sandbox claim.** Host AppArmor restricts unprivileged user namespaces (`bwrap: setting up uid map: Permission denied`, status `unavailable_host_apparmor_userns`). Both new proof-audit receipts record `sandbox_usable: false` honestly and fail closed (`rc=1`, `FAIL_CLOSED_SANDBOX_REQUIRED`) under `verify_receipt.py --require-sandbox`.
- **`ndjson_axioms.py` is not an independent kernel.** It acts only as the policy and digest analyzer; independent proof checking is performed by the 6 external kernel executables (`leanchecker`, `leanchecker-paranoid`, `lean4lean`, `nanoda_bin`, `con-leche`, `con-ron`).
- **No false performance or conformance claims.** No FPS claim, no all-`O(n log n)` claim (`placeFast` retains `O(placeOps * N)` placement validation on `reverse`/`random-42`), no final `n=100` benchmark admission claim, and `production_codec_actual.test.mjs` is explicitly recorded as synthetic root-runtime coverage (not new Lean conformance).

### Exact Artifact & Source SHA-256 Bindings

| Artifact | Path | Bytes | SHA-256 |
|---|---|---:|---|
| `BaseIndex.lean` | `packages/lakeport-host/LakeportHost/Renderer/Diff/BaseIndex.lean` | 33,771 | `ba952ea4f786f513f2f6f5d49a2a9fe842e4e079fba9a2f1498c7cf980bcf36d` |
| `CompleteDiff.lean` | `packages/lakeport-host/LakeportHost/Renderer/CompleteDiff.lean` | 33,572 | `6cb3940bc78974af42a8fc785804f9d6010e25bd00b72372ecec43ce987e173a` |
| `FastInitialRegression.lean` (with 6 `>4` witnesses + `exceptOpsEq` fix) | `packages/lakeport-host/tests/FastInitialRegression.lean` | 39,370 | `8aaa762f63118ccaddd74229b0be1e1fccb153fa03bd0890960a2e142d05f6eb` |
| `FastPlacementRegression.lean` | `packages/lakeport-host/tests/FastPlacementRegression.lean` | 21,294 | `23476dda32c19308ec41b13f499650b87ddf86ea7290baab19ff074df31c646a` |
| Renderer Bundle Receipt v2 | `tools/proof-audit/evidence/renderer-indexed-base-diff-c7268ef6/bundles/renderer_indexed_base_diff.json` | 152,861 | `b24dc93d577bacdfaa9e8f6b40ac4af3e51488e08a4b6ec4f7f35ce4b8bf2ff4` |
| Renderer Retained NDJSON Export | `/home/ubuntu/.cache/lakeport/tasks/renderer-221-replay-20261123/proof-audit/exports/renderer_indexed_base_diff.ndjson` | 71,354,629 | `1a9d19db2afe231a6f4c3267c82758cc60a2898db0a7e46fe0912e8caf129eeb` |
| Storage Package Receipt v2 | `tools/proof-audit/evidence/storage-delta-c7268ef6/packages/lakeport-plugin-storage.json` | 15,272 | `126a306cf7eb2cc2cdbb48148a37fc44a61cb68527143c60430cd350f7a810a3` |
| Storage Subjects List | `tools/proof-audit/evidence/storage-delta-c7268ef6/packages/lakeport-plugin-storage.subjects.json` | 50,959 | `57e84ea0368362ea01c198318e0274ba8de4041169a1fbed72af5f070e01ebc` |
| Storage Retained NDJSON Export | `/home/ubuntu/.cache/lakeport/tasks/renderer-221-replay-20261123/storage-audit-cache/exports/pkg_lakeport_plugin_storage.ndjson` | 27,633,544 | `2556b7dc9d966113ae9d0659705e44b0bf77f9b16439376e84726498636a569e` |
| 221-Module Closure Receipt | `/home/ubuntu/.cache/lakeport/tasks/renderer-221-replay-20261123/closure/receipt.json` | 1,756,825 | `7c1c9858ac3733be7618f75ea1ada8f9a3fd211770c0c1638cf3778d395d32cd` |
| 221-Module Wasm Archive | `/home/ubuntu/.cache/lakeport/tasks/renderer-221-replay-20261123/closure/archives/libComponentEntry2Closure.a` | 9,792,518 | `2015eb3b84c2c27e6dfdfd638d196ab22005b035e3ab4d4aa3269c9274172f77` |
| 221-Module Linux Native Archive | `/home/ubuntu/.cache/lakeport/tasks/renderer-221-replay-20261123/closure/archives/libComponentEntry2Closure_linux.a` | 15,125,062 | `59fba36fcdd254ba1d57c703cbedf1f60251e64ee21050978c60612c77117393` |
| Task Overlay `toolchain.json` | `/home/ubuntu/.cache/lakeport/tasks/renderer-221-replay-20261123/wasm-apps/workspace-board-task/toolchain.json` | 9,369 | `7addafcff59e83e93d8b01708a4a197a64cf6dcb0e712493ed0d8eafed73fd0f` |
| Borrowed CLI Binary (220-era build) | `/home/ubuntu/.t3/worktrees/lakeport/t3-3cd206b3/packages/lakeport-cli/bin/lakeport` | 89,433,912 | `5038da1970b2674e30740ab8680ad4fc87c86f4639ae94bc8707ba05f87ef350` |
| Prior Borrowed CLI Receipt v2 (220-era) | `/home/ubuntu/.cache/lakeport/tasks/cli-final-gates-20261122/cli-build-receipt-v2.json` | 8,878 | `bd6a062c0b7293307fada42e70271df203d85f319957b85c1a00430119484fc7` |
| Web Runtime `dom-renderer.mjs` | `.../workspace-board/dist/web/runtime/dom-renderer.mjs` | — | `6bb71feb7700e555a505a8061a49b350105ae832f64060223aa9213ae7c1ac19` |
| Web Runtime `boot.mjs` | `.../workspace-board/dist/web/runtime/boot.mjs` | — | `8e6d279f180e801f57f67c7c8c443a747e5e1e31849974d00c80f26aff3515f1` |
| New `workspace-board` `app_lp2.wasm` | `/home/ubuntu/.cache/lakeport/tasks/renderer-221-replay-20261123/wasm-apps/workspace-board/dist/web/wasm/app_lp2.wasm` | 1,750,550 | `ef15e7eef10addcc5dacdc4e0e4628fffbf848831231c68eaa4d3a32bbc3e3e8` |
| New `workspace-board` `app_lp2.js` | `/home/ubuntu/.cache/lakeport/tasks/renderer-221-replay-20261123/wasm-apps/workspace-board/dist/web/wasm/app_lp2.js` | 154,130 | `61004ff9bd95a1ff0e1966a4265df8b5a4cc2b546665b6deb3a74dea388a1aab` |
| New `workspace-board` Bootstrap Receipt | `/home/ubuntu/.cache/lakeport/tasks/renderer-221-replay-20261123/wasm-apps/workspace-board/dist/bootstrap-receipt.json` | — | `158e6d19ce3e4bdff74dfbe637f55f3eef245fd9fb8bf03eace62effb266290b` |
| New `benchmark-conformance` `app_lp2.wasm` | `/home/ubuntu/.cache/lakeport/tasks/renderer-221-replay-20261123/wasm-apps/bench-conformance-stage/benchmark-conformance/dist/web/wasm/app_lp2.wasm` | 1,503,728 | `10515ef72b6c05e529bcda220030322eabfc5d06dfcff8e7e2be69ea153978ca` |
| New `KeyedReorderRoot` `app_lp2.wasm` | `/home/ubuntu/.cache/lakeport/tasks/renderer-221-replay-20261123/wasm-apps/keyed-reorder/wasm/app_lp2.wasm` | 2,754,177 | `3e796c53da1f2283bf183d3cfa9cf653edaf72c0404e7d47e1cdc94acc4acf77` |
| New `KeyedReorderRoot` `app_lp2.js` | `/home/ubuntu/.cache/lakeport/tasks/renderer-221-replay-20261123/wasm-apps/keyed-reorder/wasm/app_lp2.js` | 75,140 | `5e7220cd4a58d478193f309b9ceac6cc5726daff62248cd18582a721c842c4a8` |
| Gate 4 Native Bench Binary | `/home/ubuntu/.cache/lakeport/tasks/renderer-221-replay-20261123/bench/bench_native` | 2,336,280 | `dd47717ca51c7210e33f396e71ca54955fd5a7d36824de0390abe74fda5ef18f` |
| Gate 4 Wasm Bench Binary (`-sSTACK_SIZE=1048576`) | `/home/ubuntu/.cache/lakeport/tasks/renderer-221-replay-20261123/bench/bench_wasm.wasm` | 1,718,353 | `a9b52dadd013b383744e711530aa0e9f986c5d92f0c580347d5ab676f7b8c287` |
| Gate 4 Results JSON | `/home/ubuntu/.cache/lakeport/tasks/renderer-221-replay-20261123/bench/gate4-results.json` | 15,196 | `b48e305fadb52671eba82d656139918808782b674087fec9d6b0a7778bd4f5da` |

---

## 2. Gate 1: New `>4` Witnesses and Six-Kernel Proof Replay

1. **Witness Patch & Defect Fix (`packages/lakeport-host/tests/FastInitialRegression.lean`):**
   - Applied `/home/ubuntu/.cache/lakeport/tasks/renderer-221-execution-20261123/fast_initial_gt4_witnesses.patch` (SHA-256 `3812f31770ddda322f3d673714fa188b496dec7a879771079049e52819c4292f`), adding 6 `>4` `setOps` witnesses (guard refusal, combined removal+fresh+`>4`, semantic/physical/capacity/op-separation).
   - Fixed a missing `BEq (Except HostErr (List Op))` instance in the uncompiled prior patch (which caused `sorryAx` in witness 6 and type errors on lines 431 & 537) by adding `private def exceptOpsEq`.
   - Kernel-compiled and runtime-executed `FastInitialRegression` (compile PASS 10.5s / 643.5 MB, **52 axiom subjects** = 35 core + 11 old + 6 new witnesses, 0 forbidden; runtime exhaustive/adversarial/gt4 PASS 5.6s / 672.5 MB) and `FastPlacementRegression` (PASS 2.3s / 603.6 MB, **48 axiom subjects**, 0 forbidden).
2. **Sequential Proof Compile & Six-Kernel NDJSON Replay:**
   - Verified read-only reuse of `BaseIndex.olean` (`90a5199396b5...`) and `FastPlacement.olean` (`a4cdd90dde64...`), and compiled `FastPlacementProof`, `Placement`, `CompleteDiff`, `Correctness`, and regression modules with `lean -j1`.
   - Replayed **243 target declarations** (48 `FastPlacement` + 52 `FastInitial` + non-helper module theorems) across all 6 independent kernels on the retained NDJSON export (`1a9d19db...`, 71.35 MB):
     - `leanchecker`: PASS (`rc=0`, 18.374s, 218.5 MB)
     - `leanchecker-paranoid`: PASS (`rc=0`, 22.200s, 218.5 MB)
     - `lean4lean`: PASS (`rc=0`, 25.521s, 218.5 MB)
     - `nanoda_bin`: PASS (`rc=0`, 13.361s, 218.5 MB)
     - `con-leche`: PASS (`rc=0`, 22.982s, 218.5 MB)
     - `con-ron`: PASS (`rc=0`, 12.531s, 245.4 MB)
   - Permitted axioms only: `propext`, `Classical.choice`, `Quot.sound` (0 forbidden axioms; 0 missing FP48; 0 missing FI52; 7 direct sources, 24 transitive sources).
   - Peak RSS: compile 672.5 MB, export 888.7 MB, checker 245.4 MB.
3. **Receipt Verification:**
   - `verify_receipt.py --require-transitive-sources tools/proof-audit/evidence/renderer-indexed-base-diff-c7268ef6/bundles/renderer_indexed_base_diff.json` → **PASS** (`verified=true`, `export_reverified=true`, 6/6 kernels, 0 errors, 0 warnings, `rc=0`).
   - `verify_receipt.py --require-transitive-sources --require-sandbox ...` → **FAIL-CLOSED** (`rc=1`, `FAIL_CLOSED_SANDBOX_REQUIRED`, `unavailable_host_apparmor_userns`).
   - `verify_receipt.py --require-transitive-sources tools/proof-audit/evidence/continuation-7639fbb7/bundles/scheduler.json` → **PASS** (`verified=true`, 6/6 kernels, `rc=0`).
   - `verify_receipt.py tools/proof-audit/evidence/bundles/renderer_fast_placement.json` → **EXPECTED STALE** (`rc=1`, `STALE_SOURCE_SHA256` on `CompleteDiff.lean`).

---

## 3. Gate 2: Coherent Current 221-Module Entry2+Style Runtime Closure

- Built `/home/ubuntu/.cache/lakeport/tasks/renderer-221-replay-20261123/closure` in 253.32s using `lean -j1`, `EMCC_CORES=1`, nonblocking canonical locks (`pure-compile.lock -> lean-build.lock`), and 3072 MiB child RSS watchdog.
- **Verified reuse vs fresh build:** 133 unchanged modules were byte-for-byte reused (including `c/`, `w32/`, `lib/`, `obj/`, `native/obj/plain/`) from read-only `/home/ubuntu/.cache/lakeport/tasks/unify-history.drzeyr/root-promotion/closure` only after verifying tool versions, upstream digests, `dependency_sha256`, `source_sha256`, and all artifact hashes; 88 dirty/new/missing-C modules were compiled completely fresh.
- **All emitted C and artifacts preserved (no pruning):** `c/` = 221 files, `w32/` = 221 files, `obj/` = 221 files, `native/obj/plain/` = 221 files, plus `lib/` oleans + companions, `archives/libComponentEntry2Closure.a`, `archives/libComponentEntry2Closure_linux.a`, and `receipt.json`.
- **Peak RSS:** lean 913.9 MB, lower 550.1 MB, emcc 108.8 MB, cc 65.5 MB, archive 57.5 MB.
- **Verification:** `python3 tools/verify-runtime-closure.py /home/ubuntu/.cache/lakeport/tasks/renderer-221-replay-20261123/closure/receipt.json` → **`verified 221 current modules`**.

---

## 4. Gate 3: Real Wasm Builds, Live Callgraph Proof, Node/SSG/Codec, and Real Browsers

### 4.1 Real Wasm Builds & Post-GC Live Callgraph Proof

Three real Wasm applications were compiled and linked against the new 221-module `libComponentEntry2Closure.a` (`2015eb3b...`):

1. `workspace-board` (`app_lp2.wasm` 1,750,550 B, SHA-256 `ef15e7ee...`) via `bootstrap_workspace_board_dist.mjs` with `lakeport-proof-admission/2`; passed `--check-only --require-receipt --require-repo-parity` (`driftedRuntimeFiles: []`, `runtimeCDrift: []`, `webRuntimeJsDrift: []`).
2. `benchmark-conformance` (`app_lp2.wasm` 1,503,728 B, SHA-256 `10515ef7...`) via borrowed CLI + overlay config.
3. `KeyedReorderRoot` (`app_lp2.wasm` 2,754,177 B, SHA-256 `3e796c53...`) via `build_keyed_reorder_wasm.py`.

Disassembly of `workspace-board` `app_lp2.wasm` via `wasm-dis` + `app_lp2.js.symbols` (post `-Wl,--gc-sections`) directly proves live binding to the new indexed renderer path:
- `[1875] l_Lakeport_Host_Renderer_emitPresented___redArg` → calls `[1873] l_Lakeport_Host_Renderer_Complete_emit`
- `[1873] l_Lakeport_Host_Renderer_Complete_emit` → calls `[1830] l_Lakeport_Host_Renderer_placeFast` and `[1872] l_Lakeport_Host_Renderer_Complete_emitFastCore`
- `[1872] l_Lakeport_Host_Renderer_Complete_emitFastCore` → calls `[1850] indexForest`, `[1852] indexForestCount`, `[1858] trimCheckedIndexed`, `[1864] updatePropsIndexed`, `[1871] Complete_setKeptCheckedRev`
- `emitReference` was dead-code eliminated by `-Wl,--gc-sections`. Symbol maps for `benchmark-conformance` and `KeyedReorderRoot` likewise confirm live `BaseIndex` symbols.

### 4.2 Node / SSG / Codec Acceptance Suites (against new 221-module Wasm)

- 10 Node Web suites (`elements_a11y`, `typed_elements`, `hmr_effects`, `hmr_sse_composition_supersession`, `hmr_state_and_reconciliation`, `transports_media_plugins`, `ssg_svg_release`, `wasm_startup_failure` 28/28 with `LAKEPORT_REAL_WASM_DIR`, `dom_reorder_composition`, `ssg_fixture_bootstrap`): **146/146 PASS (0 skipped)**.
- `test_web_router_motion.mjs`: **9/9 PASS**.
- `canonical_codec_actual.test.mjs` against new `workspace-board` Wasm: **PASS**.
- `production_codec_actual.test.mjs`: **PASS** *(caveat: exercises synthetic root-runtime fixtures only; does not establish new Lean conformance)*.

### 4.3 Serialized Real Browser Suites (against new 221-module Wasm)

Run one browser process at a time with disk-backed short `TMPDIR=/home/ubuntu/.cache/lakeport/tasks/r221t` (no `/dev/shm`):

- **Chrome 159 Startup (`wasm_startup_browser.test.mjs`):** initial run 7/8 (subtest 5 hit a 40 ms load-timing race where `p2` superseded `p1` before `p1` requested `/wasm/slow.wasm`); immediate clean re-run **8/8 PASS** (18.1s).
- **Chrome 159 Keyed Reorder + Native CDP IME Preedit (`keyed_reorder_browser.test.mjs` on new `KeyedReorderRoot`):** **7/7 PASS** (17.2s).
- **Chrome 159 HMR SSE + Native CDP IME Preedit A/B/C (`hmr_sse_ime_browser.test.mjs` on new `benchmark-conformance`):** **2/2 PASS** (6.1s).
- **Firefox 159 Nightly BiDi (`firefox_cross_browser.test.mjs` on new `workspace-board` + new `KeyedReorderRoot`):** **4/4 PASS** (17.4s) *(caveat: composition checks in Firefox BiDi use synthetic DOM `CompositionEvent`, not native Gecko IME preedit)*.

---

## 5. Gate 4: Comparable Bounded Native & Wasm Benchmark + Wasm `-sSTACK_SIZE=1048576` Stress

**Methodology:** Same Lean harness (`RendererBenchStress.lean`) compiled to both native Linux (`cc -O2` linked against `libComponentEntry2Closure_linux.a`) and Wasm (`emcc`/`em++ -O3 -sSTACK_SIZE=1048576` linked against `libComponentEntry2Closure.a`). Each workload compares:
- **Old:** `priorEmitWithPlaceFast` (`Complete.initialReference` + `runBatch` + `placeFast`)
- **New:** `Complete.emit` (indexed `BaseIndex` + `emitFastCore` + `placeFast`)

Exact output equality (`exceptOpsEq = true`) is asserted before timing. Inputs are fetched from an `IO.Ref` inside the timed region, evaluated via `@[noinline]` wrappers (`evalOldCount`/`evalNewCount`), and accumulated into a checksum `IO.Ref` before stopping the clock to prevent Lean/LLVM hoisting or dead-code elimination. Warmup = 2, samples = 10. **These are bounded diagnostic measurements, not final `n=100` benchmark admission or FPS claims.**

### 5.1 Comparable Diff Timings (Median µs, 10 Samples; `ops_eq=true` on all 22/22 workloads)

| Workload | `ops` | Native Old Med (µs) | Native New Med (µs) | Native Ratio | Wasm Old Med (µs) | Wasm New Med (µs) | Wasm Ratio |
|---|---:|---:|---:|---:|---:|---:|---:|
| `n=100:noop` | 0 | 1,621 | 168 | 9.6x | 4,250 | 136 | 31.3x |
| `n=100:text-edit-1` | 1 | 1,446 | 265 | 5.5x | 2,867 | 237 | 12.1x |
| `n=100:text-edit-10pct` | 10 | 1,551 | 304 | 5.1x | 4,435 | 199 | 22.3x |
| `n=100:text-edit-100pct` | 100 | 2,555 | 290 | 8.8x | 8,091 | 219 | 36.9x |
| `n=100:head-to-tail` | 1 | 1,551 | 317 | 4.9x | 5,485 | 229 | 24.0x |
| `n=100:del+prepend-10pct` | 30 | 1,646 | 353 | 4.7x | 2,721 | 313 | 8.7x |
| `n=100:reverse` | 99 | 2,322 | 1,100 | 2.1x | 3,350 | 1,380 | 2.4x |
| `n=100:random-42` | 84 | 2,319 | 1,195 | 1.9x | 7,060 | 2,188 | 3.2x |
| `n=500:noop` | 0 | 49,162 | 1,123 | 43.8x | 67,889 | 1,379 | 49.2x |
| `n=500:text-edit-1` | 1 | 42,289 | 1,506 | 28.1x | 56,357 | 972 | 58.0x |
| `n=500:text-edit-10pct` | 50 | 53,566 | 2,015 | 26.6x | 57,827 | 1,082 | 53.4x |
| `n=500:text-edit-100pct` | 500 | 71,650 | 1,986 | 36.1x | 142,179 | 2,230 | 63.8x |
| `n=500:head-to-tail` | 1 | 60,823 | 2,210 | 27.5x | 62,337 | 1,332 | 46.8x |
| `n=500:del+prepend-10pct` | 150 | 50,982 | 4,647 | 11.0x | 59,702 | 3,662 | 16.3x |
| `n=500:reverse` | 499 | 89,633 | 36,252 | 2.5x | 97,415 | 40,601 | 2.4x |
| `n=500:random-42` | 459 | 81,321 | 33,763 | 2.4x | 100,033 | 35,137 | 2.8x |
| `n=1000:noop` | 0 | 314,328 | 2,790 | 112.7x | 273,251 | 1,379 | 198.2x |
| `n=1000:text-edit-1` | 1 | 216,107 | 4,153 | 52.0x | 334,790 | 3,045 | 109.9x |
| `n=1000:text-edit-10pct` | 100 | 243,641 | 6,579 | 37.0x | 226,840 | 2,329 | 97.4x |
| `n=1000:text-edit-100pct` | 1000 | 404,373 | 5,380 | 75.2x | 439,578 | 3,170 | 138.7x |
| `n=1000:head-to-tail` | 1 | 205,104 | 5,546 | 37.0x | 283,670 | 2,772 | 102.3x |
| `n=1000:del+prepend-10pct` | 300 | 272,148 | 15,089 | 18.0x | 393,440 | 16,274 | 24.2x |

Full raw 10-sample arrays for every workload are preserved in `/home/ubuntu/.cache/lakeport/tasks/renderer-221-replay-20261123/bench/gate4-results.json` (SHA-256 `b48e305f...`). As expected from `placeFast`'s `O(placeOps * N)` placement validation, full-permutation workloads (`reverse` and `random-42` at `N=500`) show ~2.4–2.8x speedup rather than linear scaling; this work does **not** claim all-`O(n log n)` diff complexity.

### 5.2 Wasm `-sSTACK_SIZE=1048576` Stack Stress Boundary

- **Flat siblings (`runFlatStress`, 4 workloads per size):**
  - `n=500`: PASS (`noop` 30.2 ms, `text-edit-1` 7.4 ms, `text-edit-10pct` 3.8 ms, `head-to-tail` 4.2 ms; 72.8 MB RSS)
  - `n=2000`: PASS (`noop` 83.5 ms, `text-edit-1` 74.0 ms, `text-edit-10pct` 37.9 ms, `head-to-tail` 30.1 ms; 77.4 MB RSS)
  - `n=5000`: PASS (`noop` 99.8 ms, `text-edit-1` 126.4 ms, `text-edit-10pct` 19.5 ms, `head-to-tail` 23.4 ms; 74.3 MB RSS)
  - `n=7500`: PASS (`noop` 55.7 ms, `text-edit-1` 63.1 ms, `text-edit-10pct` 60.6 ms, `head-to-tail` 73.9 ms; 75.7 MB RSS)
  - **`n=10000`: PARTIAL / STACK OVERFLOW BOUNDARY HIT** — `noop` PASS (56.9 ms), `text-edit-1` PASS (56.8 ms), **`text-edit-10pct` (1,000 `setProps` ops, crossing the `>4` indexed path threshold) overflowed the 1 MiB Wasm C stack (`RangeError`/trap) inside `wasm-function[1050] = l_Lakeport_Host_Renderer_updatePropsIndexed`** (resolved via `--emit-symbol-map`). Because `updatePropsIndexed` in `BaseIndex.lean` is structurally recursive over the flat sibling `List Node`, ~10,000 live Wasm frames exceed `-sSTACK_SIZE=1048576` whereas `<=7,500` flat siblings succeed. Follow-up tail-recursive conversion of `updatePropsIndexed` (and similar list traversals) is logged as a concrete bounded optimization item.
- **Deeply nested single-child chain (`runDeepStress`, `noop` + leaf `edit`):**
  - `depth=50, 100, 250, 500, 1000, 2000, 4000, 5000`: **ALL PASS** under `-sSTACK_SIZE=1048576` (`depth=5000`: `noop` 206.3 ms, `edit` 217.4 ms, 81.6 MB RSS).

---

## 6. Gate 5: `lakeport-plugin-storage` Proof-Audit Delta

With ample headroom (`MemAvailable` 31.32 GiB, raw ancestor cgroup headroom 22.39 GiB, disk 31.0 GiB, `oom_kill=11`), `tools/proof-audit/audit.py` was executed strictly on `--packages lakeport-plugin-storage` into the new directory `tools/proof-audit/evidence/storage-delta-c7268ef6/` (borrowing read-only oleans from `/home/ubuntu/.cache/lakeport/tasks/proof-audit/olean`; full storage runtime test runner was **not** touched or re-run):

- **Scope:** 3 modules (`LakeportStorage.SecureKV`, `LakeportStorage.Sqlite`, `LakeportStorage`), 74 static theorem declarations in inventory → **110 non-helper theorems replayed** (90 user-declared + 20 `ctor_inj`/`struct_prop_proj`), 7 transitive source files.
- **Six-Kernel Independent Replay (`pkg_lakeport_plugin_storage.ndjson`, 27.63 MB, SHA-256 `2556b7dc...`):**
  - `leanchecker`: PASS (30.280s, 267.8 MB)
  - `leanchecker-paranoid`: PASS (32.386s, 221.9 MB)
  - `lean4lean`: PASS (31.822s, 192.1 MB)
  - `nanoda_bin`: PASS (17.135s, 104.6 MB)
  - `con-leche`: PASS (33.006s, 183.0 MB)
  - `con-ron`: PASS (14.096s, 237.3 MB)
- **Axioms:** `propext`, `Classical.choice`, `Quot.sound` only (`ndjson_policy_ok=true`, 0 forbidden axioms, 0 local axioms/opaques/unsafe defs).
- **Peak RSS:** compile 721.1 MB, export 763.3 MB, checker 267.8 MB.
- **Receipt Verification:**
  - `verify_receipt.py --require-transitive-sources tools/proof-audit/evidence/storage-delta-c7268ef6/packages/lakeport-plugin-storage.json` → **PASS** (`verified=true`, `export_reverified=true`, 6/6 kernels, 0 errors, 0 warnings, `rc=0`).
  - `verify_receipt.py --require-transitive-sources --require-sandbox ...` → **FAIL-CLOSED** (`rc=1`, `FAIL_CLOSED_SANDBOX_REQUIRED`, `unavailable_host_apparmor_userns`).

---

## 7. Resource Guard Telemetry & Cleanup

- Every heavy process checked host `MemAvailable >= 16 GiB`, all-finite-ancestor raw cgroup headroom `>= 16 GiB` via `packages/lakeport-plugin-storage/tests/runner_safety.py`, disk free `>= 10 GiB`, and `oom_kill == 11` unchanged across all ancestor cgroups.
- Maximum observed child RSS across the entire run: **913.9 MB** (221-module closure Lean compile), well below the **3072 MiB** watchdog limit.
- Zero OOM kills incurred during the run (`oom_kill` remained `11` start-to-finish). Zero lock waits/retries/bypasses. Zero global/other-owner cache reclaim.
- Temporary scratch files (`r221t`, `bench/tmp`, `storage-inv`) removed after completion while preserving all receipts, NDJSON exports, all 221 closure `c/`/`w32/`/`lib/`/`obj/`/`native/`/`archives/`/`receipt.json`, built Wasm apps, and Gate 4 results.

---

## 8. Remaining Open / Downstream Gates

The following gates are outside the scope of this execution run and remain explicitly incomplete:
1. Full CLI rebuild & v2 build-receipt capture against the new 221-module SDK manifest (replacing the borrowed 220-era CLI binary `5038da19...`).
2. Cross-host integration & re-acceptance on Windows, Apple (macOS/iOS), Linux GTK/native host integration (beyond archived `3cf45530`), and Setup/installer surfaces.
3. Physical OS IME testing (Windows/macOS/Linux native IME beyond Chrome CDP synthetic/preedit and Firefox synthetic `CompositionEvent`), Safari/WebKit browser acceptance, and assistive-technology/screen-reader testing.
4. Final `n=100` statistical benchmark admission and follow-up tail-recursion refactor of `updatePropsIndexed` to lift the Wasm 1 MiB stack limit above 7,500 flat siblings for `>4` `setProps` updates.
5. Sandboxed (`bwrap`) proof-audit verification on a host permitting unprivileged user namespaces (`verify_receipt.py --require-sandbox`).
