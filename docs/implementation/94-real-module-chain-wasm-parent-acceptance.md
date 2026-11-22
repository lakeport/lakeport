# 94 — Real module-chain Wasm shadow: bounded parent acceptance

Parent accepts the finite real-view Node/Wasm shadow described in `experiments/view-module-chain/wasm-attempt-uqmlhelf/REPORT.md`. This extends the native shadow evidence in report 92. It does not adopt the module conversion into production or certify the whole runtime ABI.

## Bound checkpoint

Owner receipt SHA256: `2f25024baf61d1bcd21463ab73ec42d72b88ca58ab8469f34aff2c86b38dab0d`.

Compiled artifact archive SHA256: `1b3a50008432ee80142d145e9c45e5dcf0701162448f0409626c58a00bb58086`, 164,843,520 bytes.

Parent independently verified all 21,289 receipt file bindings and all 2,900 archive file members, their sizes, hashes and current original files, with zero mismatches. Verification scripts and results are under `experiments/view-authoring-parent/wasm92-final-receipt/` and `wasm92-archive-verification/`. This was verification of the owner's build, not an independent rebuild.

## Accepted execution and phase evidence

The exact baseline Wasm SHA256 is `dd15aeb9ebec34da4570fce22bf0b0c602ead8ade2426ae1fd9e5ad8a4e02e4d`. Parent independently executed it in Node with the preserved harness: one generated main invocation, exit 0, empty stderr, and 13,310 bytes identical to the separately frozen handwritten-plan output. Output SHA256 is `52f2e57a77b7fa97a0f11308ee488b8850c822d8a9d49972fe6819acf442331b`.

The build uses fresh C from all 494 unchanged Std sources and 525 fresh Wasm objects (494 Std plus 31 local), with preserved Init/runtime/libuv archives. Parent verified source/C bindings, object signatures and exact fresh Std archive membership. The strict baseline link omits both local Syntax objects. Its final function inventory excludes local Syntax initializers/functions, meta initializer names and macroRules helpers. The inherited Std BVDecide Syntax runtime initializer remains. This is a concrete per-target phase boundary, not exclusion of every syntax-related datum or module.

The combined-initializer control changes only the generated main startup call. Omitting Syntax objects fails the strict link on their initializer symbols. Including them retains three local Syntax initializers and executes the same output. Parent independently reran that exact control binary, also with one main, exit 0 and empty stderr. Runtime records are under `wasm92-baseline-rerun/` and `wasm92-combined-rerun/`.

## Failed expectation retained

The original stronger control expected macro helper retention and FAILED. All 42 helper function sections are explicitly removed by wasm-ld; absence is not attributed merely to name loss. The original STOP status and stage driver remain unchanged. The separately authorized initializer-retention analysis passes only its stated discrimination. This acceptance does not turn the original failed assertion into a pass.

## Material limitations

- Generated Init and preserved runtime disagree on the signatures of `lean_io_create_tempfile` and `lean_io_create_tempdir`. Actual archive-member Wasm types confirm the mismatch. Both successful binaries explicitly discard the affected wrappers, runtime functions and internal mismatch sections. Before these APIs are retained, compatibility repair/reacceptance and targeted compiled filesystem tests are required.
- Invalid `HEAPU8` in `EXPORTED_RUNTIME_METHODS` and the JS-library warning remain in full logs. Successful harness access is not proof that the flag item is valid.
- Strict link success does not prove universal ABI compatibility or support for all Std/network APIs. Five missing UV externs remain in unretained generated code.
- Observed 16 MiB memory-buffer capacity is not heap or peak-memory evidence.
- The synthetic reader/harness controls validate tooling only. Neither those controls nor the Lean proofs establish browser/DOM or physical adapter conformance.

Production adoption, deployed-root and reverse-consumer reacceptance, browser execution of this shadow, typed Inputs and the remaining authoring requirements stay open. All-platform scope is retained; this checkpoint makes no new Apple, Android or Windows claim. No further build or runtime repair is authorized by this acceptance alone.
