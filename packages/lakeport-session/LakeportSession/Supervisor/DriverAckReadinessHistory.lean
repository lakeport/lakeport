import LakeportSession.Supervisor.DriverRetryReadinessHistory
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-- An actually emitted call token is the exact pre-step nonce frontier and the
step advances the frontier by one. No bridge-selected nonce is accepted. -/
theorem event_call_nonce_bound (s : State) (event : Event) (token : Token)
    (emitted : .call token ∈ (eventStep s event).directives) :
    token.nonce = s.core.nextNonce ∧ (eventStep s event).state.core.nextNonce = s.core.nextNonce + 1 := by
  have extracted := (call_mem_extracted _ token).mpr emitted
  have member : token.nonce ∈ callNonces (eventStep s event) := by
    change token.nonce ∈ (Calls.emittedCalls (eventStep s event).directives).map Token.nonce
    exact List.mem_map.mpr ⟨token,extracted,rfl⟩
  rcases event_nonce_shape s event with empty | ⟨one,frontier⟩
  · rw [empty] at member
    cases member
  · rw [one] at member
    exact ⟨List.mem_singleton.mp member,frontier⟩

theorem ack_rejected_record_frame (s : State) (token : Token) (previous retry : AckRetry)
    (stored : s.retries.ack = some previous) (progress : AckRejected s token retry) :
    retry.attempt = previous.attempt ∧ retry.attemptsIssued = previous.attemptsIssued ∧
      retry.publication = previous.publication := by
  obtain ⟨actual,found,flying,attempt,equal,guard⟩ := progress
  have same : actual = previous := Option.some.inj (found.symm.trans stored)
  subst actual
  rw [equal]
  exact ⟨rfl,rfl,rfl⟩

theorem ack_resumed_record_frame (s : State) (key : RetryKey) (previous retry : AckRetry)
    (stored : s.retries.ack = some previous) (progress : AckResumed s key retry) :
    retry.attempt = previous.attempt ∧ retry.attemptsIssued = previous.attemptsIssued ∧
      retry.publication = previous.publication := by
  obtain ⟨actual,found,waiting,keyEq,member,equal⟩ := progress
  have same : actual = previous := Option.some.inj (found.symm.trans stored)
  subst actual
  rw [equal]
  exact ⟨rfl,rfl,rfl⟩

/-- Every retained ack attempt (flying, waiting, ready or exhausted) is strictly
older than the current nonce frontier. -/
theorem ack_history_attempt_bound (initial : State) (events : List Event) (retry : AckRetry)
    (history : AckCausalHistory initial events retry) : retry.attempt.nonce < (trace initial events).core.nextNonce := by
  induction history with
  | born prior event retry source =>
    obtain ⟨remount,pub,site,step,born⟩ := source
    have emitted := born.emitted
    rw [← step] at emitted
    have bound := event_call_nonce_bound (trace initial prior) event retry.attempt emitted
    rw [trace_append_driver]
    change retry.attempt.nonce < (eventStep (trace initial prior) event).state.core.nextNonce
    omega
  | kept prior event retry earlier retained ih =>
    rw [trace_append_driver]
    exact Nat.lt_of_lt_of_le ih (event_frontier (trace initial prior) event)
  | rejected prior token previous retry earlier stored progress retained ih =>
    rw [trace_append_driver,(ack_rejected_record_frame _ token previous retry stored progress).1]
    exact Nat.lt_of_lt_of_le ih (event_frontier (trace initial prior) (.external (.rejected token)))
  | resumed prior key previous retry earlier stored progress retained ih =>
    rw [trace_append_driver,(ack_resumed_record_frame _ key previous retry stored progress).1]
    exact Nat.lt_of_lt_of_le ih (event_frontier (trace initial prior) (.external (.resume key)))
  | reissued prior previous retry earlier stored progress retained ih =>
    obtain ⟨actual,found,ready,within,live,equal,emitted,success⟩ := progress
    have bound := event_call_nonce_bound (trace initial prior) (.internal .ack) retry.attempt emitted
    rw [trace_append_driver]
    change retry.attempt.nonce < (eventStep (trace initial prior) (.internal .ack)).state.core.nextNonce
    omega

/-- A reissued ack attempt cannot alias any older retained attempt. -/
theorem ack_reissue_fresh_token (s : State) (previous retry : AckRetry)
    (older : previous.attempt.nonce < s.core.nextNonce) (progress : AckReissued s retry) :
    retry.attempt ≠ previous.attempt ∧ previous.attempt.nonce < retry.attempt.nonce := by
  obtain ⟨actual,found,ready,within,live,equal,emitted,success⟩ := progress
  have fresh : retry.attempt.nonce = s.core.nextNonce := by rw [equal]; rfl
  refine ⟨?_,by omega⟩
  intro same
  rw [same] at fresh
  omega

/-- Exact historical scoped resume which produced the still-current ready ack record. -/
def AckResumeOrigin (initial : State) (events : List Event) (retry : AckRetry) : Prop :=
  ∃ prior key suffix, events = (prior ++ [.external (.resume key)]) ++ suffix ∧
    AckResumed (trace initial prior) key retry ∧
    (receive (trace initial prior) (.resume key)).state.retries.ack = some retry

theorem ack_history_ready_resume (initial : State) (events : List Event) (retry : AckRetry)
    (history : AckCausalHistory initial events retry) (ready : retry.status = .ready) :
    AckResumeOrigin initial events retry := by
  revert ready
  induction history with
  | born prior event retry source =>
    intro ready
    obtain ⟨remount,pub,site,step,born⟩ := source
    rw [born.flying] at ready
    cases ready
  | kept prior event retry earlier retained ih =>
    intro ready
    obtain ⟨before,key,suffix,shape,progress,present⟩ := ih ready
    refine ⟨before,key,suffix ++ [event],?_,progress,present⟩
    exact (congrArg (fun events => events ++ [event]) shape).trans (List.append_assoc _ _ _)
  | rejected prior token previous retry earlier stored progress retained ih =>
    intro ready
    obtain ⟨actual,found,flying,attempt,equal,guard⟩ := progress
    rw [equal] at ready
    exact False.elim (after_rejection_not_ready actual.attemptsIssued (trace initial prior).profile.maxAckAttempts ready)
  | resumed prior key previous retry earlier stored progress retained ih =>
    intro ready
    refine ⟨prior,key,[],?_,progress,retained⟩
    simp only [List.append_nil]
  | reissued prior previous retry earlier stored progress retained ih =>
    intro ready
    obtain ⟨actual,found,wasReady,within,live,equal,emitted,success⟩ := progress
    rw [equal] at ready
    cases ready

/-- A repeated currently flying ack attempt has an actual fresh internal reissue
and an earlier exact waiting-key resume of its full predecessor record. -/
def AckReissueOrigin (initial : State) (events : List Event) (retry : AckRetry) : Prop :=
  ∃ prior suffix previous, events = (prior ++ [.internal .ack]) ++ suffix ∧
    (trace initial prior).retries.ack = some previous ∧ previous.status = .ready ∧
    AckCausalHistory initial prior previous ∧ AckResumeOrigin initial prior previous ∧
    AckReissued (trace initial prior) retry ∧
    (retryAck (trace initial prior)).state.retries.ack = some retry

theorem ack_history_repeated_flying (initial : State) (events : List Event) (retry : AckRetry)
    (history : AckCausalHistory initial events retry) (flying : retry.status = .flying) (repeated : 1 < retry.attemptsIssued) :
    AckReissueOrigin initial events retry := by
  revert flying repeated
  induction history with
  | born prior event retry source =>
    intro flying repeated
    obtain ⟨remount,pub,site,step,born⟩ := source
    rw [born.issued] at repeated
    omega
  | kept prior event retry earlier retained ih =>
    intro flying repeated
    obtain ⟨before,suffix,previous,shape,stored,ready,past,resume,progress,present⟩ := ih flying repeated
    refine ⟨before,suffix ++ [event],previous,?_,stored,ready,past,resume,progress,present⟩
    exact (congrArg (fun events => events ++ [event]) shape).trans (List.append_assoc _ _ _)
  | rejected prior token previous retry earlier stored progress retained ih =>
    intro flying repeated
    obtain ⟨actual,found,wasFlying,attempt,equal,guard⟩ := progress
    rw [equal] at flying
    exact False.elim (after_rejection_not_flying _ _ flying)
  | resumed prior key previous retry earlier stored progress retained ih =>
    intro flying repeated
    obtain ⟨actual,found,waiting,keyEq,member,equal⟩ := progress
    rw [equal] at flying
    cases flying
  | reissued prior previous retry earlier stored progress retained ih =>
    intro flying repeated
    have whole := progress
    obtain ⟨actual,found,ready,within,live,equal,emitted,success⟩ := progress
    have same : actual = previous := Option.some.inj (found.symm.trans stored)
    subst actual
    refine ⟨prior,[],previous,?_,stored,ready,earlier,?_,whole,retained⟩
    · simp only [List.append_nil]
    · exact ack_history_ready_resume initial prior previous earlier ready

theorem boot_trace_ack_history_bounds (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (initial : State) (events : List Event)
    (booted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok initial)
    (retry : AckRetry) (retained : (trace initial events).retries.ack = some retry) :
    0 < retry.attemptsIssued ∧ retry.attemptsIssued ≤ (trace initial events).profile.maxAckAttempts ∧
      retry.attempt.nonce < (trace initial events).core.nextNonce := by
  have history := boot_trace_ack_causal_history binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial events booted retry retained
  have counts := (boot_trace_counts binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial events booted).ack retry retained
  exact ⟨counts.1,counts.2,ack_history_attempt_bound initial events retry history⟩

theorem boot_trace_ack_readiness_history (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (initial : State) (events : List Event)
    (booted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok initial)
    (retry : AckRetry) (retained : (trace initial events).retries.ack = some retry) :
    (retry.status = .ready → AckResumeOrigin initial events retry) ∧
    (retry.status = .flying → 1 < retry.attemptsIssued → AckReissueOrigin initial events retry) := by
  have history := boot_trace_ack_causal_history binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial events booted retry retained
  exact ⟨ack_history_ready_resume initial events retry history,ack_history_repeated_flying initial events retry history⟩
end LakeportSession.Supervisor.Driver
