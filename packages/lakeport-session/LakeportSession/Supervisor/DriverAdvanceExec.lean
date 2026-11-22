import LakeportSession.Supervisor.DriverAdvanceKernel
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-! Exact kernel proposals for the eight selectable intents under their selector
conditions. Every lemma is about the actual kernel/driver functions. -/

def pendingFlight (c : Supervisor.State) (purpose : Purpose) (g : Grant) (r : Reservation) (bytes : ByteArray) : Flight :=
  ⟨⟨c.binding,c.nextNonce,purpose⟩,g,r,bytes,none⟩

theorem begin_ok (c : Supervisor.State) (purpose : Purpose) (bytes : ByteArray) (g : Grant) (res : Reservation)
    (nf : c.flight = none) (nc : c.copying = none)
    (nbar : (c.remountBarrier && purpose != .presentationAck) = false)
    (np : paused c = false) (nb : barredInstance c c.binding.instanceId = false)
    (hres : (if purpose == .input || purpose == .delivery || purpose == .drainObserver then grantReservation g else ⟨0,0,0⟩) = res)
    (cap : capacity c res = true) :
    beginCall c purpose bytes g =
      ok {c with flight := some ⟨⟨c.binding,c.nextNonce,purpose⟩,g,res,bytes,none⟩, nextNonce := c.nextNonce + 1} [.call ⟨c.binding,c.nextNonce,purpose⟩] := by
  unfold beginCall
  simp only [nf,nc,nbar,np,nb,hres,cap,Option.isSome_none,Bool.or_false,Bool.false_eq_true,ite_false,Bool.not_true]

theorem ack_core_ok (c : Supervisor.State) (pub : Publication)
    (aw : c.awaiting = some pub) (pb : pub.binding = c.binding) (np : paused c = false)
    (nf : c.flight = none) (nc : c.copying = none) (nb : barredInstance c c.binding.instanceId = false)
    (cap : capacity c ⟨0,0,0⟩ = true) :
    ackCore c pub = ok {c with flight := some ⟨⟨c.binding,c.nextNonce,.presentationAck⟩,controlGrant,⟨0,0,0⟩,ByteArray.empty,none⟩,nextNonce := c.nextNonce + 1} [.call ⟨c.binding,c.nextNonce,.presentationAck⟩] := by
  have begun := begin_ok c .presentationAck ByteArray.empty controlGrant ⟨0,0,0⟩ nf nc (by simp) np nb rfl cap
  unfold ackCore
  simp only [aw,pb,np,bne_self_eq_false,Bool.or_false,Bool.false_eq_true,ite_false]
  rw [begun]
  simp only [aw]

theorem drain_core_ok (c : Supervisor.State) (g : Grant)
    (member : c.grants.contains g = true) (aw : c.awaiting = none) (queue : c.observerQueueEmpty = false)
    (nf : c.flight = none) (nc : c.copying = none) (nbar : c.remountBarrier = false)
    (np : paused c = false) (nb : barredInstance c c.binding.instanceId = false)
    (cap : capacity c (grantReservation g) = true) :
    Supervisor.prepare c (.drainObserver c.binding g) =
      ok (invalidateCut {c with flight := some ⟨⟨c.binding,c.nextNonce,.drainObserver⟩,g,grantReservation g,ByteArray.empty,none⟩,nextNonce := c.nextNonce + 1}) [.call ⟨c.binding,c.nextNonce,.drainObserver⟩] := by
  have begun := begin_ok c .drainObserver ByteArray.empty g (grantReservation g) nf nc (by simp [nbar]) np nb rfl cap
  unfold Supervisor.prepare
  simp only [bne_self_eq_false,Bool.false_eq_true,ite_false,member,aw,queue,Option.isSome_none,Bool.not_true,
    Bool.or_false]
  rw [begun]
  simp only [ok,Option.isSome_none,Bool.false_eq_true,ite_false,aw,queue]

theorem delivery_core_ok (c : Supervisor.State) (id : OriginId) (o : Owned) (p : Payload)
    (aw : c.awaiting = none) (queue : c.observerQueueEmpty = true)
    (orphan : c.dispositions.contains (.orphan id) = false)
    (owner : c.owned.find? (fun o => o.origin == id) = some o) (completion : completionFor c.broker id = some p)
    (fresh : c.broker.deliveries.any (fun d => d.origin == id) = false)
    (nf : c.flight = none) (nc : c.copying = none) (nbar : c.remountBarrier = false)
    (np : paused c = false) (nb : barredInstance c c.binding.instanceId = false)
    (cap : capacity c (grantReservation o.grant) = true) :
    deliveryCore c id =
      ok (invalidateCut {c with flight := some ⟨⟨c.binding,c.nextNonce,.delivery⟩,o.grant,grantReservation o.grant,p.body,some id⟩,nextNonce := c.nextNonce + 1}) [.call ⟨c.binding,c.nextNonce,.delivery⟩] := by
  have begun := begin_ok c .delivery p.body o.grant (grantReservation o.grant) nf nc (by simp [nbar]) np nb rfl cap
  unfold deliveryCore
  simp only [aw,queue,orphan,owner,completion,fresh,Option.isSome_none,Bool.not_true,
    Bool.false_eq_true,ite_false]
  rw [begun]
  simp [ok,aw,queue]

theorem copy_core_ok (c : Supervisor.State) (id : OriginId)
    (head : copyHead c = some id) (np : paused c = false) (nb : barredInstance c c.binding.instanceId = false)
    (nf : c.flight = none) (nc : c.copying = none) (aw : c.awaiting = none) (nbar : c.remountBarrier = false) :
    ∃ p, requestCopy c id = ok {c with copying := some ⟨⟨c.binding,c.nextNonce,.input⟩,id,p⟩, nextNonce := c.nextNonce + 1}
      [.copyPayload ⟨⟨c.binding,c.nextNonce,.input⟩,id,p⟩] := by
  have headEq : ((c.broker.table.find? (fun e => eligible c.broker e.origin)).map Entry.origin) = some id := head
  obtain ⟨entry,found,origin⟩ := Option.map_eq_some_iff.mp headEq
  have live : eligible c.broker id = true := by
    have := List.find?_some found
    simpa [origin] using this
  have looked : (lookup c.broker id).isSome = true := by
    unfold eligible at live
    simp only [Bool.and_eq_true] at live
    exact live.1.1.1
  obtain ⟨p,hp⟩ := Option.isSome_iff_exists.mp looked
  refine ⟨p,?_⟩
  unfold requestCopy
  simp only [nb,np,idle,nf,nc,aw,nbar,Option.isNone_none,Bool.not_false,Bool.and_true,Bool.not_true,Bool.false_or,
    Bool.false_eq_true,ite_false,headEq,bne_self_eq_false,peek,live,ite_true,hp]

theorem cut_core_ok (c : Supervisor.State) (r : Reload) (stored : c.reload = some r)
    (nb : barredInstance c c.binding.instanceId = false) (nbc : barredInstance c r.candidate.instanceId = false)
    (phase : c.phase = .loaded) (nf : c.flight = none) (nc : c.copying = none) (aw : c.awaiting = none)
    (nbar : c.remountBarrier = false) (queue : c.observerQueueEmpty = true) (host : c.hostIdle = true)
    (comp : c.composing = false) (tr : c.transient = false) :
    cutCore c = ok {c with phase := .cut,reload := some {r with cut := some ⟨c.nextNonce,c.binding,r.candidate.id,watermark c,openOrigins c⟩},flight := some ⟨⟨c.binding,c.nextNonce,.checkpoint⟩,controlGrant,⟨0,0,0⟩,ByteArray.empty,none⟩,nextNonce := c.nextNonce + 1} [.call ⟨c.binding,c.nextNonce,.checkpoint⟩] := by
  unfold cutCore
  simp only [stored,nb,nbc,phase,idle,nf,nc,aw,nbar,queue,host,comp,tr,Option.isNone_none,bne_self_eq_false,
    Bool.not_false,Bool.not_true,Bool.and_true,Bool.or_false,Bool.false_eq_true,ite_false]

theorem activate_ok (c : Supervisor.State) (r : Reload) (cut : Cut) (buffer : Nat)
    (stored : c.reload = some r) (hcut : r.cut = some cut) (hbuf : r.patchBuffer = some buffer)
    (nb : barredInstance c c.binding.instanceId = false) (nbc : barredInstance c r.candidate.instanceId = false)
    (phase : c.phase = .validated) (cb : cut.binding = c.binding) (wm : cut.watermark = watermark c)
    (oo : cut.openOrigins = openOrigins c)
    (fresh : c.activations.contains (c.binding.session,cut.nonce,r.candidate.id) = false)
    (nf : c.flight = none) (nc : c.copying = none) (aw : c.awaiting = none) (nbar : c.remountBarrier = false)
    (comp : c.composing = false) (host : c.hostIdle = true) (tr : c.transient = false) (queue : c.observerQueueEmpty = true) :
    reloadStep c (.activate r.candidate.id buffer) =
      ok {c with binding := {c.binding with instanceId := r.candidate.instanceId, route := ⟨c.binding.route.value + 1⟩},artifact := r.candidate.artifact, grants := r.candidate.grants, phase := .activePendingPatch,activations := c.activations ++ [(c.binding.session,cut.nonce,r.candidate.id)],flight := some ⟨⟨{c.binding with instanceId := r.candidate.instanceId, route := ⟨c.binding.route.value + 1⟩},c.nextNonce,.rebuild⟩,⟨0,0,0,0,ByteArray.empty,ByteArray.empty,0,0,0⟩,⟨0,0,0⟩,ByteArray.empty,none⟩,nextNonce := c.nextNonce + 1}
        [.patch {c.binding with instanceId := r.candidate.instanceId, route := ⟨c.binding.route.value + 1⟩} c.presentation c.generation buffer c.nextNonce] := by
  unfold reloadStep
  simp only [stored,hcut,hbuf,nb,nbc,phase,cb,wm,oo,fresh,idle,nf,nc,aw,nbar,comp,host,tr,queue,Option.isNone_none,
    bne_self_eq_false,Bool.not_false,Bool.not_true,Bool.and_true,Bool.or_false,Bool.false_eq_true,ite_false]

theorem revert_ok (c : Supervisor.State) (r : Reload) (stored : c.reload = some r)
    (phase : c.phase = .activePendingPatch) (nbo : barredInstance c r.oldBinding.instanceId = false) :
    reloadStep c (.revert r.candidate.id) =
      ok {c with binding := {r.oldBinding with route := ⟨c.binding.route.value + 1⟩}, artifact := r.oldArtifact,grants := r.oldGrants, phase := .serving, reload := none, flight := none, remountBarrier := true,remountToken := some ⟨{r.oldBinding with route := ⟨c.binding.route.value + 1⟩},c.nextNonce,.remount⟩,awaiting := some ⟨{r.oldBinding with route := ⟨c.binding.route.value + 1⟩},c.appCommit,c.presentation,0,c.generation + 1,c.nextNonce,[]⟩,generation := c.generation + 1, nextNonce := c.nextNonce + 1, observerQueueEmpty := false, hostIdle := false}
        [.remount ⟨{r.oldBinding with route := ⟨c.binding.route.value + 1⟩},c.nextNonce,.remount⟩ []] := by
  unfold reloadStep
  simp only [stored,phase,nbo,bne_self_eq_false,Bool.false_or,Bool.false_eq_true,ite_false]

theorem abort_ok (c : Supervisor.State) (r : Reload) (stored : c.reload = some r) (np : paused c = false) :
    reloadStep c (.abortCandidate r.candidate.id) =
      ok {c with reload := none, flight := c.flight.filter (fun f => f.token.binding.instanceId != r.candidate.instanceId),phase := .serving} := by
  unfold reloadStep
  simp only [stored,np,bne_self_eq_false,Bool.false_or,Bool.false_eq_true,ite_false]

end LakeportSession.Supervisor.Driver
