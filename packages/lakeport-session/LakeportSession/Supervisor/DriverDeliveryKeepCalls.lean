import LakeportSession.Supervisor.DriverDeliveryKeepCore
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
theorem start_ack_delivery_kept_under_view (s : State) (pub : Publication) (remount : Option Token) :
    DeliveryKeptUnderView s (startAck s pub remount).state := by
  have safe := publish_delivery_kept_under_view s (ackCore s.core pub) 0
  simp only [startAck]
  repeat' first
    | exact safe
    | exact denied_delivery_kept_under_view s _
    | exact unchanged_delivery_kept_under_view s
    | split
    | dsimp only

theorem retry_ack_delivery_kept_under_view (s : State) : DeliveryKeptUnderView s (retryAck s).state := by
  cases stored : s.retries.ack with
  | none => simp only [retryAck,stored]; exact denied_delivery_kept_under_view s .wrongPhase
  | some previous =>
    have safe := publish_delivery_kept_under_view s (ackCore s.core previous.publication) 0
    simp only [retryAck,stored]
    repeat' first | exact safe | exact denied_delivery_kept_under_view s _ | split | dsimp only

theorem drain_delivery_kept_under_view (s : State) : DeliveryKeptUnderView s (startDrain s).state := by
  have safe := publish_delivery_kept_under_view s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant)) 0
  simp only [startDrain]
  repeat' first | exact safe | exact denied_delivery_kept_under_view s _ | exact unchanged_delivery_kept_under_view s | split | dsimp only

theorem copy_delivery_kept_under_view (s : State) (id : OriginId) :
    DeliveryKeptUnderView s (startCopy s id).state := by
  have safe := publish_delivery_kept_under_view s (requestCopy s.core id) 0
  simp only [startCopy]
  repeat' first
    | exact safe
    | exact denied_delivery_kept_under_view s _
    | exact unchanged_delivery_kept_under_view s
    | split
    | dsimp only

theorem fail_copy_delivery_kept_under_view (s : State) (token : Token) :
    DeliveryKeptUnderView s (failCopy s token).state := by
  have safe := publish_delivery_kept_under_view s (Supervisor.prepare s.core (.copyFailed token)) 0
  simp only [failCopy]
  repeat' first
    | exact safe
    | exact denied_delivery_kept_under_view s _
    | exact unchanged_delivery_kept_under_view s
    | split
    | dsimp only

theorem remount_failure_delivery_kept_under_view (s : State) (token : Token) (failure : RemountFailure) :
    DeliveryKeptUnderView s (firstRemountFailure s token failure).state := by
  have safe := publish_delivery_kept_under_view s (fault s.core) 0
  simp only [firstRemountFailure]
  repeat' first
    | exact safe
    | exact denied_delivery_kept_under_view s _
    | exact unchanged_delivery_kept_under_view s
    | split
    | dsimp only

end LakeportSession.Supervisor.Driver
