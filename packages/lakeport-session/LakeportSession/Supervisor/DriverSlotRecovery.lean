import LakeportSession.Supervisor.DriverSlotCallLive
import LakeportSession.Supervisor.DriverProfileView
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

def SlotFrameOrChanged (s : Supervisor.State) (result : Supervisor.Result) : Prop :=
  (slotView result.state = slotView s ∧ result.actions = []) ∨ result.state.binding ≠ s.binding

theorem revert_slot_frame_or_changed (s : Supervisor.State) (id : Nat) :
    SlotFrameOrChanged s (reloadStep s (.revert id)) := by
  simp only [reloadStep]
  repeat' first
    | exact Or.inl ⟨rfl,rfl⟩
    | (solve | apply Or.inr; intro equal; have route := congrArg (fun b : Binding => b.route.value) equal; dsimp only [ok] at route; omega)
    | split
    | dsimp only

theorem rejected_slot_frame_or_changed (s : Supervisor.State) (token : Token) :
    SlotFrameOrChanged s (Supervisor.prepare s (.rejected token)) := by
  simp only [Supervisor.prepare]
  repeat' first
    | exact Or.inl ⟨rfl,rfl⟩
    | exact revert_slot_frame_or_changed s _
    | split
    | dsimp only

theorem rejected_success_same_view (s : State) (token : Token)
    (success : (publish s (Supervisor.prepare s.core (.rejected token))).error = none)
    (sameBinding : (publish s (Supervisor.prepare s.core (.rejected token))).state.core.binding = s.core.binding) :
    slotView (publish s (Supervisor.prepare s.core (.rejected token))).state.core = slotView s.core := by
  rcases rejected_slot_frame_or_changed s.core token with frame | changed
  · exact (publish_success_call_frame s _ 0 frame success).1
  · have projected := publish_success_profile_view s (Supervisor.prepare s.core (.rejected token)) 0 success
    have binding := congrArg ProfileCoreView.binding projected
    exact False.elim (changed (binding.symm.trans sameBinding))

theorem slots_rejection_map (s next : State) (token : Token) (old : SlotLive s) (base : SlotLive next)
    (view : slotView next.core = slotView s.core) :
    SlotLive {next with retries := {next.retries with ack := s.retries.ack.map (fun r => if r.status == .flying && r.attempt == token then {r with status := afterRejection r.attemptsIssued s.profile.maxAckAttempts} else r), drain := s.retries.drain.map (fun r => if r.status == .flying && r.attempt == token then {r with status := afterRejection r.attemptsIssued s.profile.maxDrainAttempts} else r), delivery := s.retries.delivery.map (fun r => if r.status == .flying && r.attempt == token then {r with status := afterRejection r.attemptsIssued s.profile.maxDeliveryAttempts} else r)}} := by
  constructor
  · intro r present
    rcases Option.map_eq_some_iff.mp present with ⟨previous,found,equal⟩
    subst r
    have awaiting := congrArg SlotCoreView.awaiting view
    change next.core.awaiting = s.core.awaiting at awaiting
    rw [awaiting]
    split <;> exact old.ack previous found
  · intro r present
    rcases Option.map_eq_some_iff.mp present with ⟨previous,found,equal⟩
    subst r
    rw [delivery_live_view _ _ view]
    split <;> exact old.delivery previous found
  · exact base.copy

theorem rejected_slots_live (s : State) (token : Token) (old : SlotLive s) :
    SlotLive (rejectCall s token).state := by
  have published := publish_slots_live s (Supervisor.prepare s.core (.rejected token)) 0 old
  simp only [rejectCall]
  split
  · exact published
  · apply slots_rejection_map s _ token old published
    apply rejected_success_same_view
    · apply no_error_of_not_some
      simp_all
    · simp_all

theorem copy_failure_slot_frame (s : Supervisor.State) (token : Token) :
    slotView (Supervisor.prepare s (.copyFailed token)).state = slotView s ∧
      (Supervisor.prepare s (.copyFailed token)).actions = [] := by
  simp only [Supervisor.prepare]
  split <;> exact ⟨rfl,rfl⟩

theorem copy_failure_slots_live (s : State) (token : Token) (old : SlotLive s) :
    SlotLive (failCopy s token).state := by
  have published := publish_slots_live s (Supervisor.prepare s.core (.copyFailed token)) 0 old
  simp only [failCopy]
  split
  · exact published
  · rename_i success
    have view := (publish_success_call_frame s _ 0 (copy_failure_slot_frame s.core token)
      (no_error_of_not_some _ success)).1
    have broker := congrArg SlotCoreView.broker view
    change (publish s (Supervisor.prepare s.core (.copyFailed token))).state.core.broker = s.core.broker at broker
    cases found : s.retries.copy with
    | none => simp only [found]; exact published
    | some previous =>
      simp only [found]
      split
      · exact published
      · apply slots_copy_update _ _ published
        rw [broker]
        exact old.copy previous found

end LakeportSession.Supervisor.Driver
