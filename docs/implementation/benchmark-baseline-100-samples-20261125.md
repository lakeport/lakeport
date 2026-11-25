# Lakeport Wave 4 Benchmark & Progressive Split-Wasm Verification Baseline (2026-11-25)

## Epistemic Status & Executive Summary

This record binds observed measurements on the real compiled Lean 4.35.0 native CLI (`packages/lakeport-cli/bin/lakeport`) and pinned Emscripten `3.1.44` WebAssembly toolchain against `examples/benchmark-conformance` and `examples/workspace-board`.

- **Completed `--require-final` build-policy sweeps (`n=5` repeats each, `0` errors, `0` warnings):**
  - `cold-all-isolated` (`cold_build` n=5, `warm_build` n=5)
  - `warm-shared` (`warm_build` n=5)
  - `warm-project` (`warm_build` n=5)
- **Partially completed `cold-project` `n=100` matrix:**
  - `cold_build` (`n=5`, `5/5` ok), `warm_build` (`n=5`, `5/5` ok), and `edit_css` (`n=100`, `100/100` ok, `100/100` non-vacuous retention invariants) completed cleanly.
  - `edit_view_lp` recorded `7/7` sample timeouts against the original 90s harness timeout while live `lakeport dev` telemetry (`/_lakeport/bench-telemetry`) reported `"ok": true` with `totalMs = 144,244 ms` under heavy shared-host CPU contention (`load average 45–63` on a 12-core host) compounded by repeated per-edit SHA-256 verification inside the CLI.
- **Completed non-final diagnostic interactive + lifecycle run (`n=3` per Wasm/target edit class + `1/1` per lifecycle gate, validated `ok: true, errors: [], warnings: []` with `--min-samples 3`):**
  - After raising the real-CLI interactive sample timeout in [runner.mjs](../../tools/benchmarks/lib/runner.mjs) from `90s` to `300s` (leaving protocol-fixture timeouts unchanged), `edit_view_lp` (`3/3`), `edit_lean_logic_proof` (`3/3`), `edit_target_specific` (`3/3`), `edit_failure_retains_gen` (`1/1`), `edit_slow_proof_retains_gen` (`1/1`), and `composition_defer_supersede` (`1/1`) all passed in real headless `Chrome/159.0.8154.6` with 100% non-vacuous retention invariants.
- **Explicit open gate:** A single `--require-final` `n=100` run covering all four edit classes (`edit_css`, `edit_view_lp`, `edit_lean_logic_proof`, `edit_target_specific`) remains **incomplete/open** on this host. Running `300` Wasm/target rebuilds at the observed contended rate (`~144–200s/sample`) would require ~10–12 hours of wall time and is dominated by two diagnosed bottlenecks documented below.
- **Completed progressive split-Wasm & 6-kernel proof replay verification:**
  - 6/6 independent Lean kernels (`leanchecker`, `leanchecker-paranoid`, `lean4lean`, `nanoda_bin`, `con-leche`, `con-ron`) replayed all 8 `REQUIRED_SPLIT_GUARD_SUBJECTS` (zero `sorryAx`, zero forbidden axioms).
  - Real compiled-Lean `examples/workspace-board` split verification passed Node actual split suites (4/4), real headless Chromium 159 (11/11), real headless Firefox 159 (5/5), paired Chromium 159 startup cost (`n=20`, 80 runs), and `required_split_cli_test.py` (`ok: true`) against the observed CLI receipt.
  - **Honest progressive-loading disclosure:** `examples/workspace-board` emits `splitting_mode: "wasm-split-deferred"`, `loading_mode: "verified-eager-joint"`, `split_plan_admitted: false` because `App` is init-reachable from `LakeportAppRoot`. The split admission checker honestly refuses deferred-lazy activation when the init-closure disjointness condition does not hold.

---

## Provenance & Artifact Binding

All real-CLI measurements in this report use the same stripped native CLI executable built on a clean git tree via `run-benchmark.mjs capture-build` (`captureMode: "observed-build-capture"`, `eligibleForFinal: true`, `sourceTreeDirty: false`, `runtimeAssetsDrift: false`, `cryptographicallySigned: false`).

| Artifact | Value / Path | SHA-256 |
|---|---|---|
| Observed CLI binary | `packages/lakeport-cli/bin/lakeport` (`90,888,056` bytes, `lakeport 1.0.0 (Lean 4.35.0 native)`) | `e213f508a1ebb1198194061f9f68141c419d99a7448ba47f0dd100217b25809c` |
| Observed CLI receipt (`exact-commit`) | `/home/ubuntu/.cache/lakeport/tasks/wave4-progressive-bench-20261125/cda01640628164a4c25a1482a4eec48dff1ff5a6-cli-receipt.json` | `de541477fea26efeee7775e8e259a571a170ff007bc4d9bd41320629c523da87` |
| Retained build objects receipt | `/home/ubuntu/.cache/lakeport/tasks/lean-cli-v1/host-build/build-objects-receipt.json` | `96d5179c3db041e1559fdfabd2245bc6e0acb31645fcc1e342d746780bd17ace` |
| Toolchain manifest (`Lean 4.35.0` + `emcc 3.1.44`) | `/home/ubuntu/.cache/lakeport/tasks/wave4-progressive-bench-20261125/toolchain-221.json` | `0bb97077f1c2aca9c5132936d8d43fb8bc87aacbd6d208ded117075fb1be190b` |
| `required_split_cli_test.py` acceptance | `/home/ubuntu/.cache/lakeport/tasks/wave4-progressive-bench-20261125/req-split-cli-test/acceptance.json` | `332995830799799c1777ab1357d01a61f344dd29da68cf002ebd9f4a3edf1cc2` |
| Paired split startup cost summary (`n=20`) | `/home/ubuntu/.cache/lakeport/tasks/wave4-progressive-bench-20261125/split-startup-cost-20/measurements/summary.json` | `f259bd767ee7acdd36c3c7d3041270c7deac726f8512f67e00c25f87f92a9a83` |
| 6-kernel proof audit receipt (`required_split_guards`) | `/home/ubuntu/.cache/lakeport/tasks/wave4-progressive-bench-20261125/proof-audit-evidence/bundles/required_split_guards.json` | `0f24e03241b19f851dcdeef056e4dac17adf1f5c175bb8dc0147fb93ee8204f3` |

- **Exact-commit `SRC_SHA` for the 4 cache-policy runs:** `cda01640628164a4c25a1482a4eec48dff1ff5a6` (`sourceBindingMode: "exact-commit"`, CLI input-closure SHA-256 `2878d08122d396af669fe80e23dff51ff571a0a608646b3a4d15bd41a8799dfd`, runtime-assets SHA-256 `10c9c016f0bc504412e9f62be8de0e16ce1c6d513a9469da85c0f21e8704962b`).
- **Diagnostic `n=3` interactive `SRC_SHA`:** `e18c35c56889d61c808053017ccc93f741afa06c` (`sourceBindingMode: "exact-input-closure-reuse"` against `cda01640...` receipt; zero CLI or runtime-asset changes, `runtimeAssetsDrift: false`).
- **6-kernel proof audit `git_head`:** `f9edcad88ed926688fa210dd64bf10c3f38f3a26` with post-audit Lean 4.35 `WasmSplit.lean` `dsimp` fixes re-verified on `cfc99183c210f664326745c7fe62c5da11371631`.
- **Host environment during benchmark runs:** 12-core Linux x86_64 host, `MemAvailable: 41–46 GiB` (always `>= 16 GiB`), free disk `92–94 GiB` on `/dev/sda2` (always `>= 10 GiB`, zero `/dev/shm` usage), `LAKEPORT_JOBS <= 4`, `pollIntervalMs = 250`, headless `Chrome/159.0.8154.6`. **Shared-host contention caveat:** unrelated continuous background host workloads (`mexlaw-ocr` PDF/tesseract pipelines and concurrent Rust release builds) kept 1/5/15-minute host load averages between `21.7` and `62.9` (typically `43–55`, ~4x CPU oversubscription on 12 cores) throughout the measurement window.

---

## Part 1: Build Latency Across All 4 Cache Policies (`examples/benchmark-conformance`)

Every repeat compiles the real 5-module compiled-Lean `examples/benchmark-conformance` web app (`app_lp2.wasm` `3,030,889` bytes debug / `460,701` bytes gzip) using `--build-repeats 5 --max-jobs 4 --require-observed-receipt`.

| Cache Policy | Class | Validation | n (ok/fail) | min (ms) | p50 (ms) | p95 (ms) | max (ms) | mean (ms) |
|---|---|---|---:|---:|---:|---:|---:|---:|
| `cold-project` | `cold_build` | Partial run (5/5 ok) | 5 / 0 | 190,707.0 | 214,139.9 | 264,133.7 | 267,229.5 | 225,609.7 |
| `cold-project` | `warm_build` | Partial run (5/5 ok) | 5 / 0 | 92,542.8 | 108,395.8 | 164,329.4 | 166,676.7 | 126,106.7 |
| `cold-all-isolated` | `cold_build` | `--require-final` PASS | 5 / 0 | 43,039.0 | 109,668.1 | 337,639.5 | 390,850.9 | 142,890.5 |
| `cold-all-isolated` | `warm_build` | `--require-final` PASS | 5 / 0 | 33,179.5 | 120,266.3 | 171,534.4 | 182,342.2 | 110,378.7 |
| `warm-shared` | `warm_build` | `--require-final` PASS | 5 / 0 | 23,189.3 | 42,006.9 | 107,136.1 | 120,978.3 | 52,373.9 |
| `warm-project` | `warm_build` | `--require-final` PASS | 5 / 0 | 87,254.7 | 121,221.3 | 164,008.8 | 164,200.6 | 127,039.8 |

### Median CLI Build Sub-Phase Breakdown (`cliPhaseTimingsMs`, p50 in ms)

| Cache Policy | Class | `css:load` | `lower` | `css:bundle` | `lean` | `wasm:link` | `assets+bundle` |
|---|---|---:|---:|---:|---:|---:|---:|
| `cold-project` | `cold_build` | 1.0 | 23.0 | 11.0 | 85,452.0 | 64,242.0 | 5,053.0 |
| `cold-project` | `warm_build` | 2.0 | 39.0 | 14.0 | 39,253.0 | 38,849.0 | 3,994.0 |
| `cold-all-isolated` | `cold_build` | 1.0 | 15.0 | 5.0 | 36,999.0 | 55,890.0 | 819.0 |
| `cold-all-isolated` | `warm_build` | 1.0 | 35.0 | 7.0 | 48,535.0 | 48,233.0 | 6,525.0 |
| `warm-shared` | `warm_build` | 1.0 | 14.0 | 5.0 | 13,903.0 | 6,572.0 | 1,002.0 |
| `warm-project` | `warm_build` | 1.0 | 144.0 | 66.0 | 49,419.0 | 30,251.0 | 4,617.0 |

Run directories:
- `/home/ubuntu/.cache/lakeport/tasks/wave4-progressive-bench-20261125/cda01640628164a4c25a1482a4eec48dff1ff5a6-cold-project`
- `/home/ubuntu/.cache/lakeport/tasks/wave4-progressive-bench-20261125/cda01640628164a4c25a1482a4eec48dff1ff5a6-cold-all-isolated`
- `/home/ubuntu/.cache/lakeport/tasks/wave4-progressive-bench-20261125/cda01640628164a4c25a1482a4eec48dff1ff5a6-warm-shared`
- `/home/ubuntu/.cache/lakeport/tasks/wave4-progressive-bench-20261125/cda01640628164a4c25a1482a4eec48dff1ff5a6-warm-project`

Note on `warm-shared` vs `warm-project` variance: `warm-shared` happened to run during a brief dip in unrelated host load (`load average ~29`), producing `23.2s`–`23.9s` builds (matching the `20.5s` preflight build earlier in the session), whereas `warm-project` ran at `load average 45–55`.

---

## Part 2: Edit-to-Render Latency & Interactive Lifecycle Gates

### Clock Calibration (Headless `Chrome/159.0.8154.6`)

- `cold-project` run: 9 CDP pings, `minRttMs = 0.647 ms`, `medianRttMs = 0.713 ms`, `clockUncertaintyMs = 0.324 ms` (`<= 50 ms` ceiling, `monotonicVerified: true`).
- `diagnostic-interactive-n3` run: 9 CDP pings, `minRttMs = 5.450 ms`, `medianRttMs = 34.213 ms`, `clockUncertaintyMs = 2.725 ms` (`<= 50 ms` ceiling, `monotonicVerified: true`).

### Observed Edit-to-Render & Lifecycle Results

| Class | Source Run | Scope | Classification | n (ok/rej/fail) | min (ms) | p50 (ms) | p95 (ms) | max (ms) | mean (ms) |
|---|---|---|---|---:|---:|---:|---:|---:|---:|
| `edit_css` | `cold-project` (`cda01640`) | **Complete `n=100`** | `live_hmr_css` | 100 / 0 / 0 | 1,864.9 | 9,680.3 | 20,101.8 | 25,636.2 | 10,301.1 |
| `edit_view_lp` | `cold-project` (`cda01640`) | Timed out at 90s cap | `rejected_activation` | 0 / 0 / 7 | — | — | — | — | — |
| `edit_view_lp` | `diag-n3` (`e18c35c5`) | **Diagnostic `n=3`** | `live_hmr_wasm` | 3 / 0 / 0 | 90,420.8 | 204,266.0 | 261,859.3 | 268,258.6 | 187,648.5 |
| `edit_lean_logic_proof` | `diag-n3` (`e18c35c5`) | **Diagnostic `n=3`** | `live_hmr_wasm` | 3 / 0 / 0 | 175,631.7 | 203,804.0 | 253,690.7 | 259,233.7 | 212,889.8 |
| `edit_target_specific` | `diag-n3` (`e18c35c5`) | **Diagnostic `n=3`** | `live_hmr_wasm` | 3 / 0 / 0 | 55,814.4 | 93,827.8 | 150,846.5 | 157,181.9 | 102,274.7 |
| `edit_failure_retains_gen` | `diag-n3` (`e18c35c5`) | Lifecycle gate (`n=1`) | `retained_old_generation` | 0 / 1 / 0 | — | — | — | — | — |
| `edit_slow_proof_retains_gen` | `diag-n3` (`e18c35c5`) | Lifecycle gate (`n=1`) | `live_hmr_wasm` | 1 / 0 / 0 | 208,669.9 | 208,669.9 | 208,669.9 | 208,669.9 | 208,669.9 |
| `composition_defer_supersede` | `diag-n3` (`e18c35c5`) | Lifecycle gate (`n=1`) | `live_hmr_wasm` | 1 / 0 / 0 | 27,560.5 | 27,560.5 | 27,560.5 | 27,560.5 | 27,560.5 |

`diag-n3` run directory: `/home/ubuntu/.cache/lakeport/tasks/wave4-progressive-bench-20261125/e18c35c56889d61c808053017ccc93f741afa06c-diagnostic-interactive-n3` (validated with `node tools/benchmarks/run-benchmark.mjs validate <dir> --min-samples 3` -> `ok: true, errors: [], warnings: []`).

### Sub-Phase Telemetry Breakdown (`/_lakeport/bench-telemetry` + Browser Observer, ms)

- **`edit_css` (`n=100`, p50):** `save = 9.4`, `detect = 0.0`, `analyze = 9,501.5`, `check = 0`, `compile = 0`, `link = 0`, `transfer = 7.4`, `instantiate = 0`, `migrate = 0`, `publish = 34.7`, `frame = 16.6`.
- **`edit_view_lp` (`diag-n3`, raw 3 samples):**
  - Sample 0 (`268,258.6 ms`): `save = 57.4`, `analyze = 91`, `check = 127,036`, `compile = 9,696`, `link = 74,290`, `transfer = 90.4`, `publish = 348.1`, `frame = 29.0`.
  - Sample 1 (`90,420.8 ms`): `save = 64.8`, `analyze = 57`, `check = 33,911`, `compile = 2,153`, `link = 24,657`, `transfer = 44.4`, `publish = 282.9`, `frame = 19.2`.
  - Sample 2 (`204,266.0 ms`): `save = 8.6`, `analyze = 29`, `check = 102,105`, `compile = 2,188`, `link = 45,952`, `transfer = 32.9`, `publish = 361.6`, `frame = 25.7`.
- **`edit_lean_logic_proof` (`diag-n3`, raw 3 samples):**
  - Sample 0 (`259,233.7 ms`): `save = 13.4`, `analyze = 114`, `check = 117,495`, `compile = 10,175`, `link = 82,138`, `transfer = 38.2`, `publish = 301.7`, `frame = 9.2`.
  - Sample 1 (`203,804.0 ms`): `save = 16.5`, `analyze = 25`, `check = 100,227`, `compile = 11,537`, `link = 58,554`, `transfer = 50.6`, `publish = 391.3`, `frame = 7.7`.
  - Sample 2 (`175,631.7 ms`): `save = 21.7`, `analyze = 36`, `check = 120,988`, `compile = 1,845`, `link = 12,653`, `transfer = 105.9`, `publish = 359.1`, `frame = 23.4`.
- **`edit_target_specific` (`diag-n3`, raw 3 samples):**
  - Sample 0 (`93,827.8 ms`): `save = 34.0`, `analyze = 658`, `check = 66,627`, `compile = 30`, `link = 10,982`, `transfer = 12.7`, `publish = 103.7`, `frame = 10.4`.
  - Sample 1 (`55,814.4 ms`): `save = 7.8`, `analyze = 18`, `check = 10,859`, `compile = 25`, `link = 12,301`, `transfer = 74.7`, `publish = 231.8`, `frame = 29.8`.
  - Sample 2 (`157,181.9 ms`): `save = 59.1`, `analyze = 29`, `check = 55,421`, `compile = 1,457`, `link = 55,116`, `transfer = 44.2`, `publish = 191.2`, `frame = 13.2`.
- **`composition_defer_supersede` (`diag-n3`, `n=1`):** total `27,560.5 ms` (`check = 13,529`, `compile = 731`, `link = 5,527`, `frame = 16.9`), `postCompositionEndToFrameMs = 221.4 ms`.

### Non-Vacuous Retention & Lifecycle Invariants

All passing samples across `edit_css` (`100/100`), `edit_view_lp` (`3/3`), `edit_lean_logic_proof` (`3/3`), `edit_target_specific` (`3/3`), and all 3 lifecycle gates verified `stateRetained`, `focusRetained` (`#bench-input`, non-`BODY`), `selectionRetained` (`start`/`end`/`dir`), `scrollRetained` (`scrollTop > 0`), `imePolicyVerified`, and `effectsReconciled` (`staleEffectCallbacks === 0`, `pageErrors === 0`):

- `edit_failure_retains_gen`: `rejectedActivationRecorded: 1/1`, `oldGenerationRetained: 1/1`, `oldAppResponsive: 1/1`.
- `edit_slow_proof_retains_gen`: `noUnprovedIntermediateActivation: 1/1`, `oldGenerationActiveDuringSlowCheck: 1/1`, `oldAppResponsiveDuringSlowCheck: 1/1`.
- `composition_defer_supersede`: `deferredWhileComposing: 1/1`, `candidateANeverActivated: 1/1`, `candidateASuperseded: 1/1`, `candidateBActivatedOnEnd: 1/1`, `postCompositionEndToFrameMs = 221.4 ms`.

### Diagnosed Architectural Bottlenecks Behind High Rebuild Latency

Inspection of live `lakeport dev` telemetry and [Build/LeanCompile.lean](../../packages/lakeport-cli/src/LakeportCli/Build/LeanCompile.lean) identified two concrete causes for the multi-second CSS and multi-minute Wasm HMR rebuild latencies observed on this host:

1. **Per-edit full-closure & 412.9 MiB pin SHA-256 re-hashing:**
   - Every CSS hot-swap calls `rebundleCssDetailed` -> `stepDiscover` -> `matchRuntimeClosureSdkModules`, hashing the runtime closure archive and `.olean`s on disk. While `css:load + lower + css:bundle` takes `< 60 ms`, `analyze` took `9,501.5 ms` median (`1,719–25,383 ms`).
   - Every Wasm HMR rebuild calls `stepCompileLean`, which executes `Toolchain.walkTree oleanBase`, hashes every staged runtime `.olean` twice more (`lines 1060–1067`), and calls `Toolchain.checkPins` (`44` files totaling `412.9 MiB` in `toolchain-221.json`), which is hashed again in `stepWasmLink`. On a 12-core host under 4x–5x CPU contention, unaccelerated scalar C SHA-256 over hundreds of megabytes dominates incremental HMR time (e.g., `lean App` + `lean LakeportAppRoot` took `21.6 s` while `stepCompileLean` took `119.9 s`).
2. **Shared-host CPU contention:** Unrelated continuous OCR and Rust compilation workloads maintained `load average 45–63` on 12 cores throughout the run, inflating both compiler and SHA-256 wall times by ~4x–6x compared to idle runs.

---

## Part 3: Progressive Split-Wasm Verification & 6-Kernel Proof Audit

### Compiled-Lean `examples/workspace-board` Split Artifacts

| Build Mode | `splitting_mode` | `loading_mode` | `split_plan_admitted` | `app_lp2.wasm` (raw / gz / br) | `core.wasm` (raw / gz / br) | `chunk-deferred.wasm` (raw / gz / br) | Split Functions / Placeholders |
|---|---|---|---|---|---|---|---|
| SPA `--split` | `wasm-split-deferred` | `verified-eager-joint` | `false` (`App` init-reachable) | 3,277,527 / 509,250 / 480,400 B | 3,271,613 / 508,317 / 479,013 B (11,741 fns) | 8,548 / 2,530 / 2,513 B | 40 split fns / 38 placeholders |
| SSG `--ssg --split` | `wasm-split-deferred` | `verified-eager-joint` | `false` (`App` init-reachable) | 3,277,527 B | 3,274,608 / 508,658 B | 4,680 / 1,628 B (`Domain.Motion`, `Components.MotionLab`) | 17 split fns / 17 placeholders |

### Runtime, Cross-Browser & Required-Split Enforcement Suites

- **Unit tests (`packages/lakeport-cli/tests/progressive_split_wasm.test.mjs`, `split_wasm_loader_candidate.test.mjs`):** `63/63 PASS`.
- **Node actual split tests (`split_wasm_mount_actual`, `split_wasm_joint_actual`, `split_wasm_loader_candidate_actual`, `split_asset_compression_actual`):** `4/4 PASS`.
- **Real headless Chromium 159 (`wasm_startup_browser.test.mjs`, `LAKEPORT_REQUIRE_VERIFIED_SPLIT=1`, `LAKEPORT_REQUIRE_EMITTED_SPLIT=1`):** `11/11 PASS`.
- **Real headless Firefox 159 (`packages/lakeport-web/tests/firefox_cross_browser.test.mjs`, `LAKEPORT_REQUIRE_VERIFIED_SPLIT=1`, `LAKEPORT_REQUIRE_FIREFOX=1`):** `5/5 PASS` (3 `KeyedReorderRoot` tests skipped because that separate fixture was not built).
- **Observed-CLI required-split acceptance (`packages/lakeport-cli/tests/required_split_cli_test.py`):** PASS (`"ok": true`): verified `strict-cli-receipt` (`exact-commit`, `exact-match`), `wasm.split_multi_chunk_binaryen`, `--no-split` (`eager-core`), `--split` (`wasm-split-deferred`), controlled `wasm-split` exit-47 refusal (`--split` and `split = true` in `lakefile.toml`), and `--no-split` override.

### Paired Headless Chromium 159 Startup Cost (`tools/benchmarks/run-split-startup-cost.py --samples 20`, 80 runs total)

| Condition (`n=20`) | `readyMs` p50 / p95 (ms) | `readyFrameMs` p50 / p95 (ms) | `inputPresentedMs` p50 / p95 (ms) | Transfer Bytes p50 (B) | Encoded Bytes p50 (B) | `longTaskMs` p50 / p95 (ms) |
|---|---:|---:|---:|---:|---:|---:|
| `reference:cold-context` | 910.2 / 1,349.7 | 917.7 / 1,360.2 | 51.9 / 104.8 | 892,729 | 888,529 | 564.0 / 909.6 |
| `split:cold-context` | 993.0 / 1,411.0 | 1,000.4 / 1,429.7 | 54.5 / 93.3 | 924,750 | 919,050 | 559.0 / 738.6 |
| `reference:warm-context` | 354.7 / 479.3 | 370.4 / 491.6 | 43.4 / 66.2 | 16,672 | 888,529 | 177.0 / 237.7 |
| `split:warm-context` | 431.1 / 538.0 | 444.1 / 549.5 | 35.7 / 57.0 | 16,987 | 919,050 | 150.5 / 220.7 |

Scope note from `summary.json`: `"one app, one headless Chromium build, loopback/gzip, warm browser/OS, observational controlled order, not universal performance or progressive loading"`. Because `workspace-board` runs in `verified-eager-joint` mode (loading both `core.wasm` and `chunk-deferred.wasm` before mount), split startup carries a small dual-module overhead (`+82.8 ms` cold `readyMs` p50, `+32.0 KB` cold transfer) rather than progressive transfer savings.

### 6-Kernel Independent Proof Audit (`required_split_guards`)

Replayed via `tools/proof-audit/audit.py --bundle required_split_guards` (`export_bytes = 38,207,354`, `export_sha256 = 0c2ea95525e12ae726f8c7bdbaf62e317a9b79dd83416bc82d9fcbdf9b0d32fc`, `ndjson_policy_ok: true`, zero `sorryAx`, zero forbidden axioms, zero dangling constant refs):

- **Kernels passed (`6/6`):** `leanchecker` (`47.184 s`), `leanchecker-paranoid` (`82.501 s`), `lean4lean` (`80.459 s`), `nanoda_bin` (`79.741 s`), `con-leche` (`153.599 s`), `con-ron` (`46.910 s`).
- **8 required guard subjects verified (`LakeportCli.WasmSplit`):**
  - `admitSplitOutcome_required_failure`, `admitSplitOutcome_required_success`, `admitSplitOutcome_auto`, `makeSplitStartupDescriptor_rejects_bad_digest`
  - `admitSplitPlan_sound_disjoint` (axioms: `[]`)
  - `admitSplitPlan_sound_init_closed` (axioms: `[]`)
  - `admitSplitPlan_sound_placeholder_safe` (axioms: `[Quot.sound, propext]`)
  - `makeSplitStartupDescriptorForMode_rejects_bad_digest` (axioms: `[Classical.choice, Quot.sound, propext]`)

---

## Measurement Boundaries & Explicit Non-Claims

1. **Presentation proxy vs physical display scanout:** Every `totalEditToFrameMs` measurement uses headless Chromium double-`requestAnimationFrame` (`double-rAF`) after DOM/style update verification (`isPhysicalDisplayScanout: false`). It is a browser compositor-commit proxy, not physical display scanout.
2. **Synthetic CDP IME vs physical OS IME:** `composition_defer_supersede` dispatches synthetic DOM `CompositionEvent`/`InputEvent` over CDP (`imeInputMethod: "synthetic-cdp-dom-composition-events"`, `isPhysicalOsIme: false`). Physical OS/hardware CJK IME remains a separate unrun gate.
3. **Local unsigned provenance boundary:** `capture-build` receipts (`cryptographicallySigned: false`) protect against accidental drift, stale binaries, failed builds, and mid-run binary/asset/manifest mutation on an honest local host; they are not cryptographically signed attestations (SLSA/Sigstore).
4. **Incomplete `n=100` Wasm/target matrix:** Only `edit_css` (`n=100`) and the 4 build-policy sweeps (`n=5` each) completed full target sample counts. `edit_view_lp`, `edit_lean_logic_proof`, and `edit_target_specific` have validated `n=3` diagnostic observations only; full `n=100` `--require-final` completion across all edit classes remains open pending CLI dev-session digest caching and/or an uncontended host.
5. **Progressive-lazy split-Wasm activation on real apps:** Formal theorems and synthetic/unit tests verify the `admitSplitPlan` soundness boundary and deferred-lazy scheduler mechanics; `examples/workspace-board` honestly stays in `verified-eager-joint` (`split_plan_admitted: false`) because `App` is init-reachable. A real compiled-Lean app with an init-disjoint deferred partition remains a separate demonstration gate.
