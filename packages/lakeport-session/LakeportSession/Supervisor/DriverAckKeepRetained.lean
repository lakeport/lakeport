import LakeportSession.Supervisor.DriverAckKeepRejected
import LakeportSession.Supervisor.DriverAwaitContinuity
import LakeportSession.Supervisor.DriverSlots
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open ActivationSafety

theorem ack_pending_binding (s : Supervisor.State) (foreign : ForeignPurpose s) (flight : Flight)
    (pending : s.flight = some flight) (purpose : flight.token.purpose = .presentationAck) :
    flight.token.binding = s.binding := by
  apply foreign_own_binding s foreign flight pending
  all_goals rw [purpose]
  all_goals intro impossible; cases impossible

theorem inherited_ack_view (s : State) (event : Event) (previous flight : Flight)
    (before : s.core.flight = some previous) (pending : (eventStep s event).state.core.flight = some flight)
    (same : flight.token = previous.token) (purpose : flight.token.purpose = .presentationAck)
    (foreign : ForeignPurpose s.core) (afterForeign : ForeignPurpose (eventStep s event).state.core)
    (afterLive : PendingTargetsLive (eventStep s event).state.core) :
    (eventStep s event).state.core.binding = s.core.binding ∧
      barredInstance (eventStep s event).state.core (eventStep s event).state.core.binding.instanceId = false ∧
      (eventStep s event).state.core.awaiting = s.core.awaiting := by
  have oldPurpose : previous.token.purpose = .presentationAck := by rw [←same]; exact purpose
  have own := ack_pending_binding s.core foreign previous before oldPurpose
  have current := ack_pending_binding (eventStep s event).state.core afterForeign flight pending purpose
  have binding := current.symm.trans ((congrArg Token.binding same).trans own)
  refine ⟨binding,?_,pending_await_continuity s event flight pending⟩
  have live := afterLive flight pending
  rw [current] at live
  exact live

theorem inherited_flying_ack_record (s : State) (event : Event) (previous flight : Flight) (retry : AckRetry)
    (before : s.core.flight = some previous) (pending : (eventStep s event).state.core.flight = some flight)
    (same : flight.token = previous.token) (purpose : flight.token.purpose = .presentationAck)
    (record : s.retries.ack = some retry) (flying : retry.status = .flying)
    (slots : SlotFlight s) (liveSlots : SlotLive s) (health : LocalPausedInv s.core)
    (foreign : ForeignPurpose s.core) (afterForeign : ForeignPurpose (eventStep s event).state.core)
    (afterLive : PendingTargetsLive (eventStep s event).state.core) :
    (eventStep s event).state.retries.ack = some retry := by
  obtain ⟨binding,live,frame⟩ := inherited_ack_view s event previous flight before pending same purpose foreign afterForeign afterLive
  have awaited : (eventStep s event).state.core.awaiting = some retry.publication := frame.trans (liveSlots.ack retry record)
  cases event with
  | external message =>
    cases message
    case rejected response =>
      exact reject_flying_ack_kept_if_pending s response retry slots foreign health record flying flight pending binding live awaited
    case resume key => exact resume_flying_ack_record_kept s key retry record flying
    all_goals
      refine receive_ack_kept_other s _ ?_ ?_ retry record binding live awaited
      all_goals intros; simp
  | internal intent =>
    cases intent
    case ack => exact retry_flying_ack_record_kept s retry record flying
    all_goals
      refine internal_ack_kept_other s _ ?_ retry record binding live awaited
      simp
end LakeportSession.Supervisor.Driver
