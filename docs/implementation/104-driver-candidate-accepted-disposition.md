# 104 — Exact pending candidate call with wrong-kind Accepted

Parent disposition of Fable counsel 6929c7b4, based on actual Kernel.matching/acceptReply/candidateFault and DriverCore/State/Calls source inspection. This is a new, bounded Driver-layer transition delta, not a defect claim against accepted Stage2 safety and not acceptance of the new driver. No runtime result or bridge blame attribution is established.

## Adopted change

Authorize an Accepted-only wrapper in DriverCore and its use by DriverCalls.acceptCall. Keep frozen Kernel and Types unchanged. Before editing, preserve the current focused driver source/artifact checkpoint and preregister the before/after cases below as an addendum to report101. Coordinate implementation after the ongoing profile/snapshot invariant work so the frame proofs use the same definitions.

Define precandidatePending over the actual retained Reload and exact entire pending Flight token. Its guard requires: not paused; reload.oldBinding equals current binding; candidate instance differs from current active instance; the token binding equals current binding with exactly the candidate instance substituted; and phase/purpose is offered/load or checkpointed/rebuild. Preserve every explicit guard. Token equality includes purpose, nonce and the full binding.

acceptCore returns candidateFault for that admitted case and delegates unchanged to acceptReply otherwise. The old result for the admitted case was stale, exact-old with the candidate flight pending. The new result reports appContractFault and removes the candidate flight/reload, with candidate quarantine and retirement through the actual finalization path. It emits no new app call or broker action and does not fault the active old instance. Attribute this to a wrong-kind positive reply on the exact candidate call; the future bridge may be responsible for selecting the wrong constructor.

Do not send activePendingPatch through precandidate cleanup. At that phase the candidate is the active instance and the existing fault/revert recovery path applies. Wrong nonce/binding/purpose tokens retain existing behavior; no nonce-only attribution.

## Required proofs and scope

- Guard-none exact legacy correspondence and guard-some old-stale correspondence.
- Guard-some implies nonmatching active binding, not paused and a different candidate instance.
- Actual finishCore frame: no broker actions/calls, exact old broker/owned/binding/grants/awaiting/frontier, with only the specified candidate cleanup and monotone quarantine/retirement changes. Derive any history/admission conditions needed; do not assert a raw-state frame beyond the finalizer's actual behavior.
- Actual adoptCore frame: unchanged profile, snapshot cleared; retries initially have the existing filter form. Exact slot preservation requires reachable slot-health/filter-stability. drainsLeft is min of the old allowance and profile maximum until its bound proves equality. Preserve old delivery-class restrictions and candidate-only continuity.
- Re-earn receive Safe/Healthy, minted-call shape, frontier and trace exclusion/Nodup on the changed actual entry.
- From boot reachability, establish that a pending Flight whose binding differs from the active binding is correlated with the retained preactivation candidate phase/purpose. Do not use an assumed valid-port premise or raw constructor example as a substitute.

Keep the existing reservation, Copy, activation, profile, retry-lineage and scheduler gates. Their accepted historical statements do not transfer automatically to changed Driver bytes.

## Preregistered discriminators

Use actual reachable offered/load and checkpointed/rebuild traces with exact-token Accepted: before is stale with flight retained; after cleans up only the candidate, then old input can proceed. Include reachable waiting old delivery/copy restrictions where constructible, showing exact keys/attempts/status survive and a different-origin direct delivery remains refused until the appropriate resume. Do not assume every slot combination is reachable.

Opposite controls cover wrong nonce; wrong purpose; changed session/route/host epoch/instance; duplicate Accepted after cleanup; late loaded/validate; re-offer of retired candidate id/instance; active checkpoint-token Accepted; activePendingPatch rebuild-token Accepted followed by existing revert/remount recovery; and active malformed Accepted while a candidate is loaded. Pin the actual error constructors: after cleanup loaded/validate currently report wrongPhase, not stale; with a replacement candidate pending their codes differ. No generic stale claim replaces these observations.

Require semantic discriminators for weakened token matching, faulting the old instance, lost retry restrictions and retained flight. Individual guard deletions may be redundant on reachable states. Do not demand or invent a behavioral kill for deleting !paused or oldBinding when other conjuncts still exclude the same states. Label equivalent/redundant controls accurately, or preregister a meaningful composite weakening; compile/proof stops remain separate evidence.

## Explicitly open

This does not implement total reply-kind enforcement. Other exact-token wrong-kind positive constructors can remain exact-old with a pending flight. Record the inventory from counsel and retain rejection/trap/abort recovery; do not claim all malformed candidate replies are immediately quarantined. A future closed reply-kind classifier needs its own transition matrix and review. Physical timeout/termination, bridge decoder correctness and all platform conformance remain separate.
