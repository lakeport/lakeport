import LakeportSession.Supervisor.DriverRetryIssueImages
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-- Proof normal form for the already selected observer issuance count. -/
def observerIssueContinuation (s : State) (count : Nat) : Result :=
  let result := publish s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant))
  if result.error.isSome then result
  else match result.state.core.flight with
  | none => result
  | some flight => observerIssueImage s result flight count

theorem observer_continuation_record_delta (s : State) (count : Nat) (retry : ManagedRetryRecord)
    (retained : managedRetry (observerIssueContinuation s count).state .observer = some retry) :
    managedRetry s .observer = some retry ∨ ∃ flight,
      (publish s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant))).error = none ∧
      (publish s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant))).state.core.flight = some flight ∧
      observerIssueContinuation s count = observerIssueImage s (publish s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant))) flight count ∧
      retry = observerRetryRecord ⟨flight.token,count,.flying⟩ := by
  simp only [observerIssueContinuation] at retained
  split at retained
  · exact Or.inl (publish_managed_record s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant)) 0 .observer retry retained)
  · rename_i positive
    cases stored : (publish s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant))).state.core.flight with
    | none =>
      simp only [stored] at retained
      exact Or.inl (publish_managed_record s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant)) 0 .observer retry retained)
    | some flight =>
      simp only [stored,observerIssueImage,managedRetry,Option.map_some,Option.some.injEq] at retained
      have success : (publish s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant))).error = none := by
        cases error : (publish s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant))).error with
        | none => rfl
        | some fault => rw [error] at positive; cases positive rfl
      refine Or.inr ⟨flight,success,rfl,?_,retained.symm⟩
      simp only [observerIssueContinuation,ite_eq_right positive,stored]

theorem observer_born_image (s : State) (flight : Flight)
    (previous : s.retries.drain = none)
    (success : (publish s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant))).error = none)
    (pending : (publish s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant))).state.core.flight = some flight)
    (image : startDrain s = observerIssueImage s (publish s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant))) flight 1) :
    ManagedBorn s .observer (.internal .drain) (observerRetryRecord ⟨flight.token,1,.flying⟩) := by
  refine ⟨?_,rfl,rfl,observer_issue_image_evidence s flight 1 success pending image⟩
  simp only [managedRetry,previous,Option.map_none]

theorem observer_reissued_image (s : State) (previous : DrainRetry) (flight : Flight)
    (stored : s.retries.drain = some previous) (ready : previous.status = .ready)
    (within : previous.attemptsIssued < s.profile.maxDrainAttempts) (live : keyLive s previous.key = true)
    (success : (publish s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant))).error = none)
    (pending : (publish s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant))).state.core.flight = some flight)
    (image : startDrain s = observerIssueImage s (publish s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant))) flight (previous.attemptsIssued + 1)) :
    ManagedReissued s .observer (.internal .drain) (observerRetryRecord ⟨flight.token,previous.attemptsIssued + 1,.flying⟩) := by
  have token := (observer_managed_issue_fields s flight success pending).1
  refine ⟨observerRetryRecord previous,previous.key,?_,ready,within,observer_retry_key_exact previous,live,?_,?_⟩
  · simp only [managedRetry,stored,Option.map_some]
  · change observerRetryRecord ⟨flight.token,previous.attemptsIssued + 1,.flying⟩ = _
    rw [token]
    rfl
  · exact observer_issue_image_evidence s flight (previous.attemptsIssued + 1) success pending image
end LakeportSession.Supervisor.Driver
