import LakeportSession.Supervisor.DriverGrantEvents
import LakeportSession.Supervisor.DriverDomainRequests
import LakeportSession.Supervisor.DriverSlotCallFrames
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

def deliveryImage (s : Supervisor.State) (owner : Owned) (payload : Payload) (id : OriginId) : Supervisor.State :=
  invalidateCut {(callImage s .delivery payload.body owner.grant) with
    flight := some ⟨flightToken s .delivery,owner.grant,callReservation .delivery owner.grant,payload.body,some id⟩}

theorem delivery_call_source (s : Supervisor.State) (id : OriginId) (token : Token)
    (emitted : .call token ∈ (deliveryCore s id).directives) :
    ∃ owner payload, s.owned.find? (fun o => o.origin == id) = some owner ∧ completionFor s.broker id = some payload ∧
      token = flightToken s .delivery ∧
      deliveryCore s id = ok (deliveryImage s owner payload id) [.call (flightToken s .delivery)] ∧
      paused s = false ∧ Disposition.orphan id ∉ s.dispositions ∧
      (s.broker.deliveries.any fun d => d.origin == id) = false := by
  simp only [deliveryCore] at emitted
  split at emitted
  · cases emitted
  · rename_i ready
    split at emitted
    · cases emitted
    · rename_i noOrphan
      split at emitted
      · rename_i owner payload owned completed
        split at emitted
        · cases emitted
        · rename_i noDelivery
          have beginEmitted : .call token ∈ (beginCall s .delivery payload.body owner.grant).directives := by
            try dsimp only at emitted
            split at emitted <;> exact emitted
          obtain ⟨tokenEqual,beginEqual,phase⟩ := begin_call_source s .delivery payload.body owner.grant token beginEmitted
          refine ⟨owner,payload,owned,completed,tokenEqual,?_,phase,?_,?_⟩
          · simp only [deliveryCore,ite_eq_right ready,ite_eq_right noOrphan,owned,completed,
              ite_eq_right noDelivery,beginEqual,ok,Option.isSome_none,Bool.false_eq_true,ite_false]
            rfl
          · simpa only [List.contains_iff_mem] using noOrphan
          · cases present : (s.broker.deliveries.any fun d => d.origin == id) <;> simp_all
      · cases emitted

theorem delivery_image_fields (s : Supervisor.State) (owner : Owned) (payload : Payload) (id : OriginId)
    (unpaused : paused s = false) :
    (deliveryImage s owner payload id).binding = s.binding ∧
      (deliveryImage s owner payload id).grants = s.grants ∧
      (deliveryImage s owner payload id).flight = some ⟨flightToken s .delivery,owner.grant,callReservation .delivery owner.grant,payload.body,some id⟩ ∧
      (deliveryImage s owner payload id).broker = s.broker ∧
      (deliveryImage s owner payload id).owned = s.owned ∧
      paused (deliveryImage s owner payload id) = false := by
  unfold deliveryImage invalidateCut
  split
  · exact ⟨rfl,rfl,rfl,rfl,rfl,unpaused⟩
  · exact ⟨rfl,rfl,rfl,rfl,rfl,rfl⟩
end LakeportSession.Supervisor.Driver
