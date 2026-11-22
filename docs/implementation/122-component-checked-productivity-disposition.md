# 122 — Component productivity over actual checked states

Parent disposition of Fable counsel668d9faf. This is a correction to the proof contract in121, not acceptance or an executable change. Counsel is retained in `experiments/component-design-parent/projection-known-counsel.json`. Accepted118, the consolidated signature checkpoint, EXPECTED.md, report121 and all upstream sources remain byte-identical.

## Finding and exact scope change

Actual `SchemaWF` includes the schema's table validation, graph well-formedness and activation. It does not include `projectionsKnown`. Actual `checkProjection` additionally checks every retained binding's source specification and output code, including disposed bindings. `checked_schemaWF` forgets that fact. The frozen expectations explicitly require disposed history to pass structural/projection/activation checks; a disposed foreign owner is not exempt from those checks.

The reported counterexample uses a live parent source0 and a disposed owner33/source999 binding. The parent inspected the actual definitions and failed witness attempts, but a clean compiled counterexample is still required. Do not describe the failed attempts as proof negatives or executable kills. `checkProjection` reports `.projection`; `stage` maps that failure to `TxnFault.schema`.

The original `StageProductivityObligation` and `ConcreteStageProductivity` require only SchemaWF and successful prepare. Preserve those named propositions as historical obligations; do not silently change their types or claim them proved. This disposition explicitly supersedes that premise for the next productivity theorem with the full checked-state predicate below. Once the actual negative theorem compiles and its receipt is verified, record the old obligation as refuted, not merely abandoned.

This narrows the proposed theorem's domain, and must remain visible. It does not reduce the behavior promised for actual admitted states: the new predicate must be derived from successful admission and successful stage, rather than supplied by a host or assumed for all raw constructors. Progress over arbitrary upstream `StagedWF` or `Aggregate` values remains an explicit upstream gap. Do not advertise that broader guarantee until a separately reviewed invariant revision or reachable-state theorem establishes it.

## Adopted additive boundary

In new proof modules, define a clearly namespaced predicate equivalent to:

```lean
def Checked (s : Schema) (state : Canonical s) : Prop :=
  SchemaWF s state ∧ projectionsKnown s state = true
```

Earn its equivalence to `Nonempty (CheckedProjection s state)` and to success of the actual `checkProjection`. The latter requires the real graph-check completeness argument, including graph key uniqueness and actual activation completeness; no law-field assumption or alternate checker is permitted.

Earn `admitted_checked` from actual `admitCanonical` success and `stage_checked` from actual `stage` success. Then state the new `CheckedStageProductivity` over Checked plus actual successful preparation, retaining the exact output Domain and command-image conclusions of the original obligation. No evaluator fuel/depth premise belongs on stage.

For the concrete instance, prove preservation of the literal all-binding `sourceKnown (schema ret)` predicate through actual reconciliation. Static source eligibility and output-code agreement are independent of whether a source currently projects a value. Retirement changes authority, not recipe knowledge; parent/source allocation uses the actual known SourceSpecs, and node activation remains a separate obligation.

The existing history guard remains required. Fresh-incarnation/no-reissue theorems conditional on actual stage success keep their existing meanings. Live-validity, IdentityTransition, graph activation, actual evaluation and installed observer behavior from121 remain owed.

## Unchanged execution and rejected shortcuts

Do not duplicate projection knowledge in `tableValid`, change `.projection` to `.owner`, alter reconciliation, discard disposed bindings, restrict checking to live entries, or change accepted generic SchemaWF now. The three inspected entry/exit paths—`admitCanonical` used by initialization, `prepareTxn` entry and stage exit—already run the full checker. This inspection is not an audit of every raw constructor or a blanket runtime safety claim.

The tableValid-only disposed-owner33 control remains true where history permits it. Full check acceptance additionally requires the known recipe/code and other existing checks. A known child source whose current value is absent remains eligible; an old disposed recipe may project the new Domain value but must still be denied by authority. Neither Checked nor the history guard proves restore/HMR safety against a consistently rolled-back pair.

## Required controls and preservation

Preregister a separate dated supplement; do not edit receipt-bound EXPECTED.md or121. Include: disposed owner33/source0/Nat accepted; absent child source11 known with no projected value; remounted old source11 denied despite its new projected value; disposed node with activation checked separately. Negatives must distinguish unknown source999, known source0 with wrong String code, child-history-valid unknown source, history failure taking `.owner` precedence, live unknown source rejected by live-shape validation, and an unregistered node rejected by activation.

Retain the successful actual counterexample to SchemaWF-only productivity alongside passing Checked controls. Later matched derivatives must discriminate missing-spec acceptance, dropped output-code equality, live-only projection checking, and bad child-source allocation. No mutation credit is earned before execution against independent expectations.

The existing owner may repair the witness and implement these additive checker-equivalence/preservation proofs serially. Preserve current proof sources and receipts before revisions. Return a focused checkpoint; the larger corpus/audit/mutant campaign, independent acceptance, runtime and new fanout remain held. Disk-only paths, default proof limits and per-invocation shared-lock fairness continue.
