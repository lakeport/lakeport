import LakeportSession.Supervisor.DriverRetryCausalHistory
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem managed_rejected_record_frame (s : State) (kind : ManagedRetryClass) (token : Token)
    (previous retry : ManagedRetryRecord) (stored : managedRetry s kind = some previous)
    (progress : ManagedRejected s kind token retry) :
    retry.attempt = previous.attempt ∧ retry.attemptsIssued = previous.attemptsIssued := by
  obtain ⟨actual,found,flying,attempt,equal,guard⟩ := progress
  have same : actual = previous := Option.some.inj (found.symm.trans stored)
  subst actual
  rw [equal]
  exact ⟨rfl,rfl⟩

theorem managed_resumed_record_frame (s : State) (kind : ManagedRetryClass) (key : RetryKey)
    (previous retry : ManagedRetryRecord) (stored : managedRetry s kind = some previous)
    (progress : ManagedResumed s kind key retry) :
    retry.attempt = previous.attempt ∧ retry.attemptsIssued = previous.attemptsIssued := by
  obtain ⟨actual,found,waiting,keyEq,member,equal⟩ := progress
  have same : actual = previous := Option.some.inj (found.symm.trans stored)
  subst actual
  rw [equal]
  exact ⟨rfl,rfl⟩

theorem managed_mint_nonce (s : Supervisor.State) (kind : ManagedRetryClass) : (managedMintToken s kind).nonce = s.nextNonce := by
  cases kind <;> rfl

theorem managed_issue_attempt_bound (s : State) (kind : ManagedRetryClass) (event : Event) (retry : ManagedRetryRecord)
    (issue : ManagedIssueEvidence s kind event retry) : retry.attempt.nonce < (eventStep s event).state.core.nextNonce := by
  rw [issue.2.2.2.2,issue.2.1,managed_mint_nonce]
  omega

theorem managed_history_count_positive (initial : State) (kind : ManagedRetryClass) (events : List Event) (retry : ManagedRetryRecord)
    (history : ManagedCausalHistory initial kind events retry) : 0 < retry.attemptsIssued := by
  induction history with
  | born prior event retry source retained => rw [source.2.1]; decide
  | kept prior event retry earlier retained ih => exact ih
  | rejected prior event token previous retry earlier stored site progress retained ih =>
    rw [(managed_rejected_record_frame _ kind token previous retry stored progress).2]
    exact ih
  | resumed prior key previous retry earlier stored progress retained ih =>
    rw [(managed_resumed_record_frame _ kind key previous retry stored progress).2]
    exact ih
  | reissued prior event previous retry earlier stored progress retained ih =>
    obtain ⟨actual,key,found,ready,within,keyEq,live,equal,issue⟩ := progress
    rw [equal]
    change 0 < actual.attemptsIssued + 1
    omega

/-- Every retained attempt is strictly older than the current nonce frontier.
The proof covers waiting/exhausted records too, not only pending calls. -/
theorem managed_history_attempt_bound (initial : State) (kind : ManagedRetryClass) (events : List Event) (retry : ManagedRetryRecord)
    (history : ManagedCausalHistory initial kind events retry) : retry.attempt.nonce < (trace initial events).core.nextNonce := by
  induction history with
  | born prior event retry source retained =>
    rw [trace_append_driver]
    exact managed_issue_attempt_bound (trace initial prior) kind event retry source.2.2.2
  | kept prior event retry earlier retained ih =>
    rw [trace_append_driver]
    exact Nat.lt_of_lt_of_le ih (event_frontier (trace initial prior) event)
  | rejected prior event token previous retry earlier stored site progress retained ih =>
    rw [trace_append_driver,(managed_rejected_record_frame _ kind token previous retry stored progress).1]
    exact Nat.lt_of_lt_of_le ih (event_frontier (trace initial prior) event)
  | resumed prior key previous retry earlier stored progress retained ih =>
    rw [trace_append_driver,(managed_resumed_record_frame _ kind key previous retry stored progress).1]
    exact Nat.lt_of_lt_of_le ih (event_frontier (trace initial prior) (.external (.resume key)))
  | reissued prior event previous retry earlier stored progress retained ih =>
    obtain ⟨actual,key,found,ready,within,keyEq,live,equal,issue⟩ := progress
    rw [trace_append_driver]
    exact managed_issue_attempt_bound (trace initial prior) kind event retry issue

/-- A new issued token cannot alias the previous retained attempt. -/
theorem managed_reissue_fresh_token (s : State) (kind : ManagedRetryClass) (event : Event)
    (previous retry : ManagedRetryRecord) (older : previous.attempt.nonce < s.core.nextNonce)
    (progress : ManagedReissued s kind event retry) : retry.attempt ≠ previous.attempt := by
  obtain ⟨actual,key,found,ready,within,keyEq,live,equal,issue⟩ := progress
  have fresh : retry.attempt.nonce = s.core.nextNonce := by rw [issue.2.1,managed_mint_nonce]
  intro same
  rw [same] at fresh
  omega

theorem boot_trace_managed_history_bounds (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (initial : State) (events : List Event)
    (booted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok initial)
    (kind : ManagedRetryClass) (retry : ManagedRetryRecord) (retained : managedRetry (trace initial events) kind = some retry) :
    0 < retry.attemptsIssued ∧ retry.attempt.nonce < (trace initial events).core.nextNonce := by
  have history := boot_trace_managed_causal_history binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial events booted kind retry retained
  exact ⟨managed_history_count_positive initial kind events retry history,managed_history_attempt_bound initial kind events retry history⟩
end LakeportSession.Supervisor.Driver
