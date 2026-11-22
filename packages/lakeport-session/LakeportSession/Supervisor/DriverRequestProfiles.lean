import LakeportSession.Supervisor.DriverRequestPublication
import LakeportSession.Supervisor.DriverProfiles
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem healthy_request_snapshot (s : State) (healthy : ProfileHealthy s) (reload : Reload)
    (present : s.core.reload = some reload) : requestSnapshot s = true := by
  rcases snapshot_for_reload s healthy reload present with ⟨snapshot,stored,relation⟩
  rcases relation with ⟨retained,retainedAt,candidate,binding,cut,_⟩
  simp only [requestSnapshot,stored,Option.any_some,snapshotMatches,retainedAt,Option.any_some,candidate,binding,cut,beq_self_eq_true,Bool.true_and]

theorem boot_trace_request_snapshot (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (initial : State) (events : List Event)
    (booted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok initial)
    (reload : Reload) (present : (trace initial events).core.reload = some reload) :
    requestSnapshot (trace initial events) = true :=
  healthy_request_snapshot _
    (boot_trace_profile binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial events booted) reload present

end LakeportSession.Supervisor.Driver
