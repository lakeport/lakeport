import LakeportSession.Supervisor.DriverAckKeepCore
import LakeportSession.Supervisor.DriverManagedPendingOrigins
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-- Exact drain-intent retention under an unchanged live app authority. -/
def DrainKeptUnderView (before after : State) : Prop :=
  ∀ retry, before.retries.drain = some retry → after.core.binding = before.core.binding →
    barredInstance after.core after.core.binding.instanceId = false → after.retries.drain = some retry

theorem adopt_drain_kept_under_view (s : State) (result : Supervisor.Result) (retry : DrainRetry)
    (stored : s.retries.drain = some retry) (binding : result.state.binding = s.core.binding)
    (live : barredInstance result.state result.state.binding.instanceId = false) :
    (adoptCore s result).retries.drain = some retry := by
  simp only [adoptCore]
  split
  · exact stored
  · have route : (result.state.binding != s.core.binding) = false := by rw [binding]; exact bne_self_eq_false _
    simp only [route,live,Bool.false_or,Bool.false_eq_true,ite_false]
    exact stored

theorem publish_drain_kept_under_view (s : State) (result : Supervisor.Result) (nonce : Nat) :
    DrainKeptUnderView s (publish s result nonce).state := by
  intro retry stored binding live
  rw [publish_core] at binding live
  exact adopt_drain_kept_under_view s _ retry stored binding live

theorem denied_drain_kept_under_view (s : State) (error : Error) : DrainKeptUnderView s (denied s error).state := by
  intro retry stored binding live
  exact stored

theorem unchanged_drain_kept_under_view (s : State) : DrainKeptUnderView s (unchanged s).state := by
  intro retry stored binding live
  exact stored

theorem start_flying_drain_record_kept (s : State) (retry : DrainRetry)
    (stored : s.retries.drain = some retry) (flying : retry.status = .flying) :
    (startDrain s).state.retries.drain = some retry := by
  simp only [startDrain,stored,flying]
  split
  · exact stored
  · exact stored

theorem resume_flying_drain_record_kept (s : State) (key : RetryKey) (retry : DrainRetry)
    (stored : s.retries.drain = some retry) (flying : retry.status = .flying) :
    (resume s key).state.retries.drain = some retry := by
  cases key with
  | drain binding nonce =>
    by_cases denied : (!(pendingRetryKeys s).contains (.drain binding nonce)) = true
    · simp only [resume,ite_eq_left denied]; exact stored
    · have included : RetryKey.drain binding nonce ∈ pendingRetryKeys s := by
        have contains : (pendingRetryKeys s).contains (.drain binding nonce) = true := by
          cases found : (pendingRetryKeys s).contains (.drain binding nonce) <;> simp_all
        exact List.contains_iff_mem.mp contains
      obtain ⟨previous,found,waiting,identity⟩ := waiting_drain s binding nonce ((pending_key_exact s _).mp included).1
      have same : previous = retry := Option.some.inj (found.symm.trans stored)
      subst previous
      rw [flying] at waiting
      cases waiting
  | ack binding nonce publication => simp only [resume]; split <;> exact stored
  | delivery binding nonce origin => simp only [resume]; split <;> exact stored
  | copy binding nonce origin => simp only [resume]; split <;> exact stored
end LakeportSession.Supervisor.Driver
