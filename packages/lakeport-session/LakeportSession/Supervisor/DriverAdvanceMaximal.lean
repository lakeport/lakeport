import LakeportSession.Supervisor.DriverAdvanceNecessity
import LakeportSession.Supervisor.DriverAdvanceProgress
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-! Stop maximality (all states): when `advance` stops, every internal intent is
refused by the actual driver/kernel, except cleanup intents while a call or
copy is still pending (tier 0 deliberately withholds them). -/

theorem next_dead (s : State) (id : Nat) (nf : s.core.flight = none) (nc : s.core.copying = none) (np : paused s.core = false)
    (dead : deadCut s = some id) : nextInternal s = .run (.abandonCut id) := by
  simp only [nextInternal,nf,nc,Option.isSome_none,Bool.or_self,Bool.false_eq_true,ite_false,np,dead]

theorem next_ack_tier (s : State) (nf : s.core.flight = none) (nc : s.core.copying = none) (np : paused s.core = false)
    (dead : deadCut s = none) (nb : barredInstance s.core s.core.binding.instanceId = false)
    (noRollback : (s.core.remountBarrier && s.remountLeg != .evidenced) = false)
    (tier : (s.core.awaiting.isSome || s.core.remountBarrier) = true) : nextInternal s = ackSelect s := by
  simp only [nextInternal,nf,nc,Option.isSome_none,Bool.or_self,Bool.false_eq_true,ite_false,np,dead,nb,noRollback,tier,
    ite_true]

theorem idle_runs (s : State)
    (work : (∃ p, activateTarget s = some p) ∨ (∃ intent, Lane.run intent ∈ ordinaryLanes s) ∨ ∃ id, cutTarget s = some id) :
    ∃ i, idleSelect s = .run i := by
  unfold idleSelect
  split
  · exact ⟨_,rfl⟩
  · rename_i noActivate
    split
    · exact ⟨_,rfl⟩
    · rename_i quiet
      split
      · exact ⟨_,rfl⟩
      · rename_i noCut
        rcases work with ⟨p,hp⟩ | ⟨intent,member⟩ | ⟨id,hc⟩
        · rw [noActivate] at hp
          cases hp
        · obtain ⟨i,hi⟩ := first_run_of_mem _ intent member
          rw [quiet] at hi
          cases hi
        · rw [noCut] at hc
          cases hc

/-- Either the dead cut is abandoned, or the idle selection runs. -/
theorem idle_or_dead (s : State) (nf : s.core.flight = none) (nc : s.core.copying = none) (np : paused s.core = false)
    (nb : barredInstance s.core s.core.binding.instanceId = false) (aw : s.core.awaiting = none) (nbar : s.core.remountBarrier = false)
    (runs : ∃ i, idleSelect s = .run i) : ∃ i, nextInternal s = .run i := by
  cases dead : deadCut s with
  | some id => exact ⟨_,next_dead s id nf nc np dead⟩
  | none =>
    rw [idle_tier s nf nc np dead nb aw nbar]
    exact runs

theorem copy_lane_of (s : State) (id : OriginId) (head : copyHead s.core = some id)
    (slot : s.retries.copy = none ∨ ∃ retry, s.retries.copy = some retry ∧ retry.origin = id ∧ retry.status = .ready ∧
      retry.attemptsIssued < s.profile.maxCopyAttempts ∧ keyLive s retry.copyKey = true) :
    copyLane s = .run (.copy id) := by
  rcases slot with hd | ⟨retry,hd,origin,ready,within,keyOk⟩
  · simp only [copyLane,head,hd]
  · subst id
    simp only [copyLane,head,hd,ready,within,keyOk,beq_self_eq_true,decide_true,Bool.and_self,ite_true]

theorem drain_lane_of (s : State) (queue : s.core.observerQueueEmpty = false) (budget : s.drainsLeft ≠ 0)
    (member : s.core.grants.contains s.profile.observerGrant = true)
    (cap : capacity s.core (grantReservation s.profile.observerGrant) = true)
    (slot : s.retries.drain = none ∨ ∃ retry, s.retries.drain = some retry ∧ retry.status = .ready ∧
      retry.attemptsIssued < s.profile.maxDrainAttempts ∧ keyLive s retry.key = true) :
    drainLane s = .run .drain := by
  have zero : (s.drainsLeft == 0) = false := by simpa using budget
  have issue : drainIssue s = .run .drain := by simp only [drainIssue,member,cap,Bool.and_self,ite_true]
  rcases slot with hd | ⟨retry,hd,ready,within,keyOk⟩
  · simp only [drainLane,queue,zero,Bool.false_eq_true,ite_false,hd,issue]
  · simp only [drainLane,queue,zero,Bool.false_eq_true,ite_false,hd,ready,within,keyOk,decide_true,Bool.and_self,ite_true,
      issue]

theorem delivery_lane_of (s : State) (id : OriginId) (o : Owned) (queue : s.core.observerQueueEmpty = true)
    (owner : s.core.owned.find? (fun o => o.origin == id) = some o) (cap : capacity s.core (grantReservation o.grant) = true)
    (slot : (s.retries.delivery = none ∧ deliveryHead s.core = some id) ∨ ∃ retry, s.retries.delivery = some retry ∧
      retry.origin = id ∧ retry.status = .ready ∧ retry.attemptsIssued < s.profile.maxDeliveryAttempts ∧
      keyLive s retry.deliveryKey = true) :
    deliveryLane s = .run (.delivery id) := by
  have issue : deliveryIssue s id = .run (.delivery id) := by simp only [deliveryIssue,owner,cap,ite_true]
  rcases slot with ⟨hd,head⟩ | ⟨retry,hd,origin,ready,within,keyOk⟩
  · simp only [deliveryLane,queue,Bool.not_true,Bool.false_eq_true,ite_false,hd,head,issue]
  · subst id
    simp only [deliveryLane,queue,Bool.not_true,Bool.false_eq_true,ite_false,hd,ready,within,keyOk,decide_true,Bool.and_self,
      ite_true,issue]

theorem key_live_ack_leg (s : State) (retry : AckRetry) (live : keyLive s retry.key = true) :
    (s.core.remountBarrier && s.remountLeg != .evidenced) = false := by
  simp only [keyLive,AckRetry.key,Bool.and_eq_true,Bool.or_eq_true,Bool.not_eq_true'] at live
  rcases live.2.2 with nbar | evidenced
  · simp only [nbar,Bool.false_and]
  · simp only [beq_iff_eq] at evidenced
    simp only [evidenced,bne_self_eq_false,Bool.and_false]

/-- Any intent the driver would admit is matched by a `.run` selection, except a
cleanup intent while a call or copy is pending. -/
theorem runs_of_admitted (s : State) (intent : Internal) (admitted : (executeInternal s intent).error = none)
    (cleanupIdle : intent.cleanup = true → nextInternal s ≠ .wait .pending) : ∃ i, nextInternal s = .run i := by
  cases intent with
  | ack =>
    obtain ⟨retry,stored,ready,within,keyOk,nf,nc,cap⟩ := ack_inv s admitted
    obtain ⟨aw,_,nb,np⟩ := key_live_ack s retry keyOk
    cases dead : deadCut s with
    | some id => exact ⟨_,next_dead s id nf nc np dead⟩
    | none =>
      refine ⟨.ack,?_⟩
      rw [next_ack_tier s nf nc np dead nb (key_live_ack_leg s retry keyOk) (by simp [aw])]
      simp only [ackSelect,stored,ready,within,keyOk,cap,decide_true,Bool.and_self,ite_true]
  | drain =>
    obtain ⟨budget,slot,member,aw,queue,nf,nc,nbar,np,nb,cap⟩ := drain_inv s admitted
    exact idle_or_dead s nf nc np nb aw nbar (idle_runs s (Or.inr (Or.inl ⟨.drain,by
      simp only [ordinaryLanes,drain_lane_of s queue budget member cap slot,List.mem_cons,true_or,or_true]⟩)))
  | delivery id =>
    obtain ⟨slot,aw,queue,⟨o,owner,cap⟩,nf,nc,nbar,np,nb⟩ := delivery_inv s id admitted
    exact idle_or_dead s nf nc np nb aw nbar (idle_runs s (Or.inr (Or.inl ⟨.delivery id,by
      simp only [ordinaryLanes,delivery_lane_of s id o queue owner cap slot,List.mem_cons,true_or,or_true]⟩)))
  | copy id =>
    obtain ⟨slot,head,np,nb,nf,nc,aw,nbar⟩ := copy_inv s id admitted
    exact idle_or_dead s nf nc np nb aw nbar (idle_runs s (Or.inr (Or.inl ⟨.copy id,by
      simp only [ordinaryLanes,copy_lane_of s id head slot,List.mem_cons,true_or]⟩)))
  | cut id =>
    obtain ⟨r,snapshot,stored,snap,hid,hmatch,nb,nbc,phase,nf,nc,aw,nbar,queue,host,comp,tr⟩ := cut_inv s id admitted
    have np : paused s.core = false := by simp [paused,phase]
    have target : cutTarget s = some id := by
      subst hid
      simp only [cutTarget,stored,snap,phase,hmatch,nbc,queue,host,comp,tr,beq_self_eq_true,Bool.not_false,Bool.and_self,
        ite_true]
    exact idle_or_dead s nf nc np nb aw nbar (idle_runs s (Or.inr (Or.inr ⟨id,target⟩)))
  | activate id buffer =>
    obtain ⟨r,snapshot,cut,stored,snap,hcut,hbuf,hid,hmatch,offered,oldProfile,valid,nb,nbc,phase,cb,wm,oo,fresh,nf,nc,aw,
      nbar,comp,host,tr,queue⟩ := activate_inv s id buffer admitted
    have np : paused s.core = false := by simp [paused,phase]
    have target : activateTarget s = some (id,buffer) := by
      subst hid
      simp only [activateTarget,stored,snap,hcut,hbuf,phase,hmatch,offered,oldProfile,valid,nbc,cb,wm,oo,fresh,comp,host,tr,
        queue,beq_self_eq_true,Bool.not_false,Bool.and_self,ite_true]
    exact idle_or_dead s nf nc np nb aw nbar (idle_runs s (Or.inl ⟨_,target⟩))
  | revertPending id =>
    obtain ⟨r,snapshot,stored,snap,hid,hmatch,phase,nbo⟩ := revert_inv s id admitted
    have hp : paused s.core = true := by simp [paused,phase]
    have idleCalls : (s.core.flight.isSome || s.core.copying.isSome) = false := by
      cases pending : (s.core.flight.isSome || s.core.copying.isSome) with
      | false => rfl
      | true => exact absurd (next_pending s pending) (cleanupIdle rfl)
    refine ⟨.revertPending r.candidate.id,?_⟩
    simp only [nextInternal,idleCalls,Bool.false_eq_true,ite_false,hp,ite_true,pausedSelect,stored,snap,hmatch,nbo,
      Bool.not_false,Bool.and_self]
  | abandonCut id =>
    obtain ⟨r,stored,hid,phase,nf⟩ := abandon_inv s id admitted
    have np : paused s.core = false := by simp [paused,phase]
    have nc : s.core.copying = none := by
      cases hc : s.core.copying with
      | none => rfl
      | some _ => exact absurd (next_pending s (by simp [hc])) (cleanupIdle rfl)
    have dead : deadCut s = some id := by
      subst hid
      simp only [deadCut,phase,beq_self_eq_true,ite_true,stored,Option.map_some]
    exact ⟨_,next_dead s id nf nc np dead⟩

/-- Stop maximality: if `advance` stops, every intent is refused, except cleanup
while a call or copy is still pending (deliberately withheld by tier 0). -/
theorem stop_is_maximal (s : State) (intent : Internal) (stop : (advance s).progress ≠ .continue)
    (scope : nextInternal s ≠ .wait .pending ∨ intent.cleanup = false) :
    (executeInternal s intent).error.isSome = true := by
  cases h : (executeInternal s intent).error with
  | some e => rfl
  | none =>
    have cleanupIdle : intent.cleanup = true → nextInternal s ≠ .wait .pending := by
      intro cleanup
      rcases scope with notPending | ordinary
      · exact notPending
      · rw [ordinary] at cleanup; cases cleanup
    obtain ⟨i,run⟩ := runs_of_admitted s intent h cleanupIdle
    exact absurd ((advance_continue_iff s).mpr ⟨i,run⟩) stop

end LakeportSession.Supervisor.Driver
