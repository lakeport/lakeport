import LakeportSession.Supervisor.DriverSlots
import LakeportSession.Supervisor.DriverCandidateSlots
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-- Actual arbitrary-message traces preserve every live old-app retry slot
through the Accepted-only precandidate fault. Physical isolation is external. -/
theorem trace_candidate_slots (initial : State) (events : List Event) (reply : Accepted) (candidate : Candidate)
    (initialLive : SlotLive initial)
    (admitted : precandidatePending (trace initial events).core reply.token = some candidate)
    (authority : barredInstance (trace initial events).core (trace initial events).core.binding.instanceId = false) :
    (acceptCall (trace initial events) reply).state.retries = (trace initial events).retries :=
  accepted_candidate_slots _ reply candidate admitted authority (trace_slots_live initial events initialLive)

theorem boot_candidate_slots (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (initial : State) (events : List Event)
    (booted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok initial)
    (reply : Accepted) (candidate : Candidate)
    (admitted : precandidatePending (trace initial events).core reply.token = some candidate)
    (authority : barredInstance (trace initial events).core (trace initial events).core.binding.instanceId = false) :
    (acceptCall (trace initial events) reply).state.retries = (trace initial events).retries :=
  accepted_candidate_slots _ reply candidate admitted authority
    (boot_trace_slots_live binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial events booted)

end LakeportSession.Supervisor.Driver
