import LakeportSession.Supervisor.DriverRetryDeliveryDelta
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-- Proof normal form after the copy class has selected its retained origin. -/
def copyIssueContinuation (s : State) (origin : OriginId) (count : Nat) : Result :=
  let result := publish s (requestCopy s.core origin)
  if result.error.isSome then result
  else match result.state.core.copying with
  | none => result
  | some copied => copyIssueImage result origin copied count

theorem copy_continuation_record_delta (s : State) (origin : OriginId) (count : Nat) (retry : ManagedRetryRecord)
    (retained : managedRetry (copyIssueContinuation s origin count).state .copy = some retry) :
    managedRetry s .copy = some retry ∨ ∃ copied,
      (publish s (requestCopy s.core origin)).error = none ∧ (publish s (requestCopy s.core origin)).state.core.copying = some copied ∧
      copyIssueContinuation s origin count = copyIssueImage (publish s (requestCopy s.core origin)) origin copied count ∧
      retry = originRetryRecord ⟨origin,copied.token,count,.flying⟩ := by
  simp only [copyIssueContinuation] at retained
  split at retained
  · exact Or.inl (publish_managed_record s (requestCopy s.core origin) 0 .copy retry retained)
  · rename_i positive
    cases stored : (publish s (requestCopy s.core origin)).state.core.copying with
    | none =>
      simp only [stored] at retained
      exact Or.inl (publish_managed_record s (requestCopy s.core origin) 0 .copy retry retained)
    | some copied =>
      simp only [stored,copyIssueImage,managedRetry,Option.map_some,Option.some.injEq] at retained
      have success : (publish s (requestCopy s.core origin)).error = none := by
        cases error : (publish s (requestCopy s.core origin)).error with
        | none => rfl
        | some fault => rw [error] at positive; cases positive rfl
      refine Or.inr ⟨copied,success,rfl,?_,retained.symm⟩
      simp only [copyIssueContinuation,ite_eq_right positive,stored]

theorem copy_born_image (s : State) (origin : OriginId) (copied : Copy)
    (previous : s.retries.copy = none) (success : (publish s (requestCopy s.core origin)).error = none)
    (pending : (publish s (requestCopy s.core origin)).state.core.copying = some copied)
    (image : startCopy s origin = copyIssueImage (publish s (requestCopy s.core origin)) origin copied 1) :
    ManagedBorn s .copy (.internal (.copy origin)) (originRetryRecord ⟨origin,copied.token,1,.flying⟩) := by
  refine ⟨?_,rfl,rfl,copy_issue_image_evidence s origin copied 1 success pending image⟩
  simp only [managedRetry,previous,Option.map_none]

theorem copy_reissued_image (s : State) (origin : OriginId) (previous : OriginRetry) (copied : Copy)
    (stored : s.retries.copy = some previous) (original : previous.origin = origin) (ready : previous.status = .ready)
    (within : previous.attemptsIssued < s.profile.maxCopyAttempts) (live : keyLive s previous.copyKey = true)
    (success : (publish s (requestCopy s.core origin)).error = none) (pending : (publish s (requestCopy s.core origin)).state.core.copying = some copied)
    (image : startCopy s origin = copyIssueImage (publish s (requestCopy s.core origin)) origin copied (previous.attemptsIssued + 1)) :
    ManagedReissued s .copy (.internal (.copy origin)) (originRetryRecord ⟨origin,copied.token,previous.attemptsIssued + 1,.flying⟩) := by
  have token := (copy_managed_issue_fields s origin copied success pending).1
  refine ⟨originRetryRecord previous,previous.copyKey,?_,ready,within,copy_retry_key_exact previous,live,?_,?_⟩
  · simp only [managedRetry,stored,Option.map_some]
  · change originRetryRecord ⟨origin,copied.token,previous.attemptsIssued + 1,.flying⟩ = _
    rw [token,←original]
    rfl
  · exact copy_issue_image_evidence s origin copied (previous.attemptsIssued + 1) success pending image
end LakeportSession.Supervisor.Driver
