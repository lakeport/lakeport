# Memo–App experimental Wasm: bounded parent acceptance

2026-11-10. Accepted for finite Node/V8 execution of the exact isolated two-import revision in reports68/72. This is not production adoption of narrowed imports, browser support, or universal compiler conformance.

Parent read the actual planning, build and harness implementations. The build uses copied exact generated C, 84 fresh Wasm objects, the pinned threadless Init/leanrt/libuv archives, copied target headers, a real header-layout probe, a private unchanged Emscripten cache, and actual generated Lean main. There is no renderer shim, domain JavaScript, dummy symbol or `--no-entry` substitution.

Parent independently verified 11,460 combined source/artifact/tool bindings before and after directly invoking the generated module with the inspected owner harness. All 24 frozen lines matched byte for byte, SHA256 `999797c53fa0efdd26bcc8bb9ba2ff17d1dc7aa70fe1a8204091bf3ddbf7c38c`; exit0, empty stderr, one main call, no abort. This reuses the owner harness and frozen oracle; it is not a second independent domain oracle or fresh parent84-object build.

The final delivery's470 files were separately rehashed without mismatch. Parent reran `verify.py`, which passed10,091 unique byte bindings, all84 objects,24 observations, command policy and unchanged private/shared cache. The two binding counts reflect different inventories and are not additive assurance measures.

Exact subject:

- Wasm `d0ed4c8b29788f7659874c38f8d20c44f5d26a0aabc5f69216310570aba3ce60`.
- Loader `847857bdc87fda39b6751b7885898311ccf1bc1514e363e7454c2d5909569913`.
- Delivery `44380c701413effc461419c22f697d301d74fa979d13b25635b32c017d9b7f57`.
- Owner report72 `df31fb3c015cd6e9971b4ca5920bdb5b5f0c83347d7dcfc73b7b1bf78ad0826b`.
- Retained build archive `32c7bb06176bccf14cd01cfeb10b360051293c85b68b0c2e96cbec7717215c4c`.

Parent evidence resides in `experiments/app-memo-wasm-parent/`: inspected independent runner, before/after binding map, actual stdout/stderr, harness observations, result and delivery verification. Owner report72 records exact build commands and retained inputs/objects/archives/maps.

Case computation occurs during Lean initialization. Process timing is whole-corpus startup/execution, not per-request performance. The observed16MiB linear-memory buffers before/after main are not heap/peak bounds. Actual GC diagnostics are present, but no universal reachability or minimal-closure claim follows.

The accepted native revision remains distinct: two import locations differ and eight generated C files change executable helpers, RC scheduling or startup. Production source/artifact/checker/mutation reacceptance remains required. Browser execution, UI publication, Session2, services, HMR, native UI and full framework release remain open. This experiment does establish an actual compiled Wasm path for the finite memo–App corpus without application-JavaScript or remote-execution fallback.
