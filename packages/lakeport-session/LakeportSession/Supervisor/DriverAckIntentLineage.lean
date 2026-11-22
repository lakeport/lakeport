import LakeportSession.Supervisor.DriverAckIntent
import LakeportSession.Supervisor.DriverAckCausalHistory
import LakeportSession.Supervisor.DriverRetryCountTrace
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-- The CURRENT pending ack attempt has its current flying bounded retry, exact
Publication, original admitted host leg and actual rejection/resume/reissue
history. Physical host/application truth and scheduler liveness are not asserted. -/
theorem boot_current_ack_intent_lineage (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (initial : State) (events : List Event)
    (booted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok initial)
    (flight : Flight) (pending : (trace initial events).core.flight = some flight)
    (purpose : flight.token.purpose = .presentationAck) :
    ∃ retry, (trace initial events).retries.ack = some retry ∧ retry.attempt = flight.token ∧
      retry.status = .flying ∧ (trace initial events).core.awaiting = some retry.publication ∧
      0 < retry.attemptsIssued ∧ retry.attemptsIssued ≤ (trace initial events).profile.maxAckAttempts ∧
      AckSeen initial events retry ∧ AckCausalHistory initial events retry := by
  obtain ⟨retry,record,attempt,flying⟩ :=
    boot_trace_pending_ack_intent binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial events booted flight pending purpose
  have live := boot_trace_slots_live binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial events booted
  have counts := (boot_trace_counts binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial events booted).ack retry record
  refine ⟨retry,record,attempt,flying,live.ack retry record,counts.1,counts.2,?_,?_⟩
  · exact boot_trace_ack_source binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial events booted retry record
  · exact boot_trace_ack_causal_history binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial events booted retry record
end LakeportSession.Supervisor.Driver
