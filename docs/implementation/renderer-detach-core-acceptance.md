# Operations insertion and detach acceptance attempt

**CORE NOT PASS.** Exclusive local wave requested by parent `0c9e0b57`,
2026-11-23. No candidate Lean remains in this checkout. No promotion follows.

Input combined patch SHA-256 matched
`e93a14e296f2543c08ca36aa61db5ceb187412b37a25f63c8ee09c969ebe47bf`.
Evidence is retained at
`/home/ubuntu/.cache/lakeport/tasks/renderer-detach-core-20261123/`.
`corrected-candidate.patch` SHA-256 is
`3924efbc4c4536710190fffd1d9810f68a949b6f949ecd7c6d8c6a4f574c0597`.
`candidate-source/` and its hash manifest preserve actual candidate sources;
restored checkout sources must not be substituted when verifying these artifacts.
The patch also includes proposed runner launch wiring, which is deliberately
absent from the committed runner until the matching Lean harness is accepted.

Gate A compiled Operations, Observations, Diff.Forest, RemoveCreate,
CompleteDiff and Correctness using pinned Lean 4.35.0, sequential nonblocking
canonical locks and bounded resource monitoring. Local repairs corrected
termination tactic sequencing and equality elaboration without changing theorem
statements. Signature comparison preserved the original 83 Operations, 41 Forest
and 32 RemoveCreate statements, including private statements. This textual check
is not a complete proof audit or a claim that all new equality helpers were
independently replayed.

The 96-case sibling regression compiled and ran. The new detach regression
compiled and ran after correcting constructor/field qualification and adding its
root main entry. The mode-6 body had accidentally been inserted inside a comment;
the preserved candidate moves it into executable source and adds native dispatch.
It has not been compiled or executed as a stress harness.

Gate A stopped at FastPlacementProof: concrete `decide` witnesses no longer reduce
through changed detach. A local unfolding plus `detach_eq_ref` experiment repaired
some planner witnesses, but validation/emitter witnesses still failed.
`015-failed-transport.patch` and full command diagnostics retain that failed
experiment separately; it is not part of the corrected candidate. FI62 and FP48
compilation/execution and subject audits remain incomplete. The first FI attempt
failed on a missing freshly compiled FastPlacementProof dependency, after which
the actual dependency failure was exposed. No witness statement was weakened.

Smallest next action: on the preserved candidate, complete local equality
transport for the FastPlacementProof concrete validation/emitter witnesses,
starting with `witness_noop_validated`, then compile that module and rerun FI/FP.
Retain their original statements and actual runOp-based witness meaning. Continue
Gate A codegen/axiom checks before fresh B/C/D gates.

Six-kernel replay, transitive receipt verification, sandbox verification,
coherent 221-module closure, generated/linked codegen inspection and all native/
Wasm stress are **UNRUN** for this candidate. Historical successes are not reused
as current acceptance. App/browser, fresh CLI/initializer, cross-host and final
benchmark gates remain UNRUN. Standard-axiom-only acceptance is not established.

The retained Python runner change admits and strictly validates mode-6 markers;
13 lightweight admission tests pass, including missing, duplicate, wrong-size,
extra-output and failed-process controls. Default workload launch wiring remains
unchanged until matching Lean support is accepted.

Initial checkout allocation was 82,464,768 bytes. The guard reserved remaining
800 MiB with stage caps 200/440/96/64 MiB and the unchanged 10 GiB disk floor,
16 GiB host/raw ancestor memory floors, OOM baseline 11, RSS cap 3072 MiB and
single-thread settings. No closure kickoff occurred. Final resources, task bytes
and lock release checks are in `final-state.json`; OOM remains 11. No protected
cache was changed, no child remains, and canonical locks were released.

Evidence discipline also remains NOT PASS: the initial harness reused
`admission.json` and a repeated first Operations result pathname before UUID
logging was added. The first compile retains only its error tail; the next
attempt preserves full diagnostics. These shortcomings are explicitly recorded
rather than claiming every intermediate receipt survived uniquely.

Only this handoff and lightweight runner admission/tests are committed. No
subdelegates, push, PR, merge, deployment, remote, host, GUI or browser work ran.
