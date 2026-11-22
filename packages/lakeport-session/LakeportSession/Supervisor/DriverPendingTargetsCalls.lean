import LakeportSession.Supervisor.DriverPendingTargetsControls
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
theorem pending_live_start_ack (s : State) (pub : Publication) (remount : Option Token) (old : PendingTargetsLive s.core) :
    PendingTargetsLive (startAck s pub remount).state.core := by
  have safe := publish_pending_targets_live s (ackCore s.core pub) 0 old (pending_plan_ack_core s.core pub)
  simp only [startAck]
  repeat' first | exact old | exact safe | split | dsimp only

theorem pending_live_drain (s : State)  (old : PendingTargetsLive s.core) :
    PendingTargetsLive (startDrain s).state.core := by
  have safe := publish_pending_targets_live s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant)) 0 old (pending_plan_prepare s.core _)
  simp only [startDrain]
  repeat' first | exact old | exact safe | split | dsimp only

theorem pending_live_delivery (s : State) (id : OriginId) (old : PendingTargetsLive s.core) :
    PendingTargetsLive (startDelivery s id).state.core := by
  have safe := publish_pending_targets_live s (deliveryCore s.core id) 0 old (pending_plan_delivery_core s.core id)
  simp only [startDelivery]
  repeat' first | exact old | exact safe | split | dsimp only

theorem pending_live_copy (s : State) (id : OriginId) (old : PendingTargetsLive s.core) :
    PendingTargetsLive (startCopy s id).state.core := by
  have safe := publish_pending_targets_live s (requestCopy s.core id) 0 old (pending_plan_copy_request s.core id)
  simp only [startCopy]
  repeat' first | exact old | exact safe | split | dsimp only

theorem pending_live_reject (s : State) (token : Token) (old : PendingTargetsLive s.core) :
    PendingTargetsLive (rejectCall s token).state.core := by
  have safe := publish_pending_targets_live s (Supervisor.prepare s.core (.rejected token)) 0 old (pending_plan_prepare s.core _)
  simp only [rejectCall]
  repeat' first | exact old | exact safe | split | dsimp only

theorem pending_live_fail_copy (s : State) (token : Token) (old : PendingTargetsLive s.core) :
    PendingTargetsLive (failCopy s token).state.core := by
  have safe := publish_pending_targets_live s (Supervisor.prepare s.core (.copyFailed token)) 0 old (pending_plan_prepare s.core _)
  simp only [failCopy]
  repeat' first | exact old | exact safe | split | dsimp only

theorem pending_live_accept (s : State) (reply : Accepted) (old : PendingTargetsLive s.core) :
    PendingTargetsLive (acceptCall s reply).state.core := by
  have safe := publish_pending_targets_live s (acceptCore s.core reply) 0 old (pending_plan_accept_core s.core reply)
  simp only [acceptCall]
  repeat' first | exact old | exact safe | split | dsimp only

theorem pending_live_remount_failure (s : State) (token : Token) (failure : RemountFailure) (old : PendingTargetsLive s.core) :
    PendingTargetsLive (firstRemountFailure s token failure).state.core := by
  have safe := publish_pending_targets_live s (fault s.core) 0 old (pending_plan_fault s.core)
  simp only [firstRemountFailure]
  repeat' first | exact old | exact safe | split | dsimp only

theorem pending_live_retry_ack (s : State) (old : PendingTargetsLive s.core) :
    PendingTargetsLive (retryAck s).state.core := by
  cases stored : s.retries.ack with
  | none => simp only [retryAck,stored]; exact old
  | some previous =>
    have safe := publish_pending_targets_live s (ackCore s.core previous.publication) 0 old (pending_plan_ack_core s.core _)
    simp only [retryAck,stored]
    repeat' first | exact old | exact safe | split | dsimp only

theorem pending_live_resume (s : State) (key : RetryKey) (old : PendingTargetsLive s.core) :
    PendingTargetsLive (resume s key).state.core := by
  simp only [resume]
  repeat' first | exact old | split | dsimp only
end LakeportSession.Supervisor.Driver
