import LakeportSession.Supervisor.DriverValidationEvents
import LakeportSession.Supervisor.DriverBrokerLifecycle
import LakeportSession.Supervisor.DriverDispositionGrant
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open ActivationSafety Reservation

theorem boot_trace_current_dispositions (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (initial : State) (events : List Event)
    (booted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok initial)
    (reload : Reload) (present : (trace initial events).core.reload = some reload)
    (active : ValidatedPhase (trace initial events).core) :
    CurrentDispositionAdequacy (trace initial events).core reload :=
  current_disposition_adequacy _ reload
    (boot_trace_validated_domain binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial events booted reload present active)
    (open_origins_nodup _ (boot_trace_lifecycle binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial events booted))

/-- Candidate grant membership before seal; this does not state that the paused
candidate grants authorize ordinary delivery, or that rebind restores an orphan. -/
theorem boot_trace_nonorphan_candidate_grant (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (initial : State) (events : List Event)
    (booted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok initial)
    (reload : Reload) (present : (trace initial events).core.reload = some reload)
    (active : ValidatedPhase (trace initial events).core) (owner : Owned)
    (retained : owner ∈ (trace initial events).core.owned)
    (opened : owner.origin ∈ openOrigins (trace initial events).core)
    (notOrphan : Disposition.orphan owner.origin ∉ reload.dispositions) :
    owner.grant ∈ reload.candidate.grants := by
  exact disposition_grant_member _ reload.candidate reload.dispositions owner
    (boot_trace_validated_domain binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial events booted reload present active)
    (boot_trace_owner_correspondence binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial events booted).1 retained opened notOrphan

end LakeportSession.Supervisor.Driver
