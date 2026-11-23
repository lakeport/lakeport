# Operations sibling insertion candidate — acceptance remains open

2026-11-23. Parent base `7b3997e6a82d9d3201403d6cc41ae9fe99ebe96d`.
This is a budget-limited preparation record, **not acceptance of a renderer
repair**. The repository Lean sources remain at the parent base. No runtime
closure, application, CLI, historical receipt, or borrowed artifact was changed.

The authoritative prior result remains
[BaseIndex acceptance](renderer-tailrec-baseindex-acceptance.md): native 15/15,
Wasm 14/15, overall `ok:false`. Full flat-10000 fails after four successful
cases on head-to-tail in `HostForest.insertSibling`. This is an engine control
call-stack failure; the separately checked Emscripten linear stack is 1048576
bytes. Neither stack was increased by this work.

## Candidate and executed checks

Owned artifacts: `/home/ubuntu/.cache/lakeport/tasks/renderer-operations-stack-20261123`.
`operations-candidate.patch` is unapplied and passes `git apply --check` against
the parent base. SHA-256:
`7efabe39c50134b723614e75077885d13a32dda760a12c4a7dbe69381c438e2c`.
It contains only `Operations.lean` and new `OperationsSiblingRegression.lean`.

The candidate retains the old definition as structurally recursive
`insertSiblingRef`, replaces execution with a total index-recursive traversal
collecting a reversed sibling prefix, and rebuilds that prefix with a total
tail-recursive helper. `insertSibling_eq_ref` proves exact equality for every
forest, singleton argument and index, without validity assumptions. Existing
insertion proofs transport through this equality; all 80 original theorem
statements are unchanged. No other Operations helper is repaired or claimed safe.

Executed locally with pinned Lean 4.35.0:

- Operations elaboration and C generation: exit 0, 8.09 seconds, peak process-group
  RSS 609767424 bytes. Eight unchanged dependency modules and their recorded
  library companions were hash-verified against the accepted closure.
- Regression execution: exit 0, completion marker
  `OPERATIONS_SIBLING_COMPLETE cases=96`. Small forests include duplicate IDs,
  nested children, empty forests, invalid singleton shapes and out-of-range
  indices. Executable comparison uses complete `reprStr` values; it supplements
  the exact equality proof and does not replace kernel replay.
- Printed axiom closures for the equality and regression parity theorems contain
  only `propext` and `Quot.sound`. This is not six-kernel proof audit evidence.
- Generated C inspection of both new loops finds `goto _start`, zero direct
  self-calls, zero reference calls and zero runtime measure calls. This is not
  inspection of linked Wasm.

Bindings retained in `preparation.json`:

| Candidate artifact | SHA-256 |
|---|---|
| Operations Lean | `62edb962f9cd4abd4428461ff0ec084e7aba0c17bb8adf8038c2bbb29efc75af` |
| Regression Lean | `2cfdfbd60e7e21701a6d7f04a7426a67cf6c088cb041f322414e25b13902d8ca` |
| Operations generated C | `1a02b627799dcedf40be5879b52ecf5929fdb62106d4fa0d25d164571d43b590` |
| Operations olean | `9bcec83843f559e32ac3ab5b0ea80bcc03a473521609a5eca67c7504c9299323` |

## Budget decision and next gates

Initial compile admission reserved 64 MiB additional disk. Final measured disk
free was 11994906624 bytes; the 10 GiB floor leaves 1257488384 bytes. The prior
retained acceptance pipeline occupies 1123573353 bytes. A conservative remaining
pipeline projection, including 256 MiB for transient/new evidence, is 1392008809
bytes, exceeding available headroom by 134520425 bytes. This is a conservative
projection, not an observed disk exhaustion or evidence that a more tightly
bounded staged recipe cannot fit. No full pipeline was launched on that estimate;
no compiler/runtime cache was copied or reclaimed. A tighter recipe must account
for read-only reuse, dirty outputs and peak scratch before admission.

UNRUN and required before accepting/applying the candidate:

1. Explicit proof-audit bundle covering all new Operations nonhelper theorems;
   official-header/module-cache/2 binding, indexed renderer 264 subjects plus
   transitives and six independent kernels; transitive-source/export verification.
2. Fresh coherent dirty-221 closure, direct empty/invalid/root/middle/tail insertion,
   detach and placement parity, existing FI62/FP48, native/reference parity.
3. Actual linked 1 MiB Wasm stack/codegen checks, full flat-10000 all seven cases,
   bounded deep/branch/adversarial/direct-invalid and RC teardown completion.
   Any next concrete Operations recursion failure remains open. Larger exploratory
   sizes are not prerequisites or all-size safety evidence.
4. Only after coherent closure, fresh real Wasm applications and Node/Chrome/Firefox
   checks with `LAKEPORT_NO_INIT_TREESHAKE=1` for every build/link consumer. Borrowed
   CLI remains component-only; rejected combined CLI/default initializer path
   must not execute. Sandbox-required verification remains unavailable/failclosed.

All launches used nonblocking canonical `pure-compile.lock` then `lean-build.lock`,
single-thread settings, disk TMPDIR and a 3072 MiB process-group watchdog with
host/finite-ancestor/disk/OOM admission throughout. No stack limit was changed.
Final host available memory 51337170944 bytes, minimum finite ancestor headroom
31895597056 bytes, ancestor OOM count unchanged at 11 (scope 0).
Owned children finished, lock contexts released, and only needed candidate,
compiled evidence and scripts are retained. Initial failed elaborations were
corrected before the successful compile; no failed attempt is represented as PASS.
No BaseIndex/CompleteDiff, initializer, CLI or host C/JS changes, no delegation,
remote/device/browser launch, push, PR, merge or publication occurred.
