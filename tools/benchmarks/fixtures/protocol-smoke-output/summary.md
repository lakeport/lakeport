# Lakeport Benchmark Run Summary

- **Evidence Class:** `protocol-fixture-NOT-lakeport-timings` (`isLakeportTiming=false`)
- **Trust Boundary:** `protocol-fixture-non-lakeport` (`cryptographicallySigned=false`)
- **WARNING:** **NOT Lakeport timings — generated against a bounded self-contained protocol fixture to validate harness correctness.**
- **Source SHA:** `fixture-protocol-smoke-v2` (CLI binding: `fixture-protocol-smoke-v2`, CLI SHA-256: `7c65b221302cd281...`, Receipt SHA-256: `none (fixture)`)
- **Cache Policy:** `cold-all-isolated` — Fresh disposable project copy per repeat with LAKEPORT_NO_SHARED_LEAN_CACHE=1, LAKEPORT_NO_SHARED_OBJ_CACHE=1, and fresh per-repeat isolated LAKEPORT_RUNTIME_CACHE_DIR + LAKEPORT_TASK_DIR under disk-backed task dir (removed after each repeat); shared caches are preserved untouched (never cleared). Note: WasmCache.ensureWarmEmCache may still seed prebuilt Emscripten sysroot archives from the installed SDK/runtime archive while zero project .lakeport/.olean/.c/.o artifacts are reused.
- **Poll Granularity:** `20 ms`
- **Presentation Semantics:** `headless-chromium-double-raf-commit-upper-bound-proxy` (physical display scanout: `false`)
- **IME Semantics:** `synthetic-cdp-dom-composition-events` (physical OS/hardware IME: `false` — separate unrun gate)
- **Final p95 Completeness (`n >= 100`):** `false`

| Class | n (ok) | Rejected | Failed | p50 (ms) | p95 (ms) | min / max (ms) | Classification |
|---|---:|---:|---:|---:|---:|---|---|
| `cold_build` | 2 | 0 | 0 | 84.932 | 87.98 | 81.545 / 88.319 | build |
| `warm_build` | 2 | 0 | 0 | 92.319 | 93.487 | 91.021 / 93.617 | build |
| `edit_css` | 3 | 0 | 0 | 44.164 | 48.054 | 33.007 / 48.486 | live_hmr_css:3 |
| `edit_view_lp` | 3 | 0 | 0 | 49.729 | 63.772 | 48.715 / 65.332 | live_hmr_wasm:3 |
| `edit_lean_logic_proof` | 3 | 0 | 0 | 49.949 | 63.21 | 48.659 / 64.683 | live_hmr_wasm:3 |
| `edit_target_specific` | 3 | 0 | 0 | 82.143 | 82.58 | 65.015 / 82.628 | target_restart_full_reload:3 |
| `edit_failure_retains_gen` | 0 | 1 | 0 | — | — | — / — | retained_old_generation:1 |
| `edit_slow_proof_retains_gen` | 1 | 0 | 0 | 396.768 | 396.768 | 396.768 / 396.768 | live_hmr_wasm:1 |
| `composition_defer_supersede` | 1 | 0 | 0 | 434.678 | 434.678 | 434.678 / 434.678 | live_hmr_wasm:1 |
