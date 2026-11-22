# 11 — One authoritative state, projected signals

Status: 2026-11-10. Bounded checked semantics experiment, not an implemented framework or platform feasibility finding. Scope is `experiments/composition/` and this report. Read the completed contracts README and all five Lean modules, plus `docs/architecture.md`. No `sources/` directory exists in this checkout. Existing experiments/docs were not modified. No network, browser, device, host access, installation, commit or PR was used.

## Decision and ownership

Choose **canonical first-order domain state updated only by admitted pure transitions**. Signal roots are projections of committed state. Derived signals are pure views of those roots, with incremental implementations required to equal the reference projection. A root setter cannot bypass a domain admission check. There is no independently mutable signal model to reconcile with component state.

The small implementation is [Model.lean](../../experiments/composition/Model.lean). `State` contains a counter with `count ≤ 10`, branch visibility, an owner/reload epoch, request serial, pending flag and optional reply. `Event` and `Command` are named algebraic constructors, with first-order payloads. `prepare : State → Event → Except Error Prepared` performs pure admission and returns a candidate state plus command descriptions. `transact` publishes through `commit`. Only `Reachable.init` and `Reachable.step` generate authorized traces. Lean source constructors remain public in this experiment: this is a trace semantics, not a sealed runtime API or proof that arbitrary client code cannot manufacture a state. Production must expose validated initializers and dispatch handles rather than writable store internals.

The small invariant intentionally excludes many app rules. A bound stored as evidence makes `preserved` immediate; the more informative checks are the admitted increment, cap rejection, exact projected result, current/stale reply and migration relation. Successful witnesses prevent the all-error implementation from satisfying this corpus.

Local ephemeral component state must use declared slots in the same store and ownership/admission discipline. This can be partitioned by owner and projected on demand; a single authority does not require one giant record or serializing every slot on every update. Uncontrolled private mutable signals would recreate the design gap. Pure computed caches are disposable and reconstructible. Host caches are replicas governed by a protocol, never a second domain authority.

Tradeoff: explicit messages, schemas and admission are more verbose than arbitrary captured callbacks. They make reload, replay and agent inspection tractable. `Event.increment`, `Event.request` and `Event.reply` stand for stable named handler IDs; codecs must encode names/schema versions explicitly rather than constructor ordinals. No handler or command retains arbitrary closures. Proof fields are reconstructed by decoding/validation, not serialized as executable proof objects. Actual codecs, named-ID stability and schema validation are proposed, not implemented here.

## What is checked

`project` produces roots `(count, answer)`, `doubled = 2*count`, `total = count + doubled`, and an optional detail identity. `counter_projection` proves an admitted increment changes the root and derived total coherently. A reachable witness takes zero to one and produces total three. `Coherent s v` means exactly `v = project s`; it deliberately relates domain state and view, rather than checking only internal agreement among signals.

`refresh old next cache` reuses the numeric derived fields when `old.count = next.count`, and otherwise recomputes them. `refresh_correct` proves equality to `project next` assuming the old cache equals `project old`. Thus an answer/branch-only change may reuse the numeric values. This is one pure incremental rule, not general dynamic dependency tracking or an optimized scheduler. The bad view `inconsistent` changes the root to one while canonical state is zero; `inconsistent_rejected` proves incoherence. An additional negative file tries to prove the inconsistent root equals the canonical root and fails.

Async admission requires the complete `Ticket = (Epoch, request serial)` to match and `pending = true`. `Epoch = (owner ID, lifetime, reload generation)`. Starting a request increments its serial. Disposal increments lifetime; reload increments generation; both clear pending. `stale_epoch` rejects any different epoch; `current_reply` settles an admitted reply. Concrete examples accept result 42, reject a pre-reload reply, reject a pre-disposal reply, and leave the post-reload answer empty after rejection. The second negative fixture attempts to prove a stale reload ticket is admitted and fails. Repeated replies also fail because pending becomes false; repeated requests invalidate earlier serials. These are local admission guarantees, not physical cancellation or remote execution guarantees. IDs/counters are mathematical naturals; finite encoding overflow, owner allocation uniqueness, disposed-handle access and lifecycle admission remain obligations. In particular, `dispose` models epoch invalidation, not a permanent tombstone denying all future events.

Dynamic branch policy: detail has fixed tag 1 under its parent's `(owner, lifetime, reload)` identity. Hidden means no detail projection; visible means that identity is present. Counter/answer changes preserve the visible identity; toggling twice removes it. This branch has no independent owner, local slots or asynchronous handlers. Reappearance may use the same structural key, but absence ends the mounted host instance and clears any host-local instance state. It does not resurrect an old callback. A future independently owned branch needs a fresh incarnation/owner epoch on remount and corresponding stale-event tests. This sample establishes one dynamic projection and explicit identity policy, not keyed-list reconciliation, edge collection or arbitrary child ownership.

`migrate : Old → Epoch → Except MigrationError State` accepts old count at most ten, preserves that count, resets transient request/branch data and installs the supplied target epoch. `migration_success` proves the new invariant **and** equality to the old count on success. Old count eight succeeds; eleven is incompatible. The explicit `resetOnError` policy resets incompatible state to zero at the target epoch. Rejection instead can retain the old artifact/checkpoint; the caller must choose policy before activation. Migration itself does not silently reset. The caller must supply a fresh target generation; freshness, atomic code/store activation and rollback after host activation failure are not proved. This is a typed pure schema migration, not working HMR.

## Transaction boundary and effects

Before commit, proposed roots, cache/dependency changes, outputs and command descriptions are speculative. Abort discards them all and retains the previous committed store. Here `Prepared` carries only state and commands; `abort` proves error publication yields `(old, [])`. No IO occurs in preparation. A larger transaction must validate and stabilize the whole candidate before issuing anything. Nested batches, derived failures and staged multi-event rollback are not implemented in this sample.

After commit, interpreters may issue the returned command descriptions and observers may enqueue later events. They must not synchronously mutate the just-published version. Async results pass admission again; a once-valid ticket is not timeless proof. Host failure after local commit does not retroactively abort the committed transition. A remote write may already have succeeded despite timeout, cancellation or reload: record unknown outcome and reconcile, using service-backed idempotency if available. There is no exactly-once claim or local rollback of external reality. The checked command here is only a fetch, so uncertain-write handling is a handoff requirement, not demonstrated behavior.

**Atomic commit is reference semantics. Physical publication proof remains later.** `observe` returns either the old state with its projection or the new state with its projection, and `observational_consistency` proves both cases coherent. It assumes an observation boundary. Version-pinned reads, a guarded root/version swap or another physical protocol must implement it without mixed-version reads, including reentrancy and observer callbacks. Observational consistency does not require materializing full snapshots: persistent structure, lazy reads and partial cache patches are possible if every permitted observation refines this relation. The concrete `project` record is an oracle, not a mandated allocation strategy.

Native text editing needs a **host-local synchronous protocol** for IME, composition, selection and immediate feedback. Declare ownership and sequence/versioned edit events, acknowledge accepted domain edits, and define reconciliation for rejected edits or reload. Host-local composition buffers are protocol state with a specific lifetime, not a hidden duplicate authoritative domain string. Lean/Wasm round trips cannot be assumed to meet native synchronous deadlines; no such timing or text protocol was implemented or proved here.

## Cost, checks and evidence

`projectionVisits` is an explicitly defined logical count: three fixed numeric visits plus one visit for a visible detail branch. `bounded_visits` proves at most four. It is a bound for this chosen fixed traversal accounting only. It is not instrumentation of Lean evaluation and excludes even root-answer copying, arbitrary-precision arithmetic, equality, allocation, RC, queues and host work. It establishes no wall-clock, heap, compiler, incremental graph or Wasm performance guarantee.

Run from the repository root:

```sh
python3 experiments/composition/check.py
```

The script uses `/dev/shm/lakeport-contract-toolchain-ubuntu/lean-4.35.0-linux/bin/{lean,lake}` directly and removes this experiment's `.lake/` before building. It runs exactly `lean --version`, `lake --version`, `lake build`, `lake env lean Audit.lean`, and `lake env lean negative/{Inconsistent,StaleReload}.lean`, with absolute pinned executable paths and working directory `experiments/composition`. No external package is declared; no global configuration changes. `.lake/` and Python caches are ignored.

Final actual run: six commands checked, clean build and audit exited zero, both negative fixtures exited one with `is false` diagnostics. All 29 named axiom audits passed the allowlist: empty closure or standard `propext` / `Quot.sound`; no `Classical.choice`, custom axiom, `sorryAx` or compiler-trusting decision axiom appeared. Sources use no `sorry`, custom `axiom`, `unsafe` or `native_decide`. Positive examples use kernel reduction or ordinary proof tactics. The final clean build took approximately 1.97 seconds and the separate audit 0.63 seconds on this machine in one run, not benchmarks. Earlier drafts failed on record-update indentation and an initial build command was issued from the repository root without a lakefile; these were corrected before the recorded clean run.

[checks.json](../../experiments/composition/evidence/checks.json) contains exact commands, return codes, monotonic elapsed times and per-symbol axiom closures; adjacent logs contain full diagnostics and evaluated counter/stale/migration results. This is minimal prototype evidence, not an exporter, source digest receipt or claim of semantic dependency completeness. The checker checks its explicit audit list, not every possible future declaration. No production code, runtime scheduler, native build or compiled Lean Wasm artifact was exercised.

## Public signatures and handoff prerequisites

The following are proposals around the checked interface, not additional compiled framework APIs:

```lean
-- M0: wire validation constructs proof-bearing values; stable names, not closures.
decodeEvent : SchemaVersion → Bytes → Except DecodeError Event
encodeCommand : Command → Bytes
-- M1: app-specific, pure; rejection cannot carry issuable commands.
prepare : State → Event → Except Error Prepared
-- Framework owns dispatch/store access; app receives a read view, not a setter.
dispatch : OwnerHandle → EncodedEvent → IO (Except DispatchError CommitReceipt)
-- M2 generic oracle, instantiated by an M1 app; no import cycle needed.
project : State → View
refresh : State → State → View → View
refresh_correct : Coherent old cache → refresh old next cache = project next
-- M6: caller supplies the fresh target epoch; rejection retains old activation.
migrate : Old → Epoch → Except MigrationError State
activate : VerifiedArtifact → Checkpoint → MigrationPolicy →
  IO (Except ActivationError ActivationReceipt)
```

`Bytes`, wire errors, handles, receipts and activation types above remain unspecified. Before handoff: freeze canonical slot/schema ownership and identity scopes; specify no writable roots; supply codec round-trip and invalid-input cases; seal mutation access; bind artifacts to schemas/handlers; require a coherent cache precondition; define fresh-epoch allocation and tombstones; freeze reset versus rejection; and specify host command issuance/acknowledgment versus uncertain outcomes. M2 should be parameterized over the state/projection contract, with app instantiation composing M1 and M2. It must not reintroduce a second writable state API or create circular module imports.

The richer Lean authoring/API sample set is still a **pre-fanout gate**: accessible editable text with IME/selection; form validation and denied submission; dynamic branch with independent child owner and late reply; keyed insertion/removal/reorder with local state; shared parent resource conservation; nested abort and reentrant observer; async loading/error/retry/unknown write; compatible/incompatible/crashing reload with graph rebuild; and typed view/event authoring with useful diagnostics. Include productive witnesses and adversarial mutants for each. The existing tiny TSX-like constructor experiment remains relevant to view syntax but was not copied: syntax adds nothing to this state-authority test. No general DSL was built. Only after these contracts compose should optimized-runtime/host teams fan out against frozen conformance fixtures.

## Limitations and module consequences

M0 must define validated first-order schemas, stable handler/slot/owner identity and reconstruction of invariants. M1 owns admitted pure domain transitions and command descriptions. M2 owns projected roots, derived views and the observation/refinement contract; it does not independently own writable app state. M6 migrates the same canonical store, rebuilds disposable derived state and switches code/admission generation together. This resolves the proposed M1/M2 authority ambiguity at the reference-model level; it does not finalize those modules.

Lean-only app logic, signals, typed TSX-style views, HMR and proofs across all target families remain the intended product. Compiled Lean Wasm remains the priority web route; this experiment neither validates it nor substitutes JavaScript generation or server execution. Remaining limitations include no codec/runtime authority enforcement, general graph scheduler, physical publication proof, host text protocol, HMR loader, list identity refinement, artifact binding, resource/progress proof or platform conformance. The checked model is small enough to challenge and compose; passing it is not evidence that the complete framework exists or that its specification is adequate.
