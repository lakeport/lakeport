# Lakeport Build & Edit-to-Render Benchmark Harness

Durable, resumable, zero-dependency (Node 22 + single headless Chromium via CDP) benchmark harness for measuring:

1. **Cold and warm builds** (`cold_build`, `warm_build`) with explicit cache-policy semantics and no shared-cache deletion.
2. **Edit-to-render latency (`p50` / `p95`, plus `min` / `max` / `mean` / raw samples)** across:
   - `edit_css` — CSS stylesheet edit (`live_hmr_css`)
   - `edit_view_lp` — `.lp` view template edit (`live_hmr_wasm`)
   - `edit_lean_logic_proof` — Lean logic + proof edit (`live_hmr_wasm`)
   - `edit_target_specific` — target/build configuration edit (explicitly classified `target_restart_full_reload` vs live HMR)
3. **Interactive retention & failure/deferral lifecycle gates**:
   - `stateRetained`, `focusRetained`, `selectionRetained` (`start`/`end`/`direction`), `scrollRetained` (`scrollTop`/`scrollLeft`), `imePolicyVerified`, `effectsReconciled` (`staleEffectCallbacks === 0`).
   - `edit_failure_retains_gen` — broken Lean/proof edit fails check/compile, records rejected activation separately, and proves the old checked generation stays live and responsive.
   - `edit_slow_proof_retains_gen` — slow proof check keeps old checked generation live and responsive with zero unproved intermediate activation, then swaps cleanly after checking succeeds.
   - `composition_defer_supersede` — active IME composition defers HMR, supersedes candidate A with candidate B (candidate A never activates), and activates candidate B on `compositionend`.

> **Important Epistemic Status:**
> Harness completion is **not** Lakeport measurement completion.
> Runs executed against `tools/benchmarks/fixtures/mock-lakeport-cli.mjs` are explicitly stamped `evidenceClass: "protocol-fixture-NOT-lakeport-timings"` (`isLakeportTiming: false`) and are **NOT Lakeport timings**. The `--require-final` validator rejects any non-Lakeport protocol fixture run and any edit class with `n < 100`.

## Layout

- `run-benchmark.mjs` — CLI entrypoint (`run`, `validate`, `summarize`).
- `lib/schema.mjs` — canonical 11 phases (`save`, `detect`, `analyze`, `check`, `compile`, `link`, `transfer`, `instantiate`, `migrate`, `publish`, `frame`), cache policies, reload classifications, presentation semantics, evidence classes.
- `lib/resources.mjs` — disk-backed path enforcement (rejects `/dev/shm`), host `/proc/meminfo` + cgroup v2 headroom probe (`>= 16 GiB`), `df` disk check, bounded jobs cap (`1..4`), process-tree peak RSS (`/proc/<pid>/status`), and artifact/disk byte counters.
- `lib/cdp.mjs` — Node 22 built-in `WebSocket` CDP client launching at most ONE headless Chromium instance with disk-backed `--user-data-dir`, short disk-backed `TMPDIR` (avoiding Linux 108-byte `AF_UNIX` `SingletonSocket` truncation), `--disable-dev-shm-usage`, 9-ping monotonic clock calibration, and double-`requestAnimationFrame` compositor-commit observation.
- `lib/edits.mjs` — deterministic `mulberry32` seeded edit mutators and durable `fsync` writes.
- `lib/workspace.mjs` — disposable project copier, before/after SHA-256 source-tree immutability verifier, strict CLI-to-source SHA binding (`verifyCliBinding`), toolchain manifest hashing, and non-destructive cache-policy environment builder.
- `lib/stats.mjs` — exact R-7 linear and nearest-rank percentile computation (`p50`, `p95`, `p99`, `min`, `max`, `mean`, `n`, `rawSamplesMs`) with no arbitrary speed thresholds.
- `lib/validator.mjs` — validates clock calibration/monotonicity, all 11 canonical phases, honest presentation semantics (rejects SSE/DOM claims), state/focus/selection/scroll/IME/effect retention, reload classification, summary-vs-raw consistency, synthetic backfill rejection, CLI-to-source binding, and final `n >= 100` completeness.
- `lib/runner.mjs` — durable JSONL matrix runner with `--resume` and summary builder (`manifest.json`, `samples.jsonl`, `summary.json`, `summary.md`).
- `fixtures/` — bounded self-contained protocol fixture (`mock-lakeport-cli.mjs`, `fixture-browser-runtime.mjs`, `sample-app/`, `toolchain-manifest.json`), stamped `PROTOCOL_FIXTURE_NOT_LAKEPORT`.
- `tests/` — unit/negative validator checks (`validator_negative.test.mjs`) and real single headless Chromium loopback E2E + resume checks (`harness_protocol_e2e.test.mjs`).
- `fixtures/protocol-smoke-output/` — committed raw fixture smoke output (`NOT Lakeport timings`) validating durable output format and `--require-final` rejection.

## Running Harness Tests

```bash
node --test tools/benchmarks/tests/validator_negative.test.mjs \
            tools/benchmarks/tests/harness_protocol_e2e.test.mjs
```

## Cache Policies (Never Clears Shared Caches)

| Policy | Semantics | Env Isolation |
|---|---|---|
| `cold-project` | Fresh disposable project copy with empty project `.lakeport/` & `dist/`; shared toolchain/runtime caches preserved untouched. | `LAKEPORT_TASK_DIR=<task-dir>` |
| `cold-all-isolated` | Fresh disposable project copy plus fresh per-run isolated Lean/obj/runtime cache dirs under `--task-dir`; shared host caches are bypassed, never cleared. | `LAKEPORT_NO_SHARED_LEAN_CACHE=1`, `LAKEPORT_NO_SHARED_OBJ_CACHE=1`, `LAKEPORT_RUNTIME_CACHE_DIR=<isolated>` |
| `warm-project` | Disposable project copy pre-warmed once before timed `warm_build` repeats; shared caches untouched. | `LAKEPORT_TASK_DIR=<task-dir>` |
| `warm-shared` | Fresh disposable project copy with empty project `.lakeport/` reusing existing shared host toolchain/runtime caches. | `LAKEPORT_TASK_DIR=<task-dir>` |

## Presentation Semantics & Clock Calibration

- SSE receipt and DOM mutation are **never** accepted as presentation; `validator.mjs` fails closed if `frame.source` claims `sse`, `dom-mutation`, or `event-source`, or if `presentation.sseIsPresentation !== false`, `presentation.domMutationIsPresentation !== false`, or `presentation.isPhysicalDisplayScanout !== false`.
- The browser observer records `domMutatedEpochMs` and awaits two consecutive `requestAnimationFrame` callbacks (`double-rAF`), then verifies computed CSS / rendered DOM text **after** the second frame callback. This measures a **headless Chromium compositor-commit upper-bound proxy** (`headless-chromium-double-raf-commit-upper-bound-proxy`).
- Node monotonic `hrtime` and browser `performance.timeOrigin + performance.now()` are calibrated via 9 CDP pings before edit sampling, recording `minRttMs`, `medianRttMs`, `clockUncertaintyMs` (`minRttMs / 2`), and monotonic verification.
- Watcher polling granularity (`--poll-ms`, default `250` ms matching `DevServer.lean`) is recorded in `manifest.json` and `phases.detect`.
- Physical display scanout (photodiode/GPU presentation timestamps) and physical hardware IME remain separate unrun gates.

## Pending Actual Lakeport Invocations

Do **not** point `--cli` at a retained binary compiled from an earlier commit (e.g., `0b182784` when `HEAD` is `549b9516+`). Once the CLI integration lane builds and verifies a current `lakeport` binary matched to `HEAD`:

```bash
SRC_SHA="$(git rev-parse HEAD)"

# 1. Cold-project + full edit-to-render p50/p95 matrix (n=100 per edit class)
node tools/benchmarks/run-benchmark.mjs run \
  --cli /path/to/verified-current/lakeport \
  --project examples/workspace-board \
  --source-sha "$SRC_SHA" \
  --cli-source-sha "$SRC_SHA" \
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
  --task-dir /home/ubuntu/.cache/lakeport/tasks/lakeport-bench-work \
  --out /home/ubuntu/.cache/lakeport/tasks/lakeport-bench-runs/"$SRC_SHA"-cold-project

# 2. Resume if interrupted (never backfills synthetic samples)
node tools/benchmarks/run-benchmark.mjs run \
  --cli /path/to/verified-current/lakeport \
  --project examples/workspace-board \
  --source-sha "$SRC_SHA" \
  --cli-source-sha "$SRC_SHA" \
  --toolchain-manifest .lakeport/toolchain.json \
  --cache-policy cold-project \
  --resume \
  --task-dir /home/ubuntu/.cache/lakeport/tasks/lakeport-bench-work \
  --out /home/ubuntu/.cache/lakeport/tasks/lakeport-bench-runs/"$SRC_SHA"-cold-project

# 3. Cold-all-isolated build matrix (bypasses shared caches without clearing them)
node tools/benchmarks/run-benchmark.mjs run \
  --cli /path/to/verified-current/lakeport \
  --project examples/workspace-board \
  --source-sha "$SRC_SHA" \
  --cli-source-sha "$SRC_SHA" \
  --toolchain-manifest .lakeport/toolchain.json \
  --cache-policy cold-all-isolated \
  --classes cold_build,warm_build \
  --build-repeats 5 \
  --max-jobs 4 \
  --task-dir /home/ubuntu/.cache/lakeport/tasks/lakeport-bench-work \
  --out /home/ubuntu/.cache/lakeport/tasks/lakeport-bench-runs/"$SRC_SHA"-cold-all-isolated

# 4. Enforce final completeness & provenance gate (requires Lakeport CLI + n >= 100)
node tools/benchmarks/run-benchmark.mjs validate \
  /home/ubuntu/.cache/lakeport/tasks/lakeport-bench-runs/"$SRC_SHA"-cold-project \
  --require-final
```
