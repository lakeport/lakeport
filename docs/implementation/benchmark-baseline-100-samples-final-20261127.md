# Lakeport Final `--require-final` 100-Sample Benchmark Baseline (2026-11-27)

## Epistemic Status & Executive Summary

This record closes the open `--require-final` `n=100` benchmark gate documented in [benchmark-baseline-100-samples-20261125.md](./benchmark-baseline-100-samples-20261125.md) by executing a single uninterrupted, artifact-bound benchmark run across **all 9 canonical harness classes** (`cold_build`, `warm_build`, `edit_css`, `edit_view_lp`, `edit_lean_logic_proof`, `edit_target_specific`, `edit_failure_retains_gen`, `edit_slow_proof_retains_gen`, and `composition_defer_supersede`) against [examples/benchmark-conformance](../../examples/benchmark-conformance/lakefile.toml) on clean `main` (`5a8699ac59eea56c2e0db86cbc1d511f0d17f41f`, incorporating PR #25's stat-validated SHA-256, closure/receipt, and `llvm-nm` caches).

- **Strict `--require-final` validation verdict:** `node tools/benchmarks/run-benchmark.mjs validate <run-dir> --require-final` returned **`"ok": true, "errors": [], "warnings": []`** (`evidenceClass: "lakeport-measured-artifact-bound"`, `isLakeportTiming: true`, `finalP95Valid: true`, `413/413` records passing, `0` failed or censored samples).
- **Complete `n=100` interactive HMR percentiles (`live_hmr_css` / `live_hmr_wasm`, `100/100` non-vacuous retention invariants per class):**
  - `edit_css` (`n=100`): **`p50 = 245.5 ms`**, **`p95 = 432.4 ms`** (`39.4x` faster p50 and `46.5x` faster p95 vs Nov 25 `n=100`).
  - `edit_view_lp` (`n=100`): **`p50 = 22,835.4 ms`**, **`p95 = 25,229.2 ms`** (`8.9x` faster p50 and `10.4x` faster p95 vs Nov 25 `diag-n3`).
  - `edit_lean_logic_proof` (`n=100`): **`p50 = 27,976.5 ms`**, **`p95 = 34,560.3 ms`** (`7.3x` faster p50 and `7.3x` faster p95 vs Nov 25 `diag-n3`).
  - `edit_target_specific` (`n=100`): **`p50 = 18,902.9 ms`**, **`p95 = 25,905.9 ms`** (`5.0x` faster p50 and `5.8x` faster p95 vs Nov 25 `diag-n3`).
- **Build & lifecycle gates (`--build-repeats 5`, `--max-jobs 2`):**
  - `cold_build` (`5/5` ok, `0` unexpected cache hits): **`p50 = 52,500.5 ms`**, **`p95 = 65,506.4 ms`** (`4.1x` faster p50 vs Nov 25 `cold-project`).
  - `warm_build` (`5/5` ok, `5/5` Lean hits, `12/12` object hits): **`p50 = 26,745.4 ms`**, **`p95 = 29,362.6 ms`** (`4.1x` faster p50 vs Nov 25 `cold-project`).
  - Lifecycle gates (`edit_failure_retains_gen`, `edit_slow_proof_retains_gen`, `composition_defer_supersede`): **`3/3` PASS** (`0` failures, `staleEffectCallbacks === 0`).

---

## 1. Provenance, Artifact Binding & Host Environment

All measurements were produced using [run-benchmark.mjs](../../tools/benchmarks/run-benchmark.mjs) with an observed CLI build receipt captured from a clean git checkout (`captureMode: "observed-build-capture"`, `sourceBindingMode: "exact-commit"`, `runtimeAssetBindingMode: "exact-match"`, `eligibleForFinal: true`, `sourceTreeDirty: false`, `runtimeAssetsDrift: false`, `cryptographicallySigned: false`) and executed through an immutable bound CLI snapshot (`revalidationChecks: 14`, `cliUnmodifiedDuringRun: true`, `sourceTreeUnmodified: true`).

| Artifact | Value / Path | SHA-256 |
|---|---|---|
| Git commit (`HEAD` / `main`) | `5a8699ac59eea56c2e0db86cbc1d511f0d17f41f` (`Merge pull request #25`) | — |
| CLI source input closure (`67` files) | `packages/lakeport-cli/{build.sh,c,src}` | `e5fd9f35456dc96a22a4aaad3f958dde650c47a4fa8b7ae6ebfb7e0939dcc45a` |
| Web runtime & host assets (`16` files) | `packages/lakeport-cli/web-runtime`, `packages/lakeport-web/host` | `2ee1fc1ea121fe5f6950e8aa57740c140cd39a19e002e4fdb815c65f4e231f1b` |
| Conformance fixture source (`7` files) | `examples/benchmark-conformance` (`before === after`) | `c74c483263617a845e40636625f62dff84eda51585705ab2a1aec51de0afbf2c` |
| Observed CLI binary | `packages/lakeport-cli/bin/lakeport` (`91,039,608` B, `lakeport 1.0.0 (Lean 4.35.0 native)`) | `9da4a5e5298dd4fa4af92a6da0b4a20a6648e44d783725e3ea00b71f11935473` |
| Observed CLI build receipt (`v2`) | `/home/ubuntu/.cache/lakeport/tasks/bench-n100-final-20261127/cli-receipt.json` | `f4d27d41e401ccb2d99e37c41df1ca8d0dbf3862464ee75104e35be7a1f9b5f1` |
| Retained CLI build objects receipt | `/home/ubuntu/.cache/lakeport/tasks/bench-n100-final-20261127/cli-host-build/build-objects-receipt.json` | `29b76b93aac4274d252c6e55995a2effc15c7c4482478bdb6a36531119d8cb52` |
| Toolchain manifest (`Lean 4.35.0` + `emcc 3.1.44`) | `/home/ubuntu/.cache/lakeport/tasks/bench-n100-final-20261127/toolchain.json` | `78613c75801d54f0ff4c0569f23e3c14988962aed99896fb94ad3254e4838990` |
| Benchmark `manifest.json` | `/home/ubuntu/.cache/lakeport/tasks/bench-n100-final-20261127/5a8699ac59eea56c2e0db86cbc1d511f0d17f41f-cold-project-n100/manifest.json` | `2bd472fb42e5be4402bed1b2bbe100776ccbdc58f0a4832367eb9466a78bed45` |
| Raw `samples.jsonl` (`413` records) | `/home/ubuntu/.cache/lakeport/tasks/bench-n100-final-20261127/5a8699ac59eea56c2e0db86cbc1d511f0d17f41f-cold-project-n100/samples.jsonl` | `2428b52df5fe865a3080f3d9dace239dca3b0ac7e90cd052eccf2b42f0e7b8fe` |
| Computed `summary.json` | `/home/ubuntu/.cache/lakeport/tasks/bench-n100-final-20261127/5a8699ac59eea56c2e0db86cbc1d511f0d17f41f-cold-project-n100/summary.json` | `906b5968d0dd0f027c5889bbd1ff30de68fbe41d4b5e54f4a047ec00ab1ae612` |
| Validation receipt (`--require-final`) | `/home/ubuntu/.cache/lakeport/tasks/bench-n100-final-20261127/validation-require-final.json` | `ec3dce9f6186e0df66d16095bec1dc115e74c0d611424ed805b3d8d892c33e26` |

### Probed Toolchain Executables

- **`lean` (`4.35.0` Release, commit `eb6cafb7290e`):** `/home/ubuntu/shm-offload-20261110/lakeport-contract-toolchain-ubuntu/lean-4.35.0-linux/bin/lean` (`9,024` B, SHA-256 `bf8d54e4714cc4b03d3f6bb34c83b7202b87e49c8bfcbff6895c085bb90ceb38`)
- **`leanc` (`clang 23.1.0`, commit `ea7d852a70e8`):** `/home/ubuntu/shm-offload-20261110/lakeport-contract-toolchain-ubuntu/lean-4.35.0-linux/bin/leanc` (`36,168` B, SHA-256 `1e0b075573c5ea98e6b196e35d3b159b93e3226714e28cd8febb30a240ec735c`)
- **`emcc` (`3.1.44-git`, commit `bec42dac7873`):** `/home/ubuntu/.cache/lakeport-web-runtime/emsdk-3.1.44/upstream/emscripten/emcc` (`1,065` B, SHA-256 `b0c9551f9155fa9c028efa24591acdfd30f02f32fb247cf9266f5f0f2ede7589`)
- **Headless browser:** `Chrome/159.0.8154.6` (`/home/ubuntu/.cache/ms-playwright/chromium-1255/chrome-linux64/chrome`, single browser & single tab instance).

### Execution Window, Resource Headroom & Clock Calibration

- **Measurement window:** `2026-11-27T20:37:16.626Z` to `2026-11-27T22:41:07.376Z` (`123.8` minutes total wall time for 10 full builds + 1 dev boot + 403 interactive HMR/lifecycle scenarios).
- **Compiler & watcher settings:** `--cache-policy cold-project`, `--max-jobs 2` (`LAKEPORT_JOBS=2`, `LAKEPORT_LEAN_JOBS=2`, `EMCC_CORES=2`), `--poll-ms 250` (`LAKEPORT_DEV_POLL_MS=250`), `--seed 20261127`, zero `/dev/shm` usage (`TMPDIR` disk-backed under `/home/ubuntu/.cache/lakeport/tasks/bench-n100-final-20261127`).
- **Host headroom & load average:** 12-core Linux `x86_64` host; `MemAvailable = 35.7 GiB` at start (`36,546 MiB`), `33 GiB` mid-run, `28 GiB` at completion (always `>= 16 GiB`); free disk `52.8–54.0 GiB` on `/dev/sda2` (always `>= 10 GiB`); `lakeport dev` peak process-tree RSS `1,156,268,032 B` (`1,102.7 MiB`). Host 1/5/15-minute load averages stayed steady between **`18.28` and `19.64`** throughout the window (sibling Lakeport compile jobs finished before run start; background host services accounted for the steady ~18–19 baseline load).
- **CDP clock calibration (`Chrome/159.0.8154.6`):** 9 round-trip pings, `minRttMs = 0.942 ms`, `medianRttMs = 1.916 ms`, `clockUncertaintyMs = 0.471 ms` (`<= 50 ms` ceiling, `monotonicVerified: true`).

---

## 2. Full `n=100` Benchmark Matrix Results

Every build and interactive sample compiles the real 5-module compiled-Lean `examples/benchmark-conformance` web application (`LakeportAppRoot`, `Domain.Hmr`, `Domain.BenchState`, `Domain.BenchLaws`, `App`; emitted `app_lp2.wasm` `3,031,202` B debug / `460,899` B gzip / `434,788` B brotli, `dist/web` total `6,216,671` B).

| Class | Scope | Classification | ok / rej / fail | min (ms) | p50 (ms) | p95 (ms) | max (ms) | mean (ms) |
|---|---|---|---:|---:|---:|---:|---:|---:|
| `cold_build` | `n=5` repeats (`cold-project`) | `build` | 5 / 0 / 0 | 47,341.2 | 52,500.5 | 65,506.4 | 67,585.9 | 54,688.6 |
| `warm_build` | `n=5` repeats (`warm-project`, shared off) | `build` | 5 / 0 / 0 | 23,169.6 | 26,745.4 | 29,362.6 | 29,697.1 | 26,579.2 |
| `edit_css` | **`n=100` samples** | `live_hmr_css` | 100 / 0 / 0 | 115.6 | 245.5 | 432.4 | 493.9 | 270.7 |
| `edit_view_lp` | **`n=100` samples** | `live_hmr_wasm` | 100 / 0 / 0 | 9,188.3 | 22,835.4 | 25,229.2 | 27,791.1 | 21,393.5 |
| `edit_lean_logic_proof` | **`n=100` samples** | `live_hmr_wasm` | 100 / 0 / 0 | 10,831.8 | 27,976.5 | 34,560.3 | 37,129.4 | 27,482.5 |
| `edit_target_specific` | **`n=100` samples** | `live_hmr_wasm` | 100 / 0 / 0 | 6,964.2 | 18,902.9 | 25,905.9 | 31,145.5 | 18,805.6 |
| `edit_failure_retains_gen` | Lifecycle gate (`n=1`) | `retained_old_generation` | 0 / 1 / 0 | — | — | — | — | — |
| `edit_slow_proof_retains_gen` | Lifecycle gate (`n=1`) | `live_hmr_wasm` | 1 / 0 / 0 | 17,163.9 | 17,163.9 | 17,163.9 | 17,163.9 | 17,163.9 |
| `composition_defer_supersede` | Lifecycle gate (`n=1`) | `live_hmr_wasm` | 1 / 0 / 0 | 25,465.0 | 25,465.0 | 25,465.0 | 25,465.0 | 25,465.0 |

### 2.1 Sub-Phase Breakdown Across `n=100` Edit Classes (`p50 / p95` in ms)

| Edit Class (`n=100`) | `save` | `detect` | `analyze` | `check` | `compile` | `link` | `transfer` | `publish` | `frame` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `edit_css` | 6.0 / 13.9 | 0.0 / 1.0 | 107.5 / 165.4 | — (`n/a`) | — (`n/a`) | — (`n/a`) | 4.7 / 11.5 | 19.6 / 35.5 | 19.2 / 29.3 |
| `edit_view_lp` | 2.9 / 11.0 | 0.0 / 1.0 | 45.5 / 93.8 | 6,480.0 / 7,949.1 | 1,306.0 / 1,884.6 | 8,633.5 / 10,275.1 | 19.8 / 35.1 *(n=46)* | 280.4 / 390.4 | 20.1 / 34.7 |
| `edit_lean_logic_proof` | 2.1 / 7.0 | 0.0 / 1.0 | 47.0 / 83.2 | 10,757.5 / 13,610.7 | 1,901.5 / 2,632.0 | 9,044.0 / 11,083.1 | — *(buffer full)* | 303.7 / 424.9 | 20.6 / 33.5 |
| `edit_target_specific` | 2.8 / 12.7 | 0.0 / 1.1 | 65.5 / 165.6 | 136.5 / 270.4 | 7.0 / 24.1 | 11,203.5 / 15,644.9 | — *(buffer full)* | 182.3 / 272.2 | 19.9 / 41.8 |

*Telemetry note on `transfer`, `instantiate`, and `migrate`:* `boot.mjs` executes Wasm fetch, `WebAssembly.instantiate`, state migration (`lp_hmr_save` / `lp_hmr_restore`), and Wire2 cutover atomically inside `hotSwapWasm`, which is measured on `100/100` samples in every class as `publish` (`182.3–303.7 ms` p50), followed by double-`requestAnimationFrame` presentation verification in `frame` (`19.2–20.6 ms` p50). Separate `transfer` duration relies on browser `PerformanceResourceTiming` entries, whose default 250-entry buffer in a single long-lived page fills after initial boot + 100 CSS swaps + 46 `edit_view_lp` swaps; subsequent samples honestly mark standalone `transfer` (`instantiate`/`migrate` throughout) as `unavailable_from_cli` without omitting any wall time from `publish` or `totalEditToFrameMs`. Similarly, the 250 ms watcher poll interval (`LAKEPORT_DEV_POLL_MS=250`) contributes the expected ~0–250 ms file-change pickup latency inside `totalEditToFrameMs` prior to server rebuild start.

### 2.2 Build Sub-Phases, Cache Accounting & Memory (`n=5` repeats)

| Build Class | `css:load` (p50 ms) | `lower` (p50 ms) | `css:bundle` (p50 ms) | `lean` (p50 ms) | `wasm:link` (p50 ms) | `assets+bundle` (p50 ms) | Lean Cache (hit / miss) | Obj Cache (hit / miss) | Peak Tree RSS (p50 MiB) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `cold_build` | 1.0 | 23.0 | 8.0 | 20,212.0 | 21,472.0 | 1,608.0 | 0 / 5 | 0 / 12 | 1,001.9 |
| `warm_build` | 1.0 | 20.0 | 8.0 | 5,350.0 | 9,703.0 | 1,493.0 | 5 / 0 | 12 / 0 | 314.6 |

### 2.3 Non-Vacuous Interactive State Retention & Lifecycle Gate Evidence

Across all `400/400` edit samples (`edit_css`, `edit_view_lp`, `edit_lean_logic_proof`, `edit_target_specific`) and all `3/3` lifecycle scenarios, the validator verified non-vacuous interactive probes (`countBefore > 0`, `#bench-input` focus retained, non-empty selection `2..8` `forward` retained, scroll offset `top = 96, left = 14` retained within 1 px, `composingAfter === false`, `staleEffectCallbacks === 0`, zero uncaught page errors, zero full-page reloads):

- **`edit_failure_retains_gen` (`rejected_activation` / `retained_old_generation`):** Invalid edit rejected via `bench-telemetry`; generation remained at `301` (`oldGenerationRetained: true`); live counter remained interactive and incremented `996 -> 999` on click (`oldAppResponsive: true`); focus (`#bench-input`), selection (`2..8`), and scroll (`96, 14`) stayed intact; clean recovery succeeded before the next gate.
- **`edit_slow_proof_retains_gen` (`live_hmr_wasm`, `totalEditToFrameMs = 17,163.9 ms`):** While the server spent `8,614 ms` in `check` (`compile = 920 ms`, `link = 4,147 ms`), generation `302` stayed live and responsive (`count 1002 -> 1005` during slow check, `noUnprovedIntermediateActivation: true`), then cut over cleanly to generation `303` preserving counter `1005`, focus, selection, and scroll.
- **`composition_defer_supersede` (`live_hmr_wasm`, `totalEditToFrameMs = 25,465.0 ms`):** Candidate A built during active composition was held back (`deferredWhileComposing: true`, `candidateANeverActivated: true`) and superseded by candidate B (`candidateASuperseded: true`); upon `compositionend` committing `"日本"`, candidate B activated (`generation 303 -> 304`, `candidateBActivatedOnEnd: true`) in **`postCompositionEndToFrameMs = 506.0 ms`** (`frame = 77.8 ms`) while preserving counter `1009`, `#bench-input` focus, committed input `"日本"`, and scroll (`96, 14`).

---

## 3. Comparison Against the 2026-11-25 Baseline

Comparing this final `--require-final` `n=100` baseline (`5a8699ac`, `--max-jobs 2`) directly against the Nov 25 baseline in [benchmark-baseline-100-samples-20261125.md](./benchmark-baseline-100-samples-20261125.md) (`cda01640` / `e18c35c5`, `--max-jobs 4`):

| Class | Nov 25 Scope | Nov 25 p50 / p95 (ms) | Nov 27 Scope (`--require-final`) | Nov 27 p50 / p95 (ms) | p50 Speedup | p95 Speedup |
|---|---|---:|---|---:|---:|---:|
| `cold_build` (`cold-project`) | `n=5` (partial run) | 214,139.9 / 264,133.7 | **`n=5` (FINAL PASS)** | **52,500.5 / 65,506.4** | **4.08x** | **4.03x** |
| `warm_build` (`cold-project`) | `n=5` (partial run) | 108,395.8 / 164,329.4 | **`n=5` (FINAL PASS)** | **26,745.4 / 29,362.6** | **4.05x** | **5.60x** |
| `edit_css` | `n=100` (partial run) | 9,680.3 / 20,101.8 | **`n=100` (FINAL PASS)** | **245.5 / 432.4** | **39.44x** | **46.49x** |
| `edit_view_lp` | `n=3` (`diag-n3`; `0/7` at 90s) | 204,266.0 / 261,859.3 | **`n=100` (FINAL PASS)** | **22,835.4 / 25,229.2** | **8.95x** | **10.38x** |
| `edit_lean_logic_proof` | `n=3` (`diag-n3`) | 203,804.0 / 253,690.7 | **`n=100` (FINAL PASS)** | **27,976.5 / 34,560.3** | **7.28x** | **7.34x** |
| `edit_target_specific` | `n=3` (`diag-n3`) | 93,827.8 / 150,846.5 | **`n=100` (FINAL PASS)** | **18,902.9 / 25,905.9** | **4.96x** | **5.82x** |
| `edit_slow_proof_retains_gen` | `n=1` (`diag-n3`) | 208,669.9 / 208,669.9 | **`n=1` (FINAL PASS)** | **17,163.9 / 17,163.9** | **12.16x** | **12.16x** |
| `composition_defer_supersede` | `n=1` (`diag-n3`) | 27,560.5 / 27,560.5 | **`n=1` (FINAL PASS)** | **25,465.0 / 25,465.0** | **1.08x** | **1.08x** |

### Attribution of Latency Reductions

1. **PR #25 stat-validated SHA-256, closure-receipt, and `llvm-nm` caches (`b7b95949` in `5a8699ac`):**
   - On Nov 25, `edit_css` spent **`9,501.5 ms` p50** in `analyze` re-hashing the runtime closure archive and `.olean` tree on every stylesheet save; with stat-validated `(dev, ino, size, mtime_ns, ctime_ns)` digest and closure caching, `edit_css` `analyze` dropped **88.4x** to **`107.5 ms` p50**, bringing end-to-end CSS HMR (`save -> frame`, including the 250 ms watcher poll granularity) down to **`245.5 ms` p50**.
   - On `edit_target_specific` (where no Lean module source changes), `check` dropped from **`55,421 ms` median** (`10.9s–66.6s` on Nov 25, dominated by repeated `412.9 MiB` toolchain pin and `.olean` SHA-256 verification) down to **`136.5 ms` p50** (**406x** reduction in `check`), leaving Emscripten `wasm-ld` (`link` p50 `11,203.5 ms`) as the primary rebuild cost.
   - On `edit_view_lp` and `edit_lean_logic_proof`, eliminating redundant per-edit closure/pin SHA-256 hashing and `llvm-nm` archive scans reduced `check` to pure incremental `lean` elaboration (`6.48 s` p50 for `App.lp` + `LakeportAppRoot`; `10.76 s` p50 for `Domain.BenchLaws` + `App` + `LakeportAppRoot`) and `link` to `8.63–9.04 s` p50.
2. **Reduced shared-host CPU oversubscription (`load average 18.3–19.6` vs `45–63`):**
   - Even with stricter compiler parallelism (`--max-jobs 2` vs `--max-jobs 4` on Nov 25), avoiding the heavy `4x–5x` host CPU oversubscription present on Nov 25 eliminated the multi-minute tail spikes (`p95 / p50` ratio is now **`1.10x–1.37x`** across all three Wasm edit classes).

---

## 4. Measurement Boundaries & Explicit Non-Claims

1. **Compositor-commit proxy vs physical display scanout:** Every `totalEditToFrameMs` measurement uses headless Chromium double-`requestAnimationFrame` (`rAF1` pre-paint -> `rAF2` post-compositor-commit) after verified DOM/computed-style mutation (`method: "headless-chromium-double-raf-commit-upper-bound-proxy"`, `sseIsPresentation: false`, `domMutationIsPresentation: false`, `isPhysicalDisplayScanout: false`). Physical display scanout (`physicalDisplayGate: "separate-unrun-gate"`) is not measured by headless Chromium.
2. **Synthetic CDP IME vs physical OS/hardware IME:** `composition_defer_supersede` dispatches synthetic DOM `CompositionEvent` and `InputEvent` sequences over CDP (`imeInputMethod: "synthetic-cdp-dom-composition-events"`, `isPhysicalOsIme: false`). It verifies Lakeport's browser-runtime deferral, candidate supersession, and post-`compositionend` cutover contracts, not physical OS/hardware CJK IME pipelines (`physicalImeHardwareGate: "separate-unrun-gate"`).
3. **Unsigned local build provenance (`cryptographicallySigned: false`):** `cli-receipt.json` (`observed-local-build-receipt`) executes structured `argv` (`shell: false`), hashes the 67-file CLI input closure, 16-file runtime-asset closure, compiler binaries, build logs, and output CLI binary, and revalidates an immutable bound CLI copy 14 times across the run. It guards against stale binaries, accidental drift, and mid-run replacement on an honest local host, not adversarial forgery (SLSA/Sigstore) or formal verification of the C/Emscripten/V8 toolchain.
4. **Workload & target scope:** Percentiles bind to the 5-module compiled-Lean `examples/benchmark-conformance` web target (`target: "web"`, `profile: "dev"`, loopback HTTP/SSE, `Chrome/159.0.8154.6`) on this 12-core Linux `x86_64` host under `--max-jobs 2` and steady host load `~18.3–19.6`. Larger module graphs, `--release` LTO/`wasm-opt` builds, remote network links, and native desktop/mobile targets have distinct rebuild and reload characteristics.
