# 93 — Independent coordinator retry intents

Design disposition only, following Fable counsel delivered in the conversation under task `13df0508-4a21-438c-a264-dfad6ca922e2`. No driver, Types or Kernel implementation is accepted here. The accepted Stage1 checkpoint and ongoing Stage2 proofs remain tied to their original sources. Driver edits still wait for the staged pure checkpoint's acceptance and preservation.

## Decision and ordering tradeoff

Use four closed optional slots: acknowledgement, observer drain, completion delivery, and pre-Go copy. Each stores its own correlation key and retry status. Do not use one shared backoff token, and do not globally block old-app input whenever any slot waits.

Adopt completion-order head-of-line delivery for the Lean driver: select the first owned, non-orphan, undelivered completion in the broker's retained completion order. A waiting or exhausted delivery head blocks later deliveries within that binding; it does not block otherwise eligible input or copy. This is an explicit scheduling restriction compared with the old API's arbitrary requestDelivery origin, not a fairness or starvation guarantee. Skip-ahead delivery would require a separately reviewed keyed collection. The future public/internal boundary must prevent direct messages from bypassing this selection or an existing retry restriction.

Copy retains the current first-eligible table selection. Drain selects the app queue head through the configured observer call. Ack binds the single exact awaited Publication. Four optional fields give a fixed storage shape; do not rely on the counsel's stronger three-occupied-slot bound until its full transition invariant is checked.

### Delivery-slot serialization clarification

The single delivery slot is conditional on class serialization, not merely on the single-flight invariant. While that slot is occupied, no different origin may start a delivery, including after a new completion arrives. A waiting or exhausted slot blocks the delivery class; a ready slot retries only its retained origin; a flying slot matches only its active attempt. The slot is cleared only by that origin's accepted delivery or an explicitly justified invalidation. Input and other eligible purposes retain their separately specified admission behavior. Public/direct requestDelivery must enforce the same restriction.

The frozen Broker.complete appends new completions, so a later-arriving completion for an earlier-enrolled origin does not precede an existing completion in the adopted completion-arrival order. This source fact alone is not a proof of all eligibility/head stability. Do not substitute enrollment/table order or recalculate a head to overwrite an occupied slot. Add the concrete later-origin rejection → earlier-origin completion → attempted different-origin delivery discriminator. If the intended scheduler must serve another origin while the first waits, this four-slot design is insufficient: use separately reviewed origin-scoped delivery retry entries. No driver types or implementation are frozen by this clarification.

## Identity, state and attempts

Use a closed RetryKey sum carrying kind, full Binding, failed-attempt nonce and exact Publication or origin as appropriate. A raw Token is insufficient: current copy tokens use purpose input. Retained ack evidence additionally records the admitted hostAck or correlated remounted source and the first second-leg token.

Statuses are flying, waiting, ready and exhausted. The count means **attempts issued in this lineage**. The first issued call/copy has count one; each later mint increments it once. A rejection or copyFailed changes status to waiting/exhausted without incrementing that issued count again. A resume neither increments nor resets it. Profile validation requires positive configured maxima; maximum one permits one attempt and then exhausts on rejection.

The record must exist from the first issued attempt (including copy), so its count and token are unambiguous. Each mint updates the slot to flying with the fresh current attempt token. While flying, that token equals the corresponding active Flight or Copy token. It is **not distinct from its own flight**. Other occupied slots have distinct attempt nonces; waiting/ready/exhausted slots have no corresponding active attempt. All retained tokens are below the monotone nonce frontier. The original source-ack token may remain as historical lineage evidence.

A matching readiness resume is accepted only for a waiting slot and matches every key field. Its sole scheduling effect is waiting to ready; it may arrive while another kind is active. It emits no call/copy/Go and clears no other slot. Duplicate resume, wrong kind/origin/Publication/nonce/route, and resume against exhausted are exact-old stale rejections. Ordinary admission guards still apply when a ready slot is later selected, and resume permission is consumed by that fresh mint.

Normal rejection retains the intended operation and waits for its own readiness evidence. Trap, timeout and malformed replies follow the existing authority fault policy, never automatic replay. A copied result clears its copy slot when Go is admitted; no copy retry can reproduce a post-Go dispatch. Post-Go uncertainty remains journaled.

## Lifetime and correlation

- Successful Presented clears its matching ack slot. A publication rebound invalidates old ack evidence and requires the new correlated first leg. Under the rollback barrier, plain hostAck rejects; only correlated remounted can establish the source evidence.
- Accepted drain clears its drain lineage. The claimed queue/readiness stability while a drain waits must be derived from actual transitions, not assumed from host input.
- Accepted delivery clears that origin's delivery lineage. Completion/unknown appends do not erase a waiting restriction. Terminal or revoked eligibility invalidates only the affected intent under an explicit transition rule.
- Activate and revert clear old-route retry metadata. Revert does not restore old tokens; the remount barrier precedes renewed service. A new route receives fresh retry budgets. This externally initiated reset is not an observation-free progress argument.
- Active-authority fault/quarantine invalidates its slots. A candidate-only load/rebuild failure that leaves the old binding live must preserve old-app retry restrictions. Do not interpret “clear on fault” as clearing every slot for every candidate failure.
- Stage1 same-token hostAck causality changes to exact admitted source evidence followed by a validated rejection/resume lineage to the current token. Retain the old theorem historically or as a no-retry corollary; do not assert it unchanged on new driver sources.

There is no adopted operator reset of exhausted attempts. Reload/restart and future explicit recovery policy remain distinct. Readiness resumes are named trusted port observations until an actual capacity-observation port exists; current rejected messages do not prove resources became available.

## Selection and proof gates

Within eligible ordinary work use ack, drain, delivery head, then copy head. Waiting/exhausted slots skip their own purpose without suppressing other eligible purposes. Necessary cleanup/revert and automatic valid-seam activation must still be considered before returning wait/park; the exact selection function must make its priority explicit. One advance performs one actual transition and returns continue, wait or park. No unconditional internal-settles, fairness or bounded-latency claim is adopted.

Before freeze, prove per-kind health, cross-kind slot frame, fresh mint and one-shot resume causality, issued-attempt bounds, flight/copy exclusion, exact invalidation, head stability and source-ack retry lineage on actual definitions. Validate the old delivery-rejection → external commit → ack rejection/retry sequence: ack completion must leave delivery waiting until its own resume. Also cover delivery plus failed-copy coexistence, three/four-slot reachability as applicable, wrong/duplicate resumes, second rejection, maxima one/two, candidate-only failure, active fault, route switch/revert, stale old-route resume, and rollback remount retry.

Required semantic discriminators include shared-slot overwrite, selection ignoring waiting, clearing all slots on one resume, attempt reset on resume, nonce reuse, and plain hostAck bypassing the rollback barrier. Structural/type failures receive separate credit. Rejections of load/checkpoint/rebuild/remount retain their separately designed cleanup/fault behavior; this four-slot decision does not invent automatic retries for them.

## Open rollback-remount failure port

Source inspection identifies a separate first-leg gap to reproduce before driver freeze. Revert emits a remount directive with a retained remountToken and an empty-origin awaited Publication, while Flight is none. Current rejected/trapped handlers correlate through Flight; presentationFailed reaches beginCall(remount), which is barred by the rollback barrier. The later remounted → presentationAck → trap case does not cover failure of this earlier remount directive.

The owner is preparing an exact reachable witness. No new failure policy is adopted here and no accepted source is changed. Before a real trampoline uses this directive, specify correlated remount-token rejection/trap/timeout handling, its retirement/quarantine or other explicit disposition, and stale late-remounted behavior after terminal failure. Keep normal capacity refusal distinct from an indeterminate trap if the actual port exposes that distinction. This remains a design and runtime integration gate, not a contradiction of Stage1's bounded call/ack theorems.
