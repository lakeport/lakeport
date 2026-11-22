import LakeportSession.Supervisor.DriverCopyKeepCore
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
theorem start_ack_copy_kept_under_view (s : State) (pub : Publication) (remount : Option Token) :
    CopyKeptUnderView s (startAck s pub remount).state := by
  have safe := publish_copy_kept_under_view s (ackCore s.core pub) 0
  simp only [startAck]
  repeat' first
    | exact safe
    | exact denied_copy_kept_under_view s _
    | exact unchanged_copy_kept_under_view s
    | split
    | dsimp only

theorem retry_ack_copy_kept_under_view (s : State) : CopyKeptUnderView s (retryAck s).state := by
  cases stored : s.retries.ack with
  | none => simp only [retryAck,stored]; exact denied_copy_kept_under_view s .wrongPhase
  | some previous =>
    have safe := publish_copy_kept_under_view s (ackCore s.core previous.publication) 0
    simp only [retryAck,stored]
    repeat' first | exact safe | exact denied_copy_kept_under_view s _ | split | dsimp only

theorem drain_copy_kept_under_view (s : State) : CopyKeptUnderView s (startDrain s).state := by
  have safe := publish_copy_kept_under_view s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant)) 0
  simp only [startDrain]
  repeat' first | exact safe | exact denied_copy_kept_under_view s _ | exact unchanged_copy_kept_under_view s | split | dsimp only

theorem remount_failure_copy_kept_under_view (s : State) (token : Token) (failure : RemountFailure) :
    CopyKeptUnderView s (firstRemountFailure s token failure).state := by
  have safe := publish_copy_kept_under_view s (fault s.core) 0
  simp only [firstRemountFailure]
  repeat' first
    | exact safe
    | exact denied_copy_kept_under_view s _
    | exact unchanged_copy_kept_under_view s
    | split
    | dsimp only



theorem delivery_copy_kept_under_view (s : State) (origin : OriginId) : CopyKeptUnderView s (startDelivery s origin).state := by
  have safe := publish_copy_kept_under_view s (deliveryCore s.core origin) 0
  simp only [startDelivery]
  repeat' first | exact safe | exact denied_copy_kept_under_view s _ | exact unchanged_copy_kept_under_view s | split | dsimp only

theorem reject_copy_kept_under_view (s : State) (token : Token) : CopyKeptUnderView s (rejectCall s token).state := by
  have safe := publish_copy_kept_under_view s (Supervisor.prepare s.core (.rejected token)) 0
  simp only [rejectCall]
  repeat' first | exact safe | exact denied_copy_kept_under_view s _ | exact unchanged_copy_kept_under_view s | split | dsimp only

theorem accept_copy_kept_under_view (s : State) (reply : Accepted) : CopyKeptUnderView s (acceptCall s reply).state := by
  have safe := publish_copy_kept_under_view s (acceptCore s.core reply) 0
  simp only [acceptCall]
  repeat' first | exact safe | exact denied_copy_kept_under_view s _ | exact unchanged_copy_kept_under_view s | split | dsimp only
end LakeportSession.Supervisor.Driver
