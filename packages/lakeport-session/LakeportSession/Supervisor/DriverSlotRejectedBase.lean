import LakeportSession.Supervisor.DriverSlotReplyFrames
import LakeportSession.Supervisor.DriverPausedStates
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open ActivationSafety

theorem rejected_dormant (s : State) (token : Token) (old : SlotsDormant s) :
    SlotsDormant (rejectCall s token).state := by
  have base := adopt_slots_dormant s (finishCore s.core (Supervisor.prepare s.core (.rejected token))) old
  simp only [rejectCall]
  split
  · exact base
  · constructor
    · intro retry stored
      obtain ⟨previous,found,equal⟩ := Option.map_eq_some_iff.mp stored
      subst retry
      split
      · exact after_rejection_not_flying _ _
      · exact old.ack previous found
    · intro retry stored
      obtain ⟨previous,found,equal⟩ := Option.map_eq_some_iff.mp stored
      subst retry
      split
      · exact after_rejection_not_flying _ _
      · exact old.drain previous found
    · intro retry stored
      obtain ⟨previous,found,equal⟩ := Option.map_eq_some_iff.mp stored
      subst retry
      split
      · exact after_rejection_not_flying _ _
      · exact old.delivery previous found
    · exact base.copy

theorem paused_slots_dormant (s : State) (old : SlotFlight s) (health : LocalPausedInv s.core)
    (inPause : paused s.core = true) : SlotsDormant s := by
  obtain ⟨reload,cut,buffer,retained,cutFound,bufferFound,candidate,cutBinding,binding,artifact,grants,copyEmpty,awaitEmpty,barrier,pendingKind⟩ := health inPause
  constructor
  · intro retry stored flying
    obtain ⟨flight,pending,token,purpose⟩ := old.ack retry stored flying
    have rebuild := (pendingKind flight pending).2
    rw [purpose] at rebuild
    cases rebuild
  · intro retry stored flying
    obtain ⟨flight,pending,token,purpose⟩ := old.drain retry stored flying
    have rebuild := (pendingKind flight pending).2
    rw [purpose] at rebuild
    cases rebuild
  · intro retry stored flying
    obtain ⟨flight,pending,token,purpose,origin⟩ := old.delivery retry stored flying
    have rebuild := (pendingKind flight pending).2
    rw [purpose] at rebuild
    cases rebuild
  · intro retry stored flying
    obtain ⟨copied,pending,token,origin⟩ := old.copy retry stored flying
    rw [copyEmpty] at pending
    cases pending

theorem plain_rejected_slot_flight (s : State) (token : Token) (next : Supervisor.State) (flight : Flight)
    (old : SlotFlight s) (pending : s.core.flight = some flight) (same : flight.token = token)
    (rawEqual : Supervisor.prepare s.core (.rejected token) = ok next [])
    (binding : next.binding = s.core.binding) (copying : next.copying = s.core.copying) :
    SlotFlight (rejectCall s token).state := by
  let raw := ok next []
  have admitted := admit_empty_directives s.core raw rfl
  have errorFree : (publish s raw).error = none := by
    change (finishCore s.core raw).error = none
    simp only [finishCore,raw,ok,Option.isSome_none,Bool.false_and,Bool.false_eq_true,ite_false]
    change (admitProposal s.core raw).error = none
    rw [admitted]
    rfl
  have current : (publish s raw).state.core.binding = s.core.binding := by
    rw [publish_core]
    simp only [finishCore,raw,ok,Option.isSome_none,Bool.false_and,Bool.false_eq_true,ite_false]
    change (admitProposal s.core raw).state.binding = s.core.binding
    rw [admitted]
    exact binding
  have copyFlight := publish_empty_copy_flight s raw 0 old.copy rfl copying
  simp only [rejectCall,rawEqual]
  change SlotFlight (if (publish s raw).error.isSome || (publish s raw).state.core.binding != s.core.binding ||
      barredInstance (publish s raw).state.core (publish s raw).state.core.binding.instanceId then
      publish s raw else
      {publish s raw with state := {(publish s raw).state with retries := {(publish s raw).state.retries with
        ack := s.retries.ack.map (fun r => if r.status == .flying && r.attempt == token then {r with status := afterRejection r.attemptsIssued s.profile.maxAckAttempts} else r),
        drain := s.retries.drain.map (fun r => if r.status == .flying && r.attempt == token then {r with status := afterRejection r.attemptsIssued s.profile.maxDrainAttempts} else r),
        delivery := s.retries.delivery.map (fun r => if r.status == .flying && r.attempt == token then {r with status := afterRejection r.attemptsIssued s.profile.maxDeliveryAttempts} else r)}}}).state
  simp only [errorFree,Option.isSome_none,current,bne_self_eq_false,Bool.false_or]
  split
  · rename_i barred
    apply empty_slot_flight
    change (adoptCore s (finishCore s.core raw)).retries = {}
    apply adopt_barred_empty
    · change ((publish s raw).error.isSome && (publish s raw).error != some .appContractFault) = false
      rw [errorFree]
      rfl
    · have projectedBinding := current
      rw [publish_core] at projectedBinding
      rw [projectedBinding]
      simpa only [publish_core] using barred
  · exact rejection_mapped_slot_flight s (publish s raw).state token flight old pending same copyFlight
end LakeportSession.Supervisor.Driver
