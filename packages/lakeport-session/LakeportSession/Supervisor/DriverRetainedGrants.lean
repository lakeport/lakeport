import LakeportSession.Supervisor.DriverGrantDomain
import LakeportSession.Supervisor.DriverProfiles
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open Reservation

/-- Proof-only choice of live serving authority or retained rollback authority.
It does not grant a paused candidate permission to receive ordinary calls. -/
def retainedGrants (s : Supervisor.State) : List Grant :=
  if paused s then match s.reload with
    | none => s.grants
    | some reload => reload.oldGrants
  else s.grants

def GrantCertificate (s : Supervisor.State) : Prop := OpenGrantDomain s (retainedGrants s)

theorem retained_grants_serving (s : Supervisor.State) (unpaused : paused s = false) :
    retainedGrants s = s.grants := by simp only [retainedGrants,unpaused,Bool.false_eq_true,ite_false]

theorem retained_grants_rollback (s : State) (healthy : ProfileHealthy s) (reload : Reload)
    (present : s.core.reload = some reload) : retainedGrants s.core = reload.oldGrants := by
  cases phase : paused s.core with
  | false => rw [retained_grants_serving s.core phase]; exact (profile_before_fields s healthy reload present phase).2
  | true => simp only [retainedGrants,phase,ite_true,present]

theorem certificate_authority (s : State) (healthy : ProfileHealthy s) (certificate : GrantCertificate s.core) :
    GrantAuthority s.core := by
  constructor
  · intro unpaused
    simpa only [GrantCertificate,retained_grants_serving s.core unpaused] using certificate
  · intro reload present
    simpa only [GrantCertificate,retained_grants_rollback s healthy reload present] using certificate

theorem retained_grants_frame (before after : Supervisor.State)
    (grants : after.grants = before.grants) (reload : after.reload = before.reload)
    (phase : paused after = paused before) : retainedGrants after = retainedGrants before := by
  simp only [retainedGrants,grants,reload,phase]

theorem certificate_transport (before after : Supervisor.State) (old : GrantCertificate before)
    (owners : after.owned ⊆ before.owned) (registered : ownerIds before.owned ⊆ tableIds before.broker)
    (growth : TerminalGrowth before.broker after.broker) (orphans : before.dispositions ⊆ after.dispositions)
    (authority : retainedGrants after = retainedGrants before) : GrantCertificate after := by
  unfold GrantCertificate
  rw [authority]
  exact open_grant_domain_transport before after _ old owners registered growth orphans

theorem bootstrap_grant_certificate (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (ready idle : Bool) (policy : Option Policy) (jobsLeft : Nat) :
    GrantCertificate (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobsLeft) := by
  intro owner retained opened notOrphan
  cases retained
end LakeportSession.Supervisor.Driver
