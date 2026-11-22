# Checked renderer and web integration

Storage cleanup disposition: all renderer builds/checks remain stopped. Eleven
owned shared artifact roots were hash-verified and migrated to
`/home/ubuntu/.cache/lakeport/shared/<old-basename>`; old `/dev/shm` names are
temporary compatibility symlinks only. New private attempts belong under
`/home/ubuntu/.cache/lakeport/tasks/renderer/<attempt>`. No new build/check/evidence
writes may use `/dev/shm`. Accepted script predecessors and receipts remain
preserved; active path-only successors and the owned disk-only `tooling/env.sh`
do not inherit a new test result. The shared toolchain and all VM resources were
untouched. Cleanup records live under
`packages/lakeport-web/evidence/historical/shm-cleanup-20261110/`.

2026-11-10. Bounded renderer/browser slice ready for parent integration. The
broader framework and explicitly listed compatibility/platform gates remain open.
Scope: reusable Lean reconciler/protocol and browser integration of the existing
`AppSlice` and `AuthoringCandidate` shared-core consumers. Full signals, HMR,
hydration, styling, services and native ports remain later framework work.

Current checkpoint: the pure identity/mount, recursive validity, typed routing,
text-consistency, protocol-machine and raw/typed codec components have owner
receipts. Raw wire also has independent acceptance in report 41. General T1 now
compiles as `compatible_emit_correct`: Compatible old new implies actual emit
success and `runBatch old ops = .ok new` for the full HState. Its fresh owner
receipt audits 42 theorem roots and rejects three source mutants at downstream
proof checks. Independent review 48 accepted the bounded T1/T2 snapshot. The
actual presenter lift has a separate owner receipt; Session composition and
runtime conformance remain separate. The nominal-epoch Session and unchanged
App/Candidate adapters have model and Entry receipts. Both actual Entry Wasm
artifacts pass bounded Node/V8 smoke checks. The source-bound Chrome receipt now
records both consumers' exact reply bytes and effective-forest DOM projections,
live input and async behavior, fault recovery, and operation after the server
stops. The six-class semantic mutant receipt is separate. Actual public Session
trace proof receipt now passes; independent glue review 57 is accepted
within its bounded scope. This completes the named bounded slice, not the full
framework or a universal runtime-conformance claim.
ABI3 fixture tests and actual Entry execution
are separately recorded.
Continued dependency edits require fresh downstream source/artifact bindings.
The dated/checkpoint sections below retain earlier gaps and their subsequent
dispositions; a passed component is not acceptance of the complete integration.

## Current bounded integration evidence

The current ordinary presenter projection is proved over the records and mounted
tree actually returned by `prepareViewChecked`. The eight audits in
`packages/lakeport-web/evidence/oracle.json` include
`prepareViewChecked_effective_candidate` and
`prepareViewChecked_exact_candidate_host`; their transitive closure contains
only `propext`, `Classical.choice`, and `Quot.sound`. The latter concludes exact
host equality (T1), not merely validity (T2). Initial/remount correspondence is
exercised by bounded traces; this receipt does not assert its universal lift.

The v2 producer runs stock Lean's compiled evaluator with
`LEAN_PATH=<fresh checked overlay> lean -j1 packages/lakeport-web/tests/OracleTraceV2.lean`.
It is not a generated-C native executable. Its frozen request/cap/reply/projection
traces cover 34 App steps and 11 Candidate steps. The actual unchanged Entry
C/Wasm replies match all 45 steps, 7,477 reply bytes and 129 operation records in
`runtime-oracle-v2.json`. Chrome separately applies those actual replies and
compares the native DOM projection at every step. The producer shares actual
Session/Entry domain logic with Wasm; its direct forest projection is independent
of operation replay, not an independent implementation of domain semantics.
Literal expected assertions and adversarial fixtures are recorded separately.
The v1 traces and receipts remain preserved, not regenerated from Wasm.

The frozen browser source `browser/host.mjs` has SHA-256
`d9f73c2991d83d3113a784ddff30b44673c67f0ffd83a5f606f518c3090db134`.
It retains allocated IDs for the instance lifetime and rejects obsolete DOM
anchors even when reattached. `browser-host-node.json` passes 14/14 checks,
SHA-256 `4fa461f5a9e7e4a2b1f5052f14837e151573a0061ae3a74eb36aae40941d4e15`.
The native Chrome receipt is `browser-host-chrome.json`, SHA-256
`56e65cdaa0946f9b1f936022fb801f03f6b6c4097ba1647f7bbfd97a158e1689`.
Its pre-fix source and Node receipt were reconstructed and matched to previously
recorded hashes; they are labeled reconstructions, not original captures. The
pre-fix Chrome receipt was copied before refresh.

Chrome 156 on Linux exercises both real consumers, including bounded counter,
form, keyed rows, and full-ticket asynchronous results. Three separate App
keystrokes preserve input identity and caret positions 1/2/3 with zero value
writes. Actual Wasm fault fixtures cover partial apply followed by remount and
single command release, second remount failure with undispatched summary and
sticky retirement, and initial failure with no in-instance second mount attempt.
The separate test-only Lean text-policy consumer exercises transform (one
write), denial correction, composition (no writes until end), dedup and recovery
barriers through the same Entry/Admission/Presenter/ABI. It is not a third real
consumer. Composition events are synthetic protocol tests, not OS IME evidence.

The CSP permits same-origin scripts and Wasm compilation without general
`unsafe-eval`. The measured baseline is eight same-origin resources and
1,789,229 decoded bytes per real consumer. Both loaded consumers complete their
async test-port operation after the owned server exits; the resource count stays
eight and the server port refuses connections. Test tabs and server are closed.
This is a resource observation, not a performance threshold or minimal-closure
claim. Linker GC is enabled, but recorded removed sections remain zero.

`semantic-mutants.json` records executable isolated JavaScript mutants for a
dropped place, reused ID, removed stale-text recovery, and echo value write.
An isolated C/real-Lean-fixture mutation commits on defensive ABI `-5` rejection
and is distinguished by subsequent state inspection. This is not an ordinary
Session-overflow mutant. Existing compiled Reply and JS typed-bridge mutants
cover premature command records. General Diff proof-stop mutants and review 48's
formal counterexamples remain separately classified; a proof stop is not an
executable semantic kill. The Chrome receipt's earlier outstanding mutant item
is addressed by this later, separately bound receipt.

The read-only `binding-audit.json` verifies 437 located source, receipt, toolchain,
archive, generated-C/object and artifact hashes with zero mismatches. It reruns
no compiler or semantic test. Unlocated olean digests and semantic outcomes are
not reverified by that audit; the raw wire receipt does not itself bind its
checker source. Historical snapshots remain provenance, not current-source
claims. The v2 traces deliberately exercise the unchanged accepted v1 Wasm;
there is no claim of a second production rebuild. That audit excludes
SessionProperties, which has its later dedicated bound receipt below.

Independent review 57 accepts the bounded new glue snapshot after 50/50 Node
checks, all 45 actual Wasm byte-comparison steps, and review-owned stale-anchor,
ID-lifetime and capture probes. These are owner-test reruns plus named additional
probes, not 50 independent new semantic witnesses. There was no independent
Chrome rerun. The parent verified all 645 review bindings and the report hash.
The accepted originals are preserved under
`packages/lakeport-host/evidence/historical/accepted-glue-review57/`; the final
archive contains 114 individually verified original files. Its preservation
receipt distinguishes an incomplete first copy attempt against path-adapted
review harness files from the successful archive of original bytes. No runtime
source or artifact changed during preservation.

The named bounded module work is complete. Broader open gates remain
flat-reference C1/C2/C3 compatibility, OS IME
and mobile keyboard behavior, transformed selection restoration, Firefox/Safari,
generated-C native differential and broad W2 growth/OOM coverage. HMR, hydration,
full signals, styling, services, coordinator command enrollment and other native
ports remain separate framework work. No browser physical atomicity, DOM
rollback, external exactly-once delivery, or lossless event capture is claimed.
The later App/coordinator integration disposition in report 58 requires a new
Session2/schema2 contract. A same-positive-call held-command snapshot needs an
explicit two-buffer C/copy contract; it cannot inherit ABI3 by inference. No
Session2 runtime implementation is part of this checkpoint.

### Actual Session T7 proof lift

`LakeportWeb/SessionProperties.lean` is additive and imports the unchanged public
Entry/Session implementation. Its first successful check audits all 66 public
theorems; the 12 private helpers are covered by those transitive closures. Only
`propext`, `Classical.choice` and `Quot.sound` occur. Two altered false theorem
claims fail their proofs; they are proof-policy negatives, not executable
semantic mutant kills. Final `evidence/session-properties.json` SHA-256 is
`18fff5cfd97497df1fdec3055ee060a34f8c88e69a5db308edcd1529012d1ae2`.
The proof source SHA-256 is
`0b612cfbaa6e37cf2f86cec7d04686709497469f643119ce91403b0ba85fd11c`.
The lead independently matched 116 source/artifact/receipt bindings and all 66
public audit names without rerunning the compiler. Nine named modules were
rebuilt from source; their oleans and the audit log are retained under
`/home/ubuntu/.cache/lakeport-renderer-web/session-properties-bound-v2/`.
The receipt also binds its helper checker, 37 resolved direct import edges and
50 available inherited oleans. That inventory is explicitly reused/available,
not a claim that every artifact was loaded or that the entire stock/inherited
closure was rebuilt. The first passing receipt remains preserved in
`evidence/historical/session-properties-first/`.

Parent acceptance is recorded in report 61. It independently checks all 116
bindings, recompiles SessionProperties against the verified named dependencies,
and matches every one of the 66 exact builtin axiom sets. Its proof olean is
byte-identical (`50f70bc43cb7a1a09c9e193a4a04ef3fb7ee04c8beec2fee4e1892d309809b9e`).
Five available visibility/IR sidecars are additionally bound by the parent;
neither that inventory nor this acceptance claims a complete dependency-closure
rebuild. The parent's namespace-lookup and missing `.olean.server` setup failures
are preserved separately and receive no proof or mutant credit.
The accepted sources, receipts, retained proof artifacts, sidecars and parent
verification are archived under
`packages/lakeport-web/evidence/historical/accepted-session-t7-report61/`.
This accepts the actual pure Session trace and the stated decoded Entry rejection
lift, not an unstated raw-byte Entry trace theorem or C copy proof. Production
and runtime artifacts are unchanged; no runtime checks were rerun. Neutral
producer work proceeds separately under report 59; Session2 remains a future
contract.

| Actual definition covered | Proven property |
| --- | --- |
| `Session.step` | Every rejected copied reply preserves the entire prior aggregate and issues zero operations/commands; preflight/internal fault retain prior. |
| `Session.step` | NoCommit preserves domain and host delivery commit ID; retired states are absorbing. |
| Installed Session deliveries | Release watermark is nondecreasing, including PendingMount boot. |
| Nonempty issued command list | Requires current held batch and matching ACK generation/commit, admitted host epoch/transport sequence, and an awaiting phase; next state is Idle with held cleared. |
| `SessionProperties.runTrace` | Command IDs are duplicate-free across arbitrary traces of actual installed `Session.step` deliveries, including rejection and preflight attempts. |
| Decoded rejected `Entry.step` proposal | Its installation preserves the exact prior state. |

The trace theorem does not take a separately supplied Machine input trace or a
handler/fits/success oracle premise. It relies on the invariants already carried
by the public Session state. Installation of pure copied proposals is distinct
from the C ownership/copy and browser acknowledgment conformance tests. No
universal C heap, DOM or queue theorem is asserted by this proof module.

The source-root rebuild procedure is
`packages/lakeport-web/evidence/runtime-rebuild.md`. From the repository root,
`node packages/lakeport-web/tests/host-check.mjs` reruns the bounded Node host
checks and writes a new owner receipt. Serve existing verified artifacts with
`bash packages/lakeport-web/tests/host-serve.sh 8767`, then open
`http://127.0.0.1:8767/examples/web-host/index.html` (App), append
`?variant=candidate` for Candidate or `?variant=textpolicy` for the isolated
fixture. A fresh rebuild requires its own receipts before replacing these
accepted artifact bytes.

## Architecture decision and compatibility

Astra adopts Fable's recursive-forest recommendation after review of the actual
foundation. New modules use a first-child/next-sibling inductive forest as the
actual reference semantics. This avoids reconstructing trees from the historical
flat validator before proving reconciliation. It does not substitute runtime
validation for the general diff theorem.

`LakeportHost/Reference.lean`, `Protocol.lean`, and their foundation contracts
remain historical, unchanged interfaces. The first receipt is preserved at
`packages/lakeport-host/evidence/foundation/checks.json`. New receipts must name
their own sources and claims. The recursive interpreter reuses nominal NodeId,
Segment, Props, Op and HostErr, but uses a new replica state. Flat node storage
order and diagnostic equality are not promised by the new representation.

Compatibility gates are separate: C1 recursive validity implies validity of the
flat projection; C2 recursive op interpretation simulates historical checkedOp;
C3 every Boolean-valid arbitrary flat graph has a recursive representation.
All are currently unproved. C3 is not required to admit state because the new
renderer does not accept untrusted flat forests. C2 must remain explicitly
incomplete if not proved; finite differential cases cannot establish it.

## Frozen first implementation boundary

Namespace `Lakeport.Host.Renderer`, new modules inside lakeport-host.

* `Forest α`: nil or node(label, children, siblings), with structural map,
  preorder labels and sibling lookup. No nested List recursion in this type.
* `TargetNode E F`: text, button(host props, E), input(host metadata, value, F),
  group. Its props projection erases typed routing. Generic E/F need no equality.
* `Target E F = Forest (Segment × TargetNode E F)`.
* `Mounted E F = Forest (NodeId × Segment × TargetNode E F)`.
* `HostForest = Forest (NodeId × Props)`.
* `Allocation`: epoch, next frontier, exclusive capacity; allocation uses the
  existing nextNodeId API and never resets the frontier within an epoch.
* `lower`: checked core view to target, root position 0, group children position
  indices, keyed children full owner/lifetime/key identities. Both group forms
  project to a group container; switching forms may retain the container, while
  changed child segment constructors cannot match. Input enabled is true because
  the current core InputProps has no enabled field. Core remains unchanged.
* `reconcile alloc old target`: Except allocation error (mounted, allocation).
  Recurses on target; sibling match uses segment and constructor kind; matching
  carries only the old id and old children, while routes/props come from target.
  A missing/kind-changed parent gives children an empty old forest. Cross-parent
  moves therefore remove/create. Fresh ids ascend in target preorder.
* Host/target projections erase routes or IDs. Validity expresses globally
  distinct ids below frontier, legal leaf children and recursively distinct
  sibling segments. Exported checked state carries proofs; raw definitions remain
  inspectable for theorem statements and productive/error witnesses.

Layer A obligations: exact target erasure (T4), validity/allocation preservation
(T2a), same-address kind-path identity preservation and fresh allocation (T3),
lowering preserves valid sibling addresses and typed route mapping (T5 support).
These are universal statements about actual executable definitions.

Layer B will interpret semantic Op structurally and generate remove/create/
setters/place-final-order batches. Its separate T1 is successful application to
the effective target, under compatibility discharged by Layer A. It requires
per-op effect/frame lemmas, list ordering, forest observational extensionality,
and successful intermediate operations. No conditional "if validation accepts"
theorem closes T1. Do not implement Layer B against unstable Layer A signatures.

## Text and protocol constraints

All decisions in report 19 remain binding. Compare observed OLD text against
effective NEW text: the historical one-committed-value needsValueWrite helper
cannot detect programmatic value changes by itself. Composing observations must
satisfy observed old text = last reported text; commit rebases divergence.
Text writes are suppressed during composition, accepted echoes write zero times,
and denied/transformed edits each correct once. Stable input ids preserve DOM
objects; reorder focus and transformed selection restoration remain gaps.

Allocation exhaustion is staged with exact old state and no issued commands.
Its wire Outcome is the parent-approved rendererResourceRejected described
below; it must not be mislabeled ReplyTooLarge. Domain commits only on fully
copied positive ABI replies; matching presentation ack releases held commands
once. Remount keeps domain/held, allocates fresh ids; second recovery failure
retires. Transport and capacity rejection preserve the entire old Lean state.

## Runtime and verification ledger

The parent confirmed final defensive-5 baseline in experiments/web-runtime,
read-only. Current step1 Wasm SHA-256:
`15a5267d5b56a3643d8270e86e9f302315da3934be9441f15f28a2b8efde7a1b`.
Report 14 records current v4 Chrome 156 online evidence, Node capviolation
137/137, old-order control 16 failures, reentry 208/208 and other bounded tests.
No current offline, initializer-failure or new-renderer evidence transfers.
Copied/adapted glue needs new initialization/import closure, source/C/object
manifests, reentry/capacity and native/Wasm semantic tests. Init-only archives
must not silently substitute for required Std modules or initializer exports.

T1–T7, C1–C3, real DOM conformance, current offline behavior, queue/resync/fault
recovery, command release, text/caret/composition/a11y, wire mismatch/capacity,
Unicode/NUL, independent glue inventory, CSP and resource baseline remain pending.
OS IME/mobile keyboards, Firefox/Safari/mobile support and full HMR remain future
gates. No numerical performance threshold has been approved.

Initial resources observed: root 85 GiB free, /dev/shm 9 GiB free, available RAM
2.9 GiB. Builds are serial initially, never above the requested two-job cap.
No downloads, bare-metal access, devices, commits, PRs or outside-owned-path
changes are authorized for this module.

### Parent-authorized import investigation

The parent subsequently authorized **imports only** in lakeport-core and the
core-v0 authoring import wrappers, if needed to avoid incidental compiler or
elaborator runtime inclusion. Public definitions, proofs and trace oracles must
remain unchanged. One worker owns this investigation. Before changes, 38 files
were copied and hash-verified under
`packages/lakeport-host/evidence/historical/pre-runtime-imports/`, including the
existing source and receipts. The core checker and source bindings must be
regenerated after any import change.

The initial source closure includes 494 Std modules. After correcting handling
of `public meta import`, source edges agreed with Lean's dependency output for
1,012 reachable stock modules. A further correction explicitly includes implicit
Init imports: the current pre-minimization inventory has 1,154 modules (653 Init,
494 Std, seven local) with 1,147 matched stock dependency checks. The earlier
count omitted implicit Init edges. This is source-parser evidence, not the runtime
initializer closure. Generated C and initializer references are the next check;
no broad Std compilation is authorized merely because it appears in the source
graph. Final import counts and bundle impact remain pending.

### Intermediate implementation status

Layer A now checks exact typed-target erasure, monotone/bounded frontier,
unchanged epoch/capacity, exact fresh-preorder allocation range, full-address
provenance and address uniqueness, global ID distinctness, and complete
ValidMounted preservation. CheckedMounted/reconcileChecked construct their
proofs from these theorems, without an added validation branch. Universal
lower_valid/lowerChecked_valid transfer recursive core View.valid evidence,
including nested positional and full-identity keyed children. Complete
kind-path identity matching remains unfinished. These are source/model proofs,
not browser correspondence.

Layer B's recursive operation interpreter and structural diff implementation
compile. The emitter returns Except; it must never silently replace an error
with an empty successful batch. Its required T1 statement includes existence of
a successfully emitted batch AND successful execution to the target under the
structural Compatible predicate. General runOp_valid now covers all seven
semantic operation constructors, and runBatch_valid follows by induction. Place
preservation uses structural detach/insert legality, ID permutations and
uniqueness, not a Boolean output validation gate. The integration hostState_valid
theorem projects ValidMounted to the recursive interpreter's invariant. General
T1 and its remaining phase/frame/list-order lemmas remain unfinished. No runtime
validation test can close these proof obligations.

Allocation outcome classification, send-sequence handling after exact-old-state
rejection, and composition-update dispatch were resolved directly with the
parent; the resulting rules are recorded below.

## Parent protocol disposition

The parent approved the following concrete rules after direct discussion.

* Add `rendererResourceRejected (.allocationExhausted)` with an explicit resource
  enum. This returns a fixed bounded failure frame, zero operations/commands and
  the **entire old Lean state**, including sequence, frontier, domain and held
  commands. Initial browser policy is retirement with an inert diagnostic and
  held-undispatched summary, not automatic remount/resync requiring further IDs.
  Counter wrap or frontier reset within an epoch is prohibited. Fresh-instance/
  epoch recovery with validated restore is a separate future gate.
* Assign sequence at send. Advance the browser counter only after successfully
  decoding a protocol-accepted reply: NoCommit, Committed, Presented, Remounting,
  or a valid terminal transition. TransportRejected, resource rejection and
  ReplyTooLarge preserve both counters. A **fresh** next message reuses that
  expected sequence; do not automatically resend a domain action. Apply this
  uniformly to events, acknowledgments and desync messages if all are sequenced.
  Local instance disposal is an explicitly unsequenced host retirement.
* After an accepted reply, advance sequence before DOM application, so an apply
  failure's desync message uses the next sequence. A positive ABI result with
  an unparseable/mismatched reply, or a trapped export, retires the instance:
  commit status is unknown, so no sequence guessing or retry. Generation still
  binds acknowledgments; reused sequence does not admit an old ack. App async
  results still require complete current-ticket admission.
* During composition, changed full captured control values dispatch typed field
  updates. Deduplicate equal values within the current live incarnation and
  composition context. `lastReported` means last **protocol-accepted** captured
  value, including DomainDenied→NoCommit, not last domain-accepted value. Record
  divergence on NoCommit; change no observation on transport/resource/capacity
  rejection.
* CompositionEnd captures the full control value (never the event's substring
  data), clears composition and reconciles even when no dispatch is needed.
  Dispatch only when the captured value differs from lastReported. An earlier
  denial followed by an equal end restores authoritative text through the
  effective-target diff without redispatch. Update+input with equal payload
  dispatch once; an unseen final payload dispatches at end once, with its later
  duplicate input suppressed. Stage observations and protocol changes before
  the capacity gate; no early mutation.

Required discriminators include rejected-attempt→fresh-valid-message success,
duplicate ack not reissuing commands, and capacity-rejected ack retaining held
commands until a fresh valid ack. These rules carry no transport-delivery or
external exactly-once claim beyond the synchronous local ABI, nor an OS IME
claim from synthetic tests.

### Per-node duplicate suppression refinement

The parent confirmed that duplicate context includes a per-node programmatic
value-write marker. `lastReported` stays the last protocol-accepted **captured**
full value, including NoCommit, and is never replaced by corrected/transformed
presentation text. Store its stamp as live incarnation/epoch, composition
sequence, and this node's write marker at the last report. Suppress equal text
only if that stamp still matches. A setValue to this node invalidates the
stamp; unrelated generations or writes to other nodes do not. The coarse
generation guard for stale queued values has a separate purpose.

The marker reflects an emitted/applicable write under the acknowledgment
protocol. Awaiting-ack admission is blocked, and failed application remounts
with fresh IDs. Rejected staged candidates cannot alter the marker. Composition
suppresses value writes, preserving update/input duplicate suppression;
composition end still clears/reconciles even if dispatch is suppressed.

Additional required discriminators: raw capture → transformed presentation →
fresh raw capture dispatches again; unrelated generation/other-node writes do
not turn an equal report into a second dispatch; a rejected candidate value
write preserves the prior duplicate context.

### Composition start and physical-text rebasing

Parent clarification: rebase computes physical text as
`diverge.getD oldCommitted`, then normalizes it against newCommitted. It never
reconstructs physical text from lastReported. The latter can intentionally differ
after a correction or transformation.

CompositionStart captures the full live control value and passes ordinary
incarnation, epoch, value freshness and composition-sequence admission. Make the
field-dispatch decision against the **old** duplicate context before advancing
compSeq: dispatch if the payload differs or the old stamp is invalid; suppress
only an equal payload with a valid stamp. Then stage the new compSeq, composing
flag, accepted captured value/divergence and stamp under the new compSeq. A
valid duplicate start is observation-only but still establishes the new context.
Domain denial yields NoCommit with old domain and accepted composition
observation. Admission/capacity/resource rejection preserves the entire old
state. Duplicate/out-of-order starts must fail explicit composition-sequence
admission, never silently reset the context. End behavior is unchanged.

Start discriminators: programmatic correction then a start carrying the physical
new value; an unreported edit at start followed by equal update/end dispatches
once; same-valid start suppresses dispatch; invalidated-same-raw start dispatches;
denied and oversized starts retain their distinct domain/protocol rollback
semantics without leaking a rejected observation.

### Narrowed core import result

The sole source edit in the core/example closure is
`Lakeport/Core/View.lean`: `import Std` → `import Init`. Astra compared all Lean
sources with the preserved snapshot and confirmed no definition/theorem/oracle
changes. The full core checker passed again (four modules, two traces, two
audits, four negatives, seven mutants). New source bindings are in the core
receipt and `packages/lakeport-web/evidence/closure/import-audit.json`.

The new source inventory has 653 Init modules, zero Std modules, seven local
modules. Generated View C no longer calls initialize_Std. Syntax C still has
ten Lean-namespaced helper references, all present in the hash-matched baseline
Init archive; its initializer calls only runtime initialization, Init and View.
Static external declarations have been classified, but this is not object-link
or execution evidence. Package-name mangling explains differing before/after
Syntax C hashes despite unchanged Syntax source. Final compilation must preserve
coherent local olean/C package identity and verify actual initializer symbols,
linker retention and runtime execution. No authoring wrapper was changed and no
broad Std/compiler build was performed.

### Adopted T6 frame contract (parent and Fable counsel)

The raw record is `{ tag : UInt32, numbers : List UInt32, texts : List String }`.
The frame starts with four u32 little-endian words: magic, frameVersion,
schemaVersion, recordCount (16 bytes). Each record contains tag, nNum, numbers,
nText, then each text's byteLen and UTF-8 bytes (minimum 12 bytes per record).
There are no redundant total lengths, record body lengths or operation counts.
Raw decoding treats schemaVersion as opaque. The separate typed bridge requires
the exact schema version, known disjoint tags, exact arities, reserved zeros and
the grammar header · op* · cmd*. A fixed header with H numeric fields makes the
smallest failure frame `16 + 12 + 4*H` bytes. H and the typed tag vocabulary still
require concrete integration definitions; raw validity is not protocol admission.

The proof gate requires both inverses (decode after encode and byte-exact
re-encoding after successful decode), exact encoded size, and component
prefix/suffix laws. Counts must pass Nat arithmetic bounds against remaining
bytes before allocating or traversing claimed elements. Cumulative byte and
node limits apply. A structurally recursive specification and efficient
executable parser require a proved equivalence. The ABI byte cap is at most
`2^31 - 1`. Unbounded Lean Nat values must pass checked range conversion or an
explicit bounded two-limb first-port encoding; silently truncating them is forbidden.

UTF-8 preserves every Unicode scalar, including U+0000, U+FEFF and U+10FFFF.
Pinned Lean UTF-8 theorem availability must be inspected and the actual inverse
laws proved; parameterizing unproved UTF-8 laws does not close T6. Existing codec
sources remain read-only. This contract does not claim other backend ports exist.

Overflow discards only the staged candidate: the entire old aggregate,
**including already-held commands**, remains unchanged and no new command is
released. A fixed failure frame must fit every admitted capacity; otherwise ABI
preflight returns negatively without writing output or changing state. The host
validates the entire reply before any DOM application; malformed replies retire.

Browser decoding uses `TextDecoder` with `fatal: true, ignoreBOM: true`.
Encoding first checks UTF-16 well-formedness; lone-surrogate replacement is not
permitted. Length arithmetic avoids signed bitwise coercion, DataView uses
little endian, memory views are reacquired after calls/growth, output is copied
before another call, and partial `encodeInto` results are checked. Synchronous
DOM events during application join the queue.

Invalid UTF-16 increments/surfaces an invalidUnicode diagnostic and requests
Desync(HostInvariant) using a numeric control frame. Recovery remounts the
committed view without admitting fabricated domain text or releasing commands;
it may discard invalid, uncommitted host text and end composition. Recovery
failure follows the existing retirement rules. Any required new protocol enum
must be settled with the parent before freezing the typed bridge. This is a
fixed host mechanism, not an OS IME guarantee.

Required fixtures include shared hand-written hex, every truncated prefix,
trailing bytes, count ±1/FFFFFFFF, magic/version errors, overlong/surrogate/
out-of-range/truncated UTF-8, valid NUL/FEFF/max scalar, and bit flips that either
reject or re-encode identically. Typed cases include two headers, command before
operation, nonzero reserved fields, unknown tags and out-of-range values. EOF,
count-precheck, endianness, nonfatal-decoder and signed-length mutants must fail.
Command tags cover only the explicitly versioned first test effect port.

### Pure protocol machine receipt

`Renderer/Machine.lean` now has checked proofs over its actual exported `step`
for invariant preservation, nondecreasing release watermark, exact aggregate
rollback on rejected outcomes, NoCommit domain/commit preservation, matching
held acknowledgment release, and unique command IDs across arbitrary traces.
`tests/check-machine.py` passes 17 theorem axiom audits and two rejected false
claims; `evidence/machine.json` records the source bindings and axiom closures.
Productive fixtures include equal-domain commits, rejected sequence reuse,
oversized acknowledgments retaining held commands, remount acknowledgment and
sticky retirement. Prepared inputs are internal Lean data, not wire authority.
Admission, renderer preparation, frame capacity, C reply delivery and browser
correspondence remain integration obligations, not consequences of this receipt.

### Idle HostInvariant recovery refinement

Parent review requires presentation-only recovery from Idle without fabricating
an empty held batch. AwaitRemountAck may have `held = none`; a matching ack then
returns Idle, releases zero commands and leaves releasedThrough unchanged.
Actual held batches from failed accepted presentations survive remount and are
released once by a matching ack. The invariant is held-present implies awaiting;
the converse is not valid for presentation-only remounts. The earlier pure
machine receipt above predates this refinement and must be regenerated.

A typed HostInvariant recovery request checks epoch, generation and sequence.
Lean computes the remount from the committed view internally; the host supplies
neither replica nor remount operations. Successful idle recovery preserves domain
and commitId, allocates fresh IDs, advances generation and accepted sequence.
All admission, resource and capacity rejections preserve exact old state. A
second application failure in AwaitRemountAck retires, and stale recovery
requests reject. Matching-ack and arbitrary-trace command uniqueness proofs and
productive presentation-only recovery fixtures must be rerun for this change.
The provisional raw magic is `0x5452504C` (little-endian `LPRT`), frameVersion 1.

The revised machine checker now passes 23 theorem audits and two false-claim
negatives. Presentation-only remount acknowledgment, stale and rejected recovery,
and second-failure retirement are included. This supersedes the earlier 17-audit
receipt. The internal prepared-recovery payload is not a wire API; its adapter
must still prove it computes fresh remounts from the committed view.

### Composition capture sequence convention

The parent approved per-live-node host capture counters: physical
compositionStart advances that node's counter and captures old+1. Lean admits
start only while not composing and when incoming equals its old compSeq+1;
dispatch uses the old duplicate stamp before the accepted new context is stored.
Update/end require composing and the same sequence. Ordinary input requires the
same sequence in either phase, allowing post-end duplicate suppression. Clicks
do not inherit composition or value-generation freshness guards.

The host counter is observation bookkeeping, separate from the protocol-accepted
transport sequence. Check its u32 range before incrementing; never wrap. A stale
or dropped start requires explicit recovery, not guessed context, blind counter
rollback or replay. Fresh remount IDs reset local capture state. Required traces
include queued start/update/end, dropped and duplicate start, input before start,
end followed by duplicate input, and independent node counters. Invalid Unicode
still follows HostInvariant recovery. These traces claim neither lossless
synthetic events nor OS IME support.

### Reconciler-to-diff compatibility bridge

`Renderer/Compatibility.lean` proves `reconcile_compatible` from ValidMounted,
ValidTarget and the actual successful reconciliation result. Kept IDs retain
parent and constructor kind; fresh IDs occupy exactly the ascending allocation
range required by the diff. `reconcile_text_compatible` lifts the result to
observed-old and effective-new text projections, which preserve tree shape and
identity. This removes an assumed compatibility premise from eventual renderer
integration; it does not prove the diff itself succeeds or equals the target.

`tests/check-compatibility.py` passes nine exact theorem axiom audits, productive
shared-core reconciliation/text witnesses and two rejected false propositions.
These negatives are not source mutation tests. `evidence/compatibility.json`
records source and object hashes. All evolving modules still require a final
coherent source rebuild before the combined renderer/runtime receipt.

### Provisional typed reply schema

The parent accepted H=16 numeric header fields: outcome, reason, epoch owner,
lifetime, reload, generation, host delivery commitId, nextTransportSeq, phase,
releasedThrough, heldPresent/heldCommit/heldCount, and
undispatchedPresent/undispatchedCommit/undispatchedCount. The minimum reply
capacity is therefore 92 bytes. These commit IDs belong to host delivery, not
the future application transaction CommitId namespace.

Rejected headers carry only outcome/reason; every other word is zero. The host
preserves its last-known state and sequence rather than interpreting those zeros
as updates. Typed validation checks header kind/outcome/reason combinations,
presence bits exactly 0 or 1, absent payloads zero, valid phase tags and
outcome-specific canonicality. Held and undispatched counts are diagnostics,
never command-release authority. Full raw and typed reply validation precedes
any DOM write.

Every numeric field in headers, operations and commands requires a checked
range. Failure produces explicit rendererResourceRejected(wireValueOutOfRange
or identifierExhausted), preserving the whole old state and emitting the fixed
92-byte failure frame with no partial operations or commands. Exhausted epoch,
lifetime, generation, commit or transport IDs make the host inert/retired rather
than automatically retrying the same input. Explicit retirement or a validated
new instance is separate from candidate rejection; IDs never silently wrap or
reset. Non-ID data outside the schema range gets a named error, not a default.
Raw UInt32 inverse proofs and typed image canonicality are separate gates.
Future application readiness requires a deliberate schema extension and app-lead
coordination, not overloading phase or held fields.

### Composition recovery barrier and stale capture review

Fable and the parent require an actual host recovery barrier after any
nonaccepted text/composition message or dropped composition start **or end**.
Establish it before later same-epoch semantic captures, including Submit clicks,
drain. Hold bounded immutable captures or explicitly discard them during recovery;
release the barrier only after accepted resync/remount and revalidation, never
blind replay. Pure Admission does not implement or prove this host barrier; it
remains open until browser wiring and adversarial traces pass.

Captures made before a programmatic write must fail the captured-generation
guard before duplicate-stamp logic can redispatch them. A stale capture changes
neither lastReported nor observations. Impossible future capture context triggers
HostInvariant recovery. Per-node stamp invalidation handles a **fresh** capture
after a write, not resurrection of an old queued value. The epoch stamp denotes
mount/incarnation, not a commit.

Old-generation invalid-Unicode reports or recovery requests during remount are
stale; only a matching current-generation remount application failure causes
second-failure retirement. Sequence reuse assumes the synchronous single-flight
ABI; asynchronous replies would require a separate nonce design. Required host
adversaries are rejected start/update followed by Submit, dropped end,
pre-write capture delivered after clear, and stale Unicode recovery during remount.

The parent approved separate host capture-generation bookkeeping. Transport
sequence advances on validated protocol acceptance, while captureGen stays at
the last fully applied generation throughout the synchronous batch. Publish the
new captureGen only after complete successful application, including completion
of an empty operation batch that still requires acknowledgment. Captures during
the batch retain their immutable old generation and dequeue only after ack and
readiness checks. Partial application keeps the recovery barrier closed.
First mount has no applied capture generation: queue or refuse events until
initial apply/ack explicitly completes. No asynchronous deferred-rendering
assumption is made, and this is not domain or physical DOM atomicity.

Required discriminators inject synchronous input both before and after the
target setValue within a multi-operation batch. Both are conservatively stale
when the batch writes values; recovery/resync captures the final live DOM value,
never the cached rejected payload. The per-node duplicate write marker remains
separate from this coarse capture-generation guard.

### Codec import closure refinement

Generated baseline `LakeportCodec.Basic` C directly called
`initialize_Std_Tactic`, so the core's earlier import narrowing alone did not
establish the final runtime closure. Under the parent's narrow import-only
authority, the sole codec editor preserved all 15 codec files and receipts in
`evidence/historical/pre-codec-runtime-imports`, tested the change in scratch,
then replaced only `import Std.Tactic` with `import Init.Omega`. Astra independently
compared the preserved Lean/Python sources: no declarations, proof bodies or
checker scripts changed.

The official codec checker passes all 26 audits, original-source correspondence,
four false-claim negatives and five semantic source mutants. Regenerated Basic
C calls `initialize_Init_Omega` and no Std initializer; the source inventory is
653 Init, zero Std and three local modules. The automatic compiler-dependency
path comparison encountered the relocated toolchain's `/dev/shm` versus
`shm-offload` alias and is recorded as unpassed, rather than inferred from source
headers. Direct Basic dependency output and actual C initializer evidence are
recorded in `packages/lakeport-web/evidence/closure/codec-import-audit.json`.
Object/link/GC/Wasm execution still require the coherent final build. Raw codec
work resumed only after codec oleans were rebuilt from the new source binding.

A follow-up tooling fix compares resolved filesystem paths when checking
compiler dependencies, preserving the historical failed comparison receipt.
`codec-import-inventory-resolved.json` now records successful independent
`lean --deps` comparisons for Init, Init.Omega, Init.Data.ByteArray.Lemmas and
Init.Data.UInt.Bitwise; parser regression checks also pass. These four checks
are not an all-module compiler-dependency audit or runtime closure proof.

### Pure capture admission receipt

`Renderer/Admission.lean` now stages routes and text records from the committed
mounted tree, with Idle/epoch, stale/future generation and per-node composition
guards. Twelve exact theorem audits and productive sequence/text witnesses pass;
three negative checks reject false propositions. This receipt proves neither
the browser recovery barrier nor Machine installation, u32 preflight or OS IME.
Those remain explicit integration gates.

### Final placement proof decomposition

Parent-endorsed Fable counsel (uncompiled advice) uses an intermediate invariant
of host validity, target-equal allocation scalars/live IDs/properties, and every
current child edge belonging to the target. No intermediate root constraint is
assumed. Prove detach/insert/place observations first, then use target preorder
rank to exclude cycles and prefix/filter lemmas to establish placement bounds.
Track preservation of already-exact child lists separately. Structural
fixChildren induction establishes all child lists; the final root phase preserves
them, and uniqueness excludes a root that is also a target child. Structural
observation extensionality then yields the complete forest equality.

The actual remove/create/setter base now compiles with target properties and
allocation scalars plus preserved root/child observations of the trimmed forest
with fresh roots appended. Placement observations, constructive ordering and
extensionality remain the full T1 proof work. Conditional `emit_trace` is still
not claimed as T1.

### Raw codec proof-policy rejection

The first compiled raw inverse proofs were rejected by the exact axiom audit:
byte-packing `bv_decide` proofs introduced native non-core axioms that propagated
to the frame inverses. The failed audit is preserved as the negative policy
fixture `packages/lakeport-web/evidence/wire-native-axiom-rejected.json`.
Kernel arithmetic replacements are in progress; no valid final T6 receipt is
claimed from the rejected proofs. Both final frame inverses and executable
equivalence require permitted transitive axiom closures.

Logical parser correctness is separate from tail-recursion and linear-work
claims. The executable remaining-byte count must be proved equal to the actual
unread bytes, preserving every malformed count/length precheck. No numeric
performance threshold is imposed. Independently matching Lean/JS Unicode bytes
and JS mutation tests remain conformance evidence, not proofs of these laws.

The arithmetic replacement subsequently compiled: `read32_put32` and
`put32_read32` audit to propext/Quot.sound, and both frame inverses plus
`decodeTail_eq` audit to propext/Classical.choice/Quot.sound. The rejected
native-axiom audit remains historical. Remaining-count executable refinement
and its final receipt are still pending; this correction alone is not full T6.

### Invariant-bearing presenter port (initial proof checkpoint)

The staged presentation pipeline joins checked-view reconciliation, observed-old
and effective-new diffing, physical-text rebasing, live record reconstruction and
markers derived only from actual emitted setValue operations. Remount retains
the allocation frontier, reconciles from an empty tree and creates fresh text
contexts. Its structural Replica carries a valid mounted tree, exact checked-view
projection and exact live input-record inventory.

That inventory does not establish text consistency. `TextConsistent` separately
requires each composing input's physical observation against its committed
baseline to equal lastReported. `ConsistentReplica` carries this additional
installation invariant. prepareView requires staged inventory and consistency
evidence, but certifying its proposed output remains open until actual
admission/start/end/rebase/write/presentation preservation and the general
no-composing-setValue corollary are proved. No emitted-op filtering or Boolean
validation fallback replaces that obligation. Arbitrary malformed records are
outside the admitted Session constructor, with runtime decoding a separate gate.
The parent/session lead must not assume the invariant-bearing presenter port is
ready until these proofs and its integration receipt are complete.

Subsequent owner checkpoint: `evidence/text-invariant.json` records 35 exact
theorem audits and two rejected false claims for actual admission and presenter
preservation. `prepareViewChecked` now accepts staged inventory and
TextConsistent proofs and returns a ConsistentReplica; `prepareRemountChecked`
also returns that invariant-bearing type. Actual start/update/end admission,
physical rebasing, record reconstruction and emitted-write marking preserve
consistency. The no-composing-setValue result uses the actual emitter's setter
provenance theorem, without filtering operations or a validation fallback.
These ports are available to Session integration. This receipt binds its listed
dependency snapshots; continued Diff changes require a final downstream rebuild
and refreshed binding. It establishes neither general T1 nor browser event and
DOM correspondence.

### Current raw and structural proof receipts

The owner raw codec receipt `packages/lakeport-web/evidence/wire.json` now passes
17 exact transitive axiom audits, both checked frame inverses, carried remaining
byte-count decoder equivalence, tail encoder equivalence, Unicode/malformed
fixtures and three source mutants. The parent's independent raw-boundary review
is pending separately (report 41); it does not cover the evolving typed reply
bridge or runtime. Raw source changes require a fresh receipt.

The structural presentation receipt passes 20 theorem audits and nine model
traces, with three rejected false claims. It proves actual reconcile/emit
provenance, valid structural proposals, record inventory, marker staging and
fresh remount allocation. Its explicit TextConsistent output/corollary gap
remains as described above.

`Renderer/Observations.lean` proves `HostForest.ext_of_observations`: two forests
with globally unique IDs and equal roots, per-ID children and per-ID properties
are equal. Its receipt audits to propext/Quot.sound and includes a productive
nested example and a duplicate-ID counterexample showing why uniqueness is
necessary. The diff worker can use this theorem as the final equality step;
constructive placement/order proofs are still outstanding.

The independent raw-boundary review in `41-raw-wire-review.md` subsequently
passed with no high or medium findings. Its isolated checker repeated the 17
audits, fixtures and three Lean mutants; JavaScript tests passed 7/7, and an
independent hand-layout construction matched the 49-byte Unicode fixture.
The reviewed snapshot and original hashes remain under
`experiments/raw-wire-review/`. The sole low finding concerned a comment claiming
one body-length measurement where the source expresses two. The parent corrected
only that comment; Astra compared it with the reviewed snapshot and confirmed
no definition/proof changes. The owner checker is refreshing the resulting
source binding before further consumption. This is not a new runtime test, a
formal complexity bound, or acceptance of typed/runtime T6.

The serialized refresh passed all 17 audits, fixtures and three source mutants.
The current Raw source hash is
`5c4c7afa9e7663eb87909c4d1c558e03ee4a16946e354f4fed0077d59550d457`,
bound in the refreshed owner `wire.json`; the independent reviewed snapshot
retains its earlier hash and comment verbatim.

### Future coordinator port boundary

Schema 1 exposes command records only on Presented and remains the first direct
test-effect-port vocabulary. The future coordinator's Accepted port needs full
held payloads for reserved journal enrollment before presentation acknowledgment;
that requires a separately named internal, batch-bound held-payload snapshot/read
adapter. The public reply does not provide it. No pre-ack public command records
are added or reinterpreted as dispatchable. Coordinator integration remains a
later exact-version/port gate, with its command handout requiring two-leg ack and
Broker Go. The direct test port must not be reported as that full coordinator.

Admission's proof API now exposes `admittedText`, `admitCurrent` and `admitIdle`
instead of keeping them private, to support cross-module preservation proofs.
Their equations are unchanged, but Lean visibility and generated C names may
change; no renderer runtime has shipped. The updated Admission checker passes.
The previous Admission receipt was overwritten before preservation and must not
be represented as a retained historical receipt. A reconstructed pre-visibility
source is explicitly labeled as such. The original foundation sources and first
foundation receipt remain untouched.

### Held-command representability before commit

The parent adopted a pure schema-1 port check of every new held command before
committing candidate domain, protocol, allocator or sequence changes. It uses
the same checked mapping later used for Presented, including full app ticket,
key, serial and host delivery indices, with a correspondence lemma. A separate
hand-maintained range predicate is not sufficient. Failure preserves the entire
old aggregate and issues no new commands.

These bounds belong to the selected web port, not generic App Nat values. This
check neither publishes pre-ack command records nor reserves/copies payload
bytes. Ack byte capacity remains independent and may reject while preserving
held commands. Future Broker handout is still a separate gate.

### Final bootstrap disposition

Initialize carries only schema and envelope host epoch/sequence zero. Genesis
domain validity comes from the real shared-core initial state and its domain
proofs, separately from its checked-view proof. It supplies no host-controlled
domain, allocation or capacity setters. PendingMount stages a fresh mount and,
only on successful publication, becomes ReadyMachine AwaitRemountAck at
generation 1, host delivery commit 0, next sequence 1, held none, with Remounting
status. Ack at sequence 1/generation 1/commit 0 produces Presented/Idle with no
commands and unchanged watermark. Presented commit zero is legal; a command
payload with origin commit zero is not. The first domain commit is commit one.

A matching initial apply failure immediately retires this instance: boot has
zero in-instance remount retries. This differs from normal post-start recovery.
A labeled boot retry creates a new isolated instance after clearing the old
root, listeners and capture queue; it never moves Live back to Pending or
resends Initialize after uncertain delivery or a trap. Captures are refused,
not queued, until initial matching ack, with no preboot capture generation.
Partial application requires an inert retired placeholder/clear, not an exact-old
DOM claim. Same-epoch new instances require complete old-channel teardown and
isolation; future coordination also binds instance identity.

Prepublication decode/phase/epoch/sequence/range/size/allocation failures preserve
exact PendingMount and allow a fresh sequence-zero attempt. Duplicate Initialize
after positive copy rejects as wrong-phase/stale (retired priority is allowed).
Output-capacity rejection of ack preserves awaiting state and sequence for a
fresh valid ack. Unrecoverable limits require explicit host retirement, with no
mutation hidden inside rejection. Required bootstrap fixtures cover these cases,
first commit one, stale controls, immediate sticky retirement on first apply
failure, trap poisoning, dirty-root clearing and refusal of pre-ack captures.
Runtime bootstrap obligations remain unrun.

### Host and domain epoch namespaces

Replica allocation epoch equals Machine's host/mount epoch. AppSlice's domain
epoch is separate; ordinary reload1 keeps its original core semantics and
refreshes typed routes. Domain reload never resets the host node-ID frontier or
transport sequence. Full app ticket/owner checks remain in original domain
admission, with separately named/domain-typed wire fields. Current-route,
host-generation and text guards still apply. This does not establish HMR or
cross-code-version changed-action safety; new module/instance restore requires
separate host epoch/route-stamp handling through the future M6 gate.

### Renderer glue ABI 3

The parent adopted terminal normal disposal for this renderer and an explicit
`lp_glue_abi() == 3` contract. This is incompatible with the historical counter
ABI 2 dispose→init behavior; schema 1 or a new manifest must not silently redefine
ABI 2. Raw frameVersion 1 and schemaVersion 1 remain independent. The renderer
host checks exact glue ABI 3 before init; the version query remains callable
independently of lifecycle state.

The lifecycle is uninitialized→ready→disposed-terminal, with sticky retired and
sticky init-failed states. Init after disposal refuses without heap work or state
change; repeated disposal semantics must be explicit. A boot retry uses a new
module-factory instance after full root/listener/queue/channel teardown. Reentry
during disposal still gives RETIRED priority and forbids later heap work.

The copied-message mechanism and guarded release order derive from the tested
counter shim, whose source and branch receipts remain unchanged. This does not
transfer its tests to the richer Session or establish callback/finalizer absence.
The adapted shim requires fresh source bindings and fixtures for dispose→init
refusal, repeated terminal calls, fresh-factory success, ABI-2 rejection before
init, disposal reentry and the existing copy/capacity/reentry retirement cases.

The ABI3 Lean entry retains the pair `(State, ByteArray)` shape. Its internal
fault sentinel is exactly old state plus an empty ByteArray; a copied delivery
maps to its exact candidate and complete encoded bytes. Internal faults remain
explicit, including current HostErr/preparation failures. They are not assumed
impossible. The entry requires proofs of these two mappings.

C treats **any** returned length below 92, including a nonempty short reply, as
an internal-contract failure. It marks sticky retirement, returns existing `-6`,
installs no candidate, and publishes no positive length. After retirement it
abandons owned references and performs no further Lean heap operations. The
host clears/inerts the root and may record only a bounded fault category; the
sentinel has no diagnostic payload or rollback/heap-recovery promise. Recovery
requires a fresh isolated module factory. Traps are tested separately.

Capacity preflight runs before Lean: capacity below 92 or above the declared
maximum returns a negative ABI result with no state change. Malformed,
version-mismatched and transport-rejected requests produce the canonical
92-byte rejection, not the sentinel. Ordinary oversized candidate replies are
handled by Lean as ReplyTooLarge with the entire old aggregate retained. C's
`n > cap` branch is a defensive ABI contract violation, with guarded `-5`
exact-old behavior only when releases do not reenter. Retirement takes priority
at every release, including both candidate and reply releases in that branch.

Fresh adapted fixtures must cover empty and nonempty short replies, no install
or positive output, sticky retirement, fresh-factory recovery, preflight never
calling Lean, malformed exact-92 replies, ordinary overflow rollback, and
separate traps. Fault injection remains fixture-only, with production export
absence checked in the new manifest. These requirements are frozen; their
implementation and runtime evidence remain pending.

### Nominal epoch enforcement (codec passed; Session integration pending)

The parent requires distinct `Request.HostEpoch W` and
`Request.AppTicketEpoch W` structures. Their three numeric fields retain the
existing schema-1 field order. The Session carrier is `Nat`; checked wire images
use `UInt32`. Transport/header epochs use HostEpoch, while external full-ticket
epochs use AppTicketEpoch. Explicit construction and `toCore` conversion occur
at adapters; there are no implicit coercions between the namespaces. Equal
numeric values remain legal. This changes Lean construction types, not wire
bytes, raw frameVersion 1, schemaVersion 1, or glue ABI 3.

The pre-refinement typed sources and receipts are preserved under
`packages/lakeport-web/evidence/historical/pre-nominal-epoch/`. Updated typed
roundtrip checks must include a compile-negative swapped-wrapper fixture.
Session checks must exercise unequal host/domain epochs, ordinary original
AppSlice reload, unchanged host identity and monotone allocator/transport
frontiers, and rejection of an old application ticket. Downstream source and
artifact bindings must be regenerated. A Lean fixture or unchanged wire bytes
does not establish the still-pending compiled native/Wasm runtime oracle.

The refreshed nominal codec checkpoint passes: Reply has 30 axiom audits,
37 fixtures and three behavioral mutants; Request has nine audits, 26 fixtures,
two behavioral mutants and a real swapped-wrapper type-error fixture. Equal
and unequal numeric epoch roundtrips pass. The JavaScript protocol suite passes
7/7 with its receipt rebound to the Lean sources and receipts. The lead checked
the current LakeportWeb source hashes against both typed receipts. NatCommand
also groups its ticket in AppTicketEpoch, preserving the shared checked mapping
used for precommit admission and later Presented commands. Session and actual
native/Wasm epoch-oracle evidence are still separate pending gates.

### Independent diff acceptance and first actual consumer runtime

Report 48 independently accepts the bounded general T1/T2 source snapshot at
Layer B receipt SHA-256
`addcb917852ca5f293bab2793104214ee38198796759f647df26e0df205b7edb`.
Its isolated full source rebuild repeats all 42 exact audits. The original
dropped-root-move mutant's child-only fixture survives that mutation; its
original rejection remains a downstream proof failure. Review-owned compatible
root-permutation witnesses and formal negation close that bounded coverage gap.
The review also supplies independent dependency source/artifact checking. An old
success receipt may remain after a failed invocation, so consumers must verify
the exact snapshot and successful run, not receipt presence alone.

The separate Correctness owner receipt lifts actual prepareViewChecked results
from observed-old staged captures to the effective-new staged target for full
HState. It excludes emitter failure after successful reconcile. The proof-only
SessionCorrectness module composes these facts without changing production
Entry/Session definitions; its additional audits and current-record projection
equivalence are still being completed.

`runtime-entry-inventory.json`, `runtime-entry-objects.json` and
`runtime-link.json` bind the first coherent actual consumer build: 653 reused
stock Init modules and 33 freshly generated/compiled local modules, no Std
modules, two concrete App/Candidate links, checked archives, initializer symbols,
undefined-symbol enforcement and linker maps. Linker garbage collection is
enabled but **removedSections is 0**. This is not evidence of demonstrated
removal or a minimal executable closure. The parent independently matched all
22 archive/generated-C/variant artifact bindings.

First actual Node/V8 Wasm smoke checks pass for both consumers through the ABI3
client: boot ReplyTooLarge then fresh sequence-zero initialization, initial ack
at delivery commit zero, a domain commit and matching command release, duplicate
ack rejection, full-ticket external results, malformed canonical-92 rejection,
terminal disposal and a fresh factory. These checks have their own runtime
receipt in preparation. They do not yet establish native/Wasm full-byte trace
equivalence, current-state projection equivalence, real DOM behavior, offline
operation, browser event recovery, CSP or the complete renderer exit gate.
