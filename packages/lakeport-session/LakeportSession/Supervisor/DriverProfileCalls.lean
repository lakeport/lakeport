import LakeportSession.Supervisor.DriverProfileFlow
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem start_ack_profile (s : State) (pub : Publication) (remount : Option Token) (healthy : ProfileHealthy s) :
    ProfileHealthy (startAck s pub remount).state := by
  have safe := publish_profile s (ackCore s.core pub) 0 healthy (stable_compatible s _ healthy (stable_ack s.core pub))
  simp only [startAck]
  repeat' first | exact healthy | exact safe | exact profile_retry_leg_update _ _ _ safe | split | dsimp only

theorem retry_ack_profile (s : State) (healthy : ProfileHealthy s) : ProfileHealthy (retryAck s).state := by
  cases hp : s.retries.ack with
  | none => simp only [retryAck,hp]; exact healthy
  | some previous =>
    have safe := publish_profile s (ackCore s.core previous.publication) 0 healthy (stable_compatible s _ healthy (stable_ack s.core previous.publication))
    simp only [retryAck,hp]
    repeat' first | exact healthy | exact safe | exact profile_retry_update _ _ safe | split | dsimp only

theorem drain_profile (s : State) (healthy : ProfileHealthy s) : ProfileHealthy (startDrain s).state := by
  let proposal := Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant)
  have stable : StableProfileFields s.core proposal.state := stable_drain s.core s.core.binding s.profile.observerGrant
  have safe := publish_profile s proposal 0 healthy (stable_compatible s _ healthy stable)
  have profile := publish_profile_binding s proposal 0 stable.1
  have bound : s.drainsLeft - 1 ≤ (publish s proposal).state.profile.maxDrainChain := by
    rw [profile]
    exact Nat.le_trans (Nat.sub_le _ _) healthy.drainBound
  simp only [startDrain]
  repeat' first | exact healthy | exact safe | exact profile_retry_drain_update _ _ _ safe bound | split | dsimp only

theorem delivery_profile (s : State) (id : OriginId) (healthy : ProfileHealthy s) :
    ProfileHealthy (startDelivery s id).state := by
  have safe := publish_profile s (deliveryCore s.core id) 0 healthy (stable_compatible s _ healthy (stable_delivery s.core id))
  simp only [startDelivery]
  repeat' first | exact healthy | exact safe | exact profile_retry_update _ _ safe | split | dsimp only

theorem copy_profile (s : State) (id : OriginId) (healthy : ProfileHealthy s) : ProfileHealthy (startCopy s id).state := by
  have safe := publish_profile s (requestCopy s.core id) 0 healthy (stable_compatible s _ healthy (stable_copy_request s.core id))
  simp only [startCopy]
  repeat' first | exact healthy | exact safe | exact profile_retry_update _ _ safe | split | dsimp only

theorem rejected_profile (s : State) (token : Token) (healthy : ProfileHealthy s) : ProfileHealthy (rejectCall s token).state := by
  have safe := publish_profile s (Supervisor.prepare s.core (.rejected token)) 0 healthy (compatible_rejected s token healthy)
  simp only [rejectCall]
  repeat' first | exact safe | exact profile_retry_update _ _ safe | split | dsimp only

theorem copy_failure_profile (s : State) (token : Token) (healthy : ProfileHealthy s) : ProfileHealthy (failCopy s token).state := by
  have safe := publish_profile s (Supervisor.prepare s.core (.copyFailed token)) 0 healthy (stable_compatible s _ healthy (stable_copy_failure s.core token))
  simp only [failCopy]
  repeat' first | exact safe | exact profile_retry_update _ _ safe | split | dsimp only

theorem accepted_profile (s : State) (reply : Accepted) (healthy : ProfileHealthy s) : ProfileHealthy (acceptCall s reply).state := by
  have safe := publish_profile s (acceptCore s.core reply) 0 healthy (stable_compatible s _ healthy (stable_accept_core s.core reply))
  simp only [acceptCall]
  repeat' first | exact safe | exact profile_retry_update _ _ safe | split | dsimp only

theorem resume_profile (s : State) (key : RetryKey) (healthy : ProfileHealthy s) : ProfileHealthy (resume s key).state := by
  simp only [resume]
  repeat' first | exact healthy | exact profile_retry_update _ _ healthy | split | dsimp only

theorem remount_failure_profile (s : State) (token : Token) (failure : RemountFailure) (healthy : ProfileHealthy s) :
    ProfileHealthy (firstRemountFailure s token failure).state := by
  have safe := publish_profile s (fault s.core) 0 healthy (compatible_fault s healthy)
  simp only [firstRemountFailure]
  repeat' first | exact healthy | exact safe | exact profile_leg_update _ _ healthy | exact profile_leg_update _ _ safe | split | dsimp only
end LakeportSession.Supervisor.Driver
