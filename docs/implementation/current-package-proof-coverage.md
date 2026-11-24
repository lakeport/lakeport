# Current package proof coverage and first replay batch

This wave ran against framework sources at `e294ef71ac8565d5959702c8b9bfbb6adac15711`. It does not establish full framework proof or runtime acceptance. The original package receipts remain unchanged.

The fresh static inventory contains 30 Lean packages, 1,002 Lean files, and 7,067 explicit theorem declarations. Static declaration counts locate source statements; they are not counts of successfully elaborated or independently replayed proofs.

## Corrected CLI scope reporting

The package runner selects only `LakeportCli.Build.LeanScheduler` for `lakeport-cli`. Its previous claim that all other CLI application modules contained zero static theorems was false. Current library inventory contains 105 declarations outside that selection, including four in `LakeportCli.WasmSplit`. The initializer bundle is a separate selection and cannot silently widen the package receipt's scope.

New receipts identify excluded CLI library modules and their static theorem count. The runner no longer calls all those modules non-theorem modules. Two reporting controls cover the excluded count and preserve the existing complete-library and example-exclusion categories. All 63 proof-audit Python unit tests passed; they do not run a logical kernel.

## Historical receipt verification

Strict offline verification examined only the 20 top-level historical package receipts, excluding newer bundle and delta directories. None established current coverage under `--require-transitive-sources`. Error occurrences overlap: 19 missing transitive source bindings, 19 missing/pruned exports, six stale direct source bindings, and five recorded historical checker rejections. Missing exports or bindings are evidence gaps, not new proof counterexamples. Historical checker outcomes were not re-executed by that offline check.

The exact receipt selection and errors are preserved in [historical-package-coverage-summary.json](../../tools/proof-audit/evidence/current-packages-e294ef71/historical-package-coverage-summary.json). This result does not invalidate the separately retained modern renderer and initializer bundle evidence.

## Fresh executed replay

| Package | Library modules | Static explicit declarations | Elaborated non-helper subjects | Independent kernels |
| --- | ---: | ---: | ---: | --- |
| Effects | 6/6 compiled | 88 | 185 | 5/6 passed; Nanoda stack overflow |
| Router | 4/4 compiled | 35 | 42 | 6/6 passed |

The non-helper subject count includes elaborated theorem information such as constructor injectivity and structure proposition projections. Both exports satisfy the standard-axiom policy (`propext`, `Classical.choice`, `Quot.sound`). Export hashes, subject manifests, transitive sources, exact tool identities and per-checker outcomes are in the [fresh receipts](../../tools/proof-audit/evidence/current-packages-e294ef71/packages/).

Effects' Nanoda process exited `-6` with `thread 'main' ... has overflowed its stack`. Its receipt records `checker_limit_stack_overflow`; the combined run exited **1**, preserving the failed requested gate. Router passed `leanchecker`, `leanchecker-paranoid`, `lean4lean`, `nanoda_bin`, `con-leche`, and `con-ron`. No stack-limit change or checker substitution was used to manufacture a pass.

The task directory is `/home/ubuntu/.cache/lakeport/tasks/current-package-proof-replay-20261124`. The two complete NDJSON exports remain under `batch-v1/cache/exports/` for offline verification. The run took 722.017 seconds with outer owned-process peak RSS 1,584.0 MiB, below the enforced 3,072 MiB cap. The task had an explicit 2 GiB growth cap; disk remained above 10 GiB, hierarchical OOM maximum remained 11, and compile locks were released. The shared toolchain, shared SDK and previous evidence were unchanged.

Strict offline `verify_receipt.py --require-transitive-sources` re-hashed and re-analyzed both retained exports. Router returned `verified: true`, `export_reverified: true`, zero errors. Effects returned `export_reverified: true` but `verified: false`, with the sole error being Nanoda's recorded stack overflow. The [verification summary](../../tools/proof-audit/evidence/current-packages-e294ef71/verification-summary.json) preserves both outcomes.

## Plugin and UI replay continuation

A second local batch ran against `7b8ea3cbe3417e2d6605be01611cb40fc6cecb5a`, reusing the verified dependency cache. All seven complete-library selections passed all six independent kernels:

| Package | Library modules | Non-helper theorem subjects | Kernels passed |
| --- | ---: | ---: | ---: |
| Device Platform | 9 | 41 | 6/6 |
| Media Device | 6 | 75 | 6/6 |
| On-device AI | 1 | 22 | 6/6 |
| Transport | 10 | 96 | 6/6 |
| Virtual | 7 | 146 | 6/6 |
| Primitives | 15 | 108 | 6/6 |
| Shadcn | 9 | 11 | 6/6 |

All seven [strict offline verifications](../../tools/proof-audit/evidence/current-plugins-7b8ea3cb/verification-summary.json) returned `verified: true`, `export_reverified: true`, six kernel passes and zero errors.

This is 499 subjects across 57 library modules. Shadcn's zero explicit static theorem declarations did not mean its elaborated library contained no theorem information. The receipt subject manifests, rather than a static regex count, define the replay selection.

The continuation [receipts and manifests](../../tools/proof-audit/evidence/current-plugins-7b8ea3cb/) retain the exact source, transitive dependency, compiler artifact, export and checker identities. The original receipts are untouched. The run exited 0, took 633.112 seconds, and peaked at 1,332.3 MiB owned-process RSS under the enforced 3,072 MiB limit. The combined two-batch task remained below its 2 GiB disk cap; free disk ended at 15.34 GiB and the hierarchical OOM maximum stayed 11. No new browser, device, VM or hosted runtime execution occurred.

## Open gates and trust boundary

Effects still lacks a successful sixth-kernel replay. Other missing package replays, CLI modules outside the selected Scheduler/initializer scopes, standalone harnesses, and full current-source package coverage remain open. Namespace sandbox execution is not established on this host; strict sandbox-required admission remains a separate gate.

Logical replay checks exported Lean proof terms and axiom closures. It does not prove compiler correctness, initializer effects, C/Wasm/native host glue, browser/device conformance, or physical accessibility and IME behavior. Earlier runtime and host receipts retain their own source and artifact identities.
