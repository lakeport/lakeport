import LakeportSession.Supervisor.DriverSlotAckMint
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem observer_publish_frame_or_idle (s : State) :
    (publish s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant))).state = s ∨
      (s.core.flight = none ∧ s.core.copying = none) := by
  simp only [Supervisor.prepare,beginCall]
  repeat' first
    | exact Or.inl rfl
    | (solve | apply Or.inr; constructor <;> first | (cases held : s.core.flight <;> simp_all) | (cases held : s.core.copying <;> simp_all))
    | split
    | dsimp only

theorem input_publish_frame_or_idle (s : State) (binding : Binding) (bytes : ByteArray) :
    (publish s (Supervisor.prepare s.core (.input binding bytes s.profile.inputGrant))).state = s ∨
      (s.core.flight = none ∧ s.core.copying = none) := by
  simp only [Supervisor.prepare,beginCall]
  repeat' first
    | exact Or.inl rfl
    | (solve | apply Or.inr; constructor <;> first | (cases held : s.core.flight <;> simp_all) | (cases held : s.core.copying <;> simp_all))
    | split
    | dsimp only

theorem delivery_publish_frame_or_idle (s : State) (id : OriginId) :
    (publish s (deliveryCore s.core id)).state = s ∨ (s.core.flight = none ∧ s.core.copying = none) := by
  simp only [deliveryCore,beginCall]
  repeat' first
    | exact Or.inl rfl
    | (solve | apply Or.inr; constructor <;> first | (cases held : s.core.flight <;> simp_all) | (cases held : s.core.copying <;> simp_all))
    | split
    | dsimp only

theorem observer_publish_slot_flight (s : State) (old : SlotFlight s) :
    SlotFlight (publish s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant))).state := by
  rcases observer_publish_frame_or_idle s with same | empty
  · rw [same]; exact old
  · exact dormant_slot_flight _ (adopt_slots_dormant s _ (idle_slots_dormant s old empty.1 empty.2))

theorem input_publish_slot_flight (s : State) (binding : Binding) (bytes : ByteArray) (old : SlotFlight s) :
    SlotFlight (publish s (Supervisor.prepare s.core (.input binding bytes s.profile.inputGrant))).state := by
  rcases input_publish_frame_or_idle s binding bytes with same | empty
  · rw [same]; exact old
  · exact dormant_slot_flight _ (adopt_slots_dormant s _ (idle_slots_dormant s old empty.1 empty.2))

theorem delivery_publish_slot_flight (s : State) (id : OriginId) (old : SlotFlight s) :
    SlotFlight (publish s (deliveryCore s.core id)).state := by
  rcases delivery_publish_frame_or_idle s id with same | empty
  · rw [same]; exact old
  · exact dormant_slot_flight _ (adopt_slots_dormant s _ (idle_slots_dormant s old empty.1 empty.2))
end LakeportSession.Supervisor.Driver
