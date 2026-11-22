import LakeportSession.Supervisor.DriverRetryObserverCore
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem observer_managed_record_delta (s : State) (retry : ManagedRetryRecord)
    (retained : managedRetry (startDrain s).state .observer = some retry) :
    managedRetry s .observer = some retry ∨ ManagedBorn s .observer (.internal .drain) retry ∨
      ManagedReissued s .observer (.internal .drain) retry := by
  by_cases overrun : (s.drainsLeft == 0) = true
  · simp only [startDrain,ite_eq_left overrun] at retained
    exact Or.inl retained
  · cases stored : s.retries.drain with
    | none =>
      have selected : startDrain s = observerIssueContinuation s 1 := by
        simp only [startDrain,stored,ite_eq_right overrun]
        rfl
      rw [selected] at retained
      rcases observer_continuation_record_delta s 1 retry retained with unchanged | issued
      · exact Or.inl unchanged
      · obtain ⟨flight,success,pending,image,row⟩ := issued
        apply Or.inr
        apply Or.inl
        rw [row]
        exact observer_born_image s flight stored success pending (selected.trans image)
    | some previous =>
      by_cases allowed : (previous.status == .ready && previous.attemptsIssued < s.profile.maxDrainAttempts && keyLive s previous.key) = true
      · have selected : startDrain s = observerIssueContinuation s (previous.attemptsIssued + 1) := by
          simp only [startDrain,stored,ite_eq_right overrun,ite_eq_left allowed]
          rfl
        rw [selected] at retained
        rcases observer_continuation_record_delta s (previous.attemptsIssued + 1) retry retained with unchanged | issued
        · exact Or.inl unchanged
        · obtain ⟨flight,success,pending,image,row⟩ := issued
          apply Or.inr
          apply Or.inr
          rw [row]
          simp only [Bool.and_eq_true,beq_iff_eq,decide_eq_true_eq] at allowed
          exact observer_reissued_image s previous flight stored allowed.1.1 allowed.1.2 allowed.2 success pending (selected.trans image)
      · simp only [startDrain,stored,ite_eq_right overrun,ite_eq_right allowed] at retained
        exact Or.inl retained
end LakeportSession.Supervisor.Driver
