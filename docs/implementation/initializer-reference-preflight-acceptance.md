# Initializer reference preflight component acceptance

Both production initializer drivers now retain the compiled reference before
constructing a symbol graph when every archive descriptor bundle is absent.
The change addresses the installed-project observation of 389.265 seconds of
initializer analysis followed by zero pruning. It does not admit an archive
without verified descriptors or change the pure semantic planner.

Input archive/application hashes are pinned and rechecked before returning.
The new report reason is `missing_semantic_descriptor`, with optimization and
symbol/stub cache flags false. A present bundle, including invalid JSON/schema,
continues through the existing complete observer and planner. Explicit descriptor
paths are honored. Empty archive sets keep their previous behavior.

## Executed component gates

Evidence is retained under
`/home/ubuntu/.cache/lakeport/tasks/initializer-reference-preflight-20261123`.

| Gate | Result and evidence |
| --- | --- |
| Strict Lean 4.35.0 compilation with warnings as errors | `component-v1/compile-WasmCache.json` and `compile-NativeOpt.json`: PASS; generated C retained |
| Semantic admission proof suite | `component-v1/semantic-proofs.json` and `axiom-policy.json`: 30 subjects, only `propext`, `Classical.choice`, `Quot.sound` |
| Native and Wasm production IO controls | `component-v2/completion.json`: PASS for default/explicit missing paths; executable nm sentinel untouched. Present invalid bundles reach the sentinel and are refused |
| Productive descriptor-backed corpus | `productive-corpus-v1/completion.json`: 14 native + 14 Wasm production API calls all remain `admitted_pruned`, with freshly compiled stub objects and exact C/object SHA-256 equality against the previously runtime-tested corpus |

Productive completion SHA-256:
`b879ba7e9da2fd621fddd145fe87cc46cfc9abe8c7a9d4457f032cfd25de5ed3`.
The corpus run re-executes the actual production APIs; it does not rerun the
previous linked executables. Byte-identical emitted objects connect this result
to their retained runtime differentials. The historical case named
`weak_common_whole_archive_lto` remains a plain inert fixture, not coverage of
those linker modes; the RNG-named case is synthetic rather than `IO.stdGenRef`.

The first IO-control attempt failed to typecheck because the test used
nonexistent `Except.isError`; it remains failed in `component-v1`. The corrected
assertion uses `!result.isOk`, and both controls pass in the separately recorded
`component-v2`. Passing production-module compilation was reused unchanged.

Every launch used the 3072 MiB RSS cap, disk-backed scratch and raw resource
floors; compiler launches used canonical nonblocking locks. Production IO APIs
acquired their own locks. Peak sampled RSS in the productive corpus was
747.3 MiB. OOM counters remained unchanged at 11. Historical receipts, runtime
binaries and SDK sources were not rewritten.

## Remaining acceptance

A fresh observed CLI build, same-installed-project output equality and measured
latency comparison remain UNRUN at this component checkpoint. No full CLI,
application/browser, cross-host, final statistical benchmark or release PASS is
inferred from these component checks. The [managed SDK baseline](setup-staged-functional-acceptance.md)
retains its original CLI, artifact and timing identities.
