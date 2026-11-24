# Operations core acceptance attempt

**NOT PASS**, on parent `c631d2c2abc29e5b41fbf9646d8fefbd134013f5`.
The corrected insertion patch was tested and then reverted. No Lean repair is
accepted by this note. Full framework/application/browser/CLI gates remain open.

## Preserved candidate and evidence

All outputs are retained under
`/home/ubuntu/.cache/lakeport/tasks/renderer-operations-final-core-20261123/`.
`core-receipt.json` is the structured status record; `candidate-source/` retains
all four candidate sources. `operations-proof-transport.patch` retains SHA-256
`66ddcc0ed58ea8e88bbf69ad3ea4524e0ed9447888f1358cf3b5a9025b623ce8`.
Historical evidence and patches were not changed.

## Executed results

- Preserved all 83 Operations, 41 Forest and 32 RemoveCreate theorem statements.
  Explicit Operations and regression compilation passed; Operations ran 96 cases,
  FI62 and FP48 ran successfully with standard axioms only.
- Fresh eight-module indexed replay covered **356 non-helper theorem subjects**:
  Operations 92, BaseIndex 96, FastPlacement 18, FastPlacementProof 26,
  Placement 38, CompleteDiff 59, Correctness 7, FastInitialRegression 20.
  Leanchecker, paranoid leanchecker, lean4lean, nanoda, con-leche and con-ron
  passed. Transitive-source/export verification passed. Sandbox-required
  verification failed closed as unavailable. This does not relabel the old
  seven-module 264-subject result.
- Current Entry2+Style closure: **221 modules, 127 verified copies, 94 rebuilt**.
  All C, w32, olean/split companions, Wasm/native objects and both archives remain
  retained. Strict verification reported `verified 221 current modules` before
  reverting the candidate. The receipt SHA-256 is
  `a751a1b4e49405e7032a5dd7f3c669240f45a0f8c5476eed6485a34cf6a583a2`.
  After reverting Lean, this receipt describes the preserved candidate, not the
  checkout's restored sources.
- Generated Operations C showed tail loops and no reference-execution callers.
  Linked Wasm `insertSiblingLoop` contains a loop and no direct self-call or
  reference calls. A separate `rebuildSiblingPrefix` symbol was absent; its
  attempted standalone symbol check is retained as failed, with no independent
  linked-helper claim. Maintained wiring tests passed 6/6; stress-runner tests
  passed 12/12.
- All **16 native workloads passed**. Of 16 Wasm workloads, 15 passed, including
  flat 1000/5000/7500, BaseIndex 10000/25000/50000, deep 50/500/2000/5000,
  branch 5/25/100, adversarial and diagnostic comparison.
  Linked Emscripten stack getters verified **1048576 bytes**; Node/V8 runtime
  stack settings were unchanged.

## Concrete remaining failure

At full-flat **10000**, noop, three text-edit cases and head-to-tail pass.
`del+prepend-10pct` then throws `RangeError: Maximum call stack size exceeded`
in **wasm-function[1088], `HostForest.detach`**. The seventh case,
`root-rem-cre-upd-10pct`, is not reached. There is no full-flat completion marker
and no core acceptance. Raw stdout/stderr, symbol map and linked binary remain
in `stress/`; the stress result retains `ok: false`.

A second repair wave using the same retention layout was not admitted:
338,784,256 bytes retained closure + 89,284,608 bytes for another same-size dirty
artifact/archive set = 428,068,864 bytes, exceeding the unchanged 400 MiB
(419,430,400-byte) closure cap by 8,638,464 bytes. This is a conservative
continuation projection, not a measured second build or a claim that every
future storage design is impossible. No detach repair was attempted; it still
needs unconditional reference equality, theorem preservation and fresh gates.
No artifacts were pruned and no budget or stack limit was lowered or raised.

## Limits and handoff

Fresh standalone official-header/module-cache challenge controls were not run;
the proof audit did freshly bind official headers. The maintained linked-codegen
helper used its existing `wasm-dis` check_output call; the supplemental Operations
codegen check used bounded execution. These limits remain explicit in the receipt.
No full app, Node/browser reacceptance, fresh CLI, initializer admission,
cross-host or final benchmark was launched. Sandbox acceptance remains open.

Resource observations and final disk/lock/process state are in
`final-state.json`. Compiler peak RSS was 917.4 MiB, below 3072 MiB. Canonical
nonblocking locks were used; host and finite-ancestor raw-memory floors, OOM=11
and the disk-backed 760 MiB remaining-task projection were guarded. The checkout
initially occupied 82,391,040 bytes (within 96 MiB); candidate growth outside the
task was 20,480 bytes and is recorded separately. No host/device/browser work,
shared cache mutation, push or PR occurred.
