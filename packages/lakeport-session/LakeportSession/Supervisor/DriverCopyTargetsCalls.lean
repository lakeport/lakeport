import LakeportSession.Supervisor.DriverCopyTargetsControls
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
theorem copy_live_start_ack (s : State) (pub : Publication) (remount : Option Token) (support : CopyTargetSupport s) (old : CopyTargetsLive s.core) :
    CopyTargetsLive (startAck s pub remount).state.core := by
  have safe := publish_copy_targets_live s (ackCore s.core pub) 0 old (copy_authority_plan_ack_core s support pub)
  simp only [startAck]
  repeat' first | exact old | exact safe | split | dsimp only

theorem copy_live_drain (s : State)  (support : CopyTargetSupport s) (old : CopyTargetsLive s.core) :
    CopyTargetsLive (startDrain s).state.core := by
  have safe := publish_copy_targets_live s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant)) 0 old (copy_authority_plan_prepare s support _)
  simp only [startDrain]
  repeat' first | exact old | exact safe | split | dsimp only

theorem copy_live_delivery (s : State) (id : OriginId) (support : CopyTargetSupport s) (old : CopyTargetsLive s.core) :
    CopyTargetsLive (startDelivery s id).state.core := by
  have safe := publish_copy_targets_live s (deliveryCore s.core id) 0 old (copy_authority_plan_delivery_core s support id)
  simp only [startDelivery]
  repeat' first | exact old | exact safe | split | dsimp only

theorem copy_live_copy (s : State) (id : OriginId) (support : CopyTargetSupport s) (old : CopyTargetsLive s.core) :
    CopyTargetsLive (startCopy s id).state.core := by
  have safe := publish_copy_targets_live s (requestCopy s.core id) 0 old (copy_authority_plan_request s support id)
  simp only [startCopy]
  repeat' first | exact old | exact safe | split | dsimp only

theorem copy_live_reject (s : State) (token : Token) (support : CopyTargetSupport s) (old : CopyTargetsLive s.core) :
    CopyTargetsLive (rejectCall s token).state.core := by
  have safe := publish_copy_targets_live s (Supervisor.prepare s.core (.rejected token)) 0 old (copy_authority_plan_prepare s support _)
  simp only [rejectCall]
  repeat' first | exact old | exact safe | split | dsimp only

theorem copy_live_fail_copy (s : State) (token : Token) (support : CopyTargetSupport s) (old : CopyTargetsLive s.core) :
    CopyTargetsLive (failCopy s token).state.core := by
  have safe := publish_copy_targets_live s (Supervisor.prepare s.core (.copyFailed token)) 0 old (copy_authority_plan_prepare s support _)
  simp only [failCopy]
  repeat' first | exact old | exact safe | split | dsimp only

theorem copy_live_accept (s : State) (reply : Accepted) (support : CopyTargetSupport s) (old : CopyTargetsLive s.core) :
    CopyTargetsLive (acceptCall s reply).state.core := by
  have safe := publish_copy_targets_live s (acceptCore s.core reply) 0 old (copy_authority_plan_accept_core s support reply)
  simp only [acceptCall]
  repeat' first | exact old | exact safe | split | dsimp only

theorem copy_live_remount_failure (s : State) (token : Token) (failure : RemountFailure) (old : CopyTargetsLive s.core) :
    CopyTargetsLive (firstRemountFailure s token failure).state.core := by
  have safe := publish_copy_targets_live s (fault s.core) 0 old (copy_authority_plan_fault s.core)
  simp only [firstRemountFailure]
  repeat' first | exact old | exact safe | split | dsimp only

theorem copy_live_retry_ack (s : State) (support : CopyTargetSupport s) (old : CopyTargetsLive s.core) :
    CopyTargetsLive (retryAck s).state.core := by
  cases stored : s.retries.ack with
  | none => simp only [retryAck,stored]; exact old
  | some previous =>
    have safe := publish_copy_targets_live s (ackCore s.core previous.publication) 0 old (copy_authority_plan_ack_core s support _)
    simp only [retryAck,stored]
    repeat' first | exact old | exact safe | split | dsimp only

theorem copy_live_resume (s : State) (key : RetryKey) (old : CopyTargetsLive s.core) :
    CopyTargetsLive (resume s key).state.core := by
  simp only [resume]
  repeat' first | exact old | split | dsimp only
end LakeportSession.Supervisor.Driver
