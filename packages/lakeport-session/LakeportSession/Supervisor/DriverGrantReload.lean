import LakeportSession.Supervisor.DriverGrantControl
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open Reservation ActivationSafety

theorem reload_grant_certificate (s : State) (message : Message) (healthy : ProfileHealthy s)
    (health : LocalPausedInv s.core) (domain : ValidatedDomain s.core)
    (reserve : SupervisorReserve s.core) (old : GrantCertificate s.core) :
    GrantCertificate (reloadStep s.core message).state := by
  cases message
  case activate id buffer => exact activate_grant_certificate s id buffer healthy old
  case revert id => exact revert_grant_certificate s id healthy old
  case activationAck token => exact seal_grant_certificate s.core token health domain reserve old
  case checkpoint token checkpoint =>
    have source : matching s.core token = true → token.purpose = .checkpoint → paused s.core = false := by
      intro correlated purpose
      apply matching_nonrebuild_unpaused s.core token health correlated
      rw [purpose]
      intro impossible
      cases impossible
    simp only [reloadStep]
    repeat' first
      | exact old
      | (solve | apply candidate_fault_grant_certificate s.core _ old; apply source <;> simp_all)
      | split
      | dsimp only
    refine certificate_unpaused_frame s.core _ old ?_ ?_ ?_ ?_ ?_ ?_
    all_goals first | rfl | (solve | apply source <;> simp_all)
  all_goals simp only [reloadStep]
  all_goals
    repeat' first
      | exact old
      | (solve | apply candidate_fault_grant_certificate s.core _ old; simp_all [paused])
      | (solve | apply candidate_fault_grant_certificate s.core _ old; apply matching_nonrebuild_unpaused s.core _ health <;> simp_all)
      | split
      | dsimp only
  all_goals
    refine certificate_unpaused_frame s.core _ old ?_ ?_ ?_ ?_ ?_ ?_
    all_goals first
      | rfl
      | (solve | simp_all [paused])
      | (solve | cases phase : paused s.core <;> simp_all)
      | (solve | apply matching_nonrebuild_unpaused s.core _ health <;> simp_all)
end LakeportSession.Supervisor.Driver
