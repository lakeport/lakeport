# Proof-Backed Tail-Recursive `BaseIndex` Repair, Official-Header Proof Audit, and 221-Module Wasm/Browser Acceptance

**Date:** 2026-11-23  
**Base Commit:** `e6cf32c11ca6e044a91aeb6b9bc39f2e73f0f805`  
**Branch:** `t3/repair-baseindex-tail-recursion`  
**Task Artifact Root (disk-backed):** `/home/ubuntu/.cache/lakeport/tasks/renderer-tailrec-accept-20261123`  
**Status:** Gates A–E executed and verified; residual unowned `Operations.lean` (`HostForest.insertSibling`) recursion boundary at `flat n=10000` `head-to-tail` honestly recorded; downstream CLI/cross-host/OS-IME/final-`n=100`/sandboxed-`bwrap` gates remain explicitly open.

---

## 1. Scope, Applied Patches, and Provenance Boundaries

This wave compiles, formally verifies across 6 independent kernels, rebuilds a coherent current 221-module Entry2+Style runtime closure for, stress-tests (native + 1 MiB Wasm), and re-accepts in real Wasm consumers and browsers:
1. The proof-backed tail-recursion repair of [`BaseIndex.lean`](../../packages/lakeport-host/LakeportHost/Renderer/Diff/BaseIndex.lean) fixing the previously reproduced `flat n=10000` `>4`-`setProps` Wasm `-sSTACK_SIZE=1048576` stack overflow inside `updatePropsIndexed` (and lifting `BaseIndex` flat traversals cleanly past `n=50000` under a 1 MiB Wasm C stack).
2. The official Lean 4.35 header/import source-binding and `module-cache/2` split-companion proof-audit harness ([`audit.py`](../../tools/proof-audit/audit.py), [`inspect_module.lean`](../../tools/proof-audit/inspect_module.lean), [`test_header_binding.py`](../../tools/proof-audit/test_header_binding.py)).

### Applied Historical Patches (SHA-256 Verified & Preserved Unmodified)

1. `/home/ubuntu/.cache/lakeport/tasks/renderer-tailrec-prep-20261123/renderer_tailrec_repair.patch` — SHA-256 `ead4b8fe3dd7715bddf6263f3882891b0b9e6dd982024a76ca354966d24923a8` (unmodified)
2. `/home/ubuntu/.cache/lakeport/tasks/renderer-tailrec-review-20261123/renderer_tailrec_review_fixes.patch` — SHA-256 `ec2c566b1380528f862af76b880d69808721048841eccc7fe8e3e21346ad6b5c` (unmodified)
3. `/home/ubuntu/.cache/lakeport/tasks/polish-orchestration-ixh7p28u/proof-header-repair-prep/official-header-source-binding-after-cache-review.patch` — SHA-256 `b8f73ff190ba24349f7d4d273e9081460b9a0dd371202d79cf4d051b16593d6d` (unmodified)

### Targeted Compile, Coverage, and `-O3` Verification Repairs (Owned Files Only)

- [`packages/lakeport-host/LakeportHost/Renderer/Diff/BaseIndex.lean`](../../packages/lakeport-host/LakeportHost/Renderer/Diff/BaseIndex.lean): Fixed Lean 4.35 termination tactics (`decreasing_by all_goals (simp [*, ...]; try omega)`), bound match equalities (`match _ : kids with` / `match _ : rest with`), used `.eq_def` in `allAbsentLoop_eq` / `trimCheckedLoop_eq`, and parenthesized `&&` around `=` in `allAbsentLoop_eq`. All 56 original theorem signatures are preserved byte-for-byte.
- [`packages/lakeport-host/tests/FastInitialRegression.lean`](../../packages/lakeport-host/tests/FastInitialRegression.lean): Added Section 5d (direct `allAbsentIndexed == true` parity on disjoint deep-200 and branching `4x4x4` forests) and Section 5e (deep `depth=20` and `3x3x3` branching `>4`-edit end-to-end `Complete.emit` vs `emitReference` parity). All 17 original theorem signatures are preserved byte-for-byte.
- [`packages/lakeport-host/tests/RendererTailRecStress.lean`](../../packages/lakeport-host/tests/RendererTailRecStress.lean): Added disjoint-index `allAbsentIndexed == true` parity checks in Mode 0 and hoisted Mode 5 helper input setup outside `timeNs`.
- [`tools/proof-audit/audit.py`](../../tools/proof-audit/audit.py) & [`tools/proof-audit/test_header_binding.py`](../../tools/proof-audit/test_header_binding.py): Deferred unaccounted-dependency refusal in `_bind_official_headers` solely for modules categorized as `example_bound_library` (`LakeportWeb.Entry` importing `examples/web-host/Consumers.lean`) so unrelated bundles can initialize, while ALL other modules fail closed in `_bind_official_headers` AND `compile_module` refuses unaccounted dependencies unconditionally for every module. Covered by `test_example_bound_library_deferred_at_bind_but_refused_at_compile`.
- [`tools/benchmarks/run-renderer-tailrec-stress.py`](../../tools/benchmarks/run-renderer-tailrec-stress.py) & [`tools/benchmarks/test_renderer_tailrec_runner.py`](../../tools/benchmarks/test_renderer_tailrec_runner.py): Under Emscripten 3.1.44 `-O3`, `wasm-metadce` / export minification strips unreferenced `__stack_low`/`__stack_high` exports and LLVM inlines private `*Loop` helpers into their `BaseIndex` entrypoints (`updatePropsIndexed`, `trimCheckedIndexed`, `ofLeafList`, `concatSiblings`). Preserved strict `verify_wasm_stack` and `verify_repair_symbols` contracts untouched, added `-sEXPORTED_FUNCTIONS+=_emscripten_stack_get_base,_emscripten_stack_get_end`, added `verify_linked_wasm_stack` (cross-checking Wasm global 0 `__stack_pointer` initial value against live `_emscripten_stack_get_base()` / `_emscripten_stack_get_end()`), and added `verify_linked_repair_codegen` (disassembling the linked `.wasm` binary via `wasm-dis` to verify actual Wasm `(loop ...)` instructions, zero direct self-calls, and zero calls to `*Ref` baselines or erased termination measures).

### Strict Provenance & Non-Claim Boundaries

- **`CompleteDiff.lean` byte-identical:** `6cb3940bc78974af42a8fc785804f9d6010e25bd00b72372ecec43ce987e173a` (verified unchanged).
- **Zero edits to unowned surfaces:** No changes to `Operations.lean`, `Setup`, `NativeOpt`, `WasmCache`, CLI source, historical proof-audit evidence, prior closures, or prior receipts.
- **Borrowed CLI boundary:** Real Wasm app builds used the borrowed 220-era CLI binary `/home/ubuntu/.t3/worktrees/lakeport/t3-3cd206b3/packages/lakeport-cli/bin/lakeport` (SHA-256 `5038da1970b2674e30740ab8680ad4fc87c86f4639ae94bc8707ba05f87ef350`, source SHA `2fc63f994cee405019a9b581ee23be10899bfc10`, prior receipt `/home/ubuntu/.cache/lakeport/tasks/cli-final-gates-20261122/cli-build-receipt-v2.json` SHA-256 `bd6a062c0b7293307fada42e70271df203d85f319957b85c1a00430119484fc7` untouched). `git diff --stat 2fc63f99..HEAD` across `packages/lakeport-cli/src`, `web-runtime`, `lakeport-web/host`, and `lakeport-host/native` shows changes only in `Setup.lean` and `runtime-bundle-contract.json` (zero diff in `WasmCache.lean`, `web-runtime`, or C runtime sources). The CLI was pointed at the new 221-module closure solely via an explicit task overlay `toolchain.json` (`f0a9abfe...`).
- **Initializer pruning policy (`LAKEPORT_NO_INIT_TREESHAKE=1`):** All fresh Wasm app builds ran with `LAKEPORT_NO_INIT_TREESHAKE=1` to select the unpruned compiled Lean reference (`workspace-board` `app_lp2.wasm` 3,276,229 B; `benchmark-conformance` `app_lp2.wasm` 3,029,591 B; `KeyedReorderRoot` direct unpruned link 2,759,805 B). Initializer tree-shaking optimizer admission is **not** claimed.
- **No `bwrap` sandbox claim:** Host AppArmor denies unprivileged user namespaces (`unavailable_host_apparmor_userns`). Receipt records `sandbox_usable: false` and fails closed (`rc=1`, `FAIL_CLOSED_SANDBOX_REQUIRED`) under `verify_receipt.py --require-sandbox`.
- **No whole-emitter stack-safety claim:** While `BaseIndex` is now stack-safe through `n=50000` flat siblings and `depth=5000` under 1 MiB Wasm stack, full placement-move workloads (`head-to-tail`) at `n=10000` still hit the unowned recursive `HostForest.insertSibling` in `packages/lakeport-host/LakeportHost/Renderer/Operations.lean:693` (Section 5.2).
- **No false performance / browser / IME claims:** Shared-host `n=10` compare timings are bounded diagnostic measurements (not final `n=100` statistical benchmark admission, no FPS claim, no all-`O(n log n)` claim). `production_codec_actual.test.mjs` exercises synthetic C root-runtime bindings only. Firefox BiDi composition checks use synthetic DOM `CompositionEvent` (not native Gecko OS IME). Physical OS IME, Safari/WebKit, assistive technology / screen readers, and Windows/macOS/iOS/Android/Linux-GTK host re-acceptance were **not** run.

---

## 2. Exact Artifact & Source SHA-256 Bindings

| Artifact | Path | Bytes | SHA-256 |
|---|---|---:|---|
| `BaseIndex.lean` (repaired) | `packages/lakeport-host/LakeportHost/Renderer/Diff/BaseIndex.lean` | 53,764 | `bb9feeab8b05399bb768de7f1b55ccafd8f0d02dd5200eeddaebe926c043d178` |
| `CompleteDiff.lean` (byte-identical) | `packages/lakeport-host/LakeportHost/Renderer/CompleteDiff.lean` | 93,411 | `6cb3940bc78974af42a8fc785804f9d6010e25bd00b72372ecec43ce987e173a` |
| `FastInitialRegression.lean` | `packages/lakeport-host/tests/FastInitialRegression.lean` | 50,603 | `2d347d444cefa393e172352b669930d1cc44c90ad80b003ba06a18804e0acc38` |
| `FastPlacementRegression.lean` | `packages/lakeport-host/tests/FastPlacementRegression.lean` | 21,294 | `23476dda32c19308ec41b13f499650b87ddf86ea7290baab19ff074df31c646a` |
| `RendererTailRecStress.lean` | `packages/lakeport-host/tests/RendererTailRecStress.lean` | 27,734 | `bf98b05ac7abd64f3221d8553dc84d93f071f20a6c7ad905451ce2b904f11f17` |
| Proof Bundle Receipt v2 | `tools/proof-audit/evidence/renderer-tailrec-e6cf32c1/bundles/renderer_indexed_base_diff.json` | 168,993 | `6d0231e8d0b520afe4752ccbd2e009a76800ed63fa55fd6093ce82627c7b6b3c` |
| Proof Inventory | `tools/proof-audit/evidence/renderer-tailrec-e6cf32c1/inventory.json` | 1,014,206 | `41a81763daffe33ea34d15b9a2b0e1d8e8aacb6b97a85c2a69d8145bb2d6a5bd` |
| Source Manifest | `tools/proof-audit/evidence/renderer-tailrec-e6cf32c1/source-manifest.json` | 321,958 | `7ff0581386c7628439793595419bbde8b9cc27cc98913ad807a799f467058a03` |
| Retained NDJSON Export | `/home/ubuntu/.cache/lakeport/tasks/renderer-tailrec-accept-20261123/proof-audit-cache/exports/renderer_indexed_base_diff.ndjson` | 72,720,723 | `6673b4315868a356aba198413ce859bcd44006e06a13c154e5fa9710184b3a00` |
| New 221-Module Closure Receipt | `/home/ubuntu/.cache/lakeport/tasks/renderer-tailrec-accept-20261123/closure/receipt.json` | 1,761,274 | `57f75233f5d0a17e00290877b56415766be99c0ef6f49d19ecddf6c4683d6077` |
| New 221-Module Wasm Archive | `/home/ubuntu/.cache/lakeport/tasks/renderer-tailrec-accept-20261123/closure/archives/libComponentEntry2Closure.a` | 9,842,764 | `9d0f8e355373b9ba5a0d2336bd66d85b7a01c01dccff814fb171e199bc29abe7` |
| New 221-Module Linux Archive | `/home/ubuntu/.cache/lakeport/tasks/renderer-tailrec-accept-20261123/closure/archives/libComponentEntry2Closure_linux.a` | 15,129,724 | `35df6eb80f8e3a72ea7642b888d16d97e16db988f56d2dc68f0a90e0b8cb3a52` |
| Gate D Stress Results JSON | `/home/ubuntu/.cache/lakeport/tasks/renderer-tailrec-accept-20261123/stress/tailrec-stress-results.json` | 273,030 | `e8713ee4076e7d7a8b26f374d14f55112da6092f7b4136108d27071b36591903` |
| Gate D Native Stress Binary | `/home/ubuntu/.cache/lakeport/tasks/renderer-tailrec-accept-20261123/stress/tailrec_stress_native` | 2,478,568 | `60b723d51fd884d94dac76a822be3731583cbae74302fd03bf614d8350a84fee` |
| Gate D Wasm Stress Binary (`1 MiB`) | `/home/ubuntu/.cache/lakeport/tasks/renderer-tailrec-accept-20261123/stress/tailrec_stress_wasm.wasm` | 1,800,667 | `ef0d0ff1e372876c2a5a970a55d5c2b926902a3b6331baa29859995397b88bbd` |
| Gate D Wasm Stress Symbol Map | `/home/ubuntu/.cache/lakeport/tasks/renderer-tailrec-accept-20261123/stress/tailrec_stress_wasm.mjs.symbols` | 368,917 | `7b9d5adc90ce59e0b323ee3aca1e64d5a997b8b033585e516c19ab1e2d4c3940` |
| Task Overlay `toolchain.json` | `/home/ubuntu/.cache/lakeport/tasks/renderer-tailrec-accept-20261123/wasm-apps/workspace-board-task/toolchain.json` | 9,397 | `f0a9abfee9306fa3d7c12f422a33027cdca46a03d311b842d7f85b4f46739cb5` |
| New `workspace-board` Bootstrap Receipt | `/home/ubuntu/.cache/lakeport/tasks/renderer-tailrec-accept-20261123/wasm-apps/workspace-board/dist/bootstrap-receipt.json` | 6,334 | `2794fa0463b8c39f34600515aa3f9bd076681b6937055617023d08466f6cb469` |
| New `workspace-board` `app_lp2.wasm` | `/home/ubuntu/.cache/lakeport/tasks/renderer-tailrec-accept-20261123/wasm-apps/workspace-board/dist/web/wasm/app_lp2.wasm` | 3,276,229 | `bb4da94370a45d0846414b0af18e9b8d341a2e1ccf4ebdc026fcabd6ef80a21f` |
| New `workspace-board` `app_lp2.js` | `/home/ubuntu/.cache/lakeport/tasks/renderer-tailrec-accept-20261123/wasm-apps/workspace-board/dist/web/wasm/app_lp2.js` | 154,678 | `18c8a0210bf61073bb2873301edab20360a4edf1ac8225f26723f77c9654e84d` |
| New `benchmark-conformance` `app_lp2.wasm` | `/home/ubuntu/.cache/lakeport/tasks/renderer-tailrec-accept-20261123/wasm-apps/bench-conformance-stage/benchmark-conformance/dist/web/wasm/app_lp2.wasm` | 3,029,591 | `f1aa1f13709401dbf7e0e6f490e01869ef36849150e4975aff6b774f122f8a76` |
| New `KeyedReorderRoot` `app_lp2.wasm` | `/home/ubuntu/.cache/lakeport/tasks/renderer-tailrec-accept-20261123/wasm-apps/keyed-reorder/wasm/app_lp2.wasm` | 2,759,805 | `c975a5f1406ede7e9fec221273023dccf8571f09d2e8c3241fc13a11b69f2835` |
| New `KeyedReorderRoot` `app_lp2.js` | `/home/ubuntu/.cache/lakeport/tasks/renderer-tailrec-accept-20261123/wasm-apps/keyed-reorder/wasm/app_lp2.js` | 75,140 | `5e7220cd4a58d478193f309b9ceac6cc5726daff62248cd18582a721c842c4a8` |
| New `KeyedReorderRoot` Receipt | `/home/ubuntu/.cache/lakeport/tasks/renderer-tailrec-accept-20261123/wasm-apps/keyed-reorder/build-receipt.json` | 871 | `9973b168d2444444f2f59354bd99d7f688b017498f92c2882745f3fafcb5ba6f` |

---

## 3. Gate A & Gate B: Lean 4.35 Verification, C Codegen Audit, Official-Header `module-cache/2`, and 6-Kernel Proof Replay

### Gate A: Direct Lean 4.35 Compilation, Axioms, and C Codegen Audit

- **Interface & Theorem Preservation:** All 56 original `BaseIndex` theorem signatures and all 17 original `FastInitialRegression` theorem signatures preserved byte-for-byte against `HEAD`. Zero forbidden tokens (`sorry`, `admit`, `native_decide`, `unsafe`, `partial`, `implemented_by`, `extern`, `csimp`).
- **Lean 4.35 `-j1` Compilation & Runtime Regressions (peak RSS 679 MB):**
  - Compiled `BaseIndex`, `CompleteDiff`, `FastPlacementProof`, `Presentation`, `TextInvariant`, `Correctness`, `FastInitialRegression`, `FastPlacementRegression`, and `RendererTailRecStress` (`rc=0`).
  - `lean --run FastInitialRegression.lean`: **`FAST_INITIAL_REGRESSION_OK`** (including direct `allAbsentIndexed == true` parity and deep/branching `>4`-edit `Complete.emit` vs `emitReference` parity), **62 `#print axioms` subjects**, union `{propext, Classical.choice, Quot.sound}`.
  - `lean --run FastPlacementRegression.lean`: **`PASS`**, **48 `#print axioms` subjects**, union `{propext, Classical.choice, Quot.sound}`.
- **Generated `BaseIndex.c` Inspection (`/home/ubuntu/.cache/lakeport/tasks/renderer-tailrec-accept-20261123/gate-a/c/LakeportHost.Renderer.Diff.BaseIndex.c`):**
  - All 6 new loops (`allAbsentLoop`, `trimCheckedLoop`, `updatePropsLoop`, `ofLeafListRevAux`, `collectSiblingsRev`, `rebuildSiblings`) emit self-tail `goto _start;` with **0 direct self-calls**.
  - **0 references** to `forestWeight`, `trimMeasure`, `updateMeasure`, or `sizeOf` from any non-measure function (only dead uncalled private measure definitions exist in C).
  - FBIP exclusive reuse confirmed via `lean_is_exclusive`: 3 sites in `updatePropsLoop`, 2 in `trimCheckedLoop`, 1 in `allAbsentLoop`.

### Gate B: Official-Header Proof Audit & `module-cache/2` Controls

- **B1 — Maintained `tools/proof-audit/audit.py --bundle renderer_indexed_base_diff` (fresh writable cache, compiled `inspect_module` across all 829 modules):**
  - Replayed **264 non-helper theorem subjects** across all 7 bundle modules (`BaseIndex`: 96, `FastPlacement`: 18, `FastPlacementProof`: 26, `Placement`: 38, `CompleteDiff`: 59, `Correctness`: 7, `FastInitialRegression`: 20); **0 missing from FP48**, **0 missing from FI62**, 24 transitive source files.
  - All 6 external kernels PASS on retained NDJSON export (`6673b431...`, 72.72 MB, `ndjson_policy_ok: true`, standard axioms only):
    - `leanchecker`: PASS (22.6s)
    - `leanchecker-paranoid`: PASS (29.0s)
    - `lean4lean`: PASS (32.3s)
    - `nanoda_bin`: PASS (18.0s)
    - `con-leche`: PASS (30.2s)
    - `con-ron`: PASS (15.2s)
  - Peak RSS: compile 682.7 MB, export 893.6 MB, checker 244.8 MB.
  - `verify_receipt.py --require-transitive-sources`: **PASS** (`verified: true`, `export_reverified: true`, 6/6 kernels, `rc=0`).
  - `verify_receipt.py --require-transitive-sources --require-sandbox`: **HONEST FAIL-CLOSED** (`rc=1`, `FAIL_CLOSED_SANDBOX_REQUIRED`, `unavailable_host_apparmor_userns`).
- **B2 — Official-Header & Real Lean 4.35 `module-cache/2` Live Controls (`gate-b2-results.json`):**
  - **39/39** official-header challenge cases (from `lean_header_import_scanner_test.lean`) + **3/3** ambiguous-segment refusals (`«A.B»`, `«A/B»`, `«A\B»`) PASS via compiled `inspect_module --headers`.
  - Real Lean 4.35 split-module (`LakeportWeb.Wire.UInt32`: `.olean`, `.olean.private`, `.olean.server`, `.ir`, `.ir.sig`) cold -> warm -> read-only v2 borrow -> legacy cache borrow MISS -> `.olean.private` tamper rebuild: PASS.
  - Real Lean 4.35 3-module chain (`ChainBase -> ChainMid -> ChainParent`) transitive source tamper invalidates `ChainParent`, and compiled-import mismatch via `inspect_module` + `admit_inspected_modules` fails closed: PASS.
  - Python unit tests: **`tools/proof-audit` 38/38 PASS**, **`tools/benchmarks` 12/12 PASS**.

---

## 4. Gate C: Coherent Current 221-Module Entry2+Style Runtime Closure

- Built `/home/ubuntu/.cache/lakeport/tasks/renderer-tailrec-accept-20261123/closure` in 274.06s (`-j1`, `EMCC_CORES=1`, nonblocking canonical locks `pure-compile.lock -> lean-build.lock`, 3072 MiB RSS watchdog).
- **137 reused** (verified byte-for-byte read-only against baseline receipt `7c1c9858...`) / **84 rebuilt** fresh.
- Complete artifact retention: `c/` = 221, `w32/` = 221, `obj/` = 221, `native/obj/plain/` = 221, `lib/` oleans + split companions, `archives/libComponentEntry2Closure.a` (`9d0f8e35...`), `archives/libComponentEntry2Closure_linux.a` (`35df6eb8...`), `receipt.json` (`57f75233...`).
- Peak RSS: lean 917.1 MB, lower 549.8 MB, emcc 110.8 MB, cc 69.1 MB, archive 56.5 MB.
- `python3 tools/verify-runtime-closure.py .../closure/receipt.json` → **`verified 221 current modules`**.

---

## 5. Gate D: Native & 1 MiB Wasm Stress Suite (`RendererTailRecStress.lean`)

### 5.1 Linked Wasm Stack & `-O3` Loop Codegen Proof

- **Linked 1 MiB C Stack Verified (`verify_linked_wasm_stack`):** `__stack_pointer` global 0 init = `1259120`; live Emscripten stack getters `_emscripten_stack_get_base() = 1259120`, `_emscripten_stack_get_end() = 210544`, delta = **`1048576` bytes (exact 1 MiB)**.
- **Linked Wasm Disassembly Loop Proof (`verify_linked_repair_codegen` via `wasm-dis`):**
  - `updateProps`: `1077:l_Lakeport_Host_Renderer_updatePropsIndexed` (inlined by `-O3`, `has_loop=True`, `self_call=False`, 2390 WAT lines)
  - `trimChecked`: `1079:l_Lakeport_Host_Renderer_trimCheckedIndexed` (inlined by `-O3`, `has_loop=True`, `self_call=False`, 2564 WAT lines)
  - `allAbsent`: `1632:l___private_..._allAbsentLoop` (`has_loop=True`, `self_call=False`, 1086 WAT lines)
  - `ofLeafList`: `823:l_Lakeport_Host_Renderer_ofLeafList` (inlined by `-O3`, `has_loop=True`, `self_call=False`, 198 WAT lines)
  - `concatSiblings`: `669:l_Lakeport_Host_Renderer_concatSiblings` (inlined by `-O3`, `has_loop=True`, `self_call=False`, 641 WAT lines)

### 5.2 Empirical Stack Stress Results (Native vs Wasm `-sSTACK_SIZE=1048576`)

- **Native (all 15 workloads):** **15/15 PASS** (including `flat:1000..10000`, `flat-baseindex:10000..50000`, `deep:50..5000`, `branch:5..100`, `adversarial`, `compare:10`; max RSS 78.5 MB).
- **Wasm (`-sSTACK_SIZE=1048576`):**
  - `wasm:adversarial`: **PASS** (0.345s, 79.3 MB)
  - `wasm:compare:10`: **PASS** (19.424s, 83.3 MB; exact `ops_eq=true` + checksum verified across all 22 workloads)
  - `wasm:flat:1000`, `wasm:flat:5000` (all 7 workloads): **PASS** (and supplemental probe `wasm:flat:7500` **PASS** all 7 workloads: `MODE1_FLAT_OK|n=7500`)
  - **`wasm:flat:10000` — Reproduced `BaseIndex` Crash FIXED; Residual Unowned `Operations.lean` Boundary Isolated:**
    - `noop`: **PASS** (39.0 ms)
    - `text-edit-1`: **PASS** (32.5 ms)
    - `text-edit-10pct` (1,000 `setProps` ops — **exact prior crash site**): **PASS** (25.2 ms)
    - `text-edit-100pct` (10,000 `setProps` ops): **PASS** (25.7 ms)
    - `head-to-tail` (placement move traversing 9,999 siblings via `placeFast` -> `step`): **OVERFLOWS 1 MiB Wasm stack in UNOWNED `wasm-function[1087] = l_Lakeport_Host_Renderer_HostForest_insertSibling` (`packages/lakeport-host/LakeportHost/Renderer/Operations.lean:693`)**. Preserved honestly as `ok=False` on `wasm:flat:10000` without weakening completion markers or modifying unowned `Operations.lean`.
  - **`wasm:flat-baseindex:10000`, `25000`, `50000`:** **ALL PASS** under 1 MiB Wasm stack (`n=50000`: `bi-noop` 120.8 ms, `bi-text-edit-10pct` 167.5 ms, `bi-text-edit-100pct` (50,000 `setProps`) 172.3 ms, `bi-root-rem-cre-upd-10pct` (14,500 ops) 180.3 ms; direct `BaseIndex` micro-stress: `upd=15.3 ms, trim=9.2 ms, abs=3.4 ms, leaf=0.225 ms, cat=5.5 ms`; wall 0.996s, 99.2 MB RSS). Also confirms empirically that Lean's `lean_dec` / RC teardown on 50,000 flat nodes and 5,000 deep nodes stays within the 1 MiB Wasm stack.
  - **`wasm:deep:50, 500, 2000, 5000` (`noop`, `edit-1`, `edit-gt4`, `drop-tail-deep`):** **ALL PASS** (`depth=5000`: 0.346s, 85.8 MB RSS).
  - **`wasm:branch:5, 25, 100` (`noop`, `edit-gt4`, `mixed-rem-cre-upd`):** **ALL PASS** (`groups=100` = 10,000 leaves: 0.337s, 83.3 MB RSS).

### 5.3 Diagnostic Comparable Timings (`compare:10`, Shared-Host Diagnostic Only)

| Workload | `ops` | Native Old (µs) | Native New (µs) | Native Ratio | Wasm Old (µs) | Wasm New (µs) | Wasm Ratio |
|---|---:|---:|---:|---:|---:|---:|---:|
| `n=100:noop` | 0 | 2,244 | 257 | 8.7x | 2,002 | 125 | 16.0x |
| `n=100:text-edit-100pct` | 100 | 2,713 | 386 | 7.0x | 2,140 | 202 | 10.6x |
| `n=500:noop` | 0 | 31,763 | 772 | 41.1x | 25,606 | 279 | 91.8x |
| `n=500:text-edit-100pct` | 500 | 53,600 | 1,735 | 30.9x | 62,725 | 672 | 93.3x |
| `n=500:reverse` | 499 | 59,395 | 22,441 | 2.6x | 59,815 | 17,761 | 3.4x |
| `n=500:random-42` | 459 | 60,541 | 22,592 | 2.7x | 56,526 | 18,042 | 3.1x |
| `n=1000:noop` | 0 | 127,328 | 1,658 | 76.8x | 142,768 | 867 | 164.7x |
| `n=1000:text-edit-10pct` | 100 | 146,399 | 3,261 | 44.9x | 185,260 | 2,112 | 87.7x |
| `n=1000:text-edit-100pct` | 1000 | 181,487 | 2,579 | 70.4x | 284,375 | 2,179 | 130.5x |
| `n=1000:head-to-tail` | 1 | 138,521 | 4,670 | 29.7x | 180,337 | 2,671 | 67.5x |
| `n=1000:del+prepend-10pct` | 300 | 163,017 | 10,907 | 14.9x | 189,893 | 9,571 | 19.8x |

Full 22-workload raw 10-sample arrays are preserved in `/home/ubuntu/.cache/lakeport/tasks/renderer-tailrec-accept-20261123/stress/tailrec-stress-results.json` (`e8713ee4...`).

---

## 6. Gate E: Real Wasm Consumers, Post-GC Callgraph, Node Suites, and Real Browsers

### 6.1 Three Real Wasm Consumers Built with `LAKEPORT_NO_INIT_TREESHAKE=1`

1. **`workspace-board`** (`app_lp2.wasm` 3,276,229 B, `bb4da943...`): Passed `bootstrap_workspace_board_dist.mjs --check-only --require-receipt --require-repo-parity` (`driftedRuntimeFiles: []`, `runtimeCDrift: []`, `webRuntimeJsDrift: []`). Post-GC `wasm-dis` callgraph confirms live binding:
   `[1711] emitPresented___redArg` → `[1709] Complete_emit` → `[1708] Complete_emitFastCore` → `[1651] trimCheckedIndexed` → `[1650] trimCheckedLoop` (`loop=True, self_call=False`) → `[1649] allAbsentLoop` (`loop=True, self_call=False`), `[1660] updatePropsIndexed` → `[1659] updatePropsLoop` (`loop=True, self_call=False`), `[1654] ofLeafList` (`loop=True, self_call=False`), and `[1657] concatSiblings` → `collectSiblingsRev` + `rebuildSiblings`; `emitReference` dead-code eliminated.
2. **`benchmark-conformance`** (`app_lp2.wasm` 3,029,591 B, `f1aa1f13...`): Post-GC symbols confirm live `allAbsentLoop`, `trimCheckedLoop`, `updatePropsLoop`, `ofLeafList`, `concatSiblings`, `Complete_emitFastCore`, `Complete_emit`; `emitReference` eliminated.
3. **`KeyedReorderRoot`** (`app_lp2.wasm` 2,759,805 B, `c975a5f1...`, direct unpruned `-O3` link): Built cleanly against new 221-module `libComponentEntry2Closure.a` (`9d0f8e35...`).

### 6.2 Serialized Node / SSG / Codec & Browser Suites (0 Skips)

- **10 Node Web suites via `run_web_fixture_units.sh`** (`LAKEPORT_REQUIRE_REAL_WASM=1`, `LAKEPORT_REQUIRE_DIST_REPO_PARITY=1`, pointing at new `workspace-board` dist): **146/146 PASS (0 fail, 0 skipped)** in 5.9s.
- **`test_web_router_motion.mjs`**: **9/9 PASS**.
- **`canonical_codec_actual.test.mjs`** (new `workspace-board` `app_lp2.{js,wasm}`): **PASS**.
- **`production_codec_actual.test.mjs`**: **PASS** *(caveat: synthetic C root-runtime bindings only)*.
- **Chrome 159 `wasm_startup_browser.test.mjs`** (new `workspace-board`): **8/8 PASS** (5.9s).
- **Chrome 159 `keyed_reorder_browser.test.mjs`** (new `KeyedReorderRoot`): **7/7 PASS** (5.5s).
- **Chrome 159 `hmr_sse_ime_browser.test.mjs`** (new `benchmark-conformance`): **2/2 PASS** (2.0s).
- **Firefox 159 BiDi `firefox_cross_browser.test.mjs`** (new `workspace-board` + new `KeyedReorderRoot`): **4/4 PASS** (4.4s) *(caveat: synthetic DOM `CompositionEvent` in Firefox BiDi)*.

---

## 7. Resource Guard Telemetry & Remaining Open Gates

- **Resource Guards:** Every heavy launch verified host `MemAvailable >= 16 GiB` (final 47.94 GiB), all finite cgroup ancestor headroom `>= 16 GiB` (final 29.72 GiB), disk free `>= 10 GiB` (final 11.34 GiB), and unchanged ancestor `oom_kill == 11` (scope `0`). Max observed child RSS across all gates: **917.1 MB** (`< 3072 MiB` limit). Zero `/dev/shm` usage; transient browser `TMPDIR` cleaned up.
- **Open Downstream Gates (Explicitly Unclaimed):**
  1. Tail-recursive repair of unowned `packages/lakeport-host/LakeportHost/Renderer/Operations.lean` (`HostForest.insertSibling` / `insertBelow` / `prune`) to lift flat placement-move workloads (`head-to-tail` / `del+prepend-10pct`) past `n=7500` under a 1 MiB Wasm stack.
  2. Fresh CLI rebuild & v2 receipt against the current 221-module SDK and initializer tree-shaking semantic repair (removing reliance on `LAKEPORT_NO_INIT_TREESHAKE=1`).
  3. Sandboxed `bwrap` proof-audit verification (`verify_receipt.py --require-sandbox`) on a host permitting unprivileged user namespaces.
  4. Final `n=100` statistical benchmark admission, physical OS IME, Safari/WebKit, assistive technology / screen readers, and cross-host (Windows/macOS/iOS/Android/Linux-GTK) re-acceptance.
