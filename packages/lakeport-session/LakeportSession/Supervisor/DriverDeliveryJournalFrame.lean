import LakeportSession.Supervisor.DriverPendingDeliveryCore
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open Reservation

def DeliveryFreeAction : Action → Prop
  | .enroll _ _ | .releaseRecorded _ | .commitBegin _ | .withdraw _ | .markUnknown _ | .complete _ _ => True
  | .deliveredAppCommit _ _ => False

theorem delivery_free_step (broker : Broker) (action : Action) (free : DeliveryFreeAction action) :
    (LakeportSession.step broker action).state.deliveries = broker.deliveries := by
  cases action <;> simp only [DeliveryFreeAction] at free
  all_goals try contradiction
  all_goals simp only [LakeportSession.step,enroll,releaseRecorded,commitBegin,withdraw,markUnknown,complete]
  all_goals repeat' first | rfl | split | dsimp only

theorem delivery_free_run (broker : Broker) (actions : List Action)
    (free : ∀ action, action ∈ actions → DeliveryFreeAction action) :
    (LakeportSession.run broker actions).deliveries = broker.deliveries := by
  induction actions generalizing broker with
  | nil => rfl
  | cons action rest ih =>
    exact (ih _ (by intro next member; exact free next (List.mem_cons_of_mem action member))).trans
      (delivery_free_step broker action (free action (List.mem_cons_self)))

theorem published_delivery_fields (s next : Supervisor.State) (actions : List Action)
    (published : publishActions s actions = some next)
    (free : ∀ action, action ∈ actions → DeliveryFreeAction action) :
    next.owned = s.owned ∧ next.dispositions = s.dispositions ∧ next.broker.deliveries = s.broker.deliveries := by
  have broker := published_broker s next actions published
  obtain ⟨journal,accepted,equal⟩ := published_state s next actions published
  refine ⟨?_,?_,?_⟩
  · rw [equal]
  · rw [equal]
  · rw [broker]
    exact delivery_free_run s.broker actions free

theorem published_pending_delivery (s next : Supervisor.State) (actions : List Action) (directives : List Directive)
    (published : publishActions s actions = some next)
    (free : ∀ action, action ∈ actions → DeliveryFreeAction action) :
    PendingDeliveryFrame s (ok next directives actions) := by
  obtain ⟨owners,orphans,delivered⟩ := published_delivery_fields s next actions published free
  exact pending_delivery_fields s _ owners orphans delivered
end LakeportSession.Supervisor.Driver
