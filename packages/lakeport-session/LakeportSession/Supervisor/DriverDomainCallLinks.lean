import LakeportSession.Supervisor.DriverCallPurposes
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem publish_call_success (s : State) (raw : Supervisor.Result) (token : Token)
    (normal : raw.error = none) (emitted : .call token ∈ (publish s raw).directives) :
    (publish s raw).error = none := by
  have admitted := finish_authority_normal s.core raw 0 (.call token) token.binding emitted rfl
  change (finishCore s.core raw 0).error = none
  simp only [finishCore,ite_eq_right admitted.1,admitted.2]
  exact normal

theorem publish_observer_pending (s : State) (token : Token)
    (emitted : .call token ∈ (publish s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant))).directives) :
    (publish s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant))).error = none ∧
      ∃ flight, (publish s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant))).state.core.flight = some flight ∧ flight.token = token := by
  let raw := Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant)
  have source := finish_authority_source s.core raw 0 (.call token) token.binding emitted rfl
  obtain ⟨same,equal,included,phase⟩ := observer_call_source s.core s.core.binding s.profile.observerGrant token source
  change raw = ok (invalidateCut (callImage s.core .drainObserver ByteArray.empty s.profile.observerGrant)) [.call (flightToken s.core .drainObserver)] at equal
  have success := publish_call_success s raw token (by rw [equal]; rfl) emitted
  have query := publish_observer_call_request s token emitted
  obtain ⟨flight,pending,tokenEqual,rest⟩ := request_retained (publish s raw).state token _ query
  exact ⟨success,flight,pending,tokenEqual⟩

theorem publish_delivery_pending (s : State) (origin : OriginId) (token : Token)
    (emitted : .call token ∈ (publish s (deliveryCore s.core origin)).directives) :
    (publish s (deliveryCore s.core origin)).error = none ∧
      ∃ flight, (publish s (deliveryCore s.core origin)).state.core.flight = some flight ∧ flight.token = token := by
  let raw := deliveryCore s.core origin
  have source := finish_authority_source s.core raw 0 (.call token) token.binding emitted rfl
  obtain ⟨owner,payload,owned,completed,same,equal,phase,noOrphan,noDelivery⟩ := delivery_call_source s.core origin token source
  change raw = ok (deliveryImage s.core owner payload origin) [.call (flightToken s.core .delivery)] at equal
  have success := publish_call_success s raw token (by rw [equal]; rfl) emitted
  have state := finish_authority_state s.core raw 0 (.call token) token.binding emitted rfl
  refine ⟨success,⟨token,owner.grant,callReservation .delivery owner.grant,payload.body,some origin⟩,?_,rfl⟩
  rw [publish_core,state,equal,same]
  exact (delivery_image_fields s.core owner payload origin phase).2.2.1

def DrainCallLink (result : Result) (token : Token) : Prop :=
  ∃ retry flight, result.state.retries.drain = some retry ∧ result.state.core.flight = some flight ∧
    retry.attempt = token ∧ retry.status = .flying ∧ flight.token = token

def DeliveryCallLink (result : Result) (origin : OriginId) (token : Token) : Prop :=
  ∃ retry flight, result.state.retries.delivery = some retry ∧ result.state.core.flight = some flight ∧
    retry.origin = origin ∧ retry.attempt = token ∧ retry.status = .flying ∧ flight.token = token

theorem start_drain_call_link (s : State) (token : Token)
    (emitted : .call token ∈ (startDrain s).directives) : DrainCallLink (startDrain s) token := by
  unfold DrainCallLink
  simp only [startDrain] at emitted ⊢
  repeat' first
    | (solve | cases emitted)
    | split at emitted
    | dsimp only at emitted
  all_goals obtain ⟨success,flight,pending,same⟩ := publish_observer_pending s token emitted
  all_goals simp_all
  all_goals exact ⟨_,_,rfl,pending,rfl,rfl,same⟩

theorem start_delivery_call_link (s : State) (origin : OriginId) (token : Token)
    (emitted : .call token ∈ (startDelivery s origin).directives) : DeliveryCallLink (startDelivery s origin) origin token := by
  unfold DeliveryCallLink
  simp only [startDelivery] at emitted ⊢
  repeat' first
    | (solve | cases emitted)
    | split at emitted
    | dsimp only at emitted
  all_goals obtain ⟨success,flight,pending,same⟩ := publish_delivery_pending s origin token emitted
  all_goals simp_all
  all_goals exact ⟨_,_,rfl,pending,rfl,rfl,rfl,same⟩
end LakeportSession.Supervisor.Driver
