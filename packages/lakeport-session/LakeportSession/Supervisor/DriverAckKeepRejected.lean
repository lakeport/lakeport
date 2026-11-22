import LakeportSession.Supervisor.DriverAckKeepEvents
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open ActivationSafety

theorem flying_ack_active_matching (s : State) (retry : AckRetry) (slots : SlotFlight s)
    (foreign : ForeignPurpose s.core) (health : LocalPausedInv s.core)
    (record : s.retries.ack = some retry) (flying : retry.status = .flying) :
    paused s.core = false ∧ matching s.core retry.attempt = true := by
  obtain ⟨flight,pending,same,purpose⟩ := slots.ack retry record flying
  have current : flight.token.binding = s.core.binding := by
    apply foreign_own_binding s.core foreign flight pending
    all_goals rw [purpose]
    all_goals intro impossible; cases impossible
  have inPhase : paused s.core = false := by
    cases phase : paused s.core with
    | false => rfl
    | true => exact False.elim ((paused_slots_dormant s slots health phase).ack retry record flying)
  refine ⟨inPhase,?_⟩
  rw [←same]
  simp only [matching,pending,Option.any_some,beq_self_eq_true,current,Bool.true_and]

theorem reject_same_flying_ack_empty (s : State) (retry : AckRetry) (slots : SlotFlight s)
    (foreign : ForeignPurpose s.core) (health : LocalPausedInv s.core)
    (record : s.retries.ack = some retry) (flying : retry.status = .flying) :
    (rejectCall s retry.attempt).state.core.flight = none := by
  obtain ⟨phase,matched⟩ := flying_ack_active_matching s retry slots foreign health record flying
  have rawEqual : Supervisor.prepare s.core (.rejected retry.attempt) = ok {s.core with flight := none} [] := by
    simp only [Supervisor.prepare,phase,Bool.false_and,Bool.false_eq_true,ite_false,matched,ite_true]
  have coreFrame : (rejectCall s retry.attempt).state.core.flight =
      (publish s (Supervisor.prepare s.core (.rejected retry.attempt))).state.core.flight := by
    simp only [rejectCall]
    split <;> rfl
  rw [coreFrame,rawEqual,publish_core]
  exact (finish_empty_slot_fields s.core (ok {s.core with flight := none} []) 0 rfl rfl).1

theorem reject_other_ack_kept (s : State) (response : Token) (retry : AckRetry)
    (record : s.retries.ack = some retry) (different : response ≠ retry.attempt)
    (binding : (rejectCall s response).state.core.binding = s.core.binding)
    (live : barredInstance (rejectCall s response).state.core (rejectCall s response).state.core.binding.instanceId = false)
    (awaited : (rejectCall s response).state.core.awaiting = some retry.publication) :
    (rejectCall s response).state.retries.ack = some retry := by
  let result := publish s (Supervisor.prepare s.core (.rejected response))
  by_cases guarded : (result.error.isSome || result.state.core.binding != s.core.binding ||
      barredInstance result.state.core result.state.core.binding.instanceId) = true
  · dsimp only [result] at guarded
    simp only [rejectCall,ite_eq_left guarded] at binding live awaited ⊢
    exact publish_ack_kept_under_view s _ 0 retry record binding live awaited
  · dsimp only [result] at guarded
    simp only [rejectCall,ite_eq_right guarded]
    have noMatch : (retry.attempt == response) = false := by
      cases found : (retry.attempt == response) <;> simp_all
    simp only [record,Option.map_some,noMatch,Bool.and_false,Bool.false_eq_true,ite_false]

theorem reject_flying_ack_kept_if_pending (s : State) (response : Token) (retry : AckRetry)
    (slots : SlotFlight s) (foreign : ForeignPurpose s.core) (health : LocalPausedInv s.core)
    (record : s.retries.ack = some retry) (flying : retry.status = .flying)
    (flight : Flight) (pending : (rejectCall s response).state.core.flight = some flight)
    (binding : (rejectCall s response).state.core.binding = s.core.binding)
    (live : barredInstance (rejectCall s response).state.core (rejectCall s response).state.core.binding.instanceId = false)
    (awaited : (rejectCall s response).state.core.awaiting = some retry.publication) :
    (rejectCall s response).state.retries.ack = some retry := by
  by_cases same : response = retry.attempt
  · subst response
    rw [reject_same_flying_ack_empty s retry slots foreign health record flying] at pending
    cases pending
  · exact reject_other_ack_kept s response retry record same binding live awaited
end LakeportSession.Supervisor.Driver
