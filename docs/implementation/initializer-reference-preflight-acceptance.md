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

## Fresh CLI and same-installed-project acceptance

The next stage passes with CLI
`caba6ed91c97f87c38b50279833227cabe64ef5ba696c3496d78227d81bed352`
(90,572,664 bytes), captured clean source
`7f43c8f17048fb4f111a904b62e5bdeafecdb004`. Receipt
`initializer-reference-cli-20261123/cli-build-receipt-v2.json` has SHA-256
`fa88753e2e38fb13ea14cf2063d4905e862b5be0f79e544b7f93b6a8a9f10b5b`;
the retained build manifest is hashed inside it
(`e1f18e23b9b79f696c9f9b200a30881e94ceb13b26bcf540bcafc9f22d3a2770`).
Strict receipt validation passes exact commit and exact runtime assets.
The actual binary's proof-admission command checks 4,499 constants across nine
CLI modules, including Setup and scheduler, with zero violations and standard
three axioms only. This is not independent six-kernel replay.

A copy of that CLI outside the checkout rebuilt the same previously accepted
installed project, with the same installed toolchain/SDK/configuration and no
manual initializer disable or ambient repository/toolchain variables. Its 11
object-cache hits and zero misses match the baseline cache scope.

| Raw observation | Earlier CLI | Fresh CLI |
| --- | --- | --- |
| Initializer phase | 389.265 seconds | 0.365 seconds |
| Complete observed command | 409.862 seconds | 13.713 seconds |
| Output Wasm | 3,018,482 bytes | Exactly identical bytes |

Both produce SHA-256
`394593d4d23eb02c0943e01340f6d286c6737f423c4c5865422651334b3daf2c`.
The new report explicitly records `fallback_reference`,
`missing_semantic_descriptor`, and false optimization/symbol-cache/stub-cache
flags. Actual application Wasm codec checks pass in Node: four methods, depth
512, binary/BigInt, limits, instance isolation, memory growth and C adversaries.
The new binary also passes all 14 actual Setup recovery-fault cases. These are
single-run warm observations, not cold-build or final p50/p95 admission.

Before overwriting the mutable project build manifest, the baseline was copied
and verified as `04229e76a521040ede6bcfbf96f292fa8feccca7e2ce5f5f4f7d80a4bf8288fa`.
The new manifest is
`21d22a776ef16e20706fadb8506a452d66ab19dfd01674bfbdc9fce909ad1f69`.
The old copied CLI and original command/receipt identities remain unchanged.
The aggregate `initializer-reference-cli-20261123/acceptance.json` binds all
component, productive-corpus, fresh-binary, recovery and actual-Wasm stages.

Two capture attempts remain failed: one exceeded projected disk headroom,
and one exhausted its 8 MiB evidence allowance after every Lean module had
compiled. The final observed capture admitted the genuinely remaining C/link
stage with a 16 MiB evidence allowance and pinned completed generated inputs;
it is a warm C/link build, not a cold full compilation. Existing C
`handle_http_client` truncation diagnostics remain visible; no warning-free C
claim is made. Disk remained above the 10 GiB floor and the OOM maximum stayed
11. Retired duplicate/obsolete owned compiler artifacts have separate SHA-bound
restoration journals or stream-verified gzip preservation, without rewriting
historical receipts. The active toolchain and current SDK were not changed.

Multi-application/browser and cross-host acceptance, user Lean initializer apps,
independent initializer replay, final statistical benchmarks and main/release
integration remain separate gates.
