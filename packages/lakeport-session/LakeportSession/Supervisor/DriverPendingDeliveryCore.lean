import LakeportSession.Supervisor.DriverDeliveryView
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open Reservation

/-- Conditional field frame for an actual pending delivery. Completion records
may still grow independently; no raw-state eligibility is assumed. -/
def PendingDeliveryFrame (before : Supervisor.State) (result : Supervisor.Result) : Prop :=
  ∀ flight, result.state.flight = some flight → flight.token.purpose = .delivery →
    result.state.owned = before.owned ∧ result.state.dispositions = before.dispositions ∧
      result.state.broker.deliveries = before.broker.deliveries

theorem pending_delivery_fields (before : Supervisor.State) (result : Supervisor.Result)
    (owners : result.state.owned = before.owned) (orphans : result.state.dispositions = before.dispositions)
    (delivered : result.state.broker.deliveries = before.broker.deliveries) : PendingDeliveryFrame before result := by
  intro flight pending purpose
  exact ⟨owners,orphans,delivered⟩

theorem pending_delivery_slot_view (before : Supervisor.State) (result : Supervisor.Result)
    (frame : slotView result.state = slotView before) : PendingDeliveryFrame before result := by
  apply pending_delivery_fields
  · exact congrArg SlotCoreView.owned frame
  · exact congrArg SlotCoreView.dispositions frame
  · exact congrArg Broker.deliveries (congrArg SlotCoreView.broker frame)

theorem pending_delivery_empty (before : Supervisor.State) (result : Supervisor.Result)
    (empty : result.state.flight = none) : PendingDeliveryFrame before result := by
  intro flight pending purpose
  rw [empty] at pending
  cases pending

theorem pending_delivery_other (before : Supervisor.State) (result : Supervisor.Result) (flight : Flight)
    (pending : result.state.flight = some flight) (other : flight.token.purpose ≠ .delivery) : PendingDeliveryFrame before result := by
  intro actual held purpose
  cases Option.some.inj (pending.symm.trans held)
  exact False.elim (other purpose)

theorem pending_delivery_fault (before : Supervisor.State) : PendingDeliveryFrame before (fault before) := by
  unfold fault
  dsimp only
  split <;> exact pending_delivery_empty before _ rfl

theorem finish_pending_delivery_frame (before : Supervisor.State) (raw : Supervisor.Result) (nonce : Nat)
    (frame : PendingDeliveryFrame before raw) (journal : Journal before raw) :
    PendingDeliveryFrame before (finishCore before raw nonce) := by
  unfold finishCore
  dsimp only
  split
  · exact pending_delivery_fields before _ rfl rfl rfl
  · have consistent := admitted_journal before raw journal
    unfold Journal at consistent
    rw [←consistent]
    unfold admitProposal
    dsimp only
    split
    · intro flight pending purpose
      exact frame flight pending purpose
    · intro flight pending purpose
      change (fault before).state.flight = some flight at pending
      have empty := pending_delivery_fault before
      exact False.elim (by
        unfold fault at pending
        dsimp only at pending
        split at pending <;> cases pending)
end LakeportSession.Supervisor.Driver
