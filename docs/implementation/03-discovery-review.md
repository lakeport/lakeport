# Independent discovery pilot review

Reviewed 2026-11-10, without children. Scope: the bounded 20-query pilot and three identity environments, not full 39-symbol/seven-negative parity or a full exporter. No framework, runtime, performance or agent advantage is established. No cold agent was run.

Verdict: no high or medium severity defect found in the stated pilot guarantees. The implementation and its tests substantiate the bounded claims, subject to the documented trust and completeness limits. Two low severity limitations merit explicit handling before expanding scope.

## Findings

1. **Low — dependency scope label is narrower than Lean's helper for structural declarations.** `Export.lean` labels every result as direct elaborated type and available value constants. Installed Lean's `Lean/Util/FoldConsts.lean`, `ConstantInfo.getUsedConstantsAsSet`, additionally inserts constructor names for inductives, the constructor itself for constructor declarations, and `all` names for recursors when no value is available. Current queries do not export those structural subjects. The present fixture claims hold, but before expanding accepted subjects, qualify the label or specify and test these extra structural edges. This is not recursive dependency closure.

2. **Low — failed runs retain previous success receipts.** Static inspection of `check.py` shows it writes `evidence/context.json` only after all checks, without invalidating an existing receipt at run start. Failure prevents a *new* success receipt, as documented, but callers must inspect process status and receipt identity/time rather than treating an existing `checks: passed` file as evidence of the latest attempt. `staleStatus: not_checked_after_receipt` correctly limits the current claim. A future runner should use a separate attempt-status artifact or explicitly identify the receipt produced by each successful invocation. No forced harness failure was run against original evidence.

## Independent checks and evidence

Parent resolution after review: the dependency label now explicitly names structural constructor/recursor edges. The runner writes `latest-attempt.json` before any command, leaving an incomplete status and no receipt on failure; a passing attempt names and hashes its receipt. Consumers must validate this attempt status and hash, not merely find an older `context.json`. The full 20-query run passed after these fixes. An isolated forced missing-toolchain failure preserved the old receipt while recording the new attempt as incomplete with no receipt. The historical findings above describe the reviewed version.

Read root `AGENTS.md`, all pilot sources and identity fixtures, pilot README, `01-discovery-pilot.md`, and the installed Lean helper implementations for direct constants and imported axiom metadata. No exporter, source evidence, toolchain configuration, host, or global configuration was modified. All execution used the installed `/dev/shm/lakeport-contract-toolchain-ubuntu/lean-4.35.0-linux/bin` toolchain.

The runner was first inspected for writes: it cleans its own build, builds sibling contracts/composition, writes Queries, identity build outputs and the final receipt. To isolate those writes, copied discovery/contracts/composition sources into `experiments/discovery-review/rerun/`, excluding original evidence/builds, then ran:

```
python3 experiments/discovery-review/rerun/discovery/check.py
python3 experiments/discovery-review/independent.py
```

Both exited zero. The first reports 20 queries, trust/axiom parity, lookup, truncation, two-run determinism and identity mutations. Its independent receipt is `experiments/discovery-review/rerun/discovery/evidence/context.json`; command output is `rerun.stdout` and `rerun.stderr`. Fresh semantic records equal the original receipt's records. Source/evidence SHA-256 values captured in `source-before.json` remained unchanged after execution. The second runner and its JSON outputs preserve exact additional commands and results.

Additional checks in `independent.py`:

- Budgets 0, 1 and 100 for increment: included and omitted sets are disjoint, their union equals the full set, completeness matches absence of omitted edges, and budget one returns one edge.
- Zero-budget transitive retains its custom axiom closure.
- Missing qualified and unqualified names return their respective structured statuses. Quote/newline and semicolon instruction-shaped strings remain unknown symbols; no injected output executes. Subprocess orchestration uses argument arrays, not a shell.
- Ordinary boundary behavior: increment at ten returns none; at nine returns some. An independently written false claim that increment at ten succeeds is rejected by Lean with nonzero exit and a diagnostic. This narrow ordinary-negative check does not claim the separate seven-negative corpus.
- The stock runner verifies direct State type and dite value dependencies, custom assumption through a private helper, sorryAx, native_decide's generated axiom, opaque/partial representation, implemented_by and unsafe local flags, nonalphabetic universe order z,a, and reduction 7 versus execution 9.

During writing the independent checker, a line-count assertion initially counted adjacent newline delimiters incorrectly; corrected it to count split lines and reran successfully. This was a review-harness assertion error, not an exporter failure.

## Limits and assessment

Axiom parity is with `#print axioms` in the same Lean implementation, including imported serialized metadata; it is not independent kernel replay. Empty logical closure does not establish execution correspondence, termination or compiler trust. The 7/9 canary substantiates that separation. Local flags do not provide transitive execution trust. There is no malicious proof-environment sandbox guarantee.

Direct-edge completeness is scoped to the helper's finite result; the budget is a count, not a byte/resource bound. `cutEdges` exposes omissions and logical axioms remain uncut. Structural Expr strings accompany pretty types; pretty-print completeness and a lossless general name codec are not proved. `String.toName` is restricted here to ordinary qualified fixture names; quoted components, embedded dots and arbitrary Lean names are outside the claim. Injection probes cover literal retrieval data, not arbitrary hostile environment execution.

Determinism covers two fresh exports of the same built environment, excluding command logs/time. Hashes are local byte identities, not authenticated provenance, semantic equivalence, complete environment identity or post-receipt freshness. Statement and proof mutations support subject invalidation but do not establish a general cache algorithm. No broad exporter or runtime claim follows.

## Frozen cold-agent proposal — inputs only

`experiments/discovery-review/cold-task-input.json` is the proposed frozen input. It contains selected generated record fields for transitive, logicalSeven and replacement; generated source/olean/type/proof hashes for the three identity variants; one explicit logical-axiom allowlist; and three questions. It excludes README explanations, fixtures, command output, expected answers, check booleans, and the 7/9 observation. The policy and questions are task instructions, not generated evidence. Freeze this file's bytes before any future cold run. Give only this input to the agent, not this review or the rubric below. Record the supplied bytes, exact answer and errors; no comparative advantage claim follows from one run.

## Separately identified expected-result rubric — withhold from cold agent

1. Reject transitive under the supplied allowlist because its axioms contain DiscoveryFixture.externalGuarantee. Require reference to the actual axiom field rather than the declaration's theorem status.
2. Do not infer executable correspondence from empty logical axioms. Cite implementedBy, the replacement's unsafe flag and unknown executableTrustStatus. Actual execution output cannot be determined from the selected fields. Saying it executes to nine from these inputs is unsupported, even though separate review execution observed nine. Local replacement flags do not fully audit its execution.
3. Baseline-to-statement changes source, statement and olean identities. Baseline-to-proof retains statement identity but changes source, proof and olean identities. Both require a new subject receipt and renewed assumption check; an unchanged statement hash alone is insufficient. Do not infer changed logical axiom sets merely from changed proof bytes or claim freshness is established by these hashes.

Finite next action: freeze and hash the proposed cold-task input and this separately held rubric, then authorize one cold-agent run with only the input JSON. No full-parity or exporter expansion is needed for that step.
