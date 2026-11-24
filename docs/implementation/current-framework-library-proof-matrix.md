# Current framework library proof coverage

All **831 classified Lean library modules** now compile against the current source inventory. Across 30 packages, **24 library-bearing packages pass all six independent kernels**, five retain checker limits, and Desktop contains no Lean library targets. This is a library proof checkpoint, not whole-framework or runtime release acceptance.

The [coverage matrix](../../tools/proof-audit/evidence/current-framework-ec6a2731/coverage-matrix.json) binds each package to its exact receipt and SHA-256. It checks the complete expected library module set, successful compilation, current direct source hashes, standard-axiom policy and retained export hashes. It accounts for all 30 packages without labeling absence of library targets as a six-kernel pass.

## Remaining checker limits

| Package | Distinct package subjects | Kernels passed | Open result |
| --- | ---: | ---: | --- |
| Command Bytes | 59 | 5/6 | Nanoda explicit Rust stack overflow |
| Data Codec | 121 | 5/6 | Nanoda explicit Rust stack overflow |
| Effects | 185 | 5/6 | Nanoda explicit Rust stack overflow |
| Style | 171 | 5/6 | Nanoda explicit Rust stack overflow |
| Web | 1,368 | 4/6 | Nanoda stack overflow; Lean4Lean deterministic declaration timeout |

The Web scope excludes the same two preclassified example-bound modules. The 126 current standalone harness files, deliberate negative/canary fixtures, build configuration, native/browser/device behavior, physical accessibility/IME and distribution gates remain separate. Desktop's zero-library receipt establishes inventory scope only; it does not establish execution of its standalone harnesses.

Summing package-local distinct subject counts gives 9,671; there are 9,666 distinct declaration names across those exports because some generated names occur in more than one package inventory. These are elaborated theorem subjects, not counts of explicit source statements or runtime tests. There were 168 passing kernel executions out of 174 requested across the 29 library-bearing packages. No failed requested kernel was treated as a package pass.

## Final remaining-package batch

The 19-package batch against source `ec6a273197e9cfaa3921732f7e8ea5cbdc7898fc` completed every selected package and exited **1**, preserving its incomplete requested gates. Fourteen packages passed six kernels: App, App Memo, Codec, Context, Context Display, Core, Host, JSON, Memo, Storage, Producer, Signals, View and XML. Command Bytes, Data Codec, Style and Web retained the results above; Desktop was inventory-only. Previously accepted current receipts cover the other packages, including the separate Effects limit.

Strict offline verification [reproduced each outcome](../../tools/proof-audit/evidence/current-framework-ec6a2731/verification-summary.json): the fourteen six-kernel receipts verify; Desktop verifies metadata with zero kernels; the four partial receipts reverify their exports but remain unverified because their requested kernels did not all pass. Their failures are not missing source, stale tool or missing-export cases. Original historical receipts are unchanged.

The batch took 1,709.325 seconds and peaked at 2,175.2 MiB owned-process RSS under the enforced 3,072 MiB limit. The combined task cache stayed below 2 GiB, with disk above 10 GiB and hierarchical OOM maximum unchanged at 11. Before launch, 64 completed CLI cache copies were byte-checked against the protected observed CLI build and retired, reclaiming 193,871,872 allocated bytes. The task-local `completed-cli-cache-retirement.json` preserves restoration sources and hashes; active CLI build, shared SDK and toolchain remain intact.

## Bounded diagnostic probes

The baseline checker processes inherited a 64 MiB native main stack. One Data Codec Nanoda probe used an explicit 128 MiB stack while retaining the 3 GiB RSS cap, standard axiom flags, single thread, identical export and checker binary. It still overflowed (`rc=-6`, 26.053 seconds, 1,598.5 MiB peak RSS). The [probe record](../../tools/proof-audit/evidence/current-framework-ec6a2731/nanoda-stack-128-probe.json) is diagnostic evidence and does not promote the baseline receipt. No further stack escalation or checker weakening was used.

A bounded `lean4lean --help` inspection did not produce usage information: it attempted installed `.olean` checks and reported incompatible headers. That [inspection record](../../tools/proof-audit/evidence/current-framework-ec6a2731/lean4lean-usage-inspection.json) is not a proof replay or an established way to tune the declaration budget. It does not replace the actual NDJSON import outcomes above. No additional guessed flags or toolchain changes followed.

The status reporter previously called any Nanoda `SIGABRT` a stack limit. It now requires the explicit Rust stack diagnostic; an assertion panic or bare abort remains `fail`. [Before](../../tools/proof-audit/evidence/current-framework-ec6a2731/classifier-before-controls.json) and [after](../../tools/proof-audit/evidence/current-framework-ec6a2731/classifier-after-controls.json) synthetic controls changed two misclassifications to zero; all 67 proof-audit Python tests pass. This correction changes diagnostic labeling, not kernel success, proof selection, helper classification or axiom policy. Actual baseline Nanoda failures retain their genuine stack diagnostics, and their original receipts keep the captured runner identity.

The full accepted framework goal remains open. Kernel replay proves exported Lean terms and their axiom closures; it does not prove compiler/FFI implementations, protocol equivalence, native or browser behavior, actual delivery, or physical-device usability.
