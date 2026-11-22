import LakeportSession.Supervisor.DriverSlotRejectedBase
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open ActivationSafety

theorem slot_any_pending (s : Supervisor.State) (token : Token)
    (present : s.flight.any (fun flight => flight.token == token) = true) :
    ∃ flight, s.flight = some flight ∧ flight.token = token := by
  cases stored : s.flight with
  | none => simp only [stored,Option.any_none,Bool.false_eq_true] at present
  | some flight =>
    simp only [stored,Option.any_some,beq_iff_eq] at present
    exact ⟨flight,rfl,present⟩

theorem reject_call_slot_flight (s : State) (token : Token) (old : SlotFlight s)
    (health : LocalPausedInv s.core) : SlotFlight (rejectCall s token).state := by
  by_cases inPause : paused s.core = true
  · exact dormant_slot_flight _ (rejected_dormant s token (paused_slots_dormant s old health inPause))
  · have phaseFalse : paused s.core = false := by cases phase : paused s.core <;> simp_all
    by_cases correlated : matching s.core token = true
    · have stored : s.core.flight.any (fun flight => flight.token == token) = true := by
        simp only [matching,Bool.and_eq_true] at correlated
        exact correlated.1
      obtain ⟨flight,pending,same⟩ := slot_any_pending s.core token stored
      have rawEqual : Supervisor.prepare s.core (.rejected token) = ok {s.core with flight := none} [] := by
        simp only [Supervisor.prepare,phaseFalse,Bool.false_and,Bool.false_eq_true,ite_false,correlated,ite_true]
      exact plain_rejected_slot_flight s token _ flight old pending same rawEqual rfl rfl
    · have matchFalse : matching s.core token = false := by cases value : matching s.core token <;> simp_all
      by_cases stored : s.core.flight.any (fun flight => flight.token == token) = true
      · obtain ⟨flight,pending,same⟩ := slot_any_pending s.core token stored
        have rawEqual : Supervisor.prepare s.core (.rejected token) =
            ok {s.core with flight := none,reload := none,phase := .serving} [] := by
          simp only [Supervisor.prepare,phaseFalse,Bool.false_and,Bool.false_eq_true,ite_false,matchFalse,stored,ite_true]
        exact plain_rejected_slot_flight s token _ flight old pending same rawEqual rfl rfl
      · have rawEqual : Supervisor.prepare s.core (.rejected token) = reject s.core .stale := by
          simp only [Supervisor.prepare,phaseFalse,Bool.false_and,Bool.false_eq_true,ite_false,matchFalse,ite_eq_right stored]
        simp only [rejectCall,rawEqual]
        exact old
end LakeportSession.Supervisor.Driver
