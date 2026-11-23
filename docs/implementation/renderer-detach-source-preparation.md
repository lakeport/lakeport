# Detach source preparation — uncompiled candidate

Parent baseline `acc3b195da789605c6bce23b1ad5fb8acc1ea6c3`. No production
Lean repair is committed. Full renderer core remains **NOT PASS**.

The combined unapplied patch is
`/home/ubuntu/.cache/lakeport/tasks/renderer-detach-source-prep-20261123/detach-combined.patch`,
SHA-256 `e93a14e296f2543c08ca36aa61db5ceb187412b37a25f63c8ee09c969ebe47bf`.
It includes input insertion patch SHA-256
`66ddcc0ed58ea8e88bbf69ad3ea4524e0ed9447888f1358cf3b5a9025b623ce8`.
Candidate sources and per-file SHA-256 values are in `candidate-source/` and
`static-report.json` beside the patch. Historical evidence is unchanged.

## Candidate design

Operations retains the old detach body as `detachRef`. Search uses heap frames:
`down` retains label, original children and siblings; `side` retains label and
original children. A hit retains children in the detached singleton and rebuilds
ancestors with a separate self-tail function. Child failure resumes siblings;
side failure pops. The private weight is three per forest node plus pending
sibling weight and two per down frame, or one per side frame. It occurs only in
termination proofs. `detachContinue` describes structural continuation semantics;
`detachSearch_eq` and `detach_eq_ref` state unconditional result equality.
These are uncompiled proof sources, not admitted theorems.

Explicit `detach_nil` and `detach_node` equations replace structural unfolding
at proof sites in Operations and Diff.Forest. Existing hypotheses and public
lemma applications remain on actual detach; no global simp attribute is added.
The inherited insertion proof transports in Diff.Forest and Diff.RemoveCreate
are retained. BaseIndex and CompleteDiff executable definitions are unchanged.
No FI/FP proof statements or witnesses were changed: the compiler wave must
check their definitional-reduction witnesses and introduce explicit local
`detach_eq_ref` transport if elaboration exposes a use-site failure.

Six candidate files: Operations, Diff.Forest, Diff.RemoveCreate,
RendererTailRecStress, OperationsSiblingRegression (inherited input), and
OperationsDetachRegression. Static raw signature comparison through declaration
assignment preserved 84 Operations, 41 Forest and 32 RemoveCreate theorem
signatures found by the scanner in this baseline, including private declarations.
This count is not a kernel subject inventory. Full-file existing `24ccfd1f`
`lean_lexical_views` scanning found no forbidden proof/runtime escape tokens in
these six files. Git whitespace validation passed.

## Model checks and future inputs

`packages/lakeport-host/tests/operations_detach_model.py` passes 10,032 full
remaining/singleton structural comparisons with seed `0xDE7AC4`, random forests,
duplicate IDs, absent/root/middle/tail targets, deep and branching shapes. Three
negative controls distinguish wrong child/sibling order, cutting extra siblings,
and losing saved siblings during rebuild. These are Python algorithm models,
**not Lean execution or formal acceptance**.

The new Lean regression prepares duplicate-child-before-sibling, absent/root/
middle/tail cases and bounded deep/branch parity with repeated result teardown.
Stress mode 6 prepares direct flat-tail detach with structural expected results;
run at 10,000 alongside unchanged mode 1, which retains all seven flat workloads
and its existing strict markers. Existing bounded deep/branch/adversarial modes
remain required, as do the actual linked codegen and unchanged stack checks.
Sizes above 10,000 are exploratory only. Construction, equality checking and RC
teardown have their own runtime boundaries; residual recursion in other
Operations functions remains. Heap frames add allocation and retain forest
references. No asymptotic, all-size, FPS or runtime-stack success is claimed.

## Required parent wave

All Lean elaboration, native tests, generated C inspection, six-kernel replay,
current coherent 221-module SDK rebuild, linked 1 MiB Wasm stress, Node/browser,
CLI/initializer and application acceptance are **UNRUN**. In particular the
recursive proof source and dependent use-site elaboration have not been checked.
No source preparation closes the observed Wasm function 1088 detach failure.
The seventh full-flat root-rem-cre-upd case remains unrun in historical evidence.
The preserved insertion candidate's six kernels/356 subjects and 221-module SDK
(94 rebuilt, 127 reused) do not cover this candidate. Original SDK receipt
`a751a1b4e49405e7032a5dd7f3c669240f45a0f8c5476eed6485a34cf6a583a2`
remains candidate-only; its original absolute sources are not current-checkout
coherence. The separate parent's 31-source derived mapping remains unchanged.

A future cost-saving diagnostic could compile only Operations generated C into
an archive overlay, explicitly labeled **EXPERIMENTAL NOT COHERENT SDK** and
bound to its exact source and archive hashes. That would not replace full current
Lean/kernel replay, coherent SDK or unchanged strict linked stress acceptance.

No delegates, compile locks, Lean/C compiler, linker, Node/Wasm, remote, host, browser or
device commands were used. Task artifacts are disk-backed under the directory
above, with its own tmp directory. Final byte and disk observations and restored
HEAD patch applicability are recorded in `final-state.json`. Only this note and
the lightweight Python model are committed; all candidate Lean sources are
restored or removed from the checkout after preservation.
