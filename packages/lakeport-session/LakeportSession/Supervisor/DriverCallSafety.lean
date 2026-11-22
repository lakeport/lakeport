import LakeportSession.Supervisor.DriverPublication
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem start_ack_safe (s : State) (pub : Publication) (remount : Option Token) : Safe s (startAck s pub remount) := by
  have safe := publish_safe s (ackCore s.core pub) 0
  simp only [startAck]
  repeat' first | exact safe | exact denied_safe s .stale | exact unchanged_safe s | dsimp only | split

theorem retry_ack_safe (s : State) : Safe s (retryAck s) := by
  cases hp : s.retries.ack with
  | none => simp only [retryAck, hp]; exact denied_safe s .wrongPhase
  | some previous =>
    have safe := publish_safe s (ackCore s.core previous.publication) 0
    simp only [retryAck, hp]
    repeat' first | exact safe | exact denied_safe s .stale | dsimp only | split

theorem drain_safe (s : State) : Safe s (startDrain s) := by
  have safe := publish_safe s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant)) 0
  simp only [startDrain]
  repeat' first | exact safe | exact denied_safe s .stale | exact unchanged_safe s | dsimp only | split

theorem delivery_safe (s : State) (id : OriginId) : Safe s (startDelivery s id) := by
  have safe := publish_safe s (deliveryCore s.core id) 0
  simp only [startDelivery]
  repeat' first | exact safe | exact denied_safe s .stale | exact unchanged_safe s | dsimp only | split

theorem copy_safe (s : State) (id : OriginId) : Safe s (startCopy s id) := by
  have safe := publish_safe s (requestCopy s.core id) 0
  simp only [startCopy]
  repeat' first | exact safe | exact denied_safe s .stale | exact unchanged_safe s | dsimp only | split

theorem reject_safe (s : State) (token : Token) : Safe s (rejectCall s token) := by
  have safe := publish_safe s (Supervisor.prepare s.core (.rejected token)) 0
  simp only [rejectCall]
  repeat' first | exact safe | exact denied_safe s .stale | exact unchanged_safe s | dsimp only | split

theorem fail_copy_safe (s : State) (token : Token) : Safe s (failCopy s token) := by
  have safe := publish_safe s (Supervisor.prepare s.core (.copyFailed token)) 0
  simp only [failCopy]
  repeat' first | exact safe | exact denied_safe s .stale | exact unchanged_safe s | dsimp only | split

theorem accept_safe (s : State) (reply : Accepted) : Safe s (acceptCall s reply) := by
  have safe := publish_safe s (acceptCore s.core reply) 0
  simp only [acceptCall]
  repeat' first | exact safe | exact denied_safe s .stale | exact unchanged_safe s | dsimp only | split

theorem resume_safe (s : State) (key : RetryKey) : Safe s (resume s key) := by
  simp only [resume]
  repeat' first | exact denied_safe s .stale | exact unchanged_safe s | dsimp only | split

theorem remount_failure_safe (s : State) (token : Token) (failure : RemountFailure) : Safe s (firstRemountFailure s token failure) := by
  have safe := publish_safe s (fault s.core) 0
  simp only [firstRemountFailure]
  repeat' first | exact safe | exact denied_safe s .stale | exact unchanged_safe s | dsimp only | split

end LakeportSession.Supervisor.Driver
