# Initializer semantic review parent reconciliation

The [independent semantic review](initializer-semantic-repair-independent-review.md)
is integrated locally from `47186dad` as `7eaf4003`. Its verdict remains **not ready
for production acceptance**. Parent verified the four retained control/corpus/
interface artifact hashes and reran all 51 prototype/control/harness tests.
No production Lean optimizer code or accepted CLI binary changed.

The reviewed parser/3 and planner/2 tighten preprocessing/scope recognition,
constant-helper freshness and once-cell ownership, ambiguous symbol-provider
handling, descriptor/nm/hash schema checks and emitted-C trace modeling. These
are executed Python prototype decisions and schema checks, not a verified native
artifact bridge. C-mode/header/flag binding, actual object/section provenance,
real linker behavior, allocation assumptions and compiled trace parity remain
production gates. The unchanged 221-file classification counts establish only
that this recognizer still accepts a productive source subset.

## Additional simulation-invariant counterexample

The unapplied v2 draft restricts its top-level law to sequences from empty state
and excludes exhausted-fuel reference traces. That addresses the earlier arbitrary
starting-state counterexample. Its separate inductive obligation still quantifies
over arbitrary state pairs satisfying `SimState`, however, and constrains inert
bootstrap guards only on the reference side.

Take a guarded inert bootstrap initializer, reference `visited=[]`, pruned
`visited=[initializer]`, both bootstrap flags false and traces empty. The v2
relation accepts this pair, but the reference evaluation emits runtime bootstrap
while the pruned evaluation skips its visited guard. This refutes that stated
inductive obligation; it does not refute the top-level law from empty state.

A new Python regression case executes this counterexample and verifies that a
symmetric visited-implies-bootstrap condition excludes the bad pair. All 52
combined tests pass (23 prototype and 29 existing groups). A separate full draft
adds that condition on the pruned side and updates the proposed empty-state proof:

`/home/ubuntu/.cache/lakeport/tasks/polish-orchestration-ixh7p28u/initializer-simulation-invariant-prep/init-semantic-interface-v3.patch`

SHA-256: `0924470f029ec2b4052b4cbe06e75aa14d1be926e90c39d021a79fc09b2d75ec`

`git apply --check` and full-source lexical checks pass. **The draft is unapplied
and uncompiled; no Lean theorem or pruning equivalence is claimed proved.** Its
control/metadata is in adjacent `preparation-and-control.json`. Historical v1/v2
drafts remain untouched. Production implementation must prove its actual planner
against an adequate invariant, not assume that strengthening this relation alone
completes the proof.

## Native environment composition

The [prepared clean-environment patch](native-stub-clean-environment-preparation.md)
also remains unaccepted. Its independent namespace must be reconciled with the
planned symgraph/4 contract. Hashing per-invocation temp paths and staged archive
paths prevents reuse when those paths change; use stable verified semantic/tool/
source identities while recording scratch locations separately where safe.
An empty verified compiler home, backend/assembler/config identities, reproducible
stage-path handling and safe concurrent cache publication still require execution
and tests. Neither the draft nor the rejected combined binary may be promoted
from source checks or the old pure-counter size measurements.
