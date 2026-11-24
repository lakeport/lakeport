# Lakeport Build & Edit-to-Render Benchmark Harness

Durable, resumable, zero-dependency (Node 22 + max ONE headless Chromium via CDP) benchmark harness for measuring:

1. **Cold and warm builds** (`cold_build`, `warm_build`) with explicit, non-destructive cache-policy isolation (shared host caches are never deleted).
2. **Edit-to-render latency (`p50` / `p95`, plus `min` / `max` / `mean` / raw samples)** across:
   - `edit_css` — CSS stylesheet edit (`live_hmr_css`)
   - `edit_view_lp` — `.lp` view template edit (`live_hmr_wasm`)
   - `edit_lean_logic_proof` — Lean domain logic + kernel-checked proof edit (`live_hmr_wasm`)
   - `edit_target_specific` — target/build configuration edit (`[lakeport.web] title` + marker, explicitly classified `target_restart_full_reload` vs live HMR)
3. **Non-vacuous interactive retention & failure/deferral lifecycle gates**:
   - `stateRetained`, `focusRetained`, `selectionRetained` (`start`/`end`/`direction`), `scrollRetained` (`scrollTop`/`scrollLeft`), `imePolicyVerified`, `effectsReconciled` (`staleEffectCallbacks === 0`), backed by a mandatory raw `retentionEvidence` snapshot on every sample.
   - `edit_failure_retains_gen` — genuine failing Lean proof (`def benchStepDelta : Nat := 0` + `theorem benchStepDelta_pos : benchStepDelta > 0 := by decide`, NOT warning-only `sorry`) fails check/compile, records rejected activation separately, and measures focus/selection/scroll/state retention + responsiveness on the old checked generation.
   - `edit_slow_proof_retains_gen` — genuine bounded kernel-checked Lean reduction proof (`benchSlowProofAcc` + `rfl`, plus mock fixture delay marker) keeps the old checked generation live and responsive with zero unproved intermediate activation, then swaps cleanly once checking succeeds.
   - `composition_defer_supersede` — synthetic CDP DOM `CompositionEvent`/`InputEvent` deferral & supersession (candidate A never activates; candidate B activates on `compositionend`). Explicitly tagged `isPhysicalOsIme: false` — never presented as physical OS/hardware IME evidence.

> **Important Epistemic & Trust-Boundary Status:**
> - Harness completion is **not** Lakeport final measurement completion.
> - The [initial fixture readiness](../../docs/implementation/benchmark-fixture-readiness.md) remains historical. Later [web smoke](../../docs/implementation/web-wasm-browser-hmr-reacceptance.md) and [current-221 SDK acceptance](../../docs/implementation/renderer-indexed-base-diff-replay-and-sdk-acceptance.md) compile the real app and exercise HMR/IME; the smoke uses `n=2` and manual/drift provenance and is explicitly non-final. Final `n >= 100` Lakeport timings remain **UNRUN**, pending the combined current-source CLI acceptance and renderer stack repair/rebuilt SDK before source freeze. Prior observed CLI receipts retain their original source identities.
> - Runs executed against `tools/benchmarks/fixtures/mock-lakeport-cli.mjs` are explicitly stamped `evidenceClass: "protocol-fixture-NOT-lakeport-timings"` (`isLakeportTiming: false`) and are **NOT Lakeport timings**.
> - Real Lakeport runs **require** a v2 CLI build receipt (`schemaVersion: "lakeport-cli-build-receipt/2"`) via `--cli-receipt`.
> - **`--require-final` admits ONLY observed build capture receipts** (`captureMode: "observed-build-capture"`, `trustBoundary.kind: "observed-local-build-receipt"`, `eligibleForFinal: true`, `runtimeAssetsDrift: false`) produced by `capture-build`, which actually executes structured `argv` (`shell: false`), hashes declared CLI source inputs and runtime assets (`packages/lakeport-cli/web-runtime`, `packages/lakeport-web/host`) before & after, hashes compiler executables + toolchain manifest, captures stdout/stderr/combined logs, and hashes the declared output binary.
> - Post-hoc manual receipts created via `record-receipt` are explicitly stamped `captureMode: "operator-asserted-manual"` (`trustBoundary.kind: "operator-asserted-local-receipt"`, `eligibleForFinal: false`) and are **always rejected** by `--require-final` (and by `--require-observed-receipt`). An unsigned operator statement is never silently promoted to observed build provenance.
> - Legacy `lakeport-cli-build-receipt/1` receipts fail closed with an actionable migration diagnostic instructing operators to re-capture via `capture-build`.
> - **Explicit local trust boundary (`cryptographicallySigned: false`):** Local unsigned JSON receipts verify accidental-drift guards (live binary SHA-256/size match, observed exit 0, log digests, repo HEAD & input closure stability, runtime-asset digest binding, toolchain manifest & compiler executable hashes, and mid-run binary/asset/manifest immutability). They explicitly rely on trusted local OS/kernel/filesystem, trusted build recipe & input-closure completeness, trusted compilers/linkers, and an honest local host operator. They are **not** cryptographically signed attestations (e.g. SLSA/Sigstore), cannot prevent a host operator with write access from forging unsigned JSON, and source SHA identity does **not** prove compiler semantics, bit-for-bit reproducibility, or Lean formal verification of the CLI executable.
> - Native targets (`linux`, `macos`, `windows`, `android`, `ios`) fail closed if browser edit-to-render/lifecycle classes are requested; the harness never silently falls back to web.

## Layout

- `run-benchmark.mjs` — CLI entrypoint (`capture-build`, `record-receipt`, `run`, `validate`, `summarize`).
- `lib/schema.mjs` — schema `lakeport-benchmark-run/2`, receipt schema `lakeport-cli-build-receipt/2` (plus legacy v1 migration list), `RECEIPT_CAPTURE_MODES`, `SOURCE_BINDING_MODES`, `RUNTIME_ASSET_BINDING_MODES`, `DEFAULT_RUNTIME_ASSET_INPUT_PATHS`, `KNOWN_CLI_BUILD_RECIPES` (`lakeport-cli-sh`, `lakeport-cli-ps1`), canonical 11 phases (`save`, `detect`, `analyze`, `check`, `compile`, `link`, `transfer`, `instantiate`, `migrate`, `publish`, `frame`), cache policies, reload classifications, presentation semantics, synthetic IME semantics, and trust-boundary enums.
- `lib/provenance.mjs` — observed structured-`argv` build runner (`captureCliBuild`, `shell: false`, zero shell interpolation), sanitized git inspection (`inspectGitState`), symlink-safe CLI input-closure & runtime-asset hashing (`hashInputClosure`, `computeSourceInputsSnapshot`, `computeRuntimeAssetsSnapshot`), compiler executable probing (`probeToolchainCompilers`), fail-closed build log importer (`importBuildLog`), explicit trust-boundary builder (`buildTrustBoundary`), manual post-hoc receipt creator (`createCliBuildReceipt`, requiring explicit integer `exitCode` & boolean `sourceTreeDirty`), strict v2 validator (`validateCliBuildReceipt`), and read-only (`0o555`) immutable bound CLI snapshot (`createImmutableBoundCliCopy`, preferring `<selectedRepoDir>/packages/lakeport-cli` for `LAKEPORT_CLI_DIR`) & mid-run revalidation (`verifyBoundCliIntegrity`).
- `lib/resources.mjs` — disk-backed path enforcement (rejects `/dev/shm`), host `/proc/meminfo` + strict cgroup v2 `memory.max - memory.current` headroom probe (`>= 16 GiB`), `df` disk check, bounded jobs cap (`1..4`), process-tree peak RSS (`/proc/<pid>/status`), process-tree teardown (`killProcessTree`), and artifact/disk byte counters.
- `lib/cdp.mjs` — Node 22 built-in `WebSocket` CDP client launching at most ONE headless Chromium instance (`detached: true`, process-tree cleanup on startup error/close) with disk-backed `--user-data-dir`, short disk-backed `TMPDIR` (avoiding Linux 108-byte `AF_UNIX` `SingletonSocket` truncation), `--disable-dev-shm-usage`, 9-ping monotonic clock calibration, MutationObserver DOM marker tracking, and double-`requestAnimationFrame` compositor-commit observation.
- `lib/edits.mjs` — config-aware file discovery (`lakefile.toml` / `lakeport.json`), class-mixed deterministic `mulberry32` seeded edit mutators with guaranteed non-empty distinct mutations, and durable `fsync` writes.
- `lib/workspace.mjs` — disjoint path-overlap guard (`assertDisjointWorkspacePaths`), symlink-safe source-tree hashing & disposable copying (fails closed on escaping symlinks), CLI receipt & live-repo binding verification (`verifyCliBinding`, supporting exact-commit, verified `exact-input-closure-reuse`, and explicit non-final `--allow-runtime-asset-drift`), explicit execution binding (`resolveExecutionBinding` pinning `LAKEPORT_REPO`, `LAKEPORT_CLI_DIR`, and `LAKEPORT_TOOLCHAIN_CONFIG`), toolchain manifest hashing, and env-sanitized cache-policy builder (`buildChildEnv` strips hostile ambient `LAKEPORT_*` / `EMCC_CORES` / `EMSDK` overrides and honors per-repeat `isolatedCacheDir` while preserving `XDG_CACHE_HOME`).
- `lib/stats.mjs` — exact R-7 linear and nearest-rank percentile computation (`p50`, `p95`, `p99`, `min`, `max`, `mean`, `n`, `rawSamplesMs`).
- `lib/validator.mjs` — validates v2 CLI build receipts, observed-capture `--require-final` admission, `exact-input-closure-reuse` & runtime-asset drift admission/rejection, `manifest.executionBinding`, `manifest.cliIntegrity` (rejecting mid-run CLI binary, runtime-asset, or toolchain-manifest tampering), trust boundaries, legacy v1 migration diagnostics, clock calibration/uncertainty ceiling (`<= 50ms`) & phase-sum sanity, all 11 canonical phases, honest presentation & synthetic IME semantics, non-vacuous `retentionEvidence` (rejects `BODY`, null selection, `scrollTop === 0`, missing evidence), reload classification, cold-cache violations, censored/hidden failed samples, summary-vs-raw consistency, synthetic backfill rejection, native target fail-closed, and final `n >= 100` completeness.
- `lib/runner.mjs` — durable JSONL matrix runner with `SIGINT`/`SIGTERM` process-tree cleanup, read-only (`0o555`) immutable bound CLI snapshot with explicit `LAKEPORT_REPO`/`LAKEPORT_CLI_DIR`/`LAKEPORT_TOOLCHAIN_CONFIG`/`EMCC_CORES` binding + repeated mid-run & post-run CLI/runtime-asset/toolchain-manifest integrity revalidation, real CLI `build-manifest.json` parser (`phase_timings`, `pruned_obsolete_artifacts`, `phases.object_cache` object), real `window.__LAKEPORT__` + `dom-renderer.mjs` input-event sync + MCP `get_errors` support, strict `--resume` identity lock, and summary builder.
- `fixtures/` — bounded self-contained protocol fixture (`mock-lakeport-cli.mjs`, `fixture-browser-runtime.mjs`, `sample-app/`, `toolchain-manifest.json`, `protocol-smoke-output/`), stamped `PROTOCOL_FIXTURE_NOT_LAKEPORT`.
- `tests/` — unit/negative validator checks (`validator_negative.test.mjs`), observed provenance capture, execution-binding, hostile ambient env, & runtime-asset drift tests (`provenance_capture.test.mjs`), and real single headless Chromium loopback E2E + cache-policy + resume + process-tree cleanup checks (`harness_protocol_e2e.test.mjs`).

## Running Harness Tests

Lightweight pure-Node protocol & provenance checks (zero Lean/emcc/Chromium):

```bash
node --test --test-concurrency=1 \
  tools/benchmarks/tests/validator_negative.test.mjs \
  tools/benchmarks/tests/provenance_capture.test.mjs
```

Full harness suite including headless Chromium protocol E2E (still protocol fixture only — NOT Lakeport timings):

```bash
node --test --test-concurrency=1 \
  tools/benchmarks/tests/validator_negative.test.mjs \
  tools/benchmarks/tests/provenance_capture.test.mjs \
  tools/benchmarks/tests/harness_protocol_e2e.test.mjs
```

## Observed Build Capture vs Manual Receipts, Input-Closure Reuse & Runtime-Asset Binding

- **Observed build capture (`capture-build`):** Launches a structured `argv` (`shell: false`, via `--recipe lakeport-cli-sh|lakeport-cli-ps1`, `--build-argv '[...]'`, or `-- <cmd> [args...]`; shell-string `--build-cmd` is rejected). Records:
  - actual `sourceRoot`, git `HEAD`, dirty files, declared CLI input closure SHA-256, and runtime assets SHA-256 (`packages/lakeport-cli/web-runtime`, `packages/lakeport-web/host`) **before and after** the build (`changedDuringBuild` must be `false` for both),
  - start/end timestamps, duration, exact exit code, signal/timeout/spawn errors, and SHA-256 digests of `stdout.log`, `stderr.log`, and `combined.log`,
  - output binary snapshot before and after (`outputBefore` / `outputAfter`), plus `--version` probe,
  - `--toolchain-manifest` SHA-256 (mandatory when expected or in final mode — `manifestSha256: null` fails closed) and hashed compiler executable identities (`toolchain.compilerExecutables` via `--compiler-bin role=/path` or manifest executable paths).
- **Incremental builds supported:** An exit-0 incremental build that returns an identical binary digest (`outputDigestChanged: false`) is accepted when declared inputs and toolchain are unchanged; timestamp freshness or a changed binary digest is **not** treated as universal proof of build correctness.
- **Exact CLI input-closure reuse & runtime-asset binding (`--repo-dir . --allow-input-closure-reuse [--allow-runtime-asset-drift]`):** Distinguishes the compiled CLI implementation input closure (`packages/lakeport-cli/build.sh`, `packages/lakeport-cli/c`, `packages/lakeport-cli/src`) from runtime assets consumed at app-build/dev time (`packages/lakeport-cli/web-runtime`, `packages/lakeport-web/host`) and unrelated docs/fixture commits:
  - When live `HEAD === B` differs from receipt `sourceSha === A`, passing `--repo-dir . --allow-input-closure-reuse` verifies that the live CLI input closure is clean and SHA-256 matches identically while preserving `cliSourceSha: A` (never relabeling `receipt.sourceSha`).
  - If runtime assets under `--repo-dir` also changed between `A` and `B`, default execution **fails closed** (`runtime assets digest mismatch`). Passing `--allow-runtime-asset-drift` admits the run strictly for **non-final diagnostic bootstrap** (`runtimeAssetBindingMode: "explicit-drift-diagnostic"`, `runtimeAssetsDrift: true`, `trustBoundary.eligibleForFinal: false`) and is **always rejected** by `--require-final`.
- **Immutable bound CLI copy, explicit execution binding & mid-run integrity:** During `run`, real Lakeport runs copy `--cli` to a read-only (`0o555`) snapshot inside `--task-dir/bound-cli/...`, strip hostile ambient `LAKEPORT_REPO`/`LAKEPORT_CLI_DIR`/`LAKEPORT_TOOLCHAIN_CONFIG`/`EMCC_CORES`/`Toolchain.lean` override env vars, explicitly bind `LAKEPORT_REPO=<selectedRepoDir>`, `LAKEPORT_CLI_DIR=<selectedRepoDir>/packages/lakeport-cli` (preventing fallback to an older CLI binary's sibling `web-runtime`), `LAKEPORT_TOOLCHAIN_CONFIG=<toolchainManifestPath>`, and `EMCC_CORES=<maxJobs>`, and revalidate the CLI binary, runtime assets, and toolchain manifest before execution, before each build/warmup repeat, before `dev` launch, and post-run.
- **Manual post-hoc receipts (`record-receipt`):** Retained only for non-final local diagnostics/smoke binding. Requires explicit `--exit-code <int>` (no implicit `0`), structured `argv` (no `--build-cmd` shell string), real git `HEAD` matching `--source-sha` at `--repo-dir`, explicit `--input-path` or `--recipe`, and verified existing `--build-log` (or explicit `--build-output`, never a fabricated default). Always stamped `captureMode: "operator-asserted-manual"` and rejected by `--require-final`.

## Cache Policies (Sanitized Child Env; Never Clears Shared Caches)

`buildChildEnv` strips hostile ambient `LAKEPORT_REPO`, `LAKEPORT_CLI_DIR`, `LAKEPORT_TOOLCHAIN_CONFIG`, `LAKEPORT_NO_SHARED_LEAN_CACHE`, `LAKEPORT_NO_SHARED_OBJ_CACHE`, `LAKEPORT_RUNTIME_CACHE_DIR`, `LAKEPORT_TASK_DIR`, `LAKEPORT_LEAN_JOBS`, `EM_CACHE`, `EMCC_CORES`, `EMSDK`, and `Toolchain.lean` override vars (`LAKEPORT_S3_TASK_CACHE`, `LAKEPORT_S3B_TASK_CACHE`, `LAKEPORT_OLEAN_BASE_SOURCE`, `LAKEPORT_CLOSURE_RELEASE_DIR`, `LAKEPORT_CLOSURE_ARCHIVE`, `LAKEPORT_STD_ARCHIVE`, `LAKEPORT_WEBRT_DIR`, `LAKEPORT_LEAN_TC_DIR`, `LAKEPORT_EMSDK_DIR`, `LAKEPORT_EM_CACHE_SOURCE`) before applying the selected policy and explicit execution binding, while leaving `XDG_CACHE_HOME` intact so compile locks (`/home/ubuntu/.cache/lakeport/locks/*`) are never disrupted.

| Policy | Semantics | Effective Isolation |
|---|---|---|
| `cold-project` | Fresh disposable project copy per repeat with empty project `.lakeport/` & `dist/` AND shared Lean/object caches disabled so every cold repeat compiles project modules/objects fresh; shared host caches remain untouched (never cleared). | `LAKEPORT_NO_SHARED_LEAN_CACHE=1`, `LAKEPORT_NO_SHARED_OBJ_CACHE=1` |
| `cold-all-isolated` | Fresh disposable project copy per repeat with shared Lean/object caches disabled AND fresh per-repeat isolated `LAKEPORT_RUNTIME_CACHE_DIR` + `LAKEPORT_TASK_DIR` under `--task-dir` (deleted after each repeat). Note: `WasmCache.ensureWarmEmCache` may still seed prebuilt Emscripten sysroot archives from the installed SDK while zero project `.olean`/`.c`/`.o` artifacts are reused. | `LAKEPORT_NO_SHARED_LEAN_CACHE=1`, `LAKEPORT_NO_SHARED_OBJ_CACHE=1`, per-repeat `LAKEPORT_RUNTIME_CACHE_DIR` |
| `warm-project` | Persistent disposable project copy pre-warmed by an explicit unmeasured build first; measured `warm_build` repeats reuse both project `.lakeport/` and untouched shared caches. | Sanitized env, shared caches enabled, persistent copy |
| `warm-shared` | Explicit unmeasured warmup populates shared caches on a separate disposable copy (then deleted); each measured `warm_build` repeat runs on a **fresh** disposable project copy (empty project `.lakeport/` & `dist/`) with shared caches enabled and untouched. | Sanitized env, shared caches enabled, fresh copy per repeat |

## Presentation & IME Semantics

- SSE receipt and DOM mutation are **never** accepted as presentation; `validator.mjs` fails closed if `frame.source` claims `sse` or `dom-mutation`, or if `presentation.isPhysicalDisplayScanout !== false`.
- The browser observer awaits stylesheet/DOM update followed by two consecutive `requestAnimationFrame` callbacks (`double-rAF`) and re-verifies rendered styles/DOM text after `rAF2`. This is an explicit **headless Chromium compositor-commit upper-bound proxy**, NOT physical display scanout.
- `composition_defer_supersede` dispatches synthetic DOM `CompositionEvent`/`InputEvent` over CDP and is stamped `imeInputMethod: "synthetic-cdp-dom-composition-events"`, `isPhysicalOsIme: false`.
- Real `lakeport dev` (`DevServer.lean:721`) currently hardcodes `250ms` file-watcher polling and ignores `LAKEPORT_BENCH_POLL_MS`; real CLI runs enforce `--poll-ms 250` so reported poll granularity matches reality.

## Exact Next Invocations for CLI Acceptance Owner & Measurement Owner

Preserve the current pinned stable toolchain (**Lean `4.35.0` + `emcc 3.1.44`**; do not auto-upgrade). Do **not** point `--cli` at an older installed binary from an earlier commit without a verified v2 observed build receipt.

### A. CLI Acceptance Owner — Observed Build Capture

Run `capture-build` directly around the real CLI build recipe (`packages/lakeport-cli/build.sh` on Linux/macOS or `lakeport-cli-ps1` on Windows) so the harness observes execution and writes a `--require-final`-eligible v2 receipt:

```bash
SRC_SHA="$(git rev-parse HEAD)"
RECEIPT="/home/ubuntu/.cache/lakeport/tasks/lakeport-bench-runs/${SRC_SHA}-cli-receipt.json"
CAPTURE_TASK_DIR="/home/ubuntu/.cache/lakeport/tasks/lakeport-cli-build-capture"

node tools/benchmarks/run-benchmark.mjs capture-build \
  --repo-dir . \
  --recipe lakeport-cli-sh \
  --source-sha "$SRC_SHA" \
  --toolchain-manifest .lakeport/toolchain.json \
  --compiler-bin "lean=$(command -v lean)" \
  --compiler-bin "leanc=$(command -v leanc)" \
  --compiler-bin "emcc=$(command -v emcc)" \
  --compiler "lean 4.35.0 + emcc 3.1.44" \
  --task-dir "$CAPTURE_TASK_DIR" \
  --out "$RECEIPT"
```

### B. Real Lakeport Measurement Owner — Conformance Gate & Matrix Runs

```bash
SRC_SHA="$(git rev-parse HEAD)"
CLI_BIN="packages/lakeport-cli/bin/lakeport"
RECEIPT="/home/ubuntu/.cache/lakeport/tasks/lakeport-bench-runs/<captured-sha>-cli-receipt.json"
TASK_DIR="/home/ubuntu/.cache/lakeport/tasks/lakeport-bench-work"

# 0. Compile & verify the real conformance fixture first (still UNCOMPILED / unrun gate)
"$CLI_BIN" check examples/benchmark-conformance
"$CLI_BIN" build web examples/benchmark-conformance

# 1. Full cold-project + edit-to-render p50/p95 matrix on examples/benchmark-conformance (n=100)
#    Add --allow-input-closure-reuse ONLY if HEAD has unrelated docs/fixture commits and identical CLI inputs.
node tools/benchmarks/run-benchmark.mjs run \
  --cli "$CLI_BIN" \
  --cli-receipt "$RECEIPT" \
  --repo-dir . \
  --require-observed-receipt \
  --project examples/benchmark-conformance \
  --source-sha "$SRC_SHA" \
  --toolchain-manifest .lakeport/toolchain.json \
  --cache-policy cold-project \
  --target web \
  --profile dev \
  --samples 100 \
  --build-repeats 5 \
  --seed 20261122 \
  --poll-ms 250 \
  --max-jobs 4 \
  --min-mem-gib 16 \
  --task-dir "$TASK_DIR" \
  --out "/home/ubuntu/.cache/lakeport/tasks/lakeport-bench-runs/${SRC_SHA}-cold-project"

# 2. Resume if interrupted (strictly checks CLI/receipt/project/seed/policy identity; zero synthetic backfill)
node tools/benchmarks/run-benchmark.mjs run \
  --cli "$CLI_BIN" \
  --cli-receipt "$RECEIPT" \
  --repo-dir . \
  --require-observed-receipt \
  --project examples/benchmark-conformance \
  --source-sha "$SRC_SHA" \
  --toolchain-manifest .lakeport/toolchain.json \
  --cache-policy cold-project \
  --target web \
  --profile dev \
  --samples 100 \
  --build-repeats 5 \
  --seed 20261122 \
  --poll-ms 250 \
  --max-jobs 4 \
  --min-mem-gib 16 \
  --resume \
  --task-dir "$TASK_DIR" \
  --out "/home/ubuntu/.cache/lakeport/tasks/lakeport-bench-runs/${SRC_SHA}-cold-project"

# 3. Separate build-only cache-policy sweeps (cold-all-isolated, warm-shared, warm-project)
for POLICY in cold-all-isolated warm-shared warm-project; do
  CLS="cold_build,warm_build"
  [ "$POLICY" = "warm-shared" ] && CLS="warm_build"
  [ "$POLICY" = "warm-project" ] && CLS="warm_build"
  node tools/benchmarks/run-benchmark.mjs run \
    --cli "$CLI_BIN" \
    --cli-receipt "$RECEIPT" \
    --repo-dir . \
    --require-observed-receipt \
    --project examples/benchmark-conformance \
    --source-sha "$SRC_SHA" \
    --toolchain-manifest .lakeport/toolchain.json \
    --cache-policy "$POLICY" \
    --classes "$CLS" \
    --build-repeats 5 \
    --max-jobs 4 \
    --min-mem-gib 16 \
    --task-dir "$TASK_DIR" \
    --out "/home/ubuntu/.cache/lakeport/tasks/lakeport-bench-runs/${SRC_SHA}-${POLICY}"
done

# 4. Enforce final completeness, non-vacuous retention, observed v2 receipt & CLI integrity gate
node tools/benchmarks/run-benchmark.mjs validate \
  "/home/ubuntu/.cache/lakeport/tasks/lakeport-bench-runs/${SRC_SHA}-cold-project" \
  --require-final
```

### Sample-set admission

Validation requires a nonempty, unique list of supported requested classes,
nonnegative integer manifest counts and positive integer validation minima.
Every raw record must belong to a requested class; class-local sample indices
must be nonnegative safe integers contiguous from zero. Unknown or unrequested
classes cannot hide failed samples outside completeness/censoring checks. An
`ok` build requires both `exitCode: 0` and `timedOut: false`, in addition to
clock/resource/cache checks. These rules apply to diagnostic and final runs;
`--require-final` additionally enforces observed provenance and sample minima.
These structural checks are unsigned local-data validation, not proof that a
sample was observed or that recorded command outcomes are authentic.

### Retained emitter comparison statistics

`python3 tools/benchmarks/summarize-renderer-compare.py <raw-stdout> --samples 100
--output <new-task-summary.json>` validates the exact workload inventory, arrays,
checksums, original upper-middle medians and terminal marker using the existing
stress runner. It reports nearest-rank empirical p50/p95, preserves every sample,
records zero quantization and first/second-half medians, and refuses to overwrite
raw or existing evidence. Store output in a disk-backed task directory. This
summary is always diagnostic: fixed prior-first order, one warmup and one process
do not establish final performance admission merely by reaching 100 observations.
See the [Windows Node run](../../docs/implementation/renderer-compare-windows-100.md).

### Actual emitted split startup cost

Use `python3 -B tools/benchmarks/run-split-startup-cost.py --reference <web-dist>
--split <web-dist> --out <new-disk-task-dir> --browser <chromium> --samples 100`.
The parent output directory must exist. It enforces the 10 GiB disk/16 GiB
memory floors and 3072 MiB owned-process RSS cap. The Node harness compares
unchanged emitted `/motion/` pages, matched original Lean Wasm/runtime bytes,
actual ready-session canonical trees and hit-tested CDP input. New HTTP-cache
contexts and second-navigation warm samples are counterbalanced; browser/OS
caches remain warm/shared. Metrics and raw samples are descriptive, with no
arbitrary speed threshold or progressive speedup claim. See the
[retained baseline and compression finding](../../docs/implementation/split-startup-cost-baseline.md).
