import LakeportSession.Supervisor.DriverRetryIssueCore
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem observer_managed_issue_fields (s : State) (flight : Flight)
    (success : (publish s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant))).error = none)
    (pending : (publish s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant))).state.core.flight = some flight) :
    flight.token = managedMintToken s.core .observer ∧
      .call flight.token ∈ (publish s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant))).directives ∧
      (publish s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant))).state.core.nextNonce = s.core.nextNonce + 1 := by
  let raw := Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant)
  have rawSuccess := finish_success_raw_error s.core raw 0 success
  have rawCall := observer_success_raw_call s.core s.profile.observerGrant rawSuccess
  have emitted := publish_success_call_output s raw 0 (flightToken s.core .drainObserver) success rawCall
  have shape := successful_call_shape s (publish s raw) (flightToken s.core .drainObserver) flight
    (publish_health s raw 0 (health_prepare s.core _)) emitted pending
  refine ⟨shape.1,?_,shape.2⟩
  rw [shape.1]
  exact emitted

theorem delivery_managed_issue_fields (s : State) (origin : OriginId) (flight : Flight)
    (success : (publish s (deliveryCore s.core origin)).error = none)
    (pending : (publish s (deliveryCore s.core origin)).state.core.flight = some flight) :
    flight.token = managedMintToken s.core .delivery ∧
      .call flight.token ∈ (publish s (deliveryCore s.core origin)).directives ∧
      (publish s (deliveryCore s.core origin)).state.core.nextNonce = s.core.nextNonce + 1 := by
  let raw := deliveryCore s.core origin
  have rawSuccess := finish_success_raw_error s.core raw 0 success
  have rawCall := delivery_success_raw_call s.core origin rawSuccess
  have emitted := publish_success_call_output s raw 0 (flightToken s.core .delivery) success rawCall
  have shape := successful_call_shape s (publish s raw) (flightToken s.core .delivery) flight
    (publish_health s raw 0 (health_delivery s.core origin)) emitted pending
  refine ⟨shape.1,?_,shape.2⟩
  rw [shape.1]
  exact emitted
end LakeportSession.Supervisor.Driver
