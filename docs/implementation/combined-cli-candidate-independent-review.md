# Combined CLI Candidate (`9ce1362e`) — Independent Source & Lightweight Review

- **Disposition**: **DO NOT PROMOTE** combined candidate `9ce1362ee2b50735ab03dff64e8be73f3eba4c7a` or combined binary `1272e0a910b1f67751c0769b4a4fc4cc516bf462a6590712555372f320ffabf9`.
- **Review role & boundary**: Independent **SOURCE + LIGHTWEIGHT REVIEW ONLY** (never permission to promote).
  - Read-only candidate worktree: `/home/ubuntu/.t3/worktrees/lakeport/t3-61ff4507` (untouched; zero edits).
  - Owned review worktree: `/home/ubuntu/.t3/worktrees/lakeport/t3-9e508d2b` (branch `t3/review-cli-candidate`, parent base `ebfe7adc`).
  - Owned disk-backed control directory: `/home/ubuntu/.cache/lakeport/tasks/combined-cli-independent-review-20261123` (zero `/dev/shm` usage; scratch `.nm` files removed after retaining raw JSON controls).
  - **Strict exclusions honored**: ZERO Lean/C/C++/`emcc`/CLI compilations or runs, ZERO real Wasm/Node boot, ZERO browser/device/remote commands, ZERO full-archive `nm` scans, ZERO compile locks, ZERO historical receipt rewrites, ZERO uncompiled Lean/C source edits committed.

---

## 1. Executive Summary

The candidate chain `a1d01f0a..9ce1362e` (`4` commits, `17` files, `+6,324 / -508` lines) genuinely fixes the bulk of the prior managed-Setup transaction/recovery challenges, upgrades `lakeport-symgraph/3` and `lakeport-init-stub/2` cache admission (`validateSymGraphV3Lines_sound`, per-archive-index same-tag coverage, full symgraph receipt validation, Make depfile escaping/empty-header rejection, 34/34 proof axiom coverage, `build-objects-receipt.json`, private `LAKEPORT_RUNTIME_CACHE_DIR`), and produces a cleanly bound observed binary (`1272e0a9...`) with valid narrow-scope Gate F counter-app evidence.

However, independent source audit and zero-compiler controlled reproductions confirm **3 P0 promotion blockers**, **3 P1 correctness/admission/merge defects**, and **2 P2 coverage/scope limits**:

1. **[P0] No production automatic refusal for soundness boundaries**: `initializer_cache_fixtures.py:1228-1263` hardcodes `optimization_admitted = False` from test-category metadata and re-links the unpruned reference; `WasmCache.computeTreeshakePlanStrict` (`WasmCache.lean:3051-3054`) and Apple AWK (`NativeOpt.lean:439-704`) perform zero automatic refusal and silently emit `lp_ts_noop` stubs on Scenarios `02` and `07`.
2. **[P0] False "source/archive-order preservation" claim**: `combined-cli-setup-initializer-cache-acceptance.md:27` claims no alphabetical re-sorting, directly contradicting `WasmCache.topoSortInitTargets` (`WasmCache.lean:2754-2806, 2819-2821`) and Apple AWK `topo_sort_targets` (`NativeOpt.lean:453-500`), both of which sort targets lexicographically and reverse independent siblings (confirmed in zero-compiler extracted-AWK + pure-model counterexamples CX-C and CX-D).
3. **[P0] Unsanitized/unbound native compiler env boundary & unimplemented `-fdebug-prefix-map`/`-ffile-prefix-map` claim**: `NativeOpt.buildNativeInitTreeshakeDetailed` (`NativeOpt.lean:211-228, 251-257, 315-319`) neither clears in `envVars` nor hashes in `collectNativeEnvBoundary` any of `LD_PRELOAD`, `LD_AUDIT`, `GCC_EXEC_PREFIX`, or `PATH` (nor `LD_LIBRARY_PATH`, `CLANG_CONFIG_FILE`, `CFLAGS`, `CPLUS_INCLUDE_PATH`, `OBJC_INCLUDE_PATH`, `LIBRARY_PATH`, `SOURCE_DATE_EPOCH`). Additionally, contrary to `combined-cli-setup-initializer-cache-acceptance.md:32`, **zero** `-fdebug-prefix-map` / `-ffile-prefix-map` flags exist anywhere in `packages/lakeport-cli/src/`.
4. **[P1] `Setup.lean` closure archive coverage checks subset inclusion only, not exact 1:1 bijection**: Unlike parent's tightened `scripts/release/package-cli.sh` (`5cee6f14`), `Setup.lean:1540-1541, 1615-1620, 1690-1694` does not reject extra undeclared Wasm `.o` members, duplicate archive member names, or duplicate `historical-receipt.json` module rows.
5. **[P1] Cross-planner same-tag symbol ownership divergence & narrow `meta_initialize` edge rule**: Apple AWK uses first-wins for `Init` and last-wins for `Std`/`fw`/`app` (`NativeOpt.lean:542-545`, confirmed in CX-E), while Lean uses string-sorted last-wins for all tags (`WasmCache.lean:2823-2831`).
6. **[P1] Merge regression hazard against parent `24ccfd1f`**: Candidate branched from `a1d01f0a` and carries a strictly weaker `+`-line prefix-based lexical checker in `initializer_cache_fixtures.py` / `test_initializer_cache_harness.py` that must not overwrite parent's 24-group full-file reconstructed-source checker (`24ccfd1f`).

Managed `Setup.lean` + `runtime-bundle-contract.json` + `build.sh` compile locks are cleanly separable in source from `WasmCache.lean`/`NativeOpt.lean`, but **cannot** be promoted via combined binary `1272e0a9...` — separate admission requires a dedicated Setup-only branch, fresh compiled binary + receipt, and re-run of Gates B/C/D (Section 5).

---

## 2. Exact Candidate, Source & Retained Artifact Hashes

### Candidate Commit Chain (`a1d01f0a..9ce1362e`)

- **Merge-base with parent `ebfe7adc`**: `a1d01f0ad1bc4100cc1d7db51ffbd7f2b11f5387`
- **Commits**:
  1. `8f78d9beb1d3f487ca7e5ee1d6fc070f918c1909` — apply prepared setup + recovery retry + initializer-cache patches, enforce non-blocking compile locks in `build.sh`, Lean 4.35 compile/proof updates.
  2. `89507b269ea06214bb79e564e9bc42124379dea1` — reconcile prior initializer-cache independent review Findings 1–8.
  3. `8616f718d9e467019e723ea0d3c033c4cfb6ee14` — add `lp2_wire_native.h` to `runtime-bundle-contract.json` and update setup/initializer test harnesses (observed binary commit).
  4. `9ce1362ee2b50735ab03dff64e8be73f3eba4c7a` — add `test_initializer_cli_differential.py` (Gate F) and `combined-cli-setup-initializer-cache-acceptance.md`.

### Candidate 17 Changed Files (SHA-256 Verified Read-Only in `t3-61ff4507`)

| File | Bytes | SHA-256 |
| --- | ---: | --- |
| `docs/implementation/combined-cli-setup-initializer-cache-acceptance.md` | 20,157 | `9ca3e7c38cd727ad23a72550b4fab3d8c0911c3c5651c7e6dd24508f72c93479` |
| `packages/lakeport-cli/build.sh` | 14,545 | `7ad7d0a0728c8e1a21fa2feb081f50b58d938b420a4fe365a410ea479fcb1f95` |
| `packages/lakeport-cli/src/LakeportCli/NativeOpt.lean` | 35,486 | `dfe78e08a7659bb84aa07273b92ec50b10ac565a7ac4187fc6c61fd494ccd34b` |
| `packages/lakeport-cli/src/LakeportCli/Setup.lean` | 139,355 | `5558373cfbd3afe7f60fa8bef3c68167dd1742aee2b67fed8ac0cde484102285` |
| `packages/lakeport-cli/src/LakeportCli/WasmCache.lean` | 157,025 | `24d5b301bfdced60dcfb0d39dded37a34b23ab101fdbb369eeaf2d1554737753` |
| `packages/lakeport-cli/src/LakeportCli/runtime-bundle-contract.json` | 5,305 | `61901f01b02ec52c52e867d26188133b684c001153471a10dc2b0139a1a49e5b` |
| `packages/lakeport-cli/tests/initializer_cache_admission_proofs.lean` | 19,395 | `f3b197747eac2d9999b5eabdddd638707bdcc2bfa31315ebf48affb15ce2ca2f` |
| `packages/lakeport-cli/tests/initializer_cache_fixtures.py` | 57,949 | `39724744e5afe3a40c3fe03d6748271648aeb6a1fb5791cdaa1137201f23788d` |
| `packages/lakeport-cli/tests/initializer_cache_postbuild.py` | 14,488 | `6f853914fc1b658ece3c1e1a87d5e5e4f01bff19274e42adde32db9062e69184` |
| `packages/lakeport-cli/tests/initializer_cache_runtime_test.lean` | 28,140 | `90ebc8f525225037d5d5f587ea9eedbc4183484a6ca76c9278f48fe1910c9f54` |
| `packages/lakeport-cli/tests/setup_admission_proofs.lean` | 24,790 | `934553b0c70d04df2ff65107a0272a8b00f3697892427fb36ccc4865e18e0b08` |
| `packages/lakeport-cli/tests/setup_managed_runtime_test.py` | 51,047 | `14c05e50287210ec7539bd360a7ebc65b42923220779733f61aaf2237cc20827` |
| `packages/lakeport-cli/tests/setup_recovery_faults.py` | 14,364 | `0791e1e6e4da165c941d33576b3524cbf5e36a68242171977b1e41d450b20a8a` |
| `packages/lakeport-cli/tests/test_embedded_contract_build.py` | 5,249 | `f7edc24f6abccd7141e73cc82421cff390d740353f1e79eb287f4eafaa039a87` |
| `packages/lakeport-cli/tests/test_initializer_cache_harness.py` | 6,076 | `a10c15c6672da7ae1836f1c65cfea9937c80102e87a7850246a88599a080d66d` |
| `packages/lakeport-cli/tests/test_initializer_cli_differential.py` | 28,988 | `79a8a086eebd09207c147de93e76f6a5c9f07a3e6bc49f86ae73ee5f29e90399` |
| `packages/lakeport-cli/tests/test_initializer_postbuild.py` | 8,374 | `a43b9f3366622ee65fd1d4a66f55c542e6378a53dd05337bc729ffb87be3c38f` |

### Retained Evidence & Binding Verification (Read-Only, Zero Rewrites)

| Retained Artifact | Bytes | SHA-256 | Binding Check |
| --- | ---: | --- | --- |
| `t3-61ff4507/packages/lakeport-cli/bin/lakeport` | 90,167,096 | `1272e0a910b1f67751c0769b4a4fc4cc516bf462a6590712555372f320ffabf9` | `check_initializer_cli_receipt.mjs`: `ok: true`, `exact-input-closure-reuse`, `exact-match` |
| `combined-cli-wave-20261123/cli-build-receipt-v2.json` | 9,015 | `fc049f3a3e79f81bd3b1ea91f96f923055e7c7d3de2cd4df71e3a1296eaf7477` | `inputClosureSha256: 46aa7493...`, `runtimeAssetsDrift: false` |
| `final-build/build-objects-receipt.json` | 22,507 | `8f9d427d273cdf31743f07ae0950238b116c98802630a92a83c4f4df5361b156` | `58/58` modules + `cli_ffi` match `final-build` & candidate source (`0` errors); NOT hashed inside `cli-build-receipt-v2.json` |
| `postbuild-wave-final/postbuild-receipt.json` | 52,550 | `79200df624b841602c79e2f6d8a683ae86f5a37f70939d924545aa31abe85b75` | `ok: true`, `34/34` standard axioms (`Classical.choice`, `Quot.sound`, `propext`), private `runtime-cache` |
| `postbuild-wave-final/differential/differential-wave-receipt.json` | 7,167 | `2d356deeb6936b498b4012f881268957c567fc7e11e00c4965daae24c0723bea` | Synthetic C / extracted AWK only; confirms `02` & `07` pruned divergence with equal exit `0` |
| `gate-f-receipt.json` | 5,538 | `2104eba07240346f564e6b81286404dbea94b225e1440c770b6b5c337f290163` | Matches `1272e0a9...` & intact 221 overlay `7addafcf...`; narrow single-counter scope |
| `setup-managed-runtime-summary.json` | 822 | `7758f6b48962493932500224709f14856a8cdc804f9f1d12646bf589f0a174af` | Matches `1272e0a9...` & contract `61901f01...`; Test 6 ran under default pruning |
| `recovery-faults-final/summary.json` | 135,528 | `6dd8098b45cec64fac07b6c4c7f4a6b2dc4e1135e692c2cae5efb657338edd41` | `14/14` cases `ok: true`, `cli_executed: true`, bound to `1272e0a9...` / `fc049f3a...` |
| `setup-admission-proofs-final.log` | 3,814 | `d7d176428dcc2c2887bef30c9017927dfdaa0fe549a1ded2fd711c161d8ff11d` | `31/31` standard axioms only, zero `sorryAx` |
| `gate-g-sched-part1-receipt.json` / `part2` | 5,283 / 2,317 | `1e41ed28...` / `db770079...` | Both `result: pass`, bound to `1272e0a9...` |
| `current-treeshake.awk` | 11,702 | `369cbcaee2b6844acdd40ef627aef7c9114342384eeb1a3db00c43e32cd0173e` | Verified byte-identical to `NativeOpt.lean:440-703` |

---

## 3. Prioritized Findings

### Finding 1 [P0 — CONFIRMED Promotion Blocker]: No Executed Production Refusal for Soundness Boundaries; Harness Hardcodes `optimization_admitted=False` and Re-links Reference

- **Locations**:
  - Candidate `packages/lakeport-cli/tests/initializer_cache_fixtures.py:1228-1263`
  - Candidate `packages/lakeport-cli/src/LakeportCli/WasmCache.lean:2723-2738, 2819-2821, 2855-2865, 3013-3026, 3051-3054`
  - Candidate `packages/lakeport-cli/src/LakeportCli/NativeOpt.lean:572-582, 684-694`
  - Retained `differential-wave-receipt.json` (`2d356deeb6936b498b4012f881268957c567fc7e11e00c4965daae24c0723bea`)
- **Confirmation of Parent Objection #1**:
  1. `WasmCache.computeTreeshakePlanStrict` (`WasmCache.lean:3051-3054`) calls only `validateGraphForTreeshake` (undeclared-object and C-identifier checks, `:2723-2738`) and unconditionally invokes `computeTreeshakePlan`.
  2. Both Lean's BFS (`WasmCache.lean:2860-2865`) and Apple AWK's BFS (`NativeOpt.lean:572-582`) unconditionally ignore every `isModInitSym` reference (`if isModInitSym u then continue`) and emit `lp_ts_noop` stubs (`WasmCache.lean:3014, 3026`; `NativeOpt.lean:685, 693`) for all dead initializers. Neither planner refuses inputs with initializer-only side effects or opaque FFI hooks.
  3. Retained synthetic-C / extracted-AWK results (`differential-wave-receipt.json`) directly confirm silent semantic divergence with identical exit code `0`:
     - `02_initializer_only_dep_boundary`: unpruned stdout `"TRACE:boundary:side_effect_only_init\n"` vs pruned stdout `""` (both exit `0`).
     - `07_opaque_ffi_ctor_boundary`: unpruned stdout `"TRACE:ffi:hook_ran\nHOOK:1\n"` vs pruned stdout `"HOOK:0\n"` (both exit `0`).
  4. In `initializer_cache_fixtures.py:1228-1239`, the `if sc["category"] == "documented_soundness_boundary":` branch hardcodes `entry["optimization_admitted"] = False`, re-links the identical unpruned reference command (`[args.cc, str(app_o), str(trace_o), str(lib_a), "-o", str(no_prune_bin)]`), compares `unpruned_run` to itself, and lines `1256-1263` actually **require** `pruned_diverged is True and trace_matches is False` to return `boundaries_refused_with_no_prune_reference: true` and overall `ok: true`.
  5. Zero-compiler reproduction on candidate's extracted `current-treeshake.awk` (CX-A, CX-B in `review-controls.json`): both cases exit `0` and emit `lp_ts_noop` for `initialize_Std`/`initialize_Std_SideEffect` and `initialize_Closure`/`initialize_Closure_FfiHook` with zero refusal.
- **Scope qualification**: `LAKEPORT_NO_INIT_TREESHAKE=1` is a manual operator opt-out, not automatic production refusal. These results come from actual synthetic-C/extracted-AWK runs and source inspection; they do **not** claim that the sampled Gate F counter app fails.
- **Required resolution**: Either preserve supported observable initializer effects/order/failure semantics or implement and execute an actual production admission/refusal decision that detects unsupported rewrites and routes to the unpruned reference path (never a test-category label).

---

### Finding 2 [P0 — CONFIRMED Promotion Blocker]: False "Source/Archive-Order Preservation" Claim; Both Planners Reorder Independent Siblings Lexicographically

- **Locations**:
  - Candidate `docs/implementation/combined-cli-setup-initializer-cache-acceptance.md:27` (false claim)
  - Candidate `packages/lakeport-cli/src/LakeportCli/WasmCache.lean:2754-2806, 2819-2821, 2914, 2940, 3011`
  - Candidate `packages/lakeport-cli/src/LakeportCli/NativeOpt.lean:453-500, 682`
  - Candidate `packages/lakeport-cli/tests/initializer_cache_fixtures.py:835-940` (Scenarios `08` and `09`)
- **Confirmation of Parent Objection #2**:
  1. The acceptance report (`combined-cli-setup-initializer-cache-acceptance.md:27`) claims *"source/archive-order preservation for forwarded live init calls (no alphabetical re-sorting)"*.
  2. The candidate's own `WasmCache.lean` directly contradicts this claim:
     - `WasmCache.lean:2756`: *"Independent siblings break ties deterministically via `strCodepointLt`."*
     - `WasmCache.lean:2759`: `let nodes := dedupSortedStrs rawTargets` (codepoint sort before Kahn's loop at `:2790`).
     - `WasmCache.lean:2819-2821`: explicitly admits *"Object symbol graphs alone do NOT establish ... source call order between independent siblings inside pruned aggregators"*.
     - `WasmCache.lean:2914, 2940`: collects `oUndefs` and `initEdges` through `dedupSortedStrs`.
     - Apple AWK `topo_sort_targets` (`NativeOpt.lean:455, 480-482`) identically calls `sort_arr(tlist, tc)` and picks the lexicographically smallest `indeg == 0` node.
  3. Scenarios `08_reverse_dep_order` (`:835-890`) and `09_reverse_error_propagation` (`:893-940`) insert explicit calls from `initialize_Std_A_*` to `initialize_Std_Z_*` inside `lib_a_*.c`, testing topological dependency edges rather than independent siblings.
  4. **Zero-compiler counterexamples (extracted `current-treeshake.awk` via `mawk` + pure Python model of `WasmCache.topoSortInitTargets`; explicitly NOT actual Lean binary execution)**:
     - **CX-C (Independent siblings)**: Archive and aggregator source order `[initialize_Std_Z_First, initialize_Std_A_Second]` with no edge between them -> both extracted AWK (`exit 0`) and pure `topoSortInitTargets` model emit `[initialize_Std_A_Second, initialize_Std_Z_First]` (reversed!).
     - **CX-D (Independent sibling error short-circuit)**: Archive and source order `[initialize_Std_Z_Fail, initialize_Std_A_SideEffect]` -> both emit `initialize_Std_A_SideEffect` **before** `initialize_Std_Z_Fail`, causing observable side-effect execution (or a different error code) prior to short-circuiting.
- **Required resolution**: Remove the false source/archive-order claim; either recover actual call order (e.g., from Lean module import graph / generated C / IR rather than unordered `nm` symbol sets) or refuse pruning of aggregators with >=2 unordered independent live siblings whose observable order is unverified.

---

### Finding 3 [P0 — CONFIRMED Promotion Blocker]: Unsanitized/Unbound Native Compiler Env Boundary (`LD_PRELOAD`, `LD_AUDIT`, `GCC_EXEC_PREFIX`, `PATH`) + Unimplemented `-fdebug-prefix-map` / `-ffile-prefix-map` Claim

- **Locations**:
  - Candidate `packages/lakeport-cli/src/LakeportCli/NativeOpt.lean:211-228, 251-257, 273-274, 315-319`
  - Candidate `packages/lakeport-cli/src/LakeportCli/WasmCache.lean:2240-2289, 3261-3267, 3345-3363, 3432-3438`
  - Candidate `packages/lakeport-cli/src/LakeportCli/Toolchain.lean:569-592` (contrast `Toolchain.buildEnv`)
  - Candidate `docs/implementation/combined-cli-setup-initializer-cache-acceptance.md:26, 32`
- **Confirmation of Parent Objection #3 + New Finding**:
  1. **Actual passed env in `NativeOpt.lean:251-257`**:
     ```lean
     let envVars : Array (String × Option String) := #[
       ("TMPDIR", some tmpDir.toString),
       ("TEMP", some tmpDir.toString),
       ("TMP", some tmpDir.toString),
       ("CCACHE_DISABLE", some "1"),
       ("LC_ALL", some "C")
     ]
     ```
     In Lean 4, `IO.Process.SpawnArgs.env` overlays the parent environment (`none` unsets; omitted keys are **inherited unchanged** — compare `Toolchain.buildEnv` at `Toolchain.lean:588-590`, which explicitly passes `("LD_PRELOAD", none)`, `("LD_AUDIT", none)`, `("LEAN_SYSROOT", none)`).
  2. **`collectNativeEnvBoundary` (`NativeOpt.lean:211-228`)** hashes only 7 keys (`ANDROID_NDK_HOME`, `CCACHE_DIR`, `COMPILER_PATH`, `CPATH`, `C_INCLUDE_PATH`, `MACOSX_DEPLOYMENT_TARGET`, `SDKROOT`) plus constants `CCACHE_DISABLE=1`, `LC_ALL=C`.
  3. **Confirmed uncovered variables**: `LD_PRELOAD`, `LD_AUDIT`, `GCC_EXEC_PREFIX`, and `PATH` (as well as `LD_LIBRARY_PATH`, `CLANG_CONFIG_FILE`, `CFLAGS`, `CPLUS_INCLUDE_PATH`, `OBJC_INCLUDE_PATH`, `LIBRARY_PATH`, `SOURCE_DATE_EPOCH`) are **neither unset in `envVars` nor included in `collectNativeEnvBoundary`** across `nm`, `cc -dumpmachine`, `cc -print-prog-name=cc1`, `cc -###`, and `cc -c`. (In Wasm's `buildWasmInitTreeshake`, `Toolchain.buildEnv` clears `LD_PRELOAD`/`LD_AUDIT`, but `EMCC_CFLAGS`, `CPATH`, `C_INCLUDE_PATH`, and `COMPILER_PATH` are similarly neither cleared nor bound in `WasmCache.lean:3432-3438`.)
  4. **`resolveNativeCompilerToolFiles` gaps (`WasmCache.lean:2240-2289`)**:
     - Runs `ccReal -### -x c -c /dev/null -o /dev/null` without `cflags`, missing `-B <dir>` or `--gcc-toolchain=...` backend overrides.
     - `extractQuotedBackendPaths` (`:2248`) matches only `clang`/`cc1`/`gcc` substrings, omitting `as` (the assembler invoked by GCC via `PATH`/`COMPILER_PATH`).
  5. **False implementation claim (`combined-cli-setup-initializer-cache-acceptance.md:32`)**: The report claims both `WasmCache.lean` and `NativeOpt.lean` compile with `-fdebug-prefix-map` / `-ffile-prefix-map`. `grep -rn 'prefix-map' packages/lakeport-cli/src/` returns **zero hits**. Both `NativeOpt.lean:317` and `WasmCache.lean:3352` pass absolute `stageC.toString` (containing `.stage-{pid}-{now}-{key12}/init_treeshake.c`) without prefix-map flags or `cwd := some stageDir`. Under `-g` (debug info), PID/timestamp stage directories still leak into `.o` digests. Furthermore, `WasmCache.buildWasmInitTreeshakeWith` (`:3357-3399`) still hands back the shared cache path `verified.objPath` directly rather than a private copy from `stageO`, while `validateAndPublishStubObject` (`:3264-3266`) still performs two unlocked renames (`finalO`, then `finalReceipt`).

---

### Finding 4 [P1 — CONFIRMED]: `Setup.lean` Closure Archive Coverage Enforces Subset Inclusion Only (Not Exact Bijection) + Minor Prefix/BSD Edge Cases

- **Locations**:
  - Candidate `packages/lakeport-cli/src/LakeportCli/Setup.lean:1540-1541, 1615-1620, 1690-1694` (subset check)
  - Candidate `packages/lakeport-cli/src/LakeportCli/Setup.lean:1055-1075` (BSD `#1/` order), `1394-1396` (absent `/usr/bin/flock`), `2480` (`setupTailwind` dir creation before offline check), `2594-2606` (`--check` child `/dev/shm` check)
- **Defect**:
  1. Parent tightened `scripts/release/package-cli.sh` (`5cee6f14`) from subset inclusion to **exact 1:1 bijection** rejecting extra undeclared Wasm `.o` members, duplicate archive member names, and duplicate `historical-receipt.json` module rows (`managed-runtime-bootstrap-independent-review.md:264`).
  2. Candidate `Setup.lean` only checks one-way subset inclusion (`∀ mod ∈ modNames, (mod ++ ".o") ∈ closureMemberSet` at `:1690-1694`) and overwrites duplicates in `HashMap` inserts (`:1540-1541`, `:1620`). A tampered bundle with an extra undeclared Wasm `.o` inside `libComponentEntry2Closure.a` (or duplicate member/module rows) is accepted by `Setup.lean` if its `manifest.json` hash matches.
  3. **Minor P2 Setup notes**:
     - `validateWasmArLoop` (`:1055` vs `:1068-1075`) tests `isArSpecialMember` before decoding BSD `#1/<len>` extended names, which would reject a valid macOS BSD archive whose `__.SYMDEF SORTED` table uses `#1/16` (Linux GNU `ar` uses `/` and is unaffected).
     - `setupPrebuiltRuntime` runs `ensureDiskBacked` on `tcDir` (`:2564`), locks (`:1398`), and activation children (`:2078-2081`), but `--check` (`:2594-2606`) does not call `ensureDiskBacked` on symlinked `runtime`/`repo`/`toolchain.json` children if `tcDir` itself is disk-backed.
     - `setupTailwind` (`:2480`) calls `IO.FS.createDirAll dstDir` before `fetchToFile` enforces `--offline` (which forced `setup_recovery_faults.py:265` to whitelist empty `tailwind-4.3.5/`).
     - `acquireFlockNonBlocking` (`:1394-1396`) is a silent no-op if `/usr/bin/flock` is absent (macOS; Linux has `/usr/bin/flock`).
     - Untouched `Doctor.lean:379-389` still checks bare `runtime/manifest.json` existence (pre-existing follow-up).

#### Complete Verification Matrix Against Prior 6 Managed Setup Challenges + Recovery-Retry Review

| Prior Challenge / Requirement | Candidate Status | Exact `Setup.lean` Citations & Retained Evidence |
| --- | --- | --- |
| **1a. Validated journal paths & confinement** | **FIXED** | `validateRuntimeTxJournalPure` (`:1171-1279`), `lakeport.runtime-tx-journal/2`, `isSafeGenChildName` (`:1155`), symlinked `runtime-generations` parent refusal (`:1893-1894, 2082-2083`). Gate D case 14 PASS. |
| **1b. Fail-closed restore, retained journal/backups, `rolled_back` phase, retry idempotence** | **FIXED** | `recoverInterruptedTransaction` returns `Except` (`:1973-1996`), refuses symlink journal (`:1981`), retains backup through rollback + generation cleanup (`:1940-1941`), atomically writes `retiredRollbackJournal` (`:1281, 1961`) before deleting backup (`:1963`) and journal (`:1964`); committed phase deletes backup before journal (`:2180-2182`). Gate D 14/14 PASS. |
| **1c. Prior-absent symmetry (`runtime`/`repo`/`toolchain.json`)** | **FIXED** | `prevRuntimeKind == .none` (`:1920-1921`), `prevRepoKind == .none` (`:1927-1928`), `!prevConfigExisted && phase == .repoSwapped` (`:1944-1946`), dangling-link `runtimePointsToGen` (`:1868-1878`). Gate D 12-combo matrix PASS. |
| **2. Canonical compile locks before crash recovery + disk-backed locks** | **FIXED** (Linux) | `recoverInterruptedTransaction` acquires `Toolchain.locks` (`pure-compile.lock` -> `lean-build.lock`) non-blockingly before reading/mutating state (`:1977-1978`); `ensureDiskBacked` on lock paths (`:1398`). Gate C Test 5 & Gate D PASS. (macOS `/usr/bin/flock` absent -> no-op.) |
| **3. Config JSON object refusal & canonical disk paths** | **FIXED** (minor `--check` child gap) | `readExistingConfigJson` requires `.obj` (`:2002-2004`); `ensureDiskBacked` on `tcDir` up front (`:2564`), locks (`:1398`), activation children (`:2078-2081`). Minor gap: `--check` does not check symlinked children under disk-backed `tcDir`. |
| **4. All 9 archives + per-member Wasm v1 magic + module bijection** | **PARTIAL (P1 gap)** | All 9 `.a` archives in `runtime-bundle-contract.json:91-99` + full `ar` / `\x00asm\x01\x00\x00\x00` inspection (`:946-1094`). Gate C Test 3 (8 mutations) PASS. **Gap**: `:1540-1541, 1615-1620, 1690-1694` checks subset inclusion only, not exact 1:1 bijection. |
| **5. Release URL host check, `curl` limits, fail-closed POSIX `find`, dup disk keys, Windows guard** | **FIXED** | `normalizeReleaseBaseUrl` (`:446`), `curl --max-redirs 5 --max-time 600` (`:1348-1351`), fail-closed `find` with `-perm -4000 -o -perm -2000` (`:1473-1498`), `pureHasDuplicateSortedKeys diskSorted` (`:856-857`), `isWindowsPlatform` (`:1376-1377, 2553-2561`). (Native Windows UNRUN.) |
| **6. `--check` derived receipt + `repo`/`toolchain.json` coherence vs ambient fallback + `lp2_wire_native.h`** | **FIXED** | `validateInstalledRuntimeBundle` (`:1774-1837`) + `verifyDerivedClosureReceipt` (`:1728-1771`); ambient checkout fallback removed (`:2608-2614`, explicit overlay env required); `lp2_wire_native.h` added in `8616f718`. Gate C Tests 2, 4, 6 PASS. |

---

### Finding 5 [P1 — CONFIRMED]: Cross-Planner Same-Tag Symbol Ownership Divergence & Narrow `meta_initialize` Edge Whitelist

- **Locations**:
  - Candidate `packages/lakeport-cli/src/LakeportCli/WasmCache.lean:2823-2831, 2925-2930`
  - Candidate `packages/lakeport-cli/src/LakeportCli/NativeOpt.lean:542-545, 555-559, 621-624`
  - Unchanged callers: `DesktopPackager.lean:583-592`, `IosPackager.lean:530-539`
- **Confirmed improvements**: ELF `u`/`v` classification (`WasmCache.lean:2153`, `NativeOpt.lean:532`), live-over-dead duplicate init protection (`WasmCache.lean:2869-2918`, `NativeOpt.lean:589-614`), 4-phase root aggregators, and basic per-prefix edge isolation are implemented.
- **Remaining defects**:
  1. **Same-tag ownership divergence (confirmed in CX-E)**: Apple AWK (`NativeOpt.lean:542-545`) applies **first-wins** for `Init` (`obj_tag[sym_owner[sym]] == "leanrt"` is false for a second `Init` object) and **last-wins** for `Std`, `fw`, and `app`. Running extracted `current-treeshake.awk` on duplicate `Init` and `Std` symbols pruned `initialize_Init_Second` (`Init` first-wins) while pruning `initialize_Std_First` (`Std` last-wins). Meanwhile `WasmCache.computeTreeshakePlan` (`:2823-2831`) sorts object keys lexicographically as strings (`Init@0#10:` before `Init@0#2:`) and applies **last-wins** for every tag. Neither matches linker first-archive-member strong-over-weak resolution.
  2. **Narrow `meta` cross-phase edge whitelist**: Both planners (`WasmCache.lean:2928`, `NativeOpt.lean:623`) allow `meta -> runtime` edges **only** for `u == "runtime_initialize_Init"`, dropping edges if a `meta_initialize_M` calls another module's `runtime_initialize_*`.
  3. **Apple root-scan boundary**: `DesktopPackager.lean:583-592` / `IosPackager.lean:530-539` still scan only `$CORE_OBJS $GEN_OBJS` as `app.nm` (excluding Swift objects, SPM/XCFrameworks, `libuv.a`/`libgmp.a`), and Apple AWK's `norm(s)` unconditionally strips one leading `_`.

---

### Finding 6 [P1 — CONFIRMED Merge/Regression Hazard]: Candidate's Weaker Lexical Checker Conflicts With Parent `24ccfd1f`

- **Locations**:
  - Candidate `packages/lakeport-cli/tests/initializer_cache_fixtures.py:138-192`
  - Candidate `packages/lakeport-cli/tests/test_initializer_cache_harness.py`
  - Parent commit `24ccfd1f40aeb5b23be9fae8d0c8b05705956474`
- **Defect**: Candidate branched from `a1d01f0a` and implemented a line-only `+` diff scanner (`strip_lean_comments_line`) with prefix matching (`ALLOWED_PATCH_PREFIXES`). Parent `24ccfd1f` independently replaced this with a 24-group full-file reconstructed-source lexical checker handling nested comments across unchanged context, raw strings, char literals, interpolation expressions, `axiom`/`unsafe`/`sorryAx`, exact file ownership, and refusal of symlinks, traversal, renames/copies, and quoted diff paths. Candidate's test files must **not** overwrite parent's `24ccfd1f` checker or be counted as sufficient.

---

### Finding 7 [P2 — CONFIRMED]: Cache Admission & Postbuild Provenance Improvements vs Remaining Limits

- **Confirmed fixed**:
  - Per-archive-index same-tag coverage (`checkArchiveCoverage`, `WasmCache.lean:1856-1863`) backed by universal theorem `validateSymGraphV3Lines_sound` (`:1934-2017`).
  - `parseSymGraphReceiptJson` (`:2502-2547`) validates `nm_args`, `lc_all`, and full `archives` list; `loadCachedArchiveSymGraphDetailed` (`:2583-2585, 2667`) pins `LC_ALL` into `scanEnv`.
  - `parseMakeDepfileStrict` (`:2295-2415`) decodes Make escapes (`\ `, `\t`, `\#`, `$$`, `\\`), handles colons in target paths and `-MP` phony rules, and rejects zero-header depfiles (matched by `r.headers.isEmpty` rejection in `validateStubReceiptPure` at `:1532`).
  - `initializer_cache_admission_proofs.lean` checks all `34/34` theorems in `#print axioms` (standard axioms only in retained `postbuild-receipt.json`).
  - `initializer_cache_postbuild.py` isolates `LAKEPORT_RUNTIME_CACHE_DIR` under the task dir and checks `build-objects-receipt.json` (`8f9d427d...`, independently verified `0` errors across 58 modules + `cli_ffi`).
  - `initializer_cache_runtime_test.lean:506-515` asserts zero `.o`/`.receipt`/`.stage` files after a failing Wasm compile.
- **Remaining P2 limits**:
  - `build-objects-receipt.json` is an unsigned companion file emitted by `build.sh` and is **not** hashed inside `cli-build-receipt-v2.json` (`cli_receipt_mentions_build_objects_receipt: false`).
  - `parseSymGraphV3BodyLoop` (`WasmCache.lean:1775-1800`) does not reject an extra `O` record referencing an out-of-range archive index (`Std@99#1:...`) at parse time (only checks `tag ∈ allowedTags` and `0..n-1` presence).
  - Untouched legacy caches (`NativeOpt.compileNativeCachedBatch`, `NativeOpt.appleFwCacheShellLines`, `WasmCache.compileObjectsFast`) remain outside this tranche.

---

### Finding 8 [P2 — CONFIRMED Coverage Limit]: Gate F Real Wasm/Linux Counter Differential Has Useful Narrow Scope; Does Not Certify General Initializer Soundness

- **Locations**:
  - Candidate `packages/lakeport-cli/tests/test_initializer_cli_differential.py:58-136, 299-605`
  - Retained `gate-f-receipt.json` (`2104eba07240346f564e6b81286404dbea94b225e1440c770b6b5c337f290163`)
- **Verified provenance & narrow scope**:
  - `gate-f-receipt.json` matches binary `1272e0a9...` and intact coherent 221 overlay `7addafcff59e83e93d8b01708a4a197a64cf6dcb0e712493ed0d8eafed73fd0f`, running under private `LAKEPORT_RUNTIME_CACHE_DIR` and `-j1` worker env with `0` `.stage-*` leftovers.
  - On one pure functional counter app (`App.lp` + `Model.lean` + `Hmr.lean`), Gate F validly demonstrates pruned vs `LAKEPORT_NO_INIT_TREESHAKE=1` Node `boot.mjs` DOM match (`0->1->2`, `-1,261,809 B`), Linux `--smoke` + bit-identical `--headless-png` (`8,034 B`, `-5,161,592 B`), Wasm cold->warm cache hit, Wasm 4/4 on-disk tamper rebuilds (`W1–W4`), and Linux `L1`/`L2` ELF stub tamper rebuilds.
- **Explicit non-coverage (must NOT be overclaimed)**:
  - `test_initializer_cli_differential.py` does **not** invoke `check_initializer_cli_receipt.mjs` (no internal source/receipt binding check; binding was verified externally here).
  - Zero user `initialize` declarations, zero initializer-only side effects, zero independent sibling order checks, zero initializer error-propagation checks, and zero FFI constructor checks.
  - Linux `L3` does **not** test same-key symgraph tamper invalidation: `DesktopPackager` stages `libComponentEntry2Closure_linux.a` in a per-invocation `tmpDir`, so each Linux build writes a new canonical-path `symgraph-v3` key (`562e500e...` -> `ff616d6b...`), never reusing or invalidating the tampered prior key and accumulating dead symgraph entries in `runtime-cache`.
  - Zero env-drift (`LD_PRELOAD`/`LD_AUDIT`/`GCC_EXEC_PREFIX`/`PATH`), debug `-g` stage-path reproducibility, concurrent-writer, Android, macOS/iOS, Windows, or real browser CDP/Playwright coverage.

---

## 4. Executed Lightweight Checks vs. Explicitly UNRUN Gates

### Executed in This Independent Review (Lightweight Only — Zero Compilers / Zero Full-Archive `nm`)

1. `node packages/lakeport-cli/tests/check_initializer_cli_receipt.mjs` (read-only against `t3-61ff4507`, binary `1272e0a9...`, receipt `fc049f3a...`, overlay `7addafcf...`): **PASS** (`ok: true`, `exact-input-closure-reuse`, `exact-match`). Saved to `/home/ubuntu/.cache/lakeport/tasks/combined-cli-independent-review-20261123/cli-receipt-check.json`.
2. Read-only SHA-256 & cross-binding verification of all 17 candidate files, `final-build/build-objects-receipt.json` (58 modules + `cli_ffi`), `postbuild-receipt.json`, `differential-wave-receipt.json`, `gate-f-receipt.json`, `setup-managed-runtime-summary.json`, `recovery-faults-final/summary.json`, `setup-admission-proofs-final.log`, `gate-g-sched-part1/2-receipt.json`, and `current-treeshake.awk` vs `NativeOpt.lean:440-703`: **VERIFIED**. Saved to `/home/ubuntu/.cache/lakeport/tasks/combined-cli-independent-review-20261123/review-controls.json`.
3. Zero-compiler counterexample reproductions (`mawk` on extracted `current-treeshake.awk` + pure Python structural model of `WasmCache.topoSortInitTargets`; **distinct from actual Lean binary execution**):
   - **CX-A**: Extracted AWK exits `0` and emits `lp_ts_noop` for `initialize_Std` & `initialize_Std_SideEffect` (zero refusal).
   - **CX-B**: Extracted AWK exits `0` and emits `lp_ts_noop` for `initialize_Closure` & `initialize_Closure_FfiHook` (zero refusal).
   - **CX-C**: Independent siblings `[initialize_Std_Z_First, initialize_Std_A_Second]` reversed to `[initialize_Std_A_Second, initialize_Std_Z_First]` by both extracted AWK and pure `topoSortInitTargets` model.
   - **CX-D**: Independent sibling error short-circuit `[initialize_Std_Z_Fail, initialize_Std_A_SideEffect]` reordered to `[initialize_Std_A_SideEffect, initialize_Std_Z_Fail]` by both.
   - **CX-E**: Extracted AWK applies first-wins on duplicate `Init` symbols (`initialize_Init_Second` pruned) and last-wins on duplicate `Std` symbols (`initialize_Std_First` pruned).
4. Pure-Python unit suite in owned worktree (`PYTHONPATH=packages/lakeport-cli/tests python3 -m unittest -v test_combined_cli_candidate_review_controls test_initializer_cache_harness test_initializer_postbuild test_setup_recovery_faults test_embedded_contract_build`): **35/35 PASS** (`0.952s`, including 5 new pure-Python review-control tests in `packages/lakeport-cli/tests/test_combined_cli_candidate_review_controls.py`).

### Explicitly UNRUN in This Review (No Compile/Runtime Claims Made From Source)

- **UNRUN**: Any Lean 4.35, C, C++, `emcc`, or `packages/lakeport-cli/build.sh` build.
- **UNRUN**: Independent kernel replay of `setup_admission_proofs.lean` or `initializer_cache_admission_proofs.lean`.
- **UNRUN**: Execution of candidate binary `1272e0a9...`, `initializer_cache_runtime_test.lean`, synthetic C differential compilation, Gate F Wasm/Linux execution, or Gate C/D Setup CLI runs (only retained receipts were audited).
- **UNRUN** (also UNRUN in candidate): macOS/iOS Mach-O `nm`/AWK/linker execution, Android ABI builds, native Windows `build.ps1` / `setup --web`, real browser CDP/Playwright, and Linux GTK wave (owned exclusively by separate task).

---

## 5. Separate Admission Path for Managed Setup (Exact Source & Artifact Separation)

Candidate binary `1272e0a9...` **cannot** be promoted for Setup because it compiles unapproved `WasmCache.lean` + `NativeOpt.lean` changes into the same executable (and Gate C Test 6's `1,749,372 B` wasm ran with default pruning active).

If parent chooses to admit Managed Setup ahead of fixing initializer treeshaking, the exact separation is:

- **Admit (Setup + `build.sh` lock tranche ONLY)** onto current parent HEAD (`ebfe7adc`):
  - `packages/lakeport-cli/src/LakeportCli/Setup.lean` — **after** tightening `validateAndMaterializeClosure` (`:1540-1541, 1615-1620, 1690-1694`) from subset inclusion to exact 1:1 bijection (rejecting duplicate archive members, duplicate receipt module rows, and extra undeclared Wasm `.o` members) to match parent `package-cli.sh` (`5cee6f14`). Optionally add `ensureDiskBacked` on `--check` children (`:2594-2606`) and move `setupTailwind`'s `createDirAll` (`:2480`) after the offline check.
  - `packages/lakeport-cli/src/LakeportCli/runtime-bundle-contract.json` (all 9 `.a` archives + `lp2_wire_native.h`).
  - `packages/lakeport-cli/build.sh` (non-blocking canonical compile locks + `LEAN_NUM_THREADS=1` + `build-objects-receipt.json`; consider also recording `build-objects-receipt.json` SHA in `cli-build-receipt-v2.json`).
  - `packages/lakeport-cli/tests/setup_admission_proofs.lean`, `setup_managed_runtime_test.py`, `setup_recovery_faults.py`, `test_embedded_contract_build.py`.
- **Exclude (DO NOT cherry-pick from `9ce1362e`)**:
  - `WasmCache.lean`, `NativeOpt.lean`, `initializer_cache_admission_proofs.lean`, `initializer_cache_runtime_test.lean`, `initializer_cache_postbuild.py`, `test_initializer_postbuild.py`, `test_initializer_cli_differential.py`, `combined-cli-setup-initializer-cache-acceptance.md`.
  - **CRITICAL**: Do **not** overwrite parent's `initializer_cache_fixtures.py` or `test_initializer_cache_harness.py` (preserve parent commit `24ccfd1f`).
- **Mandatory fresh compiled acceptance for Setup-only promotion**:
  1. Build a new observed CLI binary + `cli-build-receipt-v2.json` from the Setup-only branch (cannot reuse `1272e0a9...` receipts).
  2. Kernel-check `setup_admission_proofs.lean` (verifying standard axioms only, plus a bijection rejection witness).
  3. Run `setup_managed_runtime_test.py` (Tests 1–6, adding an extra-member closure-archive negative case and running Test 6 against the coherent 221 overlay without depending on unapproved pruning) and `setup_recovery_faults.py` (14/14) bound to the new binary.

---

## 6. Smallest Next Compiled Acceptance Wave (For Full Initializer-Cache Promotion)

Before promoting `WasmCache.lean` + `NativeOpt.lean` in any future compiled wave:

1. **Production eligibility / automatic refusal & ordering repair (P0 Findings 1–2)**:
   - Implement an actual production admission/refusal gate in `WasmCache.lean` (and Apple AWK parity) that either preserves observable initializer effect/order/error semantics (using exact source/import call order rather than lexicographic sibling ties, and refusing unverified initializer-only/FFI-hook pruning) or automatically refuses pruning and falls back to the unpruned reference path with explicit telemetry.
   - Replace `initializer_cache_fixtures.py:1228-1263` so boundary cases must observe actual production refusal/fallback (never a hardcoded test-category flag re-linking the reference). Add independent-sibling (`Z_First` / `A_Second`) and reverse-order error (`Z_Fail` / `A_SideEffect`) cases to both the synthetic corpus and a real compiled Lean/Wasm/Linux differential fixture with user `initialize` declarations.
2. **Native env sanitization, tool identity & reproducible staging (P0 Finding 3)**:
   - In `NativeOpt.lean:251-257`, explicitly unset `("LD_PRELOAD", none)`, `("LD_AUDIT", none)`, `("GCC_EXEC_PREFIX", none)`, `("LD_LIBRARY_PATH", none)`, `("CLANG_CONFIG_FILE", none)`, `("CFLAGS", none)`, `("CPLUS_INCLUDE_PATH", none)`, `("OBJC_INCLUDE_PATH", none)`, `("LIBRARY_PATH", none)`, `("SOURCE_DATE_EPOCH", none)`, and hash resolved `PATH` (or pin `PATH`) in `collectNativeEnvBoundary`. Pass `cflags` to `-###` and capture `as` in `resolveNativeCompilerToolFiles`.
   - Pass `-ffile-prefix-map=<stageDir>=.` (or compile with `cwd := some stageDir` and relative `"init_treeshake.c"`) in both `WasmCache.lean:3352` and `NativeOpt.lean:317`; copy Wasm stub from private `stageO` or lock per-key publish.
3. **Planner parity & Setup bijection (P1 Findings 4–5)**:
   - Align same-tag symbol ownership across Lean and Apple AWK (archive-member numeric first-wins); relax `meta -> runtime` edge filtering beyond `runtime_initialize_Init`; enforce exact 1:1 closure bijection in `Setup.lean`.
4. **Preserve parent `24ccfd1f` lexical checker & re-run bounded Gates A–F** against the newly compiled binary (including `check_initializer_cli_receipt.mjs` inside `test_initializer_cli_differential.py` and a real user-`initialize` Wasm+Linux differential case).
