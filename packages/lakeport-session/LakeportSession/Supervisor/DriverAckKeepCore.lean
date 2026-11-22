import LakeportSession.Supervisor.DriverSlotEvents
import LakeportSession.Supervisor.DriverPendingTargetsEvents
import LakeportSession.Supervisor.DriverResume
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-- Exact forward record retention under the current publication/authority view.
This is a derived proof predicate, not retained host evidence or a port claim. -/
def AckKeptUnderView (before after : State) : Prop :=
  ∀ retry, before.retries.ack = some retry → after.core.binding = before.core.binding →
    barredInstance after.core after.core.binding.instanceId = false →
    after.core.awaiting = some retry.publication → after.retries.ack = some retry

theorem adopt_ack_kept_under_view (s : State) (result : Supervisor.Result) (retry : AckRetry)
    (stored : s.retries.ack = some retry) (binding : result.state.binding = s.core.binding)
    (live : barredInstance result.state result.state.binding.instanceId = false)
    (awaited : result.state.awaiting = some retry.publication) :
    (adoptCore s result).retries.ack = some retry := by
  simp only [adoptCore]
  split
  · exact stored
  · have route : (result.state.binding != s.core.binding) = false := by rw [binding]; exact bne_self_eq_false _
    simp only [route,live,Bool.false_or,Bool.false_eq_true,ite_false]
    rw [stored]
    exact Option.filter_some_pos (beq_iff_eq.mpr awaited)

theorem publish_ack_kept_under_view (s : State) (result : Supervisor.Result) (nonce : Nat) :
    AckKeptUnderView s (publish s result nonce).state := by
  intro retry stored binding live awaited
  rw [publish_core] at binding live awaited
  exact adopt_ack_kept_under_view s _ retry stored binding live awaited

theorem unchanged_ack_kept_under_view (s : State) : AckKeptUnderView s (unchanged s).state := by
  intro retry stored binding live awaited
  exact stored

theorem denied_ack_kept_under_view (s : State) (error : Error) : AckKeptUnderView s (denied s error).state := by
  intro retry stored binding live awaited
  exact stored

theorem start_ack_record_kept (s : State) (pub : Publication) (remount : Option Token) (retry : AckRetry)
    (stored : s.retries.ack = some retry) : (startAck s pub remount).state.retries.ack = some retry := by
  simp only [startAck,stored,Option.isSome_some,ite_true]
  exact stored

theorem retry_flying_ack_record_kept (s : State) (retry : AckRetry) (stored : s.retries.ack = some retry)
    (flying : retry.status = .flying) : (retryAck s).state.retries.ack = some retry := by
  have wrong : (retry.status != .ready) = true := by rw [flying]; rfl
  have outcome : retryAck s = denied s := by
    simp only [retryAck,stored,wrong,Bool.true_or,ite_true]
  rw [outcome]
  exact stored

theorem resume_flying_ack_record_kept (s : State) (key : RetryKey) (retry : AckRetry)
    (stored : s.retries.ack = some retry) (flying : retry.status = .flying) :
    (resume s key).state.retries.ack = some retry := by
  cases key with
  | ack binding nonce publication =>
    by_cases denied : (!(pendingRetryKeys s).contains (.ack binding nonce publication)) = true
    · simp only [resume,ite_eq_left denied]; exact stored
    · have included : RetryKey.ack binding nonce publication ∈ pendingRetryKeys s := by
        have contains : (pendingRetryKeys s).contains (.ack binding nonce publication) = true := by
          cases found : (pendingRetryKeys s).contains (.ack binding nonce publication) <;> simp_all
        exact List.contains_iff_mem.mp contains
      obtain ⟨previous,found,waiting,identity⟩ := waiting_ack s binding nonce publication ((pending_key_exact s _).mp included).1
      have same : previous = retry := Option.some.inj (found.symm.trans stored)
      subst previous
      rw [flying] at waiting
      cases waiting
  | drain binding nonce => simp only [resume]; split <;> exact stored
  | delivery binding nonce origin => simp only [resume]; split <;> exact stored
  | copy binding nonce origin => simp only [resume]; split <;> exact stored
end LakeportSession.Supervisor.Driver
