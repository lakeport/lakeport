import LakeportSession.Supervisor.DriverSlotDomainMint
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem copy_publish_frame_or_idle (s : State) (id : OriginId) :
    (publish s (requestCopy s.core id)).state = s ∨ (s.core.flight = none ∧ s.core.copying = none) := by
  simp only [requestCopy,idle]
  repeat' first
    | exact Or.inl rfl
    | (solve | apply Or.inr; constructor <;> first | (cases held : s.core.flight <;> simp_all) | (cases held : s.core.copying <;> simp_all))
    | split
    | dsimp only

theorem copy_publish_slot_flight (s : State) (id : OriginId) (old : SlotFlight s) :
    SlotFlight (publish s (requestCopy s.core id)).state := by
  rcases copy_publish_frame_or_idle s id with same | empty
  · rw [same]; exact old
  · exact dormant_slot_flight _ (adopt_slots_dormant s _ (idle_slots_dormant s old empty.1 empty.2))

theorem copy_publish_success_idle (s : State) (id : OriginId)
    (success : (publish s (requestCopy s.core id)).error = none) :
    s.core.flight = none ∧ s.core.copying = none := by
  have rawSuccess := finish_success_raw_error s.core _ 0 success
  simp only [requestCopy,idle] at rawSuccess
  repeat' first
    | (solve | cases rawSuccess)
    | (solve | constructor <;> first | (cases held : s.core.flight <;> simp_all) | (cases held : s.core.copying <;> simp_all))
    | split at rawSuccess
    | dsimp only at rawSuccess

theorem copy_publish_success_origin (s : State) (id : OriginId) (copied : Copy)
    (success : (publish s (requestCopy s.core id)).error = none)
    (stored : (publish s (requestCopy s.core id)).state.core.copying = some copied) : copied.origin = id := by
  let raw := requestCopy s.core id
  have rawSuccess := finish_success_raw_error s.core raw 0 success
  have admitted := finish_success_admitted s.core raw 0 success
  have projected : (publish s raw).state.core.copying = raw.state.copying := by
    rw [publish_core]
    simp only [finishCore,rawSuccess,Option.isSome_none,Bool.false_and,Bool.false_eq_true,ite_false,admitted]
    rfl
  have rawStored : (requestCopy s.core id).state.copying = some copied := projected.symm.trans stored
  change (requestCopy s.core id).error = none at rawSuccess
  clear success stored admitted projected raw
  simp only [requestCopy] at rawSuccess rawStored
  split at rawSuccess
  · cases rawSuccess
  · rename_i available
    rw [ite_eq_right available] at rawStored
    split at rawSuccess
    · cases rawSuccess
    · rename_i ordered
      rw [ite_eq_right ordered] at rawStored
      cases payloadFound : peek s.core.broker id with
      | none => simp only [payloadFound] at rawSuccess; cases rawSuccess
      | some payload =>
        simp only [payloadFound,ok,Option.some.injEq] at rawStored
        exact (congrArg Copy.origin rawStored).symm

theorem insert_copy_slot_flight (s : State) (retry : OriginRetry) (copied : Copy)
    (old : SlotsDormant s) (pending : s.core.copying = some copied)
    (tokenEq : copied.token = retry.attempt) (origin : copied.origin = retry.origin) :
    SlotFlight {s with retries := {s.retries with copy := some retry}} := by
  constructor
  · intro actual stored flying; exact False.elim (old.ack actual stored flying)
  · intro actual stored flying; exact False.elim (old.drain actual stored flying)
  · intro actual stored flying; exact False.elim (old.delivery actual stored flying)
  · intro actual stored flying; cases stored; exact ⟨copied,pending,tokenEq,origin⟩

theorem start_copy_slot_flight (s : State) (id : OriginId) (old : SlotFlight s) : SlotFlight (startCopy s id).state := by
  have base := copy_publish_slot_flight s id old
  simp only [startCopy]
  repeat' first
    | exact old
    | exact base
    | split
    | dsimp only
  all_goals
    have successful : (publish s (requestCopy s.core id)).error = none := slot_error_none _ (by assumption)
    have empty := copy_publish_success_idle s id successful
    have dormant := adopt_slots_dormant s (finishCore s.core (requestCopy s.core id))
      (idle_slots_dormant s old empty.1 empty.2)
    have present : ∃ copied, (publish s (requestCopy s.core id)).state.core.copying = some copied := ⟨_,by assumption⟩
    obtain ⟨copied,stored⟩ := present
    have origin := copy_publish_success_origin s id copied successful stored
    apply insert_copy_slot_flight _ _ copied dormant
    · exact stored
    · simp_all
    · exact origin
end LakeportSession.Supervisor.Driver
