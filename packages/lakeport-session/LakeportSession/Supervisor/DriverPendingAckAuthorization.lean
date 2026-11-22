import LakeportSession.Supervisor.DriverAckPendingOrigins
import LakeportSession.Supervisor.DriverAckCausalHistory
import LakeportSession.Supervisor.DriverSlots
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-- The current pending ack has an actual earlier emitted attempt, exact awaited
Publication continuity, and a checked source/rejection/resume/reissue history.
This does not assume a currently retained retry slot or physical host truth. -/
theorem boot_pending_ack_authorization (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (initial : State) (events : List Event)
    (booted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok initial)
    (flight : Flight) (publication : Publication)
    (pending : (trace initial events).core.flight = some flight)
    (purpose : flight.token.purpose = .presentationAck)
    (awaited : (trace initial events).core.awaiting = some publication) :
    ∃ prior event later retry,
      events = prior ++ event :: later ∧ AckCallEvent event ∧
      .call flight.token ∈ (eventStep (trace initial prior) event).directives ∧
      retry.attempt = flight.token ∧ retry.publication = publication ∧ retry.status = .flying ∧
      AckSeen initial (prior ++ [event]) retry ∧ AckCausalHistory initial (prior ++ [event]) retry := by
  obtain ⟨prior,event,later,decomposition,site,emitted,frame⟩ :=
    boot_pending_ack_origin binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial events booted flight pending purpose
  obtain ⟨pub,retry,minted,retained,issued,attempt,pubEq,flying,tokenEq⟩ :=
    event_ack_call_link (trace initial prior) event flight.token site emitted
  have recorded : (trace initial (prior ++ [event])).retries.ack = some retry := by
    rw [trace_append_driver]
    exact retained
  have live := boot_trace_slots_live binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial (prior ++ [event]) booted
  have atMint := live.ack retry recorded
  rw [trace_append_driver] at atMint
  change (eventStep (trace initial prior) event).state.core.awaiting = some retry.publication at atMint
  have exactPublication : retry.publication = publication :=
    (Option.some.inj (awaited.symm.trans (frame.trans atMint))).symm
  refine ⟨prior,event,later,retry,decomposition,site,emitted,attempt,exactPublication,flying,?_,?_⟩
  · exact boot_trace_ack_source binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial (prior ++ [event]) booted retry recorded
  · exact boot_trace_ack_causal_history binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial (prior ++ [event]) booted retry recorded
end LakeportSession.Supervisor.Driver
