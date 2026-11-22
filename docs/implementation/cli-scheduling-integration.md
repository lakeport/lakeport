# CLI Scheduling, Worker Budget, Settled Batching, Closure Binding & Proof Admission Integration

Date: 2026-11-22  
Review Branch: `t3/review-cli-scheduling` (base: `d085a530`, cherry-picked from `b0e145908993413faf7c0502a2e6e40bc03d5109` + `3e7aca691fb8813835efcc595ee6ceb1ef14ef37`; relocated from `docs/implementation/264-cli-scheduling-integration.md` to eliminate a `264-*` doc-number collision)  
Toolchain: Official pinned Lean `4.35.0` (`x86_64-unknown-linux-gnu`, commit `eb6cafb7290e8bd5f2937522d8d804f58f02bafc`, Release)  
Build Receipt: `/home/ubuntu/.cache/lakeport/tasks/cli-scheduling-review/evidence/cli-build-receipt.json` (schema `lakeport.cli-build-receipt/1`)

---

## 1. Summary of Base Implementation & Independent Review Repairs

### 1.1 Preserved Base Scheduling Architecture (`b0e14590` + `3e7aca69` / `d085a530`)
1. **Pure `Init`-only proved worker-budget & checked batching (`Build/LeanScheduler.lean`)**:
   - Multi-knob precedence (`LAKEPORT_JOBS` common knob + per-phase override such as `LAKEPORT_LEAN_JOBS`), default max `4`, hard max `16`, and conservative `< 16384 MiB` memory-headroom clamp to `1` on the unconfigured default path (while explicit overrides honor `1..16`).
   - Refuses `0`, `> 16`, empty, and non-numeric values before disk mutation or subprocess launch.
   - Preserves all **59 source-declared public theorems** + **7 `rfl` witnesses** (zero `sorry`, zero `native_decide`, standard Lean axioms only).
2. **Settled batch execution (`WasmCache.lean`, `Build/LeanCompile.lean`, `Build/WebBuild.lean`, `NativeOpt.lean`)**:
   - `WasmCache.runBatchSettled` unconditionally awaits (`IO.wait`) every launched `IO.asTask` worker on all failure paths before inspecting diagnostics, returning errors, or releasing `Toolchain.withCompileLocks`.
   - Preserves transitive ownership cache semantics (`dependency_build_keys`).

### 1.2 Independent Review & Repair Findings Addressed
1. **Compiler proof-admission gap — empirically reproduced and repaired (`Build/ProofAudit.lean`, `Build/LeanCompile.lean`, `Cli.lean`, `build.sh`, `build.ps1`)**:
   - **Pre-fix empirical reproduction** (`/home/ubuntu/.cache/lakeport/tasks/cli-scheduling-review/evidence/before_fix_repro.json`): on pre-fix `lakeport`, all 5 unsound fixtures (`direct_sorry_erased`, `direct_admit`, `hmr_law_sorry`, `imported_custom_axiom`, `native_decide`) returned `check_rc=0` with `c_app_sorryAx_count=0`; `direct_sorry_erased` also passed `build web` (`rc=0`) and `dev` (`rc=0`).
   - **Kernel-environment `.olean` admission gate**: added `LakeportCli.Build.ProofAudit` (`admissionPolicyId = "lakeport-proof-admission/1"`, `admissionImportMode = "importAll=true,loadExts=false,setExporting=false"`, strict default logical whitelist `#[propext, Classical.choice, Quot.sound]`). Traverses `env.checked.get.find?` over types, values, inductive constructors, and recursor rules across `.olean` and split-module `.olean.private` files with `loadExts := false` (zero user initializer execution), treating missing constants as fail-closed `missingConstants` frontiers while preserving legitimate `@[extern]` `opaqueInfo` host FFI declarations.
   - **Pipeline & cache integration**: runs in `LeanCompile.stepCompileLean` **after** `WasmCache.runBatchSettled` settles all batch `lean` workers and **before** writing local stamps (`lakeport-lean-stamp/4`), publishing shared cache entries (`lakeport-lean-cache/4` + `<key>.admission.json`), launching subsequent batches/waves, linking, or activating HMR epochs. All local and shared cache hit paths verify the stored admission receipt against the active policy, allowed-axiom whitelist, import mode, `source_sha256`, actual `.olean` SHA-256 on disk, `runtime_base_sha256`, and transitive `cache_key`. Rejected edits in `dev` HMR retain the previous checked epoch with diagnostics.
2. **`ProofAudit` compacted-region RSS leak — caught during testing and repaired via subprocess isolation (`Build/ProofAudit.lean`, `Cli.lean`)**:
   - During the unfiltered `lakeport test --framework` run (PID `933402`), parent `lakeport` RSS grew to `9858 MiB -> 11581 MiB` during `integration.external_package_and_negatives` (`workspace-board`) and was terminated by parent resource intervention (censored failure; see Section 4.4).
   - **Root cause**: `Lean.importModules` maps `.olean` `CompactedRegion` buffers that Lean's GC does not automatically unmap; calling it in-process leaked ~1.5–1.7 GiB per audited batch into long-lived `lakeport` processes (`build`, `dev`, `test --framework`).
   - **Repair**: `ProofAudit.auditCompiledModules` delegates to an isolated short-lived self-reexec child process (`lakeport __proof-audit <oleanDir> <toolchainLibLean> <mod...>`) after batch `lean` workers have settled, returning JSON `ModuleAuditRecord`s and exiting immediately so the OS kernel reclaims 100% of compacted regions and kernel heap (zero `unsafe` code, zero use-after-free risk). Post-fix verification reduced `integration.external_package_and_negatives` peak parent `lakeport` RSS to **`106.96 MiB`** (and 2-worker cold peak child RSS from `2409.93 -> 893.66 MiB` web and `1707.41 -> 872.68 MiB` Linux).
3. **Strict closure & receipt verification (`Build/LeanCompile.lean`, `DesktopPackager.lean`)**:
   - Extracted public `LeanCompile.matchRuntimeClosureSdkModules` enforcing `receipt.json` schema, `roots`, `oleanBaseSource == closureReleaseDir/lib`, `closureArchive` canonical path and SHA-256, strict `packages/...` repo-relative matching, `source_sha256`, `.olean` SHA-256, and Pass 2 transitive closure.
   - Extracted public `DesktopPackager.buildValidatedLinuxClosureArchive` enforcing `closureReleaseDir/receipt.json`, roots, imports, exact plain `.o` SHA-256, rejecting untracked/stale `.o` files, refusing silent `s3TaskCache` fallback, and recording `closure_provenance`.
   - **Closure binding honesty note**: the active promoted `closureReleaseDir` (`/home/ubuntu/.cache/lakeport/tasks/unify-history.drzeyr/root-promotion/closure`, 219 modules) is bound to `main` (`81f92169`), not to unpromoted ancestor commits present in this review checkout (e.g., `77b6516b` touching `CompleteDiff.lean` / `Placement.lean`). Unmodified SDK modules matching `81f92169` match the closure receipt; modified SDK modules fall back to local compilation cleanly.
4. **Upfront budget preflight & atomic batch publishing (`Build/NativeBuild.lean`, `WasmCache.lean`, `Build/WebBuild.lean`, `NativeOpt.lean`)**:
   - Added `NativeBuild.validateCommonWorkerBudgetPreflight` at entry of `buildAndroid`, `buildIos`, `buildMacos`, `buildLinux`, and `buildWindows` so invalid worker env knobs are refused before any disk mutation.
   - Added atomic temporary staging in `WasmCache.compileObjectsFast`, `WebBuild.compileObjectsCached`, and `NativeOpt.compileNativeCachedBatch` (plus `.d` depfile cleanup) so failed batches publish zero partial `.o`, `.o.sha256`, manifests, or shared cache entries.
5. **Apple script worker bounds (`IosPackager.lean`, `DesktopPackager.lean`)**:
   - Exposed `renderIosBuildScript` and `renderMacosBuildScript` with bounded `NCPU`, `swiftc -j`, and `swift build -j {boundedWorkers}`, unit-tested including `sh -n` syntax validation.
6. **Canonical `/dev/shm` refusal, compile-lock hardening, adaptive dev timeouts & build receipts (`Toolchain.lean`, `Mcp/Registry.lean`, `WasmCache.lean`, `TestMcp.lean`, `build.sh`, `build.ps1`)**:
   - Added canonical/symlink-aware `Toolchain.isDevShmPath` / `assertNotDevShm` across `Toolchain.getTaskDir`, `Mcp/Registry.lean`, `WasmCache.lean`, and pre-`mkdir` symlink-aware refusal in `build.sh`.
   - Exposed `Toolchain.withCompileLocksUsing` for test-isolated locks and hardened lock subprocess kill/reap on all failure paths.
   - Reused `TestMcp.computeDevTimeouts` across Part B and Part C.
   - Added `LAKEPORT_CLI_BUILD_RECEIPT` (`lakeport.cli-build-receipt/1`) emission to `build.sh` (including fixed `git status --porcelain=v1` leading-column parsing) and registered `Build/ProofAudit` in both `build.sh` and `build.ps1`.

---

## 2. Owned Files Modified / Added

- `packages/lakeport-cli/src/LakeportCli/Build/ProofAudit.lean` (**new**): kernel-environment `.olean`/`.olean.private` proof admission checker, subprocess-isolated `auditCompiledModules` / `runAuditSubcommand`, admission receipt JSON generator and validator.
- `packages/lakeport-cli/src/LakeportCli/Build/LeanCompile.lean`: `matchRuntimeClosureSdkModules`, `stepCompileLean` proof-admission gate after settled batching and before stamp/shared-cache publication, admission receipt validation on all local/shared cache hits, `lakeport-lean-stamp/4` + `lakeport-lean-cache/4` schemas, `proof_admission` summary in report JSON.
- `packages/lakeport-cli/src/LakeportCli/Cli.lean`: internal `__proof-audit` subcommand dispatch.
- `packages/lakeport-cli/src/LakeportCli/Toolchain.lean`: `isDevShmPath`, `assertNotDevShm`, `withCompileLocksUsing`, lock kill/reap hardening.
- `packages/lakeport-cli/src/LakeportCli/Mcp/Registry.lean`: `Toolchain.assertNotDevShm`.
- `packages/lakeport-cli/src/LakeportCli/WasmCache.lean`: `Toolchain.assertNotDevShm`, atomic `tmp` staging in `compileObjectsFast`.
- `packages/lakeport-cli/src/LakeportCli/Build/WebBuild.lean`: atomic `tmp` staging in `compileObjectsCached`.
- `packages/lakeport-cli/src/LakeportCli/NativeOpt.lean`: atomic `tmpO` staging + `depFile` cleanup in `compileNativeCachedBatch`.
- `packages/lakeport-cli/src/LakeportCli/Build/NativeBuild.lean`: `validateCommonWorkerBudgetPreflight` across all 5 native build targets.
- `packages/lakeport-cli/src/LakeportCli/IosPackager.lean`: public `renderIosBuildScript` with `swift build -j`.
- `packages/lakeport-cli/src/LakeportCli/DesktopPackager.lean`: public `renderMacosBuildScript` with `swift build -j`; public `buildValidatedLinuxClosureArchive` with receipt/SHA-256 enforcement.
- `packages/lakeport-cli/src/LakeportCli/TestMcp.lean`: `computeDevTimeouts` shared across Part B and Part C.
- `packages/lakeport-cli/build.sh` & `packages/lakeport-cli/build.ps1`: `Build/ProofAudit` module registration; canonical `/dev/shm` refusal and `LAKEPORT_CLI_BUILD_RECEIPT` in `build.sh`.
- `packages/lakeport-cli/src/LakeportCli/TestCompiler.lean`: 8-block `testSchedulerBudgetSettlingAndLocks` (isolated lock contention, native partial-output absence, zero-worker refusal, Apple script `sh -n`/`swift build -j`, `/dev/shm` symlink + flock failure, `matchRuntimeClosureSdkModules` 5 subtests, `buildValidatedLinuxClosureArchive` 5 subtests, `ProofAudit` receipt validation + JSON codec roundtrip).
- `packages/lakeport-cli/tests/cli_scheduling_integration_test.py`: 7-group end-to-end suite adding `build-linux` preflight refusal, `build.sh` `/dev/shm` symlink refusal, warm cache-hit invalid-env refusal, and group `[7/7]` proof-admission canaries + batch settling + cached receipt tamper + live `dev` HMR previous-epoch retention.
- `docs/implementation/cli-scheduling-integration.md`: relocated and updated review/repair/admission evidence note.

---

## 3. Proof Subjects, Axioms & Trust Boundaries

### 3.1 `LakeportCli.Build.LeanScheduler` Kernel Audit
Verified directly against freshly compiled `cli-build/olean/LakeportCli/Build/LeanScheduler.olean` (saved log: `/home/ubuntu/.cache/lakeport/tasks/cli-scheduling-review/evidence/lean_scheduler_axiom_audit.txt`):
- `LEAN_PATH="$REVIEW_ROOT/cli-build/olean:$TC/lib/lean" "$TC/bin/lean" --run packages/lakeport-cli/tests/lean_scheduler_budget_validator.lean`: **PASS** (`exit 0`, 59 source-declared public theorems + 7 `rfl` witnesses).
- Programmatic `.olean` audit over all constants in `LakeportCli.Build.LeanScheduler`:
  - `MODULE_IMPORTS=[Init, Init]`
  - `PUBLIC_THEOREM_COUNT=137` (59 source-declared public `theorem`s + 78 Lean-generated `inj`/`injEq`/`eq_def`/`sizeOf_spec` theorems)
  - `LOCAL_AXIOMS=[]`
  - `USED_AXIOMS=[Quot.sound, Classical.choice, propext]`
  - `BAD_AXIOMS=[]` (zero `sorryAx`, zero `native_decide`, zero custom axioms).

### 3.2 `LakeportCli.Build.ProofAudit` Admission & Host FFI Trust Boundary
- **Checked by `ProofAudit`**: every constant (public and private, including split `module` `.olean.private` bodies) in each compiled app/dependency `.olean` is traversed transitively in Lean 4.35's kernel environment (`env.checked.get`, `importAll=true,loadExts=false,setExporting=false`). Any transitive reference to an axiom outside `#[propext, Classical.choice, Quot.sound]` — including `sorryAx`, `admit`, custom `axiom`, Lean 4.35 `native_decide` native axioms (`._native.native_decide.ax_*`), `Lean.ofReduceBool`, `Lean.trustCompiler`, macro-generated `sorry`, or unresolved constant frontiers — fails admission.
- **Preserved host FFI boundary**: legitimate `@[extern ...]` SDK declarations are `ConstantInfo.opaqueInfo` whose Lean bodies use at most standard Lean primitives (`Inhabited.default` / `Classical.choice`). Auditing all 219 compiled modules in the active promoted runtime closure (`closureReleaseDir/lib`, 25,584 constants, `1181 ms` import + `3428 ms` memoized traversal) observed `RUNTIME_CLOSURE_OPAQUE_COUNT=10` and `RUNTIME_CLOSURE_NONSTD_COUNT=0`.
- **Trusted / NOT kernel-proved**:
  - Lean 4.35 kernel, compiler, `.olean` serializer, C/Wasm compilers (`cc`, `leanc`, `emcc`), and OS filesystem / SHA-256 collision resistance;
  - Behavioral correctness of `@[extern]` host FFI implementations in C, JS, Swift, and Java/Kotlin;
  - OS process spawning, `IO.asTask` / `IO.wait`, `flock` semantics, and `/proc/meminfo` / cgroup probes (validated empirically via unit and integration suites).

---

## 4. Empirical Verification Results

> **Measurement honesty**: All wall times and RSS figures below are **single-run raw observations**; they are **not** multi-sample p50/p95 benchmarks. All workloads ran under disk-backed `/home/ubuntu/.cache/lakeport/tasks/cli-scheduling-review` (zero `/dev/shm`), capped at `-j1` (CLI bootstrap) and `<= 2` workers (tests), with cgroup `oom_kill` unchanged at `11`.

### 4.1 Serial `-j1` CLI Bootstrap Builds (`packages/lakeport-cli/build.sh`)
- Initial cold `-j1` build from clean `cli-build/`: `exit 0`, raw wall `482s`.
- Incremental `-j1` rebuild after `ProofAudit` + `LeanCompile`: `exit 0`, raw wall `227s`.
- Incremental `-j1` rebuild after `TestCompiler` expansion: `exit 0`, raw wall `55.218s` (binary SHA-256 `6ac11a0bc4d26e4030c2804562e9918df6bd87ddd7cfb163957b0dee809e3c6c`).
- Incremental `-j1` rebuild after `ProofAudit` subprocess isolation (`__proof-audit` in `ProofAudit.lean` + `Cli.lean` + `TestCompiler.lean`): `exit 0`, raw wall `138.05s` (binary SHA-256 `f042717e9e6ed3ed0fb7042c44c8ccee98f70739158f4c256fc3406f2f1ffd33`).
- Clean-tree final receipt build (`LAKEPORT_CLI_BUILD_RECEIPT=$REVIEW_ROOT/evidence/cli-build-receipt.json`) is executed immediately after committing so `git.dirty == false` binds the exact committed `HEAD` SHA to the final binary SHA-256.

### 4.2 Empirical Before-Fix Proof-Admission Reproduction
Saved receipt: `/home/ubuntu/.cache/lakeport/tasks/cli-scheduling-review/evidence/before_fix_repro.json`

| Unsound / Control Fixture (Pre-Fix CLI) | `check` exit | `C` `sorryAx` count | `build web` / `dev` |
|---|---:|---:|---|
| `direct_sorry_erased` | `0` (bug) | `0` | `build_web_rc=0`, `dev_linux_rc=0` |
| `direct_admit` | `0` (bug) | `0` | — |
| `hmr_law_sorry` | `0` (bug) | `0` | — |
| `imported_custom_axiom` | `0` (bug) | `0` | — |
| `native_decide` | `0` (bug) | `0` | — |
| `harmless_control` (comments/strings) | `0` (control) | `0` | — |

### 4.3 End-to-End 7-Group CLI Scheduling & Proof-Admission Suite (`cli_scheduling_integration_test.py`)
Executed on the final subprocess-isolated binary (`f042717e9e6ed3ed0fb7042c44c8ccee98f70739158f4c256fc3406f2f1ffd33`, `exit 0`, **7/7 groups PASS**):
1. **`[1/7]` Invalid env refusal before disk mutation**: **PASS** (11 invalid `LAKEPORT_JOBS`/`LAKEPORT_LEAN_JOBS` cases across `check`, `build web`, `build linux` + `build.sh` `/dev/shm` symlink refused before disk mutation).
2. **`[2/7]` Malformed graphs rejected before subprocess**: **PASS** (`self-import`, `two-cycle`, `missing-import`: `0` lean subprocesses launched).
3. **`[3/7]` Failing-first / slow-second real Lean wave (`LAKEPORT_LEAN_JOBS=2`)**: **PASS** (`elapsed=8.435s`, `peak_child_rss=493.43 MiB`; `BbbSlow` settled, `0` partial stamps, Batch 1 & `AaaMid` not launched, compile locks free, `0` lingering processes).
4. **`[4/7]` Positive 2-worker (`LAKEPORT_JOBS=2`) cold + warm web build + runtime SHA-256**: **PASS** (`cold=30.886s / 893.66 MiB`, `warm=24.699s / 111.92 MiB`, `waves=3`, runtime SHA-256 parity verified, warm cache-hit rejects invalid env). Notice cold peak child RSS dropped from `2409.93 MiB` (pre-isolation) to `893.66 MiB`.
5. **`[5/7]` Knob precedence (`LAKEPORT_JOBS=2`, `LAKEPORT_LEAN_JOBS=1`)**: **PASS** (Lean=`1` via `env:LAKEPORT_LEAN_JOBS`, emcc=`2` via `env:LAKEPORT_JOBS`).
6. **`[6/7]` Positive 2-worker (`LAKEPORT_JOBS=2`) cold + warm Linux native build + `--smoke`**: **PASS** (`cold=20.67s / 872.68 MiB`, `warm=11.587s / 131.97 MiB`, `--smoke OK`). Notice cold peak child RSS dropped from `1707.41 MiB` (pre-isolation) to `872.68 MiB`.
7. **`[7/7]` Proof-admission canaries & live HMR epoch retention**: **PASS** — all 7 unsound canaries rejected (`direct_sorry_no_warn_err`, `direct_admit`, `hmr_law_sorry`, `imported_custom_axiom`, `native_decide`, `macro_sorry`, `split_module_private_sorry` — all `rc=1`), `harmless_and_legit_extern` control with `@[extern]` admitted (`rc=0`), `build web` rejected `sorry`, same-batch proof failure settled cleanly with zero partial stamps and no next wave, tampered cached admission receipt rejected, and live `dev` HMR retained the previous checked epoch with diagnostics.

### 4.4 Framework Tests: Censored Unfiltered Run & Post-Fix Bounded RSS-Monitored Verification
- **Censored unfiltered run (pre-subprocess-isolation binary `6ac11a0b...`)**: `LAKEPORT_JOBS=2 LAKEPORT_LEAN_JOBS=2 lakeport test --framework` (no `-k` filter, PID `933402`) reached test #48 (`integration.external_package_and_negatives` on `workspace-board`) after ~566s, where in-process `Lean.importModules` calls accumulated `9858 MiB -> 11581 MiB` RSS and dropped shared cgroup headroom to `12.58 GiB < 16 GiB`. Parent safely terminated PID `933402` and the command timed out at 600s (`oom_kill=11` unchanged, locks free). **The unfiltered `lakeport test --framework` suite is NOT claimed passed.**
- **Post-fix bounded RSS-monitored targeted checks (subprocess-isolated binary `f042717e...`, `LAKEPORT_JOBS=2 LAKEPORT_LEAN_JOBS=2`, 180s timeout, 3072 MiB parent RSS guard)**:
  - Saved receipt: `/home/ubuntu/.cache/lakeport/tasks/cli-scheduling-review/evidence/targeted_framework_rss_proof.json`
  - `-k scheduler` (`build.scheduler_budget_settling_and_locks`): **PASS** (`775 ms`, peak parent `lakeport` RSS **`71.15 MiB`**).
  - `-k external_package_and_negatives` (`integration.external_package_and_negatives`, the exact runaway testcase): **PASS** (`77.142 s`, peak parent `lakeport` RSS **`106.96 MiB`** vs `9858 -> 11581 MiB` pre-fix — **108x parent RSS reduction**).
- Note: a subsequent fast-filter batch timed out at 60s on `-k object_cache` because its fresh task dir had a cold `em-cache` rebuilding Emscripten musl libc while shared cgroup headroom dipped to `16.64 GiB`; the child `emcc` tree was stopped cleanly and not retried.

### 4.5 Transitive Ownership Cache & Native Linux HMR (`transitive_ownership_cache_test.py`)
- Executed with `LAKEPORT_JOBS=2 LAKEPORT_LEAN_JOBS=2` (receipt: `/home/ubuntu/.cache/lakeport/tasks/cli-scheduling-review/evidence/transitive_ownership_receipt.json`, pre-subprocess-isolation binary `6ac11a0b...`): **PASS** (`exit 0`, 12 actual in-process native Linux HMR runs; stamps verified `lakeport-lean-stamp/4` with `proof_admission_policy = "lakeport-proof-admission/1"`, `dependency_build_keys`, and valid `admission` receipts).

---

## 5. Unrun Gates & Platform Scope

This review covers **Ubuntu x86_64 Linux host** execution only. The following gates were **not** executed and no claim is made for them:
- Unfiltered `lakeport test --framework` (censored/terminated at 600s due to pre-fix RSS leak; not relaunched after targeted post-fix verification of `scheduler` and `external_package_and_negatives`).
- `-k object_cache`, `-k native_inputs`, `-k tsx.`, `-k lpcss`, `-k mcp.protocol`, `-k pipeline`, `-k runtime.native_boundary`, `-k web_runtime` on the post-isolation binary `f042717e...`.
- `transitive_ownership_cache_test.py` re-run on `f042717e...` (ran and passed on `6ac11a0b...`; `ProofAudit` semantics unchanged, only subprocess isolation added).
- macOS `.app` and iOS simulator remote SSH builds / `xcodebuild` / `swiftc` / `swift build` execution (generated scripts verified via unit tests and `sh -n` only).
- Android APK packaging and Android emulator/device execution (`ApkPackager.lean` callsites compiled into the CLI, not executed end-to-end).
- Windows native build and `packages/lakeport-cli/build.ps1` execution on Windows.
- Browser Playwright/CDP end-to-end suite and multi-sample p50/p95 cold/warm/HMR benchmark suite.
- Shared index update (`docs/implementation/README.md`, explicitly out of scope for this branch).
