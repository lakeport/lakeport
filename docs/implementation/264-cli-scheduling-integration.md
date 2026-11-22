# 264 — CLI Scheduling, Worker Budget, Settled Batching & Fresh Build Integration

Date: 2026-11-22  
Branch: `t3/cli-scheduling-integration` (base: `1c475467`, containing `b0e145908993413faf7c0502a2e6e40bc03d5109` + startup `dc8ddd86`)  
Toolchain: Official pinned Lean `4.35.0` (`x86_64-unknown-linux-gnu`, commit `eb6cafb7290e8bd5f2937522d8d804f58f02bafc`, Release)  
CLI binary SHA-256: `3378f0680f14114bf0e757611afaaa568b68a79ac87e81bb6002bb2cdf39cc71` (`packages/lakeport-cli/bin/lakeport`, 85 MiB)

---

## 1. Summary of Changes

1. **Unified proved worker-budget & checked batching (`Build/LeanScheduler.lean`)**:
   - Extended the pure `Init`-only scheduler module with multi-knob precedence (`LAKEPORT_JOBS` common knob + per-phase override such as `LAKEPORT_LEAN_JOBS`), default max `4`, hard max `16`, and conservative `< 16384 MiB` memory-headroom clamp to `1` on the unconfigured default path (while explicit overrides honor the requested value in `1..16` and explicitly override the memory hint).
   - Added `resolveScopedWorkerBudget`, `validateWorkerCount`, `partitionJobsChecked`, and **20 new kernel-checked public theorems** (59 public theorems total + 7 pure witnesses; zero `sorry`, zero `native_decide`, standard Lean axioms only).
   - Refuses `0`, `> 16`, empty, and non-numeric worker values with diagnostics naming the offending environment variable before any disk mutation or subprocess launch.

2. **Settled batch execution & compile-lock safety (`WasmCache.lean`, `Build/LeanCompile.lean`, `Build/WebBuild.lean`, `NativeOpt.lean`)**:
   - Added shared IO wrappers in `WasmCache.lean`: `probeMemoryHeadroomMiB`, `resolveScopedWorkerBudgetEnv`, `resolveCommonWorkerBudgetEnv`, `resolveLeanWorkerBudgetEnv`, `resolveExplicitOrCommonWorkers`, and `runBatchSettled`.
   - `runBatchSettled` unconditionally awaits (`IO.wait`) every launched `IO.asTask` worker on **all** failure paths (including partial-spawn exceptions, worker exceptions, and nonzero exit codes) before inspecting results, returning errors, or releasing `Toolchain.withCompileLocks`.
   - Refactored `Build/LeanCompile.lean` (`stepCompileLean`), `WasmCache.lean` (`compileObjectsFast`), `Build/WebBuild.lean` (`compileObjectsCached`), and `NativeOpt.lean` (`compileNativeCachedBatch`) to validate worker budgets upfront before disk mutation, partition batches via `LeanScheduler.partitionJobsChecked`, settle all batch workers via `WasmCache.runBatchSettled`, preserve root/first diagnostics in deterministic batch order, avoid publishing partial batch stamps/caches on failure, and **never** launch the next batch or next wave after a failure.
   - Preserved doc 253 transitive ownership cache semantics (`lakeport-lean-stamp/3`, `lakeport-lean-cache/3`, `dependency_build_keys`).

3. **Bounded worker budgets across native & Apple packagers (`ApkPackager.lean`, `DesktopPackager.lean`, `IosPackager.lean`, `NativeOpt.lean`)**:
   - Replaced hardcoded `8` worker counts in `ApkPackager.lean` (`android-fw`, `android-gen-{abi}`), `DesktopPackager.lean` (`linux-gen`, `linux-host`), and `Build/WebBuild.lean` (`objCacheParallelism`) with the unified common worker budget (`LAKEPORT_JOBS`, default max `4`, hard max `16`).
   - Replaced unbounded `sysctl -n hw.ncpu` and unthrottled `swiftc` in generated iOS (`IosPackager.lean`), macOS (`DesktopPackager.lean`), and Apple framework cache (`NativeOpt.appleFwCacheShellLines`) build scripts with the resolved bounded worker count (`NCPU=<bounded>` and `swiftc -j <bounded>`, clamped to `1..16`).

4. **CLI build scripts & worktree/closure fixes (`build.sh`, `build.ps1`, `Build/LeanCompile.lean`, `DesktopPackager.lean`)**:
   - Reordered `Build/LeanScheduler` right after `Toolchain` in `build.sh` and `build.ps1` so `WasmCache` and all downstream phases can depend on it.
   - Added `/dev/shm*` refusal for `BUILD_DIR` and `TMPDIR` in `build.sh`.
   - Fixed a false-positive rejection in `Build/LeanCompile.lean` (`stepDiscover`) when invoking a worktree-built CLI: unmodified SDK sources under `Toolchain.repoDir` now match the runtime closure `receipt.json` when both the repo-relative SDK path and cryptographic `source_sha256` match (modified SDK files and non-SDK user modules remain rejected).
   - Updated `DesktopPackager.lean` (`ensureLinuxClosureArchive`) to prefer `Toolchain.closureReleaseDir/native/obj/plain` over stale `Toolchain.s3TaskCache/native/obj/plain` so Linux native links match the active promoted closure release (matching `LeanCompile.lean` and `ApkPackager.lean`).

---

## 2. Changed Files & Line References

- `packages/lakeport-cli/src/LakeportCli/Build/LeanScheduler.lean`:
  - `resolveScopedWorkerBudget` (L487), `validateWorkerCount` (L507), `partitionJobsChecked` (L518), `scheduleValidatedWaves` (L1516)
  - 59 public theorems (L170–L1601)
- `packages/lakeport-cli/src/LakeportCli/WasmCache.lean`:
  - `probeMemoryHeadroomMiB` (L112), `resolveScopedWorkerBudgetEnv` (L124), `resolveCommonWorkerBudgetEnv` (L144), `resolveLeanWorkerBudgetEnv` (L150), `resolveExplicitOrCommonWorkers` (L158), `runBatchSettled` (L175), `compileObjectsFast` (L454)
- `packages/lakeport-cli/src/LakeportCli/Build/LeanCompile.lean`:
  - `stepDiscover` worktree SDK receipt match (L24–L82), `resolveLeanWorkerBudget` (L725), `planAndValidateLeanWaves` (L733), `stepCompileLean` settled wave batch execution (L796, L986), upfront budget check in `runCheckPipeline` (L1225)
- `packages/lakeport-cli/src/LakeportCli/Build/WebBuild.lean`:
  - `objCacheParallelism` (L20), `compileObjectsCached` (L62), `buildWeb` upfront budget validation & unified `compileObjectsFast` call (L575–L629)
- `packages/lakeport-cli/src/LakeportCli/NativeOpt.lean`:
  - `compileNativeCachedBatch` (L94, L142), `appleFwCacheShellLines` bounded `NCPU` (L239)
- `packages/lakeport-cli/src/LakeportCli/ApkPackager.lean`:
  - Unified worker callsites at L434 and L571
- `packages/lakeport-cli/src/LakeportCli/IosPackager.lean`:
  - `renderIosBuildScript` bounded `NCPU`/`swiftc -j` (L314, L503), `resolveCommonWorkerBudgetEnv` in `packageIosSimApp` (L808–L819)
- `packages/lakeport-cli/src/LakeportCli/DesktopPackager.lean`:
  - `renderMacosBuildScript` bounded `NCPU`/`swiftc -j` (L367), `resolveCommonWorkerBudgetEnv` in `packageMacos` (L820–L828), `ensureLinuxClosureArchive` (L940), unified `compileNativeCachedBatch` callsites (L1029, L1083)
- `packages/lakeport-cli/build.sh` and `packages/lakeport-cli/build.ps1`:
  - Module ordering (`Build/LeanScheduler` before `WasmCache`) and `/dev/shm` guards
- `packages/lakeport-cli/src/LakeportCli/TestCompiler.lean`:
  - `testSchedulerBudgetSettlingAndLocks` (L1893), registered as `build.scheduler_budget_settling_and_locks` (L2240)
- `packages/lakeport-cli/tests/lean_scheduler_budget_validator.lean`:
  - `#print axioms` audit over all 59 public theorems + 7 pure witnesses, plus Section F scoped-budget and checked-batch executable tests
- `packages/lakeport-cli/tests/cli_scheduling_integration_test.py`:
  - 6-group real CLI end-to-end integration test suite (capped at `<= 2` workers, disk-backed storage, refuses `/dev/shm`)

---

## 3. Proof Subjects, Axioms & Trust Boundary

### 3.1 What IS Kernel-Proved (Pure Executed Definitions in `LeanScheduler.lean`)
All **59 public theorems** and **7 pure `rfl` witnesses** in `LakeportCli.Build.LeanScheduler` were verified directly against the freshly compiled `.olean` from `packages/lakeport-cli/build.sh` via:

```bash
LEAN_PATH="$TASK_ROOT/cli-build/olean:$TC/lib/lean" \
  "$TC/bin/lean" --run packages/lakeport-cli/tests/lean_scheduler_budget_validator.lean
```

- **Exit code**: `0`
- **Axiom closure (66 `#print axioms` checks = 59 theorems + 7 witnesses)**:
  - 4 declarations: no axioms
  - 3 declarations: `[propext]`
  - 26 declarations: `[propext, Quot.sound]`
  - 33 declarations: `[propext, Classical.choice, Quot.sound]` (8 single-line + 25 wrapped lines)
  - Forbidden axioms (`sorryAx`, `Lean.ofReduceBool`, `Lean.trustCompiler`): **0**
- **Original 39 public theorems preserved**:
  - Budget & chunking (15): `defaultWorkerBudgetPolicy_spec`, `resolveWorkerBudget_bounds`, `resolveWorkerBudget_default_bounds`, `resolveWorkerBudget_defaultPolicy_safe`, `resolveWorkerBudget_defaultPolicy_bounds`, `resolveWorkerBudget_default_low_memory`, `resolveWorkerBudget_explicit_exact`, `resolveWorkerBudget_explicit_rejects_zero`, `resolveWorkerBudget_explicit_rejects_above_max`, `resolveWorkerBudget_explicit_rejects_unparseable`, `chunkList_flatten`, `chunkList_mem_bounds`, `chunkArray_flatten`, `chunkArray_mem_bounds`, `resolved_batches_bounded`
  - Wave validation & scheduling (24): `validateWavePlan_sound`, `validateCompilationPlan_sound`, `ValidWavePlan.inventory_iff`, `ValidWavePlan.inventory_perm`, `ValidWavePlan.inventory_length`, `ValidWavePlan.unique_wave_index`, `ValidWavePlan.each_wave_nodup`, `ValidWavePlan.scheduled_has_wave`, `ValidWavePlan.internal_dep_strictly_earlier`, `ValidWavePlan.no_intra_wave_dependency`, `ValidWavePlan.no_self_dependency`, `ValidWavePlan.path_wave_strict_lt`, `ValidWavePlan.no_internal_cycle`, `ValidCompilationPlan.all_plan_modules_known`, `validateWavePlan_rejects_cycle`, `validateWavePlan_rejects_missing_dep`, `validateWavePlan_rejects_duplicate_in_plan`, `validateWavePlan_rejects_empty_wave`, `validateWavePlan_rejects_external_shadow`, `validateCompilationPlan_rejects_unknown_module`, `scheduleValidatedWaves_sound`, `scheduleValidatedWaves_rejects_cycle`, `scheduleValidatedWaves_rejects_missing_dep`, `scheduleValidatedWaves_rejects_unknown_module`
- **20 new public theorems added over new executed definitions**:
  - `resolveScopedWorkerBudget_bounds`, `resolveScopedWorkerBudget_phase_overrides_common`, `resolveScopedWorkerBudget_phase_valid`, `resolveScopedWorkerBudget_phase_rejects_invalid`, `resolveScopedWorkerBudget_common_valid`, `resolveScopedWorkerBudget_common_rejects_zero`, `resolveScopedWorkerBudget_common_rejects_above_hardMax`, `resolveScopedWorkerBudget_common_rejects_non_numeric`, `resolveScopedWorkerBudget_default_bounds`, `resolveScopedWorkerBudget_default_low_memory`, `resolveScopedWorkerBudget_explicit_ignores_low_memory`, `validateWorkerCount_bounds`, `validateWorkerCount_rejects_zero`, `validateWorkerCount_rejects_above_hardMax`, `validateWorkerCount_valid`, `chunkList_nonempty_of_nonempty`, `chunkArray_nonempty_of_nonempty`, `partitionJobsChecked_sound`, `partitionJobsChecked_rejects_zero`, `scoped_batches_bounded`

### 3.2 What Is NOT Kernel-Proved (Empirical IO / Runtime Boundary)
The 59 pure theorems prove properties **only** of the pure `Init`-only worker-budget resolution, checked batch partitioning, and wave-DAG planning/validation functions. They do **not** prove:
- OS process spawning, `IO.asTask` / `IO.wait` runtime scheduling, or signal delivery;
- `flock` compile-lock retention across failure paths or filesystem atomicity;
- Lean/emcc/cc subprocess correctness or host memory probe accuracy (`/proc/meminfo`, cgroup files).

Those IO obligations are validated empirically by the framework tests and real-subprocess integration regressions below.

---

## 4. Empirical Verification Results

All build and test commands ran sequentially under disk-backed `/home/ubuntu/.cache/lakeport/tasks/cli-scheduling-integration` (zero `/dev/shm` use) with worker counts capped at `-j1` (CLI bootstrap) and `<= 2` (test workloads). Host `MemAvailable` remained `>= 39 GiB`, shared cgroup `app-t3code-agents.slice` headroom remained `>= 20.94 GiB` (`>= 16 GiB` floor), and cgroup `oom_kill` remained unchanged at `11` throughout.

> **Measurement honesty**: All timings and RSS numbers below are **single-run raw observations** measured via Python `time.monotonic()` and `resource.getrusage(resource.RUSAGE_CHILDREN).ru_maxrss`; they are **not** multi-sample p50/p95 benchmarks.

### 4.1 Fresh Serial CLI Bootstrap Build (`packages/lakeport-cli/build.sh`)
- Fresh cold `-j1` build from clean `cli-build/`: `exit 0`, wall `580.06s`, peak child RSS `1252.3 MiB`.
- Incremental `-j1` rebuild after `LeanCompile.lean` worktree fix: `exit 0`, wall `124.04s`, peak child RSS `1252.4 MiB`.
- Final incremental `-j1` rebuild after `DesktopPackager.lean` closure archive fix: `exit 0`, wall `188.80s`, peak child RSS `1252.3 MiB`.
- Final CLI binary SHA-256: `3378f0680f14114bf0e757611afaaa568b68a79ac87e81bb6002bb2cdf39cc71`.

### 4.2 Built-in CLI Framework Tests (`LAKEPORT_JOBS=2`)
Command: `LAKEPORT_JOBS=2 packages/lakeport-cli/bin/lakeport test --framework -k <pattern>` (peak child RSS across all 6 filter runs: `896.9 MiB`):

| Filter | Result | Raw Wall Time | Coverage |
|---|---|---:|---|
| `-k scheduler` | **PASS** (1/1) | `0.85s` | `build.scheduler_budget_settling_and_locks`: `runBatchSettled` inside `Toolchain.withCompileLocks` with failing-first/slow-second + real `flock -n` contention proof that lock stays held until slow worker settles and releases after return; `NativeOpt.compileNativeCachedBatch` zero/overflow refusal + `fake_cc.sh` failing-first/slow-second/batch-2 non-launch; `WasmCache.compileObjectsFast` & `Build.compileObjectsCached` zero-worker refusal before dir creation; `appleFwCacheShellLines` bounded `NCPU` |
| `-k object_cache` | **PASS** (1/1) | `8.58s` | Web object cache hit/miss & tamper checks |
| `-k tsx.` | **PASS** (2/2) | `0.09s` | `.lp` TSX lowering checks |
| `-k lpcss` | **PASS** (9/9) | `0.28s` | `LpCss` binary format & CSS feature checks |
| `-k native_inputs` | **PASS** (1/1) | `3.08s` | Native dependency schema, XML/plist mergers, resolvers |
| `-k pipeline` | **PASS** (2/2) | `147.78s` | `pipeline.vite_hooks_assets_env_tailwind_unit` + `integration.tailwind_v4_pipeline_and_dev_hmr_e2e` |

### 4.3 End-to-End CLI Scheduling Integration Suite (`cli_scheduling_integration_test.py`)
Command: `python3 packages/lakeport-cli/tests/cli_scheduling_integration_test.py .../packages/lakeport-cli/bin/lakeport`  
Saved receipt: `/home/ubuntu/.cache/lakeport/tasks/cli-scheduling-integration/evidence/cli_scheduling_integration_receipt.json`

1. **Invalid knob refusal before disk mutation**: **PASS** (10/10 cases: `LAKEPORT_JOBS` and `LAKEPORT_LEAN_JOBS` set to `"0"`, `"17"`, `"abc"`, `""` across `check` and `build web`; all exited nonzero naming the offending knob with zero `.lakeport/` or `dist/` directory created).
2. **Malformed graphs rejected before subprocess**: **PASS** (3/3 cases: `self-import`, `two-cycle`, `missing-import`; all exited nonzero with `0` `lean-*.log` subprocesses launched).
3. **Failing-first / slow-second real Lean wave regression (`LAKEPORT_LEAN_JOBS=2`)**: **PASS** (raw wall `17.36s`, peak child RSS `493.71 MiB`):
   - Wave 0 order: `["AaaFail", "BbbSlow", "CccBatchTwo", "Hmr"]`; Batch 0 ran `AaaFail` (fast type error) alongside `BbbSlow` (60 `omega` theorems).
   - Verified: root `AaaFail` diagnostic (`definitelyMissingIdentifierForSettlingTest`) preserved; slow sibling `BbbSlow` settled cleanly (`BbbSlow.olean` written, 0 lingering processes); 0 partial batch stamps published; same-wave Batch 1 (`CccBatchTwo`, `Hmr`) and Wave 1 (`AaaMid`) / Wave 2 (`App`) **never launched**; `pure-compile.lock` and `lean-build.lock` immediately free via `flock -n` after CLI exit.
4. **Positive 2-worker (`LAKEPORT_JOBS=2`) cold + warm web build + runtime SHA-256**: **PASS**:
   - Cold build: raw wall `48.663s`, peak child RSS `888.8 MiB`.
   - Warm build: raw wall `28.717s`, peak child RSS `117.67 MiB`.
   - `build-manifest.json`: `wave_plan_validated = true`, `waves = [["Hmr", "UtilA", "UtilB"], ["App"], ["LakeportAppRoot"]]`, `phases.lean.worker_budget = 2` (`"env:LAKEPORT_JOBS"`), `phases.object_cache.worker_budget = 2` (`"env:LAKEPORT_JOBS"`).
   - Packaged runtime SHA-256 parity (exact match between `packages/lakeport-cli/web-runtime/`, `dist/web/runtime/`, and `build-manifest.json`):
     - `boot.mjs`: `0e87b2d71760604fce45d07e9d684512766a80bc703c9034d1680e8d38fe70f2`
     - `hydration-scheduler.mjs`: `c0f771f1a971bb8becd4504373fdcdff76a633cd16356db9e90ef633f2704494`
5. **Knob precedence (`LAKEPORT_JOBS=2`, `LAKEPORT_LEAN_JOBS=1`)**: **PASS** (raw wall `25.786s`, peak child RSS `116.7 MiB`):
   - `phases.lean.worker_budget = 1` (`"env:LAKEPORT_LEAN_JOBS"`), `phases.object_cache.worker_budget = 2` (`"env:LAKEPORT_JOBS"`).
6. **Positive 2-worker (`LAKEPORT_JOBS=2`) cold + warm Linux native build + `--smoke`**: **PASS**:
   - Cold build: raw wall `45.987s`, peak child RSS `893.66 MiB`.
   - Warm build: raw wall `21.404s`, peak child RSS `131.84 MiB`.
   - Native binary `--smoke --expect-text "Linux 2-Worker Scheduling" --click-text "Ping"`: **PASS**.

### 4.4 Transitive Ownership Cache Regression (`transitive_ownership_cache_test.py`)
Command: `LAKEPORT_JOBS=2 python3 packages/lakeport-cli/tests/transitive_ownership_cache_test.py .../packages/lakeport-cli/bin/lakeport`  
- **PASS** (`exit 0`, raw wall `97.44s`, peak child RSS `895.9 MiB`): verified identical intermediary `App.olean`, changed `LakeportAppRoot.c` when `Hmr` ownership changed, updated `dependency_build_keys`, empty-state checkpoint, incompatible reload retention, and 12 actual in-process native Linux HMR runs.
- Saved receipt: `/home/ubuntu/.cache/lakeport/tasks/cli-scheduling-integration/evidence/transitive_ownership_cache_receipt.json`.

---

## 5. Unrun Gates & Platform Scope

This validation covers **Ubuntu x86_64 Linux host** execution (CLI build, Lean wave scheduling, Web Wasm build, and Linux GTK4 native build + `--smoke` + in-process HMR). The following gates were **not** executed and no claim is made for them:
- macOS `.app` and iOS simulator remote SSH builds / `xcodebuild` / `swiftc` execution (generated script worker bounds were unit-tested via `appleFwCacheShellLines`, not executed on macOS/Xcode).
- Android APK packaging and Android emulator/device execution (`ApkPackager.lean` callsites compiled cleanly into the CLI, not executed end-to-end).
- Windows native build / `build.ps1` execution on Windows.
- Full multi-sample p50/p95 cold/warm/HMR benchmark suite and full-repo browser Playwright/CDP end-to-end suite.
- Updating `docs/implementation/README.md` (explicitly out of scope for this delegated branch).

---

## 6. Integration Instructions

1. Review commit on branch `t3/cli-scheduling-integration` in worktree `/home/ubuntu/.t3/worktrees/lakeport/t3-678fff31`.
2. Note that `packages/lakeport-cli/bin/lakeport` is gitignored/untracked (confirm via `git status`) and should be rebuilt on the target branch via `bash packages/lakeport-cli/build.sh` (serial `-j1`) when integrating into `main`.
3. When adding this doc to `docs/implementation/README.md` during parent integration, link `264-cli-scheduling-integration.md`.
4. To reproduce the verification gates on any Linux host with pinned Lean 4.35 and Emscripten:
   - Pure proof + axiom audit: `LEAN_PATH=<cli-build>/olean:<lean-tc>/lib/lean <lean-tc>/bin/lean --run packages/lakeport-cli/tests/lean_scheduler_budget_validator.lean`
   - Framework tests: `LAKEPORT_JOBS=2 packages/lakeport-cli/bin/lakeport test --framework -k scheduler`
   - Scheduling integration: `python3 packages/lakeport-cli/tests/cli_scheduling_integration_test.py <abs-path-to-lakeport>`
   - Transitive cache regression: `LAKEPORT_JOBS=2 python3 packages/lakeport-cli/tests/transitive_ownership_cache_test.py <abs-path-to-lakeport>`
