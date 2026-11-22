import LakeportSession.Supervisor.DriverAckDelta
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-- Trace-indexed exact-record history. Every changed attempt is a checked birth,
matching flying rejection, exact waiting-key resume, or guarded fresh reissue.
Kept steps preserve the entire record, including status/count/attempt token. -/
inductive AckCausalHistory (initial : State) : List Event → AckRetry → Prop where
  | born (prior : List Event) (event : Event) (retry : AckRetry)
      (source : AckBirthEvent (trace initial prior) event retry) :
      AckCausalHistory initial (prior ++ [event]) retry
  | kept (prior : List Event) (event : Event) (retry : AckRetry)
      (earlier : AckCausalHistory initial prior retry)
      (retained : (eventStep (trace initial prior) event).state.retries.ack = some retry) :
      AckCausalHistory initial (prior ++ [event]) retry
  | rejected (prior : List Event) (token : Token) (previous retry : AckRetry)
      (earlier : AckCausalHistory initial prior previous)
      (stored : (trace initial prior).retries.ack = some previous)
      (progress : AckRejected (trace initial prior) token retry)
      (retained : (receive (trace initial prior) (.rejected token)).state.retries.ack = some retry) :
      AckCausalHistory initial (prior ++ [.external (.rejected token)]) retry
  | resumed (prior : List Event) (key : RetryKey) (previous retry : AckRetry)
      (earlier : AckCausalHistory initial prior previous)
      (stored : (trace initial prior).retries.ack = some previous)
      (progress : AckResumed (trace initial prior) key retry)
      (retained : (receive (trace initial prior) (.resume key)).state.retries.ack = some retry) :
      AckCausalHistory initial (prior ++ [.external (.resume key)]) retry
  | reissued (prior : List Event) (previous retry : AckRetry)
      (earlier : AckCausalHistory initial prior previous)
      (stored : (trace initial prior).retries.ack = some previous)
      (progress : AckReissued (trace initial prior) retry)
      (retained : (retryAck (trace initial prior)).state.retries.ack = some retry) :
      AckCausalHistory initial (prior ++ [.internal .ack]) retry

def AckHistoryContext (initial : State) (events : List Event) : Prop :=
  ∀ retry, (trace initial events).retries.ack = some retry → AckCausalHistory initial events retry

theorem ack_history_step (initial : State) (prior : List Event) (event : Event)
    (old : AckHistoryContext initial prior) : AckHistoryContext initial (prior ++ [event]) := by
  intro retry retained
  rw [trace_append_driver] at retained
  change (eventStep (trace initial prior) event).state.retries.ack = some retry at retained
  rcases event_ack_delta (trace initial prior) event retry retained with unchanged | born | rejected | resumed | reissued
  · exact AckCausalHistory.kept prior event retry (old retry unchanged) retained
  · exact AckCausalHistory.born prior event retry born
  · obtain ⟨token,eventEq,progress⟩ := rejected
    subst event
    have whole := progress
    obtain ⟨previous,stored,rest⟩ := progress
    exact AckCausalHistory.rejected prior token previous retry (old previous stored) stored whole retained
  · obtain ⟨key,eventEq,progress⟩ := resumed
    subst event
    have whole := progress
    obtain ⟨previous,stored,rest⟩ := progress
    exact AckCausalHistory.resumed prior key previous retry (old previous stored) stored whole retained
  · obtain ⟨eventEq,progress⟩ := reissued
    subst event
    have whole := progress
    obtain ⟨previous,stored,rest⟩ := progress
    exact AckCausalHistory.reissued prior previous retry (old previous stored) stored whole retained

theorem ack_history_append (initial : State) (prior later : List Event)
    (old : AckHistoryContext initial prior) : AckHistoryContext initial (prior ++ later) := by
  induction later generalizing prior with
  | nil => simpa only [List.append_nil] using old
  | cons event rest ih =>
    have advanced := ih (prior ++ [event]) (ack_history_step initial prior event old)
    simpa only [List.append_assoc,List.singleton_append] using advanced

theorem boot_trace_ack_causal_history (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (initial : State) (events : List Event)
    (booted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok initial)
    (retry : AckRetry) (retained : (trace initial events).retries.ack = some retry) :
    AckCausalHistory initial events retry := by
  have empty : initial.retries.ack = none := by
    unfold boot at booted
    split at booted
    · simp only [Except.ok.injEq] at booted
      subst initial
      rfl
    · simp at booted
  have start : AckHistoryContext initial [] := by
    intro previous stored
    change initial.retries.ack = some previous at stored
    rw [empty] at stored
    cases stored
  exact ack_history_append initial [] events start retry retained
end LakeportSession.Supervisor.Driver
