import LakeportSession.Supervisor.DriverSlotAcceptedCore
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem positive_accept_slot_flight (s : State) (reply : Accepted) (old : SlotFlight s)
    (exclusive : Calls.Exclusive s.core) (flight : Flight) (pending : s.core.flight = some flight)
    (same : flight.token = reply.token)
    (domain : flight.token.purpose = .input ∨ flight.token.purpose = .delivery ∨ flight.token.purpose = .drainObserver)
    (rawSuccess : (acceptCore s.core reply).error = none) : SlotFlight (acceptCall s reply).state := by
  let raw := acceptCore s.core reply
  by_cases faulted : (publish s raw).error.isSome = true
  · dsimp only [raw] at faulted
    have empty := publish_admission_fault_empty s raw 0 rawSuccess faulted
    simp only [acceptCall,ite_eq_left faulted]
    exact empty_slot_flight _ empty
  · dsimp only [raw] at faulted
    have copyEmpty : s.core.copying = none := by
      rcases exclusive with empty | empty
      · rw [pending] at empty; cases empty
      · exact empty
    simp only [acceptCall,ite_eq_right faulted]
    apply dormant_slot_flight
    constructor
    · intro retry stored flying
      have original := adopt_ack_subset s (finishCore s.core raw) retry stored
      obtain ⟨actual,held,attempt,purpose⟩ := old.ack retry original flying
      rw [pending] at held
      cases held
      rw [purpose] at domain
      rcases domain with impossible | impossible | impossible <;> cases impossible
    · intro retry stored flying
      have checked := (Option.filter_eq_some_iff.mp stored).2
      have inherited := (Option.filter_eq_some_iff.mp stored).1
      have original := adopt_drain_subset s (finishCore s.core raw) retry inherited
      obtain ⟨actual,held,attempt,purpose⟩ := old.drain retry original flying
      rw [pending] at held
      cases held
      rw [←attempt,same] at checked
      simp only [bne_self_eq_false,Bool.false_eq_true] at checked
    · intro retry stored flying
      have checked := (Option.filter_eq_some_iff.mp stored).2
      have inherited := (Option.filter_eq_some_iff.mp stored).1
      have original := adopt_delivery_subset s (finishCore s.core raw) retry inherited
      obtain ⟨actual,held,attempt,purpose,origin⟩ := old.delivery retry original flying
      rw [pending] at held
      cases held
      rw [←attempt,same] at checked
      simp only [bne_self_eq_false,Bool.false_eq_true] at checked
    · intro retry stored flying
      have original := adopt_copy_subset s (finishCore s.core raw) retry stored
      obtain ⟨copied,held,attempt,origin⟩ := old.copy retry original flying
      rw [copyEmpty] at held
      cases held

theorem accept_call_slot_flight (s : State) (reply : Accepted) (old : SlotFlight s)
    (exclusive : Calls.Exclusive s.core) : SlotFlight (acceptCall s reply).state := by
  cases retained : precandidatePending s.core reply.token with
  | none =>
    have legacy := precandidate_none_legacy s.core reply retained
    rcases accept_reply_cases s.core reply with stale | faulted | success
    · have rawEqual := legacy.trans stale
      simp only [acceptCall,rawEqual]
      exact old
    · apply accepted_wrapper_base
      rw [legacy,faulted]
      exact publish_fault_slot_flight s
    · obtain ⟨flight,pending,same,domain⟩ := accept_reply_success_pending s.core reply success
      apply positive_accept_slot_flight s reply old exclusive flight pending same domain
      rw [legacy]
      exact success
  | some candidate =>
    obtain ⟨reload,flight,reloadStored,pending,candidateEq,same,phase,binding,fresh,target,kind⟩ := precandidate_some s.core reply.token candidate retained
    have control : flight.token.purpose = .load ∨ flight.token.purpose = .rebuild := by
      rw [same]
      rcases kind with load | rebuild
      · exact Or.inl load.2
      · exact Or.inr rebuild.2
    have dormant : SlotsDormant s := by
      apply control_pending_dormant s old exclusive flight pending
      all_goals intro wrong
      all_goals rw [wrong] at control
      all_goals rcases control with impossible | impossible <;> cases impossible
    exact accept_call_dormant_base s reply dormant
end LakeportSession.Supervisor.Driver
