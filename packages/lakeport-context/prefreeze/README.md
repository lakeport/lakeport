# Pre-freeze M7 importer gate

Run `python3 packages/lakeport-context/prefreeze/check.py` from the repository root.
The script uses the pinned stock Lean 4.35 toolchain, copies only these source files
to `/home/ubuntu/shm-offload-20261110/lakeport-context-prefreeze`, and treats the shared core build as
read-only. All generated C, oleans, and executables stay in that task-local
build directory. It runs one compile command at a time.

`Gate.lean` independently traverses the **private, `loadExts=false`** checked
environment. For each reachable declaration, it visits its type. It visits
definition values and, for the axiom audit, theorem and opaque values. It
visits mutual inductive members, constructors, recursors and recursor rule
expressions. The statement-meaning traversal stops at theorem and opaque
values. It records exact reachable axiom declarations and explicit missing
constant frontiers. A separate private `loadExts=true` import supplies
`collectAxioms` metadata for an exact-set disagreement check. Any frontier or
disagreement fails the test. Missing roots are `unknown_symbol`, never empty
axiom sets.

The fixture proves that an exported bodyless axiom view of `bodySubject` is a
hidden stub: its private declaration is a definition with a body. The audit
does not count that exported stub as a genuine axiom. It includes type-only,
body-only and private axiom dependencies, a mutual inductive, unrelated
declaration, opaque body, `sorryAx`, partial definition, valid extern metadata,
and `implemented_by`. The linked executable observes logical seven as nine,
demonstrating the executable trust gap. This is a fixture result, not a
general runtime-conformance claim.

The [receipt](receipt.json) binds commands, hashes, import modes, results and
**preliminary** statement traversal declaration counts for six current core
roots. The traversal lacks an environment-derived inductive-to-recursor reverse
index and quotient-family edges, so these are not full frozen-rule closure sizes.
Its expression constant extraction uses Lean's `Expr.getUsedConstants`, not a
separate expression walker. The metadata comparison imports share one process;
the required process-isolated crosscheck remains open. It does not measure
encoded closure byte sizes or set an exporter budget.
The `/proc` open-file sample saw the core Transition olean, but short-lived
opens can be missed; total import-library inventory remains incomplete.
`loadExts=false` is not a sandbox. `loadExts=true` required enabling initializer
execution before each import. Explicit plugin arguments were empty; plugins
remain an independent execution route. Other initializer classes and kernel
replay were not tested. This gate is a precursor to M7 schema freeze, not the
full exporter or an offline verifier.
