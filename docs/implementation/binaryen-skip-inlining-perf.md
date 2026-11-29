# Binaryen `--skip-pass=inlining-optimizing` Runtime Performance Measurement

**Date:** 2026-11-29  
**Branch:** `t3/measure-binaryen-skip-inlining`  
**Toolchain:** Emscripten `emsdk-3.1.44` / Binaryen 114, Lean 4.35.0, consumer CLI `lakeport 1.0.0`  
**Browser:** Headless Chromium `Chrome/159.0.8154.6` on Linux x86_64 (CDP over Node 22 WebSocket, zero npm dependencies)  
**Verdict:** **Small cold/baseline regression (~2–4% on cold-context Chromium steady-state steps; ~0–1% once V8 TurboFan tiers up; startup flat to slightly faster)**, with noisy host load (1-min load 8.3–19.8, median 13.7 — above the ~8 quiet threshold). Skipping `inlining-optimizing` cuts `em++` link wall time by **19.0 s (-30.6%)** and reduces post-strip Wasm size by **33.6 KB raw (-1.41%) / 7.0 KB gzip -9 (-1.56%) / 5.1 KB brotli q11 (-1.55%)** with **identical DOM output and zero errors across 80 runs**.

---

## 1. Workload Selection

- `examples/lakeport-chat` was tried first and failed in `discover` (`module LakeportEffects is defined by both lakeport-effects and lakeport-effects`).
- **`examples/workspace-board`** (Kanban board + `LakeportRouter` + `MotionLab` + `ui-kit`) is the largest example that builds cleanly with `lakeport build web --release` (2,368,921 B release Wasm vs 2.78 MB debug Wasm for `motion-virt-showcase` and 3.19 MB debug Wasm for `workspace-board`). It was built using the consumer-install environment (`make-consumer-env.sh`), which uses the exact release CLI and `emsdk-3.1.44` / Binaryen 114 bundle.
- Pure Lean Wasm `client.dispatch` accounts for **~83%** of total steady-state step wall time on this workload, making it sensitive to Wasm code-generation differences rather than JS/DOM overhead.

---

## 2. Build, Link, and Bundle-Size Results

Exact `em++` arguments were taken from `examples/workspace-board/.lakeport/build/web/build-manifest.json` (`phases.link.link_argv`, dropping the `flock`/`timeout` prefix) and re-run twice with `EMCC_CORES=1` and identical `EM_CACHE`, `EM_CONFIG`, `EMSDK`, `TMPDIR`, and `PATH`:

- **`base`**: `link_argv` as-is (`em++ -Oz …`).
- **`skipinl`**: `link_argv` + `-sBINARYEN_EXTRA_PASSES=--skip-pass=inlining-optimizing`.
- **Post-processing (both variants):** exact release strip pass without re-running `-Oz`:
  ```bash
  wasm-opt --enable-exception-handling --enable-sign-ext --enable-mutable-globals \
    --strip-debug --strip-producers in.wasm -o out.wasm
  ```

| Metric | `base` | `skipinl` | Delta |
| --- | ---: | ---: | ---: |
| `em++` wall time (s) | 61.923 | 42.958 | **-18.965 s (-30.6%)** |
| Load avg (1m) before → after `em++` | 12.60 → 21.28 | 20.64 → 20.99 | *(higher load on `skipinl`)* |
| Pre-strip Wasm (B) | 2,891,297 | 3,039,676 | +148,379 B (+5.13%) |
| `wasm-opt --strip-*` time (s) | 0.831 | 0.972 | +0.141 s |
| **Post-strip Wasm raw (B)** | **2,381,481** | **2,347,852** | **-33,629 B (-1.41%)** |
| **Post-strip Wasm `gzip -9` (B)** | **450,741** | **443,710** | **-7,031 B (-1.56%)** |
| **Post-strip Wasm `brotli q11` (B)** | **325,356** | **320,302** | **-5,054 B (-1.55%)** |
| `app_lp2.js` raw / `gzip -9` / `brotli q11` (B) | 75,175 / 20,261 / 18,049 | 75,175 / 20,261 / 18,049 | 0 B *(different SHA-256)* |

SHA-256 verification confirmed both `.js` and `.wasm` differ between variants:
- `base`: `app_lp2.js` `1b3e89cc…`, `app_lp2.wasm` `d8ed44e6…`
- `skipinl`: `app_lp2.js` `e208a80a…`, `app_lp2.wasm` `39c1b60d…`

Each `dist/web` copy replaced both `wasm/app_lp2.{js,wasm}` and the content-hashed `wasm/app_lp2-305f46ee.{js,wasm}` actually referenced by `index.html`, and deleted stale `wasm/*.{gz,br}` files. Both directories were served on separate localhost ports via `lakeport serve <dist> --host 127.0.0.1 --port <port>`, and HTTP responses were SHA-256 verified before benchmarking.

---

## 3. Headless Chromium Runtime Results

### Methodology

- **Isolation:** Each run opens a fresh `Target.createBrowserContext` with `Network.setCacheDisabled(true)` so HTTP cache, storage, and per-context state start cold.
- **Interleaving:** Two counterbalanced passes of 20 pairs each (**40 pairs = 80 isolated Chromium runs total**):
  - Pass 1: 20 × A/B (`base`, then `skipinl`), load 1m range 12.49–19.79 (median 16.3).
  - Pass 2: 20 × B/A (`skipinl`, then `base`), load 1m range 8.33–15.56 (median 12.2).
- **Startup metric (`mountMs`):** `performance.now()` (relative to navigation start) captured by an early `MutationObserver` injected via `Page.addScriptToEvaluateOnNewDocument` when `globalThis.__LAKEPORT__?.stats.installed >= 1`, `#lakeport-status.hidden === true`, and `#lakeport-root` has rendered children.
- **Steady-state workload (N = 240 measured dispatches/run, 9,600/variant across 40 runs):**
  - Untimed setup: add 3 tasks (total 10 tasks on board across High/Medium/Low priorities).
  - 120 live search/filter/priority dispatches (10 rounds × 8 progressive search inputs exercising `Domain.Board.containsCI` over `List Char`, 3 filter chip clicks, 1 priority toggle).
  - 60 column relocations (`session.drop(taskId, colCode)` across all 10 tasks and 3 columns).
  - 60 route/sheet transitions (10 rounds × `/motion`, `/router`, `/router/stack/1`, `/router/stack/2`, `/board/task/:id`, `/board`).
  - Instrumentation wraps `session.client.dispatch` (Lean Wasm `step` + `view` + diff + Wire2 encode) and `session.client.acceptCanonical` (C Wasm `lp_web_accept` + `lp_web_project` + JSON parse) in-page without modifying app or CLI code.

### Summary Table (Headless Chromium `Chrome/159.0.8154.6`)

| Metric | Pass | `base` median (IQR) | `base` p95 | `skipinl` median (IQR) | `skipinl` p95 | Median Δ | Paired median Δ [95% boot CI] | `skip > base` |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **Startup `mountMs` (ms)** | Pass 1 (A/B, n=20) | 652.8 (139.0) | 784.2 | 651.7 (268.9) | 843.2 | -0.17% | -4.75% [-24.8%, +10.4%] | 7/20 |
| **Startup `mountMs` (ms)** | Pass 2 (B/A, n=20) | 379.0 (159.2) | 896.1 | 385.5 (176.3) | 916.6 | +1.70% | +1.71% [-17.8%, +17.3%] | 11/20 |
| **Startup `mountMs` (ms)** | **Combined (n=40)** | **515.3 (313.9)** | **894.1** | **477.5 (296.7)** | **905.4** | **-7.34%** | **-3.31% [-12.7%, +8.3%]** | **18/40** |
| **Total 240 steps (ms)** | Pass 1 (A/B, n=20) | 10,902.0 (1,409) | 13,906 | 11,289.5 (1,936) | 14,207 | +3.55% | +5.70% [-1.4%, +11.4%] | 12/20 |
| **Total 240 steps (ms)** | Pass 2 (B/A, n=20) | 8,312.7 (2,068) | 10,637 | 8,458.1 (2,310) | 11,124 | +1.75% | +3.35% [-3.9%, +8.8%] | 12/20 |
| **Total 240 steps (ms)** | **Combined (n=40)** | **9,908.6 (2,607)** | **13,077** | **10,120.7 (2,757)** | **13,051** | **+2.14%** | **+4.23% [-0.9%, +8.6%]** | **24/40** |
| **Wasm `client.dispatch` (ms)** | Pass 1 (A/B, n=20) | 9,046.5 (1,201) | 11,506 | 9,287.1 (1,571) | 11,809 | +2.66% | +5.30% [-0.5%, +11.1%] | 14/20 |
| **Wasm `client.dispatch` (ms)** | Pass 2 (B/A, n=20) | 6,885.1 (1,663) | 8,773 | 7,086.7 (1,794) | 9,420 | +2.93% | +3.47% [-3.1%, +10.9%] | 12/20 |
| **Wasm `client.dispatch` (ms)** | **Combined (n=40)** | **8,241.7 (2,197)** | **10,849** | **8,472.6 (2,279)** | **10,766** | **+2.80%** | **+3.84% [-0.1%, +10.5%]** | **26/40** |
| **Wasm `acceptCanonical` (ms)** | **Combined (n=40)** | **587.5 (144.8)** | **765.9** | **593.2 (189.3)** | **804.4** | **+0.97%** | **+1.05% [-5.3%, +7.7%]** | **20/40** |
| Per-dispatch median (run med, ms) | Combined (n=40) | 41.50 (12.16) | 52.02 | 42.15 (14.06) | 53.75 | +1.57% | +2.48% [-1.6%, +8.4%] | 23/40 |
| Per-dispatch p95 (run p95, ms) | Combined (n=40) | 79.70 (20.34) | 103.60 | 83.61 (23.39) | 111.81 | +4.90% | +3.89% [-2.0%, +9.7%] | 24/40 |
| Wasm-only per-dispatch p95 (ms) | Combined (n=40) | 67.73 (18.82) | 89.47 | 72.32 (19.35) | 91.68 | +6.77% | +5.72% [-0.8%, +14.4%] | 25/40 |

*Pooled per-dispatch distributions (4,800 dispatches/variant per pass):*
- Pass 1: total median 44.50 → 47.20 ms (+6.07%), p95 94.80 → 96.20 ms (+1.48%); Wasm-only median 36.10 → 37.80 ms (+4.71%), p95 81.40 → 81.00 ms (-0.49%).
- Pass 2: total median 33.60 → 34.50 ms (+2.68%), p95 74.60 → 77.90 ms (+4.42%); Wasm-only median 27.35 → 27.80 ms (+1.65%), p95 63.51 → 67.10 ms (+5.66%).

### Per-Action Breakdown (Combined 40 Pairs, Wasm `client.dispatch`)

| Action kind (dispatches/run) | `base` median (ms) | `skipinl` median (ms) | Median Δ | Paired median Δ |
| --- | ---: | ---: | ---: | ---: |
| `search` (80) | 1,973.7 | 2,082.1 | +5.49% | +2.21% |
| `filter` (30) | 1,180.1 | 1,163.7 | -1.39% | +2.66% |
| `priority` (10) | 522.5 | 564.3 | +8.00% | +3.36% |
| `drop` (60) | 3,209.1 | 3,420.8 | +6.60% | +5.50% |
| `route` (60) | 1,278.7 | 1,289.2 | +0.82% | -4.96% |

### Supplementary V8 Tier Isolation (Node 22 `process.cpuUsage()`)

Because host load stayed above 8 throughout the session (8.3–19.8 due to concurrent background jobs on the 12-core machine), we cross-checked the exact same two `.wasm`/`.js` binaries and dispatch sequence in headless `LakeportSession` under Node 22 (same V8 Wasm engine) using thread CPU time (`process.cpuUsage().user`, which excludes OS scheduler wait):

| V8 mode | Metric | `base` | `skipinl` | Delta |
| --- | --- | ---: | ---: | ---: |
| `--no-liftoff` (TurboFan AOT) | Module compile + init user CPU | 2,098.8 ms | 1,734.8 ms | **-17.34%** |
| `--no-liftoff` (TurboFan, 12 valid batches) | 120-step batch user CPU median (IQR) | 3,949.8 ms (531.3) | 3,894.4 ms (438.4) | **-1.40%** (paired med **+1.34%**, 7/12 slower) |
| `--liftoff-only` (Baseline JIT) | Module compile + init user CPU | 143.8 ms | 158.8 ms | +10.41% |
| `--liftoff-only` (Baseline, 6 batches) | 120-step batch user CPU median (IQR) | 6,695.2 ms (1,005.5) | 7,143.1 ms (565.9) | **+6.69%** (paired med **+3.02%**, 4/6 slower) |
| Default tiered (15 cold instantiations, shared isolate) | 240-step user CPU median (IQR) | 9,914.6 ms (1,919.0) | 9,689.2 ms (2,032.6) | **-2.27%** |

This explains the Chromium observations cleanly:
1. Once V8 TurboFan compiles hot functions, V8's own JIT inliner recovers nearly all of Binaryen's skipped inlining (~0–1% difference, well within noise), while TurboFan compile CPU drops by **-17.3%** because un-inlined functions are smaller.
2. On cold isolated page loads in Chromium, early dispatches execute partially under Liftoff (V8's non-inlining baseline compiler) while TurboFan tiers up in the background under load, producing a consistent **~2–4%** slowdown (`+2.80%` median / `+3.84%` paired median on Wasm `client.dispatch`, `t = +2.13` across 40 pairs).

---

## 4. Correctness Check

Across all **80 Chromium runs** (40 `base`, 40 `skipinl`):
- **DOM equivalence:** Every run produced the exact same `#lakeport-root` `innerHTML` SHA-256 (`b2d4716e7568237daeaebf060d15199a511fa8d1a08c347d4e1c0866b3e1c68f`) and mirror node count (`331`) after draining `commandAck` save timers.
- **Errors:** `0` uncaught page exceptions, `0` console errors, `0` unhandled rejections, `0` refused dispatches.

---

## 5. Reproducibility Commands

```bash
# 1. Consumer env + base release build
MYTASK=~/.cache/lakeport/tasks/agent-dx-binaryen-perf-20261129
~/.cache/lakeport/tasks/agent-dx-parity-20261129/make-consumer-env.sh "$MYTASK/consumer"
source "$MYTASK/consumer/env.sh"
nice -n 10 lakeport build web <repo>/examples/workspace-board --release

# 2. Link base & skipinl from build-manifest.json phases.link.link_argv (EMCC_CORES=1)
#    and strip both with:
wasm-opt --enable-exception-handling --enable-sign-ext --enable-mutable-globals \
  --strip-debug --strip-producers app_lp2.wasm -o app_lp2.stripped.wasm

# 3. Copy dist/web to dist-base and dist-skipinl, swap wasm/app_lp2.{js,wasm} and
#    wasm/app_lp2-305f46ee.{js,wasm}, delete wasm/*.{gz,br}, serve both with lakeport serve,
#    and run interleaved headless Chromium CDP benchmark:
node "$MYTASK/bench.mjs" "http://127.0.0.1:$PORT_BASE/" "http://127.0.0.1:$PORT_SKIP/" 20 "$MYTASK/bench-run1.json"
node "$MYTASK/bench.mjs" "http://127.0.0.1:$PORT_BASE/" "http://127.0.0.1:$PORT_SKIP/" 20 "$MYTASK/bench-run2.json" --reverse
```

---

## 6. Verdict and Caveats

### Verdict

**Small cold/baseline runtime regression (~2–4% in cold-context Chromium; ~0–1% once TurboFan tiers up; startup flat to slightly faster) in exchange for -30.6% `em++` link time (-19.0 s) and -1.4% to -1.6% smaller shipped Wasm.**

- For the **default `lakeport build web --release`** experience, the link-time and bundle-size savings are large and deterministic, startup is flat-to-faster, and warmed-up V8 TurboFan throughput is within noise (~0–1%).
- However, this is **not strictly zero cost** during cold/baseline execution: both counterbalanced Chromium passes independently leaned slower for `skipinl` (+2.66% and +2.93% median Wasm dispatch; combined paired mean `+4.74% ± 4.36%`, `t = +2.13`), and Liftoff-only execution was +3.0% paired / +6.7% median slower.
- **Recommendation:** Safe to adopt as the default release web link flag for developer/CI speed and smaller downloads, provided we keep the option to re-enable full inlining (e.g. a future `--max-opt` or full-opt profile) if peak non-tiered / compute-heavy Wasm throughput becomes critical.

### Caveats & Unverified Gates

- **High machine load (noisy):** 1-minute host load was **8.33–19.79 (median 13.7)** throughout both Chromium passes (> 8 threshold) due to concurrent background workloads on the shared 12-core machine. Paired 95% confidence intervals remain wide (~±4–5% on steady-state dispatch, ~±10% on startup). Repeat on a quiet machine (load < 4) if a tighter bound on the ~2–4% cold-context delta is needed.
- **Browser & platform scope (UNVERIFIED):** Only **headless Chromium (`Chrome/159.0.8154.6`) on Linux x86_64** (plus Node 22 V8) was measured. **Firefox (SpiderMonkey)**, **Safari / WebKit (JSC BBQ/OMG — especially iOS Lockdown Mode without JIT)**, mobile CPUs, and **native targets** were not measured.
- **Single app measured:** Only `examples/workspace-board` was measured (`examples/lakeport-chat` failed in `discover`; `examples/motion-virt-showcase` was not separately benchmarked).
- **Precompressed transfer timing:** Precompressed `.gz`/`.br` files were removed under `wasm/` to prevent stale-cache mismatches; real-world WAN fetch latency would slightly favor `skipinl` by ~5.1 KB brotli / ~7.0 KB gzip (~1.5%).
