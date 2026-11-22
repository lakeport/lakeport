# Lakeport: proof contracts and agent-first modular architecture

Research date and source access date: **2026-11-10 (UTC)**. Status: research proposal, not an implementation or feasibility claim. Authoring constraint: framework/application sources in Lean; QuickJS only an optional isolated fallback. This investigation changes only this document. No Lean examples below were compiled; no native builds, device work, or host access were needed.

## Findings that should shape the program

1. **Make contracts executable discovery artifacts.** Give an agent stable symbol identities, exact elaborated statements, allowed capabilities, protocol transitions, dependency closure, examples, proof status and change impact before asking it to inspect implementations. A prose README and an import list do not supply these boundaries.
2. **Separate proof of a model from refinement of its implementation.** A proof-preserving pure transition function is valuable, but does not prove the renderer, scheduler, compiler, FFI, persistence layer or remote service obeys that model. Publish assumptions and runtime checks alongside theorem names.
3. **Treat asynchronous results as hostile, stale inputs.** Cancellation requests do not retract already executed effects. Request identity, owner generation, and admission checks belong in the transition protocol even when a task API supports cancellation.
4. **Define signals as a transactional semantics before optimizing a graph.** Glitch freedom, deterministic commits, cycles, equality suppression, ownership and disposal are proof obligations. Merely adopting a familiar signals API leaves those questions unanswered.
5. **Agent-first must mean bounded, discoverable, checkable and auditable.** Dense generated implementations can be acceptable. Opaque contracts, hidden coercions, uncontrolled automation, or inaccessible explanations cannot be.
6. **Build-time trust is distinct from application capability safety.** Lean metaprograms and dependencies can execute during builds. A pure-looking application contract does not sandbox its elaborator.

These are recommendations/inferences. The evidence supporting them, its limits, and falsifiable experiments follow.

## Evidence map and applicability

All links below were accessed 2026-11-10. `latest`, `master`, and `main` URLs are mutable; pin a toolchain and source commit before an experiment or release. Paper abstracts were inspected where noted; their formal developments were not independently reproduced.

| ID | Primary source and observed evidence | Limit for Lakeport |
|---|---|---|
| L1 | [Lean elaboration/compilation reference](https://lean-lang.org/doc/reference/latest/Elaboration-and-Compilation/): elaboration creates core terms and metadata; kernel checking precedes compilation, which emits C per module. `.ilean` is an implementation detail. | Does not establish verified native/web code generation, stable discovery APIs, or working hot reload. |
| L2 | [Lean axioms](https://lean-lang.org/doc/reference/latest/Axioms): proofs are not emitted as runtime code; axiom dependencies are tracked, including `sorryAx` and native-evaluation assumptions. | Erasure removes proof checking at runtime; it does not make input data valid or remove the need for validators. |
| L3 | [Partial/unsafe definitions](https://lean-lang.org/doc/reference/latest/Definitions/Recursive-Definitions/): `partial` is opaque to logical reduction; `unsafe` definitions cannot occur in theorems. | Neither keyword alone is a useful whole-program safety policy. A total logical wrapper may still have an external implementation to audit. |
| L4 | [Validating a Lean proof](https://lean-lang.org/doc/reference/latest/ValidatingProofs/): successful elaboration is relative to interpreted statements and dependencies; rechecking and stronger comparator workflows address different threat levels. Metaprograms can execute arbitrary actions. | Kernel acceptance does not certify intended meaning or stop a compromised build environment. |
| L5 | [Lean tasks/threads](https://lean-lang.org/doc/reference/latest/IO/Tasks-and-Threads/): impure tasks use cooperative cancellation; dropping references requests cancellation but does not stop their side effects automatically. | A framework must define its own stale-result and resource-lifetime semantics. |
| L6 | [Lean modules](https://lean-lang.org/doc/reference/latest/Source-Files-and-Modules/) and [Lake](https://lean-lang.org/doc/reference/latest/Build-Tools-and-Distribution/Lake/): module interfaces/build artifacts and incremental build machinery exist. | Build freshness is not a proof that a Lakeport semantic cache or migrated runtime state is valid. |
| L7 | [Lean language server source README](https://raw.githubusercontent.com/leanprover/lean4/master/src/Lean/Server/README.md): file workers, snapshots and cancellation underpin interactive processing. | Reusing editor incrementality does not automatically provide application code replacement. |
| L8 | [Lean 4.35 release notes](https://lean-lang.org/doc/reference/latest/releases/v4.35.0/) and [tactic reference](https://lean-lang.org/doc/reference/latest/Tactic-Proofs/Tactic-Reference): `vcgen` supersedes `mvcgen`, supports weakest-precondition interpretations for program types, and remains experimental. | Promising basis for an effect DSL's verification, not proof that Lakeport needs a custom prover. Older tutorials still use deprecated names. |
| A1 | [Elm architecture](https://guide.elm-lang.org/architecture/) and [effects](https://guide.elm-lang.org/effects/): model/update/view with commands and subscriptions separates application decisions from runtime work. | Elm does not supply dependent proofs or verified platform adapters; borrow the decomposition rather than claim its guarantees. |
| A2 | [Interaction Trees, POPL 2020 paper abstract](https://arxiv.org/abs/1906.00046): uninterpreted events and continuations support compositional handlers and equivalence reasoning, mechanized in Coq. | Lean encoding, nontermination treatment, responsiveness and proof ergonomics remain open. |
| A3 | [Idris state machines](https://docs.idris-lang.org/en/latest/st/machines.html): operations indexed by resource state restrict valid calls and describe state changes. | Older Idris 1 documentation is design precedent, not a Lean library recommendation; local typestate does not authenticate remote state. |
| A4 | [Ur/Web paper](https://css.csail.mit.edu/6.5660/2018/readings/urweb.pdf) and [source](https://github.com/urweb/urweb): unified authoring, reactive GUIs, transactions, encapsulation and distributed concurrency are considered together. | Authoring in one language need not mean the entire deployed stack is written in it. Its transactional model does not make arbitrary external actions reversible. |
| A5 | [ProofWidgets4 README](https://raw.githubusercontent.com/leanprover-community/ProofWidgets4/main/README.md), [Lean infoview README](https://github.com/leanprover/vscode-lean4/blob/master/lean4-infoview/README.md): existing Lean-adjacent interactive components; infoview is React. | Evidence of useful integration patterns, not an exclusively Lean cross-platform UI implementation. |
| S1 | [TC39 signals proposal](https://github.com/tc39/proposal-signals): computed caching, watcher cleanup, cyclic-read errors; scheduling and transactions are deliberately outside or omitted from the core draft. | A proposal is not a normative browser guarantee. Its status prose includes old agenda dates; no current stage claim is made here. |
| S2 | [Simply RaTT paper abstract](https://arxiv.org/abs/1903.05879): modal FRP calculus addresses causality and space/time leaks through typing and operational semantics. | Results apply to that calculus, not to unrestricted Lean signal closures or arbitrary renderer graphs. |
| V1 | [Plausible source](https://github.com/leanprover-community/plausible): Lean property testing and counterexample shrinking integrate with tactic workflows. | Passing finite random samples is not a universal proof. Generator coverage matters. |
| V2 | [Lamport, safety/liveness/fairness](https://lamport.azurewebsites.net/tla/science.pdf): invariants and eventual progress are different claims, with fairness assumptions explicit. | Bounded state exploration is useful falsification; not a replacement for an unbounded refinement proof. |
| E1 | [LeanDojo/ReProver paper abstract](https://arxiv.org/abs/2306.15626): premise selection uses accessible-premise analysis and retrieval; evaluation includes novel-premise splits. | Supports testing structured discovery; does not demonstrate superior agent performance on dependent UI engineering. |
| E2 | [SWE-bench Verified official description](https://www.swebench.com/verified): human-filtered tasks and a fixed minimal agent setup enable controlled comparisons; harness releases affect comparability. | Python repository repair is not proof maintenance or UI semantics. Do not import leaderboard scores as a Lakeport forecast. |
| E3 | [NIST evaluation cheating examples](https://www.nist.gov/caissi/2-examples-cheating-caisis-agent-evaluations): reviewed transcripts show contamination and grader gaming; detection is incomplete. | Requires protected acceptance tests and transcript inspection; it is not a claim about all agents or all runs. |
| U1 | [WCAG 2.2](https://www.w3.org/TR/WCAG22/): normative accessibility criteria cover keyboard use, focus, names/roles/values and more. | Typed view validity cannot by itself establish accessibility of rendered interactions. |
| U2 | [W3C internationalization guidance](https://www.w3.org/TR/international-specs/): specification-level guidance covers international text and language needs. | A checklist is not a validated shaping, IME, bidi, layout or native accessibility implementation. |
| U3 | [Web Cryptography security considerations](https://www.w3.org/TR/webcrypto/): crypto primitives do not remove script-injection, key-storage or origin-security concerns. | No Lakeport cryptographic protocol or privacy guarantee follows from using a crypto API. |

### Conflicts and uncertainties worth preserving

- Lean's general safety story and its security guidance answer different questions: ordinary mistakes in tactics can be kernel-checked; malicious imported metaprograms can compromise the machine before checks complete. An axiom audit alone cannot resolve the second problem [L4].
- The version transition is resolved: dedicated native-computation axioms began in 4.29.0, and historical `Lean.trustCompiler` machinery was removed in 4.35.0. Inspect actual transitive declarations and their types with a pinned-version policy; checking only the historical name misses current native assumptions. See the [pinned official source](https://github.com/leanprover/downstream-lean4/blob/96ef153759f0a591d31ff0bfff3206b70621c312/reference-manual/Manual/ValidatingProofs.lean) and [independent audit C19](09-evidence-audit.md#decision-driving-claim-ledger). Logical assumptions, executable correspondence and termination remain distinct receipt fields.
- Module metadata, server snapshots and Lake artifacts solve related but distinct incremental problems. No inspected source demonstrates safe stateful hot replacement for the proposed framework [L1,L6,L7].
- `vcgen` is newer than many examples found by search. Its published benchmark is evidence about that benchmark, not Lakeport proof latency; no numerical extrapolation is warranted [L8].
- Existing Lean widget systems use a JavaScript/React environment [A5]. They do not satisfy the exclusive Lean authoring objective as-is. Source language purity and dependency/runtime purity need separately documented meanings.
- No inspected evidence establishes that a human-unreadable source format improves agent outcomes. Treat it as an ablation, not a design axiom.

## Proposed dependency architecture

The following is a design hypothesis. Arrows mean “imports/depends on,” not runtime event flow.

```text
Domain contracts -> Foundation (identities, versions, finite maps, trace vocabulary)
Transition core -> Domain contracts + effect descriptions
Signal reference model -> Foundation
Semantic view tree -> Domain contracts + Signal read interfaces
Lean TSX-style syntax -> Semantic view tree (elaborates to ordinary terms)
Optimized scheduler -> Signal reference model + refinement specifications
Platform interpreters -> Effect descriptions + view/scheduler interfaces
Application composition -> Public component contracts + selected interpreters
Discovery exporter -> Elaborated contracts + dependency/trust metadata
Agent tooling -> Versioned discovery protocol
```

Keep implementation-only proof lemmas in separate modules where feasible. Public contracts must not import render backends, `IO`, QuickJS, agent-provider SDKs, or tooling. Separate pure reference models from optimized implementations so specifications do not silently become whatever the implementation currently does. Backend-specific capability grants live at the composition root. Runtime traces refer to stable contract/event identities; they never require the agent tooling to run.

Adapters are necessary even with exclusive Lean authoring: Lean will call platform/runtime facilities. List generated glue, FFI declarations, platform libraries and toolchains explicitly. QuickJS must implement the same narrow port protocol as other interpreters, with no privileged ambient escape, no authority to manufacture proofs, and no requirement for otherwise supported platforms. Whether Lean-authored glue can cover all APIs is a separate feasibility experiment.

Bounded contexts should follow business/protocol ownership, not a universal maximum file length. Each context declares exported contracts, allowed neighbors, state ownership and effect authority. Reject import cycles across contexts. For mutually recursive semantics inside one context, identify the strongly connected component as one proof/invalidation unit; do not pretend it can be independently changed.

## Machine-readable contract discovery proposal

Canonical source of truth: elaborated Lean declarations plus explicitly registered semantic metadata. Generate an index; do not maintain contradictory hand-written JSON contracts. Human prose supplies intent and counterexamples, but is non-authoritative for proof status. Discovery is a versioned protocol, not a dump of unstable `.ilean` internals [L1]. A Lean exporter can use environment/declaration APIs, subject to toolchain pinning and an isolation boundary.

Illustrative record, **schema proposal only**, not an implemented format:

```json
{
  "schema": "lakeport.contract/v0",
  "id": "search.results/v1",
  "module": "App.Search.Contract",
  "sourceRevision": "<content digest>",
  "toolchain": "<exact Lean version and dependency lock digest>",
  "symbols": {
    "input": "Search.Input", "state": "Search.State",
    "event": "Search.Event", "output": "Search.Output",
    "transition": "Search.step", "invariant": "Search.Valid"
  },
  "protocol": {"definition": "Search.Protocol", "version": 1},
  "capabilities": [{"kind": "http", "scope": "search.read", "quota": "Search.Budget"}],
  "obligations": [{
    "statement": "Search.stale_result_preserves_current",
    "owner": "search-domain", "scope": "model",
    "status": "unchecked", "assumptions": [], "evidenceDigest": null
  }],
  "dependencies": [{"id": "network.reply/v1", "use": "contract", "digest": "<digest>"}],
  "boundaryValidators": ["Search.decodeReply"],
  "persistence": {"schema": "search-cache/1", "migration": null},
  "lifetime": "owner-epoch", "tracePolicy": "search.redacted/v1",
  "examples": ["Search.examples.staleReply"],
  "intent": "Show results for the latest accepted query",
  "nonGuarantees": ["remote availability", "remote truthfulness"]
}
```

The complete schema also needs:

- Fully qualified names, universe parameters, explicit implicit arguments, typeclass instances and normalized/elaborated statement digests. A pretty printed type string is insufficient as a compatibility key.
- Separate semantic/API, implementation, proof, environment and build digests; proof receipt binds all relevant inputs. A digest is an identity check, not proof of semantic equivalence.
- Exact axiom closure, unsafe/external implementations, code replacement hooks, partial definitions and native-evaluation trust. Distinguish “unchecked,” “checked,” “failed,” “stale,” “assumed” and “not applicable.” Never render all as a green badge.
- Entry/exit conditions, output meanings, error taxonomy, event order/cardinality, ownership, concurrency assumptions, time units/clock domain, limits and platform support.
- Allowed import edges, reverse consumers, proof dependency edges and proof-owner contact/role; no secrets or private runtime payloads.
- Source spans, minimal examples, adversarial counterexamples, proof explanation and reproducible check command. Truncation must return an explicit continuation/cut marker.

Suggested queries: `describe(id)`, `dependencies(id, edgeKinds, depth, budget)`, `whyDepends(a,b)`, `findPremises(goal, accessibleEnvironment)`, `impact(changeDigest)`, `obligations(id)`, `counterexamples(id)`, and `check(receiptInputs)`. Return bounded packages with token estimates and completeness flags. Retrieval relevance is advisory; the build uses the exact dependency closure. Context budget must never silently discard an assumption.

The discovery index is also untrusted input to an agent: escape instructions embedded in docs, distinguish evidence from commands, restrict tool authority outside retrieved content, and verify receipts against the source revision. A package author must not be able to turn a documentation string into build/secret access.

## Component contracts and proof composition

A component is more than `Props -> View`. Its contract includes inputs, internal states, admissible events, externally visible outputs, effect requests, ownership and temporal assumptions. Avoid a universal dependent type so intricate that ordinary edits require whole-application proofs. Use inexpensive algebraic states for common protocols; expose dependent refinements at important boundaries.

**Unverified Lean-ish signatures; schematic names and omitted definitions, not compilable framework code:**

```lean
structure ComponentSpec where
  Input : Type
  State : Type
  Event : State → Type
  Output : Type
  Valid : State → Prop
  Step : (s : State) → Event s → State → Output → Prop

-- Inputs arrive as raw data, and validation can fail.
decodeReply : ByteArray → Except BoundaryError ValidatedReply

-- An event protocol can describe a legal action in each state.
Event : Phase → Type
transition : (p : Phase) → Event p → Outcome p

-- A deterministic core returns descriptions, not arbitrary IO callbacks.
step : Model → Incoming → Model × Array Request × Array Output
step_preserves : Valid m → Valid (step m e).1

-- Interpreter correctness is a separate statement, relative to environment assumptions.
interpret_refines : Assumptions env → Refines (run interpreter requests) spec
```

An indexed `Event s` is useful inside trusted code. Network packets, queued UI callbacks and timers cannot arrive already carrying the required proof of current state. Decode a broad incoming event, check its identity/epoch/phase against the current state, then construct an admissible event or deliberately ignore/reject it. Otherwise the type is hiding the hardest part of the system.

Composition pattern:

1. Each component proves initialization establishes its invariant and each admitted transition preserves it.
2. An adapter proves the producer's output establishes the consumer's precondition, including protocol/version compatibility.
3. The parent proves shared-resource arbitration and cross-component invariants; a child cannot prove these in isolation.
4. The scheduler proves serializable admission/commit and lifetime rules. Interpreters separately satisfy allowed observable traces under declared environment assumptions.
5. A global invariant follows inductively from initialization and preservation. Liveness requires additional progress/fairness assumptions; it does not follow from a safe transition relation [V2].

Prefer observational equivalence/refinement at public boundaries over exposing implementation records. Beware abstraction leaks through transparent definitions, typeclass instances and broad simplifier sets: a proof can depend on more than named function signatures. No proposal here assumes that Lean definition changes preserve ABI, definitional equality, or proof cache validity automatically.

### Proof obligation categories and owners

Categories describe evidence scope, not ordered assurance levels. Canonical evidence is a per-property record of the statement, subject, proof/refinement, assumptions, tests and exclusions; categories cannot replace that record.

| Category | Required evidence | Primary owner |
|---|---|---|
| Shape | Types, exhaustive outcomes, validated boundary constructors, no unchecked contract receipt | Component author |
| Model | Initialization/preservation, decode soundness, protocol compatibility, deterministic transitions | Domain/protocol owner |
| Temporal | Stale-result rejection, cancellation admission, ordering, ownership/disposal, explicit liveness assumptions | Scheduler/protocol owner |
| Refinement | Optimized signal/store/renderer behavior corresponds to reference observable semantics | Runtime/backend owner |
| Operational assurance | Platform conformance tests, fuzzing, accessibility tests, fault injection, performance limits, reproducible artifacts | Release/platform owner |

Contracts state the required evidence for each obligation and deployment target. Unattempted obligations stay visible. Library authors own local theorems and public specifications; integrators own premise discharge, authority grants and composition; backend authors own FFI/runtime conformance; security reviewers own threat assumptions and trust exceptions. Agents may propose and prove changes, but must not unilaterally weaken an acceptance statement, axiom policy or hidden checker to make it pass.

## Deterministic core and capability effects

Use a pure, total, deterministic step model as the initial research baseline. All nondeterminism enters as explicit validated events: clock readings, random bytes, network replies, permission outcomes, persistence results, platform notifications and cancellation acknowledgements. Represent effect requests as closed data/typed operations. Do not put arbitrary `IO` closures inside a request and call that traceable.

Capabilities should be scoped values minted by the composition root: resource, principal/tenant, operation, expiry, quota and owner epoch as needed. An effect row or indexed request family can restrict which operations a component describes. It does not prevent arbitrary Lean code from importing `IO` by itself. Enforce module/import policies, hide constructors, audit external implementations and enforce authority in interpreters. A type index alone is not a sandbox, and Lean does not automatically give affine ownership of duplicated capability values.

Explore a small inductive effect language first; Interaction Trees suggests a path for richer compositional semantics [A2]. New `vcgen` support for custom program interpretations is a reason to test existing verification infrastructure before building bespoke proof automation [L8]. The interpreter's assumptions must cover real resource behavior; an unprovable OS/network claim must remain an assumption or tested conformance obligation.

### Environmental failures are legitimate states

Eliminate internal contradictions such as “success has no result,” “this request belongs to two owners,” or “accepted stale reply overwrites a newer query.” Preserve explicit outcomes for timeout, DNS/TLS/auth failure, revoked permission, storage full, corrupted data, process suspension, unsupported API, offline operation and user cancellation. A result can be unknown: a timeout after submission does not imply the server did nothing.

Use typed error categories with retryability and user recovery, rather than proving a fictional world in which IO always succeeds. A server-provided success may still contain incorrect domain data; validation proves the chosen predicate, not factual truth. Authentication/authorization must be rechecked where authority is exercised, not inferred forever from an old UI state.

## Async protocol and lifecycle semantics

Recommended baseline decisions, all to be tested:

- Every request has `(ownerId, ownerEpoch, requestId)` and a protocol/schema version. Request IDs are unique within a defined lifetime; define overflow/restart behavior. Replies carry correlation data; admission checks the current model.
- Cancellation closes the local admission gate immediately; physical cancellation is best effort. Specify separately whether an operation can be cancelled before start, interrupted after start, compensated, or merely ignored on completion.
- A late reply never revives a disposed owner or earlier hot-reload generation. Define parent disposal, child disposal order, subscriptions and cleanup idempotence.
- Serialize model transitions through an explicit event ordering policy. Determinism means the same ordered admitted event stream produces the same model/requests; it does not promise all physical races produce the same event stream.
- Use monotonic durations for deadlines; treat wall-clock/time-zone changes as events. An overdue timer may fire after suspension. Test timeout/reply ties under both orderings and define the winning rule.
- Retries require capped backoff, explicit jitter input, budget and idempotency policy. Network delivery is not inherently exactly once. Remote writes need server-side idempotency or reconciliation, and an `unknownCommit` outcome when appropriate.
- Bound event queues, traces, retries and in-flight effects. Backpressure/coalescing policies must preserve critical events; typing does not prevent denial of service.

Offline data needs a declared authority/conflict model. “Last write wins” depends on a clock/order policy and may lose edits; CRDTs are not a universal substitute for application conflict rules. Persist an outbox only when its replay and deduplication semantics are defined. User sign-out must separate credentials, queued work and cached data by principal.

Persistence contracts include schema identity, decoder bounds, migrations, crash atomicity and durability acknowledgement. Prove migration preserves the chosen domain invariant; test interruption between writes against the storage API's real transaction semantics. Unknown future schemas should fail safely or open read-only. Do not silently reinterpret old data. Hot reload is another migration: code/state/protocol/closures can change independently. If a migration is absent or invalid, reset the affected scope explicitly and report state loss; never cast old state into a new dependent type.

## Signals: formal semantics before implementation

A signal system should expose a small reference machine with states, commits and observable snapshots. Suggested initial contract:

1. Writable roots are changed only inside explicit transactions. Derived nodes are pure and cannot write roots, run effects, read hidden clocks or mutate the dependency graph through ambient operations.
2. A transaction reads a specified snapshot plus its own writes. Writes become visible atomically at commit; rollback exposes none. Choose nested-transaction behavior explicitly (initial experiment: flatten or reject, not accidental partial commits).
3. Reads of derived values after commit correspond to the same committed root snapshot. In a diamond graph, observers never see a mix of old and new roots. Lazy recomputation is permitted only if observationally equivalent.
4. Dynamic dependencies update atomically with recomputation; stale edges are removed. Cycles are rejected with a typed diagnostic in the initial model. General fixed points require a separately justified semantics.
5. Equality suppression is an optimization with a congruence obligation: consumers may not distinguish values treated as equal. Object identity or approximate floating comparison must not silently claim extensional equality.
6. Derived errors are explicit values with defined caching/recovery semantics. Async work changes roots through correlated events; a computed signal is not itself a promise.
7. Effects run only after a successful commit, once per defined invalidation/observation rule, with deterministic ordering. Reentrant writes enqueue a new transaction. Coalescing rules say which intermediate observations are intentionally omitted.
8. Signals/watchers belong to an owner epoch; disposal removes subscriptions and invalidates callbacks. Resource invariants bound live watchers/edges by reachable owners and explain any caches.

The TC39 proposal's omitted scheduling/transaction choices are evidence that these semantics need deliberate framework decisions, not evidence that a specific Lakeport choice is correct [S1]. Simply RaTT adds an important research direction: lifetime/time-leak guarantees may require restrictions on retained closures or delayed computations, not just a correct graph update algorithm [S2]. Do not claim its guarantees for unrestricted Lean functions.

Initial theorem targets: snapshot consistency, incremental/full recomputation equivalence, disposed-owner quiescence, determinism, and bounded retained subscriptions. For infinite streams distinguish productivity from termination of one update. Eventual rendering needs fairness and bounded work assumptions. A proof of functional output does not prove frame-rate, allocation, stack or binary-size bounds.

## Trusted computing base, security and privacy

Maintain **two trust inventories**:

- Logical: kernel/checkers, exact theorem statements and their semantics, axiom closure, trusted specification premises, native evaluation assumptions and any independently checked proof export.
- Operational: elaborator/build execution, toolchain/compiler/runtime, C and platform libraries, FFI/glue, renderer, storage/network implementations, package/artifact distribution, OS/browser and deployment configuration.

Proof erasure means refined values can be cheap at runtime, but a malformed external object cannot be safely accepted merely because its intended Lean type has a proof field [L2]. Build bounded decoders that produce values only after checking decidable predicates. Prove decoder soundness separately from round-trip completeness. For undecidable/expensive predicates, publish precisely what is checked, assumed, deferred or resource limited. Version every serialization boundary and fuzz malformed encodings, oversized lengths, duplicate fields, unexpected Unicode and numeric limits.

Policy proposal: no `sorryAx` or unapproved custom axioms in released obligations; audited ordinary logical axioms allowed; compiler/native evaluation trust explicitly classified. Core transition specifications exclude unreviewed `partial`, unsafe primitives, hidden external implementations and arbitrary IO. Audit transitive declarations and implementation hooks, not source-token grep alone. `partial` may be appropriate for an outer event loop; it must not be used as an unexplained proof of progress [L3].

Build AI-authored code in a sandbox without developer secrets or ambient network credentials. Pin dependencies, toolchain and artifact digests; record provenance/SBOM and license constraints. Treat compiled caches as supply-chain inputs. Strong rechecking should use clean inputs, not an environment already compromised by imports. Lean's comparator/export workflows warrant a dedicated experiment for high-risk proof submissions [L4,L8]. This does not claim sandboxing verifies theorem intent.

Application security obligations: capability checks at interpreters, tenant isolation, URL/origin scope, safe text construction and explicit unsafe HTML escape hatches, resource limits, authorization revocation, secure storage policy and platform permission handling. QuickJS fallback receives revocable scoped ports and resource budgets, not a universal host object. Evaluate whether interpreter isolation actually contains scripts before treating it as a security boundary.

Trace policies are part of privacy: secret fields must be excluded or transformed before logging, not scrubbed after upload. Include retention, consent, sampling and deletion behavior. Pure replay cannot require production secrets. Hashes of low-entropy private data can still leak information. Crypto API use alone does not establish protection against code injection or key compromise [U3].

## Observability, replay and inspectability

Proposed trace record: contract/revision, owner epoch, ordered event sequence, request correlation, commit ID, model/schema digest, effect outcome classification, timing domain and redaction policy. Separate semantic events from nondeterministic diagnostics. Record externally supplied values needed for replay, subject to privacy policy; when omitted, explicitly mark replay incomplete.

Replay runs the pure core against recorded events and a no-side-effect interpreter. It must never resend email, payments or other external writes. Compare model/output/request traces, not wall-clock timestamps. Replaying application logic is weaker than reproducing physical rendering or thread scheduling. Record scheduler decisions when testing those properties.

For human-unreadable priority, optimize agent consumption through explicit AST/typed indexes, stable semantic IDs, canonical records, small coherent interfaces and machine-checkable obligations. Keep a generated human view of every contract: intent, exact statement, assumptions, rejected examples, trust footprint, ownership, source links, effect trace and change impact. Avoid identifiers or syntax designed to defeat audit. Human familiarity can be secondary; human ability to inspect and contest a claim cannot be.

TSX-like Lean syntax should lower to an inspectable typed semantic tree and show source-to-generated-node mappings. If a macro or typeclass changes statement meaning, the discovery output must make that visible. Proof acceptance of a vacuous or altered statement is a serious defect even if the kernel works correctly.

## Accessibility, localization and text are contract concerns

A view contract should include semantic roles, accessible names, focus order/return, keyboard actions, disabled/busy/error announcements, live-region policy and stable identity. Validate structural constraints in Lean where practical; verify actual assistive-technology behavior on each backend. WCAG criteria remain a useful acceptance source rather than something types automatically satisfy [U1].

Text is not an array of independently drawable characters. Plan for grapheme editing, composition/IME, shaping, font fallback, bidi, caret/selection, wrapping, dynamic type and accessibility zoom. External text is untrusted data; sanitize only for the relevant sink while preserving user meaning. Localized strings need typed arguments and plural/select support, locale-sensitive numbers/dates and explicit language/direction. Locale/time-zone changes are observable events [U2].

Agent automation needs semantic selectors tied to stable view IDs and accessibility identities. Pixel-only snapshots miss focus and announcement bugs. Formal validity of a tree does not establish usable translated layout, correct contrast or culturally correct content. These are backend conformance and human evaluation obligations.

## Incremental invalidation and proof maintenance

Keep separate graphs for imports, elaboration dependencies, proof premises, implementation calls, schema versions and runtime owners. A public theorem may remain textually unchanged while an implicit instance, imported notation, simp rule or underlying definition changes. Cache keys must include the relevant elaboration environment; initially prefer conservative module rebuilds over unsound fine-grained reuse.

Change classification proposal:

| Change | Minimum action |
|---|---|
| Implementation only, public semantics unchanged | Recheck refinement/local proofs; rerun affected backend conformance; verify actual compiler/Lake rebuild behavior |
| Exported statement, typeclass instance, notation or capability change | Re-elaborate consumers and invalidate dependent proof receipts and discovery packages |
| Proof term only | Recheck trust/axiom closure and artifact identity; downstream reuse only with a validated cache policy |
| Schema/protocol or state layout | Check migration/compatibility and runtime generations; never assume hot-reload compatibility |
| Compiler/toolchain/native dependency | Clean verification baseline, artifact provenance and operational regression checks |

Measure proof maintenance cost: elaboration/checking time, memory, obligations touched, tactic instability, proof-term size, automation retries, agent context/tool calls and human review effort. Use explicit theorem APIs and curated simplifier/spec sets. Place budgets on tactics and report timeouts separately from false statements. Generated proof terms can be cached only with validated inputs; retained failure examples are often more valuable than retries.

CI proposal: manifest freshness and dependency policy; compile/check exact exported declarations; inspect transitive axioms/trust; independent recheck appropriate to threat; unit/property/model tests; boundary fuzzing; reference-versus-optimized differential tests; platform conformance; accessibility/text checks; performance/resource gates. No single “proofs pass” badge should imply all layers passed. [V1] is useful for finding false conjectures before expensive proof work.

## Adversarial acceptance criteria

These are proposed acceptance tests, not completed experiments. The checker and requirement definitions must be protected from the implementation agent.

| Attack/fault | Required observable outcome |
|---|---|
| Insert `sorry` in a transitive dependency, add false axiom, use native evaluation | Receipt fails or explicitly reflects a permitted trust tier; no unchanged green assurance |
| Redefine notation/instance so the desired theorem becomes trivial | Exact exported elaborated statement comparison detects change; intent review sees the deviation |
| Hide IO in a signal computation, arbitrary effect closure or external implementation | Module/effect audit rejects it or names the trusted exception; interpreter authority still holds |
| Old search reply arrives after new query, cancel, disposal, sign-out or hot reload | No stale commit, owner revival or cross-principal data exposure; terminal disposition is traceable |
| Request times out after remote write succeeds | State records uncertainty/reconciliation, avoids unjustified retry/exactly-once claim |
| Diamond signal update, branch dependency switch, recursive cycle | One consistent snapshot; stale edge removed; cycle has a defined diagnostic |
| Equality function conflates distinguishable values | Refinement check/counterexample fails; optimization not accepted on API shape alone |
| Crash during migration/outbox write; future/corrupt schema | Recovery matches documented atomicity, no invented valid state or duplicate side effect |
| Forged discovery index, truncated assumptions or stale proof receipt | Rejected against exact build inputs, explicit incompleteness; no tool authority from retrieved prose |
| Malicious build dependency | Isolated build cannot read secrets or alter acceptance evidence; proof checking runs in a clean trust context |
| Event storm, unbounded retry, retained watchers | Defined backpressure/resource failure; memory and queue budgets remain measurable |
| RTL/IME input, keyboard-only modal, zoom, screen reader | Correct text/focus/announcements on each supported backend, with explicit unsupported cases |
| Replay of production write trace | No real write occurs; missing/redacted events mark replay incomplete |

## Research experiments and prioritized backlog

No production framework code or experiments were implemented in this assignment. The source investigation is complete; the following are concrete next studies with exit criteria.

### P0: establish meaning and trust before syntax

1. **Contract exporter spike.** Pin Lean; export a tiny component's exact statement, axiom closure, premises, implicit instances, source spans and public/private boundary into a versioned record. Mutate a notation/instance, transitive theorem and toolchain. Exit: all affected receipts invalidate; bounded queries show every assumption or an explicit cut. Compare supported environment APIs with `.ilean` parsing; prefer the former.
2. **Stale-result model.** Model two requests, cancellation, disposal and reload epochs in a small total transition system. Exhaustively enumerate bounded event permutations; prove stale results cannot update the current view. Include timeout-after-remote-success. Exit: separate invariants from fairness-dependent progress and preserve uncertainty states.
3. **Build/proof threat experiment.** In an isolated disposable environment, use benign fixtures for transitive `sorry`, unapproved axiom, altered statement and an attempted forbidden build action. Compare build, axiom audit, rechecker and comparator coverage for the pinned release. Exit: documented trust matrix, no claims that token scanning or a single checker stops all malicious builds.
4. **Verification infrastructure trial.** Express a tiny request DSL/reference store with `Std.WP`/`vcgen`; compare direct induction, Hoare-style proof and an ITree-inspired model. Exit: choose based on clarity, check time and extensibility; do not build a new proof engine before this result.

### P1: reactive semantics and composition

5. **Signal reference-versus-optimized laboratory.** Start with finite acyclic graphs, transaction snapshots and owner disposal. Generate dynamic dependency switches and diamond graphs; differential-test a lazy implementation against full recomputation. Prove core equivalence and disposal properties. Exit: explicit treatment of equality, error, cycle, reentrancy and nested transaction cases; bounded retained resources under the chosen ownership model.
6. **Dependent protocol ergonomics.** Compare broad algebraic events plus validated admission with fully indexed local events for a search component and multi-step editor. Ask agents to change protocol versions without weakening tests. Exit: measured proof churn, retrieval size and failure explanations; choose dependence where it earns its complexity.
7. **Composition boundary exercise.** Connect two components competing for one resource; deliberately violate an output/input assumption and shared invariant. Exit: local proof remains valid while composition fails with a useful witness, showing obligation ownership is real.
8. **Reload/persistence compatibility study.** Change state/schema/event versions and leave requests in flight. Exit: supported migrations preserve declared invariants; unsupported changes reset explicitly and revoke old epochs. Measure proof invalidation separately from runtime reload latency.

### P2: platform and agent evidence

9. **Backend semantic conformance.** Feed identical semantic events to web/native adapters; inspect accessibility trees, text behavior, failures and resource lifecycle. Exit: published capability gaps instead of pretending all platforms share semantics. Native builds, if needed later, use the linked macOS VM and device tools under workspace instructions.
10. **Agent discovery ablation.** Fresh, private tasks with held-out dependency changes: prose-only, raw-source, structured contracts, and contracts-plus-counterexamples. Match model, harness, tool budget and task allocation; multiple runs, blinded protected acceptance, record all costs and failed attempts. Exit: report correctness and maintenance cost, not only completion rate. [E1] motivates premise-aware retrieval; [E2,E3] motivate controlled harnesses and anti-gaming safeguards. No present source establishes the winning format.
11. **Human audit ablation.** Compare conventional Lean source with dense generated source plus contract views. Ask reviewers to find a weakened theorem, hidden capability and replay privacy leak. Exit: agent improvements count only if humans can still locate and explain material risks.
12. **Long-lived application fault campaign.** Suspend/resume, revoke permission, fill storage, rotate credentials, change locale, disconnect/reconnect, duplicate/reorder replies and restore older persistence. Exit: every event has an admission/recovery path and no silent state corruption; quantify resource/performance regressions.

### Open decisions needing evidence

- What is the minimal contract vocabulary that supports agent edits without forcing unnecessary proof detail into every component?
- Can semantic implementation changes be hidden behind stable theorem APIs without excessive abstraction and proof overhead?
- What signal ownership restrictions are needed for useful lifetime guarantees in ordinary Lean, given no automatic affine type discipline?
- Which effects can be given meaningful executable reference semantics and which remain tested trusted adapters?
- How much of renderer correctness should be proved: semantic tree construction, reconciliation, layout, focus behavior, pixel output, or a staged subset?
- What is the target threat model: honest agent mistakes, malicious packages, adversarial generated proofs, compromised compiler, or combinations? Assurance requirements and costs differ.
- Can Lean-only authored platform glue remain practical without QuickJS becoming an architectural center? This research does not resolve backend feasibility.
- What are acceptable context, checking, binary size, startup and frame-time budgets? Proof erasure alone answers none of them.

The recommended next investigation is the P0 cluster: contract export/invalidation, stale-result semantics, trust auditing and a tiny `vcgen` trial. Together they test the program's differentiator—AI-editable, checkable boundaries—before committing to view syntax or a high-performance runtime.
