# Memo–App narrowed-revision Wasm experiment

2026-11-10. Prospective implementation handoff after the isolated import trial68. It does not authorize replacing accepted sources or transferring their receipts. Begin with a concrete input/capacity plan; build only after parent disposition of the trial's generated-C differences.

## Subject and purpose

Test compiled Lean Wasm for the exact 84-module scratch revision from trial68, with its unchanged 24-group corpus and frozen expected output. The revision differs from the accepted native corpus at precisely two import locations: Signals.Data Std→Init and removal of fixture-owned import Lean. Its full fresh local compilation, 69 exact axiom sets and 24 interpreted groups pass. Parent verified 7,277 trial bindings. The target header contains 84 local plus 653 Init modules and no Std/Lean modules; direct local initializer bodies likewise contain no Std/Lean calls. This is not yet full executable closure or acceptance of the narrowed revision.

Eight generated local C files differ from the accepted native build. Preserve and classify them before building. Unchanged Lean declaration text does not establish unchanged elaboration or generated behavior. The Wasm result must be labeled as the narrowed experimental revision, compared against both its own interpreted output and the earlier native corpus, without claiming all-source or all-program equivalence.

## Ownership and build boundary

Own only `experiments/app-memo-wasm-trial` and its report (choose an unreserved number after parent confirmation). All Core/Signals/App/Memo/Producer/Codec/Web sources, scripts, receipts, archived snapshots and shared libraries remain read-only. Do not reuse local native objects or the 33-module renderer object set. Do not copy a renderer C shim: this fixture executes its actual generated main and is not a Session ABI implementation.

Compile the exact trial-generated 84 C files to fresh Wasm objects using installed pinned Emscripten3.1.44 and the actual preserved Lean wasm32 header configuration. Reuse only byte-verified stock Init, leanrt and libuv Wasm archives from the accepted runtime build. Bind archive provenance/toolchain/header identities; reject a mismatched source pin or layout rather than guessing compatibility. No standard-module regeneration, download, SDK installation or shared Emscripten-cache mutation.

Use a private hash-verified Emscripten cache, new output tree and temporary directory. All compiler/link invocations hold `/dev/shm/lakeport-pure-compile.lock`; single job and EMCC_CORES=1. Record headroom and a bounded process timeout. Current observation before handoff: 27 GiB free shared memory and 33 GiB workspace disk; recheck at start.

The prior renderer link uses `--no-entry`, ABI exports and a factory name. Those cannot be copied blindly: this corpus has a real main. Propose explicit main/factory/exit handling for a Node harness that invokes only the compiled main, captures output/exit and supplies no domain logic or expected answers. Keep Wasm exceptions, no dynamic execution and undefined-symbol failure enabled. Record every link option and exact export/import list. Link map and archive-member information support claims only to their observed extent; GC enabled is not evidence that any section was removed.

## Gates and failures

1. Before object generation, verify the exact two-source diff, all 84 C/source/olean bindings, target import inventory, shared archive/header/compiler identities and frozen expected output. Preserve the original plan and command vector.
2. Generate all 84 Wasm objects and link the actual fixture entry with an undefined-symbol gate. No dummy symbols, C implementation replacement, JavaScript semantics or remote execution fallback.
3. Run the actual Wasm module in Node/V8. Require exit0, no unexpected diagnostics and byte-for-byte equality to all 24 frozen PASS lines. Bind actual Node, generated loader, Wasm, harness and outputs. Record only measured memory observations, not an inferred peak or bound.
4. Recheck source/artifact/archive identities after execution. Preserve failed attempts before any diagnosed repair; never change the oracle, remove fixtures, silently raise stack limits or relabel a setup failure as a semantic kill.
5. Report separately what was reused, rebuilt, inspected and executed. No browser or JS-codec equivalence follows from Node execution. A later browser run requires its own receipt on these exact bytes.

If an unresolved symbol, unsupported target construct, resource failure or unexpected code path occurs, stop at the concrete error and report it before widening the recipe. No bounded acceptance marker before all declared gates pass. This is an experiment on an isolated revision: affected upstream checker/mutation campaigns, source-to-artifact acceptance, production integration, schema2, physical command publication, broad browser/native UI and full-framework delivery remain open.

## Parent experiment disposition

Parent reran the read-only trial verifier: 7,285 bindings pass, including the eight exact C diffs. Inspection confirms executable helper/provider, RC scheduling and startup changes; no C equivalence claim is made. The isolated Wasm experiment is authorized, subject to its concrete pre-build input/capacity plan and all gates above. Production import adoption remains unaccepted. Exact disposition is retained in `experiments/app-memo-import-parent/disposition.json`.
