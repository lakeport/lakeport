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
> - Harness completion is **not** Lakeport measurement completion.
> - Runs executed against `tools/benchmarks/fixtures/mock-lakeport-cli.mjs` are explicitly stamped `evidenceClass: "protocol-fixture-NOT-lakeport-timings"` (`isLakeportTiming: false`) and are **NOT Lakeport timings**.
> - Real Lakeport runs **require** a replayable CLI build receipt (`--cli-receipt`) generated via `record-receipt` linking live binary SHA-256 + byte size, source commit SHA, toolchain/compiler, and build command/output. Its trust boundary is explicitly declared `kind: "replayable-local-build-receipt"`, `cryptographicallySigned: false` (it is **not** a cryptographically signed provenance attestation such as SLSA/Sigstore).
> - Native targets (`linux`, `macos`, `windows`, `android`, `ios`) fail closed if browser edit-to-render/lifecycle classes are requested; the harness never silently falls back to web.

## Layout

- `run-benchmark.mjs` — CLI entrypoint (`record-receipt`, `run`, `validate`, `summarize`).
- `lib/schema.mjs` — schema `lakeport-benchmark-run/2`, receipt schema `lakeport-cli-build-receipt/1`, canonical 11 phases (`save`, `detect`, `analyze`, `check`, `compile`, `link`, `transfer`, `instantiate`, `migrate`, `publish`, `frame`), cache policies, reload classifications, presentation semantics, synthetic IME semantics, and trust-boundary enums.
- `lib/resources.mjs` — disk-backed path enforcement (rejects `/dev/shm`), host `/proc/meminfo` + cgroup v2 headroom probe (`>= 16 GiB`), `df` disk check, bounded jobs cap (`1..4`), process-tree peak RSS (`/proc/<pid>/status`), process-tree teardown (`killProcessTree`), and artifact/disk byte counters.
- `lib/cdp.mjs` — Node 22 built-in `WebSocket` CDP client launching at most ONE headless Chromium instance (`detached: true`, process-tree cleanup on startup error/close) with disk-backed `--user-data-dir`, short disk-backed `TMPDIR` (avoiding Linux 108-byte `AF_UNIX` `SingletonSocket` truncation), `--disable-dev-shm-usage`, 9-ping monotonic clock calibration, MutationObserver DOM marker tracking, and double-`requestAnimationFrame` compositor-commit observation.
- `lib/edits.mjs` — config-aware file discovery (`lakefile.toml` / `lakeport.json`), class-mixed deterministic `mulberry32` seeded edit mutators with guaranteed non-empty distinct mutations, and durable `fsync` writes.
- `lib/workspace.mjs` — disjoint path-overlap guard (`assertDisjointWorkspacePaths`), symlink-safe source-tree hashing & disposable copying (fails closed on escaping symlinks), replayable CLI build receipt creator/validator (`createCliBuildReceipt`, `validateCliBuildReceipt`, `verifyCliBinding`), toolchain manifest hashing, and env-sanitized cache-policy builder (`buildChildEnv` strips inherited `LAKEPORT_*` cache overrides).
- `lib/stats.mjs` — exact R-7 linear and nearest-rank percentile computation (`p50`, `p95`, `p99`, `min`, `max`, `mean`, `n`, `rawSamplesMs`).
- `lib/validator.mjs` — validates CLI build receipts & trust boundaries, clock calibration/uncertainty ceiling (`<= 50ms`) & phase-sum sanity, all 11 canonical phases, honest presentation & synthetic IME semantics, non-vacuous `retentionEvidence` (rejects `BODY`, null selection, `scrollTop === 0`, missing evidence), reload classification, cold-cache violations, censored/hidden failed samples, summary-vs-raw consistency, synthetic backfill rejection, native target fail-closed, and final `n >= 100` completeness.
- `lib/runner.mjs` — durable JSONL matrix runner with `SIGINT`/`SIGTERM` process-tree cleanup, real CLI `build-manifest.json` parser (`phase_timings`, `pruned_obsolete_artifacts`, `phases.object_cache` object), real `window.__LAKEPORT__` + MCP `get_errors` support, strict `--resume` identity lock, and summary builder.
- `fixtures/` — bounded self-contained protocol fixture (`mock-lakeport-cli.mjs`, `fixture-browser-runtime.mjs`, `sample-app/`, `toolchain-manifest.json`, `protocol-smoke-output/`), stamped `PROTOCOL_FIXTURE_NOT_LAKEPORT`.
- `tests/` — unit/negative validator checks (`validator_negative.test.mjs`) and real single headless Chromium loopback E2E + cache-policy + resume + process-tree cleanup checks (`harness_protocol_e2e.test.mjs`).

## Running Harness Tests

```bash
node --test --test-concurrency=1 \
  tools/benchmarks/tests/validator_negative.test.mjs \
  tools/benchmarks/tests/harness_protocol_e2e.test.mjs
```

## Cache Policies (Sanitized Child Env; Never Clears Shared Caches)

`buildChildEnv` strips inherited `LAKEPORT_NO_SHARED_LEAN_CACHE`, `LAKEPORT_NO_SHARED_OBJ_CACHE`, `LAKEPORT_RUNTIME_CACHE_DIR`, `LAKEPORT_TASK_DIR`, `LAKEPORT_LEAN_JOBS`, and `EM_CACHE` before applying the selected policy, and leaves `XDG_CACHE_HOME` intact so compile locks (`/home/ubuntu/.cache/lakeport/locks/*`) are never disrupted.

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

## Exact Next Invocations for Real Lakeport Measurement Owner

Do **not** point `--cli` at an older installed binary (e.g., `/home/ubuntu/.local/bin/lakeport` from an earlier commit). Once the current CLI binary is built cleanly from `HEAD`:

```bash
SRC_SHA="$(git rev-parse HEAD)"
CLI_BIN="/path/to/freshly-built/lakeport"
RECEIPT="/home/ubuntu/.cache/lakeport/tasks/lakeport-bench-runs/${SRC_SHA}-cli-receipt.json"
TASK_DIR="/home/ubuntu/.cache/lakeport/tasks/lakeport-bench-work"

# 0. Compile & verify the real conformance fixture first (unrun gate from review lane)
"$CLI_BIN" check examples/benchmark-conformance
"$CLI_BIN" build web examples/benchmark-conformance

# 1. Record replayable local CLI build receipt (unsigned; explicit trust boundary)
node tools/benchmarks/run-benchmark.mjs record-receipt \
  --cli "$CLI_BIN" \
  --source-sha "$SRC_SHA" \
  --toolchain-manifest .lakeport/toolchain.json \
  --compiler "lean 4.35.0 + emcc 3.1.44" \
  --build-cmd "<exact command used to build $CLI_BIN>" \
  --build-log /path/to/cli-build.log \
  --out "$RECEIPT"

# 2. Full cold-project + edit-to-render p50/p95 matrix on examples/benchmark-conformance (n=100)
node tools/benchmarks/run-benchmark.mjs run \
  --cli "$CLI_BIN" \
  --cli-receipt "$RECEIPT" \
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

# 3. Resume if interrupted (strictly checks CLI/receipt/project/seed/policy identity; zero synthetic backfill)
node tools/benchmarks/run-benchmark.mjs run \
  --cli "$CLI_BIN" \
  --cli-receipt "$RECEIPT" \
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

# 4. Separate build-only cache-policy sweeps (cold-all-isolated, warm-shared, warm-project)
for POLICY in cold-all-isolated warm-shared warm-project; do
  CLS="cold_build,warm_build"
  [ "$POLICY" = "warm-shared" ] && CLS="warm_build"
  [ "$POLICY" = "warm-project" ] && CLS="warm_build"
  node tools/benchmarks/run-benchmark.mjs run \
    --cli "$CLI_BIN" \
    --cli-receipt "$RECEIPT" \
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

# 5. Enforce final completeness, non-vacuous retention, receipt & provenance gate
node tools/benchmarks/run-benchmark.mjs validate \
  "/home/ubuntu/.cache/lakeport/tasks/lakeport-bench-runs/${SRC_SHA}-cold-project" \
  --require-final
```
