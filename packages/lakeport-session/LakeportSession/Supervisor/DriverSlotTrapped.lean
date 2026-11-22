import LakeportSession.Supervisor.DriverSlotFaults
import LakeportSession.Supervisor.DriverForeignEvents
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open ActivationSafety

theorem unmatched_pending_control (s : Supervisor.State) (token : Token) (flight : Flight)
    (foreign : ForeignPurpose s) (pending : s.flight = some flight) (same : flight.token = token)
    (unmatched : matching s token ≠ true) : flight.token.purpose = .load ∨ flight.token.purpose = .rebuild := by
  rcases foreign flight pending with current | control
  · apply False.elim
    apply unmatched
    rw [←same]
    simp only [matching,pending,Option.any_some,beq_self_eq_true,current,Bool.true_and]
  · exact control

theorem unmatched_pending_dormant (s : State) (token : Token) (flight : Flight)
    (old : SlotFlight s) (exclusive : Calls.Exclusive s.core) (foreign : ForeignPurpose s.core)
    (pending : s.core.flight = some flight) (same : flight.token = token) (unmatched : matching s.core token ≠ true) :
    SlotsDormant s := by
  have control := unmatched_pending_control s.core token flight foreign pending same unmatched
  apply control_pending_dormant s old exclusive flight pending
  all_goals intro wrong
  all_goals rw [wrong] at control
  all_goals rcases control with impossible | impossible <;> cases impossible

theorem receive_trapped_slot_flight (s : State) (token : Token) (failure : CallFailure)
    (old : SlotFlight s) (health : LocalPausedInv s.core) (exclusive : Calls.Exclusive s.core)
    (foreign : ForeignPurpose s.core) : SlotFlight (receive s (.trapped token failure)).state := by
  by_cases inPause : paused s.core = true
  · apply dormant_slot_flight
    exact adopt_slots_dormant s _ (paused_slots_dormant s old health inPause)
  · have phaseFalse : paused s.core = false := by cases phase : paused s.core <;> simp_all
    by_cases correlated : matching s.core token = true
    · have rawEqual : Supervisor.prepare s.core (.trapped token failure) = fault s.core := by
        simp only [Supervisor.prepare,phaseFalse,Bool.false_and,Bool.false_eq_true,ite_false,correlated,ite_true]
      simp only [receive,rawEqual]
      exact publish_fault_slot_flight s
    · have matchFalse : matching s.core token = false := by cases value : matching s.core token <;> simp_all
      by_cases present : s.core.flight.any (fun flight => flight.token == token) = true
      · obtain ⟨flight,pending,same⟩ := slot_any_pending s.core token present
        apply dormant_slot_flight
        exact adopt_slots_dormant s _ (unmatched_pending_dormant s token flight old exclusive foreign pending same correlated)
      · have rawEqual : Supervisor.prepare s.core (.trapped token failure) = reject s.core .stale := by
          simp only [Supervisor.prepare,phaseFalse,Bool.false_and,Bool.false_eq_true,ite_false,matchFalse,ite_eq_right present]
        simp only [receive,rawEqual]
        exact old
end LakeportSession.Supervisor.Driver
