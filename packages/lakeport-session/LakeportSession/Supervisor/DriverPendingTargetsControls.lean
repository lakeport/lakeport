import LakeportSession.Supervisor.DriverPendingTargetsPrepare
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem pending_plan_offer_core (s : Supervisor.State) (candidate : Candidate) : PendingAuthorityPlan s (offerCore s candidate) := by
  simp only [offerCore]
  repeat' first
    | (solve | exact pending_plan_quiet_frame s _ rfl rfl rfl rfl)
    | (solve | exact pending_plan_call s _ _ _ rfl rfl)
    | split

theorem pending_plan_cut_core (s : Supervisor.State) : PendingAuthorityPlan s (cutCore s) := by
  simp only [cutCore]
  repeat' first
    | (solve | exact pending_plan_quiet_frame s _ rfl rfl rfl rfl)
    | (solve | exact pending_plan_call s _ _ _ rfl rfl)
    | split
    | dsimp only

theorem pending_plan_checkpoint_core (s : Supervisor.State) (token : Token) (checkpoint : Checkpoint) :
    PendingAuthorityPlan s (checkpointCore s token checkpoint) := by
  simp only [checkpointCore]
  repeat' first
    | (solve | exact pending_plan_quiet_frame s _ rfl rfl rfl rfl)
    | (solve | exact pending_plan_candidate_fault s _)
    | (solve | exact pending_plan_call s _ _ _ rfl rfl)
    | split
    | dsimp only

theorem pending_plan_ack_core (s : Supervisor.State) (publication : Publication) : PendingAuthorityPlan s (ackCore s publication) := by
  simp only [ackCore]
  split
  · exact pending_plan_quiet_frame s _ rfl rfl rfl rfl
  · exact pending_plan_begin s _ _ _

theorem pending_plan_accept_core (s : Supervisor.State) (reply : Accepted) : PendingAuthorityPlan s (acceptCore s reply) := by
  simp only [acceptCore]
  split
  · exact pending_plan_candidate_fault s _
  · exact pending_plan_accepted s reply

theorem pending_plan_presentation_failure_core (s : Supervisor.State) (publication : Publication) :
    PendingAuthorityPlan s (presentationFailedCore s publication) := by
  simp only [presentationFailedCore]
  split
  · exact pending_plan_quiet_frame s _ rfl rfl rfl rfl
  · split
    · exact pending_plan_fault s
    · exact pending_plan_begin s _ _ _

theorem pending_plan_delivery_core (s : Supervisor.State) (id : OriginId) : PendingAuthorityPlan s (deliveryCore s id) := by
  simp only [deliveryCore,beginCall,invalidateCut]
  repeat' first
    | (solve | exact pending_plan_quiet_frame s _ rfl rfl rfl rfl)
    | (solve | exact pending_plan_call s _ _ _ rfl rfl)
    | split
    | dsimp only
end LakeportSession.Supervisor.Driver
