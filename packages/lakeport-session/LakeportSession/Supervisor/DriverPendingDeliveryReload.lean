import LakeportSession.Supervisor.DriverPendingDeliveryPlans
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem pending_delivery_reload (s : Supervisor.State) (message : Message) :
    PendingDeliveryFrame s (reloadStep s message) := by
  cases message <;> simp only [reloadStep]
  all_goals repeat' first
    | exact pending_delivery_fields s _ rfl rfl rfl
    | exact pending_delivery_empty s _ rfl
    | exact pending_delivery_fault s
    | split
    | dsimp only
end LakeportSession.Supervisor.Driver
