# M6 persistent-session reload integration handoff

2026-11-10. Source inspection and proposed integration contract only. No build,
network, browser, device, host or runtime operation was performed. No existing
source was edited. Parent/Fable disposition is required before these proposed
interfaces freeze. Reports 21, 27, 32 (final parent launch disposition), 31 and
research 10 are upstream context, not evidence of implemented reload.

Parent namespace disposition during integration: the application domain/ticket
epoch, graph epoch, host mount/transport epoch and coordinator routing epoch are
distinct. Replica allocation agrees with the Machine's host epoch. An ordinary
AppSlice domain reload may advance its ticket epoch and refresh typed routes
without resetting host node allocation or transport sequence. Stale application
tickets remain subject to domain admission. Cross-code-version route stamps and
new-instance isolation remain M6 obligations; this compatibility rule proves no
HMR continuity. Report 39 records the future adapter mapping requirement.

The next useful M6 increment is a persistent coordinator protocol tied to the
actual app aggregate, renderer acceptance and command release boundaries. It
must preserve a live host/session for supported edits. Whole-application
checkpoint/restart remains a labeled unsupported-edit fallback. Compiled Lean
Wasm is primary; neither application JavaScript nor remote execution is a silent
fallback. A typed-plan interpreter is a candidate supported-edit path, not an
existing API or an interpreter for arbitrary Lean.

## Actual boundary and missing pieces

At inspection, `packages/lakeport-app/` does not exist. Report 32 authorizes its
implementation; `graphOf`, TxnM, subscriptions, queue, readiness and app CommitId
are therefore proposed contracts here, not inspectable delivered definitions.
Renderer and web sources are actively changing. The hashes below identify this
inspection only and may cease to describe their owners' next revision. No new
receipt is inferred from source presence or a theorem name.

| Actual symbol | M6 consequence |
|---|---|
| Core `Epoch {owner,lifetime,reload}`, `Ticket {epoch,request}`, `admitEpoch`, `admitTicket` | Exact equality plus pending status is available. No session authority, capability/principal broker or cross-version ticket transfer exists. |
| Signals `Term`, `DataCode`, `WT`, `typed` | Closed payload syntax, including handles; typing alone is neither durable encoding nor liveness. |
| `Durable`, `durableCheck`, `DurableValue`, `checkDurableValue` | Handle-free portable-data gate exists. Conservative checker rejects even unused handle-bearing declarations; do not claim completeness. No byte checkpoint codec follows. |
| `RawHandle`, `Authority`, `resolve`, `issue`, `dispose` | Full graph/module/namespace/owner/index/generation/output identity. `nextIndex` is monotone within authority. Public model constructors do not enforce runtime secrecy or global revocation. |
| `Graph`, `Cell.source`, `Cell.node`, `Graph.WF` | Available source Terms are data; node instances retain names/parameters, not closures. WF alone is insufficient for activation or available-cell guarantees. |
| `NodeInstance`, `CodeSpec.body`, `Registry`, `ReadM`, `Snapshot` | Named instance parameters can include handles. Static registry bodies and transient continuations/oracles contain functions and cannot cross checkpoint. |
| `checkRegistry`, `checkNodeParameters`, `activate`, `Activates`, `ActivatedGraph` | Rebuild using candidate registry and check complete activation; parameter typing alone is deliberately insufficient. |
| `evalFuel`, `runNode`, `RunBody`, `ValOf` | Fresh bounded evaluation can check demanded observations. Reference has no retained memo/edge collector. Root footprint is not direct per-node edges. Fuel does not bound arbitrary pure computation or wall time. |
| Host `Allocation`, `NodeId`, `Mounted`, `TargetNode`, `lowerChecked`, `reconcile`, `hostState` | Preserve matching host nodes/serial frontier when compatible; typed routes must come from new target, not retained old closures. Allocator never resets within epoch. |
| `Renderer.Machine.State`, `step`, `deliver`, `stageCommit`, `stageAck` | Domain publication and held commands are staged behind capacity. Matching presentation ack releases commands; positive reply copy is an additional C conformance obligation. |
| `TextRecord`, `TextStamp`, `acceptCapture`, `rebase`, `startCapture`, `valueWritten` | Last protocol-accepted capture, physical divergence and per-node write marker are different facts. Composition and NoCommit observations cannot be reconstructed from domain alone. |
| Pilot C `g_state`, `lp_init`, `lp_dispatch`, `lp_dispose`, `lp_enter` | One opaque owned Lean state per instance; disposal/re-init starts initial state. No checkpoint/import/activation exports exist. Sticky retirement abandons uncertain heap; cannot recover it by calling dispose. |
| Pilot JS `boot`, `makeSender`, `retire` | Counter-specific loader/DOM wiring, not persistent app coordinator. It supplies no graph migration, event adapters, broker journal or renderer queue. |
| Web `Wire.Raw` | Generic framed byte primitives are under construction; not an M6 typed checkpoint, proof-admission or activation ABI. |

## State partition and authority proposal

One persistent coordinator owns SessionId, monotone RoutingEpoch, candidate IDs,
activation compare-and-switch, admission cut, immutable physical captures and
broker journal. It survives application compartment replacement. M0 should
ultimately name these identities; do not overload one existing Nat with all roles.

Canonical app domain (including next row key, request serial, pending ticket
facts and owner lifetime records) is checkpointable only through an explicit
schema/codec and old/new invariant validation. Source projections are derived
from it. Persisting both domain and independently authoritative source cells
would contradict report 32: reconstruct `graphOf` from migrated domain plus
new handle table, then check coherence. Stable logical slot/row IDs permit a
migration map to newly allocated runtime handles; they are not old RawHandles.
Handle-bearing node parameters must be reconstructed through this map, never
smuggled through DurableValue. Absent source values remain absent, not defaults.

Checkpoint logical owners, key frontiers/tombstones and request identities.
Retain owner/lifetime for genuinely surviving logical objects; removal/retargeting
revokes the old incarnation. Renames require explicit identity aliases. Never
reset `nextKey` to the current row count. Reusing an index is safe only under a
new authority epoch with all full identities checked; finite deployment widths
must reject exhaustion, never wrap.

A fresh reload graph epoch is mandatory even if every source value is unchanged.
Candidate module epoch identifies the selected checked registry/code version;
namespace identifies the app's handle namespace. Keep these distinct from core
owner/lifetime/reload, host presentation generation, transport sequence, app
transaction/commit ID and host presentation CommitId. The coordinator supplies
fresh graph/module authority through an explicit checked activation context.
No rule currently ties these authorities together: propose a manifest binding,
not equality of all counters. Retain host Allocation epoch/frontier for compatible
presentation during plan/behavior reload; change application routing epoch and
revalidate captures. A true host incarnation replacement gets fresh host epoch
and explicit node identity mapping; never reset its frontier while retaining IDs.

Derived values, evaluation stacks, caches, dependency edges, ReadM/TxnM frames,
proof objects, captured callbacks, pointers and Wasm linear memory are excluded.
Rebuild graph declarations under new registry, establish WF and ActivatedGraph,
settle all demanded observations/view under one threaded budget. Future edge
recording uses `runNode` direct traces and replaces obsolete edges; it cannot
retain old footprints as candidate edges. Stack-sensitive fault caches are
invalidated; the current nonmemo reference provides no cache-transfer theorem.

Presentation remains host-owned: compatible mounted nodes, allocation frontier,
physical text, selection with text revision/encoding, focus, accessibility focus,
scroll anchor and composition session. Current TextRecord models only part of
this; selection/focus/scroll snapshot and host conformance are new prerequisites.
Do not serialize `Mounted E F` as arbitrary typed routes. Export erased host
identity/props and logical address map; derive candidate routes from candidate
view and rebind under new epoch.

## Proposed state machine and command barriers

These are protocol states to specify, not additions already present in Machine.

1. **Serving → Preparing.** Old app continues. Bind candidate artifact, runtime,
   ABI, schemas, capabilities, slot identities and affected-property closure.
   Require current successful receipts for every affected/transitive deployed
   promised property, exact-subject reuse only for unaffected properties. Missing,
   stale, failed or sorry-bearing obligations keep previous checked app. M7 can
   provide provenance inputs; its bundle integrity is not kernel replay, complete
   execution closure or deployment authorization. Instantiate candidate with
   separate memory/effect-denied imports; bounded init trap destroys candidate.
2. **Preparing → Quiescing.** Coordinator closes new external admission at a
   numbered accepted cut. Finish current synchronous preparation/copy. Continue
   presentation ack/recovery control traffic and journal completions without
   admitting new app mutations. Drain report-32 observer jobs to acceptExternal
   with its finite job budget/coalescing rules, or abort on a bounded deadline.
   Never checkpoint half a TxnM or queue pop. A host capacity rejection preserves
   the old aggregate including observer head; do not count it as consumed.
3. **Quiescing → Checkpointed.** Initial supported seam requires Machine idle,
   no unacknowledged presentation batch and no app observer jobs. Held-none alone
   is insufficient: awaitRemountAck can have no held batch; corrective NoCommit
   can awaitAck with an empty held batch. Both still block activation. Process the
   matching old ack while old route remains authoritative. Released commands
   must be recorded by persistent broker before they can run externally. If ack
   cannot complete, abort reload retaining old held payloads; no forced retire.
   This deliberately defers activation while effects/presentation are ambiguous.
   Buffer ordered immutable physical captures with source/incarnation, payload,
   protocol and causal sequence; assign transportSeq at send, not capture.
4. **Checkpointed → Validated.** Non-destructively encode old canonical state,
   identities, broker journal and presentation checkpoint bound to cut/artifact.
   Decode old schema+invariant, select migration bound to both artifacts, migrate
   using explicit total/fuel policy, validate new schema+invariant+Preserved,
   rebuild graph/table, seed subscriptions and validate candidate view/ops. No
   command, subscription callback, timer or initializer obtains effect authority.
5. **Validated → ActivePendingPresentation.** Compare-and-switch exactly once
   on (session, old route, artifact, cut, candidate). Persist activation record
   before granting candidate authority. Apply staged compatible host patch and
   obtain ack before releasing its held commands through broker. Gate controls
   until mounted; old callbacks are revoked. Buffered events require explicit
   protocol/target/permission adaptation; no blind replay of old envelopes. New
   initial/default values never overwrite retained user state implicitly.
6. **ActivePendingPresentation → Serving / RetiringOld.** Drain accepted buffer
   under candidate readiness, capturing visible disposition for removed targets.
   Retire old callbacks, subscriptions, timers and tracked references before
   releasing old instance. Timeout isolates old compartment and stops repeated
   reload if memory grows; no unsafe native unload. Whole Wasm instance drop is
   the pilot's retirement route, not proved resource reclamation.

Abort before activation resumes unchanged old app at cut, with buffered captures
revalidated once in order. Queue overflow aborts candidate and preserves discrete
edits, or visibly pauses capture before capacity is exceeded; coalescing is only
for declared replaceable inputs. Report-32 subscription payload coalescing does
not authorize coalescing text/click/effect inputs. Rejection cannot advance send
sequence, domain/table/frontier, held commands or observation stamps.

After switch, rollback to old snapshot is allowed only with a coordinator proof
that no new accepted mutation/effect occurred. Otherwise freeze unsafe controls,
retain/export canonical state+journal and use checked forward/reverse migration.
Remote actions are never undone by restoring a checkpoint. Host crash recovery
is a separate durability protocol, not continuous HMR.

### Effects and release ownership: corrections before freeze

There is no unavoidable contradiction in the pure models, but naïve composition
creates three concrete loss/identity hazards:

* `Machine.stageRetire` clears held payloads, retaining only `UndispatchedSummary`
  (commit/count). That is useful diagnostic retirement, insufficient for lossless
  M6 recovery. Smallest first seam: forbid M6 retire/activation with held commands;
  abort/defer until acknowledged. Before eventual forced recovery, add an explicit
  lossless escrow transfer to persistent broker/checkpoint, with an acknowledged
  transfer ID. A summary must never be described as preserved undispatched work.
* `Protocol.CommandId` is only (commitId,index), and Machine releasedThrough is
  local. Scope broker identity by (session, originating routing epoch, commitId,
  index), keep original IDs through migration, and record payload/digest/status.
  Candidate retry cannot remint the same work under a fresh identity. Transport
  acceptance and journal handoff must precede actual dispatch. Ack reply lost or
  trapped is potentially released, not known undispatched; reconcile journal.
* Report-32 administrative commits increment app CommitId; Machine stageCommit
  independently increments presentation CommitId. Keep typed AppCommitId and
  PresentationCommitId plus explicit mapping; never assume equality, even where
  an adapter may later prove lockstep for a restricted trace. App queue lives
  inside D, host holds/release and transport live outside D. Only outer host
  capacity/copy acceptance commits the app Prepared, including admin consumption.

Recommended first implementation leaves Machine's current proofs intact and
places an enforcing supervisor/broker seam around it; later escrow requires new
proofs. Pilot counter ABI has no real command broker, so neither option is runtime
established. Each journal entry needs statuses heldUndispatched, releaseRecorded,
dispatchStarted, completed, canceledLocal, unknownOutcome, plus evidence of any
service idempotency/reconciliation. No automatic replay on checkpoint restore.
A released read may explicitly restart under policy; a write with uncertain
outcome must reconcile, even when local cancellation succeeded. Principal,
capability, request schema and current owner are checked independently of epoch.
Transferred old completion enters only a named new adapter; otherwise reject it
and retain explicit journal disposition. Local at-most-once issuance is not
external exactly-once delivery.

### Subscriptions and text

First supported seam drains observer queue before cut, retaining no old handler
closure. Candidate subscriptions are declarations of stable SubId, logical owner,
target and named reaction code plus closed parameters. Newly registered ones seed
lastSeen from final candidate graph without a registration reaction. For surviving
subscriptions, proposed initial reload policy reseeds lastSeen at the cut and
emits no reaction solely because code changed; record this explicitly. Alternative
is preserving baseline and comparing after migration, which may intentionally
create reactions/effects and requires a declared migration policy. Parent must
choose before freeze; neither may silently discard old pending jobs. If future
reload preserves queued jobs, each needs checked payload/handler migration,
existing position, coalescing and remaining chain budget, not replay as external
input with a refreshed budget. Failed job remains at-most-once attempted only
when administrative candidate is accepted.

Delay activation while an affected input is composing; deadline aborts candidate
rather than committing half composition. Keep full physical draft even when last
capture was DomainDenied→NoCommit. `TextRecord.rebase` uses divergence and old
committed text, not lastReported. Preserve duplicate stamps only for same live
host node/context; epoch rebind must explicitly invalidate/update admission and
avoid silently redispatching a denied edit. Selection restoration requires same
text revision or defined position mapping. An incompatible control/key/owner
change is an explicit subtree reset with surfaced draft disposition. Synthetic
composition tests cannot establish OS IME or accessibility behavior.

## Minimal interface proposal to freeze after upstream delivery

No Lean code below is claimed implemented. Freeze first-order wire vocabulary
and transition ownership before generic migration abstractions:

* `ArtifactContract`: artifact/runtime/ABI identities, schemas+invariant statement
  identities, event adapters, capabilities, static registry identity, stable slots
  and exact affected-property receipt references.
* `CutToken`: session, route/artifact, app commit, presentation commit/generation,
  next transport sequence, graph/module epochs, broker watermark and activation
  candidate ID; produced only at declared quiescent seam.
* `PortableCheckpoint`: versioned canonical bytes of domain/owners/frontiers and
  request journal references; separate `PresentationCheckpoint`; no raw handles
  or executable terms. Decoder checks sizes, UTF/numeric bounds, schemas and
  old invariant before constructing validated values.
* `MigrationSpec old new`: named pure migration plus old/new schema/invariant
  bindings, preserved-observation relation and explicit rejection; migration
  success proves InvNew and Preserved from InvOld. Codec roundtrip and accepted
  canonical-byte inverse are separate obligations; reject duplicate/unknown tags,
  forged references and unsupported versions. Same bytes do not imply unchanged
  refinement. Preserve journal origin IDs, pending/unknown status and key frontiers.
* `RebuildResult`: new domain+handle map, coherence/WF/ActivatedGraph witnesses,
  seeded observations/subscriptions, candidate CheckedView and staged host ops;
  static registry and transient evaluation remain artifact-owned.
* `ActivationRecord` and `RetirementRecord`: compare-and-switch outcome, authority
  transfer, broker ownership and reference-drain outcome. Retry is idempotent by
  candidate ID; retirement records unknown/leaked resources rather than success.

## Edit-class preservation contract

All rows remain proposed; none is delivered HMR.

| Edit | Preserved when supported | Required mechanism / honest fallback |
|---|---|---|
| Text/style/keyed reorder in existing plan vocabulary | Canonical state, compatible host objects, text/focus/scroll | Checked plan interpreter/validator and receipts; no such interpreter yet. Unsupported opcode keeps old app. |
| Pure view/handler helper | Logical state and compatible host controls | Compiled instance/worker replacement with ABI+isolation receipts, or supported plan instruction. Unknown loader support → keep old / labeled rebuild. |
| Branch/dependency/registry change | Durable source meaning, stable logical owners | Fresh graph/module activation, no old cache/edges; migrate params; reseed policy. |
| Added field/default or stronger invariant | Only explicitly related valid old states | Codec+migration+validation; failure retains old; explicit reset/export when requested. Defaults only new fields. |
| Removed/retyped owner/key/control | Unaffected state; affected draft only with mapping | Explicit identity/subtree migration or disclosed subtree reset, never serial reuse. |
| Event/capability change | Compatible buffered inputs and broker journal | Directional adapter + current principal/capability policy; unsupported host vocabulary requires host update/restart. |
| Toolchain/runtime/import/FFI/host ABI | No automatic instance compatibility | Fresh build/conformance/isolation gates; packaged restart when unsupported. |
| Proof-only edit | All state if exact semantics/receipt closure still valid | Recheck affected statements/axioms; missing/sorry retains previous checked version. |

## Prerequisites, work order and acceptance

Can start independently: pure supervisor state-machine specification, portable
schema and broker-status vocabulary, manifest/receipt binding rules, hand-authored
failure traces and independent oracle. These must not assume app/renderer APIs
are frozen. Documentation/source inspection alone can close none of their gates.

Must wait before concrete adapter freeze: report-34 actual canonical aggregate,
handle-table/coherence/queue/readiness and sanitizer definitions+proofs; renderer
T1–T7 and routing/text/recovery/delivery interfaces and current conformance receipts;
raw+typed wire codecs and finite-width identity contract; M7 reviewed closure and
freshness interface (with explicit frontiers); stable logical slots and ownership.
Runtime experiment additionally needs actual compiled app Wasm, two-instance
private memory/initializer/import denial evidence, checkpoint exports, persistent
host+broker, and retirement/reclamation inventory. No iOS execution is authorized
by this handoff; native loader/signing/IME claims remain separate pending work.

Freeze independent expected state/view/queue/command/journal traces before
mutants. Require real counter/form/keyed-list/async consumer once upstream exists,
not another isolated counter relabeling. For every prepare/quiesce/checkpoint/
migrate/activate/ack/retire edge inject failure immediately before and after:

| Trace / fault | Required observation and discriminating mutant |
|---|---|
| Compile/proof/receipt failure, sorry, stale dependency | Old route remains serving; mutant activates unproved candidate. |
| Candidate initializer traps or calls write import | Old UI/input remains usable, zero real writes, candidate abandoned; mutant shares state/import authority. |
| Transaction in flight, queued failing head, capacity reject | No half snapshot/pop; exact old queue and frontiers on rejection; mutant consumes before acceptance. |
| Held fetch before ack; missing ack; ack too large | Defer/abort reload, preserve full held batch; fresh valid ack releases once; mutant stageRetire drops payload or duplicates release. |
| Ack copied then dispatch/handoff interruption | Journal shows known or unknown release, never blind replay; mutant equates missing ack with undispatched. |
| Old request timed out after remote write, then reload | Original ID/status preserved, reconciliation only; mutant reissues under new epoch. |
| Bad schema/refinement/duplicate tag/overflow/unknown reference | Migration rejected without altering old; mutant accepts same-schema-hash stronger invariant. |
| New graph branch/diamond, stale handle/event/cache | One coherent candidate, old full identity denied, no retained edges; mutant compares index or reuses old fault cache. |
| Remove key, append, reload, late callback | nextKey/lifetime monotone, no alias to new row; mutant resets allocator/frontier. |
| Subscription changed twice before delivery; migration | Old pending work drained or explicitly migrated; no fresh budget/registration reaction; mutant discards/coalesces outside declared semantics. |
| Denied draft, transformed value, composition start/update/end | Draft and dedup context retained correctly; defer affected activation until end; mutant reconstructs physical text from lastReported or domain. |
| Activation CAS retry / failure before vs after new input | One active route; pre-switch rollback only; post-switch checked recovery/journal; mutant restores stale snapshot after effect. |
| Retire with late callback/untracked ref/release trap | Revoked admission; isolated retained compartment and explicit resource limit; mutant frees reachable code or claims clean reclamation. |
| Bounded capture overflow / removed target / stale transport seq | Visible disposition, no dropped discrete edit or automatic action resend; mutant assigns seq at capture or drops queue. |

Lean proofs target exact-old rejection, migration preservation, fresh-authority
admission, activation uniqueness, queue/budget rules and no duplicate local command
release under modeled journal assumptions. C/host tests separately connect those
transitions to actual reply-copy timing, trap retirement, two-instance isolation,
DOM identity/IME/focus/selection, buffer ordering and broker dispatch. Neither
kind proves remote service behavior, compiler correctness or unlimited liveness.
Current signals receipts do not prove these new properties; counsel/model review
is not an execution or proof receipt.

## Small decisions for parent and Fable

Parent review, pending counsel: the persistent coordinator's routing, migration,
queue, journal and activation decisions must themselves be Lean-authored and
executed as compiled Lean. A stable coordinator compartment plus replaceable app
compartments is a candidate, with a fixed inventoried host loader/patch bridge;
moving these decisions into JavaScript would violate the chosen boundary.
Coordinator upgrades require their own compatibility/restart policy. Buffer
overflow cannot promise preservation of arbitrary physical input after capacity
is exceeded: define the exact accepted-capture boundary and visible refusal or
recovery, including composition, instead of claiming unlimited losslessness.
Compatible DOM identity retention also requires a checked bridge from erased
old mounted state to newly typed routes; raw generic Mounted values cannot
cross code versions merely because addresses look equal.

1. Adopt initial idle+empty-observer-queue+no-held seam (recommended), or implement
   lossless held/queue transfer now. First option bounds M6 but delays reload during
   stuck ack; second expands broker and migration proof surface substantially.
2. Adopt persistent broker origin identity and release-record-before-dispatch
   (recommended); alternative app-owned delivery requires a lossless atomic handoff
   ABI and cannot rely on current count-only retirement summary.
3. Keep app commit and presentation commit distinct with explicit mapping
   (recommended), or redesign a shared publication identifier with new proofs.
4. Reseed surviving subscriptions without reload-induced reaction at an empty cut
   (recommended initial policy), or compare migrated baselines and deliberately
   schedule adapted reactions. Document changed-observation semantics either way.
5. Retain compatible host Allocation epoch/frontier and separately advance route/
   graph/module authority (recommended), or remap every NodeId under a fresh host
   epoch with verified object/text continuity. Never equate graph epoch to host
   generation or reset a frontier within its authority.
6. First executable reload path: typed plan subset versus compiled replacement.
   Plan needs real interpreter correctness/codec; compiled replacement needs real
   ABI/runtime isolation. Neither can be selected as already demonstrated. Keep
   both persistent-session targets and use precise unsupported-edit diagnostics.

## Parent disposition following coordinator counsel

The supplied Fable review recommends a Lean session coordinator in the normal
serving path, with compiled app replacement as the first reload implementation
and typed-plan edits retained as a later candidate kind. Parent starts only the
independent Ids/Broker kernel now, under `packages/lakeport-session/` and report
37; concrete supervisor/app/presenter interfaces wait for their upstream gates.
This is not evidence of working reload, nor permanent exclusion of migrations.

Adopt a trampolined bridge: Lean emits directed calls, the fixed host bridge
invokes each app compartment at top level and returns a result/trap. Routing
authority remains in Lean; candidate traps must not unwind coordinator frames.
Coordinator upgrades have an explicit session-restart path rather than another
coordinator layer. Placement of renderer/text state and compiled linking costs
still need integration evidence.

The first activation seam is opportunistic at an idle turn boundary with no
observer jobs, pending presentation acknowledgment or composition. Released
network operations need not finish. Every in-flight origin instead requires
validated rebind or explicit orphan/unknown disposition in candidate state;
unchanged pending facts with revoked tickets must not spin forever. Later
bounded admission gating is separate, not an unlimited capture-buffer promise.

Broker payloads are immutable, closed data bound to full origin identity.
Presentation acknowledgment marks release eligibility. Repeatable `peek`
obtains payload before `commitBegin` grants a fixed-size go/deny result once.
After handout, interruption or cancellation is potentially unknown outcome,
never evidence of non-dispatch. An eligible origin cannot be resurrected by
re-enrollment, completion or route change. The initial journal is session-volatile;
world-effect exactly-once and page-crash durability are not claimed.

Several schematic counsel statements need refinement before supervisor freeze:
returning to Serving does not imply unchanged app state after an ordinary event;
exact-old applies to named rejection transitions. Empty observer queue does not
mean every observer has attempted the current value after budget starvation;
report 32 distinguishes lastSeen, lastAttempted and starvation. Commit mapping
must follow actual adapter transitions, not assume injectivity or its negation.
Erased-view equality alone does not prove zero ops unless the actual reconciler
has that property. Physical event time and changed route identity require a
conservative stale-capture contract; host-dispatch timing is not physical-click
timing. These remain explicit adapter/proof obligations.

Presenter integration prerequisite added during implementation: exact live text
record inventory does not establish composition safety. The renderer is adding
`TextConsistent`, requiring a composing node's physical observation
(`diverge.getD committed`) to equal its last accepted capture, with admission and
presentation preservation and a zero-composing-write corollary. These proofs are
still pending. The actual coordinator must carry the eventual invariant; it
cannot treat arbitrary inventory-valid records as safe presentation state.

## Source inspection identities

SHA-256 of read files follows. These are source inspection identities, not build
receipts or a worktree-wide atomic snapshot; active owners may change them.

```text
2df8c0ebb125b1704e004d861800d6081a2f9d4bcf219217c8ba17f1cc059f38  AGENTS.md
1e574059ceeedc264acd8fcff529eef3d7c05f7151f5e1e9ca1468ee12872004  docs/architecture.md
a7256b267fb24cb89dec244f4bd21048da8e6294916edcd341fa7404ab19bd69  docs/implementation-roadmap.md
363c13491829fe434d9646f47ed8139c4269cd3b2409e9a9a309ed47b4febce4  docs/research/08-decisions-and-counsel.md
6e6da55469b21be4ab700e0e006511d169870efe24b38bc335bd62ded167f26d  docs/research/10-hot-reload-design.md
a2a289b76fe18ceee38087a93dadfdcc655b5e1fc3ace2a35e437520a1b7e38a  docs/implementation/21-renderer-web.md
4d3c807570201df3d37f5092d523c4ddf9f4a41d5d6805eb292172f63cd051d2  docs/implementation/27-signal-reference.md
f55b74db4faf2327d5dfabeaf617546c3cdf6696c5a9ef19b7ceab1764663edb  docs/implementation/32-reactive-transaction-handoff.md
14f5cfb955173ed627750359ef266459340426547e703d1d1c978f782e50aa43  docs/implementation/31-context-tooling.md
7b5e1e0a68042c1cd0115d3e73884e2fb24a97079b22f506d7a5ce42dc77d28f  packages/lakeport-core/Lakeport/Core/Transition.lean
669e18d73ca7b36e0f950020fa425eba7250b11ebd729330c241caa1289b1d45  packages/lakeport-signals/LakeportSignals/Data.lean
40c7e801e500b79b0f906dd6448bd790290da2a8a923d6a2e6d86b6a404ef951  packages/lakeport-signals/LakeportSignals/Handles.lean
b656913933a6ea6f748adfba1543c84ec0a7c829e5f6864854456171ae094392  packages/lakeport-signals/LakeportSignals/Graph.lean
feea0032fe1caf403f1b2bd330712364f2d22be749eb2591b855dfebed559642  packages/lakeport-signals/LakeportSignals/Read.lean
bda7a9696a94a89a11bf047ec59919b029e567b0496f80442c5ca1519f10ddee  packages/lakeport-signals/LakeportSignals/Durability.lean
4d1c2ebb7ad28494cacf69c221e41b37ad700a6258339df468c431851995cec0  packages/lakeport-signals/LakeportSignals/Activation.lean
9ef00cfbbca489eb416012c3529c2335b588264476757edf76a06459456fc868  packages/lakeport-host/LakeportHost/Protocol.lean
af5ce24f51e08c7734db4c242e20ddb180ac771a8a0ab30bbd9728859aa51d56  packages/lakeport-host/LakeportHost/Reference.lean
d38633f4ab2213e15b3473b0124b1e2459d6f4e31b0eeb04377dd6a366dbcc61  packages/lakeport-host/LakeportHost/Renderer/Machine.lean
71b180d0a34e32333e98fc2eea9ab386519d6c4a8b1d8d40c4e72baa7326724f  packages/lakeport-host/LakeportHost/Renderer/Target.lean
5c63774db553d34f0253af362a08cee3f9f307fcf45d1645a0f710eee53bec94  packages/lakeport-host/LakeportHost/Renderer/Reconcile.lean
a0a1809fc1ba4ad8f487cdad33bfc02dc1a9bbd6369d77140f8dd57ff8d1bbaf  packages/lakeport-host/LakeportHost/Renderer/Text.lean
3dd0acfca72b755898f00e8499e853cc3b44212d8e69c4c3dfe96e0ac3639263  packages/lakeport-host/LakeportHost/Renderer/Bridge.lean
bb66f219545359c005fd305524804bf0bbcb88c8f7aec180874680eaf72b7e8e  packages/lakeport-web/LakeportWeb/Wire/Raw.lean
c23109c966d15ce526ec7f9521ca50e6058826c35d3c918ba1cce39098c81321  experiments/web-runtime/host/lakeport_host.c
3de8810ae870ca3bb4a0753952759690941fa4f9d50eeb939b55158031155bf3  experiments/web-runtime/host/host.js
```
