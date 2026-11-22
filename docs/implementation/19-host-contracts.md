# Pure host contracts and renderer handoff

2026-11-10. Review candidate for M5a; no ABI freeze or production-renderer claim.
The implementation is [lakeport-host](../../packages/lakeport-host/README.md).
Reproduce its local checks with:

```sh
python3 packages/lakeport-host/check.py
```

The checker builds the local-path core dependency and host library using the
installed stock Lean 4.35.0 toolchain, checks productive/error examples, audits
seven exact theorem names, and rejects four false success claims. Actual output,
source hashes, compiler hashes and negative diagnostics are recorded in
[checks.json](../../packages/lakeport-host/evidence/checks.json). The transitive
logical axiom output is empty or `propext`; this is not an executable-trust
closure audit. No downloads, codec edits, historical experiment edits, browser,
Wasm or native-host execution were part of this package check.

## Foundation and intended boundary

`LakeportHost.Reference` imports the actual public core transition/view types.
Its namespace is `Lakeport.Host`. Core does not depend on host. Host has no
codec dependency, event/field payload parameters, DOM types, routing callbacks,
IO or foreign execution declarations. Future wire modules consume the codec
package separately. Generic application routing remains typed Lean data derived
from the annotated **committed** `View`, not a JavaScript routing table or a
second store of domain logic.

`HostTree` is an immutable flat ordered forest: nodes contain nominal `NodeId`,
semantic `Props`, and ordered child IDs; the forest has ordered roots, epoch,
allocation frontier and exclusive natural capacity. Text, button, input and
group are the semantic kinds. Buttons carry native label/enabled metadata;
inputs carry label/enabled/error metadata separately from controlled value.
Native disabled, labeling and error semantics are backend obligations, not
claims established by storing strings and flags.

Addresses are lists of `Segment.position index` or
`Segment.keyed (owner,lifetime,key)`. These constructors cannot collide. A
keyed boundary is represented semantically as a group; renderer annotations
must retain the address segment distinction. Full identity matters, including
owner and lifetime. Stable matching is scoped to the parent's address. The
first renderer treats cross-parent app moves as remove/create; the reference
`place` can also express general reparenting. No focus/selection preservation
promise follows from either behavior.

`NodeId` has a private constructor and serial inspection. `nextNodeId` returns
an allocation candidate only below capacity. Create requires exactly that
frontier and rejects live duplicates, nonfresh IDs and exhaustion; it appends a
fresh root and advances the frontier. Remove deletes a reachable subtree and
never reduces the frontier. Place detaches a subtree then inserts its ID at a
post-detachment sibling index under a group or among roots. It rejects missing
target/parent, non-group parent, cycle and invalid index. Semantic setters
reject missing targets and wrong kinds. Removal is allowed to delete a root;
empty and multiple-root intermediate forests are intentional. A renderer's
committed projection relation separately determines its expected root shape.

The supervisor must retain the allocation frontier across remounts within the
same epoch and assign fresh IDs and generation. A reset in the same epoch
would violate the intended incarnation guarantee. Nat avoids arithmetic wrap;
a later wire-bound admission gate must reject overflow before writing state.
No existing wire bound is silently imported or claimed here.

## What is checked

`prepareOp` is inspectable raw operation semantics. `checkedOp` validates both
input and proposed output. `applyOp` returns old tree plus structured error on
failure. `prepareBatch` evaluates sequentially in immutable intermediate
states; `applyBatch` returns the **entire original tree** if any operation
fails. A successful batch returns its final tree. This is model rollback, not
DOM rollback and not a guarantee about an application command already issued.

`wellFormed` checks unique node IDs, unique incoming references across roots
and all children, exact live references, group-only children, allocated IDs
below the frontier, frontier below capacity, and reachability of every node
from a root. Traversal uses `nodes.length + 1` fuel and returns false when fuel
runs out. In an n-node valid forest a simple path has at most n nodes; this
bound does not reject an ordinary deep chain. Success requires every node to
be reached. Together with unique incoming references this excludes disconnected
cycles; a cycle cannot acquire a root path without a duplicate incoming edge.
The mathematical soundness/completeness theorem relating this Boolean
predicate to a separately defined inductive forest remains **unproved**.
`graphError` distinguishes duplicate IDs/references, dangling references,
illegal leaf children, cycles and unreachable nodes in that diagnostic order;
other malformed allocation cases report invalidGraph. It is not an iff theorem
for each error. Truncation never becomes validator success.

Checked named results over the actual definitions:

| Declaration | Established scope |
| --- | --- |
| `checkedOp_valid` | Every accepted operation satisfies `wellFormed = true` |
| `prepareBatch_valid`, `batch_success_valid` | Every accepted batch satisfies that predicate |
| `batch_error_atomic` | Every rejected batch returns exactly the old host tree |
| `Protocol.oversize_exact_old` | The generic staged capacity gate returns exactly old state and ReplyTooLarge when capacity fails |
| `Protocol.composing_no_value_write` | The pure value-write decision is false while composing |
| `Protocol.watermark_nondecreasing` | `max old acknowledged` never decreases the watermark |

The capacity helper stages an already accepted proposed state and receives its
commit ID; it does not implement admission, increment commit IDs, copy replies,
or prove that a real encoding fits. The watermark helper alone does not
implement release-once. The composition helper does not implement an IME or
emit operation lists. These limits prevent using small helper theorems as a
receipt for the full protocol.

Concrete kernel-checked examples exercise productive create/place/text update,
subtree deletion, preserved frontier, exhaustion, wrong kind, cycle, duplicate
ID, invalid index, graph errors and whole-batch rollback after an earlier
successful mutation. Text examples cover unchanged, denied, transformed and
composing decisions. Four negative fixtures claim success for missing target,
wrong kind and cycle, or loss of old state after a failed batch; each fails
with a targeted false-proposition diagnostic. This is finite falsification,
not an independent runtime conformance oracle.

## Protocol data and required transitions

`LakeportHost.Protocol` provides `Outcome`, `Phase`, canonical-domain/protocol
`State D Command`, held commands, `(commitId,index)` command identity,
undispatched summary, `Envelope`, origin and text observations. Canonical D is
separate from the host replica and protocol observations. These are ordinary
first-order types: their constructors do **not** enforce the following temporal
invariants. No full protocol state machine is implemented in this task.

| Trigger and phase | Required state/outcome behavior |
| --- | --- |
| Bad transport or admission, before any write | TransportRejected(reason); no domain/protocol writes, no issued application commands |
| Encoded reply exceeds caller capacity | ReplyTooLarge with no unbounded required-size field; exact entire old Lean state retained; browser may already have edited, so host explicitly enters Desync rather than resending that edit |
| Domain denial, no handler, or protocol observation only | NoCommit(cause); retain D and commitId; no application commands; protocol observation and corrective host operations are permitted |
| Accepted transaction while Idle | Every accepted transaction increments commitId even if D compares equal; stage all checks/encoded capacity first; commit D on successful reply copy; hold commands and enter AwaitAck generation |
| Matching presentation acknowledgment | Presented; release only the currently held matching commit once, stamp each command `(commitId,index)`, clear held, return Idle; releasedThrough is nondecreasing, not strictly increasing on every acknowledgment |
| Presentation failure | Retain committed D and held commands; enter Remounting/AwaitRemountAck with fresh IDs and generation; discard composition/divergence and invalidate old node IDs |
| Recovery acknowledgment | Matching recovery presentation may release the retained held commands once; never retry commands already issued |
| Second failed remount in one incident | Retired with undispatched summary; held application commands remain unissued; no endless retry |
| Remount reply is oversize | Commits nothing in Lean; host explicitly retires; no claim that an oversized recovery succeeded |

There is one flight only. Busy events queue on the host and do not mutate Lean.
Ack/recovery admission must check phase, epoch, generation and held commit,
not merely compare a watermark. Application async results still require their
complete current app ticket; commit watermark alone grants no authority.
TransportRejected and ReplyTooLarge must be checked before **any** Lean-state
write. NoCommit is a different outcome from accepted unchanged D. Browser
failure leaves committed D in Lean; remount recovers presentation. No DOM
rollback or exactly-once external-world action is promised. The C reply-copy
commit boundary remains a trusted, tested bridge that must be rechecked for the
new codec/artifact.

## Text, queued events and admission

`recordText` records last reported text and normalizes `diverge` to a difference
from the committed input value. `observedValue` overrides committed text with
that divergence. The observed host tree is the committed view with these live
controlled-node overrides. While composing, `effectiveValue` also overrides the
presentation target with reported composition text and `needsValueWrite`
suppresses setValue. T1 must therefore compare against this effective target,
not demand raw domain text on a composing input. These helpers do not by
themselves maintain the observations list, latest live browser values or
composition transitions.

Composition-end captures final text first, then reconciles; domain dispatch
occurs only if final text differs from last reported text. Required renderer
traces are: accepted unchanged text emits zero setValue; denied text emits one
old-value correction; transformed text emits one new-value correction;
composing text emits zero until end. Those exact operation-count properties
remain renderer obligations. Actual OS IME behavior is untested here.

Each immutable captured event has epoch, captured generation, node ID, kind,
composition sequence, payload and Captured/Resync origin. `transportSeq` is
assigned **at send**, not capture: dropped queue events consume none. Admission
checks epoch, live incarnation ID, enabled/kind compatibility and composition
sequence. Value-bearing events additionally require
`capturedGen >= lastValueWriteGen`; a coarse scalar is allowed. Queued clicks
do not require generation equality. They intentionally route using the current
committed annotated view, provided their node incarnation is still live.

The browser queues immutable captures while busy. Overflow drops the incoming
event, counts the drop and flags affected text for resync. When idle and not
composing, a resync captures a **fresh live** payload with explicit Resync origin;
this origin is hidden from the domain event. Failed resync enters Desync except
for a dead target. No synthetic event reentry or loss-free queue claim is made.
Queue storage, drop accounting, composition admission, resync and retirement
are documented obligations, not implemented by the foundation's Envelope type.

## Renderer proof targets and gates

The intended next module supplies annotated committed trees, address matching,
allocation, semantic diff, routing and the protocol interpreter. Before fanout,
review and freeze exact signatures with Astra; this package is a candidate.
Per-operation validation is a reference guard, **not** permission to substitute
validation for the general diff correctness proof.

| Target | Required bridge; current status |
| --- | --- |
| T1 | Applying generated diff to observed host equals effective presentation target; not implemented/proved |
| T2 | Host validity and allocation/incarnation preservation for renderer output; accepted reference batches validate, renderer preservation pending |
| T3 | Matched same-parent full identities retain IDs; new/remounted identities receive fresh IDs; pending |
| T4 | Mount yields the correct annotated semantic projection; pending |
| T5 | Current committed routing preserves typed event/field payloads and admission; pending |
| T6 | New semantic wire codec correspondence including Unicode/NUL and bounds; consume completed codec package later; pending for renderer |
| T7 | One flight, reply-copy commit, matching ack, held release-once, remount/retirement, text/queue admission; types and obligations only |

Parent entry classification: core review is closed; actual-source NatLE/u32
proofs are frozen/passed. The parent reports the repaired bounded reentry corpus
208/208, an old-glue negative with 108 failures, fresh generation of 653 C
files and 653 objects without reuse, unchanged source hash, and 1452 current
artifact hash checks. These are parent-supplied entry evidence, not reproduced
or transferred to this package's new semantics.

W2 copied-message capacity/rollback, retirement and source-codec correspondence
are bounded entry prerequisites met; richer semantic data, Unicode/NUL and
new-codec native/Wasm traces are renderer exit requirements. W3 one current
Chrome entry is met (the reported runtime variant is Chrome 156 step1/fault,
online only); released Safari, Firefox and mobile coverage remain full web
support gates. W4 text/a11y/IME protocol shapes are specified now; echo,
composition, labeling and control checks are renderer exits; real OS IME,
mobile keyboards and full text deadlines remain unpassed. W5 the existing CSP,
wasm32/main-thread baseline is sufficient entry; new glue inventory, CSP and
new-artifact resource measurements are exits, with no performance-budget claim.
W6 remount/retirement generation semantics are model prerequisites; full
reload isolation, code/state HMR and activation remain separate future gates.
No missing platform or browser gate is silently downgraded by this foundation.
