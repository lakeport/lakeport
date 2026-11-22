import LakeportSession.Supervisor.DriverRetryDeliveryCore
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem delivery_managed_record_delta (s : State) (origin : OriginId) (retry : ManagedRetryRecord)
    (retained : managedRetry (startDelivery s origin).state .delivery = some retry) :
    managedRetry s .delivery = some retry ∨ ManagedBorn s .delivery (.internal (.delivery origin)) retry ∨
      ManagedReissued s .delivery (.internal (.delivery origin)) retry := by
  cases stored : s.retries.delivery with
  | none =>
    by_cases first : (deliveryHead s.core == some origin) = true
    · have selected : startDelivery s origin = deliveryIssueContinuation s origin 1 := by
        simp only [startDelivery,stored,ite_eq_left first]
        rfl
      rw [selected] at retained
      rcases delivery_continuation_record_delta s origin 1 retry retained with unchanged | issued
      · exact Or.inl unchanged
      · obtain ⟨flight,success,pending,image,row⟩ := issued
        apply Or.inr
        apply Or.inl
        rw [row]
        exact delivery_born_image s origin flight stored success pending (selected.trans image)
    · simp only [startDelivery,stored,ite_eq_right first] at retained
      exact Or.inl retained
  | some previous =>
    by_cases allowed : (previous.origin == origin && previous.status == .ready && previous.attemptsIssued < s.profile.maxDeliveryAttempts && keyLive s previous.deliveryKey) = true
    · have selected : startDelivery s origin = deliveryIssueContinuation s origin (previous.attemptsIssued + 1) := by
        simp only [startDelivery,stored,ite_eq_left allowed]
        rfl
      rw [selected] at retained
      rcases delivery_continuation_record_delta s origin (previous.attemptsIssued + 1) retry retained with unchanged | issued
      · exact Or.inl unchanged
      · obtain ⟨flight,success,pending,image,row⟩ := issued
        apply Or.inr
        apply Or.inr
        rw [row]
        simp only [Bool.and_eq_true,beq_iff_eq,decide_eq_true_eq] at allowed
        exact delivery_reissued_image s origin previous flight stored allowed.1.1.1 allowed.1.1.2 allowed.1.2 allowed.2 success pending (selected.trans image)
    · simp only [startDelivery,stored,ite_eq_right allowed] at retained
      exact Or.inl retained
end LakeportSession.Supervisor.Driver
