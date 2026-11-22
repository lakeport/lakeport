import LakeportSession.Supervisor.DriverGrantBegin
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open Reservation ActivationSafety

theorem rejected_grant_certificate (s : State) (token : Token) (healthy : ProfileHealthy s)
    (health : LocalPausedInv s.core) (old : GrantCertificate s.core) :
    GrantCertificate (Supervisor.prepare s.core (.rejected token)).state := by
  have reversions := fun id => revert_grant_certificate s id healthy old
  simp only [Supervisor.prepare]
  repeat' first
    | exact old
    | exact reversions _
    | (solve | exact certificate_frame s.core _ old rfl rfl rfl (retained_grants_frame s.core _ rfl rfl rfl))
    | split
    | dsimp only
  refine certificate_unpaused_frame s.core _ old ?_ ?_ ?_ ?_ ?_ ?_
  all_goals first | rfl | (solve | apply foreign_flight_unpaused s.core token health <;> assumption)

theorem trapped_grant_certificate (s : State) (token : Token) (failure : CallFailure)
    (healthy : ProfileHealthy s) (health : LocalPausedInv s.core) (old : GrantCertificate s.core)
    (registered : ownerIds s.core.owned ⊆ tableIds s.core.broker) :
    GrantCertificate (Supervisor.prepare s.core (.trapped token failure)).state := by
  have reversions := fun id => revert_grant_certificate s id healthy old
  simp only [Supervisor.prepare]
  repeat' first
    | exact old
    | exact reversions _
    | exact fault_grant_certificate s.core old registered
    | (solve | exact certificate_frame s.core _ old rfl rfl rfl (retained_grants_frame s.core _ rfl rfl rfl))
    | split
    | dsimp only
  refine certificate_unpaused_frame s.core _ old ?_ ?_ ?_ ?_ ?_ ?_
  all_goals first | rfl | (solve | apply foreign_flight_unpaused s.core token health <;> assumption)

theorem input_grant_certificate (s : Supervisor.State) (binding : Binding) (bytes : ByteArray) (grant : Grant)
    (old : GrantCertificate s) : GrantCertificate (Supervisor.prepare s (.input binding bytes grant)).state := by
  simp only [Supervisor.prepare]
  repeat' first
    | exact old
    | exact begin_grant_certificate s _ _ _ old
    | (solve | exact invalidate_begin_grant_certificate s _ _ _ old (by assumption))
    | split
    | dsimp only

theorem observer_grant_certificate (s : Supervisor.State) (binding : Binding) (grant : Grant)
    (old : GrantCertificate s) : GrantCertificate (Supervisor.prepare s (.drainObserver binding grant)).state := by
  simp only [Supervisor.prepare]
  repeat' first
    | exact old
    | exact begin_grant_certificate s _ _ _ old
    | (solve | exact invalidate_begin_grant_certificate s _ _ _ old (by assumption))
    | split
    | dsimp only
end LakeportSession.Supervisor.Driver
