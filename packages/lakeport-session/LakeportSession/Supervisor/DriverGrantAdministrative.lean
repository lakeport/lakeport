import LakeportSession.Supervisor.DriverGrantPrepare
import LakeportSession.Supervisor.DriverCandidateAccepted
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open Reservation ActivationSafety

theorem accept_core_grant_certificate (s : Supervisor.State) (reply : Accepted) (health : LocalPausedInv s)
    (old : GrantCertificate s) (registered : ownerIds s.owned ⊆ tableIds s.broker) :
    GrantCertificate (acceptCore s reply).state := by
  cases admitted : precandidatePending s reply.token with
  | none => simp only [acceptCore,admitted]; exact accepted_grant_certificate s reply health old registered
  | some candidate =>
    simp only [acceptCore,admitted]
    exact candidate_fault_grant_certificate s candidate.instanceId old (precandidate_not_active s reply.token candidate admitted).2.1

theorem remount_prepared_grant_certificate (s : Supervisor.State) (token : Token) (generation buffer : Nat)
    (old : GrantCertificate s) (registered : ownerIds s.owned ⊆ tableIds s.broker) :
    GrantCertificate (Supervisor.prepare s (.remountPrepared token generation buffer)).state := by
  simp only [Supervisor.prepare]
  repeat' first
    | exact old
    | exact fault_grant_certificate s old registered
    | (solve | exact certificate_frame s _ old rfl rfl rfl (retained_grants_frame s _ rfl rfl rfl))
    | split
    | dsimp only

theorem copy_failed_grant_certificate (s : Supervisor.State) (token : Token)
    (old : GrantCertificate s) :
    GrantCertificate (Supervisor.prepare s (.copyFailed token)).state := by
  simp only [Supervisor.prepare]
  repeat' first
    | exact old
    | (solve | exact certificate_frame s _ old rfl rfl rfl (retained_grants_frame s _ rfl rfl rfl))
    | split
    | dsimp only

theorem completion_input_grant_certificate (s : Supervisor.State) (binding : Binding) (id : OriginId) (principal : Nat) (payload : Payload)
    (old : GrantCertificate s) (registered : ownerIds s.owned ⊆ tableIds s.broker) :
    GrantCertificate (Supervisor.prepare s (.completion binding id principal payload)).state := by
  simp only [Supervisor.prepare]
  repeat' first
    | exact old
    | exact fault_grant_certificate s old registered
    | exact completion_grant_certificate s id principal payload old registered
    | (solve | exact certificate_frame s _ old rfl rfl rfl (retained_grants_frame s _ rfl rfl rfl))
    | split
    | dsimp only

theorem observe_host_grant_certificate (s : Supervisor.State) (binding : Binding) (idle transient : Bool)
    (old : GrantCertificate s) :
    GrantCertificate (Supervisor.prepare s (.observeHost binding idle transient)).state := by
  simp only [Supervisor.prepare]
  repeat' first
    | exact old
    | (solve | exact certificate_frame s _ old rfl rfl rfl (retained_grants_frame s _ rfl rfl rfl))
    | split
    | dsimp only

theorem composition_grant_certificate (s : Supervisor.State) (binding : Binding) (node incarnation sequence : Nat) (started : Bool)
    (old : GrantCertificate s) :
    GrantCertificate (Supervisor.prepare s (.composition binding node incarnation sequence started)).state := by
  simp only [Supervisor.prepare]
  repeat' first
    | exact old
    | (solve | exact certificate_frame s _ old rfl rfl rfl (retained_grants_frame s _ rfl rfl rfl))
    | split
    | dsimp only

theorem dispatch_unknown_grant_certificate (s : Supervisor.State) (binding : Binding) (id : OriginId)
    (old : GrantCertificate s) (registered : ownerIds s.owned ⊆ tableIds s.broker) :
    GrantCertificate (Supervisor.prepare s (.dispatchUnknown binding id)).state := by
  simp only [Supervisor.prepare]
  repeat' first
    | exact old
    | exact fault_grant_certificate s old registered
    | (solve | exact certificate_frame s _ old rfl rfl rfl (retained_grants_frame s _ rfl rfl rfl))
    | split
    | dsimp only
  rename_i produced published
  refine certificate_published_image s produced _ _ published old registered ?_ ?_ ?_ ?_ ?_ ?_
  all_goals rfl

end LakeportSession.Supervisor.Driver
