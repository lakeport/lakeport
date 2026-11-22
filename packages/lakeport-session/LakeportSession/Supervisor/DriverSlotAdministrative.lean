import LakeportSession.Supervisor.DriverSlotSwitch
import LakeportSession.Supervisor.CopyInvariant
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem completion_slot_field_frame (s : Supervisor.State) (id : OriginId) (principal : Nat) (payload : Payload) :
    (completion s id principal payload).state.flight = s.flight ∧
      (completion s id principal payload).state.copying = s.copying := by
  unfold completion
  repeat' first | exact ⟨rfl,rfl⟩ | split | dsimp only
  all_goals
    exact ⟨(Calls.published_fields s _ _ (by assumption)).1,
      CopySafety.published_copying s _ _ (by assumption)⟩

theorem unknown_slot_field_frame (s : Supervisor.State) (binding : Binding) (id : OriginId) :
    (Supervisor.prepare s (.dispatchUnknown binding id)).state.flight = s.flight ∧
      (Supervisor.prepare s (.dispatchUnknown binding id)).state.copying = s.copying := by
  simp only [Supervisor.prepare]
  repeat' first | exact ⟨rfl,rfl⟩ | split | dsimp only
  exact ⟨(Calls.published_fields s _ _ (by assumption)).1,
    CopySafety.published_copying s _ _ (by assumption)⟩

theorem receive_completion_slot_flight (s : State) (binding : Binding) (id : OriginId) (principal : Nat) (payload : Payload)
    (old : SlotFlight s) : SlotFlight (receive s (.completion binding id principal payload)).state := by
  simp only [receive]
  apply publish_slot_field_frame s _ 0 old
  all_goals simp only [Supervisor.prepare]
  all_goals split
  all_goals first | rfl | exact (completion_slot_field_frame s.core id principal payload).1 | exact (completion_slot_field_frame s.core id principal payload).2

theorem receive_unknown_slot_flight (s : State) (binding : Binding) (id : OriginId) (old : SlotFlight s) :
    SlotFlight (receive s (.dispatchUnknown binding id)).state := by
  exact publish_slot_field_frame s _ 0 old
    (unknown_slot_field_frame s.core binding id).1 (unknown_slot_field_frame s.core binding id).2

theorem receive_observe_slot_flight (s : State) (binding : Binding) (idle transient : Bool) (old : SlotFlight s) :
    SlotFlight (receive s (.observeHost binding idle transient)).state := by
  simp only [receive]
  apply publish_slot_field_frame s _ 0 old
  all_goals simp only [Supervisor.prepare]
  all_goals split <;> rfl

theorem receive_composition_slot_flight (s : State) (binding : Binding) (node incarnation sequence : Nat)
    (started : Bool) (old : SlotFlight s) : SlotFlight (receive s (.composition binding node incarnation sequence started)).state := by
  simp only [receive]
  apply publish_slot_field_frame s _ 0 old
  all_goals simp only [Supervisor.prepare]
  all_goals repeat' first | rfl | split | dsimp only

theorem receive_typed_plan_slot_flight (s : State) (bytes : ByteArray) (old : SlotFlight s) :
    SlotFlight (receive s (.typedPlan bytes)).state := old
end LakeportSession.Supervisor.Driver
