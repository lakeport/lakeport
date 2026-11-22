import LakeportSession.Supervisor.DriverSlotPublication
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem begin_slot_frame (s : Supervisor.State) (purpose : Purpose) (bytes : ByteArray) (grant : Grant) :
    slotView (beginCall s purpose bytes grant).state = slotView s ∧
      (beginCall s purpose bytes grant).actions = [] := by
  unfold beginCall
  repeat' first | exact ⟨rfl,rfl⟩ | split | dsimp only

theorem ack_slot_frame (s : Supervisor.State) (pub : Publication) :
    slotView (ackCore s pub).state = slotView s ∧ (ackCore s pub).actions = [] := by
  unfold ackCore
  split
  · exact ⟨rfl,rfl⟩
  · exact begin_slot_frame s _ _ _

theorem ack_success_awaiting (s : Supervisor.State) (pub : Publication)
    (success : (ackCore s pub).error = none) : (ackCore s pub).state.awaiting = some pub := by
  have frame := congrArg SlotCoreView.awaiting (ack_slot_frame s pub).1
  change (ackCore s pub).state.awaiting = s.awaiting at frame
  rw [frame]
  unfold ackCore at success
  split at success
  · cases success
  · rename_i checked
    simp only [Bool.or_eq_true,not_or,bne_iff_ne] at checked
    by_cases equal : s.awaiting = some pub
    · exact equal
    · exact False.elim (checked.1.1 equal)

theorem slot_invalidate (s : Supervisor.State) : slotView (invalidateCut s) = slotView s := by
  unfold invalidateCut
  split <;> rfl

theorem delivery_slot_frame (s : Supervisor.State) (id : OriginId) :
    slotView (deliveryCore s id).state = slotView s ∧ (deliveryCore s id).actions = [] := by
  unfold deliveryCore
  repeat' first
    | exact ⟨rfl,rfl⟩
    | exact begin_slot_frame s _ _ _
    | (solve | rw [slot_invalidate]; exact begin_slot_frame s .delivery _ _)
    | split
    | dsimp only

theorem copy_slot_frame (s : Supervisor.State) (id : OriginId) :
    slotView (requestCopy s id).state = slotView s ∧ (requestCopy s id).actions = [] := by
  unfold requestCopy
  repeat' first | exact ⟨rfl,rfl⟩ | split | dsimp only

theorem publish_success_call_frame (s : State) (proposal : Supervisor.Result) (nonce : Nat)
    (frame : slotView proposal.state = slotView s.core ∧ proposal.actions = [])
    (success : (publish s proposal nonce).error = none) :
    slotView (publish s proposal nonce).state.core = slotView s.core ∧ proposal.error = none := by
  have broker := congrArg SlotCoreView.broker frame.1
  have result := publish_success_slot_view s proposal nonce success frame.2 broker
  exact ⟨result.1.trans frame.1,result.2⟩

theorem publish_ack_awaiting (s : State) (pub : Publication)
    (success : (publish s (ackCore s.core pub)).error = none) :
    (publish s (ackCore s.core pub)).state.core.awaiting = some pub := by
  have result := publish_success_call_frame s (ackCore s.core pub) 0 (ack_slot_frame s.core pub) success
  have awaiting := congrArg SlotCoreView.awaiting result.1
  have raw := ack_success_awaiting s.core pub result.2
  have rawFrame := congrArg SlotCoreView.awaiting (ack_slot_frame s.core pub).1
  exact awaiting.trans (rawFrame.symm.trans raw)

theorem delivery_success_live (s : Supervisor.State) (id : OriginId)
    (success : (deliveryCore s id).error = none) : deliveryLive s id = true := by
  unfold deliveryCore at success
  split at success
  · cases success
  · split at success
    · cases success
    · rename_i noOrphan
      split at success
      · rename_i owner payload found completion
        split at success
        · cases success
        · rename_i noDelivery
          have owned : (s.owned.any fun o => o.origin == id) = true :=
            List.any_eq_true.mpr ⟨owner,List.mem_of_find?_eq_some found,List.find?_some (p := fun o : Owned => o.origin == id) found⟩
          simp only [deliveryLive,owned,completion,Option.isSome_some,Bool.true_and]
          simp_all
      · cases success

theorem copy_success_live (s : Supervisor.State) (id : OriginId)
    (success : (requestCopy s id).error = none) : eligible s.broker id = true := by
  unfold requestCopy at success
  split at success
  · cases success
  · cases found : s.broker.table.find? (fun entry => eligible s.broker entry.origin) with
    | none =>
      simp only [found,Option.map_none,reduceCtorEq,bne_iff_ne,ne_eq,Bool.false_eq_true] at success
      cases success
    | some entry =>
      simp only [found,Option.map_some] at success
      split at success
      · cases success
      · rename_i same
        have origin : entry.origin = id := by
          by_cases equal : entry.origin = id
          · exact equal
          · simp [equal] at same
        have predicate := List.find?_some (p := fun entry : Entry => eligible s.broker entry.origin) found
        simpa only [origin] using predicate

theorem delivery_live_view (a b : Supervisor.State) (same : slotView a = slotView b) (id : OriginId) :
    deliveryLive a id = deliveryLive b id := by
  have broker := congrArg SlotCoreView.broker same
  have owned := congrArg SlotCoreView.owned same
  have dispositions := congrArg SlotCoreView.dispositions same
  simp only [slotView] at broker owned dispositions
  simp only [deliveryLive,broker,owned,dispositions]

theorem publish_delivery_live (s : State) (id : OriginId)
    (success : (publish s (deliveryCore s.core id)).error = none) :
    deliveryLive (publish s (deliveryCore s.core id)).state.core id = true := by
  have result := publish_success_call_frame s (deliveryCore s.core id) 0 (delivery_slot_frame s.core id) success
  rw [delivery_live_view _ _ result.1]
  exact delivery_success_live s.core id result.2

theorem publish_copy_live (s : State) (id : OriginId)
    (success : (publish s (requestCopy s.core id)).error = none) :
    eligible (publish s (requestCopy s.core id)).state.core.broker id = true := by
  have result := publish_success_call_frame s (requestCopy s.core id) 0 (copy_slot_frame s.core id) success
  have broker := congrArg SlotCoreView.broker result.1
  change (publish s (requestCopy s.core id)).state.core.broker = s.core.broker at broker
  rw [broker]
  exact copy_success_live s.core id result.2

end LakeportSession.Supervisor.Driver
