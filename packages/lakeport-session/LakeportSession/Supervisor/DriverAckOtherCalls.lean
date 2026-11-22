import LakeportSession.Supervisor.DriverAckRetryInheritance
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem ack_inherited_after_frame (before middle after : State) (old : AckInherited before middle)
    (same : after.retries.ack = middle.retries.ack) : AckInherited before after :=
  ack_inherited_trans before middle after old (ack_inherited_frame middle after same)

theorem drain_ack_inherited (s : State)  : AckInherited s (startDrain s).state := by
  have published := publish_ack_inherited s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant)) 0
  simp only [startDrain]
  repeat' first
    | exact published
    | (solve | exact ack_inherited_frame s _ rfl)
    | (solve | refine ack_inherited_after_frame s (publish s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant)) 0).state _ published ?_; rfl)
    | split
    | dsimp only

theorem delivery_ack_inherited (s : State) (id : OriginId) : AckInherited s (startDelivery s id).state := by
  have published := publish_ack_inherited s (deliveryCore s.core id) 0
  simp only [startDelivery]
  repeat' first
    | exact published
    | (solve | exact ack_inherited_frame s _ rfl)
    | (solve | refine ack_inherited_after_frame s (publish s (deliveryCore s.core id) 0).state _ published ?_; rfl)
    | split
    | dsimp only

theorem copy_ack_inherited (s : State) (id : OriginId) : AckInherited s (startCopy s id).state := by
  have published := publish_ack_inherited s (requestCopy s.core id) 0
  simp only [startCopy]
  repeat' first
    | exact published
    | (solve | exact ack_inherited_frame s _ rfl)
    | (solve | refine ack_inherited_after_frame s (publish s (requestCopy s.core id) 0).state _ published ?_; rfl)
    | split
    | dsimp only

theorem accept_ack_inherited (s : State) (reply : Accepted) : AckInherited s (acceptCall s reply).state := by
  have published := publish_ack_inherited s (acceptCore s.core reply) 0
  simp only [acceptCall]
  repeat' first
    | exact published
    | (solve | exact ack_inherited_frame s _ rfl)
    | (solve | refine ack_inherited_after_frame s (publish s (acceptCore s.core reply) 0).state _ published ?_; rfl)
    | split
    | dsimp only

theorem fail_copy_ack_inherited (s : State) (token : Token) : AckInherited s (failCopy s token).state := by
  have published := publish_ack_inherited s (Supervisor.prepare s.core (.copyFailed token)) 0
  simp only [failCopy]
  repeat' first
    | exact published
    | (solve | exact ack_inherited_frame s _ rfl)
    | (solve | refine ack_inherited_after_frame s (publish s (Supervisor.prepare s.core (.copyFailed token)) 0).state _ published ?_; rfl)
    | split
    | dsimp only

theorem remount_failure_ack_inherited (s : State) (token : Token) (failure : RemountFailure) : AckInherited s (firstRemountFailure s token failure).state := by
  have published := publish_ack_inherited s (fault s.core) 0
  simp only [firstRemountFailure]
  repeat' first
    | exact published
    | (solve | exact ack_inherited_frame s _ rfl)
    | (solve | refine ack_inherited_after_frame s (publish s (fault s.core) 0).state _ published ?_; rfl)
    | split
    | dsimp only

end LakeportSession.Supervisor.Driver
