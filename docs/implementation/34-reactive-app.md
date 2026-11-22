# Reactive application integration

Status: the pure Lakeport.App reference implementation and its frozen acceptance
campaign are complete. Parent-owned independent final review is underway in
`experiments/app-final-review/` and report 51. The parent accepted final-v5 as
review input only. Production, checker, oracle and final-v5 evidence are frozen;
this narrative is outside that source freeze. No host, native, Wasm, HMR, M3 or
full-framework completion is claimed.

## Cleanup-only path successors (2026-11-10)

Russell stopped all builds/checks/evidence execution after OOM kills. No product
work, build, test, review or VM action was run during cleanup. Active App scripts
now use disk-backed private tasks under `/home/ubuntu/.cache/lakeport/tasks/app/`
and shared dependencies under `/home/ubuntu/.cache/lakeport/shared/`; they reject
`/dev/shm` execution paths. The shared toolchain remains untouched at
`/home/ubuntu/shm-offload-20261110/lakeport-contract-toolchain-ubuntu`.

Frozen snapshots, scripts, receipts and their SUCCESS files remain unchanged.
The active script path-only successors and INTERFACE.md have separate before/after
hashes in `/home/ubuntu/.cache/lakeport/tasks/app/cleanup-20261110/`.
Consequently the historical verifier command below is a record of the completed
campaign, not an instruction to run it now: live-path bindings for the changed
active scripts/documentation can report drift. Cleanup does not renew proof or
checker acceptance. Shared cache compatibility symlinks preserve historical
artifact paths; all future task writes must use the disk destinations directly.

## Current receipt and verification

The authoritative entrypoint is
[final-v5/SUCCESS](../../packages/lakeport-app/evidence/final-v5/SUCCESS), matching
its current `latest-attempt.json`. An older manifest or intermediate checkpoint
is not a substitute for this marker.

| Receipt | Value |
|---|---|
| Completed attempt | `600af343-fb86-45b3-9bbc-60dad8658160` |
| SUCCESS SHA-256 | `0a6e86d97ca8193443c5e5206fe0e53088c6f923a421525effa63657459d371c` |
| Frozen input inventory | 82 entries; SHA-256 `20492ecd75e2edb36846d5716b3e56df7d12e0767d52b62b4ea3a864c83a06da` |
| Frozen plan SHA-256 | `3e47aa85969271098041442e63f270736c6b2816bd06cd9a41c9700525ebb93f` |
| Independent oracle SHA-256 | `f969ce694a7af1714d0a8497a61e0bbad715ba7a74e9f506845a0e66fac75cc9` |
| Bound source/toolchain/artifact/log/receipt paths | 3,546 |

Both module lead and parent ran verification of all 3,546 bindings without a
mismatch. This is receipt verification, not the independent semantic review.
The exact current receipt can be checked from the repository root with:

```sh
LAKEPORT_APP_EVIDENCE_VERSION=final-v5 python3 packages/lakeport-app/scripts/full-check.py verify
```

The frozen [plan](../../packages/lakeport-app/evidence/final-v5/plan.json),
[sources](../../packages/lakeport-app/evidence/final-v5/frozen-inputs.json),
[coverage](../../packages/lakeport-app/evidence/final-v5/coverage.json), build logs
and checker source identify the build order, commands and exact inventories.
Builds used task-local artifacts and at most two single-job Lean compilation
slots. No upstream olean was rebuilt or modified.

| Checked inventory | Result |
|---|---|
| Sequential source modules | 46 compiled |
| Independently specified requirement gates | 44 passed |
| Exact named axiom audits | 320 subjects and complete per-subject closure sets matched |
| Retained representation roots | 20 passed, with constructor-field inventory |
| Checker canaries | 25 exact ordered cases passed |
| False-claim controls | 10 rejected with intended diagnostics and matching positive controls |
| Broken-import control | Rejected as setup failure, never a semantic mutation result |
| Runtime exact-expression witnesses | 13 passed; consumer counterexamples also checked |
| Source mutation controls | 28 classified; 22 named-theorem stops and six static-typing stops |

The 320 audited declarations comprise 299 framework/consumer declarations and
21 additional witness/control declarations. Their actual closures are: six
empty, 72 using only `propext`, 199 using `propext` and `Quot.sound`, and 43 also
using `Classical.choice`. No project axiom, sorry, unsafe, partial,
implemented_by or native_decide is admitted by the production gate.

## Implementation and actual guarantees

[Lakeport.App](../../packages/lakeport-app/Lakeport/App.lean) exports Identity,
Declaration, Schema, Project, TxnM, Reaction, ViewPlan, SettleTypes, Settle,
Aggregate, Driver and Gates. It imports no host implementation.

Canonical domain storage is literally `Term`, accompanied by canonical-image
proof evidence and a first-order identity table. Typed Domain values are decoded
transiently. Graphs are rebuilt from canonical domain/table state; no graph or
memo cache is retained as a second authority. Canonical-image admission,
projection checks, Graph.WF and ActivatedGraph are distinct obligations. The
concrete app supplies codecs, projections, checked registries and actual proofs;
an abstract record of assumed laws is not used as their implementation.

The retained aggregate contains closed domain/command/route Terms, identity and
subscription data, observer baselines and markers, a checked `View Term Term`,
its input Term and earned evidence, and commit/job/readiness metadata. Static
schemas, view plans and registries, and transient TxnM/ReadM continuations, may
contain functions. A codec or a Type 1 universe alone is not a no-functions
claim about its typed Domain. The mechanical retention audit rejects function
fields and unapproved constructor types; positive, closure, generic-domain and
route-sidecar canaries exercise it. This is a kernel-environment field audit,
not a compiled-heap or runtime-sealing proof.

TxnM has pure, dispatch, read and reject constructors. Dispatch accepts domain
events, subscribe declarations and unsubscribe keys. Actual ReadM programs see
the staged state after preceding dispatches. Nested bind flattens, full action
traces correspond to the action fold, and filtering domain events yields the
separate legacy domain-fold/command-order result. Reads use one fixed depth and
thread their remaining fuel through intermediate reads, final view preparation
and ascending observer demands. The driver prepares one outer candidate;
rejected work restores the exact old staged domain/table/declaration frontier
and emits no new commands.

Identity checks preserve issued/disposed frontiers and surviving binding
recipes, and reject stale full identities rather than comparing raw indices.
Actual row removal disposes owned targets, reorder preserves survivors, and
allocation does not reuse removed keys. Reload creates a fresh graph epoch;
module epoch remains the static registry epoch. General reconciliation/staging
proofs preserve live base roots along reachable domain-event sequences. Safety
of an arbitrary admitted table does not by itself promise every read succeeds;
productive rendering additionally uses the earned live-root invariant.

External diagnostics contain only finite categories, step and SubjectDesc.
Sanitization exports a handle only when it is live/resolvable under the old
identity authority. Otherwise it filters internally captured issued-at-failure
provenance by full old-issued identities, deduplicates in first-occurrence order,
and emits only a transaction-local ordinal. Unknown, stale and old-disposed
subjects yield none. A newly allocated handle disposed later in the attempt may
still have a historical, non-resolvable ordinal. Internal TxnFault and its
provenance list are not retained or supplied by the external facade.

### Subscriptions, queue and publication

A subscription is closed declaration data: full owner handle plus logical slot,
target, named reaction and Term parameter. Schema owns the sole signature lookup;
the later ReactionRegistry supplies bodies indexed by that lookup. Registration
checks staged owner/target liveness and binding, known signature/codes, parameter
typing and capacity. Identical same-key registration is idempotent; changed
registration and unsubscribe/re-subscribe allocate fresh nonreused SubIds.
Subscribe returns Unit, and failure restores the tentative frontier. Domain
actions prune declarations through the same canonical layer.

Full-handle SubKeys are explicitly rejected by durable-value checking. They are
not cross-reload identities: M6 must reconstruct keys from stable logical
owner/slot identities under its fresh epoch. Initialization validates raw input
and reconstructs observations; it is not durable checkpoint resumption.

New subscriptions seed lastSeen and lastAttempted from the final graph without
an initial reaction. Surviving subscriptions retain attempted baselines, update
lastSeen, and keep one dirty marker per incarnation. Coalescing preserves first
pending position, appends newly dirty IDs in canonical order, and removes equal
pairs inside the candidate. Execution derives the reaction from
(lastAttempted,lastSeen), so 0→1→2 attempts (0,2), while ABA 0→1→0 removes the
marker. Tests include already-pending markers across actual queued commits,
not only batched edits before a single settle. Replacement, re-subscription and
owner disposal cannot transfer an old marker to a fresh incarnation.

A queued pop occurs only inside preparation. A genuinely executed attempt stages
lastAttempted=attemptedTo in its inner base. If its body or final settle fails,
one administrative candidate preserves the old domain/table/view, consumes the
head, carries that attempted metadata, increments CommitId once, decrements the
positive job budget and emits zero commands. Host rejection restores the entire
old aggregate, including marker, metadata and budget. Valid subscription records
are proved to activate, so an impossible reaction-decoder failure cannot count
as a body execution.

Every accepted queued pop decrements a positive jobsLeft, including a defensive
dead-owner skip. Zero-budget and dead-owner skips do not execute a body or advance
lastAttempted. Dead-owner pops are unreachable under admitted aggregate
invariants and eager pruning; coverage tests actual disposal/pruning plus the
general skip contract, without fabricating invalid aggregates. A zero-budget
observer can be explicitly starved: idle does not imply all observers current.
Later changes compare against the last attempted value.

Queue length is bounded by maxSubscriptions. The actual drain implementation
uses a piecewise rank: dirty.length at zero jobs, otherwise
jobsLeft+maxSubscriptions. It proves at most initial jobsLeft+maxSubscriptions
accepted queued commits in an input-free execution until external readiness or
terminal/disabled readiness. Neither that additive bound nor
jobsLeft+queue.length is claimed to decrease at every step. Persistent host
rejection and runtime fairness are outside this theorem.

Every outcome computes readiness in Lean. Pending work defers external input
without consuming it or changing state. Empty/nonempty queue iff statements
require enabled, nonterminal premises; terminal readiness is absorbing. App
CommitId is a pure Nat-based app identifier, distinct from renderer host delivery
commitId/releasedThrough. No lockstep or wire mapping is assumed.

### Concrete consumers

The [reactive examples](../../examples/reactive-app/) implement counter, form,
keyed-list and row-async consumers. Actual signal reads prove typed
renderViaSignals=legacyView before route mapping, and the retained tree is exactly
that view mapped through checked event/field encoders. These success theorems
cover admitted reconciled tables without assuming the demanded inputs equal the
domain. Separate reference/completeness and reachable-root arguments establish
productive cases. Mapping preserves structure, keys and props; route admission
checks code, typing, canonical decoding and current owner epoch.

The main view demands eleven source roots and a named derived count-text node.
Enabled state and form errors are pure typed-render computations from demanded
count/draft, not separately cached nodes. No node-level cutoff performance claim
is made for them. The row adapter additionally reads a named full encoded row
state source, alongside serial/pending/answer projections and row-owned derived
answer targets. Those targets read the live row identity and canonical answers.
Whole-state decoding and other pure computation are outside evaluator fuel;
this reference is not a fine-grained memo optimization.

The new RowAdapter factors pure preparation from the legacy Candidate seam and
proves publish(prepare)=legacy step without editing legacy examples. Its codec
covers the complete row-resource state. Checks include stale/current tickets,
reply rejection after owner removal, a surviving row's reply after another row
is removed, reorder/fresh allocation, actual derived-answer reads, callback
pruning, reload and complete late-failure rollback.

Other concrete gates cover counter 0 through 10 and cap rejection, Ada/blank form
submission, staged read-selected continuations, actual-run tentative provenance
including two allocations, dynamic untaken stale/cyclic branches, demanded
faults, a staged diamond, and shared fuel across distinct transaction reads and
final view/observer demands. Root direct traces remain empty; node/body immediate
reads and transitive footprints are tested as different things.

## Evidence scope and mutation interpretation

The independent literal oracle was frozen before mutations and remains unchanged
across final-v1 through v5. The runner checks actual values, then emits its literal
requirement payload; failures emit a mismatch. These are explicitly documented
Bool witness gates, not a claim that every JSON field is a raw evaluator dump.
Coverage maps each gate to its actual assertions and limits.

All 28 full-source edits preserve their diff, original/changed hashes, setup
baseline and first substantive compilation result. No full mutant reached a
runtime oracle failure: there are **zero full-mutant runtime oracle kills** and
no executable derivative. The semantic ledger separately records ten justified
false universal properties, 15 compiled exact-expression counterexamples, one
maintenance-only case and two structural controls. A still-true theorem whose
proof script breaks receives no semantic credit, nor does a static typing stop
alone. Exact edited expressions, required propositions and concrete valid inputs
support the separate counterexamples. The mutation-source correspondence receipt
distinguishes the edited source from the module where compilation first fails.

The reset-growth witness uses TxnM.read(ReadM.pure v)(fun _ => TxnM.pure …), at
depth eight with remaining zero. The changed read allowance returns remaining
eight, falsifying run_budget; TxnM.pure alone does not traverse the mutation.
Shared-demand and shared-settle oracle cases separately test per-demand fuel
threading. Duplicating Report.publicationTrace falsifies only that pure diagnostic
trace theorem. It does not demonstrate actual early notification or duplicate
domain publication. The no-inner-publication-operation structural control and
real nested bind/final-settle checks remain separate.

The axiom wrapper uses the same pinned Lean.collectAxioms API as the built-in
command. It checks exact subject existence before traversal, unique resolution,
unambiguous full Name encoding, complete closure and deterministic ordering.
Every subject's exact closure is compared with frozen expectations. Strictly
normalized built-in transcripts agree on all 320 sets, with unknown lines/names
rejected. This is formatting/extraction consistency, not independent axiom
discovery. API source/artifact, wrapper source, raw transcripts, name validation,
canaries and per-subject expectations are bound in the final receipt.

The checker fails closed on stale markers, source/artifact drift, missing or extra
subjects/axioms, malformed/partial output and unintended negative diagnostics.
Setup/import failures are never semantic kills. Prior attempts are preserved:

| Attempt | Disposition |
|---|---|
| final-v1 | Compiled/checks ran; exact audit parser rejected wrapped built-in closure output. |
| final-v2 | Wider pretty-print setting did not change final message wrapping; failed closed. |
| final-v3 | Superseded by stricter per-subject requirements; also recorded a control id/name normalization harness failure. |
| final-v4 | Clean baseline passed; mutation campaign stopped at unchanged baseline root containment, before any mutant. |
| final-v5 | Uniform explicit snapshot root for campaign compile/run; clean baseline, all controls and final binding verification passed. |

## Provenance, trust and remaining gates

The adopted semantics are the final parent disposition in
[handoff 32](32-reactive-transaction-handoff.md), including the later queue,
subscription and retention corrections. Focused Fable counsel was design
reasoning, not a build or final review.

The signal source manifest remains
`c240ff6a6697b889324375fc5b5debbd4003d48dd0ce21bd1373a53d75d779db`.
Core source-to-artifact receipt/trace bindings and consumed legacy example sources
are checked; arbitrary present oleans are not accepted as their provenance.
Core, signals, codecs and legacy examples remain read-only. The installed toolchain
is Lean 4.35.0, commit `eb6cafb7290e8bd5f2937522d8d804f58f02bafc`.
Python 3.12.3, its resolved binary hash, Lean binary/version and pinned API
source/artifacts are recorded. The kernel, these foundational axioms, installed
toolchain and checker implementation remain trust dependencies; model proofs do
not establish target runtime conformance.

Historical interface attempt `f3c6062fb18b487bbfbd6e6a7ba80272`, source-manifest
SHA-256 `b67c550a4f0d2d230cb52e8a9832383bbde3ce2ce39bc0abf48ef0aa41bdf043`,
was accepted after independent [review 43](43-app-interface-review.md).
Its archive SHA-256 is
`3681b8adfb05f8e32ac53d147dd976960bd69773f53072300248c70d5c8bfeec`.
That acceptance is snapshot-only. The subsequent umbrella export/build-order
edits are covered by the current receipt, not inherited historical acceptance.
Additive, consumer and runtime checkpoints remain available; their overlapping
counts must not be summed as final audit inventory.

The concrete legacy app support remains owner 7/lifetime 0; unsupported lifetime
admission is tested. No general runtime epoch authority, durable migration,
handle unforgeability, compiled-heap closure, physical effects or persistent
observer delivery claim is made. Host capture buffering/overflow, host ack and
capacity refinement, persistent-rejection liveness, finite-width identifier
exhaustion, native/iOS execution, compiled Wasm, HMR and optimized M3 refinement
remain unpassed. Future quiescence needs an empty app observer queue plus host
Idle/no held commands, not merely no held commands.

The parent has launched one independent final review in report 51. No duplicate
review was commissioned here. Memo integration remains gated until this receipt
and independent acceptance. The adopted future design in
[handoff 50](50-memo-app-integration-handoff.md) is additive above frozen App and
Memo: it must cover arbitrary ReadM bodies through Memo.body/bvalue, outer read
charges and threaded remainders, canonical-equality transport for declarations,
event rebase, exact-old rejection, accepted administrative old-cache retention
and full Driver Report erasure. Work accounting remains output-only and includes
logical rebase entries scanned. It does not refactor this reference around a
shared interpreter or add a reference-execution sidecar. No such implementation
is part of this module's receipt.
