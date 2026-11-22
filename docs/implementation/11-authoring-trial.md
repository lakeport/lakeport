# Frozen cold app authoring trial

2026-11-10. Preparation and one cold authoring attempt are complete. The original
preparation protocol below was frozen before launch. A fresh Sol agent completed
the extension in five public compile cycles (20 module invocations); candidate
compile exits were 1, 0, 1, 1, 0. The withheld evaluator passed, and parent source
review confirmed required controls, base-transition reuse and no observed prohibited
constructs. Candidate, notes, original compile logs and scoped assessment are in
`experiments/authoring-trial/completed/`; evaluator evidence is in `evidence/`.
This is one existence result, not comparative authoring advantage or runtime proof.
The intended next step is one useful authored extension, then an architectural
extraction decision. It is not an unbounded series of sample apps.

The task extends the existing pure app with fresh Add item, per-row Remove and
row-owned asynchronous request admission. The app-owned resource remains independent.
Public `Interface.lean` freezes the first-order boundary: canonical AppSlice.State
plus row ticket metadata, monotonically increasing wrapper serial and row answers.
The public task specifies exact ordering, errors, reload semantics, UI controls,
publication validation and base-transition reuse. Existing APIs suffice for this
wrapper; any discovered need for a library edit must be reported, never silently made.

`experiments/authoring-trial/frozen.json` identifies task, typed interface, selected
metadata, oracle, rubric, runners and immutable base sources/audit. `prepare.py`
actually compiled App/View and the existing M7 exporter using stock Lean 4.35.0,
and retrieved 14 selected declarations. Metadata retains exporter unknowns: direct
rather than recursive dependency closure, no exporter kernel replay, unknown
transitive execution trust and unknown source spans. Compiler/exporter/Python and
finite executable oracle are trusted harness components, not proved infrastructure.

Launch a fresh Sol agent with no inherited history only after freezing; give it an
isolated sandbox created by `python3 experiments/authoring-trial/stage.py /tmp/lakeport-authoring-cold`.
The complete launch brief is: "Read TASK.md, Interface.lean, selected-context.json,
and inputs/App.lean and inputs/ViewApi.lean. Implement the task. Edit only
candidate/Candidate.lean and candidate/NOTES.md. Run every compile cycle using
python3 compile.py. No children, external retrieval or sibling inspection.
Report actual results and friction." The public compiler also writes .build and
compile-attempts.jsonl; those are harness products, not additional editable source.
No hidden directory, evaluator, rubric or this preparation document belongs in the
cold agent's input. Isolation is a procedural access restriction in this shared
workspace, not a sandbox security claim.

Parent verification after authoring:
`python3 experiments/authoring-trial/evaluate.py /tmp/lakeport-authoring-cold`.
It checks frozen identities, compiles candidate, audits candidate declarations,
runs the unchanged base audit and independent base trace, and runs the withheld
sequential extension oracle. Manual review remains required for UI controls,
actual reuse of base hostStep, prohibited constructs and helpers outside the
candidate namespace. The source scanner is conservative, not a Lean security
parser. The allowlist is propext, Quot.sound and Classical.choice; new axioms,
sorry, unsafe/partial execution, native decision axioms, execution replacement,
FFI, metaprogramming and IO are denied. No candidate namespace escape is permitted.

The minimal hidden test double rejects every event; it is deliberately not a
solution. Mechanics verification compiles it, audits it and expects the hidden
trace to reject its first productive edit. This separates a functional evaluator
from a purported successful extension. Mechanics receipts are under evidence/.
The oracle checks productive counter/form, add/reverse/request/reply, row removal,
app request survival, removed-row reply denial after add/reload, fresh IDs, stale
epochs, reload and whole-wrapper rollback with zero commands. View validity is
checked on each accepted output. This is a finite pure-model check; no runtime,
Wasm, browser/native rendering, scheduler, cancellation or general temporal proof
is claimed. Multiple logged compile/fix cycles are permitted within one attempt.
There is no invented token cap, benchmark or superiority claim. Cold authoring,
manual review and extraction gates remain pending.
