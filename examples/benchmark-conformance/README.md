# `examples/benchmark-conformance` — Real Compiled-Lean Benchmark Conformance Fixture

This directory is a real Lakeport `.lp` + Lean 4.35 application authored using existing `StyledApp` and `[lakeport]` `hmrSave`/`hmrLoad`/`hmrLaw` APIs so `tools/benchmarks/run-benchmark.mjs` can measure real Lakeport build and edit-to-render behavior without invasive edits to `examples/workspace-board`.

## What It Provides

- **Compiled Lean Wasm transitions (`src/Domain/BenchState.lean`)**: Pure `BenchState` (`count`, `commit`, `draft`) with `benchStepDelta`, `benchLogicTag`, and `theorem benchStepDelta_pos : benchStepDelta > 0 := by decide` inside the bounded `LP_BENCH_LOGIC_START`..`LP_BENCH_LOGIC_END` region.
- **Kernel-checked invariants (`src/Domain/BenchLaws.lean`)**: Proves `increment_strictly_increases`, `increment_preserves_draft`, `edit_preserves_count`, and `reset_clears_count` without `sorry` or custom axioms.
- **Proof-backed HMR codec (`src/Domain/Hmr.lean`)**: Implements `save`, `load`, and `theorem law (s : BenchState) : load (save s) = some s` (using `Lakeport.DataCodec.utf8_roundtrip`) so live Wasm HMR swaps preserve Lean domain state across generations.
- **Stable DOM probes (`src/App.lp` & `app.css`)**: Sets `id="bench-input"` and `id="bench-scroll"` (which `packages/lakeport-web` `dom-renderer.mjs` keys on for focus/selection/scroll restoration) alongside `data-bench-root`, `data-bench-view-marker`, `data-bench-logic-tag`, `data-bench-step-delta`, `data-bench-inc`, `data-bench-state`, `data-bench-id`, and `data-bench-style-probe`.

## Current Verification Status (Unrun Gate)

- **Statically checked against current Lakeport compiler/runtime APIs**: `LeanCompile.lean`, `Project.lean`, `LpTsx.lean`, `Init.lean`, `LakeportStyle/App.lean`, `LakeportDataCodec/Prim.lean`, and `dom-renderer.mjs`.
- **Compile & runtime execution**: **UNRUN GATE** — intentionally not compiled during the independent harness review while CLI build owner `587a9eec` holds active build ownership. The measurement owner must run `lakeport check examples/benchmark-conformance` and `lakeport build web examples/benchmark-conformance` with a receipt-bound current `lakeport` CLI binary before executing real benchmark sweeps.
