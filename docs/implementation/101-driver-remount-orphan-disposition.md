# 101 — Driver remount failure and orphan disposition

Parent design disposition after reading report39's complete post-report100 proposal and the current `Kernel.fault` and `dispositionsOK` definitions. This authorizes a versioned pure implementation increment, not acceptance or runtime deployment. Reports93 and100 remain governing constraints; the accepted518-file checkpoint remains immutable.

## Adopted remount protocol

Adopt the proposed closed `RemountFailure` and `RemountLeg` types and dedicated token-correlated `remountFailed` input. Admission requires the exact retained full token, current binding, remount purpose, live authority, rollback barrier and issued leg. Successful `remounted` consumes that leg once into exact retained source evidence. Plain `hostAck` and `presentationFailed` cannot discharge the rollback barrier. Generic first-leg rejected/trapped messages remain stale; the future adapter must use the dedicated input.

A correlated refusal changes only the leg to refused. It emits no authority directive or broker action and does not quarantine. Service parks until an explicit session restart; no automatic first-leg retry or readiness resume is introduced. This is a coordinator state change, not whole-coordinator exact-old. The claim that the app and physical host were untouched is a named future refusal-port obligation. The parked state is an explicit recovery limitation, not successful persistent-session HMR.

Correlated trap, timeout or applyFailed consumes the leg to failed and invokes the active-authority fault policy. Late success/failure reports are exact-old. Reachable rollback publication has empty origins, which must be derived when proving broker preservation through fault; do not generalize that frame to arbitrary fault states. Successful second-leg Presented clears the barrier and leg. Second-leg trap is terminal under quarantine.

Timeout does not prove execution termination, cancellation or absence of late physical writes. The future bridge must isolate or terminate outstanding work before restart/reuse. No physical timeout theorem, renderer capacity guarantee or epoch coupling follows from this model change.

## Adopted orphan policy

Orphaning becomes permanent only at successful seal. Strengthen rebind validation with absence of a historical sealed orphan for that exact OriginId. Rebinding such an origin rejects validation exact-old; an open handed orphan must be restated as orphan. Withdrawn origins remain outside the open domain. Validation followed by revert does not seal an orphan.

Keep journal payloads, late completion/unknown admission and existing delivery filtering intact. Explicit adoption remains a separate future migration/policy protocol; neither numeric grant lifetime nor opaque checkpoint bytes establishes receiving-ticket authority. Do not implement an optional diagnostic classifier in this increment unless needed by the actual driver result; any claimed equivalence must cover the whole validator.

## Serial implementation and acceptance gates

The existing owner and serial Sol may now implement these Types/Kernel changes together with the already-adopted report93 driver contract. No new reviewer or fanout, upstream edits, runtime work or protocol redesign is authorized by this note. Use the global compile lock and `-j1`, yielding at natural bounded invocation boundaries.

First produce and compile the concrete Profile, retry-slot, source-evidence, remount-leg and external/internal message signatures. Report the exact transition and theorem delta before expanding the driver proof campaign. Then implement one transition per advance with explicit continue/wait/park. Retain fixed ack/drain/delivery/copy slots, occupied delivery-class serialization even through direct requests, issued-attempt accounting, positive maxima, scoped one-shot resume, candidate-only fault continuity and genuine zero-command control authority. Do not assume maximum-three slot occupancy.

Replace same-token hostAck causality explicitly with admitted source evidence plus validated retry lineage to the current fresh token. Preserve the historical statement on accepted bytes and recheck target safety, mint uniqueness, call/copy exclusion, reservation, Copy provenance and activation guarantees on the changed implementation. Semantic changes to old witnesses require recorded before/after expectations, not retrospective rewriting of accepted evidence.

Freeze the report39 discriminator set before executing it. Required coverage includes refusal versus indeterminate first-leg failures; every token/binding mismatch; terminal late results; productive empty-origin remount/ack; duplicate first legs after ack rejection; bounded fresh retries; out-of-order completion with delivery-class serialization; candidate fault preserving live old restrictions; sealed-orphan denial versus validated-then-reverted permission; and non-orphan delivery past an orphan. Keep proof stops, type failures and compiled semantic mutant failures separate.

No fresh whole acceptance is granted here. Driver conformance, readiness-resume truth, physical copy/application, isolation and restart, grants and deployment policy, practical HMR and all-platform runtime gates remain open.
