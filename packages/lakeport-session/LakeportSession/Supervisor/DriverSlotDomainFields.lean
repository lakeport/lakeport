import LakeportSession.Supervisor.DriverSlotDomainSources
import LakeportSession.Supervisor.DriverDeliverySource
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem observer_success_raw_call (s : Supervisor.State) (grant : Grant)
    (success : (Supervisor.prepare s (.drainObserver s.binding grant)).error = none) :
    .call (flightToken s .drainObserver) ∈ (Supervisor.prepare s (.drainObserver s.binding grant)).directives := by
  simp only [Supervisor.prepare,beginCall] at success ⊢
  repeat' first
    | (solve | cases success)
    | (solve | simp_all [ok,reject,invalidateCut,flightToken])
    | split at success
    | dsimp only at success

theorem slot_begin_success_call (s : Supervisor.State) (purpose : Purpose) (bytes : ByteArray) (grant : Grant)
    (success : (beginCall s purpose bytes grant).error = none) :
    .call (flightToken s purpose) ∈ (beginCall s purpose bytes grant).directives := by
  cases purpose <;> simp only [beginCall] at success ⊢
  all_goals
    repeat' first
      | (solve | cases success)
      | (solve | simp_all [ok,reject,flightToken])
      | split at success
      | dsimp only at success

theorem delivery_success_raw_call (s : Supervisor.State) (id : OriginId)
    (success : (deliveryCore s id).error = none) :
    .call (flightToken s .delivery) ∈ (deliveryCore s id).directives := by
  simp only [deliveryCore] at success ⊢
  split at success
  · cases success
  · rename_i ready
    simp only [ite_eq_right ready]
    split at success
    · cases success
    · rename_i noOrphan
      simp only [ite_eq_right noOrphan]
      split at success
      · rename_i owner payload owned completed
        split at success
        · cases success
        · rename_i notDelivered
          simp only [ite_eq_right notDelivered]
          split at success
          · rename_i rejected
            simp only [ite_eq_left rejected]
            exact slot_begin_success_call s .delivery payload.body owner.grant success
          · rename_i accepted
            simp only [ite_eq_right accepted]
            exact slot_begin_success_call s .delivery payload.body owner.grant success
      · cases success

theorem observer_publish_success_purpose (s : State) (flight : Flight)
    (success : (publish s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant))).error = none)
    (stored : (publish s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant))).state.core.flight = some flight) :
    flight.token.purpose = .drainObserver := by
  let raw := Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant)
  have rawSuccess := finish_success_raw_error s.core raw 0 success
  have rawCall := observer_success_raw_call s.core s.profile.observerGrant rawSuccess
  obtain ⟨tokenEq,normal,included,phase⟩ := observer_call_source s.core s.core.binding s.profile.observerGrant _ rawCall
  change raw = ok (invalidateCut (callImage s.core .drainObserver ByteArray.empty s.profile.observerGrant)) [.call (flightToken s.core .drainObserver)] at normal
  have admitted := finish_success_admitted s.core raw 0 success
  have projected : (publish s raw).state.core.flight = raw.state.flight := by
    rw [publish_core]
    simp only [finishCore,rawSuccess,Option.isSome_none,Bool.false_and,Bool.false_eq_true,ite_false,admitted]
    rfl
  have rawFlight := (invalidated_call_fields s.core .drainObserver ByteArray.empty s.profile.observerGrant phase).2.2.1
  have exactFlight : flight = ⟨flightToken s.core .drainObserver,s.profile.observerGrant,callReservation .drainObserver s.profile.observerGrant,ByteArray.empty,none⟩ := by
    apply Option.some.inj
    rw [←stored,projected,normal]
    exact rawFlight
  rw [exactFlight]
  rfl

theorem delivery_publish_success_fields (s : State) (id : OriginId) (flight : Flight)
    (success : (publish s (deliveryCore s.core id)).error = none)
    (stored : (publish s (deliveryCore s.core id)).state.core.flight = some flight) :
    flight.token.purpose = .delivery ∧ flight.delivery = some id := by
  let raw := deliveryCore s.core id
  have rawSuccess := finish_success_raw_error s.core raw 0 success
  have rawCall := delivery_success_raw_call s.core id rawSuccess
  obtain ⟨owner,payload,owned,completed,tokenEq,normal,phase,rest⟩ := delivery_call_source s.core id _ rawCall
  change raw = ok (deliveryImage s.core owner payload id) [.call (flightToken s.core .delivery)] at normal
  have admitted := finish_success_admitted s.core raw 0 success
  have projected : (publish s raw).state.core.flight = raw.state.flight := by
    rw [publish_core]
    simp only [finishCore,rawSuccess,Option.isSome_none,Bool.false_and,Bool.false_eq_true,ite_false,admitted]
    rfl
  have rawFlight := (delivery_image_fields s.core owner payload id phase).2.2.1
  have exactFlight : flight = ⟨flightToken s.core .delivery,owner.grant,callReservation .delivery owner.grant,payload.body,some id⟩ := by
    apply Option.some.inj
    rw [←stored,projected,normal]
    exact rawFlight
  rw [exactFlight]
  exact ⟨rfl,rfl⟩
end LakeportSession.Supervisor.Driver
