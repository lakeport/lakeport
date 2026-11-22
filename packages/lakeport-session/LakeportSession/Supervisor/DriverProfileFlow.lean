import LakeportSession.Supervisor.DriverProfileSwitch
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem compatible_rejected (s : State) (token : Token) (healthy : ProfileHealthy s) :
    ProfileCompatible s (Supervisor.prepare s.core (.rejected token)).state := by
  simp only [Supervisor.prepare]
  repeat' first
    | exact compatible_frame s _ healthy rfl rfl rfl rfl
    | exact compatible_clear s _ healthy rfl rfl rfl | exact compatible_revert s _ healthy | split | dsimp only

theorem compatible_trapped (s : State) (token : Token) (failure : CallFailure) (healthy : ProfileHealthy s) :
    ProfileCompatible s (Supervisor.prepare s.core (.trapped token failure)).state := by
  simp only [Supervisor.prepare]
  repeat' first
    | exact compatible_frame s _ healthy rfl rfl rfl rfl | exact compatible_clear s _ healthy rfl rfl rfl
    | exact compatible_revert s _ healthy | exact compatible_fault s healthy | split | dsimp only

theorem profile_retry_update (s : State) (retries : Retries) (healthy : ProfileHealthy s) :
    ProfileHealthy {s with retries := retries} :=
  profile_healthy_frame s {s with retries := retries} healthy rfl rfl rfl rfl rfl rfl healthy.drainBound

theorem profile_leg_update (s : State) (leg : RemountLeg) (healthy : ProfileHealthy s) :
    ProfileHealthy {s with remountLeg := leg} :=
  profile_healthy_frame s {s with remountLeg := leg} healthy rfl rfl rfl rfl rfl rfl healthy.drainBound

theorem profile_retry_leg_update (s : State) (retries : Retries) (leg : RemountLeg) (healthy : ProfileHealthy s) :
    ProfileHealthy {s with retries := retries,remountLeg := leg} :=
  profile_healthy_frame s {s with retries := retries,remountLeg := leg} healthy rfl rfl rfl rfl rfl rfl healthy.drainBound

theorem profile_retry_drain_update (s : State) (retries : Retries) (budget : Nat) (healthy : ProfileHealthy s)
    (bounded : budget ≤ s.profile.maxDrainChain) : ProfileHealthy {s with retries := retries,drainsLeft := budget} :=
  profile_healthy_frame s {s with retries := retries,drainsLeft := budget} healthy rfl rfl rfl rfl rfl rfl bounded

theorem profile_drain_update (s : State) (budget : Nat) (healthy : ProfileHealthy s)
    (bounded : budget ≤ s.profile.maxDrainChain) : ProfileHealthy {s with drainsLeft := budget} :=
  profile_healthy_frame s {s with drainsLeft := budget} healthy rfl rfl rfl rfl rfl rfl bounded

theorem finish_binding_of (s : Supervisor.State) (proposal : Supervisor.Result) (nonce : Nat)
    (binding : proposal.state.binding = s.binding) : (finishCore s proposal nonce).state.binding = s.binding := by
  unfold finishCore
  dsimp only
  split
  · rfl
  · rcases TargetPolicy.admitted_fields s proposal with kept | failed
    · exact kept.2.1.trans binding
    · exact failed.2.1

theorem publish_profile_binding (s : State) (proposal : Supervisor.Result) (nonce : Nat)
    (binding : proposal.state.binding = s.core.binding) : (publish s proposal nonce).state.profile = s.profile := by
  have nextBinding := finish_binding_of s.core proposal nonce binding
  dsimp only [publish]
  unfold adoptCore
  split
  · rfl
  · exact profile_after_same_binding s _ nextBinding
end LakeportSession.Supervisor.Driver
