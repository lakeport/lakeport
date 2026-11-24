# Independent Review of the Lakeport Benchmark Harness (`64f0fda8`)

**Review Checkout Base:** `31a8062e` (incorporating harness commit `64f0fda8`)  
**Scope Owned & Modified:** `tools/benchmarks/**`, new real compiled-Lean conformance fixture `examples/benchmark-conformance/**`, and this review note. Zero edits to `packages/**`, `scripts/**`, `.github/**`, or `examples/workspace-board/**`.  
**Build/Execution Policy Observed:** Zero Lean/C/emcc/application builds were started (active CLI build owner `587a9eec` running); zero shared caches or compile locks touched; max ONE headless Chromium instance used during protocol tests (`--disable-dev-shm-usage`, disk-backed profile under `/home/ubuntu/.cache/lakeport/tasks`).

---

## 1. Review Findings (Exact Source & Line Evidence) and Fixes Applied

### 1.1 CLI-to-Source Binding Was an Operator Assertion, Not Binary-to-Source Enforcement
- **Original defect (`tools/benchmarks/lib/workspace.mjs` prior `verifyCliBinding`):** Only compared two user-supplied CLI flags (`cliSourceSha === sourceSha`) while hashing the binary into `manifest.json` without any bound build artifact record. Passing `--cli /home/ubuntu/.local/bin/lakeport --source-sha HEAD --cli-source-sha HEAD` passed silently even when the binary was built from an older commit or later modified.
- **Fix (`lib/workspace.mjs`, `lib/validator.mjs`, `run-benchmark.mjs`):**
  - Added `record-receipt` (`createCliBuildReceipt`) and required `--cli-receipt PATH` for every real Lakeport run (`isLakeportTiming: true`), schema `lakeport-cli-build-receipt/1`.
  - `validateCliBuildReceipt` verifies the live `--cli` binary SHA-256 and byte size on disk against `receipt.cliSha256`/`cliSizeBytes`, verifies `receipt.sourceSha === --source-sha`, checks `toolchain.compiler` + `toolchain.manifestSha256`, requires non-empty `buildCommand` + `buildOutput` with `exitCode === 0`, rejects `sourceTreeDirty === true` under `--require-final`, and rejects any manifest claiming `trustBoundary.cryptographicallySigned === true`.
  - **Explicit Trust Boundary:** `kind: "replayable-local-build-receipt"`, `cryptographicallySigned: false`. It binds a local binary digest to a replayable build recipe/output and catches stale or mutated binaries, but is explicitly **not** a cryptographically signed provenance attestation (SLSA/Sigstore).

### 1.2 Real CLI `build-manifest.json` Schema Mismatches
- **Original defect (`tools/benchmarks/lib/runner.mjs:151-180` prior):**
  - Parsed `bm.phaseTimings` instead of real CLI `bm.phase_timings` (`packages/lakeport-cli/src/LakeportCli/Build/Common.lean:226`, `WebBuild.lean:1098`).
  - Parsed `bm.phases.lean.removed_artifacts` instead of real CLI `bm.phases.lean.pruned_obsolete_artifacts` (`LeanCompile.lean:1131,1228`).
  - Checked `Array.isArray(bm.phases.object_cache)` and `bm.objectCache` instead of real CLI's object-form `bm.phases.object_cache` (`{ dir, shared_dir, hits, fast_hits, shared_hits, misses, objects }`, `WasmCache.lean:519-536`), where `shared_hits` is a subset of `hits` (`WasmCache.lean:415,422`).
- **Fix (`lib/runner.mjs`, `fixtures/mock-lakeport-cli.mjs`):** Updated `extractCacheStatsFromBuildManifest` and `mapBuildManifestPhaseTimings` to parse the real CLI schema natively (subtracting `shared_hits` from `hits` so local vs shared object hits are never double-counted) and updated `mock-lakeport-cli.mjs` to emit the real CLI schema.

### 1.3 `edit_failure_retains_gen` Used `sorry` (Warning-Only Exit 0 in Real Lean 4.35)
- **Original defect (`tools/benchmarks/lib/edits.mjs:194` prior):** Generated `theorem benchStepDelta_pos : benchStepDelta > 0 := by sorry`. In real Lean 4.35, `sorry` emits a warning and exits `0` — it does **not** fail compilation!
- **Fix (`lib/edits.mjs`):** Replaced with a genuine Lean kernel proof failure (`def benchStepDelta : Nat := 0` + `theorem benchStepDelta_pos : benchStepDelta > 0 := by decide -- INTENTIONAL_BENCH_FAILURE`), which deterministically fails elaboration/proof checking (exit `1`) on real `lakeport` AND triggers the protocol fixture's failure path.

### 1.4 `edit_slow_proof_retains_gen` Was Only a Mock Comment (`-- LP_BENCH_SLOW_PROOF_MS:350`)
- **Original defect (`tools/benchmarks/lib/edits.mjs:215-225` prior):** Only wrote a comment read by `mock-lakeport-cli.mjs`; real Lean compiled it instantaneously.
- **Fix (`lib/edits.mjs`):** Added a genuine, mathematically valid kernel-checked reduction proof (`def benchSlowProofAcc` + `theorem benchSlowProof_check : benchSlowProofAcc 180 <seed> = <expected> := rfl`, verified via `computeSlowProofExpected` with zero `sorry`/axioms) alongside the mock fixture delay marker.

### 1.5 `edit_target_specific` Only Mutated a TOML Comment
- **Original defect (`tools/benchmarks/lib/edits.mjs:168-174` prior):** Only rewrote `# target-specific-rev = "..."` inside a comment; real `lakeport` ignores comments in `lakefile.toml` and would see no semantic config change.
- **Fix (`lib/edits.mjs`, `lib/runner.mjs`):** Also mutates real `[lakeport.web] title = "... LP_BENCH_TARGET_TITLE:<token>"` when present and matches `document.title === expectedPageTitle` in `runner.mjs`.

### 1.6 Real App Conformance Gap (`examples/workspace-board` Lacked Probe Selectors)
- **Original defect (`tools/benchmarks/README.md:70` prior):** Pointed real measurement commands at `--project examples/workspace-board`, which lacks `[data-bench-root]`, `[data-bench-view-marker]`, `[data-bench-logic-tag]`, `[data-bench-step-delta]`, `[data-bench-inc]`, `[data-bench-state]`, `[data-bench-id="bench-input"]`, `[data-bench-id="bench-scroll"]`, `[data-bench-style-probe]`, and `LP_BENCH_*` markers.
- **Fix (`examples/benchmark-conformance/**`):** Authored a real compiled-Lean `.lp` + Lean 4.35 conformance fixture using existing `StyledApp` (`LakeportStyle/App.lean`) and `[lakeport]` `hmrSave`/`hmrLoad`/`hmrLaw` (`LeanCompile.lean:450-466`, `Project.lean:373-377`), with:
  - Proof-backed `Domain.Hmr.save`/`load`/`law` (using `Lakeport.DataCodec.utf8_roundtrip`, zero `sorry`/axioms).
  - Kernel-checked transition theorems in `Domain.BenchLaws` depending on `benchStepDelta_pos`.
  - Stable `id="bench-input"` and `id="bench-scroll"` attributes matching `packages/lakeport-web` `dom-renderer.mjs:225` focus/selection/scroll restoration keys.
  - **Unrun Gate:** Intentionally not compiled or executed in this review while CLI build owner `587a9eec` is active.

### 1.7 Real Browser Runtime (`window.__LAKEPORT__`) & Vacuous Retention Probes
- **Original defects (`lib/runner.mjs:407-494, 1021-1031, 1282-1294` & `lib/validator.mjs` prior):**
  - Only read `window.__LP_BENCH_APP__`; on real `boot.mjs` (`window.__LAKEPORT__`), silently defaulted `staleEffectCallbacks: 0`, `isComposing: false`, `generation: 1`, `stepDelta: 1`, and fell back `focusId` to `activeEl.tagName` (`"BODY"`!), making `BODY === BODY` and `null === null` and `scrollTop 0 === 0` pass as "retained"!
  - Hardcoded `true` for 5 assertions (`focusRetained`, `selectionRetained`, `scrollRetained`, `imePolicyVerified`, `effectsReconciled`) in `edit_failure_retains_gen` and hardcoded `selectionRetained: true` in `composition_defer_supersede`.
  - Only polled `/_lakeport/bench-telemetry` (which does not exist in real `DevEndpoint.lean`) to detect failed rebuilds.
- **Fix (`lib/runner.mjs`, `lib/cdp.mjs`, `lib/validator.mjs`):**
  - Added `waitForAppReady(page)` and dual-runtime probing supporting BOTH `window.__LAKEPORT__` (`hostEpoch.reload`, `hmrWasmSwaps`, `renderer.isComposing()`, `terminal`, `lastRefusal`) and `window.__LP_BENCH_APP__`.
  - Added `MutationObserver` marker tracking in `PAGE_OBSERVER_SCRIPT` so `composition_defer_supersede` proves `candidateANeverActivated` on real `boot.mjs`.
  - Added real MCP `POST /_lakeport/mcp` (`tools/call` `get_errors`) + dev stderr fallback in `edit_failure_retains_gen`.
  - Genuinely measures focus/selection/scroll/IME/effects BEFORE clicking `[data-bench-inc]` in `edit_failure_retains_gen` and restores input focus/selection after mid-check click in `edit_slow_proof_retains_gen`.
  - Emits mandatory `retentionEvidence` on every edit/lifecycle sample; `validator.mjs` (`validateNonVacuousRetentionEvidence`) fails closed on missing `retentionEvidence`, `runtimeDetected !== true`, `BODY`/`HTML` focus IDs, null/empty selection ranges, `scrollTop <= 0`, or zero `countBefore`.

### 1.8 Cache Policy Leakage, Label Truth, and Non-Destruction
- **Original defects (`lib/schema.mjs`, `lib/workspace.mjs`, `lib/runner.mjs` prior):**
  - `buildChildEnv` inherited `process.env` verbatim, allowing ambient `LAKEPORT_NO_SHARED_*` or `LAKEPORT_RUNTIME_CACHE_DIR` to silently invert `warm-project`/`warm-shared`.
  - `cold-project` did NOT set `LAKEPORT_NO_SHARED_LEAN_CACHE=1` / `LAKEPORT_NO_SHARED_OBJ_CACHE=1`, so repeat `i >= 1` hit shared caches populated by repeat `0`.
  - `warm-shared` reused `warmCopyDir` (making it identical to `warm-project`) instead of running measured repeats on fresh project copies with shared caches enabled.
  - `runner.mjs:197,1599` silently rewrote `cold-all-isolated` to `warm-project` for `warm_build` and `dev`.
- **Fix (`lib/schema.mjs`, `lib/workspace.mjs`, `lib/runner.mjs`, `lib/validator.mjs`):**
  - `buildChildEnv` strips all `SANITIZED_CACHE_ENV_KEYS` before applying policy variables and leaves `XDG_CACHE_HOME` untouched (preserving compile locks).
  - `cold-project` disables shared Lean/object caches per repeat while leaving shared caches untouched on disk.
  - `cold-all-isolated` isolates per-repeat `LAKEPORT_RUNTIME_CACHE_DIR` + `LAKEPORT_TASK_DIR` (cleaned after each repeat) and explicitly documents `WasmCache.ensureWarmEmCache` sysroot seeding.
  - `warm-shared` runs an unmeasured warmup on a disposable copy, deletes it, then runs each measured `warm_build` repeat on a **fresh** disposable copy with shared caches enabled.
  - `validator.mjs` rejects any `cold_build` under `cold-project`/`cold-all-isolated` that records >0 cache hits (`cache_policy_violation`).

### 1.9 Other Rigor, Safety, and Accounting Fixes
- **CSS Phase Double-Counting Caught & Fixed (`fixtures/fixture-browser-runtime.mjs:150-156`):** Original fixture recorded `t1 - t0` as BOTH `transferMs` AND `publishMs`, causing the sum of measured phases to exceed `totalEditToFrameMs`! Caught by the new validator phase-sum check and fixed to separate `publishMs` (DOM attribute update) from `transferMs` (network load).
- **Real Dev Watcher Poll Granularity (`DevServer.lean:721`):** Real CLI hardcodes `250ms` (`Ffi.devServeExt ... 250`) and ignores `LAKEPORT_BENCH_POLL_MS`. `runner.mjs` now fails closed if a real Lakeport run passes `--poll-ms != 250` and does not set `LAKEPORT_BENCH_POLL_MS` for real CLI runs.
- **Native Target Honesty (`lib/runner.mjs`, `lib/validator.mjs`):** Requesting browser edit/lifecycle classes on non-`web` targets (`linux`, `macos`, `windows`, `android`, `ios`) now fails closed in both runner and validator.
- **Synthetic CDP IME Honesty (`lib/schema.mjs`, `lib/runner.mjs`, `lib/validator.mjs`):** Every `composition_defer_supersede` record carries `imeInputSemantics: { imeInputMethod: 'synthetic-cdp-dom-composition-events', isPhysicalOsIme: false, physicalImeHardwareGate: 'separate-unrun-gate' }`; validator rejects `isPhysicalOsIme !== false`.
- **Clock Uncertainty, Phase-Sum & Censored Samples (`lib/validator.mjs`):** Enforces `clockUncertaintyMs <= 50ms`, verifies `|totalEditToFrameMs - (frameObservedMs - saveStartMs)| <= 0.25ms`, verifies non-overlapping measured phase sum does not exceed `totalEditToFrameMs` beyond uncertainty margin, and rejects censored/hidden failed/rejected samples under `--require-final` or mismatched `failedCount`/`rejectedActivationCount` in `summary.json`.
- **Symlink & Destination-Overlap Hazards (`lib/workspace.mjs`):** `assertDisjointWorkspacePaths` rejects overlapping `--project`, `--task-dir`, and `--out`; `hashSourceTree` and `createDisposableProjectCopy` fail closed on symlinks resolving outside `projectDir` while safely hashing/copying intra-project symlinks.
- **Atomic Durable Save (`lib/edits.mjs`):** Original `writeFileSyncDurable` opened `targetFile` with `'w'` (truncating to 0 bytes before writing and running `fsyncSync`), which allowed file watchers to observe partial writes or start rebuilding while `fsyncSync` was still running (causing `save` duration to overlap `analyze..link` and trip the phase-sum clock check). Fixed to write a hidden sibling temp file, `fsyncSync`, close, and atomically `renameSync` into place.
- **Deterministic Distinct Edits (`lib/edits.mjs`):** `mixSeed` mixes `editClass` + `seed` + `sampleIndex`; CSS mutator avoids previous RGB, Lean logic mutator avoids previous `stepDelta`, and `assertMutated` rejects no-op mutations.
- **Strict `--resume` Identity (`lib/runner.mjs`):** Locks resume on `cliSha256`, `sourceSha`, `receiptSha256`, `isLakeportTiming`, `projectDir`, `sourceTreeBefore.treeSha256`, `toolchainManifest.sha256`, `cachePolicy`, `target`, `profile`, `seed`, `pollGranularityMs`, `editSamples`, `buildRepeats`, and `requestedClasses`.
- **Process-Tree & Signal Cleanup (`lib/resources.mjs`, `lib/cdp.mjs`, `lib/runner.mjs`):** Spawns build subprocesses, `lakeport dev`, and headless Chromium with `detached: true`, tears down full process groups via `killProcessTree` on timeout, startup error, normal exit, and `SIGINT`/`SIGTERM`, and removes temporary disposable/profile dirs.

---

## 2. Minimal Actionable CLI Telemetry Requirements (For `packages/lakeport-cli` Owner)

The benchmark harness runs cleanly against the current CLI today by marking unemitted phases honestly as `unavailable_from_cli` and using MCP `get_errors` + `window.__LAKEPORT__` + `MutationObserver`. To unlock full per-phase server/client breakdowns (`detect`, `analyze`, `check`, `compile`, `link`, `instantiate`, `migrate`) on real Lakeport runs without any mock or backfilled numbers, the CLI/web-runtime owners need only these minimal, non-invasive additions:

1. **Dev Server Rebuild Telemetry (`packages/lakeport-cli/src/LakeportCli/Commands/DevServer.lean` & `DevEndpoint.lean`):**
   - Expose read-only `GET /_lakeport/bench-telemetry` (or add a `lastRebuild` object to MCP `get_project_metadata`) returning the last rebuild's monotonic phase timings in milliseconds: `{ reload, failedRebuilds, pollMs, lastRebuild: { kind, detectMs, phases: { analyze, check, compile, link }, cache } }`.
   - Record `detectMs` as `watchDetectedMs - maxChangedFileMtimeMs` clamped to `[0, pollMs]`, and populate `phases.{analyze,check,compile,link}` directly from the existing `Build/Common.lean` `phase_timings` recorder.
   - Optional: allow configuring the `250` ms argument to `Ffi.devServeExt` (`DevServer.lean:721`) via a documented `--poll-ms <N>` flag (and report the actual active value in `bench-telemetry.pollMs`).
2. **Browser HMR Phase Timings (`packages/lakeport-web` `boot.mjs`):**
   - On `hotSwapCss` and `hotSwapWasm`, record lightweight monotonic durations on `window.__LAKEPORT__.lastHmrTimings` (or emit a `CustomEvent('lakeport:hmr-phase', { detail: { kind, reload, transferMs, instantiateMs, migrateMs, publishMs, domMutatedEpochMs, transferBytes } })`) and expose `deferredSupersededCount` when an incoming candidate supersedes a deferred candidate during active IME composition.

---

## 3. Exact Next Invocations for the Real Lakeport Measurement Owner

See [`tools/benchmarks/README.md`](../../tools/benchmarks/README.md) §"Exact Next Invocations for Real Lakeport Measurement Owner" for the full copy-paste workflow (`lakeport check` / `build` on `examples/benchmark-conformance` -> `record-receipt` -> `run` with `--cli-receipt` and `--samples 100` -> `validate --require-final`).

---

## 4. Verification Status & Unrun Gates

### Run & Verified in This Review
- `node --test --test-concurrency=1 tools/benchmarks/tests/validator_negative.test.mjs tools/benchmarks/tests/harness_protocol_e2e.test.mjs` — **17/17 passing** (including single headless Chromium CDP E2E, strict resume identity, cache policy distinction, CLI receipt enforcement, vacuous probe rejection, synthetic IME honesty, native target fail-closed, symlink/overlap hazards, real `build-manifest.json` parser, conformance fixture mutators, and process-tree kill).
- Regenerated and validated `tools/benchmarks/fixtures/protocol-smoke-output/` (passes smoke `validate`, fails `validate --require-final` as required, stamped `NOT Lakeport timings`).

### Unrun Gates (Explicitly Pending)
1. **Compiling & running `examples/benchmark-conformance` with current receipt-bound `lakeport` CLI** (`lakeport check`, `lakeport build web`, `lakeport dev`) — intentionally not run while build owner `587a9eec` holds active build ownership.
2. **Real Lakeport `n >= 100` benchmark matrix (`cold-project`, `cold-all-isolated`, `warm-shared`, `warm-project`)** against a receipt-bound current `lakeport` binary passing `validate --require-final`.
3. **Physical display scanout measurement** (GPU/photodiode presentation timestamps vs headless Chromium double-rAF compositor-commit proxy).
4. **Physical OS / hardware IME measurement** (native OS IME vs synthetic CDP DOM `CompositionEvent`/`InputEvent`).
5. **Native target HMR/render harness** (`linux`/`macos`/`windows`/`android`/`ios` — currently fail closed for browser classes).
6. **Optional CLI per-phase telemetry emission** (`/_lakeport/bench-telemetry` / `boot.mjs` HMR phase hook) if full per-phase server/client breakdown is desired beyond end-to-end `save -> frame` + build-manifest timings.
