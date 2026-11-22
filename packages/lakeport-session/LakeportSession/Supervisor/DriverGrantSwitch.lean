import LakeportSession.Supervisor.DriverGrantAccepted
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open Reservation ActivationSafety

theorem activate_grant_certificate (s : State) (id buffer : Nat) (healthy : ProfileHealthy s)
    (old : GrantCertificate s.core) : GrantCertificate (reloadStep s.core (.activate id buffer)).state := by
  simp only [reloadStep]
  repeat' first | exact old | split | dsimp only
  rename_i reload present xcut cut found allowed
  refine certificate_frame s.core _ old ?_ ?_ ?_ ?_
  · rfl
  · rfl
  · rfl
  · simp only [retainedGrants,paused,ok,beq_self_eq_true,ite_true,present]
    simpa only [retainedGrants,paused,present] using (retained_grants_rollback s healthy reload present).symm

theorem revert_grant_certificate (s : State) (id : Nat) (healthy : ProfileHealthy s)
    (old : GrantCertificate s.core) : GrantCertificate (reloadStep s.core (.revert id)).state := by
  simp only [reloadStep]
  repeat' first | exact old | split | dsimp only
  rename_i reload present allowed live
  refine certificate_frame s.core _ old ?_ ?_ ?_ ?_
  · rfl
  · rfl
  · rfl
  · change reload.oldGrants = retainedGrants s.core
    exact (retained_grants_rollback s healthy reload present).symm

theorem paused_candidate_grants (s : Supervisor.State) (reload : Reload) (health : LocalPausedInv s)
    (present : s.reload = some reload) (active : paused s = true) : s.grants = reload.candidate.grants := by
  obtain ⟨stored,cut,buffer,found,cutStored,patch,candidate,old,binding,artifact,grants,copying,awaiting,barrier,pending⟩ := health active
  have same : stored = reload := Option.some.inj (found.symm.trans present)
  simpa only [same] using grants

end LakeportSession.Supervisor.Driver
