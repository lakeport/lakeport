import LakeportSession.Supervisor.DriverRetryCopyCore
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem copy_managed_record_delta (s : State) (origin : OriginId) (retry : ManagedRetryRecord)
    (retained : managedRetry (startCopy s origin).state .copy = some retry) :
    managedRetry s .copy = some retry ∨ ManagedBorn s .copy (.internal (.copy origin)) retry ∨
      ManagedReissued s .copy (.internal (.copy origin)) retry := by
  cases stored : s.retries.copy with
  | none =>
    have selected : startCopy s origin = copyIssueContinuation s origin 1 := by
      simp only [startCopy,stored]
      rfl
    rw [selected] at retained
    rcases copy_continuation_record_delta s origin 1 retry retained with unchanged | issued
    · exact Or.inl unchanged
    · obtain ⟨copied,success,pending,image,row⟩ := issued
      apply Or.inr
      apply Or.inl
      rw [row]
      exact copy_born_image s origin copied stored success pending (selected.trans image)
  | some previous =>
    by_cases allowed : (previous.origin == origin && previous.status == .ready && previous.attemptsIssued < s.profile.maxCopyAttempts && keyLive s previous.copyKey) = true
    · have selected : startCopy s origin = copyIssueContinuation s origin (previous.attemptsIssued + 1) := by
        simp only [startCopy,stored,ite_eq_left allowed]
        rfl
      rw [selected] at retained
      rcases copy_continuation_record_delta s origin (previous.attemptsIssued + 1) retry retained with unchanged | issued
      · exact Or.inl unchanged
      · obtain ⟨copied,success,pending,image,row⟩ := issued
        apply Or.inr
        apply Or.inr
        rw [row]
        simp only [Bool.and_eq_true,beq_iff_eq,decide_eq_true_eq] at allowed
        exact copy_reissued_image s origin previous copied stored allowed.1.1.1 allowed.1.1.2 allowed.1.2 allowed.2 success pending (selected.trans image)
    · simp only [startCopy,stored,ite_eq_right allowed] at retained
      exact Or.inl retained
end LakeportSession.Supervisor.Driver
