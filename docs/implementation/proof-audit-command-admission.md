# Proof-audit command admission and failure propagation

The runner previously accepted arbitrary `--bundle` values. An unknown name bypassed both implemented branches, created a bundles directory and returned an empty result. `main()` ignored package, bundle and harness return values and returned zero whenever no resource/lock exception occurred. A package containing failed checks could therefore finish with exit zero. It also replaced an explicitly empty kernel list (`--kernels none`) with the default six kernels for priority bundles.

These are command-status defects, separate from the logical outcomes retained in the existing per-kernel receipts. Historical receipts and raw exports remain unchanged.

The [runner](../../tools/proof-audit/audit.py) now validates targets and kernels before initialization, rejecting empty/duplicate/unknown selections, requests without work, non-positive timeouts and non-finite RSS limits. Supported bundle names remain exactly `scheduler` and `renderer_fast_placement`; `renderer_indexed_base_diff` is a receipt name produced by the specialized execution wave, not an implemented generic command selector. Invalid package requests are checked against the supplied inventory. `--packages all` includes future packages present in that inventory rather than silently limiting coverage to a frozen priority list.

Resource admission now runs before artifact directory creation or sandbox probing, and checks the OOM baseline again after initialization. Explicit kernel selections are preserved. Bundle and package results must include successful export/axiom policy and every requested kernel outcome; aggregate counters cannot hide a failed or missing kernel. Failed compilation, axiom policy or standalone harnesses also produce non-zero command status. An omitted requested bundle cannot pass.

Exit status is `0` for completed requested checks, `1` for failed checks, `2` for argument or resource refusal (distinguished by diagnostics), and `3` for compile-lock refusal. The new `run-result.json` records the runner/inventory digests, unit outcomes, requested/executed kernel names and package scope. A compiler-only or test-only package result does not become a six-kernel replay claim. This local status record does not authenticate a publisher or replace strict source/export/tool receipt verification.

Executed verification in this review:

- Ten command-policy test groups pass using recording doubles, without Lean, checker, exporter, sandbox or real compile-lock execution.
- Five existing resource-admission groups pass.
- Controlled execution of the previous Python command body reproduces exit zero for an unknown bundle and a failed package result. The auditor is substituted in this control; it is not a newly executed Lean failure.
- Three actual patched CLI invocations reject an unknown bundle, kernel and package with exit `2`, before creating cache or evidence directories. No Lean/checker process is launched.

The control receipt is preserved under `/home/ubuntu/.cache/lakeport/tasks/polish-orchestration-ixh7p28u/proof-audit-command-review/controls.json`. This operational repair does not rerun or extend logical proof coverage. Fresh actual replay with this runner remains a later exclusive compiler-wave gate.
