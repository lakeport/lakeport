import LakeportSession.Supervisor.DriverCopyEligibility
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-- Exact copy-intent retention under the derived live authority/data view. -/
def CopyKeptUnderView (before after : State) : Prop :=
  ∀ retry, before.retries.copy = some retry → after.core.binding = before.core.binding →
    barredInstance after.core after.core.binding.instanceId = false → eligible after.core.broker retry.origin = true →
      after.retries.copy = some retry

theorem adopt_copy_kept_under_view (s : State) (result : Supervisor.Result) (retry : OriginRetry)
    (stored : s.retries.copy = some retry) (binding : result.state.binding = s.core.binding)
    (live : barredInstance result.state result.state.binding.instanceId = false)
    (eligible : eligible result.state.broker retry.origin = true) : (adoptCore s result).retries.copy = some retry := by
  simp only [adoptCore]
  split
  · exact stored
  · have route : (result.state.binding != s.core.binding) = false := by rw [binding]; exact bne_self_eq_false _
    simp only [route,live,Bool.false_or,Bool.false_eq_true,ite_false,stored]
    exact Option.filter_some_pos eligible

theorem publish_copy_kept_under_view (s : State) (result : Supervisor.Result) (nonce : Nat) :
    CopyKeptUnderView s (publish s result nonce).state := by
  intro retry stored binding live eligible
  rw [publish_core] at binding live eligible
  exact adopt_copy_kept_under_view s _ retry stored binding live eligible

theorem denied_copy_kept_under_view (s : State) (error : Error) : CopyKeptUnderView s (denied s error).state := by
  intro retry stored binding live eligible
  exact stored

theorem unchanged_copy_kept_under_view (s : State) : CopyKeptUnderView s (unchanged s).state := by
  intro retry stored binding live eligible
  exact stored

theorem start_flying_copy_record_kept (s : State) (origin : OriginId) (retry : OriginRetry)
    (stored : s.retries.copy = some retry) (flying : retry.status = .flying) :
    (startCopy s origin).state.retries.copy = some retry := by
  have wrong : (retry.status == .ready) = false := by rw [flying]; rfl
  simp only [startCopy,stored,wrong,Bool.and_false,Bool.false_and,Bool.false_eq_true,ite_false]
  exact stored

theorem resume_flying_copy_record_kept (s : State) (key : RetryKey) (retry : OriginRetry)
    (stored : s.retries.copy = some retry) (flying : retry.status = .flying) :
    (resume s key).state.retries.copy = some retry := by
  cases key with
  | copy binding nonce origin =>
    by_cases denied : (!(pendingRetryKeys s).contains (.copy binding nonce origin)) = true
    · simp only [resume,ite_eq_left denied]; exact stored
    · have included : RetryKey.copy binding nonce origin ∈ pendingRetryKeys s := by
        have contains : (pendingRetryKeys s).contains (.copy binding nonce origin) = true := by
          cases found : (pendingRetryKeys s).contains (.copy binding nonce origin) <;> simp_all
        exact List.contains_iff_mem.mp contains
      obtain ⟨previous,found,waiting,identity⟩ := waiting_copy s binding nonce origin ((pending_key_exact s _).mp included).1
      have same : previous = retry := Option.some.inj (found.symm.trans stored)
      subst previous
      rw [flying] at waiting
      cases waiting
  | ack binding nonce publication => simp only [resume]; split <;> exact stored
  | drain binding nonce => simp only [resume]; split <;> exact stored
  | delivery binding nonce origin => simp only [resume]; split <;> exact stored
end LakeportSession.Supervisor.Driver
