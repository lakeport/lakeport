import LakeportSession.Supervisor.DriverAckRejectionDelta
import LakeportSession.Supervisor.DriverResume
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

def AckResumed (s : State) (key : RetryKey) (retry : AckRetry) : Prop :=
  ∃ previous, s.retries.ack = some previous ∧ previous.status = .waiting ∧ previous.key = key ∧
    key ∈ pendingRetryKeys s ∧ retry = {previous with status := .ready}

theorem resumed_ack_record_delta (s : State) (key : RetryKey) (retry : AckRetry)
    (retained : (resume s key).state.retries.ack = some retry) :
    s.retries.ack = some retry ∨ AckResumed s key retry := by
  simp only [resume] at retained
  split at retained
  · exact Or.inl retained
  · rename_i admitted
    have member : key ∈ pendingRetryKeys s := by
      cases checked : (pendingRetryKeys s).contains key <;> simp_all
    cases key with
    | ack binding nonce pub =>
      obtain ⟨previous,stored,waiting,sameKey⟩ := waiting_ack s binding nonce pub ((pending_key_exact s _).mp member).1
      simp only [stored,Option.map_some,Option.some.injEq] at retained
      subst retry
      exact Or.inr ⟨previous,stored,waiting,sameKey,member,rfl⟩
    | drain binding nonce => exact Or.inl retained
    | delivery binding nonce origin => exact Or.inl retained
    | copy binding nonce origin => exact Or.inl retained
end LakeportSession.Supervisor.Driver
