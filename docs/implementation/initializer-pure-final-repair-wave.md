# Pure initializer final repair wave: INCOMPLETE

No production Lean files changed. Only this non-Lean handoff is committed.
No production initializer/CLI admission, full-framework PASS, or independent six-kernel replay is claimed.

Owned evidence: `/home/ubuntu/.cache/lakeport/tasks/init-semantic-pure-final-20261123`.
`summary.json` contains exact source hashes, per-attempt status and resource minima;
`snapshots/*/receipt.json` binds each exact argv/environment, independent source snapshot,
imported olean hashes, maintained runner hash, stdout/stderr hashes, pre/post resources,
all live resource samples and effective RSS cap. Every attempt is retained separately.
The original 23-file manifest, final input Spec hash, v2 patch and pinned Lean binary
were verified before use. Historical overwritten intermediate resource receipts remain
missing; this wave does not reconstruct or relabel them.

## Actual result

Spec passes Lean 4.35.0 `-j1 -DwarningAsError=true` (6.962 seconds, 629.2 MiB peak).
Its changes from the supplied repair are proof-body reductions and equality proofs;
a source skeleton comparison confirms unchanged theorem headers and non-proof text.
Parser's first compile failed: extra parenthesis in `parseObjCastExpr`, helper
elaboration heartbeat exhaustion, an untyped bootstrap tuple, missing loop termination,
and parser-version proof elaboration. Retained candidate repairs remove the syntax typo,
annotate the tuple, provide termination measures, and attempt the unchanged version theorem.
The last Parser candidate remains **UNCOMPILED**: 180-second walltime timeout,
516.6 MiB peak. An earlier candidate also timed out; intermediate diagnostic attempts
are preserved. The final candidate's mutual helper/line recursion elaboration remains
unresolved; no semantic counterexample has been established.
Planner is unchanged and **UNRUN**, because Parser never passed.

The generated `src/LakeportCli/InitPureAudit.lean` and theorem inventory are **UNRUN**.
Actual full theorem/axiom coverage is **zero audited source theorems** in this wave;
Spec's successful typecheck is not a completed axiom-closure audit. The harness is a
candidate only, with actual-definition controls for unknown/fuel-zero semantics,
runtime-bootstrap idempotence, line-splice rejection, planner fallbacks and unguarded
stub rejection. It must itself be repaired/typechecked before any control claim.

## Companion and source custody

`companion-against-original-v2.patch` contains only changes to the three pure module paths
against the SHA-bound original v2; Planner is unchanged so has no diff. It is unapplied.
Complete candidates remain in `src/LakeportCli`, immutable input sources in the prior
repair directory, and launch snapshots in `snapshots`. The source SHA table follows.

| Module | Original v2 SHA-256 | Supplied input SHA-256 | Final candidate SHA-256 |
| --- | --- | --- | --- |
| InitSemanticSpec | a3d75f7e03d0a56ea9ded016484c8f5e94413a69254fd5a76cf7e6df11f4171f | 2eb7f02c8d337528fdfc2be6323bc30ef7b20ae2d3a16a4f306e8e890674137e | c502f1030b0a424f9b5045386ef6b6fb99794bb42eb4da1a0e7a838361286a59 |
| InitCParser | 719e7ff977f39146b76e27e2b31bf7011d458d2de791d251d4ff0b6312bfa061 | 719e7ff977f39146b76e27e2b31bf7011d458d2de791d251d4ff0b6312bfa061 | b56a7e76549aa0edcd14be4a42e5d9c3a73866aef8e25645cf7b57d2285bf97e |
| InitSemanticPlanner | 1c444babec8cb5fa4e813450033839faf4a4ad85047290094801d6e84b54e878 | 1c444babec8cb5fa4e813450033839faf4a4ad85047290094801d6e84b54e878 | 1c444babec8cb5fa4e813450033839faf4a4ad85047290094801d6e84b54e878 |

Companion SHA-256: `7f5e36e2a0af5e0bcbe62649cee1a9361966c606972725087c8d29787d55abf6`.

## Open boundaries and cleanup

`ProgramMatchesVerifiedObjs` remains an explicit model/TCB premise. JSON recipes do
not prove C produced archive objects. C/object provenance, actual planner emitted-C
runtime differential, and productive archive producer remain OPEN. Apple source v2
falls back to reference. No C/C++ compiler, CLI, archive/linker scan, six-kernel replay,
SDK, browser/device, remote, push, PR, merge or deployment work ran.

Every Lean launch used the maintained `audit.run_bounded`, explicit 3072 MiB cap,
180-second timeout, resource callback, pinned private import directory plus pinned Lean
library, disk TMPDIR and one-thread environment. No monkeypatch wrapper was used.
Checkout reservation 96 MiB and task reservation 32 MiB were enforced continuously,
including remaining-growth projection above the 10 GiB disk floor, host available and
raw finite ancestor cgroup headroom at least 16 GiB, and unchanged baseline OOM counters
(maximum 11). Walltime stops are recorded as `budget_refused` by the runner; neither
was a resource callback refusal. All owned compiler children were reaped; canonical
pure-compile then lean-build locks were reacquired nonblocking for cleanup verification
and released. No shared locks were replaced or removed. Owned temporary files are
removed after use; source snapshots, logs, receipts and the successful Spec olean remain.
