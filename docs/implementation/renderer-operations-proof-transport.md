# Operations insertion proof transport

The [halted core attempt](renderer-operations-core-acceptance.md) exposed a
compatibility failure after optimizing `HostForest.insertSibling`: downstream
proofs unfolded its old structural definition. The parent repaired this at the
proof use sites, without adding global simplification attributes or changing
runtime semantics or theorem statements.

The candidate keeps the already compiled original Operations algorithm/equality
proof. `Diff.Forest.kidsOf_insertSibling_inside` and
`Diff.RemoveCreate.directEdge_insertSibling_classify` first transport their
insertion hypotheses through `insertSibling_eq_ref`, then use the structural
reference in their existing inductions. The latter induction's hypothesis order
changes after transport; its application now passes the DirectEdge witness before
the insertion equality. No theorem premise or conclusion was weakened.

## Executed component check

A focused guarded run compiled Operations, Observations, Diff.Forest and
Diff.RemoveCreate, then executed the 96-case Operations regression. All five
requested units pass. The maximum sampled owned-process-group RSS was
583.45 MiB. Target and its unchanged eight-module dependency closure were
hash-verified read-only; the dirty Operations/Observations/proof chain was freshly
compiled in an owned overlay. An initial incomplete overlay and the intermediate
induction-argument failure are retained, not counted as successful checks.
Existing unrelated linter warnings remain visible in the module logs.

All original theorem statements are preserved: 83 Operations declarations
(including private theorems), 41 Diff.Forest declarations and 32 Diff.RemoveCreate
declarations. Generated Operations C retains its previously compiled digest
`1a02b627799dcedf40be5879b52ecf5929fdb62106d4fa0d25d164571d43b590`.
The algorithm, generated C and property equality are not a linked-Wasm result.

The complete corrected candidate is **unapplied** at
`/home/ubuntu/.cache/lakeport/tasks/operations-proof-transport-20261123/operations-proof-transport.patch`,
SHA-256 `66ddcc0ed58ea8e88bbf69ad3ea4524e0ed9447888f1358cf3b5a9025b623ce8`.
It contains Operations, the two proof-use-site repairs and the new regression.
`git apply --check` passes against the restored checkout. Candidate sources,
compiler outputs, every attempt log, resource observations and exact hashes are
preserved beside it in `verification.json`. Historical patches remain unchanged.

This focused run reserved 128 MiB for its own outputs, retained the 10 GiB disk
floor and all host/raw-ancestor/OOM guards, used canonical nonblocking compile
locks, pinned Lean 4.35.0 with `-j1`, and capped PGID RSS at 3072 MiB. No stack
limit was increased. All owned children finished and lock contexts released.

## Remaining gates

The patch is not committed as an accepted renderer repair. Six-kernel replay of
the expanded indexed bundle, FI62/FP48, the coherent 221-module SDK, actual linked
1 MiB Wasm full-flat/deep/branch/adversarial stress and app/browser re-acceptance
remain required. The proof-bundle wiring now includes Operations, but its six
passing synthetic plumbing tests do not establish replay coverage. A new full
wave must use this corrected patch rather than either historical candidate or
the uncompiled private-simp-equation experiment.
