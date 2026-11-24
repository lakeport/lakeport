# `examples/benchmark-conformance` — Real Compiled-Lean Benchmark Conformance Fixture

This directory is a real Lakeport `.lp` + Lean 4.35 application authored using existing `StyledApp` and `[lakeport]` `hmrSave`/`hmrLoad`/`hmrLaw` APIs so `tools/benchmarks/run-benchmark.mjs` can measure real Lakeport build and edit-to-render behavior without invasive edits to `examples/workspace-board`.

## What It Provides

- **Compiled Lean Wasm transitions (`src/Domain/BenchState.lean`)**: Pure `BenchState` (`count`, `commit`, `draft`) with `benchStepDelta`, `benchLogicTag`, and `theorem benchStepDelta_pos : benchStepDelta > 0 := by decide` inside the bounded `LP_BENCH_LOGIC_START`..`LP_BENCH_LOGIC_END` region.
- **Kernel-checked invariants (`src/Domain/BenchLaws.lean`)**: Proves `increment_strictly_increases`, `increment_preserves_draft`, `edit_preserves_count`, and `reset_clears_count` without `sorry` or custom axioms.
- **Proof-backed HMR codec (`src/Domain/Hmr.lean`)**: Implements `save`, `load`, and `theorem law (s : BenchState) : load (save s) = some s` (using `Lakeport.DataCodec.utf8_roundtrip`) so live Wasm HMR swaps preserve Lean domain state across generations.
- **Stable DOM probes (`src/App.lp` & `app.css`)**: Sets `id="bench-input"` and `id="bench-scroll"` (which `packages/lakeport-web` `dom-renderer.mjs` keys on for focus/selection/scroll restoration) alongside `data-bench-root`, `data-bench-view-marker`, `data-bench-logic-tag`, `data-bench-step-delta`, `data-bench-inc`, `data-bench-state`, `data-bench-id`, and `data-bench-style-probe`.

## Current Verification Status (Diagnostic Bootstrap Passed; Final Measurement Gate Pending)

- **Compiled Lean 4.35.0 typecheck (`lakeport check`)**: **PASSED (diagnostic bootstrap)** — 5 modules (`Domain.BenchState`, `Domain.BenchLaws`, `Domain.Hmr`, `App`, `LakeportAppRoot`) checked in `14.5s` using borrowed read-only CLI `3e7aca69` and staged full 219-module `StyledApp` closure (`unify-history.drzeyr/root-promotion/closure`). **Cross-owner blocker:** fresh Entry2 closure (`integration-validation-20261122/closure`) omits 43 modules (`Lakeport.Core.Component`, `LakeportMemo.*`, `LakeportAppMemo.*`, `LakeportStyle.*`) and fails in `imports`.
- **Independent Lean 4.35.0 kernel axiom audit (`#print axioms`)**: **PASSED (10/10)** — all theorems (`Domain.BenchState.benchStepDelta_pos`, `Domain.BenchLaws.*`, `Domain.Hmr.law`) and root exports (`App.app`, `LakeportAppRoot.{app,checkpoint,restore}`) depend exclusively on standard Lean axioms (`propext`, `Classical.choice`, `Quot.sound` or none); **zero** `sorryAx`, `Lean.ofReduceBool`, `Lean.trustCompiler`, or custom axioms.
- **Real WebAssembly build (`lakeport build web`)**: **PASSED (diagnostic bootstrap)** — built real `app_lp2.wasm` (`1,430,622 B` / `254,921 B` gz, SHA-256 `b0700b76...`) and `app_lp2.js` (`154,130 B`) in `28.7s` using `61d72340` `web-runtime/boot.mjs` and `packages/lakeport-web/host/lakeport_runtime.c`.
- **Live `lakeport dev` / final `n >= 100` measurement**: **PENDING** current-HEAD observed CLI build + proof-admission repair, Entry2 closure parity, `boot.mjs:1947` IME composition supersession fix, and `>= 16 GiB` cgroup headroom; see `docs/implementation/benchmark-fixture-readiness.md`.
