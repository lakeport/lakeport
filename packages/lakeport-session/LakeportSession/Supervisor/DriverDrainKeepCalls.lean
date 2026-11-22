import LakeportSession.Supervisor.DriverDrainKeepCore
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
theorem start_ack_drain_kept_under_view (s : State) (pub : Publication) (remount : Option Token) :
    DrainKeptUnderView s (startAck s pub remount).state := by
  have safe := publish_drain_kept_under_view s (ackCore s.core pub) 0
  simp only [startAck]
  repeat' first
    | exact safe
    | exact denied_drain_kept_under_view s _
    | exact unchanged_drain_kept_under_view s
    | split
    | dsimp only

theorem retry_ack_drain_kept_under_view (s : State) : DrainKeptUnderView s (retryAck s).state := by
  cases stored : s.retries.ack with
  | none => simp only [retryAck,stored]; exact denied_drain_kept_under_view s .wrongPhase
  | some previous =>
    have safe := publish_drain_kept_under_view s (ackCore s.core previous.publication) 0
    simp only [retryAck,stored]
    repeat' first | exact safe | exact denied_drain_kept_under_view s _ | split | dsimp only

theorem delivery_drain_kept_under_view (s : State) (id : OriginId) :
    DrainKeptUnderView s (startDelivery s id).state := by
  have safe := publish_drain_kept_under_view s (deliveryCore s.core id) 0
  simp only [startDelivery]
  repeat' first
    | exact safe
    | exact denied_drain_kept_under_view s _
    | exact unchanged_drain_kept_under_view s
    | split
    | dsimp only

theorem copy_drain_kept_under_view (s : State) (id : OriginId) :
    DrainKeptUnderView s (startCopy s id).state := by
  have safe := publish_drain_kept_under_view s (requestCopy s.core id) 0
  simp only [startCopy]
  repeat' first
    | exact safe
    | exact denied_drain_kept_under_view s _
    | exact unchanged_drain_kept_under_view s
    | split
    | dsimp only

theorem fail_copy_drain_kept_under_view (s : State) (token : Token) :
    DrainKeptUnderView s (failCopy s token).state := by
  have safe := publish_drain_kept_under_view s (Supervisor.prepare s.core (.copyFailed token)) 0
  simp only [failCopy]
  repeat' first
    | exact safe
    | exact denied_drain_kept_under_view s _
    | exact unchanged_drain_kept_under_view s
    | split
    | dsimp only

theorem remount_failure_drain_kept_under_view (s : State) (token : Token) (failure : RemountFailure) :
    DrainKeptUnderView s (firstRemountFailure s token failure).state := by
  have safe := publish_drain_kept_under_view s (fault s.core) 0
  simp only [firstRemountFailure]
  repeat' first
    | exact safe
    | exact denied_drain_kept_under_view s _
    | exact unchanged_drain_kept_under_view s
    | split
    | dsimp only

end LakeportSession.Supervisor.Driver
