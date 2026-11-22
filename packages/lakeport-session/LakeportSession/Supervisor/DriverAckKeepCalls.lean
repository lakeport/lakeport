import LakeportSession.Supervisor.DriverAckKeepCore
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
theorem start_ack_kept_under_view (s : State) (pub : Publication) (remount : Option Token) :
    AckKeptUnderView s (startAck s pub remount).state := by
  intro retry stored binding live awaited
  exact start_ack_record_kept s pub remount retry stored

theorem drain_ack_kept_under_view (s : State)  :
    AckKeptUnderView s (startDrain s).state := by
  have safe := publish_ack_kept_under_view s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant)) 0
  simp only [startDrain]
  repeat' first
    | exact safe
    | exact denied_ack_kept_under_view s _
    | exact unchanged_ack_kept_under_view s
    | split
    | dsimp only

theorem delivery_ack_kept_under_view (s : State) (id : OriginId) :
    AckKeptUnderView s (startDelivery s id).state := by
  have safe := publish_ack_kept_under_view s (deliveryCore s.core id) 0
  simp only [startDelivery]
  repeat' first
    | exact safe
    | exact denied_ack_kept_under_view s _
    | exact unchanged_ack_kept_under_view s
    | split
    | dsimp only

theorem copy_ack_kept_under_view (s : State) (id : OriginId) :
    AckKeptUnderView s (startCopy s id).state := by
  have safe := publish_ack_kept_under_view s (requestCopy s.core id) 0
  simp only [startCopy]
  repeat' first
    | exact safe
    | exact denied_ack_kept_under_view s _
    | exact unchanged_ack_kept_under_view s
    | split
    | dsimp only

theorem fail_copy_ack_kept_under_view (s : State) (token : Token) :
    AckKeptUnderView s (failCopy s token).state := by
  have safe := publish_ack_kept_under_view s (Supervisor.prepare s.core (.copyFailed token)) 0
  simp only [failCopy]
  repeat' first
    | exact safe
    | exact denied_ack_kept_under_view s _
    | exact unchanged_ack_kept_under_view s
    | split
    | dsimp only

theorem accept_ack_kept_under_view (s : State) (reply : Accepted) :
    AckKeptUnderView s (acceptCall s reply).state := by
  have safe := publish_ack_kept_under_view s (acceptCore s.core reply) 0
  simp only [acceptCall]
  repeat' first
    | exact safe
    | exact denied_ack_kept_under_view s _
    | exact unchanged_ack_kept_under_view s
    | split
    | dsimp only

theorem remount_failure_ack_kept_under_view (s : State) (token : Token) (failure : RemountFailure) :
    AckKeptUnderView s (firstRemountFailure s token failure).state := by
  have safe := publish_ack_kept_under_view s (fault s.core) 0
  simp only [firstRemountFailure]
  repeat' first
    | exact safe
    | exact denied_ack_kept_under_view s _
    | exact unchanged_ack_kept_under_view s
    | split
    | dsimp only

end LakeportSession.Supervisor.Driver
