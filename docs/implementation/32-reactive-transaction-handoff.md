# M1/M2 reactive transaction production integration handoff

Status: design handoff, 2026-11-10. This document proposes the next executable module; none of its new APIs or obligations is compiled or discharged. It does not close M1/M2, S2, G-F, G-P, renderer, Wasm, native, HMR, or full-framework gates. Read with architecture, implementation-roadmap, research/08, renderer report 21 and signal report 27. M2 non-memo reference comes first; M3 starts only after interface freeze and requires observational refinement. No cache may become domain authority.

## Inspected baseline and limits

Read-only inspection at 03:27 UTC, working-tree HEAD `dcb2534b0b2db7ca3d2ad17430ce105c915cf810`. Workers were actively editing; HEAD alone does not identify these working files. SHA-256 at inspection:

| File (repository-relative) | SHA-256 |
|---|---|
| packages/lakeport-core/Lakeport/Core/Transition.lean | 7b5e1e0a68042c1cd0115d3e73884e2fb24a97079b22f506d7a5ce42dc77d28f |
| packages/lakeport-core/Lakeport/Core/View.lean | b0a4f4fd5fc4184fe8b2dd5711b6e2f85e198ff027cc85ba4210608c2fee90b9 |
| examples/core-v0/App.lean | b6c899c434dfdba10fe987a3c8f5e1f28ba12f95013650756ccae48e908b328a |
| examples/core-v0/Candidate.lean | 25950d11729965c8ce9d8835c7adfd17ebd4e34c6e6bbd2118de5f8a3cd3a737 |
| examples/core-v0/ViewApi.lean | 1d37108cf6bf15ac40f73433df2c826ca93f25b7c06b8578fa6ad3041a156341 |
| packages/lakeport-signals/LakeportSignals/Graph.lean | b656913933a6ea6f748adfba1543c84ec0a7c829e5f6864854456171ae094392 |
| packages/lakeport-signals/LakeportSignals/Activation.lean | 4d1c2ebb7ad28494cacf69c221e41b37ad700a6258339df468c431851995cec0 |
| packages/lakeport-signals/LakeportSignals/Semantics.lean | f78ff94dc16ade2f59b7b7c8c7f6bf47dd568baf25d35d0b7df06389cfd2f6af |
| packages/lakeport-signals/LakeportSignals/Fuel.lean | 95a8c04939defd83b3c62924fcb753807aa99506ddecf8792db26071330245a5 |
| packages/lakeport-signals/LakeportSignals/Handles.lean | 40c7e801e500b79b0f906dd6448bd790290da2a8a923d6a2e6d86b6a404ef951 |
| packages/lakeport-signals/LakeportSignals/Data.lean | 669e18d73ca7b36e0f950020fa425eba7250b11ebd729330c241caa1289b1d45 |
| packages/lakeport-signals/LakeportSignals/Read.lean | feea0032fe1caf403f1b2bd330712364f2d22be749eb2591b855dfebed559642 |

The concrete consumer is `AppSlice` in App.lean; the richer row-resource consumer is `AuthoringCandidate` over `AuthoringTrial` in Candidate.lean/Interface.lean. The brief’s transition/consumerApp refers to these existing transition and consumer modules. This handoff used source inspection only: no builds, downloads, remote or device operations, or claims about current worker proof receipts.

## Reuse the actual boundaries

Use unchanged `Lakeport.Prepared S C`, `Output S C Error`, `commit`, and their exact-old/empty-command rejection lemmas as the outer shape. They currently protect only the supplied S: instantiating S with domain state alone cannot roll back graph/owner/observation allocations. `publishChecked` validates `view p.state` before publishing but has no graph demands, fuel or observer queue. Extend the preparation pipeline, not the meaning of its existing theorem.

Use `Graph ds`/`Cell ds`, full `RawHandle`/`TypedHandle c`, `Authority`, `issue`, `dispose`, `resolve`, `WT`/`Val`, `ReadM`, `CheckedRegistry ds ep`, `activate`, and the independent `Ev` family unchanged initially. `Graph.WF` and `ActivatedGraph` are separate: structural typing is insufficient for declaration compatibility. `checkNodeParameters` alone admits neither a code signature nor an activated graph. `Authority.Valid` is weaker than all required production identity/lifetime invariants and public constructors are not runtime sealing.

`ValOf`, `EvNode`, and `RunBody` define reference meaning without evaluator/cache results. `Res` distinguishes `outOfFuel` from `Outcome.fault`. `evalFuel` has an intentionally empty root `direct`; its footprint is transitive. Node direct edges must later come from `EvNode`/`runNode`, including successful prefixes and failed reads. A footprint is not a directed edge map. Initial M2 needs no retained dependency cache to evaluate correctly.

## Smallest coherent executable seam

Add a pure integration package above core and signals, importing neither host nor renderer. Begin with a concrete `AppSlice` adapter and typed view-input schema, then generalize only the demonstrated seam. Keep `AppSlice.prepare` as canonical domain transition; do not compose `hostStep` as an already committed inner transaction. For the row-resource consumer, factor its existing preparation logic out of `AuthoringCandidate.step` so outer validation can reject all staged work. The current `publish`/`baseAction` are local pure computations, not permission to notify or issue effects early.

A committed aggregate contains canonical domain, retained graph, owner/subscription records, graph allocation authority, current first-order observations/view inputs, validated tree, and queued subsequent transactions. The tree is derived presentation, never another domain store. Registry declarations are immutable checked code for one module epoch; retain named node instances and data parameters only. The checked registry's static body functions and transient `ReadM` activation are executable code, not serialized checkpoint values.

Graph source cells do duplicate *projections* of canonical state in the current Graph representation. Make this explicit and prove coherence: every domain-backed source's stored available term equals its named projection of the same committed domain, with matching output code and full issued identity. Auxiliary source roots must likewise have one named canonical owner. No public set-root operation may update these independently. Every transaction derives all affected projections, or rebuilds the finite source mapping, from its final staged domain; a projection omission is a rejected candidate, never a stale successful observation. A source setter for app state must be an admitted domain action. `Graph.WF` alone does not express this invariant.

Concrete initial sources: count `.nat`, draft `.string`, submitted `.option .string`, rows `.list (.prod .nat .string)`, nextKey `.nat`, pending `.bool`, answer `.option .nat`, and first-order epoch/ticket fields. Source-backed routes use the canonical epoch. The richer consumer additionally projects row tickets and answers. Encode/decode with explicit `UserTypeRepr` witnesses where appropriate; current `Term`/`DataCode` already represent these values. Do not deserialize proof fields such as count bounds or unique keys; domain preparation owns their validation.

Demand a named finite list of typed targets (a dependent pair of DataCode and TypedHandle, with application target tags). Derived examples include counter enabled/text, form error, ordered row display data and pending/answer status. Decode these outputs into a concrete first-order `AppViewInputs`, then construct the existing `View Event Field` and invoke `checkView`. Prove inputs agree with direct canonical projections, and prove the constructed tree equals the intended app view. This makes signals participate in rendering instead of merely running beside `AppSlice.view`. Event/Field values remain typed Lean data in the tree; do not require `.function` in DataCode or retain callbacks in graph parameters. Construct routes using current canonical epoch, `AppSlice.route` and View.map; host raw strings still pass existing typed field decoding/admission. M2 does not decide DOM incarnation, composition, caret, byte-codec or renderer handle admission.

## Proposed public surface (uncompiled)

Names below are new design names, not claims of available Lean definitions:

```text
initializeApp : AppSlice.State -> fuel -> Except TxError CommittedApp
prepareApp : CommittedApp -> Batch AppSlice.Event -> fuel
           -> Except TxError (Lakeport.Prepared CommittedApp AppSlice.Command)
stepApp old batch fuel := Lakeport.commit old (prepareApp old batch fuel)
readCommitted : CommittedApp -> TargetId -> Option ObservedValue
enqueueObserverAction : ObserverId -> AppSlice.Event -> SubsequentInput
```

`Batch` is first-order `event | batch (List Batch)` flattened in order. No function-valued batch builder or public mutable graph/root setter escapes this API. `CommittedApp` must carry/provide evidence of domain/source coherence, graph structure, activation compatibility, live owner/subscription admission, and exact view-input/tree agreement. Concrete constructors/checkers and executable preparation must establish these facts; an abstract record of law fields does not implement them. Public raw model types may remain inspectable for proofs, but the runtime entry must validate imported data and offer no trusted bypass. The queue operation describes an input to the pure supervisor; it does not perform callbacks or IO.

`TxError` must preserve distinct domain rejection, graph/admission rejection, semantic Fault, fuel exhaustion, invalid view and explicit resource failures. Existing `AppSlice.Error` (cap, required, staleReply, etc.) remains an outer transaction rejection for existing app behavior. A domain error intentionally represented as an ordinary typed result sum in a derived signal is instead a value and may render an error view. Do not turn Fault or outOfFuel into such a value, catch them in ReadM, publish a placeholder view, or reuse the last good signal as silent fallback. Resource limits do not bound arbitrary pure body computation or prove wall-clock responsiveness.

## One staging/publication protocol

1. The host performs existing phase/one-flight/transport admission before invoking a domain transaction. Admit the incoming domain envelope against committed identity and flatten nested batch structure. Fold `AppSlice.prepare` over one private domain candidate in order, accumulating commands without issuing them. Read operations during preparation see committed base plus the current staged domain projections; nested batches create no commit or observer boundary. Later failure discards earlier staged events and commands. Lifecycle events must recheck subsequent event epochs against the new staged epoch.
2. Stage declaration-instance, source, owner, subscription and authority changes together. Within an unchanged graph/module epoch, successful issuance advances the frontier, issued identities are never reused, disposal is monotone, and live ownership is checked. Row removal stages cancellation of row tickets/subscriptions and prevents late reply admission. Map domain owners/lifetimes/reload to signal graph/module epochs explicitly; those Nat fields are not interchangeable by coincidence.
3. Establish source coherence, Graph.WF and ActivatedGraph for the candidate. Registry changes are checked as a whole immutable universe. A new module epoch rebuilds compatible nodes and reissues graph identities; it does not edit a checked registry in place or cast old handles. Full HMR activation/migration remains M6. Initialization follows these same checks before exposing a usable instance.
4. Evaluate target demands against this one candidate graph and registry, non-memo. Use one transaction budget: `valAt g R depth [] target remaining`, threading each returned `rem` to the next target. Use a fixed initial depth bound for this evaluation, no budget reset per target; alternatively encode ordered demands as one ReadM body with `evalBodyFuel` and explicitly account for its added read charges. Freeze the selected cost policy and prove aggregate remainder monotonicity and per-target reference correspondence. Calling `evalFuel initialFuel` independently for every target violates the proposed total transaction limit.
5. Decode all demanded values, construct view inputs/routes and validate the complete tree. Any demanded fault, exhausted budget, invalid decoding, malformed graph or failed view validation rejects the aggregate. Demand-dependent dynamic branches evaluate only actual reads: an unused cyclic/stale branch is not rejected for being syntactically present. A demanded cycle uses full identities and current active stack. Nested fault observations are stack-dependent; do not infer general fault cacheability from successful stack weakening.
6. Produce one Prepared aggregate plus ordered candidate commands. Publish domain, graph, owner/ticket/allocator state, observations and checked view as one local candidate. Notify no observer before the outer publication boundary. A rejected transaction returns the exact old aggregate and zero *new* commands; diagnostics may report failure externally but cannot mutate old graph/frontiers/queue. Already-held commands from an earlier host commit remain held.
7. The host adapter stages this aggregate as renderer Machine's D, builds replica/operations, then applies existing capacity/copy/admission gates. Do not irrevocably notify observers when pure M1 preparation returns: renderer allocation or reply capacity may still reject it. Actual application publication is conditional on the host's existing accepted ABI result. Presentation ack releases held commands once, under host generation/commit checks; M2 must not release or restamp them. Physical application failure follows existing host remount/retire policy, not a fictional rollback of external effects. Exact-old reactive rollback quantifies the complete reactive aggregate, not every surrounding host protocol field: domain denial may still produce NoCommit with accepted physical-text/composition observations and corrective presentation operations under renderer report 21. Transport/resource/capacity rejection has its separate entire-old-host-state guarantee. Returned candidate commands become host-held commands only on accepted commit; only matching ack produces issued/released commands.
8. After accepted publication, observers read the committed aggregate. An observer write is queued as a subsequent transaction and is never executed recursively inside the current stabilization. Define deterministic observer/subsequent-input order and owner re-admission when dequeuing. The host supervisor controls callback execution and bounded queue policy; M2 supplies pure order/trace semantics. Disposal before a queued callback executes denies it. Any queue growth/resource failure needs an explicit policy, not partial dispatch.

Allocator rollback is safe only while candidate handles/tickets never escape: no observer, command executor or host sees them before acceptance. A rejected candidate may restore nextIndex/serial/nextKey exactly; reusing such an unpublished tentative index does not reuse an issued public identity. A successful allocation or disposal cannot be undone within the same live epoch. Prove this exposure distinction alongside frontier monotonicity rather than claiming both unconditional monotonicity and exact rollback.

## Required proof and acceptance inventory

The next implementation must supply actual definitions and proofs, not assumptions named after goals:

* Executable stage checks establish domain/source coherence, graph WF, activation compatibility and live-owner/subscription invariants; initialization has a reachable success witness.
* Flattened batch execution equals ordered private folding; any rejection restores every reactive field and returns no new commands, including after intermediate request, allocation, disposal and declaration changes.
* Multi-target evaluator results correspond to independent ValOf/RunBody derivations on the same candidate, preserve target order and use one decreasing budget. Fault order and initial stack are specified. No evaluator result appears in the definition of the oracle.
* Accepted observation inputs and CheckedView are exact projections of that same domain/graph; no diamond can mix snapshots. Route payload types and current epochs are preserved, keys retain owner/lifetime identity through reorder, and removed/replaced owners cannot receive stale events.
* Successful owner disposal invalidates ticket/subscription admission and queued callbacks; source availability and handle liveness are distinct. Epoch replacement invalidates old graph identities. Stable-epoch issuance/disposal is monotone; failed staged allocation is unexposed and restores old frontier.
* A pure publication trace contains one accepted snapshot and one observer phase; observer writes appear only in later transaction IDs. Host refinement separately connects candidate acceptance, reply copy, held commands, ack and release without duplicate issuing.

Acceptance uses the real app, comparing independent expected domain/view/command/owner traces, not only two wrappers around the same implementation. Freeze explicit expected results before mutants. Include:

| Workload | Required discriminator |
|---|---|
| Counter reaches ten, then increment | Successful increments render new count/enabled consistently; cap rejects exact old aggregate, no new commands. All-error implementation fails positive witness. |
| Name edit Ada, submit; blank submit | Typed field edit propagates source/form inputs; accepted submitted name; blank rejection preserves reactive state while host NoCommit may retain physical-text observation. |
| Reverse rows; remove 1; append nextKey | Order updates with stable surviving identities; deleted key is not reused; row signal/subscription disposal and nextKey are coherent. |
| Request, request again, old reply, current reply | Exactly admitted ticket updates pending/answer; stale reply cannot mutate graph or observations. Commands remain candidates until host acceptance and held until ack. |
| Request then fuel/view/resource failure in same batch | Serial, pending, graph, issued/disposed sets, frontiers, queue and observations all restore; no new fetch. Existing host-held fetch is untouched. |
| Dynamic branch, diamond, cycle | Successful branch switch changes only demanded observations; unused bad branch does not abort. Demanded cycle aborts. Diamond publishes one coherent final snapshot. |
| Nested batch with request then late failure | No intermediate publication/observer/command release; equals flattened rejection. Successful nested batch publishes once. |
| Two costly targets | A budget sufficient for either alone but insufficient for both rejects. Reset-per-target mutant must fail. |
| Observer writes; disposal before queued delivery | First observer sees committed snapshot; write executes in next transaction; removed owner cannot receive queued callback. |
| Declaration/epoch mismatch and malformed projection | Full activation rejects wrong code/output/owner/generation/module epoch; coherence rejects typed-but-stale source. |
| Presentation ack/capacity rejection | Reactive candidate cannot bypass one-flight admission or release commands; capacity-rejected ack retains old held batch; valid fresh ack releases once. |

Named mutants must include stale projection retained after successful domain edit, partial state/graph commit, early fetch issuance, reset fuel per target, nested inner publish, recursive observer write, full-handle comparison replaced by index equality, owner disposal omitted, ticket/frontier advanced on failure, typed field routed under old epoch, invalid view replaced by empty tree, and transitive footprint treated as node direct edges. The last mutant belongs to edge-recording work when that exists; M2 must first discriminate a trace where root direct is empty and nested node/body direct reads are nonempty. For dynamic edge replacement, later distinguish A→B→C from A→C and branch replacement from edge union. M3 must refine these observations, errors, scheduling and disposal semantics, including stack-sensitive fault restrictions; passing differential tests alone does not discharge refinement.

## Freeze and parent decisions

The parent launch disposition below supersedes the earlier event-only Batch,
retained-graph and unspecified queue proposals. Those earlier sections remain
design history, not alternate production semantics.

Before coding fan-out, parent integration ownership must settle the aggregate/publication owner and package import direction; the exact TargetId/AppViewInputs schema; whole-batch rejection and lifecycle-event admission policy; fixed-depth/threaded-budget cost convention; deterministic observer order/queue resource policy; source-coherence checker versus proof-preserving reconstruction; and mapping of app owner/lifetime/reload to graph/module/namespace/generation. Host-domain NoCommit and accepted physical observation must retain the renderer's existing distinction. These choices require parent architectural disposition; none is an excuse to relax atomicity, silently substitute caches/JavaScript/remote execution, or declare the full framework finished.

Implement this seam serially against frozen M2 APIs, then run the real counter/form/list/async consumer through it and the independent acceptance corpus. Only after checked evidence, source-bound receipts and independent review freeze the interface for larger independent modules. Full services, persistence/HMR, renderer conformance and target execution remain on the staged roadmap. Logical reference proofs are not native/Wasm runtime conformance receipts.

## Parent launch disposition after Fable review

Adopted 2026-11-10 after the initial integration counsel and queue/retention
correction review. Counsel was reasoning from supplied context, not a build.
The independent [review 33](33-signal-reference-review.md) accepts the frozen
signal reference in report 27: source-manifest SHA-256
`c240ff6a6697b889324375fc5b5debbd4003d48dd0ce21bd1373a53d75d779db`.
This is the read-only upstream dependency for the next module.

### Canonical state and transaction reads

Build `Lakeport.App` above core and signals, with no host dependency. The
canonical domain plus handle table determines `graphOf`; retain no second graph
authority or memo cache in this increment. Prove coherence, Graph.WF and
ActivatedGraph separately, with concrete app instances and executable checks.
An abstract record assuming the desired laws is not their implementation.

Use transient `TxnM` with pure, dispatch, read and reject constructors. Reads
reuse ReadM and observe the post-dispatch staged state. Bind flattens nesting;
there is one final view/observer settle and one candidate. Use one fixed depth
and threaded step budget for intermediate reads and final demands. Prove the
bind law, staged-read correspondence, read frame, event-fold/command-order
correspondence, budget properties and exact-old rejection. No event-only
substitute. Retained data and TxnRef parameters are closed Terms with no
function fields; Type 1 alone proves no representation property. Static named
registries and transient continuations may contain functions.

Distinct module/graph epochs and transaction/commit identifiers remain explicit.
Surviving row identities retain handles; new identities allocate fresh handles;
owner removal invalidates later reads and callbacks. Abort restores the old
table and allocator. A reload creates a fresh graph epoch. Runtime epoch
authority and reload execution remain separate gates.

### Queue publication and diagnostics

`runQueued` pops only inside preparation, then executes against that popped
base. It returns exactly one outer Prepared. Inner failure produces
`Committed adminConsumed`: domain, table and view equal the popped base, head
removed, commit identifier incremented once, job budget decremented, zero new
commands. For an actually executed observer attempt, the staged base also sets
that subscription's lastAttempted to the value supplied to the attempt; this
metadata change survives an inner failure only when the outer candidate is
accepted. A skipped dead-owner or zero-budget job does not make that update.
The diagnostic is in the outcome, not retained
state. Host capacity/resource rejection preserves the entire old aggregate,
including the old queue. There is no published intermediate pop.

Internal TxnFault may contain handles; ExternalAbort contains only category,
step and SubjectDesc (`none`, `oldLive h`, or transaction-local `tentative k`).
No free-form diagnostic string may smuggle a handle across this boundary.
Prove that handles in sanitized output are live in the pre-attempt table.
Only ExternalAbort may reach the external encoder. Internal proof/model
declarations may mention TxnFault; the application/host facade must not expose
it. This is accidental-exposure prevention, not handle unforgeability.

Each accepted outer transaction advances CommitId once, including administrative
consumption. Deferred physical captures revalidate liveness/incarnation rather
than CommitId equality. Use Nat identifiers in the pure model; any finite-width
deployment bridge must reject exhaustion terminally, never wrap. Terminal
readiness takes precedence over queue/idle rules. Thus empty-queue iff
acceptExternal and nonempty-queue iff deferred statements require an enabled,
nonterminal premise; do not prove the contradictory unconditional versions in
the schematic counsel.

### Observers, progress and readiness

Seed new subscriptions during final settle using the final graph and threaded
budget; enqueue no registration reaction. Compare old-live subscriptions in
ascending SubId order, drop removed owners/dead targets, update lastSeen and
enqueue a named reaction on a changed value. Domain-error values are data;
semantic faults remain aborts. A failed queued job is consumed with a diagnostic
and does not rewind lastSeen: at-most-once attempt, never at-least-once delivery.

Allow at most one pending dirty marker per live SubId/incarnation. Keep
lastAttempted separately from lastSeen, seeding both at subscription. Derive the
named reaction from (lastAttempted, lastSeen) when the job executes; replacing
only the most recent delta would incorrectly report 1→2 when the observer last
attempted 0. Pending order is first dirtiness, with new markers appended in
canonical settle order. Equal pairs remove a marker inside the accepted settle
candidate; 0→1→0 therefore produces no attempt and spends no job budget.
Unsubscribe removes its marker in the same commit and SubId incarnations are
not reused. Consequently `q ++ settleJobs` in schematic counsel means this
explicit coalescing operation, not unchecked concatenation. Intermediate changes
coalesce; this is not a promise to deliver every transition.

Use a per-chain job budget reset on admitted external input and decremented on
each accepted queued attempt. At zero, pop without execution or spawning.
Enforce a configured finite maxSubscriptions and queueBound ≥ maxSubscriptions.
The proposed progress conclusion is acceptance readiness within
`initial jobsLeft + maxSubscriptions` accepted queue commits in an input-free
suffix, or an absorbing terminal outcome. It does not use the initial live
subscription count when jobs can create subscriptions. At zero budget, removing
a marker does not advance lastAttempted: expose the observer as starved rather
than claiming all observers current merely because the queue is empty. A later
external change compares with the last attempted value. Persistent host rejection
is a separate condition; no wall-clock or unconditional fairness claim follows.

Every outcome carries Lean-computed readiness: drainObserver, acceptExternal or
halted. While jobs remain, external submission defers without consuming input
or changing state. The future host adapter must retain bounded immutable
captures, drain according to readiness, then revalidate admission. That bridge,
capture overflow policy, persistent-rejection liveness, CommitId wire width
and Wasm execution are explicitly unpassed.

### Implementation and acceptance

Subscription API refinement, accepted after focused module Fable counsel:
`dispatch` takes an action sum of domain event, subscribe closed declaration,
and unsubscribe key. Staged subscription declarations are canonical control
data beside the domain/table, not effects or retained transaction closures.
Schema owns reaction signatures; a later static ReactionRegistry owns bodies,
avoiding an import cycle with TxnM. There must be one signature authority.
The full action-fold theorem replaces an event-only statement; filtering domain
events gives a separate domain corollary.

SubKey is the full current owner handle plus slot; framework-allocated SubId
identifies the incarnation. Same-key identical subscription is idempotent;
changed declaration replaces with a fresh incarnation. Unsubscribe/resubscribe
is fresh even inside one transaction. Validate staged live/bound owner and
target, signature, target code, parameter typing and capacity. Domain actions
prune dead declarations before further reads/settle. Final settle seeds fresh
incarnations without reaction; removed incarnations lose their pending markers
and baselines. Returning Unit avoids exporting a tentative allocated SubId.
These handle-bearing keys are not durable cross-reload identities: M6 must
reconstruct them from stable logical owners/slots under a fresh graph epoch.
Rollback and sanitizer obligations still cover the subscription allocator.

Own `packages/lakeport-app/`, `examples/reactive-app/` and report 34. First build
Identity, Schema, Project and TxnM serially and freeze their checked signatures;
then Settle, Aggregate, Driver and Gates. Upstream packages and legacy examples
are read-only; factor the row-resource prepare seam in a new adapter, prove its
relation to the old consumer, and escalate any necessary upstream edit.

Require general preservation/rollback/read/queue/sanitizer theorems, concrete
counter/form/keyed-list/row-async renderViaSignals equalities, productive
success and error witnesses, and adversarial source mutants. Include all prior
handoff discriminators plus sanitizer leakage, failed head retained, commands
on administrative failure, input consumed on deferral, premature registration
seed/reaction, absent admin commit increment and budget reset/decrement bugs.
Use exact axiom audits and diagnostic-checked negatives, no sorry/project axiom,
unsafe, partial, implemented_by or native_decide. Independent review is required
before promotion. Full M2 transactions and host refinement remain open until
these concrete definitions and integration obligations are actually checked.
