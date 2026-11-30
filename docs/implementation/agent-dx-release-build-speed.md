# Release web build speed (WS2): where the 1245 s link went and what changed

Date: 2026-11-29. Plan: [agent-lifecycle-parity-plan.md](agent-lifecycle-parity-plan.md) (L1, L10, WS2).
Machine: t3-dev, 12 cores, shared with other agents, so every number below carries its 1-minute load average.
The workload is the `mobile` template probe from the benchmark canary. It is built by the exact consumer install the
benchmark agent used (release CLI `0.0.0-starter.1`, runtime bundle `lakeport.runtime-bundle/2`) in an isolated copy of the
canary environment. Caches start empty unless a row says otherwise. Raw logs are kept under
`~/.cache/lakeport/tasks/agent-dx-parity-20261129/logs/`.

## Root cause of L1

The "link" was mostly not linking. The bundle's `runtime/em-cache/sanity.txt` holds the producer machine's line
`3.1.44-git|/home/ubuntu/.cache/lakeport-web-runtime/emsdk-3.1.44/upstream/bin|17.0`. On a consumer install,
Emscripten computes `3.1.44|<consumer emsdk>/upstream/bin|17.0`, logs "config changed, clearing cache"
(`tools/shared.py` `check_sanity`), erases the seeded cache, and rebuilds libc, libc++, libc++abi and compiler-rt.
`EMCC_CORES=1` makes that rebuild serial, and it happens inside the first `emcc`/`em++` call of the build. That call is
reported under `wasm:link`.

Evidence:
- In the benchmark canary's task em-cache, the rebuilt `libc.a` has mtime 16:33 and `libc++-except.a` 16:38, both during
  the link (machine load 55–60).
- The reproduction below rebuilt the sysroot from 18:46:31 to 18:50:59 (268 s of the 299 s link).

The clang binary is identical in both installs: sha256 `f4bb666d…`. Only the version suffix and the path differ.

Profile of a warm release em++ link (`EMCC_DEBUG=1`, load 6.5):

| em++ block | seconds |
|---|---|
| wasm-ld (incl. LTO codegen of the app bitcode) | 1.2 |
| metadata + JS glue | 1.8 |
| Binaryen `wasm-opt --post-emscripten -Oz` (6.6 MB → 2.75 MB with names) | 43.8 |
| `minify_wasm` | 4.3 |
| total | 51.2 |

Lakeport then ran a second full `wasm-opt -Oz` (10.6 s). On the result of Emscripten's pass:

| Post-link step | wall | bytes | gzip |
|---|---|---|---|
| second `-Oz` + strip (old default) | 10.6 s | 2 258 550 | 416 631 |
| strip names/producers only (new default) | 0.7 s | 2 270 980 | 417 360 |

Lever conclusions, all measured:
- **LTO is not the cost.** LTO codegen is part of the 1.2 s wasm-ld block, so making ThinLTO or no-LTO the default would
  gain nothing. Release keeps LTO.
- **Binaryen `-O2` instead of `-Oz`** in Emscripten's pass is 40.0 s vs 45.5 s at load 17. That isn't worth the size, so
  it is not changed.
- **Pre-linking or pre-optimising the runtime closure** cannot remove the remaining Binaryen time while the app links
  statically into one module. Binaryen optimises the final module, and the closure is most of it. Splitting the runtime
  into a separately optimised module is an ABI and architecture change, and it is not proposed here.
- Release brotli q11 on the 2.2 MB wasm takes about 7 s. It ran twice, once for `app_lp2.wasm` and again for its
  byte-identical content-hashed copy.

## Changes

1. **em-cache sanity reconciliation** (`WasmCache.reconcileEmCacheSanity`, called from `ensureWarmEmCache`). A stale
   `sanity.txt` is removed only when the recorded compiler identity matches the local one, so Emscripten regenerates it
   instead of erasing the archives. The match uses the `lakeport.em-cache/1` provenance record (clang sha256 + exact
   version, archive hashes checked) when the bundle ships one; WS1 adds it. Otherwise it uses a legacy match on clang
   major.minor + the Emscripten version without the `-git` suffix, labelled `legacy-version-match` in the build report.
   Any other mismatch is left for Emscripten to clear, and the build prints an explicit warning that the sysroot will be
   rebuilt. The build report gains `emCache {reusable, seed, sanity{status,basis,recorded,detail}}`. `#guard` checks in
   `WasmCache.lean` cover the decision function on the benchmark's exact line.
2. **Single Binaryen optimisation pass by default.** The post-link step regenerates the symbol map and strips names and
   producers. `--size-max` (implied by `--distribute`) restores the second `-Oz`. The report's `phases.link.wasm_opt`
   records `size_max`.
3. **Content-addressed release link cache** (`WasmCache.linkCacheKey/Restore/Store`, `runtime-cache/link-web-release/`,
   16 entries). The key hashes the link argv with every input file replaced by its sha256, the post-link step, the
   Emscripten identity (version file, emsdk path, clang/wasm-opt/wasm-ld sha256) and the sysroot archives. A hit skips
   em++ and wasm-opt only, and every export, symbol and P2-1 audit still runs on the restored bytes. The report gains
   `linkCache {enabled, hit, key}`. Dev builds are unchanged; the edit-loop thread owns them.
4. **Compress once.** Content-hashed copies reuse their source's `.gz`/`.br` when the bytes are identical, and brotli
   outputs are cached by content sha256 (`runtime-cache/br-q<quality>/`, 512 entries).

## Results

| Build (consumer env, mobile template) | before (benchmark CLI) | after | load before / after |
|---|---|---|---|
| cold release, empty caches | **342.0 s** (link 299 s) | **66.3 s** (link 32.8 s) | 2.0→4.0 / 3.5→6.2 |
| ↳ em-cache fix alone | | 77.4 s | 4.5→5.4 |
| warm machine, fresh project dir, release | 65.4 s | **17.9 s** (link cache hit) | 4.7 / 6.2 |
| one-line `App.lp` edit, release | 56.1 s | 53.8 s (em++ 33.7 s) | 7.1 / 6.1 |
| no-op rebuild, release | 66.6 s | **8.8 s** | 5.0 / 7.2 |
| cold dev (`build web`, no `--release`) | **315.4 s** (link 287 s) | **26.1 s** | 5.7 / 4.0 |
| dev, one-line edit / no-op | — | 14.8 s / 9.9 s | 3.5 / 3.7 |

Targets:
- cold release ≤ 3 min: met (66 s);
- cold dev ≤ 60 s: met (26 s);
- incremental release ≤ 30 s: met for no-op and unchanged-input rebuilds (8.8 s / 17.9 s), **not met for an edited
  release build** (53.8 s at load 6). Almost all of the edited case is Emscripten's whole-module Binaryen `-Oz`
  (below). Agents should iterate with dev builds (15 s per edit here) or `lakeport dev`, and use `--release` for the
  final artifact.

The default release wasm grows from 2 258 550 to 2 270 980 B (+0.55%; gzip +0.17%) because the second `-Oz` pass is
now opt-in (`--size-max`).

## Binaryen profile (follow-up)

Emscripten's exact invocation was replayed on the saved pre-optimisation module (6.47 MB, mobile template) with
`--debug=pass`. Debug mode validates after every pass, which doubles the wall time to 79.7 s; the shares still hold.

| top-level pass | share |
|---|---|
| `dae-optimizing` (dead-argument elimination + re-optimising changed functions) | 56.7% |
| `inlining-optimizing` | 25.5% |
| every other pass | ≤ 2.9% each |

Without debug output, on the same module (sizes after Lakeport's strip step):

| variant | wasm-opt wall | bytes | gzip |
|---|---|---|---|
| Emscripten default `-Oz` | 29.1 s (load 4.8) | 2 322 712 | 399 116 |
| `--skip-pass=dae-optimizing` | 19.1 s (6.3) | 2 349 085 | 402 562 |
| `--skip-pass=inlining-optimizing` | 20.7 s (7.4) | 2 286 711 | 391 347 |

wasm-opt 114 accepts a single `--skip-pass`.

Through the real em++ link (`-sBINARYEN_EXTRA_PASSES=--skip-pass=inlining-optimizing`), the result is 29.7 s against
37.5 s and 48.5 s for two baseline runs (load 7–13). Final output 2 237 349 B vs 2 270 980 B, gzip 410 876 vs 417 364,
brotli 295 550 vs 300 942. Skipping the inliner is faster *and* smaller here.

**Runtime check** ([binaryen-skip-inlining-perf.md](binaryen-skip-inlining-perf.md); `examples/workspace-board`, headless Chromium, 40 counterbalanced pairs, load 8–20, so noisy):
- em++ link −30.6%, wasm gzip −1.56%;
- startup flat;
- steady-state `client.dispatch` +2.8% median (paired mean +4.7% ± 4.4%, t ≈ 2.1, 26/40 pairs slower);
- Node V8 cross-check: TurboFan flat (−1.4% median), Liftoff +6.7%.

The regression is small but not within noise, so the **default is unchanged**: release builds keep Binaryen's inliner, and
runtime speed wins over link time for shipped artifacts. **No opt-in flag either** (Russell, 2026-11-30): a release flag
that changes runtime speed is easy to ship by accident, and agents iterate with dev builds (15 s per edit) anyway. A quiet-machine and Safari/Firefox re-check would be needed before any default change.
A newer Binaryen would also have DAE and inlining improvements, but that means re-pinning emsdk 3.1.44,
which changes the toolchain and the release bundle (WS1) and has not been evaluated.
The em-cache fix leaves the output byte-identical: `app_lp2.wasm` sha256 `3fa52328…` and `app_lp2.js` `1b3e89cc…` before
and after. During the benchmark, at load 55–60, the same rebuild cost about 20 minutes.

Remaining time is outside the link. The per-app Lean compile (`lean` phase, 9–17 s cold) is the check pipeline, owned by
the WS2b check-speed work. Emscripten's own Binaryen pass takes 25–45 s depending on load.

## With the check-speed work merged (WS2b, `t3/speed-up-check`)

Merged CLI `b7709639`, consumer env, mobile template. WS2b's own profile and before/after tables are in
[check-speed-profile.md](check-speed-profile.md).

| Command | before (benchmark CLI) | after | load |
|---|---|---|---|
| `lakeport check`, cold | 17.8 s | **9.8 s** | 7.5 / 8.0 |
| `lakeport check`, no-op | — | **0.37 s** | 8.2 |
| `lakeport check`, one-line `App.lp` edit (all gates) | 8.9 s | **3.6 s** | 7.6 / 8.2 |
| release build, one-line `App.lp` edit | 56.1 s | **40.2 s** | 7.1 / 9.4 |
| release build, no-op | 66.6 s | **3.6 s** | 5.0 / 9.1 |

The edited release build is still above the 30 s target (em++ 27 s of the 40 s; see the Binaryen section above).

## No automatic LTO fallback

Before, a failed release LTO build retried without `-flto` and printed only a warning. That happened even for failures
that had nothing to do with LTO; WS1 hit one when the Emscripten sanity check failed on a bad `NODE_JS`. The CLI now
never drops LTO on its own:
- a failed release build fails, with a hint that `--no-lto` exists;
- `--no-lto` (web `--release` only) is the explicit opt-out;
- the build report's `lto {enabled, reason}` and the final summary line (`build web (release, lto=off)`) record the
  choice.
