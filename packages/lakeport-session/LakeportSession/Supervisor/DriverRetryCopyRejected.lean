import LakeportSession.Supervisor.DriverRetryRejected
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem failed_copy_managed_record_delta (s : State) (token : Token) (kind : ManagedRetryClass)
    (retry : ManagedRetryRecord) (retained : managedRetry (failCopy s token).state kind = some retry) :
    managedRetry s kind = some retry ∨ ManagedRejected s kind token retry := by
  cases kind with
  | observer => exact Or.inl (fail_copy_managed_record_other s token .observer (by decide) retry retained)
  | delivery => exact Or.inl (fail_copy_managed_record_other s token .delivery (by decide) retry retained)
  | copy =>
    simp only [failCopy] at retained
    split at retained
    · exact Or.inl (publish_managed_record s (Supervisor.prepare s.core (.copyFailed token)) 0 .copy retry retained)
    · rename_i admitted
      cases stored : s.retries.copy with
      | none =>
        simp only [stored] at retained
        exact Or.inl (publish_managed_record s (Supervisor.prepare s.core (.copyFailed token)) 0 .copy retry retained)
      | some previous =>
        simp only [stored] at retained
        split at retained
        · exact Or.inl (publish_managed_record s (Supervisor.prepare s.core (.copyFailed token)) 0 .copy retry retained)
        · rename_i matched
          simp only [managedRetry,Option.map_some,Option.some.injEq] at retained
          subst retry
          apply Or.inr
          refine ⟨originRetryRecord previous,?_,?_,?_,rfl,?_⟩
          · simp only [managedRetry,stored,Option.map_some]
          · change previous.status = .flying
            simp_all
          · change previous.attempt = token
            simp_all
          · change (publish s (Supervisor.prepare s.core (.copyFailed token))).error.isSome = false
            cases found : (publish s (Supervisor.prepare s.core (.copyFailed token))).error.isSome <;> simp_all
end LakeportSession.Supervisor.Driver
