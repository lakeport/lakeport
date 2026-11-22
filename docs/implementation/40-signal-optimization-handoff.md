# M3 dynamic signal optimization handoff

Status: source-based proposal, 2026-11-10. No new implementation, proof, build,
benchmark or target execution is reported. This handoff preserves the dynamic
signals and proved-refinement requirement in architecture, roadmap and
research/08. Tests complement proofs; an abstract `ReferenceKernel` record with
law fields is not an implementation. Parent Astra owns architectural decisions
and must give the full relevant context to Fable before resolving the choices
below. Implement the first proof/API milestone serially with Sol; split larger
Astra modules only after checked interfaces and independent review.

## Parent disposition after Fable review

The first serial implementation adopts **R1 with sufficiency-only certificates**.
This supersedes the broader initial milestone below. A cache entry retains a
typed full handle, value, ordered repeated footprint, exact logical cost and a
sufficient depth. Its external validity predicate quantifies over stacks disjoint
from that footprint and sufficient depth/budget, asserting equality to the
existing reference evaluator, including the exact remainder. It mentions no
optimized evaluator. Semantic derivations alone are insufficient resource evidence.

A hit requires all certificate guards. Otherwise evaluation follows the reference
recursion with a threaded cache, including identical faults and out-of-fuel
behavior. Compute sufficient depth compositionally, not from the caller's current
depth. Cache successful derived nodes only; source reads remain ordinary. Valid
entries discovered before a later fault may survive inside this fixed-graph demand
session; this does not authorize publishing them across a failed App transaction.

The first package must prove actual evaluator equality, cache preservation and
successful certificate construction together, then ordered multi-target equality.
No minimum-depth threshold theorem, run-once theorem, reverse edges, dirty states,
retained direct traces, cross-transaction reuse or App integration is needed for
this milestone. Arbitrary removal preserves validity; a bounded eviction policy
is later work. Flat footprint handling still costs work proportional to footprint
size: body-execution savings are not an asymptotic trace or wall-clock claim.
App remains on its reviewed reference evaluator. Fable's counsel is reasoning,
not compiled evidence; all new theorem obligations remain open at launch.

### Next increment: conservative rebase

After independent acceptance of the fixed-graph implementation in reports 42/44,
the parent adopts a separate additive rebase module over two graphs with the same
declaration universe and exact registry. This retains **R1 resource semantics**;
the counsel's informal label “R2 rebase” does not select the alternative resource
API called R2 elsewhere in this proposal.

Filter entries by exact lookup and authority-resolution agreement over the full
recorded footprint plus the entry root. Comparing resolution at the handle's own
output code must be proved equivalent to the all-code frame requirement using
the actual resolution definition. Prove operational successful-result framing,
then transfer the existing sufficient certificate, preserving cost, depth and
remainder. An invariant-bearing cache wrapper binds a cache to its graph and
registry for trusted Lean callers. No App adapter or serialization guarantee is
implied. Identity retention and genuine hits must exclude an always-empty cache
implementation. Full scans are explicit; no locality claim follows.

Do not require a mutant that removes only a redundant root comparison to fail:
a valid certificate's actual value footprint already includes its root. Likewise,
a new same-index generation does not invalidate an old handle that remains live
and unchanged; disposal/removal hypotheses must be explicit in that fixture.
Bounded replacement/eviction is the next separate increment. App integration waits
on its driver contract. Compiled Wasm comparison remains a named target gate,
not something discharged by native Lean checks or this implementation launch.

## Decision-changing issues

1. **Resource semantics:** App currently exposes fixed depth and one threaded
   budget. Memoization changes visits, and therefore can change rejection even
   when it preserves `Ev`. Choose the resource contract explicitly before an
   optimized evaluator replaces App reads. Recommendation: preserve exact
   reference resource behavior initially using certified reference costs and
   depth behavior; distinguish actual optimized work from charged logical work.
2. **Stack safety:** a successful empty-stack cache entry cannot be substituted
   under an arbitrary active stack. Checking only whether the requested root is
   on the stack is insufficient. Prove a footprint-disjoint stack transport
   lemma and use a checked guard, or replay on intersecting stacks. Never cache
   nested faults under a root-only key.
3. **Three optimizations have different premises:** fixed-graph demand memo,
   cross-transaction reuse, and source-delta projection are separate modules of
   reasoning. The frozen reference supports starting the first now. The latter
   two require App identity/projection/publication interfaces to freeze.
4. **Cost of evidence:** exact repeated footprints and direct traces are public
   reference evidence. Copying flattened footprints on every hit can erase the
   intended performance gain. A shared trace representation needs a proved
   flattening abstraction and explicit expansion costs; changing evidence to a
   deduplicated set silently changes the target.

## Inspection identity and scope

Read AGENTS.md, architecture, roadmap, research/08, reports 27/32/33/34 and
actual signal definitions. Read-only working-file inspection completed at
`2026-11-10T04:23:21Z`; App workers were active. These are observation hashes,
not a claim of a frozen App, host, context or session interface. No production
source was edited, no checker/build was run, and no network, host or device
access was used. Report 33 supplies earlier independent evidence; this document
does not reproduce it.

| Inspected file | SHA-256 |
|---|---|
| docs/implementation/27-signal-reference.md | `4d3c807570201df3d37f5092d523c4ddf9f4a41d5d6805eb292172f63cd051d2` |
| docs/implementation/32-reactive-transaction-handoff.md | `84cf59e44529518b4cc16f25a7171f8f13ffc089be2845b3cba252caef3ca065` |
| docs/implementation/33-signal-reference-review.md | `2cfe2f805f679fc0c1d96bcc4702e6daae9e52a159f1eb64280965a6843ab579` |
| docs/implementation/34-reactive-app.md | `b5022f7e373947cdb85163dbf75a009f87d1efed178818af0cb7598caa70ca12` |
| signals/LakeportSignals/Semantics.lean | `f78ff94dc16ade2f59b7b7c8c7f6bf47dd568baf25d35d0b7df06389cfd2f6af` |
| signals/LakeportSignals/Fuel.lean | `95a8c04939defd83b3c62924fcb753807aa99506ddecf8792db26071330245a5` |
| signals/LakeportSignals/Metatheory.lean | `dd7106f9fce8739635c9320278fdb3f7a26f98aae4f324c048fa2d038ba7c374` |
| app/Lakeport/App/Identity.lean | `47ebbaf79d9e8e3e2b5f4cc90472571bc8fc4797a75c58656eee8ce536c510ef` |
| app/Lakeport/App/Schema.lean | `47993f54ad651924b563b9f57ea31fcbe865318578e3edd5463449d7006fbc59` |
| app/Lakeport/App/Project.lean | `861525ead2c8b9c721c60ecfd8c1aadcf431d9482934ba60c5a190060769c01b` |
| app/Lakeport/App/TxnM.lean | `4bca9e1dbd0685029f5e4737e5f35dec778a675755f7f55db09af4fb928d745d` |

Package paths abbreviated above begin `packages/lakeport-`. The frozen signals
source manifest named by 27/33 is
`c240ff6a6697b889324375fc5b5debbd4003d48dd0ce21bd1373a53d75d779db`.
No fresh whole-manifest verification is claimed here. `App/Settle.lean` was
absent when inspected; report 34 explicitly marks implementation pending.
Do not promote intermediate App declarations/theorems into reviewed receipts.

## Exact symbol and semantic map

| Existing symbol | Consequence for M3 |
|---|---|
| `DataCode`, `Term`, `WT ds c t`, `Val ds c` in Data | Retain closed Terms and code/type evidence; unavailable is not a fabricated default. Named schemas belong to a fixed declaration universe. |
| `RawHandle`, `TypedHandle c`, `Authority`, `resolve` in Handles | Key all graph/module/namespace epochs, owner, index, generation and outputCode. Resolve checks graph, module, namespace, issuance, disposal, output in that order. Owner invalidation must be reflected in authority/table admission, not inferred from a Nat owner alone. |
| `ReadM ds α`, `CodeSpec.body`, `NodeInstance ds` in Read | Body and continuation are transient higher-order pure read computations. Static registry functions are allowed. Retained nodes contain codeId, parameterCode, typed parameter Term, owner, generation, moduleEpoch; retain neither body closures nor ReadM trees. |
| `CheckedRegistry ds ep`, `Activates`, `activate`, `activates_unique` | Unique code IDs and known schemas; epoch, owner, generation and signatures must agree. `checkNodeParameters` alone is insufficient activation. |
| `Graph.lookup`, `Graph.WF`, `ActivatedGraph` | Full-key cells and structural validity are distinct from registry compatibility; disposed issued cells and issued-but-missing cells are possible. |
| `Ev g R S j`, `ValOf`, `EvNode`, `RunBody` in Semantics | Independent inductive oracle; no cache/fuel evaluator occurs in its definition. Check stack first, then resolution, lookup, typing/activation; execute only demanded branches. |
| `DirectObs.saw`, `.failed`, footprints | Node/body direct ordered traces preserve successful prefix and faulting read. Footprints are transitive ordered demand lists with duplicates. `ValOf` has no direct field; `valAt` discards node direct traces and always returns `[]`. |
| `val_functional`, `node_functional`, `body_functional` | Fixed graph, registry, stack determine exact outcome and evidence. No target-permutation fault invariance follows. |
| `val_success_weaken`, `body_success_weaken` | Transport success to a subset stack, including empty. They do not strengthen an empty stack to a nonempty stack. |
| `FrameOn`, `ev_frame`, `val_frame`, `body_frame` | On every footprint handle require exact lookup equality AND resolution equality for every DataCode, with fixed ds/R. Applies to faults at the same stack too; not a registry-changing frame theorem. |
| `coherentSnapshot`, `CoherentSnapshot`, `body_coherent_replay` | Logical noncomputable snapshot and successful read bridge, not executable cache infrastructure or fault-side arbitrary-stack replay. |
| `Res α budget`, `valAt`, `runNode`, `runBody` | Completed semantic faults differ from `outOfFuel`. Budget remainder is proof-bounded. `runNode` exposes direct reads; `valAt` only exposes transitive footprint. |
| `FuelComplete`, `ev_complete`, `valAt_sound`, `valAt_more` | Derivation-specific exact cost plus sufficient depth; growth preserves completed output/evidence/remainder shift. Existing completeness does not prove minimum depth, an exact failure threshold, or optimized cost. |
| App `Canonical`, `Schema`, `graphOf`, `cellOf`, `projection` | Canonical closed domain Term plus IdentityTable determine the graph. Caches are derived, never a second authoritative graph/domain. `SourceSpec.get` is an arbitrary static function on decoded domain. |
| App `checkProjection`, `projectionsKnown`, `SchemaWF` | Unknown projection ID/wrong code must reject separately from a declared source returning none. Coherence by reconstruction is not validation of an arbitrary retained cache. |
| App `IdentityTransition`, `Extends`, `FreshEpoch`; `TxnM.run`, `Scratch.remaining` | Stable-epoch issuance/disposal and surviving binding identity matter. Reads use staged canonical graph, fixed depth and threaded budget; dispatch can change graph between two reads in the same transaction. |

## Three separable implementation scopes

**A: per-demand memoization on one immutable graph/registry.** Build a proposed
new optimized package above frozen signals; import reference definitions and
prove actual functions against them. A demand session may contain ordered root
requests sharing one cache and budget, provided graph, authority, ds and registry
are fixed. Clear/rebase at every staged dispatch that changes any of these;
“same transaction” alone is not fixed graph. Start with a finite association
map representation whose lookup/update invariants are easy to prove, then
refine to a full-key hash map or balanced map with collision-safe equality.
This is independently implementable now, including semantic lemmas, exact
cost design and real GraphExamples-based acceptance. It must not edit App.

**B: cross-transaction reuse.** Rebase retained entries from old `graphOf` to
new `graphOf`, maintaining proofs that each retained entry still denotes the
new reference. The existing frame theorem gives a conservative route: fixed
registry/declarations, compare lookup and resolution at the entire old
footprint and transport its derivation. A successful value equality alone is
insufficient. Build fresh candidate cache/edges; commit with the canonical
snapshot. Identity/table and subscription/publication interfaces remain active
App work, so integration waits for checked freeze. Standalone rebase lemmas
against arbitrary two graphs may proceed before that freeze.

**C: source-delta projection.** Current `graphOf` maps all bindings and runs
`SourceSpec.get`; there is no declared source dependency footprint or event to
projection-change theorem. A small changed-domain field does not establish
which arbitrary projection functions are unchanged. Initially recompute all
source projections and compare exact source cells; this saves derived body
work, not projection scanning. Later add a proved projection dependency API or
concrete event-specific delta function proving that its changed set covers all
changed lookup/resolution cells. Include allocation, disposal, availability,
recipe/parameter/signature and epoch changes. Exact unchanged-outside-delta
is the obligation; a list called changedSources is not evidence. This API must
be designed with App after its serial freeze, not guessed from current code.

## Cache invariant and stack safety

Define a proposed `CacheValid g R C` independently of the optimized evaluator.
For each success entry keyed by typed full h, retain typed value Term, ordered
footprint F and evidence `ValOf g R [] h (.ok v) F`. For node entries retain
current NodeInstance identity plus a separate `EvNode g R [] h data (.ok v) D N`
witness, with F = h :: N, for direct edges D. Proof fields are erased logical
evidence; retained executable state is first-order closed data and metadata.
No circular invariant “cache valid iff optimizer returns this entry”. A graph
stamp is provenance, not a proof of content agreement. Entry typing and registry
compatibility must be re-established at any decode/rebase boundary.

On every request check cycle before any cache lookup. Also check current
resolution/identity admission in the prescribed order. This is necessary but
not sufficient for arbitrary-stack reuse: let B be a healthy source and A a
node that reads B. Cache successful A at []. Evaluate A under stack [B]. A is
fresh, so root-only cycle detection passes, but the reference body demands B
and produces cycle B; returning cached A succeeds incorrectly. The frozen
`healthy_source_empty`/`healthy_source_seeded_cycle` witnesses already show the
base phenomenon, and the A→B extension discriminates cycle-first-only reuse.
Replace B by a zero-read constant node to obtain the same counterexample with
only node identities on the supplied stack: cached A reads constant node B;
querying A under [B] must fault at B even though A is fresh. This avoids relying
on source handles entering a normal node stack. These are arbitrary supplied
stack witnesses, not proofs that [B]→A is reachable in those fixed graphs: a
constant B never invokes A. A reachable-stack-only callback interface could
seek a weaker guard using a separately proved reachability invariant. No such
invariant is supplied by the existing arbitrary-stack soundness API. A public
callback theorem quantified over arbitrary stacks must handle both witnesses.
The proposed footprint-disjoint guard is a sufficient initial restriction;
it may reject useful hits and is not claimed necessary.

Proposed missing lemma: a successful derivation at [] transports with unchanged
value/direct/footprint to S if every handle in its full footprint is absent
from S. Prove this by induction on Ev, carrying a relative stack-agreement
condition through node entry; successful weakening proves only the reverse
useful direction. Until checked, this is a proposal, not existing evidence.
Implement hits only after checking the guard and proving the lemma. On an
intersection replay the reference-shaped evaluator with current stack; do not
invent a fault based on an unordered set intersection because first demanded
cycle and traces depend on execution order. Successful nested results can be
normalized to [] by existing weakening before insertion. Faults must not enter
the initial cache; neither outOfFuel nor partial entries are reusable results.

A future fault cache requires exact-stack keys with proof at that stack plus
valid frame transport, or a separately proved stack-parametric fault theorem
with explicit conditions. Cycle identity can change with entry stack; activation,
resolution and missing faults can also be preempted by stack membership.
Architecture's eventual cached typed-derived-failure policy remains an open
implementation obligation. Ordinary `.sum`/named domain-error Terms are
successful values and may be cached under the success invariant now.

## Resource decision and exact refinement targets

Reference accounting is concrete: each demanded `ReadM.read` costs one,
each derived node entry costs one including activation rejection; source,
resolution, missing and immediate cycle outcomes cost zero. Pure computation
is uncharged. Node nesting consumes depth independently of total budget.
`evalFuel` couples initial depth and budget; App `TxnM.run` fixes depth across
reads and threads `Scratch.remaining`, using outer `runBody` read charges.
Two reads of a zero-read pure node cost four in a body: two read charges plus
two node charges. Ordinary memo that charges only one actual node computation
can finish with budget three where reference exhausts. This is a discriminator,
not a benchmark. A long chain separates depth from total work.

Parent/Fable must select one honest contract:

* **R1 recommended initially: exact resource-result refinement.** Keep logical
  reference fuel charging even on hits. Entry metadata must certify exact
  reference consumed cost, depth acceptance behavior, value and expanded
  evidence. A hit returns the same remainder and rejects at the same budgets
  and depth as `valAt`; do not infer minimum-depth/failure thresholds from
  `FuelComplete`'s sufficient witnesses. Derive exact thresholds or a resource
  interpreter over certified reference derivation summaries. On a hit whose
  resource or stack certificate is insufficient, replay the ordinary path.
  Preserve outOfFuel precedence versus later semantic fault. Actual optimized
  body executions can shrink while charged logical cost remains unchanged.
* **R2 separate versioned semantic evaluator API.** Preserve Ev observations
  and semantic faults when evaluation completes, give optimized-work limits
  independent names and units, and prove eventual completion/semantic equality
  with sufficient resources. Existing App budget rejection remains on R1 until
  an explicit contract revision is adopted. A revised app accepting formerly
  fuel-rejected inputs is an observable semantic change requiring parent
  architectural disposition and any user decision applicable to guarantees.
* **R3 retain reference execution at App boundary.** Build proof/cost machinery
  and measure reference first; deploy no unproved optimizer. This preserves
  guarantees if R1 evidence overhead or proof scope is unacceptable.

For R1 the target is universal equality of erased `Res` projections for every
fixed g/R, d/S/h/b and valid cache: result variant, Outcome (compare Term values),
root direct `[]`, ordered repeated footprint, remainder. Node/body variants
add exact direct traces. Bound proofs are propositionally irrelevant. Include
outOfFuel equality, not merely “if both succeed”. Prove cache validity preserved
and no result caused solely by cache capacity. For successful semantic
refinement the exact statement is: if optimized value evaluation returns
`.done (.ok v) [] F rem _`, then `ValOf g R S h (.ok v) F`; node result gives
`EvNode g R S h data (.ok v) D F`, body gives `RunBody g R S p (.ok v) D F`.
Completed fault soundness targets the corresponding `.fault` judgment too,
but first implementation computes faults without persistent memo reuse.
Functionality then identifies outcomes/evidence with any reference derivation.
The optimized callback soundness premise must be proved for the actual callback;
reuse `runBody_sound`/`runNode_sound` where possible, not assume it as a law field.

For ordered multi-target evaluation lift the chosen theorem by induction,
threading each exact remainder and preserving target order/first failure.
No reset per target, no claiming same-budget success from memoization alone.
Changing target order can change the first fault and partial work; success-only
value-map permutation requires all demands to complete and a sufficient shared
budget (or exact per-order theorem), and does not identify ordered traces.

## Viable dynamic algorithm and publication

Use full-key maps for cell/cache metadata, active-stack membership alongside an
ordered stack, per-node direct edge sets for invalidation plus ordered direct
traces for semantics, reverse edges, dirty/version metadata, and a deterministic
demand order. Cache states are absent, evaluating, clean-success, dirty; the
ordered stack supplies reference cycle identity. An evaluating marker is not
a successful result. On miss activate transient body, recursively run only
demanded reads, gather direct trace and complete footprint/resource summary;
insert success after completion only. Demand-only execution prevents unused
cycles/stale branches from aborting. Do not eagerly execute all dirty nodes.

For accepted rebase mark entries potentially affected by changed full cells or
resolution outcomes; propagate dirtiness on old reverse edges. Unknown changes
require conservative invalidation. Re-evaluate demanded dirty nodes in the new
snapshot. Replace each node's old dependency edges with exactly the newly
observed immediate successful reads (faulted candidates abort and publish no
replacement). Remove obsolete reverse edges as well as adding new ones;
branch A→B→C and A→C are distinct, flattened footprint is never direct edges,
and switching a branch must not accumulate a union. Duplicate read evidence
remains in ordered traces while scheduling edges can be deduplicated through
a proved abstraction.

Stage canonical domain/table, reconstructed or proved derived graph view,
cache changes, edges, observations, subscriptions, queues and observer baselines
in the same outer Prepared publication. Read-your-staged-writes invalidates
or rebases the private cache after every relevant dispatch. No observer, named
reaction, external command or tentative handle escapes before acceptance.
Host rejection retains the complete old aggregate and cache; administrative
queued failure follows report 32's precise accepted-pop/baseline semantics.
Do not let a private failed evaluation leak cache or edges into the committed
snapshot. A harmless computational memo retained across rejection would need
a separate validity/non-exposure proof; initially discard it.

Disposal prunes subscriptions/queue markers and denies future reads through
current full authority admission; invalidate entries whose value or dependency
cone loses admission. Retained handle-valued data does not grant liveness;
resolve on actual demand. Drop orphan records/reverse edges when graph cells
or owners are removed. Demand traversal starts only from current live admitted
targets; stale queued work revalidates incarnation and owner, never resurrects
or evaluates zombie nodes. Unreachable retained cycles stay unevaluated.
A changed registry, schema universe, code body, module epoch or fresh graph
epoch clears cache/edges initially. Same numeric codeId or source value is not
code equivalence. M6 rebuilds graph identities and subscriptions from logical
keys after checked migration; no old raw-handle/closure cache restoration.
Missing schema/type mismatch/unknown projection fails admission, a declared
unavailable source faults on demand, and stale handle/full epoch mismatch
retains reference resolution order rather than becoming a cache miss default.

## Equality, locality, run-once and cost obligations

Use exact `Term` equality initially, supported by DecidableEq; metadata includes
code and identities. Early cutoff is allowed only with proof that every reader
sees identical typed values, and the node's new direct edges/version metadata
are still installed even when its result Term equals the old result. Existing
`FrameOn` conservatively requires unchanged cells; early cutoff across changed
upstream nodes needs a new successful-body replay/congruence theorem and
recursive cache validation, not an appeal to that theorem. `ReadM.next` can
inspect its entire typed value, so custom equivalence requires congruence of
every permitted reader continuation and observer (and preservation of trace
semantics or an explicitly chosen trace quotient). An observer comparator
alone cannot justify suppressing downstream computation. Pointer equality can
be a proved shortcut under audited runtime assumptions, never an axiom.

Proposed logical work counters: body entries actually executed, direct reads
processed, map probes/updates, dirty-edge visits, bytes/Terms compared, trace
allocation and flattening. For immutable snapshot, stable code, successful
admitted demanded cone, valid hits and stack safety, aim to show each distinct
demanded node body executes at most once in an unbounded/non-evicting session.
Acyclicity alone supplies none of the cache/scheduling/atomicity premises.
Fault replay, stack-intersection replay, eviction, mid-session graph changes and
resource-aborted sessions require weaker bounds or additional theorems.

Locality target: conservative invalidation/recomputation touches only the
changed cells and reachable reverse-dependency demand cone, plus explicitly
accounted scanning/map/validation overhead. Dynamic newly discovered edges
expand this cone during demand; old dependency reachability alone is not a
bound on all future work. Early cutoff target requires unchanged exact result
and reader congruence, no skipped liveness check, and updated direct-edge graph.
Bound by actual visited nodes/edges and payload sizes, not total graph size
unless using a full scan. Shared DAG trace ropes can avoid repeated physical
copies; proving flattening gives reference lists and bounding materialization
remain separate tasks. None is a wall-clock guarantee; compiled Lean/runtime,
RC, allocation, map representation and target measurements remain evidence gates.

Bound memory by configurable entry/edge/trace-byte limits, including old and
staged copies, active stack, temporary trace DAG and retained payloads. Admission
or explicit resource rejection policy needs a public meaning; do not report
unbounded memory as high performance. Prefer eviction before rejecting purely
because memo is full: eviction removes only derived entries and falls back to
reference work under R1, preserving logical budget/results. Reverse-edge
indices used for sound invalidation cannot be evicted without marking the
associated entries dirty/dropping them too. Prove arbitrary eviction preserves
CacheValid and semantic/R1 resource results; actual work/run-once bounds then
account for repeated misses. No eviction theorem is asserted here.

## Independent acceptance corpus and mutants

Freeze explicit expected values, direct traces, footprints, resource outcomes,
publication/owner traces and counter bounds before mutation. Reuse real
`GraphExamples` and App consumers; add adversarial general cases rather than
another isolated toy scheduler. Differential checking against frozen evaluator
is useful but cannot replace independent expected outcomes or refinement.

| Case | Expected discriminator and corresponding production mutant |
|---|---|
| `h4` conditional, `falseBranch` and a source-controlled branch extension | Untaken stale/cyclic branch unused; switching replaces direct edges. Mutants eagerly evaluate untaken read or union old/new edges. |
| `h3` diamond, repeated `h1`/`h2` targets | Exact coherent value; root direct empty; per-node immediate reads distinct from repeated transitive footprint. Mutants flatten edges, omit duplicate evidence, publish mixed snapshots. |
| `hl` retained handle list, reorder/add/remove/double entry | Exact current list demand order and repeated footprint; no closure retention. Mutants use list index as identity, deduplicate semantic reads, reuse changed parameters. |
| Real row reverse/remove/append and pending callback | Surviving handles stable, removed row denied, fresh index/incarnation, no orphan/zombie work. Mutants omit disposal, key only index, replay stale queued target. |
| `he` ordinary typed domain error through `hd` | Successful domain-error Term reaches consumer. Mutant treats `.sum` error as semantic abort. |
| `hc`, `hx`/`hy`, `healthy_source_*`, A→B seeded-stack extension | Reference cycle identity/order, no success bypass under [B]. Mutants hit before cycle check, root-only guard, persistent nested-fault reuse. |
| Unreachable cycle and later branch selecting it | Initial success then demanded cycle abort, no eager whole-graph rejection. Mutant global eager cycle scan. |
| unavailable/missing/illTyped; wrong schema/output/activation | Exact distinction from valid source-none and domain errors; no default. Mutants treat unknown projection as none, skip WT/activation/admission. |
| Changed registry body at same codeId, changed named declaration universe | Cache reset/re-admission even with equal old source Terms. Mutant registry stamp omitted or numeric epoch reused as equality proof. |
| Dispose dependency with unchanged source Term; generation/full epoch change | Resolution change invalidates hit. Mutants compare only lookup/value/index. |
| Two pure-node reads at budgets 3 and 4; zero-cost source; depth-limited chain | R1 reference exhaustion/remainder exact, node/read charges retained, depth independent. Mutants charge actual memo work, reset budget per target, skip hit depth validation. |
| Permute healthy targets under ample budget; permute faulting targets | Same healthy value map with order-specific traces; first fault follows demand order, no universal error-order claim. Mutant canonicalizes all targets or reuses prior first fault. |
| Dispatch/read/dispatch/read with changed domain and equal-value changed branch | Second read sees new graph; equal result still installs new edges. Mutants retain transaction-wide stale cache or skip metadata update on equality. |
| Late failure or host rejection after private cache fill/allocation/disposal | Exact old public aggregate/cache/edges, zero new commands; sanitizer hides tentative handles. Mutant commits cache/edges or releases callbacks early. |
| Small entry/trace limit with repeated eviction | Same R1 meaning/resources, measured extra work and bounded storage. Mutants leave dangling reverse edges or convert eviction to unavailable value. |

For every mutant name the actual edited declaration, unchanged oracle, expected
failure class and observed diagnostic. Import failure is not a semantic kill.
Require productive successful and typed-error witnesses, false-claim negative
controls with matching positive controls, exact theorem inventories/axiom
closures and fail-closed checker canaries. No sorry/project axiom, unsafe,
partial, implemented_by or native_decide escapes in the proved core. Report
source/artifact/toolchain receipts and actual runner/target scope separately.

## Minimal serial milestone and later split

First freeze only: independent `CacheValid`; concrete success-entry/cache data;
proved footprint-disjoint success transport; actual fixed-g/R demand evaluator
with dynamic node direct-trace collection; cache insertion/hit/eviction
preservation; reference semantic soundness and explicit R1/R2 resource theorem
selection. Include exact exhaustion/stack/diamond/conditional discriminators and
an initial logical-work counter. If exact resource thresholds cannot yet be
proved, keep App on reference and label resource refinement incomplete.
Do not expose an optimizer as production merely because semantic success
soundness passes. Independent review must check executable correspondence,
axiom closure and adequacy before interface promotion.

After this milestone and App checked freeze, parent may split: (1) cache and
representation refinement; (2) App cross-snapshot invalidation/atomic integration;
(3) concrete source-delta projection proofs; (4) measured target performance and
conformance. Interfaces include invalidation certificate, semantic abstraction,
resource units/result contract, owner/epoch admission and trace representation.
Do not distribute mutually recursive proof/scheduler interfaces prematurely.

Open proposals requiring parent/Fable disposition: R1 versus a separate R2 API;
exact depth/failure certificate representation; stack transport lemma strength;
trace DAG abstraction and observable evidence expansion; memory-limit public
policy; staged-cache ownership with App; source-delta contract; eventual typed
fault caching. Existing guarantees, G-F/G-P, compiled Wasm/native conformance,
HMR execution and full-framework completion remain unchanged and unpassed by
this documentation task.

## Parent bounded-retention disposition after reviews 44 and 46

The next additive increment preserves R1 exact reference results and resource
semantics. Accepted memo and rebase sources and receipts stay immutable. Reuse
the accepted callback-parametric body/node evaluators; introduce a new value
evaluator whose sole insertion site uses a concrete bounded policy. Prove actual
recursive refinement and cache preservation, including faults and exhaustion.
Trimming only after the final result does not satisfy this increment.

The policy removes every old full raw-handle key, prepends a fitting new entry,
and retains the longest fitting prefix of the remaining cache. Hits do not
reorder. Oversized insertion leaves the entire old cache unchanged, including an
old same-key entry. Entry, repeated-footprint, payload and aggregate structural
weight limits are explicit. A boundary clamp establishes limits and unique keys
for arbitrary lists, but cannot establish semantic CacheValid for untrusted data.

Weight accounts for every constructor, numeric magnitude, strings/bytes, nested
DataCode, all handle fields, value terms, repeated footprints, cost and need.
Budgeted measurement must agree with the mathematical weight and stop traversal
when the configured bound is exceeded. Scalar primitive costs and deep-code
traversal remain explicit; no asymptotic runtime claim follows merely from an
Option-valued weight checker. This bounds retained logical data only, not heap
bytes, sharing, peak allocation, evaluator stack or result-trace allocation.

General theorems cover exact value/ordered-target results, bounds and unique keys
on every recursive return, admission rejection/recency/maximal prefix, clamp
identity/subset, and boundedness after the accepted rebase filter. Concrete
fixtures must distinguish eviction during recursion from final trimming, retain
useful nested successes before failure, exercise inflated-need replacement and
all limit boundaries, and kill semantic policy mutants. Expected counts and
weights are independently fixed before mutation. Review 46 permits the additive
bounded-rebase composition; no App adapter or target-conformance gate is closed.

Fable's bounded-retention counsel was inspected-source reasoning, not a build.
Pinned APIs and claimed formulas must be checked during implementation. The
earlier open-proposal list is historical; these dispositions and the preceding
accepted exact-resource/rebase decisions govern the new increment.
