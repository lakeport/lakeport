import LakeportSession.Supervisor.DriverMintPublication
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem start_ack_healthy (s : State) (pub : Publication) (remount : Option Token) : Healthy s (startAck s pub remount) := by
  have safe := publish_health s (ackCore s.core pub) 0 (health_ack s.core pub)
  simp only [startAck]
  repeat' first | exact safe | exact denied_health s _ | exact unchanged_health s | dsimp only | split

theorem retry_ack_healthy (s : State) : Healthy s (retryAck s) := by
  cases hp : s.retries.ack with
  | none => simp only [retryAck, hp]; exact denied_health s .wrongPhase
  | some previous =>
    have safe := publish_health s (ackCore s.core previous.publication) 0 (health_ack s.core previous.publication)
    simp only [retryAck, hp]
    repeat' first | exact safe | exact denied_health s _ | dsimp only | split

theorem drain_healthy (s : State) : Healthy s (startDrain s) := by
  have safe := publish_health s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant)) 0 (health_prepare s.core (.drainObserver s.core.binding s.profile.observerGrant))
  simp only [startDrain]
  repeat' first | exact safe | exact denied_health s _ | exact unchanged_health s | dsimp only | split

theorem delivery_healthy (s : State) (id : OriginId) : Healthy s (startDelivery s id) := by
  have safe := publish_health s (deliveryCore s.core id) 0 (health_delivery s.core id)
  simp only [startDelivery]
  repeat' first | exact safe | exact denied_health s _ | exact unchanged_health s | dsimp only | split

theorem copy_healthy (s : State) (id : OriginId) : Healthy s (startCopy s id) := by
  have safe := publish_health s (requestCopy s.core id) 0 (health_prepare s.core (.requestCopy id))
  simp only [startCopy]
  repeat' first | exact safe | exact denied_health s _ | exact unchanged_health s | dsimp only | split

theorem reject_healthy (s : State) (token : Token) : Healthy s (rejectCall s token) := by
  have safe := publish_health s (Supervisor.prepare s.core (.rejected token)) 0 (health_prepare s.core (.rejected token))
  simp only [rejectCall]
  repeat' first | exact safe | exact denied_health s _ | exact unchanged_health s | dsimp only | split

theorem fail_copy_healthy (s : State) (token : Token) : Healthy s (failCopy s token) := by
  have safe := publish_health s (Supervisor.prepare s.core (.copyFailed token)) 0 (health_prepare s.core (.copyFailed token))
  simp only [failCopy]
  repeat' first | exact safe | exact denied_health s _ | exact unchanged_health s | dsimp only | split

theorem accept_healthy (s : State) (reply : Accepted) : Healthy s (acceptCall s reply) := by
  have safe := publish_health s (acceptCore s.core reply) 0 (health_accept_core s.core reply)
  simp only [acceptCall]
  repeat' first | exact safe | exact denied_health s _ | exact unchanged_health s | dsimp only | split

theorem resume_healthy (s : State) (key : RetryKey) : Healthy s (resume s key) := by
  simp only [resume]
  repeat' first | exact denied_health s _ | exact unchanged_health s | dsimp only | split

theorem remount_failure_healthy (s : State) (token : Token) (failure : RemountFailure) : Healthy s (firstRemountFailure s token failure) := by
  have safe := publish_health s (fault s.core) 0 (health_fault s.core)
  simp only [firstRemountFailure]
  repeat' first | exact safe | exact denied_health s _ | exact unchanged_health s | dsimp only | split

end LakeportSession.Supervisor.Driver
