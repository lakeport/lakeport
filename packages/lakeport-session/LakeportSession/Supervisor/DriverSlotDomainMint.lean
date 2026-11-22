import LakeportSession.Supervisor.DriverSlotDomainFields
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem observer_publish_success_idle (s : State)
    (success : (publish s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant))).error = none) :
    s.core.flight = none ∧ s.core.copying = none := by
  have rawSuccess := finish_success_raw_error s.core _ 0 success
  simp only [Supervisor.prepare,beginCall] at rawSuccess
  repeat' first
    | (solve | cases rawSuccess)
    | (solve | constructor <;> first | (cases held : s.core.flight <;> simp_all) | (cases held : s.core.copying <;> simp_all))
    | split at rawSuccess
    | dsimp only at rawSuccess

theorem delivery_publish_success_idle (s : State) (id : OriginId)
    (success : (publish s (deliveryCore s.core id)).error = none) :
    s.core.flight = none ∧ s.core.copying = none := by
  have rawSuccess := finish_success_raw_error s.core _ 0 success
  simp only [deliveryCore,beginCall] at rawSuccess
  repeat' first
    | (solve | cases rawSuccess)
    | (solve | constructor <;> first | (cases held : s.core.flight <;> simp_all) | (cases held : s.core.copying <;> simp_all))
    | split at rawSuccess
    | dsimp only at rawSuccess

theorem insert_drain_slot_flight (s : State) (retry : DrainRetry) (flight : Flight) (budget : Nat)
    (old : SlotsDormant s) (pending : s.core.flight = some flight)
    (tokenEq : flight.token = retry.attempt) (purpose : flight.token.purpose = .drainObserver) :
    SlotFlight {s with retries := {s.retries with drain := some retry},drainsLeft := budget} := by
  constructor
  · intro actual stored flying; exact False.elim (old.ack actual stored flying)
  · intro actual stored flying; cases stored; exact ⟨flight,pending,tokenEq,purpose⟩
  · intro actual stored flying; exact False.elim (old.delivery actual stored flying)
  · intro actual stored flying; exact False.elim (old.copy actual stored flying)

theorem insert_delivery_slot_flight (s : State) (retry : OriginRetry) (flight : Flight)
    (old : SlotsDormant s) (pending : s.core.flight = some flight)
    (tokenEq : flight.token = retry.attempt) (purpose : flight.token.purpose = .delivery)
    (origin : flight.delivery = some retry.origin) :
    SlotFlight {s with retries := {s.retries with delivery := some retry}} := by
  constructor
  · intro actual stored flying; exact False.elim (old.ack actual stored flying)
  · intro actual stored flying; exact False.elim (old.drain actual stored flying)
  · intro actual stored flying; cases stored; exact ⟨flight,pending,tokenEq,purpose,origin⟩
  · intro actual stored flying; exact False.elim (old.copy actual stored flying)

theorem start_drain_slot_flight (s : State) (old : SlotFlight s) : SlotFlight (startDrain s).state := by
  have base := observer_publish_slot_flight s old
  simp only [startDrain]
  repeat' first
    | exact old
    | exact base
    | split
    | dsimp only
  all_goals
    have successful : (publish s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant))).error = none := slot_error_none _ (by assumption)
    have empty := observer_publish_success_idle s successful
    have dormant := adopt_slots_dormant s (finishCore s.core (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant)))
      (idle_slots_dormant s old empty.1 empty.2)
    have present : ∃ flight, (publish s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant))).state.core.flight = some flight := ⟨_,by assumption⟩
    obtain ⟨flight,stored⟩ := present
    have purpose := observer_publish_success_purpose s flight successful stored
    apply insert_drain_slot_flight _ _ flight _ dormant
    · exact stored
    · simp_all
    · exact purpose

theorem start_delivery_slot_flight (s : State) (id : OriginId) (old : SlotFlight s) : SlotFlight (startDelivery s id).state := by
  have base := delivery_publish_slot_flight s id old
  simp only [startDelivery]
  repeat' first
    | exact old
    | exact base
    | split
    | dsimp only
  all_goals
    have successful : (publish s (deliveryCore s.core id)).error = none := slot_error_none _ (by assumption)
    have empty := delivery_publish_success_idle s id successful
    have dormant := adopt_slots_dormant s (finishCore s.core (deliveryCore s.core id))
      (idle_slots_dormant s old empty.1 empty.2)
    have present : ∃ flight, (publish s (deliveryCore s.core id)).state.core.flight = some flight := ⟨_,by assumption⟩
    obtain ⟨flight,stored⟩ := present
    have fields := delivery_publish_success_fields s id flight successful stored
    apply insert_delivery_slot_flight _ _ flight dormant
    · exact stored
    · simp_all
    · exact fields.1
    · exact fields.2
end LakeportSession.Supervisor.Driver
