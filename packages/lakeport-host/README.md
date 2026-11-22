# Lakeport pure host foundation (provisional)

Current source/proof checks and runtime gates are tracked in
[the unfreeze plan](../../docs/implementation/214-pre-release-unfreeze-plan.md).
The runtime closure builder compiles this package from source; `lakeport test`
runs the CLI suite. Historical checker receipts describe their original source
subjects. Core remains a local dependency.

`LakeportHost` imports pure `LakeportHost.Reference` and `LakeportHost.Protocol`.
The runtime namespace is `Lakeport.Host`. Core never imports host. Host does not
import codec or browser code. These are review candidates, not a stable ABI.

Reference entry points: `HostTree`, `NodeId`, `nextNodeId`, `Props`, `Segment`,
`Op`, `prepareOp`, `wellFormed`, `checkTree`, `applyOp`, `applyBatch`.
`prepareOp` is the inspectable raw operation semantics; `checkedOp` gates both
input and output. Each failure of `applyOp`/`applyBatch` returns the exact old
host tree. A failed batch discards all its modeled intermediate trees.
No domain state or external host effect is involved in this rollback claim.

The model is a finite ordered forest. Create appends a fresh root; place detaches
an existing subtree and inserts it at the stated post-detachment index. Remove
removes the complete reachable subtree. Typed containers, buttons, SVG and native
fallbacks can own children; inputs, images and text content are leaves. General
place supports reparenting; the first renderer contract treats cross-parent app
moves as removal and creation, with no focus promise. `NodeId` is a nominal
handle with a private constructor and public serial inspection. There is no
untrusted byte decoder here. The exclusive natural allocation capacity is
explicit; it does not claim the later wire bound. Operation semantics preserve
epoch and never reduce the allocation frontier, including removal. A supervisor
must not reset a frontier in the same epoch or reintroduce old remount IDs.

`wellFormed` checks IDs and all incoming references for uniqueness, exact live
references, group-only edges, the allocation frontier, and root reachability.
Reachability uses node-count-plus-one fuel: a simple path in an n-node forest
has at most n nodes. Success requires every live node reached; exhausted fuel
returns false, never speculative success. With one incoming reference per node,
root reachability rules out a disconnected cycle. `graphError` distinguishes
key malformed graph classes. It is diagnostic priority, not an iff theorem for
each error. The mathematical completeness/equivalence theorem for this finite
validator remains unproved. Tests cover actual forests and malformed cases.

Checked operation/batch theorems preserve the actual Boolean predicate and exact
old state on rejection. The production Renderer modules additionally prove
checked preparation success/exhaustion, full committed candidate equality and
whole-batch execution from the actual old committed host. `Props` and `TargetNode`
are anonymous text or complete typed element properties. Physical input values
are modeled separately: composition can preserve physical text while advancing
committed application props. Exact write footprints and composing preservation
are checked independently. Native/DOM conformance requires executable evidence.

Protocol includes outcomes, flight phases, canonical-domain/protocol separation,
command identities, event envelopes, text observations, and three small helper
contracts (capacity rejection, composition suppression, monotone watermark).
`Renderer.Machine` implements admission, commit, correction, ack, recovery and
retirement. Session2 supplies checked Ready states and application integration.
Raw state constructors alone do not establish the machine invariants.

`tests/` contains operation, renderer, physical-policy and machine regressions.
Historical `evidence/checks.json` retains the original foundation checker subject
and its negative controls. Current reports bind source, compiler, test and exact
axiom inventories separately. Stock Lean/Std, compiler, runtime and platform glue
remain trusted; proof/model checks do not establish host runtime conformance.
See docs/implementation/19-host-contracts.md for the protocol handoff and gaps.
