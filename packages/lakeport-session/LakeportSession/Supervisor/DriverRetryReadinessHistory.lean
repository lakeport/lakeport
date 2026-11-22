import LakeportSession.Supervisor.DriverRetryHistoryBounds
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-- Exact historical resume which produced the still-current ready record. -/
def ManagedResumeOrigin (initial : State) (kind : ManagedRetryClass) (events : List Event) (retry : ManagedRetryRecord) : Prop :=
  ∃ prior key suffix, events = (prior ++ [.external (.resume key)]) ++ suffix ∧
    ManagedResumed (trace initial prior) kind key retry ∧
    managedRetry (receive (trace initial prior) (.resume key)).state kind = some retry

theorem after_rejection_not_ready (count maximum : Nat) : afterRejection count maximum ≠ .ready := by
  unfold afterRejection
  split <;> decide

theorem managed_history_ready_resume (initial : State) (kind : ManagedRetryClass) (events : List Event) (retry : ManagedRetryRecord)
    (history : ManagedCausalHistory initial kind events retry) (ready : retry.status = .ready) :
    ManagedResumeOrigin initial kind events retry := by
  revert ready
  induction history with
  | born prior event retry source retained =>
    intro ready
    rw [source.2.2.1] at ready
    cases ready
  | kept prior event retry earlier retained ih =>
    intro ready
    obtain ⟨before,key,suffix,shape,progress,present⟩ := ih ready
    refine ⟨before,key,suffix ++ [event],?_,progress,present⟩
    exact (congrArg (fun events => events ++ [event]) shape).trans (List.append_assoc _ _ _)
  | rejected prior event token previous retry earlier stored site progress retained ih =>
    intro ready
    obtain ⟨actual,found,flying,attempt,equal,guard⟩ := progress
    rw [equal] at ready
    exact False.elim (after_rejection_not_ready actual.attemptsIssued (managedRetryLimit (trace initial prior).profile kind) ready)
  | resumed prior key previous retry earlier stored progress retained ih =>
    intro ready
    refine ⟨prior,key,[],?_,progress,retained⟩
    simp only [List.append_nil]
  | reissued prior event previous retry earlier stored progress retained ih =>
    intro ready
    obtain ⟨actual,key,found,wasReady,within,keyEq,live,equal,issue⟩ := progress
    rw [equal] at ready
    cases ready

/-- A repeated currently flying attempt has an actual fresh reissue and an
earlier exact waiting-key resume of its full predecessor record. -/
def ManagedReissueOrigin (initial : State) (kind : ManagedRetryClass) (events : List Event) (retry : ManagedRetryRecord) : Prop :=
  ∃ prior event suffix previous, events = (prior ++ [event]) ++ suffix ∧
    managedRetry (trace initial prior) kind = some previous ∧ previous.status = .ready ∧
    ManagedCausalHistory initial kind prior previous ∧ ManagedResumeOrigin initial kind prior previous ∧
    ManagedReissued (trace initial prior) kind event retry ∧
    managedRetry (eventStep (trace initial prior) event).state kind = some retry

theorem managed_history_repeated_flying (initial : State) (kind : ManagedRetryClass) (events : List Event) (retry : ManagedRetryRecord)
    (history : ManagedCausalHistory initial kind events retry) (flying : retry.status = .flying) (repeated : 1 < retry.attemptsIssued) :
    ManagedReissueOrigin initial kind events retry := by
  revert flying repeated
  induction history with
  | born prior event retry source retained =>
    intro flying repeated
    rw [source.2.1] at repeated
    omega
  | kept prior event retry earlier retained ih =>
    intro flying repeated
    obtain ⟨before,issued,suffix,previous,shape,stored,ready,past,resume,progress,present⟩ := ih flying repeated
    refine ⟨before,issued,suffix ++ [event],previous,?_,stored,ready,past,resume,progress,present⟩
    exact (congrArg (fun events => events ++ [event]) shape).trans (List.append_assoc _ _ _)
  | rejected prior event token previous retry earlier stored site progress retained ih =>
    intro flying repeated
    obtain ⟨actual,found,wasFlying,attempt,equal,guard⟩ := progress
    rw [equal] at flying
    exact False.elim (after_rejection_not_flying _ _ flying)
  | resumed prior key previous retry earlier stored progress retained ih =>
    intro flying repeated
    obtain ⟨actual,found,waiting,keyEq,member,equal⟩ := progress
    rw [equal] at flying
    cases flying
  | reissued prior event previous retry earlier stored progress retained ih =>
    intro flying repeated
    have whole := progress
    obtain ⟨actual,key,found,ready,within,keyEq,live,equal,issue⟩ := progress
    have same : actual = previous := Option.some.inj (found.symm.trans stored)
    subst actual
    refine ⟨prior,event,[],previous,?_,stored,ready,earlier,?_,whole,retained⟩
    · simp only [List.append_nil]
    · exact managed_history_ready_resume initial kind prior previous earlier ready

theorem boot_trace_managed_readiness_history (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (initial : State) (events : List Event)
    (booted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok initial)
    (kind : ManagedRetryClass) (retry : ManagedRetryRecord) (retained : managedRetry (trace initial events) kind = some retry) :
    (retry.status = .ready → ManagedResumeOrigin initial kind events retry) ∧
    (retry.status = .flying → 1 < retry.attemptsIssued → ManagedReissueOrigin initial kind events retry) := by
  have history := boot_trace_managed_causal_history binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial events booted kind retry retained
  exact ⟨managed_history_ready_resume initial kind events retry history,managed_history_repeated_flying initial kind events retry history⟩
end LakeportSession.Supervisor.Driver
