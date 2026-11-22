import LakeportSession.Supervisor.DriverRetryCopyRejected
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem resumed_managed_record_delta (s : State) (key : RetryKey) (kind : ManagedRetryClass) (retry : ManagedRetryRecord)
    (retained : managedRetry (resume s key).state kind = some retry) :
    managedRetry s kind = some retry ∨ ManagedResumed s kind key retry := by
  simp only [resume] at retained
  split at retained
  · exact Or.inl retained
  · rename_i admitted
    have member : key ∈ pendingRetryKeys s := by
      cases checked : (pendingRetryKeys s).contains key <;> simp_all
    cases kind with
    | observer =>
      cases key with
      | ack binding nonce publication => exact Or.inl retained
      | drain binding nonce =>
        obtain ⟨previous,stored,waiting,sameKey⟩ := waiting_drain s binding nonce ((pending_key_exact s _).mp member).1
        simp only [managedRetry,stored,Option.map_some,Option.some.injEq] at retained
        subst retry
        apply Or.inr
        refine ⟨observerRetryRecord previous,?_,waiting,?_,member,rfl⟩
        · simp only [managedRetry,stored,Option.map_some]
        · exact (observer_retry_key_exact previous).trans (congrArg some sameKey)
      | delivery binding nonce origin => exact Or.inl retained
      | copy binding nonce origin => exact Or.inl retained
    | delivery =>
      cases key with
      | ack binding nonce publication => exact Or.inl retained
      | drain binding nonce => exact Or.inl retained
      | delivery binding nonce origin =>
        obtain ⟨previous,stored,waiting,sameKey⟩ := waiting_delivery s binding nonce origin ((pending_key_exact s _).mp member).1
        simp only [managedRetry,stored,Option.map_some,Option.some.injEq] at retained
        subst retry
        apply Or.inr
        refine ⟨originRetryRecord previous,?_,waiting,?_,member,rfl⟩
        · simp only [managedRetry,stored,Option.map_some]
        · exact (delivery_retry_key_exact previous).trans (congrArg some sameKey)
      | copy binding nonce origin => exact Or.inl retained
    | copy =>
      cases key with
      | ack binding nonce publication => exact Or.inl retained
      | drain binding nonce => exact Or.inl retained
      | delivery binding nonce origin => exact Or.inl retained
      | copy binding nonce origin =>
        obtain ⟨previous,stored,waiting,sameKey⟩ := waiting_copy s binding nonce origin ((pending_key_exact s _).mp member).1
        simp only [managedRetry,stored,Option.map_some,Option.some.injEq] at retained
        subst retry
        apply Or.inr
        refine ⟨originRetryRecord previous,?_,waiting,?_,member,rfl⟩
        · simp only [managedRetry,stored,Option.map_some]
        · exact (copy_retry_key_exact previous).trans (congrArg some sameKey)
end LakeportSession.Supervisor.Driver
