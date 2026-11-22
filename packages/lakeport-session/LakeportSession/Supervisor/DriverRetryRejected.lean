import LakeportSession.Supervisor.DriverRetryTransitions
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

def managedNegativeUpdate (s : State) (kind : ManagedRetryClass) (token : Token) (previous : ManagedRetryRecord) : ManagedRetryRecord :=
  if previous.status == .flying && previous.attempt == token then managedRejectedRecord s kind previous else previous

theorem rejected_managed_update (s : State) (token : Token) (kind : ManagedRetryClass) (notCopy : kind ≠ .copy)
    (admitted : managedRejectionGuard s kind token = false) :
    managedRetry (rejectCall s token).state kind = (managedRetry s kind).map (managedNegativeUpdate s kind token) := by
  cases kind with
  | copy => exact False.elim (notCopy rfl)
  | observer =>
    simp only [managedRejectionGuard] at admitted
    simp only [rejectCall,admitted,Bool.false_eq_true,ite_false,managedRetry]
    cases stored : s.retries.drain with
    | none => rfl
    | some previous =>
      simp only [Option.map_some,managedNegativeUpdate,observerRetryRecord,managedRejectedRecord,managedRetryLimit]
      split <;> rfl
  | delivery =>
    simp only [managedRejectionGuard] at admitted
    simp only [rejectCall,admitted,Bool.false_eq_true,ite_false,managedRetry]
    cases stored : s.retries.delivery with
    | none => rfl
    | some previous =>
      simp only [Option.map_some,managedNegativeUpdate,originRetryRecord,managedRejectedRecord,managedRetryLimit]
      split <;> rfl

theorem rejected_managed_call_record_delta (s : State) (token : Token) (kind : ManagedRetryClass) (notCopy : kind ≠ .copy)
    (retry : ManagedRetryRecord) (retained : managedRetry (rejectCall s token).state kind = some retry) :
    managedRetry s kind = some retry ∨ ManagedRejected s kind token retry := by
  have guardEq : managedRejectionGuard s kind token =
      ((publish s (Supervisor.prepare s.core (.rejected token))).error.isSome ||
       (publish s (Supervisor.prepare s.core (.rejected token))).state.core.binding != s.core.binding ||
       barredInstance (publish s (Supervisor.prepare s.core (.rejected token))).state.core
         (publish s (Supervisor.prepare s.core (.rejected token))).state.core.binding.instanceId) := by
    cases kind <;> simp_all [managedRejectionGuard]
  by_cases guarded : managedRejectionGuard s kind token = true
  · have actualGuard := guardEq.symm.trans guarded
    simp only [rejectCall,ite_eq_left actualGuard] at retained
    exact Or.inl (publish_managed_record s (Supervisor.prepare s.core (.rejected token)) 0 kind retry retained)
  · have admitted : managedRejectionGuard s kind token = false := by
      cases found : managedRejectionGuard s kind token <;> simp_all
    rw [rejected_managed_update s token kind notCopy admitted] at retained
    cases stored : managedRetry s kind with
    | none => simp only [stored,Option.map_none] at retained; cases retained
    | some previous =>
      simp only [stored,Option.map_some,managedNegativeUpdate] at retained
      split at retained
      · rename_i matched
        have same := Option.some.inj retained
        subst retry
        simp only [Bool.and_eq_true,beq_iff_eq] at matched
        exact Or.inr ⟨previous,stored,matched.1,matched.2,rfl,admitted⟩
      · have same := Option.some.inj retained
        subst retry
        exact Or.inl rfl

theorem rejected_managed_record_delta (s : State) (token : Token) (kind : ManagedRetryClass)
    (retry : ManagedRetryRecord) (retained : managedRetry (rejectCall s token).state kind = some retry) :
    managedRetry s kind = some retry ∨ ManagedRejected s kind token retry := by
  cases kind with
  | observer => exact rejected_managed_call_record_delta s token .observer (by decide) retry retained
  | delivery => exact rejected_managed_call_record_delta s token .delivery (by decide) retry retained
  | copy => exact Or.inl (reject_copy_managed_record s token retry retained)
end LakeportSession.Supervisor.Driver
