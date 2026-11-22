import LakeportSession.Supervisor.DriverCopyOriginsPlans
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
theorem copy_origin_start_ack (s : State) (pub : Publication) (remount : Option Token) :
    CopyResultOrigin s (startAck s pub remount) := by
  have safe := publish_copy_origin s (ackCore s.core pub) 0 (copy_origin_ack_core s.core pub)
  simp only [startAck]
  repeat' first | exact safe | exact denied_copy_origin s _ | exact unchanged_copy_origin s | split | dsimp only

theorem copy_origin_drain (s : State)  :
    CopyResultOrigin s (startDrain s) := by
  have safe := publish_copy_origin s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant)) 0 (copy_origin_prepare s.core _)
  simp only [startDrain]
  repeat' first | exact safe | exact denied_copy_origin s _ | exact unchanged_copy_origin s | split | dsimp only

theorem copy_origin_delivery (s : State) (id : OriginId) :
    CopyResultOrigin s (startDelivery s id) := by
  have safe := publish_copy_origin s (deliveryCore s.core id) 0 (copy_origin_delivery_core s.core id)
  simp only [startDelivery]
  repeat' first | exact safe | exact denied_copy_origin s _ | exact unchanged_copy_origin s | split | dsimp only

theorem copy_origin_copy (s : State) (id : OriginId) :
    CopyResultOrigin s (startCopy s id) := by
  have safe := publish_copy_origin s (requestCopy s.core id) 0 (copy_origin_request s.core id)
  simp only [startCopy]
  repeat' first | exact safe | exact denied_copy_origin s _ | exact unchanged_copy_origin s | split | dsimp only

theorem copy_origin_reject (s : State) (token : Token) :
    CopyResultOrigin s (rejectCall s token) := by
  have safe := publish_copy_origin s (Supervisor.prepare s.core (.rejected token)) 0 (copy_origin_prepare s.core _)
  simp only [rejectCall]
  repeat' first | exact safe | exact denied_copy_origin s _ | exact unchanged_copy_origin s | split | dsimp only

theorem copy_origin_fail_copy (s : State) (token : Token) :
    CopyResultOrigin s (failCopy s token) := by
  have safe := publish_copy_origin s (Supervisor.prepare s.core (.copyFailed token)) 0 (copy_origin_prepare s.core _)
  simp only [failCopy]
  repeat' first | exact safe | exact denied_copy_origin s _ | exact unchanged_copy_origin s | split | dsimp only

theorem copy_origin_accept (s : State) (reply : Accepted) :
    CopyResultOrigin s (acceptCall s reply) := by
  have safe := publish_copy_origin s (acceptCore s.core reply) 0 (copy_origin_accept_core s.core reply)
  simp only [acceptCall]
  repeat' first | exact safe | exact denied_copy_origin s _ | exact unchanged_copy_origin s | split | dsimp only

theorem copy_origin_remount_failure (s : State) (token : Token) (failure : RemountFailure) :
    CopyResultOrigin s (firstRemountFailure s token failure) := by
  have safe := publish_copy_origin s (fault s.core) 0 (copy_origin_fault s.core)
  simp only [firstRemountFailure]
  repeat' first | exact safe | exact denied_copy_origin s _ | exact unchanged_copy_origin s | split | dsimp only

theorem copy_origin_retry_ack (s : State) : CopyResultOrigin s (retryAck s) := by
  cases stored : s.retries.ack with
  | none => simp only [retryAck,stored]; exact denied_copy_origin s .wrongPhase
  | some previous =>
    have safe := publish_copy_origin s (ackCore s.core previous.publication) 0 (copy_origin_ack_core s.core _)
    simp only [retryAck,stored]
    repeat' first | exact safe | exact denied_copy_origin s _ | split | dsimp only

theorem copy_origin_resume (s : State) (key : RetryKey) : CopyResultOrigin s (resume s key) := by
  simp only [resume]
  repeat' first | exact denied_copy_origin s _ | exact unchanged_copy_origin s | split | dsimp only
end LakeportSession.Supervisor.Driver
