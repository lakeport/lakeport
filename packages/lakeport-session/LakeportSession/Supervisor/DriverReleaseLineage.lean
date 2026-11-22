import LakeportSession.Supervisor.DriverReleaseSites
import LakeportSession.Supervisor.DriverPendingAckAuthorization
import LakeportSession.Supervisor.DriverAwaitBindings
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem driver_matching_flight (s : Supervisor.State) (token : Token) (correlated : matching s token = true) :
    ∃ flight, s.flight = some flight ∧ flight.token = token := by
  unfold matching at correlated
  cases stored : s.flight with
  | none => simp only [stored,Option.any_none,Bool.false_and,Bool.false_eq_true] at correlated
  | some flight =>
    simp only [stored,Option.any_some,Bool.and_eq_true,beq_iff_eq] at correlated
    exact ⟨flight,rfl,correlated.1⟩

/-- Actual newly recorded release has the correlated Presented second leg and
an earlier emitted exact-token attempt with checked source/rejection/resume/
fresh-reissue lineage for the SAME full Publication and batch origin. Host
physical application, app semantics and durability remain external port gates. -/
theorem boot_newly_released_ack_lineage (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (initial : State) (events : List Event)
    (booted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok initial)
    (event : Event) (id : OriginId)
    (released : id ∈ (eventStep (trace initial events) event).state.core.broker.released)
    (fresh : id ∉ (trace initial events).core.broker.released) :
    ∃ token presentedCommit count ready publication prior mint later retry,
      event = .external (.presented token presentedCommit count ready) ∧
      matching (trace initial events).core token = true ∧ token.purpose = .presentationAck ∧
      (trace initial events).core.awaiting = some publication ∧ publication.binding = (trace initial events).core.binding ∧
      publication.presentation = presentedCommit ∧ publication.origins.length = count ∧ id ∈ publication.origins ∧
      events = prior ++ mint :: later ∧ AckCallEvent mint ∧
      .call token ∈ (eventStep (trace initial prior) mint).directives ∧
      retry.attempt = token ∧ retry.publication = publication ∧ retry.status = .flying ∧
      AckSeen initial (prior ++ [mint]) retry ∧ AckCausalHistory initial (prior ++ [mint]) retry := by
  obtain ⟨token,presentedCommit,count,ready,eventEq,matched,purpose,publication,awaited,presentationEq,countEq,member⟩ :=
    event_newly_released_provenance (trace initial events) event id released fresh
  obtain ⟨flight,pending,tokenEq⟩ := driver_matching_flight (trace initial events).core token matched
  have ackPurpose : flight.token.purpose = .presentationAck := by rw [tokenEq]; exact purpose
  obtain ⟨prior,mint,later,retry,decomposition,site,called,attempt,pubEq,flying,seen,causal⟩ :=
    boot_pending_ack_authorization binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial events booted flight publication pending ackPurpose awaited
  have publicationBinding := boot_trace_await_binding binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial events booted publication awaited
  refine ⟨token,presentedCommit,count,ready,publication,prior,mint,later,retry,eventEq,matched,purpose,
    awaited,publicationBinding,presentationEq,countEq,member,decomposition,site,?_,attempt.trans tokenEq,pubEq,flying,seen,causal⟩
  simpa only [tokenEq] using called
end LakeportSession.Supervisor.Driver
