import LakeportSession.Supervisor.DriverDeliveryKeepReplies
import LakeportSession.Supervisor.DriverAwaitContinuity
import LakeportSession.Supervisor.DriverSlots
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open ActivationSafety

theorem delivery_pending_binding (s : Supervisor.State) (foreign : ForeignPurpose s) (flight : Flight)
    (pending : s.flight = some flight) (purpose : flight.token.purpose = .delivery) :
    flight.token.binding = s.binding := by
  apply foreign_own_binding s foreign flight pending
  all_goals rw [purpose]
  all_goals intro impossible; cases impossible

theorem inherited_delivery_view (s : State) (event : Event) (previous flight : Flight)
    (before : s.core.flight = some previous) (pending : (eventStep s event).state.core.flight = some flight)
    (same : flight.token = previous.token) (purpose : flight.token.purpose = .delivery)
    (foreign : ForeignPurpose s.core) (afterForeign : ForeignPurpose (eventStep s event).state.core)
    (afterLive : PendingTargetsLive (eventStep s event).state.core) :
    (eventStep s event).state.core.binding = s.core.binding ∧
      barredInstance (eventStep s event).state.core (eventStep s event).state.core.binding.instanceId = false := by
  have oldPurpose : previous.token.purpose = .delivery := by rw [←same]; exact purpose
  have own := delivery_pending_binding s.core foreign previous before oldPurpose
  have current := delivery_pending_binding (eventStep s event).state.core afterForeign flight pending purpose
  have binding := current.symm.trans ((congrArg Token.binding same).trans own)
  refine ⟨binding,?_⟩
  have live := afterLive flight pending
  rw [current] at live
  exact live

theorem inherited_flying_delivery_record (s : State) (event : Event) (previous flight : Flight) (retry : OriginRetry)
    (before : s.core.flight = some previous) (pending : (eventStep s event).state.core.flight = some flight)
    (same : flight.token = previous.token) (purpose : flight.token.purpose = .delivery)
    (record : s.retries.delivery = some retry) (flying : retry.status = .flying)
    (slots : SlotFlight s) (liveSlots : SlotLive s) (health : LocalPausedInv s.core)
    (foreign : ForeignPurpose s.core) (afterForeign : ForeignPurpose (eventStep s event).state.core)
    (afterLive : PendingTargetsLive (eventStep s event).state.core) :
    (eventStep s event).state.retries.delivery = some retry := by
  obtain ⟨binding,live⟩ := inherited_delivery_view s event previous flight before pending same purpose foreign afterForeign afterLive
  have eligible := event_delivery_live_if_pending s event flight retry.origin pending purpose (liveSlots.delivery retry record)
  cases event with
  | external message =>
    cases message
    case rejected response =>
      exact reject_flying_delivery_kept_if_pending s response retry slots foreign health record flying flight pending binding live eligible
    case resume key => exact resume_flying_delivery_record_kept s key retry record flying
    case accepted reply => exact accepted_flying_delivery_kept_if_pending s reply retry record flight pending binding live eligible
    all_goals
      refine receive_delivery_kept_other s _ ?_ ?_ ?_ retry record binding live eligible
      all_goals intros; simp
  | internal intent =>
    cases intent
    case delivery origin => exact start_flying_delivery_record_kept s origin retry record flying
    all_goals
      refine internal_delivery_kept_other s _ ?_ retry record binding live eligible
      intro origin
      simp
end LakeportSession.Supervisor.Driver
