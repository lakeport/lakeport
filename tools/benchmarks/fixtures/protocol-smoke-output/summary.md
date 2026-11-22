# Lakeport Benchmark Run Summary

- **Evidence Class:** `protocol-fixture-NOT-lakeport-timings` (`isLakeportTiming=false`)
- **WARNING:** **NOT Lakeport timings — generated against a bounded self-contained protocol fixture to validate harness correctness.**
- **Source SHA:** `549b951692103e63a450c636dbf82fa7d8f0237e` (CLI binding: `549b951692103e63a450c636dbf82fa7d8f0237e`, CLI SHA-256: `c8bd5e468fea9a32...`)
- **Cache Policy:** `cold-project` — Fresh disposable project copy with empty project .lakeport/ and dist/; shared toolchain and cross-project caches preserved untouched (never cleared).
- **Poll Granularity:** `20 ms`
- **Presentation Semantics:** `headless-chromium-double-raf-commit-upper-bound-proxy` (physical display scanout: `false`; physical IME hardware: separate unrun gate)
- **Final p95 Completeness (`n >= 100`):** `false`

| Class | n (ok) | Rejected | Failed | p50 (ms) | p95 (ms) | min / max (ms) | Classification |
|---|---:|---:|---:|---:|---:|---|---|
| `cold_build` | 2 | 0 | 0 | 96.122 | 101.066 | 90.629 / 101.615 | build |
| `warm_build` | 2 | 0 | 0 | 96.188 | 97.839 | 94.352 / 98.023 | build |
| `edit_css` | 5 | 0 | 0 | 49.268 | 62.01 | 41.025 / 65.036 | live_hmr_css:5 |
| `edit_view_lp` | 5 | 0 | 0 | 47.563 | 48.809 | 45.123 / 48.989 | live_hmr_wasm:5 |
| `edit_lean_logic_proof` | 5 | 0 | 0 | 65.062 | 67.711 | 44.953 / 68.364 | live_hmr_wasm:5 |
| `edit_target_specific` | 5 | 0 | 0 | 95.616 | 101.614 | 80.191 / 102.395 | target_restart_full_reload:5 |
| `edit_failure_retains_gen` | 0 | 1 | 0 | — | — | — / — | retained_old_generation:1 |
| `edit_slow_proof_retains_gen` | 1 | 0 | 0 | 419.237 | 419.237 | 419.237 / 419.237 | live_hmr_wasm:1 |
| `composition_defer_supersede` | 1 | 0 | 0 | 430.051 | 430.051 | 430.051 / 430.051 | live_hmr_wasm:1 |
