import LakeportSession.Supervisor.DriverRetryDelta
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-- Exact full-record causal chain for the three non-ack slots. Every changed
record is an actual first issue, matching negative reply, live exact-key resume,
or guarded fresh issue. Kept events preserve origin/token/count/status in full. -/
inductive ManagedCausalHistory (initial : State) (kind : ManagedRetryClass) : List Event → ManagedRetryRecord → Prop where
  | born (prior : List Event) (event : Event) (retry : ManagedRetryRecord)
      (source : ManagedBorn (trace initial prior) kind event retry)
      (retained : managedRetry (eventStep (trace initial prior) event).state kind = some retry) :
      ManagedCausalHistory initial kind (prior ++ [event]) retry
  | kept (prior : List Event) (event : Event) (retry : ManagedRetryRecord)
      (earlier : ManagedCausalHistory initial kind prior retry)
      (retained : managedRetry (eventStep (trace initial prior) event).state kind = some retry) :
      ManagedCausalHistory initial kind (prior ++ [event]) retry
  | rejected (prior : List Event) (event : Event) (token : Token) (previous retry : ManagedRetryRecord)
      (earlier : ManagedCausalHistory initial kind prior previous)
      (stored : managedRetry (trace initial prior) kind = some previous)
      (site : ManagedRejectionSite kind token event) (progress : ManagedRejected (trace initial prior) kind token retry)
      (retained : managedRetry (eventStep (trace initial prior) event).state kind = some retry) :
      ManagedCausalHistory initial kind (prior ++ [event]) retry
  | resumed (prior : List Event) (key : RetryKey) (previous retry : ManagedRetryRecord)
      (earlier : ManagedCausalHistory initial kind prior previous)
      (stored : managedRetry (trace initial prior) kind = some previous)
      (progress : ManagedResumed (trace initial prior) kind key retry)
      (retained : managedRetry (receive (trace initial prior) (.resume key)).state kind = some retry) :
      ManagedCausalHistory initial kind (prior ++ [.external (.resume key)]) retry
  | reissued (prior : List Event) (event : Event) (previous retry : ManagedRetryRecord)
      (earlier : ManagedCausalHistory initial kind prior previous)
      (stored : managedRetry (trace initial prior) kind = some previous)
      (progress : ManagedReissued (trace initial prior) kind event retry)
      (retained : managedRetry (eventStep (trace initial prior) event).state kind = some retry) :
      ManagedCausalHistory initial kind (prior ++ [event]) retry

def ManagedHistoryContext (initial : State) (kind : ManagedRetryClass) (events : List Event) : Prop :=
  ∀ retry, managedRetry (trace initial events) kind = some retry → ManagedCausalHistory initial kind events retry

theorem managed_history_step (initial : State) (kind : ManagedRetryClass) (prior : List Event) (event : Event)
    (old : ManagedHistoryContext initial kind prior) : ManagedHistoryContext initial kind (prior ++ [event]) := by
  intro retry retained
  rw [trace_append_driver] at retained
  change managedRetry (eventStep (trace initial prior) event).state kind = some retry at retained
  rcases event_managed_delta (trace initial prior) event kind retry retained with unchanged | born | rejected | resumed | reissued
  · exact ManagedCausalHistory.kept prior event retry (old retry unchanged) retained
  · exact ManagedCausalHistory.born prior event retry born retained
  · obtain ⟨token,site,progress⟩ := rejected
    have whole := progress
    obtain ⟨previous,stored,rest⟩ := progress
    exact ManagedCausalHistory.rejected prior event token previous retry (old previous stored) stored site whole retained
  · obtain ⟨key,eventEq,progress⟩ := resumed
    subst event
    have whole := progress
    obtain ⟨previous,stored,rest⟩ := progress
    exact ManagedCausalHistory.resumed prior key previous retry (old previous stored) stored whole retained
  · have whole := reissued
    obtain ⟨previous,key,stored,rest⟩ := reissued
    exact ManagedCausalHistory.reissued prior event previous retry (old previous stored) stored whole retained

theorem managed_history_append (initial : State) (kind : ManagedRetryClass) (prior later : List Event)
    (old : ManagedHistoryContext initial kind prior) : ManagedHistoryContext initial kind (prior ++ later) := by
  induction later generalizing prior with
  | nil => simpa only [List.append_nil] using old
  | cons event rest ih =>
    have advanced := ih (prior ++ [event]) (managed_history_step initial kind prior event old)
    simpa only [List.append_assoc,List.singleton_append] using advanced

/-- Actual arbitrary-event checked-bootstrap causal history. No history/delta
oracle, current retry-validity premise or physical readiness claim is supplied. -/
theorem boot_trace_managed_causal_history (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (initial : State) (events : List Event)
    (booted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok initial)
    (kind : ManagedRetryClass) (retry : ManagedRetryRecord) (retained : managedRetry (trace initial events) kind = some retry) :
    ManagedCausalHistory initial kind events retry := by
  have empty : managedRetry initial kind = none := by
    unfold boot at booted
    split at booted
    · simp only [Except.ok.injEq] at booted
      subst initial
      cases kind <;> rfl
    · simp at booted
  have start : ManagedHistoryContext initial kind [] := by
    intro previous stored
    change managedRetry initial kind = some previous at stored
    rw [empty] at stored
    cases stored
  exact managed_history_append initial kind [] events start retry retained
end LakeportSession.Supervisor.Driver
