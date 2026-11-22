import LakeportSession.Supervisor.DriverSlotPublish
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open ActivationSafety

theorem activate_publish_slot_flight (s : State) (id buffer : Nat) (old : SlotFlight s) :
    SlotFlight (publish s (reloadStep s.core (.activate id buffer))).state := by
  cases retained : s.core.reload with
  | none => simp only [reloadStep,retained]; exact old
  | some reload =>
    cases cutStored : reload.cut with
    | none => simp only [reloadStep,retained,cutStored]; exact old
    | some cut =>
      simp only [reloadStep,retained,cutStored]
      split
      · exact old
      · have empty : s.core.flight = none ∧ s.core.copying = none := by
          constructor
          · cases held : s.core.flight <;> simp_all [idle]
          · cases held : s.core.copying <;> simp_all [idle]
        exact dormant_slot_flight _ (adopt_slots_dormant s _ (idle_slots_dormant s old empty.1 empty.2))

theorem activation_ack_publish_slot_flight (s : State) (token : Token) (old : SlotFlight s)
    (health : LocalPausedInv s.core) : SlotFlight (publish s (reloadStep s.core (.activationAck token))).state := by
  by_cases inPause : paused s.core = true
  · exact dormant_slot_flight _ (adopt_slots_dormant s _ (paused_slots_dormant s old health inPause))
  · have wrong : (s.core.phase != .activePendingPatch) = true := by cases phase : s.core.phase <;> simp_all [paused]
    cases retained : s.core.reload with
    | none => simp only [reloadStep,retained]; exact old
    | some reload =>
      simp only [reloadStep,retained,wrong,Bool.or_true,Bool.true_or,ite_true]
      exact old

theorem revert_publish_slot_flight (s : State) (id : Nat) (old : SlotFlight s)
    (health : LocalPausedInv s.core) : SlotFlight (publish s (reloadStep s.core (.revert id))).state := by
  by_cases inPause : paused s.core = true
  · exact dormant_slot_flight _ (adopt_slots_dormant s _ (paused_slots_dormant s old health inPause))
  · have wrong : (s.core.phase != .activePendingPatch) = true := by cases phase : s.core.phase <;> simp_all [paused]
    cases retained : s.core.reload with
    | none => simp only [reloadStep,retained]; exact old
    | some reload =>
      simp only [reloadStep,retained,wrong,Bool.true_or,ite_true]
      exact old

theorem internal_activate_slot_flight (s : State) (id buffer : Nat) (old : SlotFlight s) :
    SlotFlight (executeInternal s (.activate id buffer)).state := by
  have base := activate_publish_slot_flight s id buffer old
  simp only [executeInternal]
  repeat' first | exact old | exact base | split | dsimp only

theorem internal_revert_slot_flight (s : State) (id : Nat) (old : SlotFlight s) (health : LocalPausedInv s.core) :
    SlotFlight (executeInternal s (.revertPending id)).state := by
  have base := revert_publish_slot_flight s id old health
  simp only [executeInternal]
  repeat' first | exact old | exact base | split | dsimp only
end LakeportSession.Supervisor.Driver
