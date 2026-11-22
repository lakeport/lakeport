import LakeportSession.Supervisor.DriverCopyFreePrepare
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

def CopyAbsent (result : Result) : Prop :=
  ∀ key : Copy, .copyPayload key ∉ result.directives

theorem denied_copy_absent (s : State) (error : Error) : CopyAbsent (denied s error) := by intro key member; cases member
theorem unchanged_copy_absent (s : State) : CopyAbsent (unchanged s) := by intro key member; cases member

theorem publish_copy_absent (s : State) (result : Supervisor.Result) (nonce : Nat) (free : CopyFree result) :
    CopyAbsent (publish s result nonce) := publish_copy_free s result nonce free
theorem start_ack_copy_absent (s : State) (pub : Publication) (remount : Option Token) : CopyAbsent (startAck s pub remount) := by
  have safe := publish_copy_absent s (ackCore s.core pub) 0 (copy_free_ack_core s.core _)
  simp only [startAck]
  repeat' first | exact safe | exact denied_copy_absent s .stale | exact unchanged_copy_absent s | dsimp only | split

theorem retry_ack_copy_absent (s : State) : CopyAbsent (retryAck s) := by
  cases hp : s.retries.ack with
  | none => simp only [retryAck, hp]; exact denied_copy_absent s .wrongPhase
  | some previous =>
    have safe := publish_copy_absent s (ackCore s.core previous.publication) 0 (copy_free_ack_core s.core _)
    simp only [retryAck, hp]
    repeat' first | exact safe | exact denied_copy_absent s .stale | dsimp only | split

theorem drain_copy_absent (s : State) : CopyAbsent (startDrain s) := by
  have safe := publish_copy_absent s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant)) 0 (by apply copy_free_prepare <;> intros <;> simp)
  simp only [startDrain]
  repeat' first | exact safe | exact denied_copy_absent s .stale | exact unchanged_copy_absent s | dsimp only | split

theorem delivery_copy_absent (s : State) (id : OriginId) : CopyAbsent (startDelivery s id) := by
  have safe := publish_copy_absent s (deliveryCore s.core id) 0 (copy_free_delivery_core s.core _)
  simp only [startDelivery]
  repeat' first | exact safe | exact denied_copy_absent s .stale | exact unchanged_copy_absent s | dsimp only | split

theorem reject_copy_absent (s : State) (token : Token) : CopyAbsent (rejectCall s token) := by
  have safe := publish_copy_absent s (Supervisor.prepare s.core (.rejected token)) 0 (by apply copy_free_prepare <;> intros <;> simp)
  simp only [rejectCall]
  repeat' first | exact safe | exact denied_copy_absent s .stale | exact unchanged_copy_absent s | dsimp only | split

theorem fail_copy_copy_absent (s : State) (token : Token) : CopyAbsent (failCopy s token) := by
  have safe := publish_copy_absent s (Supervisor.prepare s.core (.copyFailed token)) 0 (by apply copy_free_prepare <;> intros <;> simp)
  simp only [failCopy]
  repeat' first | exact safe | exact denied_copy_absent s .stale | exact unchanged_copy_absent s | dsimp only | split

theorem resume_copy_absent (s : State) (key : RetryKey) : CopyAbsent (resume s key) := by
  simp only [resume]
  repeat' first | exact denied_copy_absent s .stale | exact unchanged_copy_absent s | dsimp only | split

theorem remount_failure_copy_absent (s : State) (token : Token) (failure : RemountFailure) : CopyAbsent (firstRemountFailure s token failure) := by
  have safe := publish_copy_absent s (fault s.core) 0 (copy_free_fault s.core)
  simp only [firstRemountFailure]
  repeat' first | exact safe | exact denied_copy_absent s .stale | exact unchanged_copy_absent s | dsimp only | split

theorem accept_copy_absent (s : State) (reply : Accepted) : CopyAbsent (acceptCall s reply) := by
  have safe := publish_copy_absent s (acceptCore s.core reply) 0 (copy_free_accept_core s.core reply)
  simp only [acceptCall]
  repeat' first | exact safe | dsimp only | split
end LakeportSession.Supervisor.Driver
