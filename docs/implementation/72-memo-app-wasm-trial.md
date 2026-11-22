# 72 — Isolated memo–App generated-C Wasm trial

The exact isolated revision from report68 passes the frozen 24-group memo–App corpus through compiled Wasm in Node/V8. All84 local Wasm objects were freshly compiled from that trial's byte-verified generated C. The actual generated `AppMemoFixtures` main ran once; stdout matches the frozen literal output byte for byte, stderr is empty, and main returned0 normally. This is experimental-revision conformance, not production import adoption or acceptance of the narrowed Signals/App revision.

## Revision and preserved evidence

The only source changes remain report68's `LakeportSignals.Data` first import `Std`→`Init` and removal of `AppEvidenceFixtures`' `import Lean`. All84 source/C/olean inputs are copied under `experiments/app-memo-wasm-trial/inputs/`; original paths and hashes are pinned in `plan.json`. The parent disposition and report71 authorize this isolated experiment. Report68's eight complete C diffs include executable RC scheduling, provider and startup changes; unchanged source bodies do not establish semantic equality of those C outputs.

The preserved pre-build plan is `experiments/app-memo-wasm-trial/plan.json`, SHA256 `07412a76b809ebab9c8ffc49a053ce4dbf5d05709813317cb5bd4fd42aa2084c`. Build attempt `attempt-ibb3jegb` records commands, driver snapshots, layout probe, object receipts, archive copies, cache inventories, link map/trace, actual binary import/export inventory and execution receipt. Its result SHA256 is `50a1575a92e9ee6aaa42ec21e57f9438a5cae3a08004ceaac645225d50987fa4`; `WASM_RESULT.json` binds the attempt files.

`preserved-build.tar` retains every fresh object, linked artifact and copied archive as one21,841,920-byte archive, SHA256 `32c7bb06176bccf14cd01cfeb10b360051293c85b68b0c2e96cbec7717215c4c`. The generated input snapshots remain separately inspectable. No accepted source, oracle, checker, marker, receipt or upstream import was edited.

## Build boundary

The existing Emscripten3.1.44 SDK and its7942 file hashes were pinned; Node is v22.23.4. The six copied actual wasm32 headers were used by both the layout probe and all84 compilations. The successful probe checks 32-bit pointers/size_t, 8-byte Lean object header, constructor objects offset8, string data offset20, Lean4.35 and little endian; MULTI_THREAD and mimalloc are rejected. No assertion was repaired after a mismatch.

The reused archives are the pinned653-module Init archive (`46b3d7afb52632e00e6e8d3763c5f8dfa55777a0c39f2eecc0d98ae3bd9a0258`), leanrt (`7e64eb493758454fe14b00fb2681574f24890d3b9c965a8a3995160ca6fb0093`) and libuv (`4f6dded4f1a9e4ad84bd8a8890da3b2b5ab3e24377315da2c5097dda053f3a00`). These retain the previously recorded runtime/libuv patches and threadless configuration. Reusing them carries that trust inventory; this task did not rebuild or independently validate their internals. No renderer object set, renderer shim or native objects were used.

The1370-file Emscripten cache was copied privately and verified immediately after copying and after execution. Both private and shared cache inventories remain exactly equal to the pinned baseline. `EM_FROZEN_CACHE=1` prevented missing-cache regeneration. Compilation/link streams used the global `/dev/shm/lakeport-pure-compile.lock`, one job, `EMCC_CORES=1`, `BINARYEN_CORES=1` and private temporary directories. Initial capacity was approximately27GiB shared-memory space,33GiB disk and20GiB available RAM. No download, stock broad rebuild, failure, timeout or recipe widening occurred.

Exact91 commands and environments are in `commands.json`. C compilation uses `-O3 -DNDEBUG -ffp-contract=off`, function/data sections, hidden visibility and Wasm exceptions. Link uses actual main, Node modularization, runtime exit, memory growth,16MiB initial/2GiB maximum linear memory,1MiB stack, dynamic execution disabled, undefined symbols as errors, exported main/callMain/HEAPU8, section GC, symbol map, link map and archive trace. There is no `--no-entry`. The actual linker diagnostics contain47,253 “removing unused section” lines; section GC is observed, without a universal dependency-reachability inference.

## Execution and observations

Startup remains `lean_setup_args` → `initialize_AppMemoFixtures(1)` → `lean_io_mark_end_initialization` → `lean_init_task_manager` → `lean_run_main` → `lean_finalize_task_manager`. Fixture case values are computed during initialization. This is whole-fixture startup/execution evidence, not per-request evaluator performance or minimal production startup evidence.

The harness supplies the actual Wasm bytes to the generated loader, disables automatic initial execution, and invokes `callMain([])` exactly once. It captures stdout/stderr, exit/quit and abort separately. A normal main return0, onExit `[0]` and quit `ExitStatus(0)` were recorded; there was no caught exception or abort. Unexpected exceptions fail even after an earlier exit0 callback. JavaScript contains no domain oracle or fixture outcome selection. Python compares all stdout to the frozen24-line literal corpus. Its SHA256 is `999797c53fa0efdd26bcc8bb9ba2ff17d1dc7aa70fe1a8204091bf3ddbf7c38c`, matching the prior trial interpreter and accepted native finite observations.

The linked Wasm is2,113,480 bytes, SHA256 `d0ed4c8b29788f7659874c38f8d20c44f5d26a0aabc5f69216310570aba3ce60`. The loader is70,035 bytes, SHA256 `847857bdc87fda39b6751b7885898311ccf1bc1514e363e7454c2d5909569913`; its385,100-byte symbol map SHA256 is `8ef7ce0e19e2b09053978a5af509b5d43cd5dd659309db5e32a24fe7d032f286`. Node executable SHA256 is `94efd062ed066c1a0b332e18249859c905e920eeada5df55d24c99b919629a90`; harness SHA256 is `cabfa68c27ea3be7dd722d5c7ee1362c5564e872946b27f1f36ac1e415c434b5`.

Actual module inspection records16 function imports and8 exports (one memory, one table, six functions), with exact minified names/kinds in `harness-result.json`. The binary has one non-shared,32-bit defined memory,256 initial pages and32768 maximum pages. Its buffer was16,777,216 bytes after factory creation and after main. These are two buffer-size observations, not heap usage, peak memory or a memory bound.

## Verification and limits

`experiments/app-memo-wasm-trial/verify.py` independently rechecks10,091 unique byte bindings, all84 objects, exact24-group output, normal termination, command lock/job policy and unchanged private/shared cache. The parent separately verified11,460 combined bindings and directly reran linked main with the same exact output and exit policy; its receipt is `experiments/app-memo-wasm-parent/`. Neither check is an independent domain oracle or second fresh84-object build.

This result covers Node/V8 execution of the isolated trial only. Browser execution, production import promotion, upstream source/artifact/checker/mutation reacceptance, universal compiler equivalence and universal execution-closure claims remain open. No UI/publication, performance superiority, run-once/locality or heap-bound claim follows. The accepted broad native source revision and its receipts remain distinct.
