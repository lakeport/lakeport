import LakeportSession.Supervisor.DriverAckCallLinks
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-- The three actual first-leg/retry call sites. This is not a source-authority oracle. -/
def AckCallEvent : Event → Prop
  | .external (.hostAck _) | .external (.remounted _) | .internal .ack => True
  | .external _ | .internal _ => False

theorem event_ack_call_link (s : State) (event : Event) (token : Token) (site : AckCallEvent event)
    (emitted : .call token ∈ (eventStep s event).directives) :
    ∃ pub, AckCallLink (eventStep s event) token pub := by
  cases event
  case external message =>
    cases message
    case hostAck pub => exact ⟨pub,host_ack_call_link s pub token emitted⟩
    case remounted remount => exact remounted_ack_call_link s remount token emitted
    all_goals exact False.elim site
  case internal intent =>
    cases intent
    case ack => exact retry_ack_call_link s token emitted
    all_goals exact False.elim site

theorem trace_append_driver (s : State) (prior later : List Event) :
    trace s (prior ++ later) = trace (trace s prior) later := by
  induction prior generalizing s with
  | nil => rfl
  | cons event rest ih => exact ih (eventStep s event).state

/-- An actual newly emitted source or retry attempt is linked to its retained
flying token and an earlier admitted full host leg, including exact remount evidence. -/
theorem boot_ack_call_event_source (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (initial : State) (events : List Event)
    (booted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok initial)
    (event : Event) (token : Token) (site : AckCallEvent event)
    (emitted : .call token ∈ (eventStep (trace initial events) event).directives) :
    ∃ pub retry flight,
      (eventStep (trace initial events) event).state.retries.ack = some retry ∧
      (eventStep (trace initial events) event).state.core.flight = some flight ∧
      retry.attempt = token ∧ retry.publication = pub ∧ retry.status = .flying ∧ flight.token = token ∧
      AckSeen initial (events ++ [event]) retry := by
  obtain ⟨pub,retry,flight,retained,pending,attempt,publication,flying,same⟩ :=
    event_ack_call_link (trace initial events) event token site emitted
  refine ⟨pub,retry,flight,retained,pending,attempt,publication,flying,same,?_⟩
  apply boot_trace_ack_source binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial (events ++ [event]) booted retry
  rw [trace_append_driver]
  exact retained
end LakeportSession.Supervisor.Driver
