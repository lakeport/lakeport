# Persistent Lean session coordinator

2026-11-10. Milestone 1 is in progress. This document records the implementation
boundary and adopted protocol decisions; it is not a compilation receipt or a
claim of working reload. Reports 35, 37 and 38 remain the accepted upstream
handoff and frozen broker contract. No app, renderer, wire or M7 interface is
declared stable by this work.

Current disposition: parent accepted bounded target-safety through report52 and
bounded pure Stage1 call/ack causality through reports73/78. Both acceptances are
pinned to preserved checkpoints. Reservation, Copy and activation proofs are next;
full M1, driver, producer/presenter adapters and runtime remain incomplete.

The assigned implementation is a first-order Lean supervisor in the ordinary
serving path. Reload is part of that protocol. Static port interpreters remain
outside retained state. The intended runtime uses a separately compiled Lean
coordinator and isolated app memories, with top-level host calls returning typed
results or trap tokens. Neither that isolation nor the trampoline has runtime
evidence in this milestone. Coordinator code upgrades require a session restart.

## Publication and ownership

The table describes the required port contract, not an existing app adapter.
The current pure signatures appear below. Actual adapter signatures and a
complete checked receipt remain pending.

| Point | App/presenter ownership | Coordinator ownership | Bridge ownership / remaining gate |
|---|---|---|---|
| Before app call | Existing committed aggregate and presenter replica | Current route, grants, journal, pending-call identity; checks configured command/response bounds and reserves capacity before issuing the call | Fixed-size directive capacity preflight; selects only the directed instance |
| App prepares result | Private candidate; old committed aggregate remains authoritative | No new publication or journal enrollment | App computes required output size; full positive reply copy is the publication condition |
| Ordinary resource/capacity rejection | Exact old app/presenter state, zero new commands | Consumes the correlated negative response and clears its flight; no publication or journal changes | No automatic replay of domain input; a fresh request needs a fresh nonce |
| Complete positive app reply copy | Candidate becomes committed inside the app/presenter | Validates the correlated copied result and enrolls its fresh command batch under the reserved grant | Retains immutable token-bound result buffer; patch directive names that buffer instead of copying arbitrary patch bytes through the coordinator |
| Coordinator result publication | App is already committed | Candidate coordinator state becomes authoritative at its own complete directive-copy boundary | Fixed frame preflight must make normal output-capacity failure impossible here; a trap/broken contract is uncertainty, not rollback |
| Physical patch applied | App/presenter still awaits presentation acknowledgment | Retains full batch and exact presentation binding | Reports correlated host ack; physical application is an external correspondence claim |
| App ack second leg | Matching `presented` reply clears held state only through normal app copy boundary | Releases exact enrolled origins only after correlated presented commit/count; failed capacity ack keeps binding awaited and permits a fresh ack nonce | Must not independently dispatch app-returned commands |
| Payload copy / Go | No app authority to dispatch | Pure peek precedes matching copy confirmation and frozen `commitBegin`; supervisor envelope correlates origin and copy nonce | Owns copied immutable payload, dispatches only on correlated Go; missing Go/trap is never permission to resend |
| Reload cut / candidate rebuild | Old committed instance retained; candidate isolated and effect-denied | Retains explicitly bounded checkpoint bytes, cut and proposed dispositions; ordinary state remains app-owned | Export non-destructiveness and candidate decoder/rebuild correctness are pending port obligations |
| Activation pending patch | Both instances retained; neither receives app calls | New route selected once; copy/Go/delivery paused, completion journal can still advance | Patch ack seals; failure can request old-instance remount under a fresh route |
| Seal | Candidate becomes serving app; old instance retires | Applies validated rebind/orphan dispositions without changing origin identity or payload | Retirement and resource reclamation require actual runtime evidence |

“Exact old” has a named scope. Invalid coordinator messages reject with the
whole coordinator state unchanged. A valid negative app reply may clear the
coordinator flight while preserving the entire app/presenter aggregate. A trap,
timeout or malformed positive result after possible app publication quarantines
the instance; it is not an ordinary capacity rejection or proof of rollback.

Reservations require configured bounds on command count, command bytes and
completion bytes, including schemas. Unknown command counts are not reserved.
Reservations for earlier open origins survive later calls. The six lifecycle
records on a handed-out origin are enrollment, release, handout, possible unknown,
completion and delivery; withdrawal follows a mutually exclusive branch. Actual
reservation arithmetic and preservation need checked definitions and proofs.
The append-only journal bounds session lifetime; exhaustion requires an explicit
restart-needed disposition. No page-crash durability or world exactly-once claim
follows.

### Required internal held-payload port

The proposed `Accepted.commands` is **not** obtainable from the current public
renderer Committed reply. Schema1 permits command payload records only on
Presented; Committed exposes the held commit/count summary. The supervisor
therefore requires a future internal app-to-coordinator held-payload read port
before adapter freeze. Neither that port nor its copy proof exists here, and
schema1 is unchanged.

The read request must identify the exact positive app-call token, session, route,
instance, host epoch, presentation commit, generation and batch. Its result must
contain precisely the held ordered schema/body payloads and count, copied
immutably without consuming or releasing the app's held batch. The configured
pre-call grant and output storage reservation must cover this snapshot as well
as the positive public reply. Unknown held size cannot be retrospectively
described as reserved. A normal insufficient-capacity result must occur before
app publication and preserve the old app. A snapshot trap or contract violation
after publication is uncertainty/quarantine, not an exact-old rejection.

The coordinator checks the copied batch against its bound summary and grant,
then enrolls it before requesting physical patch application. Payload retrieval
and coordinator publication must be accounted for as separate copy points in
the eventual adapter receipt. Pre-ack enrollment is not release or handout.
The app's later Presented command list is correspondence evidence for the
acknowledgment, never an independent dispatch instruction to the host. Only the
supervisor's copy-confirmed Go can authorize the fixed effect interpreter.

## Admission and reload decisions

`Broker.Go` remains frozen and contains only the origin. The supervisor adds a
separate correlated dispatch envelope. Batch enrollment requires fresh full
origins and a new presentation watermark. Remount rebinds an existing awaited
origin set and cannot enroll another batch under the same presentation identity.
Host ack alone cannot call `releaseRecorded`: a matching app `presented` result
is the second leg. Omitted, wrong and duplicate copy confirmations, rejected ack
second legs and traps are mandatory discriminators.

The initial edit class is schema-identical compiled replacement. Typed-plan
candidates remain explicitly unsupported until a checked interpreter exists;
general migration remains on the roadmap. No application JavaScript or remote
fallback is introduced. A missing policy rejects admission. Mandatory promised
property kinds cannot be omitted by supplying an empty requirement set. M7
evidence is neither deployment policy nor independent kernel replay.

The opportunistic cut requires no pending call, an idle presentation binding,
latest accepted empty observer queue, no transient transaction and no active
composition. Held-none alone does not imply idle. Released network requests do
not block the cut. Any subsequent call to the active app invalidates the cut,
including a NoCommit call that may change physical-text records or sequence.

Dispositions cover every enrolled origin that is neither withdrawn nor delivered,
including released work not yet handed out. Each gets one validated candidate
rebind or visible orphan disposition. Apply these at seal, not compare-and-switch:
an orphan without handout is withdrawn; a handed-out orphan remains journaled
and can complete visibly. Ownership loss is not evidence of unknown execution.
During activation-patch wait, completion journaling continues but app calls,
payload handout and completion delivery pause. Revert is confined to this phase,
mints a fresh route and remounts old. After seal, recovery uses a checked new
offer, never a stale snapshot.

Subscription default is reseeding without reload-induced reaction, with explicit
old/new diagnostics. Empty queue does not imply `lastAttempted = lastSeen` after
starvation. Stable logical owner/slot reconstruction replaces old RawHandle keys;
reload does not silently reset the observer budget. Old-route physical captures
require explicit stale disposition; dispatch time is not physical capture time.
Bounded timeout aborts reload, not composition.

## Port evidence ledger

| Boundary | Coordinator can derive or validate | External / upstream obligation |
|---|---|---|
| Correlation | Full session, route, instance, HostEpoch, nonce and purpose equality | Actual host routes messages to the intended isolated instance |
| Command authority | Closed principal, owner/incarnation, capability and schema grants; retained bytes; fresh origins | Authenticated origin of policy and correct static payload interpreter |
| Publication | Configured bounds, full batch correlation, matching second-leg ack | App commit on complete reply copy; fixed coordinator directive frame; two copies and traps correspond to the modeled events |
| Held payload snapshot | Exact positive-call/presentation/generation/batch binding, ordered count and retained payload bounds | New internal read-only app port; complete immutable copy before enrollment; current schema1 Committed reply contains no payloads |
| Candidate admission | Exact artifact/ABI/schema bindings and required receipt-subject coverage | Trusted current policy, provenance and actual promised-property checking; M7 coverage limits remain visible |
| Checkpoint/rebuild | Header, bounds, unchanged transfer bytes, cut/watermark and disposition coverage | Non-destructive export; codec/invariant/coherence/activation/reseed correctness of actual app |
| Presentation | Binding phase, host generation and explicit ack correlation | Actual erased mirror plus fresh typed routes; factorization, no-op identity, protected-subtree proof and full placement theorem |
| Text | Routed composition state and no-composition seam | Renderer `TextConsistent`: composing `diverge.getD committed = lastReported`, admission/presentation preservation and no composing setValue |
| Readiness | Latest accepted summary and coordinator-owned absence of pending flight/binding | Real app observer queue, transient-transaction and starvation semantics; actual host idle |

Updated renderer handoff: `LakeportHost.Renderer.TextInvariant` now exposes
`prepareViewChecked old next staged stagedExact stagedConsistent generation`
and `prepareRemountChecked old next generation`, returning
`Except HostErr (ConsistentReplica E F × List Host.Op)`. The actual
`admitCapture_preserves_text` supplies staged inventory/consistency premises;
`no_setValue_composing_rebuilt` excludes composing writes in actually emitted
operations under its stated validity/compatibility/success premises. These
wrappers preserve `HostErr`; they do not prove every diff succeeds or fails only
for allocation.

The inspected owner receipt `packages/lakeport-host/evidence/text-invariant.json`
contains 35 audited subjects and has SHA-256
`5af846df507242ace27bf9bdcf34b1326e2f16ad37854a43fa23daa72d9a465d`.
Ten of its eleven listed source/dependency hashes matched this inspection;
current `Renderer/Diff.lean` differs from its pinned dependency hash. The receipt
is therefore recorded as pinned owner evidence, not a fresh receipt for the
current combined renderer closure. No upstream rebuild was run here. General T1
success/equality, Machine installation and runtime correspondence remain open.

The supplied renderer bootstrap disposition is PendingMount → AwaitRemountAck
at generation 1, presentation commit 0, held none; ack 0 is presentation-only.
Initial apply failure retires, with a new-instance attempt labeled boot retry.
The supervisor's actual bootstrap adapter is still separate, and this does not
supply schema1 pre-ack payloads or authorize a fabricated held batch.

Accepted namespace correction: the AppSlice domain/ticket epoch is distinct from
the Machine host mount/transport epoch. Replica allocation epoch must equal the
Machine host epoch. An ordinary domain reload may advance its domain epoch while
retaining the host instance, allocation frontier and transport sequence and
refreshing typed routes. Future Accepted, rebuild and command-ticket adapters
must carry that mapping explicitly; neither equal numeric values nor a generic
“reload epoch” authorize equating these fields. The coordinator's routing epoch
is separate again. Domain-only reload cannot reset host IDs, and the renderer
compatibility fix supplies no cross-code-version routing-stamp theorem.

App `INTERFACE.md` explicitly lacks Settle, Aggregate, Driver, observer
delivery and host publication. Those are dependency gates, not Boolean oracle
fields that this supervisor may treat as implemented guarantees.

Grant membership is a check against the coordinator's installed closed data. It
does not itself prove that a principal is authenticated or that the app's current
owner/ticket is live. The actual app adapter must bind owner disposal and request
admission to the installed authority and completion-delivery result. Raw model
constructors and receipt records are not a security boundary.

## Verification status

The current first-order source interface is in
`packages/lakeport-session/LakeportSession/Supervisor/{Types,Kernel}.lean`,
namespace `LakeportSession.Supervisor`:

```lean
bootstrap : Binding → Artifact → List Grant → Budget → AppCommitId →
  PresentationCommitId → Nat → Bool → Bool → Option Policy → Nat → State
peekCall : State → Token → Option Flight
step : State → Message → Result
```

The bootstrap's final inputs are generation, observer-queue-empty and host-idle
claims, optional trusted deployment policy, and observer jobs remaining. It
creates the journal and serial histories itself. It is a model constructor over
explicit bootstrap claims, not the actual PendingMount runtime adapter.

`Binding` separates session, instance, routing epoch and host epoch. `Token`
adds nonce and call purpose. `Message` includes normal input and observer drain,
correlated result/rejection/trap, presentation/remount controls, payload-copy
confirmation, original-origin completion/delivery, stamped composition and
candidate/cut/rebuild/activation controls. `Result` contains the next state,
typed diagnostic, directed actions and the finite broker instruction list for
that transition. The authoritative broker and Go directives are computed through
the frozen broker interpreter; a staged directive cannot manufacture a Go.

`peekCall` exposes the retained closed request data for the future copy bridge.
Load/rebuild call purposes deny candidate effect authority. `Publication` binds
app and presentation commits separately, along with generation, buffer, call
nonce and the exact origin list. `RebuildClaim` labels reseed mode, stable logical
owner/slot old/new baseline diagnostics and old/new jobs budgets as external
claims. Their executable bounds/equality checks are not proof of application
rebuild correctness. No state field retains a generic domain or function value.

A bounded checker pass will not itself finish the pure milestone. Remaining
proof obligations include lifecycle reservation availability (stronger than
budget preservation), call-nonce uniqueness, simultaneous call/copy exclusion,
host-ack-to-ack-flight causality, retained-copy equality with journal payload,
and remaining checkpoint/disposition and activation adequacy properties. The
current message API also leaves internal control intents explicit; an actual
Lean-owned serving driver must select internal progress and eligible origins
before the fixed bridge can be integrated without host domain logic. These are
owned pure/integration gaps, not all deferred runtime correspondence checks.

Frozen Ids/Broker/Proofs SHA-256 values match report 38. The pinned stock Lean
4.35 executable is available. The corrected bounded receipt is recorded below;
it does not establish full Milestone 1 acceptance.
Implementation uses new modules and separate `supervisor/` checker/evidence
paths. Required evidence includes actual-definition general theorems, productive
witnesses, compiled semantic mutants, diagnostic-checked negatives, exact-name
axiom audits and fail-closed source/compiler/log binding. Independent review is
commissioned by the parent after the milestone; counsel is not that review.

Development-build resource correction: early local compiles were serialized as
one Lean process but did not explicitly pin Lean's internal job count. Both
the development runner and snapshot checker now pass `-j1` and share a lock.
Earlier intermediate compiles are not described as verified single-job runs.

The first end-to-end reload witness exhausted a local 2,000,000-heartbeat
definitional-equality budget. Its exact source, diagnostic and compiler/options
record are retained under
`packages/lakeport-session/supervisor/evidence/historical/reload-witness-timeout*`.
This is a failed proof attempt, not a counterexample or runtime-liveness result.
The serving witness compiled in that attempt. A second attempt also failed and
the queued checker was deliberately stopped to avoid duplicating known failing
work; `checker-aborted-known-witness-failure.json` records that abort.
The repaired witness uses independent hand-written normal forms for each actual
reload transition, without redefining the fixtures from the expected states.
`witness-refinement.json` records exit 0 and empty diagnostics with unchanged
proof limits. The final proposition is unchanged and payload retention uses
the general trace theorem. This focused check reused source-matched task-local
dependencies; the fresh full snapshot receipt is still pending. No native proof
tactic was substituted.

Known blocker found during the first frozen checker run: `turnEnd` directly
issues the old-instance checkpoint call, bypassing `beginCall`'s quarantine
guard. A loaded candidate can survive a malformed active-app result, leaving
that active instance quarantined while phase remains loaded. The resulting
turnEnd must not target it. This counterexample requires a source repair and
reachable regression fixture before promotion; the current selected theorems
do not establish no calls to quarantined instances. The attempted bounded run
failed closed on an exact negative-diagnostic spelling mismatch; it published
no success receipt. Its sources, checker, compiler identity and partial logs
are preserved in
`supervisor/evidence/historical/known-defective-quarantine-snapshot/manifest.json`
under the session package, explicitly `known-defective-historical-unaccepted`.
`supervisor/evidence/CURRENT_STATUS.json` records that there is no current success
receipt. A bounded pass on that snapshot would not close the targeting blocker.
Lead verification matched all eight archived source/config hashes and all 32
archived log hashes. The historical manifest SHA-256 is
`09e7c153c495050d92192dff1e29f488789ab11929224ad88f638ac64453e8ef`.
This verifies preservation of the known-defective attempt, not acceptance of it.

Before promotion, the repair must cover every instance-targeting directive,
including checkpoint/import/view/activation/copy/delivery and both ack legs,
and prove no new operational directive targets a quarantined or retired instance
from a valid initialized trace. Teardown and broker-only release require separate
typed treatment; token fields must bind the actual target. The exact reachable
counterexample and a removed-guard mutant must discriminate the correction.
Quarantine cannot be erased merely to regain progress. Corrected sources require
a fresh whole-checker receipt before independent review.

The correction now classifies every directive exhaustively in `Targets.lean`:
app calls, patch and remount carry operational bindings; payload copies carry a
copy-admission binding while their bytes come from the coordinator journal.
Quarantine and retirement are separately typed fixed-host teardown requests,
never permission to call barred app code. Broker Go remains origin-only inside
the frozen kernel and becomes a correlated journal-dispatch envelope outside it.
Finalization derives append-only quarantine/retirement histories from emitted
teardown, then checks the complete proposal against those final histories. A
failed target admission replaces the whole proposal with an explicit contract
fault; it does not retain proposed state while silently deleting directives.

Parent source inspection agrees that this structure and the actual
`step_no_barred_target` token/patch/copy bindings match the requested correction.
That inspection is not acceptance. The reachable loaded-candidate → malformed
correlated `Accepted` → `turnEnd` regression, semantic removed-guard mutant and
fresh complete checker remain required. No further independent review is
commissioned before that corrected bounded receipt is ready.

The new `TargetPolicy` module states target safety over arbitrary incoming
message traces, with a bootstrap corollary; it does not assume a successful
app/renderer port contract. `step_no_barred_target` covers operational and copy
bindings in the actual final directive list against final quarantine/retirement
histories. History-retention and exact emitted-teardown delta theorems prevent
state updates from forgetting prior bars. This is logical admission safety,
not proof that a host physically isolates or frees an instance. A future bridge
must interpret teardown without calling app code and use the directive's actual
token/binding as its destination.

Focused development checks compiled the corrected target-policy module, adapted
proofs and productive witnesses. The 61-observation development corpus passed,
including ack trap/timeout withdrawal, denied first-leg retry and denied late
`Presented`. Both targeted mutants compiled: bypassing final admission failed
the central quarantine and retirement tests; removing loaded-candidate fault
cleanup, the direct `turnEnd` guard and final admission together failed
`loaded-quarantine-turnend-no-call`. Exact replacements and required failures
are recorded in `supervisor/evidence/target-mutants.json`. This is development
evidence, not the fresh whole-checker receipt or permission to promote.

### Corrected bounded receipt

The subsequent fresh whole checker passed and published
`packages/lakeport-session/supervisor/evidence/checks.json`, SHA-256
`38e9432975ec5705e674ead60a9b5670131b53a4dcc6befec471f635871d1ca8`.
It records 61 ordered observations, 9 compiled semantic mutants, 2
opposite-controlled diagnostic negatives and 145 exact-name axiom audits.
Those audits include 29 main theorem subjects plus helpers and witness subjects;
they are not 145 independent guarantees. The two target mutants failed their
required named discriminators in this fresh run as well.

Integration verification matched all 10 bound source/config hashes, all 37 log
hashes, the three frozen dependency hashes and the pinned compiler hash. The
checker records hashes of 10 baseline compiled artifacts and each mutant
artifact; those temporary artifacts were not retained for separate integration
rehashing. `supervisor/evidence/integration-verification.json` records this
verification scope. The historical known-defective snapshot remains unchanged
and unaccepted. The corrected receipt explicitly marks Milestone 1 incomplete;
remaining pure proofs, the Lean serving driver and actual port/runtime gates
listed above remain open. Independent review and promotion are pending.

Actual app/presenter adapters, checked checkpoint/mirror, policy binding,
compiled Wasm bridge and browser HMR corpus remain subsequent gated milestones.
iOS execution is deliberately pending. No historical counter is relabeled as
framework HMR, and no server is needed for this pure milestone.

## Frozen behavioral discriminators for Milestone 1

These expectations precede the supervisor mutant run. They are protocol
expectations, not an oracle computed by calling the implementation twice.

| Trace | Expected observation |
|---|---|
| Admit one input under an adequate configured grant | One call targets the active instance; no command enrollment, release or Go yet |
| Second input while its call is pending | Exact old coordinator state; no second call |
| Change any session/route/instance/HostEpoch/nonce/purpose on the result | Exact old state; original flight still pending |
| Valid ordinary capacity rejection | App contract says exact old app; coordinator clears the flight; no batch or patch; next request gets a new nonce |
| Positive result exceeds its configured command count or byte bound | Contract fault and quarantine, never ordinary exact-old capacity rejection |
| Valid committed result containing two commands | Two fresh origins with indices 0 and 1, exact schema/body bytes, no release until ack second leg |
| Another result reuses the same command-bearing presentation identity | No idempotent enrollment silently discards new work |
| Wrong host generation; duplicate host acknowledgment while the ack call is pending or after completion | No release and no new authorized ack call |
| Matching host acknowledgment | One app ack call; broker still unreleased |
| App ack capacity rejection followed by a fresh matching ack | Binding and bytes survive; next call nonce differs; successful presented releases exact batch once |
| Presented with wrong commit, purpose or count | No release; contract fault for a correlated malformed positive result |
| Ack when all command capacity is reserved | Ack needs no additional command grant and can release the already reserved batch |
| NoCommit without operations | No invented app commit or command-bearing presentation; accepted physical observation remains an external port claim |
| NoCommit correction or presentation-only remount | Requires its own generation-correlated ack even with no held commands |
| Request payload copy, then omit confirmation | No Go, no handout |
| Wrong copy nonce, payload, origin or binding | Exact old copying state; no Go |
| Matching copy confirmation then duplicate confirmation | First yields one correlated Go; duplicate cannot yield another |
| Copy failure before handout | No handout; future copy gets a fresh nonce |
| Trap or missing delivery after Go | Visible uncertainty; original origin stays ineligible, never resend |
| Completion with wrong response schema or excessive bytes | No accepted completion; explicit uncertainty/diagnostic as specified, no renewed eligibility |
| Accepted completion then accepted app delivery | Exact original origin maps to the returned AppCommitId; no remint under current route |
| Offer without policy or with missing/duplicate required subjects | No candidate activation |
| Typed-plan offer | Explicit unsupported disposition, old app retained |
| Candidate initializer attempts effects or traps | No effect authority or old-app quarantine merely because candidate failed |
| Loaded candidate → admitted active input → correlated malformed `Accepted` → `turnEnd` | Active instance remains quarantined, candidate is retired, and no checkpoint or other operational/copy directive targets either barred instance |
| Active-call timeout with loaded candidate | Same isolation/cleanup policy as a trap; late result cannot revive the flight |
| Candidate load/rebuild timeout | Candidate is quarantined and retired; old instance remains available if otherwise ready |
| Rollback after candidate fault before seal | Fresh route remounts only the live old instance; candidate remains barred |
| First or second ack leg after active quarantine | No operational call or release is admitted through the barred instance |
| Observer queue empty but awaiting-remount, or composition active | No cut |
| Released request never completes | Does not alone prevent a valid cut |
| Serving app called after checkpoint cut, including NoCommit | Old cut becomes unusable; no activation against stale checkpoint |
| Checkpoint wrong header, changed bytes or excessive size | No candidate validation/activation |
| Omit or duplicate one open-origin disposition | No activation |
| Release-recorded but not handed-out origin at cut | Included in disposition domain |
| Candidate rebuild returns any command | No activation or dispatch |
| Repeat activation for one cut/candidate | At most one successful switch; route never decreases |
| Completion arrives during active-pending-patch | Journal may retain completion; no app delivery, copy or Go |
| Patch fails before seal | No orphan withdrawal was prematurely applied; old instance remounts under a fresh route and input stays blocked until ack |
| Successful seal with a handed-out orphan | Origin and payload survive; orphan remains visible; ownership alone does not add unknown execution |
| Recovery requested after seal | No stale-snapshot rollback path |

Correspondence tests for DOM identity, text, focus, selection, scroll, changed
handler code and real browser traps remain Milestone 3, not this pure corpus.

## Bounded target-safety acceptance and next pure work

Parent accepted only corrected bounded TARGET-SAFETY after independent report
52. Full Milestone 1 remains incomplete. Before resuming edits, the reviewed
source/config, original receipt, report52 and all 192 review inventory files
(including retained baseline and mutant artifacts) were copied into
`packages/lakeport-session/supervisor/evidence/checkpoints/target-safety-report52/`.
All review file sizes/hashes and original source bindings matched. The checkpoint
manifest covers 205 files and has SHA-256
`4d455a129cd479c4ac8162e02f703ff2f0cb239981b76680ae5f8a46924dc5ad`.
This acceptance is tied to that checkpoint, not future working-source changes.
Report52's retained regenerated artifacts close the earlier separate-artifact
rehashing limitation for the accepted snapshot; all match original receipt hashes.

Next work proceeds serially: call minting and acknowledgement causality, unique
call nonces and call/copy exclusion, reservation availability, retained Copy
payload equality, activation adequacy, then Lean-owned internal progress.
`remountBarrier → awaiting.isSome` is not an unconditional invariant: an ack
trap can clear the binding while leaving a quarantined instance and barrier.
Any such invariant must be qualified by live authority. Every subsequent Lean
invocation uses `-j1` under `/dev/shm/lakeport-pure-compile.lock`, shared with the
parent's memo–App and discovery work. No additional reviewer is commissioned
for these changes before the next complete milestone.

### First post-review proof checkpoint (development only)

`CallProgress.lean` defines `Calls.Progress old next`: every retained final
Flight has either the prior Flight's full token or nonce `old.nextNonce` with
`next.nextNonce = old.nextNonce + 1`. The actual `prepare_progress` and
`step_progress` theorems compiled in the focused development run, including
target-admission fault replacement. The source-bound development record is
`supervisor/evidence/stage1-call-progress.json`; this is not a fresh complete
milestone receipt. A broad proof attempt hit the default 200,000-heartbeat limit;
its source/log are preserved under `stage1-attempts/prepare-progress-200k`.
Explicit Message-branch helpers compiled at the same limit. Emitted app-call
shape/uniqueness and host-ack causality remain separate obligations; activation
can create a pending patch token without issuing an app call.

Two later driver boundaries were raised with the parent before implementation:
observer draining requires an explicit deployment-selected grant/bounds rather
than a host-selected grant or implicit mixed-capability support; automatic
second-leg ack retry requires retained correlated host-ack evidence rather than
asking the fixed host to decide protocol retries. The current API's retry
fixture explicitly supplies another hostAck and is not an implemented internal
driver. Also, switch-relative unknown-list equality cannot simply be assumed
when uncertainty may be journaled during activePendingPatch; the pending
adequacy disposition must preserve those admitted facts on revert.

### Neutral producer publication qualification (reports58/59)

The parent-confirmed future producer boundary distinguishes an installed App
report from outer `NotDelivered`. Actual `App.applyHost old false decision`
still consumes a domain-rejected decision and returns its sanitized diagnostic;
it is therefore not a universal full-report specification for failed reply
encoding/copy. Installed replies must correspond to `applyHost old true`
including disposition, consumption, state, commands and readiness. Unpublished
attempts retain old aggregate, issue no commands and consume no protocol input.
The prepared-proposal false-host theorem remains a narrower corollary. This
corrects the future port ledger only; no current Supervisor transition changes
or implemented producer correspondence are claimed.

Reports58/59 also keep accepted admin/skipped proposals as real App commits,
explicit halted readiness, current-state route decoding and closed Term command
checking. Byte codec, grant/count/byte bounds, held snapshot correspondence and
App/presentation commit offset remain future integration gates. Parent agrees
that Lean-owned ack retry must retain admitted evidence with exact token,
binding and epoch scope, including remount; normal app rejection must remain
distinct from quarantine and late reply. Current stage1 theorems concern the
existing Message API, not that future retry mechanism.

### Internal-driver counsel: proposals pending parent disposition

The additional Fable design counsel was read-only, with no implementation or
acceptance claim. It confirmed the actual checkpoint-rejection dead state
(`phase = cut`, no flight), faulted pending-activation state requiring revert,
external-grant selection on input as well as observer drain, and duplicate
first-leg acknowledgments currently serving as second-leg retries. Existing
bounded acceptance remains tied to report52; these are future driver obligations.

The proposed closed deployment profile names input and observer grants plus
bounded drain/ack policies. It must be admitted against available grants,
swapped at activation and restored at revert. The one-grant-per-call contract
must remain explicit. A zero-authority grant for control calls avoids requiring
an arbitrary grants.head merely to acknowledge or export a checkpoint.

Proposed ack evidence retains the exact Publication and admitted host source,
scoped by token/binding/epoch. Normal app rejection keeps that evidence and a
one-shot token-scoped backoff; a correlated resume may permit a fresh second-leg
nonce. Duplicate first legs are stale. Attempts exhaustion parks visibly;
trap/timeout/malformed replies quarantine. Success, new publication, remount
repair and route changes invalidate old evidence. The actual resume emitter is
an unimplemented port: current rejected messages contain no capacity reason or
resource-release proof. No host-side protocol retry is implied.

The strongest proposed pause frame fixes budget, table, released, handedOut,
withdrawn and deliveries while allowing completion and unknown prefixes to grow.
It requires a reachable paused invariant, not arbitrary State constructors.
Revert preserves the immediate pre-revert broker. A concrete future witness is:
handed-not-completed origin → reload/activate → admitted dispatchUnknown → revert;
the newly journaled unknown must survive. Oversized completion may also add
unknown during pause. Switch-relative unknown equality would erase world facts.

Astra did not adopt counsel's unconditional internal_settles assertion: abandoning
a cut can expose an immediately deliverable completion, so the next selection
need not stop. Similarly internal-step/external-message counts require an exact
invocation and bootstrap convention. Proposed driver progression must instead
state one actual transition per advance, explicit continue/wait/park outcomes
and a checked finite cleanup measure without claiming unconditional liveness.
Candidate retention on pre-cut delivery, automatic seam activation, observer
budget exhaustion policy and these driver signatures were sent to parent for
disposition. Current API proofs proceed independently; no driver code follows
from these proposals alone.

### Parent disposition of driver counsel

Parent adopts the following design for implementation only after the staged
pure-proof checkpoint is accepted and preserved alongside accepted report52:

- Deployment Profile selects input and observer grants/bounds, validates
  membership, and is snapshotted/swapped/restored with the candidate. The host
  selects no grant. Control calls require genuinely zero-command authority
  (`maxCommands = 0`) and validation that no effects are issued; a numerically
  zero capability is not inherently harmless.
- Exact Publication/source-ack evidence supports Lean-owned second-leg retries.
  Duplicate first legs reject stale. Token-and-binding-scoped backoff/resume is
  consumed once; attempts are bounded and exhaustion parks. Trap, timeout and
  malformed positive replies quarantine without automatic redispatch. Resume
  remains a named external readiness observation until a real capacity port.
- Revert preserves the immediate pre-revert broker. During pause, completion
  and unknown facts may append while the structural journal frame is fixed.
  Cleanup and revert are internal decisions. Delivery uses invalidateCut just
  like input/drain: offered/loaded candidate survives, an actual cut does not.
  Activation proceeds automatically at a valid seam.
- Advance performs one transition with explicit continue/wait/park. Finite
  cleanup is proved for its exact class; unconditional internal_settles,
  internal≤external and observation-free liveness are not claimed.

Actual App halted readiness is distinct from jobsLeft=0 starvation. The frozen
App can pop queued work at zero job budget, shrinking its queue; acceptExternal
may subsequently hold even with starved observers. A separate driver scheduling
budget may park visibly, but cannot silently override this semantic or claim
the queue drained. The current proof stage retains the current API; none of the
adopted type/kernel changes is implemented by this disposition alone.

Parent additionally adopts pre-Go copy backoff for the future driver. copyFailed
retains scoped origin/failed-copy-token evidence and parks; the same eligible
origin cannot be reselected until a matching binding+origin+nonce readiness
resume is consumed once. A resumed attempt mints a fresh copy nonce. Disposal,
route change and withdrawal invalidate the retry evidence; handout/Go can never
be replayed and admitted uncertainty remains journaled. Profile validation must
reject maxAckAttempts=0 and any configured automatic-copy-attempt budget of zero
with an explicit positive-budget check. Nat subtraction cannot justify an
unconditional first attempt. These are design dispositions only, not changes to
the current API or its ongoing stage1 proof acceptance.

### Stage1 theory ready for full evidence checks

Focused compilation now covers actual emitted-call shape/token binding and
fresh frontier, arbitrary-trace call-nonce uniqueness, bootstrap call/copy
exclusion, admitted ack-origin/publication continuity, and live remount health
through authoritative finalization. `Calls.bootstrap_newly_released_host_ack`
in `ReleaseCausality.lean` combines these with actual broker release provenance:
a newly released origin requires an earlier admitted hostAck of the exact
Publication and the current matching Presented presentation/count/batch member.
Rollback remounted acknowledgments have empty origins and cannot release a
command. Host acknowledgment remains an external physical-presentation claim.

These focused results are not stage acceptance: selected exact audits, new
behavioral discriminators/semantic mutants and a fresh retained-artifact whole
check remain pending. Integration rehashed Types, Kernel, Targets, TargetPolicy
and existing Supervisor Proofs against the report52 accepted-source checkpoint;
all remain byte-identical. The earlier discriminator wording now explicitly
scopes duplicate hostAck rejection to a pending ack flight or completed
publication. The existing API intentionally uses a repeated hostAck after a
normal second-leg rejection; the adopted future evidence/resume driver will
replace that retry mechanism, after stage acceptance.

### Stage1 source-bound receipt, awaiting parent disposition

The fresh serial whole checker passed with 67 ordered model observations,
172 exact audit subjects (the prior 145 plus 18 stage1 guarantee subjects and
9 selected helpers), 12 compiled semantic mutants with required named failures,
2 opposite-controlled diagnostic negatives and parser canaries. Receipt
`supervisor/evidence/checks.json` SHA-256 is
`804d04c03dd931dd2a07607ae4fa9f951211fc7a8355cc42fb89d27a251305fc`.
The retained checkpoint is
`supervisor/evidence/checkpoints/stage1-calls-ack-causality/51bbe0bf3887411e-1794300156544540563/manifest.json`,
SHA-256 `4467495e3a0309afc3a6f7d05f7ef40b12dd33a2e045936b1265310374d4d1e1`.

Integration rehashed all 115 retained inventory files, 19 current source/config
bindings, 47 logs, 26 baseline/mutant compiled artifacts, frozen dependencies and
the compiler: zero mismatches. All three new mutations failed their required
cases: removing call/copy exclusion; reusing the call-token frontier; removing
remount-token correlation. The receipt retains original and mutant source,
actual compiled artifacts, selected statements and axiom closures. Verification
is recorded separately in `supervisor/evidence/stage1-integration-verification.json`;
this does not alter the immutable checkpoint manifest.

The new proved scope is actual pending-token progress, emitted app-call shape
and token binding, arbitrary-trace emitted call-nonce uniqueness, reachable
call/copy exclusion, admitted host-ack provenance with exact publication
continuity, live-qualified remount health, and composed newly-released-origin
causality through both protocol legs. It is not physical presentation/ABI
correspondence or general nonce uniqueness for every reused correlation
reference. Report52's bounded acceptance remains pinned to its older checkpoint.
This new stage awaits parent acceptance; source is held stable before adopted
type/kernel driver changes. Reservation availability, Copy=lookup, remaining
activation adequacy, Lean internal driver and actual adapters/runtime remain open.

## Parent Stage1 acceptance: reports73/78

Read both reports in full. Parent accepts the bounded pure Stage1 checkpoint,
not full M1 or physical host truth. Before resuming edits, source/artifact and
review evidence were preserved under
`supervisor/evidence/checkpoints/accepted-stage1-report78/manifest.json`, SHA-256
`f1fe969b97f477305a3019236de04cdacc3ce0e922eb4fd6c3898d8bfbc2932f`.
Its 285 files include the 115 owner-checkpoint files plus manifest, all 163
review-inventory files plus inventory, parent acceptance/bindings and full
reports73/78. Current 19 source/config bindings, both inventories and parent
acceptance bindings matched before copying; copied entries also matched.

The review independently reproduced byte-identical baseline artifacts and
source-bound Stage1 evidence, with 34 additional cases and a kernel-checked
corollary giving the literal prior hostAck position in the message trace.
The nine older mutants were rebound to report52, not rerun. No acceptance is
transferred to later changed Kernel bytes or theorem statements merely because
their names are unchanged.

The low alternate rollback path is accurately accepted historical behavior:
plain exact hostAck may currently mint the empty-origin rollback ack call.
The future internal driver must require dedicated correlated remounted evidence
for this barrier. Preserve that old witness; on changed bytes add an exact-old
plain-hostAck rejection and productive remounted/retry cases, explicitly record
the evidence source, and recheck Stage1. This is not a retroactive claim about
the accepted current transition.

Serial work now resumes on reservation availability, Copy=lookup/payload and
activation adequacy before the counseled driver delta. Revert must preserve the
immediate pre-revert broker, including admitted uncertainty/completions appended
while paused. Shared compile locking and -j1 remain required. No additional
reviewer/fanout or upstream/Session2/schema1/glue edit is introduced.

### Stage2 reservation foundation (development)

`Supervisor/BrokerLifecycle.lean` now has focused compiled preservation through
all seven frozen Broker operations, `lifecycle_step`, `lifecycle_run`, and
`bootstrap_lifecycle` via the actual supervisor journal embedding. It uses six
nonduplicating origin lists: table, released, handedOut++withdrawn, unknown,
completions and deliveries, with executable-operation-derived subset relations.
Unknown and completion may coexist. The combined handout/withdrawal list encodes
their mutual exclusion. Source/artifact/log attempts are retained under stage2
evidence; this is not a complete reservation receipt or new acceptance.

Next, a legal fresh action supplies an origin present in the table but absent
from its target list. That yields target.length+1≤table.length and hence the
needed record slot, rather than assuming a coarse total bound creates slack.
Owned/table correspondence, per-origin byte bounds and the surviving domain
Flight reservation still need integration. Availability is conditional on an
actually admitted configured reservation; a new app call can still fail its
preflight exactly old. It does not promise every future input or delivery call
will be admitted at an exhausted session budget.

The byte foundation uses `ByteCredit owners broker`: retained payload bytes plus
the unused command and completion allowances are bounded by the owners' total
lifetime allowance. Focused compiled `byte_credit_enroll_append` and
`byte_credit_completion_append` show that a bounded payload replaces only its
own allowance, using unique owner ids and actual lookup absence. The internal
`resource_plan_no_limit` proves absence of `resourceLimit` for the frozen broker
step from `ResourcePlan` and `GrantAdmission`; it does not rule out other errors.
These predicates are induction machinery, not trusted port assertions. The
supervisor theorem must still derive them from bootstrap, actual admission and
pending-call reservations. Focused `resource_plan_step`, `resource_plan_run` and
`resource_plan_trace_no_limit` now compile. The selected `SupervisorReserve s`
invariant adds actual owner/table correspondence, the literal configured
domain-purpose reservation (zero for control calls), and owned-plus-pending
bounds for all three budgets. The converse owner-to-table inclusion prevents
fresh table origins from colliding with phantom owners permitted by a virtual
preflight plan. This supervisor lift is in progress; no complete Stage2 checker
receipt or acceptance is claimed.

`JournalEmbedding.lean` has focused compiled correspondence for all 29 message
constructors and the final target-admission path: each helper's proposed broker
equals the frozen interpreter run over its emitted actions. The reservation
definition, exact `reserved` fold identity and bootstrap seed also compile.
Preservation through Accepted's checked batch and through arbitrary subsequent
messages remains open. Focused attempts now receive unique archive directories;
their latest receipt becomes pending before preflight, so a failed identity
check cannot leave a stale current pass. These tooling changes do not alter the
accepted78 checkpoint or promote focused proof development to a full receipt.

Reservation availability must distinguish broker capacity from the current
supervisor error taxonomy. `completion` maps any failed `publishActions` to
`restartNeeded`: a conflicting duplicate can fail with frozen `conflict`, and
an oversized completion after a stored completion attempts `markUnknown`, which
fails with `wrongPhase` because the known completion wins. Neither implies
resource exhaustion. The theorem excludes frozen `resourceLimit` under derived
reservation and checked bounds; productive publication also needs the actual
operation's semantic eligibility. It must not assert absence of supervisor
`restartNeeded` for every arbitrary message. This existing behavior was flagged
to parent; no kernel change is part of the current proof stage.

The focused `OwnerBatch.lean` checkpoint proves `virtual_batch_plan`,
`accepted_batch_plan` and `accepted_batch_no_limit` for the actual indexed
enrollment list plus optional delivery action. `commandsOK` supplies configured
count and per-command bounds; table freshness and actual owner registration
exclude collisions. `reserve_begin` separately preserves `SupervisorReserve`
using the actual capacity guard. Focused `pending_grant_headroom` now derives
`GrantHeadroom` from the actual stored pending reservation, and
`reserve_accepted_outcome` preserves the invariant for the model's positive
Accepted branch. There is no extra port-capacity premise. Full
`reserve_accepted : SupervisorReserve s → SupervisorReserve (acceptReply s a).state`
now compiles for arbitrary replies, including NoCommit, rejection and fault
branches, alongside `reserve_fault`. `step_supervisor_reserve`,
`trace_supervisor_reserve` and `bootstrap_trace_reserve` now compile through
actual proposal finalization and journal installation for arbitrary incoming
messages. The bootstrap theorem takes no port-contract or capacity premise.
`bootstrap_usage_and_pending` derives actual journal usage plus pending
reservation bounds for all three resources. Public
`bootstrap_accepted_attempt_no_resource` now covers the attempted enrollment
and delivery list before publication success, using reachable pending Flight
and actual command/freshness guards without an extra capacity premise.
`bootstrap_existing_lifecycle_no_resource` and `bootstrap_completion_no_resource`
cover existing lifecycle records and owner-bounded completion bytes.
`failed_publication_is_semantic` separates remaining absent/conflict/wrong-phase
failure from resource exhaustion. Boundary/error-taxonomy fixtures, audits and
mutants remain pending. These are focused compiled checkpoints only, not
concrete app reply-copy conformance or a full Stage2 checker receipt.

`CopyInvariant.lean` now has focused compiled `bootstrap_copy_matches`:
after any incoming trace from bootstrap, each retained `Copy` has exactly the
payload returned by the broker lookup for its origin. The proof derives that
copies are inherited in full or created by an actual `requestCopy` peek, then
uses actual-step payload retention. It has no port-contract premise.
`bootstrap_go_payload` also compiles: each actual emitted supervisor Go
envelope is tied to an exact retained `.copied` message, origin, copy nonce,
current binding and broker lookup payload. Physical copying and the future
failed-copy readiness/backoff protocol are separate obligations. Activation
adequacy is next, including reachable validation/disposition provenance and a
reachable paused-state invariant, not just immediate CAS guard extraction.

Activation foundations now compile: `step_checkpoint_bytes` at the actual
authoritative step, immediate pre-revert full broker equality on successful
revert, and `bootstrap_trace_cut_identity` over arbitrary messages. The latter
derives preactivation old binding/artifact/grants and each retained cut's exact
old-binding/candidate correlation. `bootstrap_trace_local_paused` now compiles
through the actual final step: correlated candidate/cut/binding, candidate
artifact/grants, no copy/awaiting/remount barrier, and only a current-binding
rebuild flight if one remains. Quarantine may clear that flight; host-idle,
composition and readiness observations are not frozen.
`bootstrap_paused_trace_frame` now compiles for a bootstrap prefix followed by
an actual contiguous paused interval: structural journal fields are fixed,
while completions and unknown facts may append. `paused_revert_broker` preserves
the entire immediately preceding broker, including rejected and authority-fault
branches under reachable paused health. `paused_rejected_broker` and
`paused_trapped_broker` now provide the same immediate broker preservation for
all negative-response tokens and trap/timeout tokens and failures.
`bootstrap_validated_origin` now compiles: each reachable validated/paused
retained reload equals the full result of an actual earlier successful validate
step at a precise trace position. This binds candidate/cut/checkpoint, old
ownership, dispositions, buffer and rebuild claim.
`bootstrap_validated_admission_origin` additionally compiles with that event's
checkpointed source phase, actual successful step, executable policy/disposition
checks, empty rebuild commands, reseed and equal old/new observer budgets.
`bootstrap_validated_domain` now separately compiles `dispositionsOK` against
the current open origins, owners and candidate in reachable validated/paused
states. It uses actual transition frames, not just the historical boolean.
`bootstrap_current_dispositions` now explicitly derives exact cardinality, one
disposition occurrence per current open origin, no extras, and candidate/retained
owner grant membership for every rebind, using reachable open-origin uniqueness.
It makes no restored-delivery claim after a historical orphan.
Historical admitted checkpoint lineage and remaining activation/cut/seal
projections are pending. Policy checks
are established at the admitted source; current-policy wording requires a
separate immutability result. Receipt truth remains an external port claim.

`bootstrap_activation_admission` now compiles with the actual cut
binding/watermark/open-set and seam checks, fresh CAS key, current disposition
coverage and historical validation event. Successful activation publishes the
candidate binding at route+1, advances the nonce frontier, appends one CAS key,
enters `activePendingPatch` and preserves the broker. Bootstrap CAS history is
proved unique. Ordinary-call cut invalidation, stronger all-old-call exclusion,
historical checkpoint lineage and seal provenance remain separate pending
items; the cut-defining checkpoint export is explicitly exempt from later-call
exclusion. `ordinary_call_invalidates_cut` now compiles for successful input,
observer drain and delivery requests outside offered/loaded phase: reload is
removed immediately, with no dependency on a later AppCommit or NoCommit.
This three-request theorem is not the stronger all-old-instance-call claim.
`bootstrap_has_checkpoint` now derives checkpoint presence in checkpointed,
validated and paused states. `bootstrap_validation_checkpoint_order` binds an
actual successful checkpoint event strictly before admitted validation, with
the exact retained Checkpoint (including bytes/header) and candidate/cut/old
ownership key. `bootstrap_activation_ordered_admission` combines that history
with actual activation guards and current disposition coverage. Decoder
correctness and export non-destructiveness remain external obligations.

The base `SealProvenance` checkpoint compiles: successful seal emits exactly
`orphanActions`, each an explicit-orphan, unhanded withdrawal. Its broker frame
preserves table/payloads, released, handedOut, unknown, completions, deliveries
and budget; only withdrawn may append. This focused, unaccepted pass is retained
in `supervisor/evidence/stage2-attempts/SealProvenance/ad60b342373f837c5d378eb8d9c99b8188980833f3f34c39184f7940b0f989e0-1794318563713332068-1220453/`,
with receipt SHA `c3269090959379ccfdf7d363c3fb48ca1c11da10e59a1e1669a8475e9a3226f4`.
Source, artifact and empty compile-log hashes were rechecked. Subsequent seal
refinements have separate attempts; this pass does not attest evolving current
source. A subsequent focused pass, receipt
`ea15ee2f508749efb26cbe163ddcedd8c20a96b1ebc4ceb402ec015c02a889f6`
(SealProvenance source `4d86bd6a62f1295f46ac13a3c4de071408dda208d120c26fbf3c4151b30e43e8`),
adds actual withdrawal of every selected unhanded orphan, appended visible
dispositions and exact lookup preservation. Source/artifact/empty-log bindings
were rechecked. Stronger post-cut control-call exclusion and fresh whole-stage
validation remain pending.

Activation source-scope question sent to parent: `activationAck` appends
dispositions, while `requestDelivery` rejects any historically orphaned origin.
A later offer's `dispositionsOK` can nevertheless admit rebind metadata for that
same open, handed-out origin. Consequently, validated rebind metadata alone does
not establish restored delivery after a prior orphan. Permanent orphaning versus
explicit later adoption requires a future disposition; no current kernel edit
or deliverability claim is made. An exact multi-reload witness remains to be
checked at the validation checkpoint.

### Required future retry theorem delta

The accepted Stage1 HostAckTrace states that an earlier hostAck minted the same
pending token later consumed by Presented. Retained-evidence retry changes that
literal statement: source hostAck mints t0, normal rejection clears it, and a
scoped resume/internal second leg mints fresh t1. A successful Presented t1 must
therefore be proved through original admitted source-ack → validated retry
lineage → current token, retaining the exact Publication, binding/epoch and
source leg. The old same-token statement stays historical or a suitably scoped
no-retry corollary; it cannot be silently claimed for new driver bytes.
step_ack_progress also needs an explicit evidence-mint case. This consequence
of the adopted driver design was sent to parent for the reviewed transition
and theorem delta. No current Kernel or Stage1 statement is changed by this note.

A further driver-design question was sent to parent before type freeze: a
single global `Option Token` backoff may lose an earlier intent if input can
continue. For example, delivery rejects and records a backoff; new input then
produces a presentation whose second leg also rejects. Overwriting the global
slot with the ack token can allow delivery to retry without its own readiness
resume after the ack completes. Parent report93 resolves this proposed-driver
issue following Fable counsel: four independent closed optional slots, without
globally blocking otherwise eligible old-app input. Driver Types/Kernel edits
remain held until pure Stage2 acceptance and preservation.

The same question includes out-of-order completions: after a later origin's
delivery rejects, an earlier origin may become the first eligible delivery.
If its rejection overwrites one per-kind delivery slot, the later origin's
backoff is lost. Report93 adopts explicit class serialization and
completion-arrival order: any occupied delivery slot bars a different origin,
ready retries only its retained origin, and waiting/exhausted blocks that class
while other eligible input/copy work remains independent. Direct
`requestDelivery` must not bypass this rule. The later-origin rejection →
earlier-origin completion → different-origin attempt discriminator is required.
Skip-ahead needs separate review of an origin-scoped collection; completion
append order alone is not a general head-stability proof.

Another current-port scope question was sent to parent: rollback revert emits
`.remount t` and stores `remountToken`, but leaves `flight = none`. Existing
`.trapped`/`.rejected` correlate only against Flight; `.presentationFailed` cannot
start a repair call through the rollback barrier. The first rollback remount's
failure leg therefore needs an explicit correlation/recovery disposition before
runtime use. An exact reachable discriminator is requested; this is presently
source inference, separate from the accepted remounted → ack-trap behavior.
No current kernel edit or expanded acceptance is claimed.

### Stage2 frozen bounded result awaiting parent review

The fresh whole campaign passed with 92 model observations (67 retained plus
25 new), 205 exact-name axiom audits, 20 compiled semantic mutants, 16 parser
canaries and two diagnostic negatives. The selected new subjects comprise 30
guarantees and three kernel witnesses; exact signatures are retained in
`logs/theorem-statements.log`. Reservation availability, Copy/lookup/Go payload,
ordered checkpoint/validation/activation, pause/recovery, seal and whole-message
post-cut old-instance call exclusion are included. The cut-defining checkpoint
export is explicitly excluded from the later-call exclusion statement.

The frozen checkpoint is
`supervisor/evidence/checkpoints/stage2-reservation-copy-activation/4701696c1659f088-1794324388019945727/`.
Receipt SHA: `72b9257a108ce41e131907ce9facd2b9e0af3bc7777d487f5976bf0416e89a90`.
Manifest SHA: `8be1e70d06a1070aacbed5db290bc71ee7a6dc78cf274270bbe92e602996e0f1`.
Integration rehashed all 244 inventory files and 48 current source/tooling
bindings with zero mismatch, recorded in
`supervisor/evidence/stage2-integration-bindings.json`. This verification is
not independent review or parent acceptance. Earlier failed whole campaigns
remain retained; no failure is relabeled as success.

The receipt explicitly retains three known model gaps: semantic completion
failure may report restartNeeded despite spare capacity; a historical orphan
still blocks delivery after later admitted rebind; and first rollback-remount
failure is stale while later success remains admitted. These are not runtime
guarantees. Driver Types/Kernel edits remain held until Stage2 acceptance and
preservation. The checker exited and released the shared compile lock; no next
supervisor compile was started, allowing queued owners their turn. Full M1 and
adapter/runtime conformance remain incomplete.

Owner handoff is complete and all 48 receipt-bound source/config files remain
frozen for parent-commissioned independent review. Parent's separate binding-only
inspection is recorded at
`experiments/supervisor-stage2-parent/initial-bindings.json`, SHA
`175a530091aeccb525fa673b19aba185911c954f94b6d8f9d3453d461ca73836`.
It reports zero mismatches and no unexpected axiom closures, not acceptance.
`CURRENT_STATUS.json` now points to the terminal bounded receipt and records
both holds: no driver changes before Stage2 acceptance/preservation, and no new
supervisor compile batch until the queued Session2/authoring repairs settle.

### Post-report100 driver proposal — awaiting parent disposition

Accepted Stage2 owner/review/source/artifact/report evidence is preserved in
`supervisor/evidence/checkpoints/accepted-stage2-report100/manifest.json`, SHA
`c75e85890efe14f49ed0b49b72eb8bd0e0c66afe1531bf8f74fc617b76763685`
(518 files). Focused Fable design counsel, task ending
`26490ffd-8848-4dd2-9d0e-e06f1449bf16`, was read-only, not another acceptance
review. The following is a concrete proposal, not an approved type freeze.
No receipt-bound source has changed.

Proposed closed additions, alongside report93's four ordinary retry slots:

```lean
inductive RemountFailure where
  | refused | trap | timeout | applyFailed
inductive RemountLeg where
  | none | issued | refused | evidenced | failed
-- State.remountLeg : RemountLeg
-- External.remountFailed : Token → RemountFailure → External
-- firstLeg : State → Token → Bool
-- nextInternal : State → Except Stop Internal
-- advance : State → AdvanceResult  -- one transition, continue/wait/park
```

`firstLeg` checks exact retained remount token, full current Binding (including
session/instance/route/hostEpoch), remount purpose, live authority, rollback
barrier, and issued leg. Revert mints its existing fresh token and sets issued.
A correlated `remounted` consumes issued to evidenced, installs exact Publication
and remounted-source evidence, and permits the zero-command second-leg ack.
Duplicate first legs cannot mint another ack, including after ack rejection.
Plain hostAck and presentationFailed under the rollback barrier reject stale,
exact-old. Legacy rejected/trapped messages carrying a first-leg remount token
remain stale: the future adapter must use the dedicated remountFailed reply.

A correlated refused reply changes only the leg to refused: no quarantine,
broker action or authority directive. It parks this session's service until
session restart; no readiness resume or automatic remount reissue is proposed.
This consumes a reply in coordinator state while preserving the app's committed
aggregate under the named precommit-refusal port contract. It must not be called
an exact-old *coordinator* transition. Trap/timeout/applyFailed instead consume
the leg to failed and apply the existing authority fault/quarantine rule; all
later remounted/failure replies for that leg are stale. Presented success clears
the barrier and leg; a second-leg trap keeps terminal evidence inert under
quarantine and is never retried. These first-leg states are a separate cleanup
protocol, not a fifth ordinary retry slot. Any later bounded remount retry needs
its own parent disposition, fresh nonce/publication and positive attempt bound.

| Remount point | State ownership and admission | Unimplemented port obligation |
|---|---|---|
| Revert / directive | Lean retains old app identity, mints fresh route/token and empty-origin Publication; broker is immediate-pre-revert exact | Bridge targets only the directed old instance |
| Old-app prepare and complete reply copy | App owns candidate and committed aggregates; normal refusal must preserve committed aggregate | Preflight and complete-copy commit discipline, checked view/remount adapter |
| Patch buffer and physical application | Bridge owns copied buffer and applies directed ops; no command payload handout occurs | Fixed directive/buffer capacity, full copy before use, classification of partial application |
| First-leg report | Lean validates exact outstanding token/leg; empty origins reserve zero broker lifecycle growth | remounted means applied; refused means no app commit and no host ops; timeout source and execution termination |
| Second-leg ack | Lean uses retained source evidence and genuine zero-command control authority; matching app Presented count zero clears barrier | Fixed reply-copy capacity and actual presenter correspondence |

Zero broker command reservation is not a proof of app/renderer allocation or
reply-buffer availability. A timeout does **not** establish abandonment or stop
late physical writes: the future bridge must terminate/isolate outstanding work
before restart/reuse. Until that port exists, the model only revokes subsequent
authority and rejects late reports. No hostEpoch change is proposed here; domain,
host mount and coordinator route epochs remain separate, with renderer/M6
correspondence open.

For historical orphans, propose permanent orphaning from successful seal.
Strengthen the rebind arm of dispositionsOK by
`!s.dispositions.contains (.orphan id)`. A later rebind of that sealed orphan
rejects validation denied/exact-old; a handed-out open orphan must be restated
as orphan. Unhanded withdrawn origins remain outside the open domain. No journal,
payload, OriginId, completion/unknown admission or delivery filter changes.
Validated-then-reverted orphaning is not permanent because disposition application
stays at seal. Explicit adoption remains a future distinct disposition/migration
protocol with exact receiving-ticket and policy authority; rebind cannot revive.
The numeric Grant.lifetime field is not itself proof of capability revocation,
and absence of a receiving ticket in opaque checkpoint bytes is not established
by the current kernel. Permanence is the proposed policy, not such a theorem.

Optional pure diagnostics can expose a closed orphanRebind issue plus the
existing missing/duplicate/extra/grant/owner failures. If an issues-empty iff
admitted theorem is included, its validator must cover **every** actual admission
condition; an incomplete diagnostic helper must not be advertised as equivalent.

Required theorem delta on actual new definitions:

- First-leg outcome uniqueness, terminal late-report exact-old, refusal field
  frame, indeterminate authority fault, and barrier clearance through exact
  remounted evidence. Reachable issued/refused has no Flight/Copy/ordinary retry
  slots; no such invariant is assumed for arbitrary raw state constructors.
- Fresh mint uniqueness covers remount, app-call and copy mint events, excluding
  reused references to the same token. Preserve target safety and one-flight /
  copy exclusion. No claim that a flying slot differs from its own Flight.
- Replace accepted same-token hostAck causality by admitted source-ack evidence
  plus rejection/resume/fresh-token lineage; retain historical theorem and
  recheck bounded Stage1/Stage2 guarantees on changed sources.
- Keep report93 per-kind and cross-kind slot frames, issued-attempt bounds,
  one-shot resume, full key correlation, exact invalidation and delivery-class
  serialization. Candidate-only fault must preserve live old-binding slots;
  active fault invalidates its own. No unproved maximum-three occupancy claim.
- New disposition admission implies old admission; equality holds when no
  proposed rebind names a sealed orphan. Current adequacy gains non-revival;
  orphan membership stays monotone and no later rebind is appended for it.

Preregistered discriminators (literal expected values fixed before execution):

1. Actual accepted `reverted` prefix → dedicated refused: only leg changes;
   service parks, broker/quarantine unchanged; late success/timeout stale.
   Dedicated trap, timeout and applyFailed quarantine old instance 10, preserve
   broker and reject late success. Wrong nonce/purpose/session/route/hostEpoch/
   instance are exact-old for success and failure. Generic first-leg failure
   observations remain historical; presentationFailed changes busy to stale.
2. Productive remounted → zero-command ack → Presented count0 clears barrier
   with released unchanged. Duplicate remounted and plain hostAck after ack
   rejection stale. Ack maxima1/2, wrong/duplicate resume, fresh retry nonce,
   second rejection exhaustion and late first-leg failure all discriminated.
3. Paused candidate failure → fresh rollback issued leg, candidate quarantined
   and old live. Candidate-only load/rebuild failure must preserve existing
   old-binding delivery restriction where reachable. Do not manufacture an
   unreachable rebuild/slot combination solely to claim a reachable witness.
4. Actual handedOrphan → second rebind validation denied/exact-old; restated
   orphan seals with handed/completion retained, delivery denied. Late completion
   and unknown remain ownership-independent. Validated orphan → revert → later
   rebind permitted; rebind then orphan permitted; withdrawn-origin rebind extra.
   An orphan completion does not block a later eligible non-orphan delivery.
5. Carry report93 delivery rejection → external commit → ack retry, leaving
   delivery waiting; delivery plus failed-copy coexistence; later-origin rejection
   → earlier-origin completion → different-origin attempt exact-old, including
   direct requestDelivery bypass. Register three-slot witnesses and investigate
   four-slot reachability without assuming either outcome. Resume emits no work.

Semantic mutants: omit remount leg/token/binding guard; fault on refusal;
handle timeout as refusal; clear barrier on refusal; omit issued initialization;
plain hostAck rollback bypass; omit orphan-rebind guard; record dispositions at
validation; block delivery selection on orphan; and report93 shared-slot overwrite,
ignore-waiting, clear-all-on-resume, count reset and nonce reuse. Type failures
receive separate credit. Re-register changed historical orphan and handed-orphan
mutant failure sets, retaining accepted old observations against old bytes.

Deployment Profile still selects input/observer grants with membership and
positive retry maxima, candidate snapshot/swap/revert restoration, and genuine
zero-command control calls. Fixed configured command/byte limits reserve before
calls; normal resource refusal never substitutes quarantine. Observer halted vs
starved semantics, automatic valid-seam activation, one transition per advance,
and no liveness claim remain unchanged. Parent disposition of these concrete
remount/orphan choices is required before Types/Kernel edits; runtime and upstream
ports remain outside this step.

### Report101 initial compiled signature checkpoint

Report101 adopts the preceding remount/orphan choices for a versioned pure
increment; optional diagnostics are deferred. The original proposal and literal
discriminator requirements were frozen before implementation at
`supervisor/evidence/driver-preregister/report101/manifest.json`, SHA
`16dfd7135ac15530b652fbd7ffa4192d6850dac5fadf89f09150e5e13126e7fd`.

`LakeportSession/Supervisor/DriverTypes.lean` now compiles in namespace
`Supervisor.Driver`, importing the unchanged current kernel. This is the proposed
serving wrapper contract, not an implemented serving path. Concrete retained
fields are Profile(inputGrant, observerGrant, four positive retry maxima,
maxDrainChain), four independently typed optional retry records, exact AckSource,
RemountLeg, and ProfileSnapshot(offeredFrom Binding, full candidate, old/new
profiles, optional Cut). Driver.State holds core State, profile, retry records,
drainsLeft, remount leg and profile snapshot. A zero drain-chain bound permits
explicit observerOverrun parking; it is not evidence that observers drained.

External omits host-selected input grants and copy/delivery/cut/activate/revert
requests. It includes exact RetryKey resume and dedicated remountFailed.
Internal enumerates cleanup, revert, activation, cut, ack, drain, delivery and
copy intents. Selection/Progress distinguish run or continue, wait and park,
including token-specific remountReply and observerOverrun. CallView records
explicit domain or effectsDenied authority. `controlReplyOK` checks denied
effect authority, maxCommands zero and absence of **newly produced** effects;
it does not reject previously enrolled origins acknowledged by Presented.

Next function signatures, not yet implementations or trusted declarations:

```lean
receive      : Driver.State → External → Driver.Result
nextInternal : Driver.State → Selection
advance      : Driver.State → Driver.Result
peekCall     : Driver.State → Token → Option CallView
firstLeg     : Driver.State → Token → Bool
```

Exact next transition/recheck matrix:

| Transition increment | Required proof/recheck delta |
|---|---|
| Profile admission, correlated candidate snapshot, activation swap/revert restore, effect-denied control calls | Membership and positive maxima, snapshot identity, no newly issued control effects; preserve capacity semantics |
| First issue/count1, one-shot waiting→ready resume, fresh retry mint | Per-kind health, cross-slot frame, issued count bounds, fresh nonce and call/copy exclusion; resume emits no work |
| Delivery selection and retry admission | Completion-arrival selection when empty; occupied slot bars different origins even through direct core requests; preserve unrelated input/copy eligibility |
| Dedicated first-leg outcome, source-evidenced ack and retry | First outcome once; refusal field frame/park; indeterminate late-result rejection; derive reachable empty-origin publication before fault broker frame; replace same-token ack causality by exact source/retry lineage |
| Historical sealed-orphan rebind denial | New validator implies old, seal-only permanence, restated orphan coverage; re-register changed historical witness/mutant expectations |
| Lean-owned nextInternal/advance | Explicit cleanup/revert/valid-seam and ordinary priority, one transition per advance, continue/wait/park; no fairness or unconditional settling claim |

Target safety, mint uniqueness and call/copy exclusion must be rechecked first,
then reservation, Copy provenance and activation/recovery guarantees on actual
changed definitions. Candidate-only fault continuity and all report93/101
preregistered discriminators remain required. No executable driver corpus or
larger proof campaign has run at this checkpoint.

Focused signature receipt:
`supervisor/evidence/driver-signature-attempts/lakeport-driver-signatures-1794327947396419324/receipt.json`,
SHA `fb1e7f63e09c0a894abfbf35af3e03e62e07f46ce71ac95b9ad442b76a138d9a`.
Source SHA `c1409355a317791f8cfe5ddb3cf95c397b3b699025cb2e6747f2ee85b322726d`;
artifact SHA `486e76e473043cb271ffc14621a83bc14ff8dbb84faf5f451a448e7d6c909de4`.
Compile log is empty; exact audit of Driver.control_reply_no_effects uses only
propext/Quot.sound. The earlier proof-association compile failure remains retained.
Integration rehashed source/artifact/log/audit and all 48 accepted baseline
bindings, zero mismatch. This is signature compilation, not driver acceptance.
Each invocation released the shared lock before the next; no whole campaign ran.

Parent inspected the signature checkpoint and authorized serial implementation
of the reported matrix. The binding-only record is
`experiments/supervisor-stage2-parent/driver-signature-parent-verification.json`;
it is not driver acceptance. The next transition layer must expose exact waiting
RetryKeys via a typed pure Lean query, such as
`pendingRetryKeys : Driver.State → List RetryKey`, or equivalent typed output.
The query changes no authority; the bridge may observe readiness for those exact
keys but must neither inspect raw State nor choose retries. Readiness truth
remains an external port claim. Waiting/exhausted status must remain distinct:
exhausted intents do not acquire resume authority merely by being observable.

The implementation order remains profile/snapshot and transition layers, then
target/mint/exclusion, then reservation/Copy/activation rechecks, followed by
nextInternal/advance and the frozen behavioral corpus. Full evidence must bind
exact compiler commands, helper source and every reused direct artifact. The
minimal signature receipt does not establish full reproduction or transition
correctness. No additional reviewer or runtime/upstream work is part of this step.

Development source inspection adds explicit reachable proof gates for
Driver.profileAfter/adoptCore: instance-based profile selection is justified only
by full retained candidate/oldBinding/cut snapshot correlation across actual
serving transitions. The installed profile must remain valid for current grants.
The offer_profile_exact helper alone does not establish either invariant.
Likewise, prove exact-old nonfault rejection through guarded finishCore/adoptCore
and candidate-only fault continuity of live old-binding restrictions at the new
wrapper level. Arbitrary malformed raw-state examples are not, by themselves,
reachable counterexamples. Current finish_targets/finish_broker results concern
the actual finalizer; progress/exclusion transport lemmas with proposal premises
remain helpers until those premises are discharged for actual receive/internal
transitions. No new-layer whole-trace acceptance is claimed at this point.

Parent's focused actual-transition mint/trace inspection is recorded at
`experiments/supervisor-stage2-parent/driver-traces-focused-verification.json`.
It rehashed receipt `7d90c4cd9787e48ec249d287f09db7f5d0e2e24ff721b61fffbea5b3a3a39abe`,
44 retained files and 15 current sources with zero mismatch and empty compile log.
Actual receive/internal definitions now discharge Healthy and arbitrary-event
app-call nonce Nodup, with checked-bootstrap call/copy exclusion. Arbitrary
checked Internal intents are proof inputs; this does not authorize host selection.
No deterministic selector, copy/remount mint uniqueness, profile validity,
slot invariant or source-ack retry lineage is inferred from this focused result.
These remain serial proof obligations before the later Stage2 rechecks and corpus.

### Report104 Accepted-only candidate reply delta

Parent adopted a bounded new-driver correction in report104, not a defect claim
against accepted Stage2 and not a total reply-kind classifier. Before changing
the Accepted path, focused Safety/Traces/Resume source, artifacts and receipts,
separately labeled current development sources, and the discriminator addendum
were copied/hash-verified into
`supervisor/evidence/checkpoints/driver-before-report104/manifest.json`, SHA
`ba6b54e01b106e85ac0a4938897ac2b1ea0f30dec3fde62ba1df5815f9497377`
(120 files). Report104's before/after requirements are independently frozen at
`supervisor/evidence/driver-preregister/report104/manifest.json`, SHA
`6cbe3b7a26ac78aa9c9d70402c24cfeb1ef1f2e6a0fcc4619bcc55536ffd053a`.

Implementation follows the current profile/snapshot proof boundary. DriverCore
precandidatePending checks the entire pending Flight token, retained Reload,
not-paused, exact oldBinding/current binding, distinct candidate instance,
exact substituted candidate binding, and offered/load or checkpointed/rebuild.
acceptCore faults only that candidate; otherwise it delegates to unchanged
acceptReply. Frozen Kernel/Types stay unchanged. ActivePendingPatch retains its
existing active-authority fault/revert path. Actual wrapper frames use retry
filters and drainsLeft min until reachable health/bounds establish equality.

Recheck actual Safe/Healthy, frontier/mint shape and trace exclusion/Nodup after
the change, then all remaining adopted layers. Late loaded/validate errors are
pinned to their actual constructors (currently wrongPhase after cleanup), not
labeled uniformly stale. Redundant individual guards need not have reachable
behavioral kills; mark equivalent controls or preregister meaningful composite
weakenings. Total wrong-kind positive-reply handling is explicitly open; no claim
that every malformed candidate response is immediately quarantined is made.

The Accepted-only change and focused DriverCandidateAccepted proofs now compile.
Parent's binding/source inspection is recorded in
`experiments/supervisor-stage2-parent/driver-candidate-focused-verification.json`:
source `7b311027349c375b61d792d9ce0c6ef26b0abcb150e60a90a04cfea6e02235a8`,
receipt `6e140ce959e459a3cd661c3bee19856cb7020f4142e25e0e1888e2579456a8c5`,
38 retained files and 13 current sources. Exact old-stale/legacy guard
correspondence, actual finishCore cleanup, live-qualified adoptCore filter/min
frame and branch preservation assuming ProfileHealthy are the focused scope.
This does not establish arbitrary serving/trace ProfileHealthy, reachable retry
filter stability, foreign-flight characterization, complete changed-layer
rechecks or driver acceptance. Actual Safe/Healthy/Traces were recompiled after
the entry change; the remaining profile/slot/lineage and corpus work continues.

Parent's eight-source Profile progress inventory is retained at
`experiments/supervisor-stage2-parent/driver-profile-focused-progress.json`:
281 retained-file hashes matched, with seven focused passes and the recorded
Switch2589397d attempt failed-closed. This is source/receipt correspondence, not
transitive artifact compatibility or whole profile trace acceptance. Actual
profile/snapshot trace closure remains the next reporting checkpoint.

A separate pure-accessor completeness obligation is recorded: current peekCall
contains Flight bytes/grant/effect authority, but empty-input controls do not
expose all ack Publication arguments or checkpoint export header/candidate
metadata. Before bridge integration, a typed Lean request/publication projection
must expose exact retained arguments without raw State introspection or host
protocol selection. pendingRetryKeys covers readiness only; it is not proof of
complete call ABI. No runtime implementation follows from this ledger entry.

Actual profile/snapshot trace connection now has a focused compiled checkpoint:
DriverProfiles source `57eb1ffa3f39d00d0be7cfbf45d8dc8c42d00cb0ee9ab7948ab0753f8e98db50`,
receipt `5a46218be789b861654492b75087ba1f44c072c1eb38161302211f46f2eef717`.
Parent read full DriverProfiles, ProfileHealthy/SnapshotRelation and actual
Event/trace definitions and rehashed 77 retained bindings, zero mismatch, recorded
at `experiments/supervisor-stage2-parent/driver-profiles-trace-focused-verification.json`.
Successful checked boot is the premise; arbitrary external and checked internal
traces preserve installed profile validity, drain bound, reload/snapshot presence,
full candidate/oldBinding/cut correlation and valid old/candidate profiles,
including the paused candidate binding/route+1/profile relationship. This closes
that trace connection, not retry health, source-ack lineage, selector behavior,
call payload completeness, whole driver validation or runtime acceptance.

### Resumed disk-backed driver work and typed request projection

Parent lifted the infrastructure hold after cleanup. The pinned compiler and
accepted100 manifest were rehashed unchanged before resuming the existing Sol
owner. Every further invocation uses unique disk scratch, explicit TMPDIR/TEMP/TMP,
per-invocation global-before-local locking and -j1; evidence is retained before
scratch cleanup. Restored dependency identities are rechecked before compilation.
This does not authorize a larger campaign or runtime work.

The exact pure accessor proposal is a new DriverRequests leaf:
`peekRequest : Driver.State → Token → Option DirectedRequest`. Its closed request
arguments cover input(bytes, configured grant), observer(grant), presentationAck
(exact awaited Publication), delivery(origin, retained complete Payload, grant),
checkpointExport(derived session/cut/candidate/artifact header and byte limit),
load(full Candidate, effectsDenied), rebuild(full Candidate, exact retained
Checkpoint bytes, reseed/job-budget arguments), and remountPrepare(Publication).
The token, authority and purpose-specific retained metadata are checked in Lean.
A rebuild-purpose Flight in activePendingPatch is response correlation only;
checkpointed phase is required to expose an app rebuild request.

`peekRemount : Driver.State → Token → Option RemountRequest` describes the
separate rollback directive without a Flight, requiring issued firstLeg/full
token/live authority/barrier and its exact empty-origin Publication.
`peekPatch` takes the exact scalar patch key (Binding, presentation, generation,
buffer, nonce) and returns a closed publication-versus-activation receipt. The
bridge can then echo the appropriate typed result without choosing protocol
phase or reconstructing Publication from cached state. Existing CallView remains
a projection, not the complete call ABI.

None means missing, stale, mismatched or barred metadata, with no host fallback.
Required correspondence: successful query returns exact retained arguments;
newly emitted call has a matching poststate request; patch alternatives are
disjoint and bind exact emitted fields; emitted rollback remount has an issued
empty-origin request, while failed/refused/evidenced legs do not. These pure
queries grant no new authority and establish no physical copying, application,
cancellation, readiness truth or runtime conformance. This remains an accessor
proposal until its definitions and correspondence are compiled.

DriverRequests and initial DriverRequestProofs now exist beyond the projection
proposal. Their present `request_retained` direction is **query success implies
stored Flight/arguments/authority**, not emitted-directive completeness. Required
next coverage is from actual reachable call/remount/patch emission to a successful
query in the resulting state, including correlated candidate profile snapshots.
The paused rebuild-purpose response Flight is explicitly excluded from app-call
queries. Exact PatchKey reconstruction and publication/activation disjointness,
plus empty rollback origins derived from firstLeg, are separate proof obligations.

The concrete rebuild constructor currently contains candidate, Checkpoint,
oldJobsLeft and diagnosticByteLimit; it has **no selectable reseed field**.
Default reseeding is the fixed semantic obligation of this closed request kind.
Prove that exposed budget/header/bytes arguments come from the actual retained
state, and that successful validation checks the corresponding reseed claim;
neither statement proves the future app actually reseeded. Earlier proposal
wording about reseed arguments must not be read as an implemented boolean field.
Retry count/status/source lineage and full serving-query completeness remain
separate from these initial accessor soundness lemmas.

Parent's focused remount/activation accessor verification is recorded at
`experiments/supervisor-stage2-parent/driver-remount-activation-requests-focused-verification.json`:
receipts `da86aba784dbc431e00e868a23ae2628af7d2a5851f0079ab89c1bd92d6f2905`
and `3fec0bc239cef56696e5c93943cacb9a5cdc2a39471732fe18a83c623c811766`,
44 and 95 retained-file checks, matching current sources and empty logs. Earned
scope is actual internal revert emission resolving to an exact empty-origin
remount request, and boot-trace activation emission resolving to its patch token.
General call/publication completeness and validation claim correspondence remain
open, as do whole-driver validation and acceptance.

The existing Sol owner confirmed a natural boundary with no active invocation.
Next is actual paused-state wrapper/receive/internal/bootstrap closure, needed
for normal remountPrepared publication coverage; current awaiting-binding and
cut-identity trace foundations are focused passes only. Before the next compile,
current script scratch/TMPDIR defaults migrate to the replacement AGENTS path
under `/home/ubuntu/.cache/lakeport/tasks`. Historical path evidence remains
unchanged, as do the active disk compiler and shared coordination lock.

Parent's paused/publication focused verification is retained at
`experiments/supervisor-stage2-parent/driver-paused-publication-focused-verification.json`:
60+96 retained-file checks for receipts a2acdf3c…/5d3fb0e2…, current sources,
empty logs and task-cache compiler environments. It establishes actual boot-trace
LocalPausedInv progress; the inspected publication helper itself still takes
proposed AwaitBinding and PublicationPatchShape premises.

A subsequent DriverPatchQueries focused checkpoint composes actual source
classification with those discharged boot-trace invariants:
`boot_trace_patch_request` covers arbitrary next External/checked Internal events
and their emitted five-field patch, returning a matching poststate peekPatch
receipt. It requires checked boot and actual emission, not query success or a
port premise. Activation response tokens remain excluded from app-call queries.
Source `017c3a3445261a137451ca95bda1754d3fec614b66c198eda56cf8b69cdb78dc`,
receipt `c8622484c6adab37fb6ff6891ea53dfa7353cab7d0a1eb8e3953107f2203d19a`;
integration read the public composition and rehashed 153 retained-file bindings,
zero mismatch. This is focused progress, not complete call/remount coverage,
retry lineage, whole-driver validation or acceptance.

Parent's ack/domain focused source and binding verification is recorded at
`experiments/supervisor-stage2-parent/driver-ack-domain-requests-focused-verification.json`,
SHA `30df963e8c6e9d38ba43aa47dd6875d525596c1d2dfbea3684d61e818e08c866`.
It covers 165 retained file bindings and actual DriverAckRequests,
DriverBeginRequests and DriverDomainRequests. Actual hostAck, remounted and
internal ack-retry emissions yield exact poststate publication requests;
input/observer publication helpers derive grant membership from executable guards.
It does not establish all-purpose trace request completeness, delivery-grant
membership, historical source-ack retry lineage or driver acceptance. The
failed-closed DriverDomainCallQueries attempt is excluded from these passes and
remains retained; it is not a reason to restart the live serial worker.

Parent's later input/remount/load verification is retained at
`experiments/supervisor-stage2-parent/driver-input-remount-load-focused-verification.json`,
SHA `23c1d8f4b5c7f236fb047ec8e6d34a85e410dfd75684a6141341a051b8438e1e`.
It covers 222 retained/source/log/compiler/disk-environment/lock bindings for
receipts 436d0d4…/d864abce…/a552c449…. Actual input/drain emissions and
presentationFailed remount-call composition now resolve to exact poststate typed
requests. boot_trace_load_request derives ProfileHealthy and full candidate
snapshot correlation for the emitted effectsDenied load request. The earlier
failed DomainCallQueries attempt remains preserved and excluded from these
passes. Delivery, checkpoint/rebuild, implicit rollback remount, historical retry
lineage and whole-driver validation/acceptance remain distinct open work.

Export/rebuild focused verification is recorded at
`experiments/supervisor-stage2-parent/driver-export-rebuild-focused-verification.json`,
SHA `c4da5bfa5d05c954d492184099ed27c03049fa9e3ed4db8c1db4c3d761ae2922`.
Parent read both complete source modules and verified 217 retained/source/compiler/
accepted100 bindings. Actual checked-boot trace export/rebuild call emission now
implies the exact poststate request, deriving profile health, header/candidate,
retained Checkpoint, old jobs and diagnostic bound from the serving definitions.
This proves no app export/reseed/restore truth. Delivery authority, exhaustive
all-call aggregation, historical retry lineage and whole Driver acceptance remain
open. Existing serial work derives delivery authority through actual lifecycle,
owned/reservation and current/old-grant disposition invariants; the query's grant
membership check remains intact.

CURRENT_STATUS historical focused_proofs labels were corrected: those bounded
Stage2 results are accepted under report100 and preserved on their immutable
source/artifact checkpoint. Current Driver progress is separately unaccepted;
none of the historical acceptance is silently transferred to new definitions.
No immutable receipt or acceptance file was edited for this status correction.

Parent's reservation/disposition focused verification is retained at
`experiments/supervisor-stage2-parent/driver-reservation-disposition-focused-verification.json`,
SHA `9a5be59e71a29d38961a2072db2a81ac556f66c8b971d084ee79311f1a140670`.
It covers 178 retained/current/compiler/accepted100 bindings. Actual arbitrary
receive/checked-internal traces now preserve the migrated reserve invariant;
pending reservation and executable batch guards derive attempted-batch resource
exclusion before publication success. This excludes resourceLimit, not all semantic
broker rejection or restartNeeded. disposition_grant_member remains a local
checked-dispositions/open/nonorphan/Nodup helper: reachable current-grant transport
through validation, activation, seal and revert is still separate work. No
all-call completeness, retry lineage or whole Driver acceptance follows.

Parent's current-disposition focused verification is retained at
`experiments/supervisor-stage2-parent/driver-current-dispositions-focused-verification.json`,
SHA `231fb0a954a5d2dd31d213d734298cb573c586b89eb3f0436fe469c8f53d6859`.
DriverValidationCore/Controls/Events/CurrentDispositions have 354 matching
retained/current/compiler/accepted100 bindings and four empty compile logs.
Current disposition adequacy and nonorphan candidate-grant membership are now
derived from actual checked-boot traces. Serving/post-seal delivery authority
and historical retry lineage remain separate open obligations; this focused
checkpoint grants no whole-driver or runtime acceptance.

Parent's grant-foundation verification is recorded at
`experiments/supervisor-stage2-parent/driver-grant-foundations-focused-verification.json`,
SHA `e482c25d7e6cb945cf1885952125bbaf7505628ecb28197b79b2a44d4cba681e`.
DriverOpenOrigins/GrantDomain/RetainedGrants have 329 matching retained/current/
compiler/accepted100 bindings. Actual terminal growth and event embedding are
earned; grant-domain/seal/retained-rollback results remain helper transport plus
bootstrap seed, not whole-event GrantCertificate preservation. Serving excludes
paused phase, and rollback requires the correlated retained old grants. Actual
preservation, delivery query completeness and retry lineage remain separate next
steps; the accessor membership guard is unchanged.

Parent's focused seal-grant verification is retained at
`experiments/supervisor-stage2-parent/driver-grant-seal-focused-verification.json`,
covering 161 retained hashes, current source and pinned compiler against receipt
`c34b6c373de7702ed20a3920ebdd496cfffe4201d55a09327771e299c119801a`.
Actual activationAck seal derives GrantCertificate through current dispositions,
reserve owner/table coverage and broker terminal growth. LocalPausedInv,
ValidatedDomain, SupervisorReserve and prior GrantCertificate remain explicit
premises of this branch theorem. Arbitrary-event/checked-boot certificate closure,
delivery query completeness and retry lineage remain subsequent obligations;
no whole-driver acceptance is inferred from this focused result.

The whole-trace grant gate is now focused-earned: parent read full
DriverGrantEvents and verified 188 retained files plus current source/compiler,
recorded at `experiments/supervisor-stage2-parent/driver-grant-trace-focused-verification.json`,
receipt `223a6d2281cff3c36f27bac6f76172077aef5276e32d8527d6b11946eda53b45`.
boot_trace_grant_authority derives its profile/paused/domain/reservation context
internally from checked boot over arbitrary actual Event traces. Unpaused open
permanently-nonorphan owners retain grants admitted by current core.grants, with
correlated old-grant authority retained for rollback. This supersedes the earlier
helper-only grant progress scope. Delivery emitted-to-query correspondence,
all-purpose aggregation and retry lineage remain next; the membership guard stays
intact. Focused trace closure is not whole-driver or runtime acceptance.
Owner reports a compiled delivery request checkpoint in DriverDeliveryRequests,
source `965819b0b45db0cbaf9983922ce647d6816b26ffe98bda8788fbea0d9b4f10f9`,
retained attempt `1794350833575599686/receipt.json`.
`boot_trace_delivery_request` derives lifecycle and grant authority from checked
boot and arbitrary prior events: an actual internal delivery call yields the exact
retained owner/completion payload and matching poststate typed request. The grant
membership guard remains intact. This is owner-reported focused compilation, not
parent verification or whole-driver acceptance. All-purpose call aggregation,
implicit rollback-remount coverage and retry lineage remain separate obligations.

Parent delivery-query focused verification (439 retained bindings) is recorded at
`experiments/supervisor-stage2-parent/driver-delivery-query-focused-verification.json`,
SHA `f3154edb0a3046d588f961b57117f099f53f2667035a1117e728a58300f63e25`. Parent read full DriverDeliverySource/Requests
and verified current matching exit-zero receipts and pinned compiler.
`boot_trace_delivery_request` derives exact poststate token, domain grant, origin
and full completion payload from actual emitted delivery after arbitrary
checked-boot traces; grant and lifecycle premises are discharged internally.
The membership guard is unchanged. This advances the preceding owner-reported
checkpoint to parent focused verification, not whole-driver acceptance.
All-purpose call aggregation and source retry lineage remain next; no new
campaign, reviewer or runtime work is authorized by this checkpoint.

Parent all-call query focused verification (251 retained bindings) is retained at
`experiments/supervisor-stage2-parent/driver-all-call-query-focused-verification.json`,
SHA `63513b0233317aaddf0be14c2d1ef65af75d9db702cfc9131a862987d0198e0c`. The parent verified DriverCallRequests source,
exit-zero receipt and pinned compiler. `boot_trace_call_request` aggregates
arbitrary actual Event traces from checked boot: an emitted app call has a
poststate `peekRequest` with its exact token. Profile, grant and lifecycle
premises are discharged internally; per-purpose exact arguments remain in the
specialized statements. No-Flight rollback remount and patch requests remain
separate. This is focused verification, not whole-driver acceptance.

Owner-reported ack-lineage progress preserves exact source and Publication
through actual retry, rejection, resume and nonsource event wrappers, allowing
fresh attempt nonces. Fresh hostAck/remounted birth extraction and historical
trace witnesses remain pending; status/Flight health is a distinct obligation.
No source-ack causality or full acceptance is inferred from inheritance alone.

Parent ack-source focused verification (359 retained bindings) is retained at
`experiments/supervisor-stage2-parent/driver-ack-source-focused-verification.json`,
SHA `d676d81bad9049fa1c8748cee3ff64b9fbd61f9d531b194763eccd08c25ef0f0`. Parent read AckBirth/Origins/TraceOrigins/CallLinks
and retry inheritance, verifying four current exit-zero receipts and compiler.
`boot_trace_ack_source` earns an actual earlier admitted exact hostAck/remounted
event with first-attempt evidence. Current emitted ack calls link the stored
flying retry and Flight token. AckSeen preserves source and Publication; it does
not yet establish the explicit rejection → matching resume → fresh attempt chain
or final Presented release lineage. These remain distinct obligations.

Subsequent owner-reported focused compilation composes actual ack-call sites
with historical source evidence and proves actual event awaiting continuity:
a post pending Flight implies unchanged awaiting Publication. Pending-ack slot
completeness and release composition still require their remaining qualifiers;
no full driver acceptance or new campaign follows from these results.

Parent focused verification: `experiments/supervisor-stage2-parent/driver-ack-causal-history-verification-v1.json`,
SHA `35703cf524928bcd99cafefdf00951c5751cbfdeb81601c37b69a545d8107f7e`. Retained-slot exact causal history only; this inspection does not cover final release.

Parent focused verification: `experiments/supervisor-stage2-parent/driver-copy-dispatch-focused-verification-v1.json`,
SHA `a64da1e32a133588618c7186d80a921ff75e5e7628017eb8aef440a3b9d235ff`. CopyMatches checked-boot arbitrary Event preservation; actual actionTrace/directive correspondence and dispatch-origin Nodup. No physical-copy, runtime exactly-once or full driver acceptance.

Parent release-lineage focused verification (596 retained bindings) is retained at
`experiments/supervisor-stage2-parent/driver-release-lineage-focused-verification-v1.json`,
SHA `c539f52ffb8ba3d3894d471fc24e052247d6c222b3eb1efd95a14a2a748d759d`. Parent read the final theorem, authorization,
origins and AckSeen definitions and verified current source/receipt bindings.
`boot_newly_released_ack_lineage` derives actual matching Presented with exact
Publication, count and origin, plus an earlier emitted current token carrying
AckSeen and AckCausalHistory, from checked boot and newly released membership.
It requires no supplied valid-port or current retry-slot premise. This is the
new-layer successor to the historical same-token source claim; the accepted
historical checkpoint remains immutable. Full audits, mutants and independent
review remain required; this focused verification is not full driver acceptance.

Parent rejected-remount focused verification (94 retained bindings) is retained at
`experiments/supervisor-stage2-parent/driver-rejected-remount-focused-verification-v1.json`,
SHA `c7d9b20b7f3511ce6224ba5a99a08246c462963d8138cee7d56157161a1245c9`. Parent read RollbackRequestCore and
RejectedRemountRequests and verified current exit-zero receipts with empty logs.
Actual receive(rejected) remount emission yields exact poststate peekRemount
token/Publication and empty origins. Explicit image/permitted premises on helpers
remain distinct from the emitted-directive theorem. The latest parent-inspected
TrappedRemountRequests attempt failed and receives no credit here. This is
focused verification only; existing serial work continues without a new campaign
or reviewer.

Parent focused verification `experiments/supervisor-stage2-parent/driver-proof-integration-verification-v1.json`,
SHA `d419bda8876ec3ce8267898d8bbb3efda085fc3da713e7b132cacc42eda54666`, covers 471 retained bindings. Focused aggregate import only; 159 current local sources. Not whole-driver audits, corpus or acceptance.

Parent focused verification `experiments/supervisor-stage2-parent/driver-go-payload-focused-verification-v1.json`,
SHA `42dd1bcf99d0b8e6be1fefeecdc5e6cb1e22cc6ee2224938009c4f7298c23d2f`, covers 89 retained bindings. Checked boot actual-event Go implies exact copied token/origin and broker payload. No physical copy truth or runtime exactly-once.

Parent focused verification `experiments/supervisor-stage2-parent/driver-slot-flight-foundations-verification-v1.json`,
SHA `f19635fbf5cef49573d328a8d82a66745babba622c44fe576d83fcc56219adbc`, covers 86 retained bindings. Helper/seed scope only. ForeignPurpose states current binding OR load/rebuild purpose; no candidate identity or effectsDenied conclusion. Arbitrary-event SlotFlight preservation and inverse completeness not inferred.

Parent slot resume/reply foundation verification: `experiments/supervisor-stage2-parent/driver-slot-resume-reply-foundations-verification-v1.json`,
SHA `300bb12d051e40bf51dc6720d69b57e8f84269e8d4a01fd7abbef439a64be485`, 535 retained bindings with current source
hashes and exit-zero receipts. Helper-only: SlotFlight-assumed resume preservation; correlated rejection maps app slots out of flying; explicit-premise copy adoption/publication frame. No trace closure.
DriverSlotReplyFrames compile.log contains if_pos deprecation at 28:8; not empty. Parent initial empty-log assumption failure retained, not a subject defect.
Existing serial proof work continues; no supervisor campaign, reviewer or runtime
work is authorized by this focused checkpoint.

Parent rejected-base focused verification: `experiments/supervisor-stage2-parent/driver-slot-rejected-base-verification-v1.json`,
SHA `848dd73f25a2c6f9f793368fc353454639f3cbf481c818b2bee36dbd9d7e017b`, 272 retained bindings. Helper-only: assumes SlotFlight/LocalPausedInv and explicit pending/token/raw-result/binding/copy premises. No bootstrap or all-message closure. Parent read full source and verified current source/exit0 with empty log.
This does not promote separate owner-reported wrapper proofs or imply full
driver acceptance. Existing serial work continues without a new campaign,
reviewer or runtime work.

Parent focused slot verification `experiments/supervisor-stage2-parent/driver-rejection-slot-preservation-verification-v1.json`,
SHA `89b1dee24874c1e10c8b8de9c4a16d54a5eeba877b76b149ef7e931713a66982`, 275 retained bindings: Actual rejectCall discharges pending/raw-result details; assumes SlotFlight and LocalPausedInv.
Current hashes, empty compile logs and exit-zero receipts verified. No bootstrap SlotFlight closure, budget/resume/no-spin or physical-copy guarantee inferred. Focused verification only; no new campaign/reviewer/runtime.

Parent focused slot verification `experiments/supervisor-stage2-parent/driver-copy-failure-slot-verification-v1.json`,
SHA `b58707945bbff18747731a897f9cb25d7cc1d6612752e142eaa309ff11e08364`, 281 retained bindings: Actual failCopy preservation assumes SlotFlight and Exclusive.
Current hashes, empty compile logs and exit-zero receipts verified. No bootstrap SlotFlight closure, budget/resume/no-spin or physical-copy guarantee inferred. Focused verification only; no new campaign/reviewer/runtime.

Parent focused slot verification `experiments/supervisor-stage2-parent/driver-copied-slot-preservation-verification-v1.json`,
SHA `ccde1c59cba41af9ec00ae3f0ba6814676c347c5fd01421e189916dd12f7dc2b`, 631 retained bindings: Actual receive(copied) preservation assumes SlotFlight and Exclusive. Go success excludes flying copy through actual handout/ineligibility; GoCore/Copied bindings checked.
Current hashes, empty compile logs and exit-zero receipts verified. No bootstrap SlotFlight closure, budget/resume/no-spin or physical-copy guarantee inferred. Focused verification only; no new campaign/reviewer/runtime.

Parent admission/Accepted slot foundation verification:
`experiments/supervisor-stage2-parent/driver-admission-accepted-slot-foundations-v1.json`,
SHA `8f2c5fdfcdedcdfa7b97688e816aa7a5354b09d2285f9f7b80f23e1c41326c1d`, 643 retained bindings across
DriverSlotAdmissionFault/DriverSlotAcceptedCore. Full sources read; exact current
source/receipt bindings, empty logs and exit-zero results verified. Actual target admission fault clears slots via active quarantine; successful legacy acceptReply derives exact pending domain-purpose token; wrapper filtering transports assumed SlotFlight and dormant input slots suffice. Not general acceptCall or bootstrap closure.
Separate owner-reported later wrapper proofs are not promoted by this record.
Existing Sol handle was confirmed running; serial proof work continues without
new worker, reviewer, campaign or runtime work.

Parent actual-wrapper slot verification `experiments/supervisor-stage2-parent/driver-accepted-slot-preservation-verification-v1.json`,
SHA `0baf829a0078989fb43a799feff1c6d99d6c826dd77121b11ff00bf5d02dca0f`, 326 retained bindings. Full sources/current
hashes, retained files/logs and compiler verified. Actual accept_call_slot_flight assumes SlotFlight + Calls.Exclusive; covers candidate, stale, fault and domain-success branches. No bootstrap closure, source lineage, budget/liveness or runtime claim inferred from this verification.

Parent actual-wrapper slot verification `experiments/supervisor-stage2-parent/driver-presented-slot-preservation-verification-v1.json`,
SHA `b24b991a213c70588b735fc61d71beca42559634f6cdf190cbf700db80bcf04f`, 661 retained bindings. Full sources/current
hashes, retained files/logs and compiler verified. Actual receive_presented_slot_flight assumes SlotFlight + Calls.Exclusive; success clears awaiting/removes ack slot and excludes other flying purposes. PresentedCore/Presented verified. No bootstrap closure, source lineage, budget/liveness or runtime claim inferred from this verification.

Parent focused slot verification `experiments/supervisor-stage2-parent/driver-bootstrap-slot-flight-verification-v1.json`,
SHA `5db45aeed7a7bb3e523c76c70783a9dbcbfafec966701971f772162c11856d79`, 358 retained bindings. Actual boot_trace_slot_flight over arbitrary Event traces derives Exclusive/ForeignPurpose/ProfileHealthy/CutIdentity/LocalPausedInv internally from checked boot. Exact one-way flying slot to pending token/purpose, including delivery/copy origin. No inverse completeness, causal resume/count/budget/liveness/runtime or full acceptance inferred.

Parent focused slot verification `experiments/supervisor-stage2-parent/driver-candidate-replies-slot-verification-v1.json`,
SHA `50bcb1c23b9a673924ff37c9fc8cda5189df1c319d03fca2f72a0ce3b8ac2a07`, 338 retained bindings. Candidate-reply helper preservation retains its explicit four premises. No independent bootstrap closure inferred from this helper record.

Parent pending-target helper verification: `experiments/supervisor-stage2-parent/driver-pending-target-helpers-verification-v1.json`,
SHA `ec39dca5682bab7502488c7988489bb87b56bc467ca1865ed84977e5add06704`, 50 retained bindings plus current source,
exit-zero and empty log; receipt
`5d1f86f0938dc93f03c6bcf2e13bbeee7b77d103a4cc2c4b42664557969f34e9`.
Explicit-plan helpers only: quiet frame, candidate filter/retirement, published reload, issued call/patch. All-handler/bootstrap pending-target closure and inverse slot completeness remain open. Earlier failed Helpers preserved separately.
Existing serial proof work continues without a new campaign or reviewer.

Parent bootstrap pending-target verification: `experiments/supervisor-stage2-parent/driver-bootstrap-pending-target-verification-v1.json`,
SHA `1d7dfdc94cff8eaf96143b3b4b9d862f71ae6be0b26f473f9f2199f8f85d14ff`, 392 retained bindings across seven current
source/receipt families. Core/Events read in full; exit-zero and empty logs
verified. boot_trace_pending_targets_live: checked boot and arbitrary actual Event trace imply pending Flight target outside logical quarantine/retirement histories. All finite plans discharged through actual receive/internal. No retained Copy target, physical isolation, inverse slot completeness or resume-lineage claim inferred.
Existing Sol continues inverse completeness and remaining lineage obligations
serially; no reviewer or campaign expansion.

Parent current-ack lineage verification: `experiments/supervisor-stage2-parent/driver-current-ack-lineage-verification-v1.json`,
SHA `2647d46b00efce48308075221e24eec891a74394e033ee487679fb0466c26998`, 2,920 retained bindings across seven
AckKeep/Intent families; current source hashes, exit-zero and empty logs verified.
DriverAckIntent/Lineage and AckCausalHistory/AckTraceOrigins read in full.
Ack-only checked-boot arbitrary Event closure: current pending ack has reverse exact flying-slot/full-token correspondence, exact awaited Publication, positive profile-bounded attempts, original admitted host leg and actual rejection/resume/reissue history at current trace. Other-purpose inverses, Copy authority, physical host/runtime and scheduler claims remain separate.
Existing Sol proceeds serially to drain/delivery inverse and separate Copy
authority obligations; no reviewer or campaign expansion.

Parent managed-call-site verification: `experiments/supervisor-stage2-parent/driver-managed-call-sites-verification-v1.json`,
SHA `9ffc050502bfc2984f36d042f034bbebe2722d5bf087cda36f7ee4b58d63f39d`, 1,390 retained bindings across seven current
source/receipt families, exit-zero and empty logs. Events/Purposes/DomainCallLinks/
ManagedCallSites read in full. Actual arbitrary-state event pending-token origin: same inherited token (not full Flight), emitted call, or matching rebuild patch. Actual emitted drain/delivery flying-slot and Flight correspondence; exhaustive managed call-site taxonomy. Not boot current-domain-flight inverse or rejection/resume/reissue lineage.
Existing Sol continues serial inherited-slot/trace work with no reviewer or
campaign expansion.

Parent drain-inverse/delivery-frame verification: `experiments/supervisor-stage2-parent/driver-drain-inverse-delivery-frame-verification-v1.json`,
SHA `b79fa10932dc2aaab8438107365bebfa7ccdd1e69e49847fb4ab7c07bcf1d3e9`, 1,569 retained/current bindings, exit-zero
and empty logs. Full DriverDrainIntent, DriverDeliveryView and
DriverPendingDeliveryEvents read. boot_trace_pending_drain_intent closes current exact full-token flying drain-slot inverse over arbitrary checked-boot Event traces. Pending-delivery frame transports owners/dispositions/delivery records with completion growth; delivery inverse/lineage not yet earned. Earlier managed-origin and partial drain records remain distinct.
Existing serial work continues without a new reviewer or campaign.

Parent Copy creation/site verification: `experiments/supervisor-stage2-parent/driver-copy-creation-site-verification-v1.json`,
SHA `ec73c00109544f554824226de1390f6b530191106d7c9436d562253e8887e341`, 1,167 retained files/current sources.
Full DriverCopyCallLinks and DriverCopyPayloadSites read; current receipts
exit-zero with empty logs. Exact creation/site scope: actual copyPayload emitted solely by internal copy; post retained Copy inherited (full Copy) or new exact flying retry token/origin. Inherited flying-slot preservation, bootstrap Copy inverse and retry lineage remain separate.
Historical warning/failure receipts remain separately retained. Existing Sol
continues serially; no new reviewer or campaign.

Parent Copy-authority verification: `experiments/supervisor-stage2-parent/driver-copy-authority-verification-v1.json`,
SHA `f9a9c2d8668b50060e042faac85b9fe0303a67304ec6d1cff8d088781b1cb4d7`, 2,469 retained bindings and current source
hashes across CopyTargets Core/Controls/Calls/Events, exit-zero with empty logs.
boot_trace_copy_targets_live closes logical nonbarred retained Copy authority through arbitrary checked-boot Events, with support discharged. No physical isolation/termination, inherited flying-slot converse or retry lineage inferred. Earlier Events failed/pending attempts preserved separately from passed successor.
Existing Sol continues retained eligibility/slot retention and lineage proofs
serially, with no new reviewer or campaign.

Parent Copy-journal verification: `experiments/supervisor-stage2-parent/driver-copy-journal-verification-v1.json`,
SHA `390fc4a179c6d1083623549a18658bf70e1ed87396cef4a48faba1b4370544e6`, 1,932 retained bindings across Core/Calls/Events.
event_copy_journal_frame assumes CopyTargetSupport and retained post-Copy, yielding structural PauseFrame; event_copy_eligible_frame fixes eligibility. Not reload-pause/bootstrap closure, flying-slot converse or retry lineage.
Existing native owner handle confirmed running; no restart. Later owner-reported
CopyEligibility/CopyIntent passes remain distinct from this parent verification.
No new campaign, reviewer or ABI/runtime release.

Parent Copy-inverse verification: `experiments/supervisor-stage2-parent/driver-copy-inverse-verification-v1.json`,
SHA `90f0ef438dc3b06d6aeeb18978a8589eef7f67f79f985af6a0b8edfa47bdb2da`, 671 retained bindings, current source and
exit-zero/empty log; receipt
`4d562a52ba785895556e1817efdbb813b87e1b7cb1c30552bd48e14051d1488b`.
boot_trace_pending_copy_intent: arbitrary checked-boot events with internally discharged support yield exact token/origin/current flying retry slot for retained Copy. Parent read full DriverCopyIntent; imported bodies not reread this check. No physical-copy, non-ack history or whole acceptance claim.
Existing owner continues remaining retry histories and campaign preparation;
frozen evidence remains immutable. This does not authorize a new campaign run,
reviewer or runtime release.

Parent managed causal-history verification: `experiments/supervisor-stage2-parent/driver-managed-causal-history-verification-v1.json`,
SHA `d4615b17702f441039075035d9da5371b86f0cdf3bf1fec364d2c8663d7814af`, 917 retained bindings/current source,
exit-zero and empty compile log; receipt `77dd38dc4e62c5b639589821c19e04a4beaa3c51f1f8fdb330cb279c27e95d6d`.
Exact arbitrary checked-boot nonack record causal chain earned, without oracle/current-validity/physical-readiness premise. Parent read full CausalHistory, Records, Transitions and Delta; other imported proof bodies not reread. Historical launcher-only provenance retained, no retroactive shared-library claim. Not whole acceptance or campaign execution release.
Existing owner continues public consequences and campaign preparation only.
Future invocation pinning must bind actual compiler and four shared libraries
before/after; historical receipts are not rewritten or retroactively promoted.

Parent retry bounds/readiness verification: `experiments/supervisor-stage2-parent/driver-retry-bounds-readiness-verification-v1.json`,
SHA `4fbb8355306a6ed28f01d1487fc582bb77af09a23c3e393dd51da471fa0c66c3`, 1,854 retained bindings across `DriverRetryHistoryBounds` and `DriverRetryReadinessHistory`, exit-zero and empty compile logs, with `bin/lean` plus four shared libraries bound before/after/before-publish via `driver-check.py`. Full `DriverRetryHistoryBounds` and `DriverRetryReadinessHistory` read. Establishes `boot_trace_managed_history_bounds` (`0 < retry.attemptsIssued` and `retry.attempt.nonce < nextNonce` across all retained `managedRetry` records including waiting/exhausted), `managed_reissue_fresh_token`, and `boot_trace_managed_readiness_history` (`ready` → actual `.external (.resume key)` origin; repeated `flying` → actual fresh reissue plus earlier waiting-key resume of predecessor). Remaining public Driver consequences, whole-driver audit and campaign preparation proceed via `claude-opus-5-5` while Codex quota is exhausted; no campaign execution or runtime release yet.

Parent public-consequences, whole-driver audit and frozen campaign-plan verification: `experiments/supervisor-stage2-parent/driver-public-consequences-audit-verification-v1.json`,
SHA `b294368be681b9a133cf3ebd53fc823164212ad3a2bf9018437f649d6ba4e62b`, 8,158 binding checks across 4,989 unique files (`bin/lean` + four shared libraries bound before/after/before-publish; all 5 new additive modules exit-zero with 0-byte `compile.log`; 3 failed attempts preserved with `compile.log` and `PRUNED.json`; 11 historical non-empty `compile.log` linter warnings recorded explicitly; core accepted-stage2-report100 sources verified byte-identical). Full `DriverAckReadinessHistory`, `DriverPublicSlots`, `DriverPublicConsequences`, `DriverWholeWitness`, `DriverWholeIntegration`, and `DRIVER-CAMPAIGN-PREP.md` read. `driver-public-audit-v1.json` (`34ca18382c677b0c227bdb9327e2ddf3684824248507e3bec8865b888e22bd26`) audits 128 `#print axioms` subjects and enumerates all 2,285 `Driver*` theorems across 305 modules with zero `sorryAx` or non-standard axioms. `driver-campaign-plan-v1.json` (`a65fceeac2015c5f937ca3e5f43463f66a217607a8818737dc0a91a8f9f2c296`) freezes 43 behavioral discriminators and 33 mutants without execution, identifying `M05/M11/M15/M30` as proved-equivalent defense-in-depth guards on reachable states and `B-01/B-02` as blocked on unimplemented `nextInternal : State → Selection` and `advance : State → Result` (still comment-only in `DriverTypes.lean`). Implementing additive `nextInternal` and `advance` (per lines 515–555) is required before unblocking `B-01/B-02` and executing the Driver campaign.

Parent `DriverAdvance` counsel disposition (adopting Fable 5.2 `fable-driver-nextinternal-advance-counsel-v1`):
1. **Additive implementation (`DriverAdvance.lean`):** Author theorem-free `packages/lakeport-session/LakeportSession/Supervisor/DriverAdvance.lean` importing only `DriverReceive` (leaving all 305 existing `Driver*` modules, 35 accepted core Stage 2 modules, `DRIVER-CAMPAIGN-PREP.md`, `driver-public-audit-v1.json`, and `driver-campaign-plan-v1.json` byte-identical). Keep one conjunct per line on mutant-targeted guards so mutant anchors are unique, and include `DriverAdvance.lean` as the 8th extracted runtime module in the v2 campaign harness.
2. **Adopted design decisions (`D1`–`D5`):**
   - `D1` (no hold at `validated`): when the activation seam at `.validated` is blocked by host/composition state, admissible ordinary lanes (`copy`, `drain`, `delivery`) run (and `delivery` invalidates the cut via `invalidateCut`), preventing service deadlock when host idleness depends on delivery and preserving `stop_is_maximal`.
   - `D2` (ordinary work before `cut`): `idleSelect` orders `activate > (copy, drain, delivery) > cut > blocked > seamStop`, because `.loaded` survives ordinary work whereas cutting with a deliverable completion pending destroys the candidate if the host is busy at `.validated`.
   - `D3` (`Wait.observer` stays reserved): record `never_wait_observer : ∀ s, nextInternal s ≠ .wait .observer`.
   - `D4` (explicit seam scope): prove `automatic_seam_activation` / `activation_only_at_seam` and `automatic_seam_cut` / `cut_only_at_seam` over explicit `ActivationSeam` / `CutSeam` structures plus a `decide +kernel` checked-boot trace witness; record reachable-state `CutFrame` seam stability as an explicit non-claim until `CutFrame` is proved.
   - `D5` (`M30` reclassification + `M05/M11/M15` proof-equivalence accounting): kernel `abortCandidate` retains the current-binding checkpoint flight through its filter and succeeds when `DriverReceive`'s flight guard is dropped, so `M30` is reclassified in `driver-campaign-plan-v2.json` as a required behavioral kill under `D-SC3` (not equivalent). `M05`, `M11` (backed by a new public checked-boot theorem `ack_waiting_or_ready_below_max`), `M15`, and redundant selector conjuncts (`M35`, etc.) are recorded separately from behavioral kills with both raw-state unit kills (labeled unreachable-by-boot) and proof-kill evidence (`selection_sound` / public slot theorems); unexplained survivors are hard blockers.
3. **Finite-cleanup correction & laws (`B-01`, `B-02`):** The 2-step bound holds on `advance` (not raw `executeInternal`, because tier 0 `flight.isSome || copying.isSome => .wait .pending` withholds `revertPending` while the activation patch flight is pending, and `ackSelect` prechecks `capacity s.core ⟨0,0,0⟩`). Prove trace embedding (`advance_run`, `advance_state_trace`, `step_embeds`, `drive_eq_trace`, `drive_invariant`), all-state soundness (`selection_sound`, `advance_error_none`, `advance_progress`, `advance_productive`, `stop_is_maximal`, `never_wait_observer`, `revert_only_when_dead`), `B-01` seam laws, and `B-02` strict `internalMeasure` decrease (`2 → 1` on `revertPending`/`abandonCut`; `1 → 0` on `activate`/`cut`/`ack`/`drain`/`delivery`/`copy`, yielding `internal_run_bounded : (advance (advance (advance s).state).state).progress ≠ .continue` and tight 2-step checked-boot witness `D-AD8`).
4. **Authorized scope (`supervisor-driver-advance-and-campaign-v1`):** Author `DriverAdvance` + proof/witness/integration modules (`0`-byte `compile.log` via `driver-check.py`), emit `driver-public-audit-v2.json`, freeze `driver-campaign-plan-v2.json` (`v1` rows carried byte-identical + `D-AD1..D-AD12` + `M34..M49`), and execute the full baseline + mutant campaign into `driver-campaign-results-v2.json` ready for parent verification and independent review.

Parent `DriverAdvance` v2 campaign review & Plan v3 closure disposition (`M09`, `M26`, `M20`):
1. **Preserved v2 evidence (immutable):** 17 new additive modules (`DriverAdvance` theorem-free `abf93b73...` through `DriverWholeAdvanceIntegration` `84959c89...`) compiled exit-zero with 0-byte `compile.log`; `driver-public-audit-v2.json` (`af640c169c21d8ae2e742e65167013a1eb29cf700e15074bb10777f77f9cbd40`) covers 322 modules and 2,579 `Driver*` theorems (323 explicit `#print axioms`, 0 `sorryAx`, 0 violations), closing `B-01` (`automatic_seam_activation`, `automatic_seam_cut`), `B-02` (`internal_run_bounded`, `internal_settles_false`), `M11` (`ack_waiting_or_ready_below_max`), `M05` (`boot_trace_control_flight_zero`), and `M35` (`boot_trace_snapshot_matches`). `driver-campaign-plan-v2.json` (`9be1f691...`) and `driver-campaign-results-v2.json` (`c2dc0197...`, 60/60 baseline pass, 43 behavioral kills, 4 proved-equivalent defense-in-depth `M05/M11/M15/M35`, 2 unexplained survivors `M09/M26`, 1 designation gap `M20`) are preserved untouched.
2. **Parent decisions on the 3 open v2 items (for additive Plan v3 / Results v3, zero changes to the 8 runtime modules):**
   - **`M09` (`M09-resume-ignores-liveness`):** Prove the missing checked-boot waiting-key-liveness invariant (`boot_trace_pending_keys_exact : pendingRetryKeys s = waitingKeys s` on every checked-boot trace) in new additive proof module(s) so `M09` meets all criteria for `proved_equivalent_defense_in_depth` alongside its existing `RU-M09` kill and Phase B `DriverQueries.pending_key_exact` proof kill.
   - **`M26` (`M26-accept-retains-delivery-record`):** Do not reclassify post hoc in v2; instead, prove the checked-boot equivalence theorem in an additive module showing `adoptCore` already clears the delivery retry record when an accepted delivery reply records the delivery (`deliveryLive` becomes `false`, dominating `acceptCall`'s delivery filter on checked-boot traces), freeze `driver-campaign-plan-v3.json` adding raw-state unit row `RU-M26` and `M26`'s Phase B target + equivalence citation, and execute `RU-M26` + `M26` Phase B proof kill.
   - **`M20` (`M20-adopt-drops-fault-state`):** Approve updating `M20`'s designated `required_kills` in `driver-campaign-plan-v3.json` from `["D-EX5"]` to `["D-EX3", "D-AD9"]` with explicit provenance documenting why `D-EX5`'s stale input flight blocks before fault-state inspection while frozen checked-boot rows `D-EX3` and `D-AD9` kill `M20` directly.
3. **Authorized v3 completion scope:** Keep all v1/v2 plans, behavioral/Phase-B records, `DRIVER-CAMPAIGN-V2.md`, `driver-public-audit-v2.json`, and the 8 runtime modules untouched; add the `M09` + `M26` proof modules, re-root `DriverWholeAdvanceIntegration` and emit `driver-public-audit-v3.json`, freeze `driver-campaign-plan-v3.json` (61 rows: 55 checked-boot + 6 raw-state unit), run the fresh 61-row × 49-mutant behavioral pass (`driver-campaign-v3-behavioral.json`) plus `M26` Phase B proof kill (cryptographically verifying and binding the 5 unchanged ancestor-cone Phase B kills `M05/M09/M11/M15/M35` from `driver-campaign-v2-phase-b.json`, or re-running fast ones), and emit `driver-campaign-results-v3.json` + `DRIVER-CAMPAIGN-V3.md` reaching `43` designated behavioral kills + `6` `proved_equivalent_defense_in_depth` + `0` `unexplained_survivors`.

Parent `DriverAdvance` & Campaign v3 closure verification: `experiments/supervisor-stage2-parent/driver-advance-and-campaign-v3-verification-v1.json`,
SHA `3d93907a594b632e9cd0b1fba775c2b6fc659bb32f6b666fb997d4280919b67a`, 1,535 unique files re-hashed with 0 mismatches across all 334 `Driver*` modules (sources + receipts + `.olean`s), the 518-file accepted Stage 2 base manifest (`c75e8589...`), the 5 toolchain binaries, and all v1/v2/v3 audit & campaign artifacts. Full `DRIVER-CAMPAIGN-V3.md`, `DriverAdvanceKeyLiveTheorem.lean` (`boot_trace_waiting_keys_live`, `boot_trace_pending_keys_exact`), `DriverAdvanceAcceptDelivery.lean` (`accept_call_drops_replied_delivery`), `DriverAdvanceAcceptEquivalence.lean` (`boot_trace_accept_delivery_dropped`, `boot_trace_accept_delivery_filter_redundant`), and `DriverWholeAdvanceIntegration.lean` (`whole_advance_productive`) read. All 29 new `DriverAdvance*` modules have 0-byte `compile.log`s; `driver-public-audit-v3.json` (`199c4021afb35481e062e345a044f4d22b8c99227e94546fe6cbcc0ad5ec105e`) covers 334 modules and 2,732 `Driver*` theorems (449 explicit `#print axioms`, 0 `sorryAx`, 0 violations); `driver-campaign-results-v3.json` (`acdce412b1daf5afe0d8405c8b6d8c6791702681cc25076ca215b66fa5d36c48`) passes 61/61 baseline rows with **43 designated behavioral kills**, **6 proved-equivalent defense-in-depth** (`M05`, `M09`, `M11`, `M15`, `M26`, `M35`, each with raw-state unit kill `RU-*` AND Phase B proof kill), **0 designation gaps**, and **0 unexplained survivors**. Released for independent adversarial review (`claude-opus-5-5`, read-only on `packages/lakeport-session/`) before whole-`Driver` pure model acceptance; physical host/app port wiring remains a separate integration gate.

Independent review & Report 131 pure-model acceptance with explicit qualifications (`docs/implementation/131-supervisor-driver-model-acceptance-with-qualifications.md`, SHA `154891bcfa434b4d61b5d853430829f9b27534d5d9086a964699c3c7671e9f47`; reviewer receipt `experiments/supervisor-stage2-parent/independent-review-driver-v3/review-receipt-v1.json`, SHA `6ee41e615d87425b6922f17aece49b3b968148711aa280c0af8e02a3d76c3190`, binding pre-disposition `39-session-coordinator.md` `44650945...`; reviewer report `REVIEW.md`, SHA `38c8632d...`; supplementary probes preserved in `independent-review-driver-v3/supplementary/`):
- Independent `claude-opus-5-5` reviewer rebuilt all 334 `Driver*` modules from source (`lean -j1`, 325/334 `.olean`s byte-identical, all 334 exit `0`), independently verified `#print axioms` across 233 subjects (`{propext, Classical.choice, Quot.sound}`, 0 `sorryAx`, 0 `ofReduceBool`), verified the 8-module runtime extract, formally proved function-level checked-boot equivalence `rv_M05..rv_M35` (closing `M15`'s prose-coupled kernel step formally) and `drive`-level equivalence `rv_drive_M10/M16/M28/M30`, and passed `7/7` new scenarios (`SC1..SC7`) plus a `16,400`-state property fuzzer (`0` violations across 8 proved laws). Verdict: `recommend-pure-driver-model-acceptance-with-qualifications` (`0` P0, `0` P1, `2` P2, `9` notes).
- Under Report 131, the pure Lean `Driver` + `DriverAdvance` state-machine and selector model is **accepted with preserved qualifications**: (`P2-1`) `"0 unexplained survivors"` scopes strictly to `M01..M49` while reviewer extra mutants `X1`/`X3`/`X4`/`X8` require adding `SC3`/`SC6`/`SC7` + host-busy-at-loaded cut + post-activation serving (`N6`) rows in any future campaign revision; (`P2-2`) Phase B kills on `M05`/`M11`/`M35` are proof-script fragility rather than semantic refutations (`proved_equivalent_defense_in_depth` rests on `rv_M*` + `RU-*`); (`N2`–`N5`) absorbing parks (`observerOverrun` with non-empty queue, exhausted delivery/drain/copy retries) require explicit outer-host restart handling. Reachable-state `CutFrame` seam stability (`D4`), mechanical typed wire/LP2 port bridging, readiness-port truth, physical failure isolation, and persistent-session restore remain explicitly outside this pure-model acceptance.

