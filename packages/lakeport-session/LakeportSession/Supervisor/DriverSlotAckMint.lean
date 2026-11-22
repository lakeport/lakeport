import LakeportSession.Supervisor.DriverSlotMintSources
import LakeportSession.Supervisor.DriverAckBirthFields
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem slot_error_none (error : Option Error) (absent : error.isSome ≠ true) : error = none := by
  cases error <;> simp_all

theorem ack_publish_frame_or_idle (s : State) (pub : Publication) :
    (publish s (ackCore s.core pub)).state = s ∨ (s.core.flight = none ∧ s.core.copying = none) := by
  simp only [ackCore]
  split
  · exact Or.inl rfl
  · unfold beginCall
    split
    · exact Or.inl rfl
    · rename_i available
      apply Or.inr
      constructor
      · cases held : s.core.flight <;> simp_all
      · cases held : s.core.copying <;> simp_all

theorem ack_publish_slot_flight (s : State) (pub : Publication) (old : SlotFlight s) :
    SlotFlight (publish s (ackCore s.core pub)).state := by
  rcases ack_publish_frame_or_idle s pub with same | empty
  · rw [same]; exact old
  · exact dormant_slot_flight _ (adopt_slots_dormant s _ (idle_slots_dormant s old empty.1 empty.2))

theorem insert_ack_slot_flight (s : State) (retry : AckRetry) (flight : Flight) (leg : RemountLeg)
    (old : SlotsDormant s) (pending : s.core.flight = some flight)
    (tokenEq : flight.token = retry.attempt) (purpose : flight.token.purpose = .presentationAck) :
    SlotFlight {s with retries := {s.retries with ack := some retry},remountLeg := leg} := by
  constructor
  · intro actual stored flying
    cases stored
    exact ⟨flight,pending,tokenEq,purpose⟩
  · intro actual stored flying; exact False.elim (old.drain actual stored flying)
  · intro actual stored flying; exact False.elim (old.delivery actual stored flying)
  · intro actual stored flying; exact False.elim (old.copy actual stored flying)

theorem start_ack_slot_flight (s : State) (pub : Publication) (remount : Option Token) (old : SlotFlight s) :
    SlotFlight (startAck s pub remount).state := by
  have base := ack_publish_slot_flight s pub old
  cases remount <;> simp only [startAck,Option.isSome_none,Option.isSome_some,Bool.false_eq_true,ite_true,ite_false]
  all_goals
    repeat' first
      | exact old
      | exact base
      | split
      | dsimp only
  all_goals
    have successful : (publish s (ackCore s.core pub)).error = none := slot_error_none _ (by assumption)
    have empty := ack_success_idle s pub successful
    have dormant := adopt_slots_dormant s (finishCore s.core (ackCore s.core pub))
      (idle_slots_dormant s old empty.1 empty.2)
    have present : ∃ flight, (publish s (ackCore s.core pub)).state.core.flight = some flight := ⟨_,by assumption⟩
    obtain ⟨flight,stored⟩ := present
    have identity := (publish_ack_success_fields s pub flight successful stored).1
    have purpose : flight.token.purpose = .presentationAck := by rw [identity]; rfl
    apply insert_ack_slot_flight _ _ flight _ dormant
    · first | exact stored | exact purpose | (solve | simp_all)
    · simp_all
    · first | exact stored | exact purpose | (solve | simp_all)

theorem retry_ack_slot_flight (s : State) (old : SlotFlight s) : SlotFlight (retryAck s).state := by
  cases retained : s.retries.ack with
  | none => simp only [retryAck,retained]; exact old
  | some previous =>
    have base := ack_publish_slot_flight s previous.publication old
    simp only [retryAck,retained]
    split
    · exact old
    · split
      · exact base
      · rename_i success
        have successful : (publish s (ackCore s.core previous.publication)).error = none := slot_error_none _ success
        have empty := ack_success_idle s previous.publication successful
        have dormant := adopt_slots_dormant s (finishCore s.core (ackCore s.core previous.publication))
          (idle_slots_dormant s old empty.1 empty.2)
        cases stored : (publish s (ackCore s.core previous.publication)).state.core.flight with
        | none => exact base
        | some flight =>
          have identity := (publish_ack_success_fields s previous.publication flight successful stored).1
          have purpose : flight.token.purpose = .presentationAck := by rw [identity]; rfl
          exact insert_ack_slot_flight _ _ flight _ dormant stored rfl purpose
end LakeportSession.Supervisor.Driver
