import LakeportSession.Supervisor.DriverPendingTargetsHelpers
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem pending_plan_begin (s : Supervisor.State) (purpose : Purpose) (bytes : ByteArray) (grant : Grant) :
    PendingAuthorityPlan s (beginCall s purpose bytes grant) := by
  unfold beginCall
  repeat' first
    | (solve | exact pending_plan_quiet_frame s _ rfl rfl rfl rfl)
    | (solve | exact pending_plan_call s _ _ _ rfl rfl)
    | split
    | dsimp only

theorem pending_plan_fault (s : Supervisor.State) : PendingAuthorityPlan s (fault s) := by
  unfold fault
  dsimp only
  split <;> exact pending_plan_empty s _ rfl

theorem pending_plan_candidate_fault (s : Supervisor.State) (target : Nat) :
    PendingAuthorityPlan s (candidateFault s target) := pending_plan_empty s _ rfl

theorem pending_plan_accepted (s : Supervisor.State) (reply : Accepted) : PendingAuthorityPlan s (acceptReply s reply) := by
  unfold acceptReply
  repeat' first
    | (solve | exact pending_plan_quiet_frame s _ rfl rfl rfl rfl)
    | (solve | exact pending_plan_empty s _ rfl)
    | exact pending_plan_fault s
    | split
    | dsimp only

theorem pending_plan_presented (s : Supervisor.State) (token : Token) (commit : PresentationCommitId) (count : Nat) (ready : Bool) :
    PendingAuthorityPlan s (presentedReply s token commit count ready) := by
  unfold presentedReply
  repeat' first
    | (solve | exact pending_plan_quiet_frame s _ rfl rfl rfl rfl)
    | (solve | exact pending_plan_empty s _ rfl)
    | exact pending_plan_fault s
    | split
    | dsimp only

theorem pending_plan_completion (s : Supervisor.State) (id : OriginId) (principal : Nat) (payload : Payload) :
    PendingAuthorityPlan s (completion s id principal payload) := by
  unfold completion
  repeat' first
    | (solve | exact pending_plan_quiet_frame s _ rfl rfl rfl rfl)
    | split
    | dsimp only
  all_goals
    apply pending_plan_quiet_frame s _
    · exact (Calls.published_fields s _ _ (by assumption)).1
    · exact pending_published_reload s _ _ (by assumption)
    · rfl
    · rfl

theorem pending_plan_copy_request (s : Supervisor.State) (id : OriginId) : PendingAuthorityPlan s (requestCopy s id) := by
  unfold requestCopy
  repeat' first
    | (solve | exact pending_plan_quiet_frame s _ rfl rfl rfl rfl)
    | split
    | dsimp only

theorem pending_plan_copied (s : Supervisor.State) (copy : Copy) : PendingAuthorityPlan s (copied s copy) := by
  unfold copied
  repeat' first
    | (solve | exact pending_plan_quiet_frame s _ rfl rfl rfl rfl)
    | split
    | dsimp only

theorem pending_plan_reload (s : Supervisor.State) (message : Message) : PendingAuthorityPlan s (reloadStep s message) := by
  cases message <;> simp only [reloadStep]
  all_goals
    repeat' first
      | (solve | exact pending_plan_quiet_frame s _ rfl rfl rfl rfl)
      | (solve | exact pending_plan_empty s _ rfl)
      | (solve | exact pending_plan_candidate_fault s _)
      | (solve | exact pending_plan_call s _ _ _ rfl rfl)
      | (solve | exact pending_plan_patch s _ _ _ _ _ _ _ rfl rfl)
      | (solve | exact pending_plan_candidate_filter s _ _ (by assumption) rfl)
      | split
      | dsimp only
end LakeportSession.Supervisor.Driver
