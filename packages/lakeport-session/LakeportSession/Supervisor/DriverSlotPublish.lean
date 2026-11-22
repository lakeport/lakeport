import LakeportSession.Supervisor.DriverSlotAbort
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-- Actual target admission either retains the proposed pending/copy relation,
or isolates the active authority and clears retries. No port-validity oracle. -/
theorem publish_proposed_slot_flight (s : State) (raw : Supervisor.Result) (nonce : Nat)
    (old : SlotFlight s) (proposed : SlotFlight {s with core := raw.state}) :
    SlotFlight (publish s raw nonce).state := by
  change SlotFlight (adoptCore s (finishCore s.core raw nonce))
  unfold finishCore
  dsimp only
  split
  · rename_i ordinary
    simp only [adoptCore,ordinary,ite_true]
    exact old
  · by_cases allowed : targetsAllowed (withRetirements s.core raw).state (withRetirements s.core raw).directives = true
    · have selected : admitProposal s.core raw = withRetirements s.core raw := by unfold admitProposal; exact ite_eq_left allowed
      rw [selected]
      apply adopt_proposed_slot_flight s _ old
      exact slot_flight_frame {s with core := raw.state} _ proposed rfl rfl rfl
    · have selected : admitProposal s.core raw = withRetirements s.core (targetAdmissionFault s.core (withRetirements s.core raw).directives) := by
        unfold admitProposal
        exact ite_eq_right allowed
      rw [selected]
      apply empty_slot_flight
      exact adopt_projected_target_fault_empty s _

theorem publish_slot_field_frame (s : State) (raw : Supervisor.Result) (nonce : Nat)
    (old : SlotFlight s) (pending : raw.state.flight = s.core.flight) (copying : raw.state.copying = s.core.copying) :
    SlotFlight (publish s raw nonce).state := by
  apply publish_proposed_slot_flight s raw nonce old
  exact slot_flight_frame s _ old rfl pending copying
end LakeportSession.Supervisor.Driver
