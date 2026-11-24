# Benchmark Fixture & Harness Readiness Evidence Note

- **Date:** 2026-11-22
- **Worktree / Base HEAD:** `/home/ubuntu/.t3/worktrees/lakeport/t3-ac81cf82` (`61d7234050a06966599c05e772b57ec7bd1cb90e`)
- **Borrowed Read-Only Diagnostic CLI:** `/home/ubuntu/.t3/worktrees/lakeport/t3-678fff31/packages/lakeport-cli/bin/lakeport`
  - **CLI Source Commit:** `3e7aca691fb8813835efcc595ee6ceb1ef14ef37` (NEVER relabeled as `61d72340`)
  - **CLI Binary SHA-256:** `3378f0680f14114bf0e757611afaaa568b68a79ac87e81bb6002bb2cdf39cc71` (`88,901,368` bytes, `lakeport 1.0.0 (Lean 4.35.0 native ELF)`)
  - **Original Build Log:** `/home/ubuntu/.cache/lakeport/tasks/cli-scheduling-integration/evidence/cli_rebuild2.log` (SHA-256 `60c1dd0bb4a9a6763974edd75d0a2e9bfe17e01ef682601ea85ee3b79ada7131`)
- **Pinned Toolchain:** Lean `4.35.0` (`eb6cafb7290e8bd5f2937522d8d804f58f02bafc`), `leanc` clang `23.1.0`, `emcc` `3.1.44`
- **Status Summary:**
  - **Owned fixture (`examples/benchmark-conformance`):** **DIAGNOSTICALLY COMPILED, INDEPENDENTLY KERNEL-AXIOM AUDITED (10/10 CLEAN), REAL WASM BUILT, AND SMOKE-RUN (`cold_build`, `warm_build`)**.
  - **Owned harness (`tools/benchmarks/**`):** **26/26 TESTS PASSING** (14 validator/negative + 9 provenance/execution-binding/runtime-asset + 3 real headless Chromium protocol E2E), including the exact parent negative fixture (`/usr/bin/true` + `false` + `null` manifest), explicit `LAKEPORT_REPO`/`LAKEPORT_CLI_DIR`/`LAKEPORT_TOOLCHAIN_CONFIG`/`EMCC_CORES` binding after immutable CLI copy, hostile ambient env stripping, and fail-closed runtime-asset drift enforcement.
  - **Final `n >= 100` Lakeport Timings:** **NOT CLAIMED / BLOCKED** (explicitly ineligible for `--require-final` until current-HEAD observed CLI build + proof-admission repair, Entry2 closure parity, `boot.mjs:1947` IME composition supersession fix, and dedicated contention-free `>= 16 GiB` headroom).

---

## 1. Real Fixture Compilation, Kernel Axiom Replay, & Real Wasm Build

All staged diagnostic artifacts live under the disk-backed directory `/home/ubuntu/.cache/lakeport/tasks/benchmark-fixture-readiness-20261122/`. Neither shared `.lakeport/toolchain.json` nor accepted receipts were modified.

### 1.1 Staged Toolchain Manifests

| Manifest | SHA-256 | Closure Root | Result |
|---|---|---|---|
| `toolchain.json` (fresh Entry2 closure) | `f44e399464c6010c9386fd1498e1a3898d4409a8f9c33a18c5ca929a4dc373e5` | `/home/ubuntu/.cache/lakeport/tasks/integration-validation-20261122/closure` | **FAILED** in `imports` (cross-owner Bug #1 below) |
| `toolchain-unify-diag.json` (staged diagnostic 219-module `StyledApp` closure) | `41798aa844d22a8897e104c3dec43c571f5838208e41d25ba78bf4cfb11e3fb5` | `/home/ubuntu/.cache/lakeport/tasks/unify-history.drzeyr/root-promotion/closure` | **PASSED** (`check`, `#print axioms`, `build web`, Smoke 1) |

### 1.2 Real `lakeport check` (Diagnostic Bootstrap)

Log: `/home/ubuntu/.cache/lakeport/tasks/benchmark-fixture-readiness-20261122/logs/check_unify_diag.log`

```text
  lean Domain.BenchState                0.521000s
  lean Domain.BenchLaws                 0.474000s
  lean Domain.Hmr                       0.806000s
  lean App                              1.468000s
  lean LakeportAppRoot                  0.694000s
lakeport check: ok (5 modules, 14.5s)
```

### 1.3 Independent Lean 4.35.0 Kernel Axiom Replay (`#print axioms`)

Rather than relying on source comments in `BenchLaws.lean` or `Hmr.lean`, all 10 proof/root declarations were replayed directly against compiled `.olean` artifacts using pinned Lean `4.35.0` (`logs/axioms_check.log`):

```text
'Domain.BenchState.benchStepDelta_pos' does not depend on any axioms
'Domain.BenchLaws.increment_strictly_increases' depends on axioms: [propext]
'Domain.BenchLaws.increment_preserves_draft' does not depend on any axioms
'Domain.BenchLaws.edit_preserves_count' does not depend on any axioms
'Domain.BenchLaws.reset_clears_count' does not depend on any axioms
'Domain.Hmr.law' depends on axioms: [propext, Classical.choice, Quot.sound]
'App.app' depends on axioms: [propext, Classical.choice, Quot.sound]
'LakeportAppRoot.app' depends on axioms: [propext, Classical.choice, Quot.sound]
'LakeportAppRoot.checkpoint' depends on axioms: [propext, Classical.choice, Quot.sound]
'LakeportAppRoot.restore' depends on axioms: [propext, Classical.choice, Quot.sound]
```

**Result:** **10/10 PASS** — **ZERO** `sorryAx`, `Lean.ofReduceBool`, `Lean.trustCompiler`, or custom axioms.

### 1.4 Real `lakeport build web` (Diagnostic Bootstrap)

Log: `/home/ubuntu/.cache/lakeport/tasks/benchmark-fixture-readiness-20261122/logs/build_web_unify_diag.log`

```text
  emcc Domain.BenchState 0.317000s
  emcc Domain.BenchLaws 0.373000s
  emcc Domain.Hmr 0.487000s
  emcc App 0.458000s
  emcc LakeportAppRoot 0.328000s
  emcc lakeport_runtime 0.789000s
  link app_lp2.wasm 1430622 bytes (debug, lto=false, cache 5 hit/6 miss) 2.010000s
  ✓ config           0ms (6 plugins, mode=development, env=0 public)
  ✓ css:load         0ms (1 sheet(s), 7 classes)
  ✓ lower           11ms (3 .lp module(s))
  ✓ css:bundle       4ms (61 native rules, 10364 B lpcss)
  ✓ lean            8.8s (5 module(s))
  ✓ wasm:link      16.4s (1430622 B (debug, cache 5/11))
  ✓ assets+bundle    606ms (0 assets, 5 fonts, 0 public, 0 plugin file(s))
lakeport build web (debug): ok -> .../dist/web (wasm 1430622 bytes, gzip 254921 bytes, obj cache 5 hit/6 miss, 28.7s)
```

- `app_lp2.wasm`: `1,430,622` bytes (`254,921` bytes gzip), SHA-256 `b0700b7642d582c50eb7eb8c044747644d471e641c4282fc7c5f0ae9f46c2290`
- `app_lp2.js`: `154,130` bytes, SHA-256 `61004ff9bd95a1ff0e1966a4265df8b5a4cc2b546665b6deb3a74dea388a1aab`
- Confirmed explicit `LAKEPORT_REPO` + `LAKEPORT_CLI_DIR` staged HEAD `61d72340` `packages/lakeport-cli/web-runtime/boot.mjs` (`aa1f4ad7...`) and compiled `61d72340` `packages/lakeport-web/host/lakeport_runtime.c` (`a89c14eb...`), NOT the older `3e7aca69` worktree assets.

---

## 2. Owned Harness Fixes Implemented

### 2.1 Explicit Repo/CLI/Toolchain Execution Binding & Hostile Ambient Env Isolation
- **`Toolchain.lean` investigation:** `Toolchain.lean:34` resolves `repoDir` via `LAKEPORT_REPO`, then `findRepo(appPath)`, then `findRepo(cwd)`, else cached SDK; `Toolchain.lean:125` resolves `cliDir` via `LAKEPORT_CLI_DIR`, then binary-sibling `web-runtime`, then `repoDir/packages/lakeport-cli`. Because benchmark child processes run inside disposable app copies outside the repo using an immutable CLI copy in `--task-dir/bound-cli/...`, previously only `LAKEPORT_CLI_DIR` was forwarded — and it pointed at the old CLI binary's sibling `web-runtime`, while `LAKEPORT_REPO` and `LAKEPORT_TOOLCHAIN_CONFIG` were unset (allowing ambient env leaks or stale SDK fallback).
- **Fix (`lib/schema.mjs`, `lib/provenance.mjs`, `lib/workspace.mjs`, `lib/runner.mjs`, `lib/validator.mjs`, `run-benchmark.mjs`):**
  - Added `DEFAULT_RUNTIME_ASSET_INPUT_PATHS` (`packages/lakeport-cli/web-runtime`, `packages/lakeport-web/host`) and `RUNTIME_ASSET_BINDING_MODES` (`exact-match`, `explicit-drift-diagnostic`, `unbound-not-applicable`).
  - `captureCliBuild` and `createCliBuildReceipt` now capture and hash `runtimeAssets` separately from the CLI Lean/C input closure (failing closed if runtime assets mutate during observed build capture).
  - `validateCliBuildReceipt` and `verifyCliBinding` enforce fail-closed runtime-asset digest matching by default; cross-revision runtime-asset drift is admitted **only** when `--allow-runtime-asset-drift` is explicitly passed in non-final mode (`runtimeAssetBindingMode: "explicit-drift-diagnostic"`, `runtimeAssetsDrift: true`, `trustBoundary.eligibleForFinal: false`, `cliSourceSha` preserved without relabeling) and is **always rejected** by `--require-final`.
  - `createImmutableBoundCliCopy` now accepts `selectedRepoDir` and prefers `<selectedRepoDir>/packages/lakeport-cli` (`cliDirSource: "selected-repo-dir"`) over the borrowed CLI binary's sibling directory.
  - Added `resolveExecutionBinding` pinning explicit `LAKEPORT_REPO`, `LAKEPORT_CLI_DIR`, and `LAKEPORT_TOOLCHAIN_CONFIG` in `cliExtraEnv`, `manifest.executionBinding`, `assertResumeIdentityMatches`, and `validator.mjs`.
  - Expanded `SANITIZED_CACHE_ENV_KEYS` in `lib/workspace.mjs` to strip hostile ambient `LAKEPORT_REPO`, `LAKEPORT_CLI_DIR`, `LAKEPORT_TOOLCHAIN_CONFIG`, `EMCC_CORES`, `EMSDK`, and all `Toolchain.lean` override variables (`LAKEPORT_S3_TASK_CACHE`, `LAKEPORT_S3B_TASK_CACHE`, `LAKEPORT_OLEAN_BASE_SOURCE`, `LAKEPORT_CLOSURE_RELEASE_DIR`, `LAKEPORT_CLOSURE_ARCHIVE`, `LAKEPORT_STD_ARCHIVE`, `LAKEPORT_WEBRT_DIR`, `LAKEPORT_LEAN_TC_DIR`, `LAKEPORT_EMSDK_DIR`, `LAKEPORT_EM_CACHE_SOURCE`) while preserving `XDG_CACHE_HOME` (so `/home/ubuntu/.cache/lakeport/locks/*` stay intact).
  - Fixed `buildChildEnv` to honor `isolatedCacheDir` (previously ignored) and explicitly set `EMCC_CORES = String(boundedJobs)`.
  - Extended `revalidateCli` and `validator.mjs` to verify mid-run immutability of both `toolchainManifest.path` and `liveRuntimeAssets` in addition to the CLI binary.

### 2.2 Real Browser / `DevServer.lean` Compatibility Fixes (`lib/runner.mjs`)
- Dispatches `InputEvent('input')` + double-rAF when setting `bench-input.value` in `setupAndSnapshotInteractiveState` so `dom-renderer.mjs` `hasUnmigratedInputState()` stays synchronized.
- Uses 1-based `generation = 1 + Number(lpSession.hmrWasmSwaps ?? 0)` and cleanly handles boolean `lpSession.effectsInFlight`.
- Detects live `hmrWasmSwaps` increments in `edit_target_specific` from real `DevServer.lean`.
- Uses realistic real-CLI timeouts (`180s` dev startup, `60s` app ready, `90s` edit/failure/recovery/slow-proof/composition) and filters SSE waits in `composition_defer_supersede` for `type === 'wasm'` while keeping strict `candidateANeverActivated` / `candidateASuperseded` checks.
- `record-receipt` now synthesizes `toolchain.compiler` from probed `compilerExecutables` if `--compiler` is omitted.

---

## 3. Bounded Real Lakeport Smoke Execution & Validation Results

### 3.1 Honest Manual Non-Final Receipt for Borrowed CLI `3e7aca69`

- File: `/home/ubuntu/.cache/lakeport/tasks/benchmark-fixture-readiness-20261122/cli-receipt-3e7aca69-manual.json`
- `captureMode`: `"operator-asserted-manual"`, `trustBoundary.eligibleForFinal`: `false`
- `sourceSha`: `3e7aca691fb8813835efcc595ee6ceb1ef14ef37`
- `sourceInputs.before.inputTreeSha256`: `7b80cba7127c269498d17942f4e7e203a10acccd0060829cee436a35b75a2ead` (60 files — **byte-for-byte identical** to `61d72340`)
- `runtimeAssets.before.treeSha256`: `f7b4cf9e6b5c61454087f8a6b43aa3daf397425e2ab66c0dacabb23e9b9658d0` (`3e7aca69`, 14 files) vs `61d72340` live `d350100f5c078e418d7ed4537456b7eb1d8e54951b6cad64415144c1e3a7a493` (14 files)

### 3.2 Real Lakeport Smoke 1 (`cold_build`, `warm_build` — **NON-FINAL DIAGNOSTIC BOOTSTRAP**)

- Output dir: `/home/ubuntu/.cache/lakeport/tasks/benchmark-fixture-readiness-20261122/smoke-build`
- Command: `node tools/benchmarks/run-benchmark.mjs run --cli .../t3-678fff31/packages/lakeport-cli/bin/lakeport --cli-receipt .../cli-receipt-3e7aca69-manual.json --project .../examples/benchmark-conformance --source-sha 61d7234050a06966599c05e772b57ec7bd1cb90e --repo-dir .../t3-ac81cf82 --allow-input-closure-reuse --allow-runtime-asset-drift --toolchain-manifest .../toolchain-unify-diag.json --cache-policy cold-project --classes cold_build,warm_build --build-repeats 1 --samples 0 --max-jobs 1 --poll-ms 250`
- **Execution binding verified in `manifest.json`:**
  - `sourceSha`: `61d7234050a06966599c05e772b57ec7bd1cb90e`
  - `cliSourceSha`: `3e7aca691fb8813835efcc595ee6ceb1ef14ef37` (preserved, not relabeled)
  - `executionBinding.envVars.LAKEPORT_REPO`: `/home/ubuntu/.t3/worktrees/lakeport/t3-ac81cf82`
  - `executionBinding.envVars.LAKEPORT_CLI_DIR`: `/home/ubuntu/.t3/worktrees/lakeport/t3-ac81cf82/packages/lakeport-cli` (`cliDirSource: "selected-repo-dir"`)
  - `executionBinding.envVars.LAKEPORT_TOOLCHAIN_CONFIG`: `/home/ubuntu/.cache/lakeport/tasks/benchmark-fixture-readiness-20261122/toolchain-unify-diag.json`
  - `cliIntegrity`: `revalidationChecks: 5`, `cliUnmodifiedDuringRun: true`, `toolchainManifestUnmodifiedDuringRun: true`, `runtimeAssetsUnmodifiedDuringRun: true`, `midRunReplacementDetected: false`
  - `sourceTreeUnmodified`: `true` (`c74c483263617a845e40636625f62dff84eda51585705ab2a1aec51de0afbf2c`)
- **Preliminary NON-FINAL diagnostic timings** *(note: `cold_build` waited on shared `/home/ubuntu/.cache/lakeport/locks/*` during concurrent sibling compiler work; NOT comparable to contention-free final measurements)*:
  - `cold_build` (`n=1`, `cold-project`, `exitCode=0`): `300,505.253 ms` total (`lean: 221,104 ms`, `wasm:link: 77,672 ms`, `assets+bundle: 537 ms`), `leanHits=0 / leanMisses=5`, `objHits=0 / objMisses=11` (zero unexpected cache hits), `peakRssBytes=1,019,617,280` (`972 MiB`), `wasmBytes=1,430,622` (`254,921 B` gz, `242,640 B` br).
  - `warm_build` (`n=1`, `warm-project`, `exitCode=0`): `14,074.75 ms` total (`lean: 7,629 ms`, `wasm:link: 4,712 ms`, `assets+bundle: 495 ms`), `leanHits=5 / leanMisses=0`, `objHits=11 / objMisses=0`, `peakRssBytes=268,238,848` (`256 MiB`), `wasmBytes=1,430,622`.
- **Validator gate verification:**
  - `run-benchmark.mjs validate .../smoke-build` -> **EXIT 0 (`ok: true`)** with explicit `PROVENANCE_WARNING`s for `operator-asserted-manual` and `explicit-drift-diagnostic`.
  - `run-benchmark.mjs validate .../smoke-build --require-final` -> **EXIT 1 (`ok: false`, FAILED CLOSED)** with 5 provenance errors rejecting manual capture mode, runtime-asset drift (`d350100f...` != `f7b4cf9e...`), `trustBoundary.kind`, and `eligibleForFinal=false`.

### 3.3 Real Lakeport Smoke 2 (Interactive `lakeport dev` / Edit / Lifecycle Matrix) — **UNRUN DUE TO ACTIVE CGROUP HEADROOM GUARD**

- **Status:** **UNRUN (honestly refused by resource-safety guard; NOT faked or bypassed).**
  - Post-Smoke-1 check (`22:23:52 UTC`): `hostMemAvailableMiB = 34,595 MiB`, strict `cgroupHeadroomMiB = 15,810 MiB < 16,384 MiB`, `oom_kill = 11` unchanged, disk `50 GiB` free.
  - Final single bounded prelaunch check (`22:25:16 UTC`): `hostMemAvailableMiB = 34,222 MiB`, strict `cgroupHeadroomMiB = 15,022 MiB < 16,384 MiB`, `oom_kill = 11` unchanged, disk `50 GiB` free.
  - Per resource-safety steering, no new `lakeport dev` / compiler / Chromium workload was launched while strict `cgroupHeadroom < 16 GiB`, and no busy-wait loop was used.
- **Exact Ready-to-Run Smoke 2 Command** (run once BOTH host available AND strict cgroup headroom `>= 16 GiB`):
  ```bash
  node tools/benchmarks/run-benchmark.mjs run \
    --cli /home/ubuntu/.t3/worktrees/lakeport/t3-678fff31/packages/lakeport-cli/bin/lakeport \
    --cli-receipt /home/ubuntu/.cache/lakeport/tasks/benchmark-fixture-readiness-20261122/cli-receipt-3e7aca69-manual.json \
    --project /home/ubuntu/.t3/worktrees/lakeport/t3-ac81cf82/examples/benchmark-conformance \
    --source-sha 61d7234050a06966599c05e772b57ec7bd1cb90e \
    --repo-dir /home/ubuntu/.t3/worktrees/lakeport/t3-ac81cf82 \
    --allow-input-closure-reuse \
    --allow-runtime-asset-drift \
    --toolchain-manifest /home/ubuntu/.cache/lakeport/tasks/benchmark-fixture-readiness-20261122/toolchain-unify-diag.json \
    --cache-policy cold-project \
    --task-dir /home/ubuntu/.cache/lakeport/tasks/benchmark-fixture-readiness-20261122/work-smoke-dev \
    --out /home/ubuntu/.cache/lakeport/tasks/benchmark-fixture-readiness-20261122/smoke-dev \
    --target web --profile dev \
    --classes edit_css,edit_view_lp,edit_lean_logic_proof,edit_target_specific,edit_failure_retains_gen,edit_slow_proof_retains_gen,composition_defer_supersede \
    --samples 2 --build-repeats 0 --max-jobs 1 --poll-ms 250
  ```
  *(Note: `composition_defer_supersede` is expected to fail strictly against `61d72340` `boot.mjs` until Blocker 2 below is fixed.)*

---

## 4. Harness Test Suite Results (26/26 PASS)

Command:
```bash
node --test --test-concurrency=1 \
  tools/benchmarks/tests/validator_negative.test.mjs \
  tools/benchmarks/tests/provenance_capture.test.mjs \
  tools/benchmarks/tests/harness_protocol_e2e.test.mjs
```

- `validator_negative.test.mjs`: **14/14 PASS** (bad clock, missing phases, forbidden presentation sources, vacuous probes, synthetic IME honesty, state retention, incomplete/censored/tampered summary, receipt verification, native target fail-closed, env sanitization & resource guards, symlink/overlap hazards, real CLI `build-manifest.json` parser, deterministic distinct edits on both `sample-app` and real `examples/benchmark-conformance`).
- `provenance_capture.test.mjs`: **9/9 PASS**, including:
  - Exact parent negative fixture (`/usr/bin/true` + `["false"]` + `manifestSha256: null`) still rejected.
  - Observed `capture-build` (`shell: false`, zero shell interpolation, incremental unchanged binary).
  - Exact CLI input-closure reuse preserving `cliSourceSha` without relabeling.
  - Execution binding after immutable CLI copy pinning `LAKEPORT_REPO`, selected `LAKEPORT_CLI_DIR`, `LAKEPORT_TOOLCHAIN_CONFIG`, `EMCC_CORES`, and stripping hostile ambient env while preserving `XDG_CACHE_HOME`.
  - Runtime-asset hash binding rejecting silent drift, admitting `--allow-runtime-asset-drift` only in non-final diagnostic mode, preserving `cliSourceSha`, rejecting uncommitted runtime-asset edits, and always failing `--require-final`.
  - Mid-run CLI binary, runtime-asset, and toolchain-manifest tampering fail closed in both `revalidateCli` and `validateRunData`.
- `harness_protocol_e2e.test.mjs`: **3/3 PASS** (real headless Chromium + loopback protocol fixture E2E, distinct cache policies, `killProcessTree`).

---

## 5. Cross-Owner Blockers & Exact Reproducers (Do NOT Edit `packages/**` From Benchmark Scope)

### Blocker 1 — Fresh Entry2 Closure Omits 43 `StyledApp` / `LakeportStyle` / `LakeportMemo` Modules
- **Owner:** Closure / SDK packaging owner.
- **Symptom:** `lakeport check` on `examples/benchmark-conformance` using fresh Entry2 closure `/home/ubuntu/.cache/lakeport/tasks/integration-validation-20261122/closure` fails immediately in `imports` (`logs/initial_check.log`):
  ```text
  packages/lakeport-style/LakeportStyle/Reactive.lean:2:8: error: unknown module LakeportAppMemo
  packages/lakeport-style/LakeportStyle/StyledView/Attrs.lean:1:8: error: unknown module Lakeport.Core.Component
  lakeport check: FAILED in imports (2 error(s))
  ```
- **Exact Reproducer:**
  ```bash
  LAKEPORT_REPO=/home/ubuntu/.t3/worktrees/lakeport/t3-ac81cf82 \
  LAKEPORT_CLI_DIR=/home/ubuntu/.t3/worktrees/lakeport/t3-ac81cf82/packages/lakeport-cli \
  LAKEPORT_TOOLCHAIN_CONFIG=/home/ubuntu/.cache/lakeport/tasks/benchmark-fixture-readiness-20261122/toolchain.json \
  /home/ubuntu/.t3/worktrees/lakeport/t3-678fff31/packages/lakeport-cli/bin/lakeport check <disposable-copy-of-examples/benchmark-conformance>
  ```
- **Comparison:** `unify-history.drzeyr/root-promotion/closure` contains 219 modules (including `Lakeport.Core.Component`, 18 `LakeportMemo.*`, 15 `LakeportAppMemo.*`, 9 `LakeportStyle.*`) and compiles `examples/benchmark-conformance` cleanly.

### Blocker 2 — `boot.mjs:1947-1956` Serializes SSE `wasm` Swaps Behind Unresolved Composition-Deferral Promise (Breaks Candidate A -> B Supersession)
- **Owner:** Web runtime (`packages/lakeport-cli/web-runtime/boot.mjs`) owner.
- **Location:** `packages/lakeport-cli/web-runtime/boot.mjs:1947-1956` (`wireHmrEventSource`).
- **Root Cause:** `wireHmrEventSource` queues incoming SSE `wasm` messages onto a single sequential promise chain (`queue = queue.then(() => session.hotSwapWasm(url, { deferOnComposition: true, ... }))`). When Candidate A arrives during active IME composition, `hotSwapWasm(urlA)` returns a Promise that does not resolve until `compositionend`. Consequently, when Candidate B arrives during the same composition session, the `.then(...)` callback invoking `hotSwapWasm(urlB)` does not execute until **after** Candidate A resolves and activates on `compositionend`, causing both Candidate A and Candidate B to activate sequentially (`hmrWasmSwaps += 2`) instead of Candidate B superseding Candidate A before `compositionend`.
- **Policy:** Harness `composition_defer_supersede` keeps strict `candidateANeverActivated === true` and `candidateASuperseded === true` checks intact (never weakened).

### Blocker 3 — `DevServer.lean:721` Hardcoded 250ms Poll Interval & Missing Sub-Phase Telemetry
- **Owner:** CLI DevServer (`packages/lakeport-cli/src/Lakeport/DevServer.lean`) owner.
- **Details:** `DevServer.lean:721` hardcodes a `250ms` file-watcher poll loop and does not expose `/_lakeport/bench-telemetry` or `window.__LAKEPORT__.lastHmrTimings`. Until CLI telemetry lands, server/client sub-phases (`detect`, `analyze`, `check`, `compile`, `link`, `transfer`, `instantiate`, `migrate`, `publish`) remain honestly marked `unavailable_from_cli` rather than zero-filled.

### Blocker 4 — Current-HEAD Observed CLI Build & Proof-Admission Repair
- **Owner:** CLI acceptance (`fbc15fdd`).
- **Details:** Borrowed CLI `3e7aca69` cannot be used for final `--require-final` benchmark runs. Final `n >= 100` measurement requires a fresh CLI build captured via `run-benchmark.mjs capture-build` on the exact target commit (zero runtime-asset drift, observed exit 0, proof admission repaired).
