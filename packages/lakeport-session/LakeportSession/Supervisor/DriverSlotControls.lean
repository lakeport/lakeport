import LakeportSession.Supervisor.DriverSlotTrapped
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem begin_publish_frame_or_idle (s : State) (purpose : Purpose) (bytes : ByteArray) (grant : Grant) :
    (publish s (beginCall s.core purpose bytes grant)).state = s ∨ (s.core.flight = none ∧ s.core.copying = none) := by
  unfold beginCall
  split
  · exact Or.inl rfl
  · rename_i available
    apply Or.inr
    constructor
    · cases held : s.core.flight <;> simp_all
    · cases held : s.core.copying <;> simp_all

theorem begin_publish_slot_flight (s : State) (purpose : Purpose) (bytes : ByteArray) (grant : Grant) (old : SlotFlight s) :
    SlotFlight (publish s (beginCall s.core purpose bytes grant)).state := by
  rcases begin_publish_frame_or_idle s purpose bytes grant with same | empty
  · rw [same]; exact old
  · exact dormant_slot_flight _ (adopt_slots_dormant s _ (idle_slots_dormant s old empty.1 empty.2))

theorem receive_input_slot_flight (s : State) (binding : Binding) (bytes : ByteArray) (old : SlotFlight s) :
    SlotFlight (receive s (.input binding bytes)).state := by
  have base := input_publish_slot_flight s binding bytes old
  simp only [receive]
  split
  · exact base
  · exact slot_flight_frame _ _ base rfl rfl rfl

theorem presentation_failure_slot_flight (s : State) (publication : Publication) (old : SlotFlight s) :
    SlotFlight (receive s (.presentationFailed publication)).state := by
  simp only [receive,presentationFailedCore]
  split
  · exact old
  · split
    · exact publish_fault_slot_flight s
    · exact begin_publish_slot_flight s .remount ByteArray.empty controlGrant old

theorem remount_failure_slot_flight (s : State) (token : Token) (failure : RemountFailure) (old : SlotFlight s) :
    SlotFlight (firstRemountFailure s token failure).state := by
  have faulted := publish_fault_slot_flight s
  simp only [firstRemountFailure]
  split
  · exact old
  · cases failure with
    | refused => exact slot_flight_frame _ _ old rfl rfl rfl
    | trap => exact slot_flight_frame _ _ faulted rfl rfl rfl
    | timeout => exact slot_flight_frame _ _ faulted rfl rfl rfl
    | applyFailed => exact slot_flight_frame _ _ faulted rfl rfl rfl

theorem remount_prepared_slot_flight (s : State) (token : Token) (generation buffer : Nat)
    (old : SlotFlight s) (exclusive : Calls.Exclusive s.core) :
    SlotFlight (receive s (.remountPrepared token generation buffer)).state := by
  by_cases correlated : matching s.core token = true
  · have anyToken : s.core.flight.any (fun flight => flight.token == token) = true := by
      simp only [matching,Bool.and_eq_true] at correlated
      exact correlated.1
    obtain ⟨flight,pending,same⟩ := slot_any_pending s.core token anyToken
    by_cases correct : token.purpose = .remount
    · have purpose : flight.token.purpose = .remount := by rw [same]; exact correct
      apply dormant_slot_flight
      apply adopt_slots_dormant
      apply control_pending_dormant s old exclusive flight pending
      all_goals rw [purpose]
      all_goals intro equal; cases equal
    · have wrong : (token.purpose != .remount) = true := bne_iff_ne.mpr correct
      have rawEqual : Supervisor.prepare s.core (.remountPrepared token generation buffer) = fault s.core := by
        simp only [Supervisor.prepare,correlated,Bool.not_true,Bool.false_eq_true,ite_false]
        cases retained : s.core.awaiting <;> simp only [wrong,Bool.true_or,ite_true]
      simp only [receive,rawEqual]
      exact publish_fault_slot_flight s
  · have matchFalse : matching s.core token = false := by cases value : matching s.core token <;> simp_all
    have rawEqual : Supervisor.prepare s.core (.remountPrepared token generation buffer) = reject s.core .stale := by
      simp only [Supervisor.prepare,matchFalse,Bool.not_false,ite_true]
    simp only [receive,rawEqual]
    exact old
end LakeportSession.Supervisor.Driver
