import LakeportSession.Supervisor.DriverCopyTargetsPlans
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem copy_authority_plan_prepare (s : State) (support : CopyTargetSupport s) (message : Message) :
    CopyAuthorityPlan s.core (Supervisor.prepare s.core message) := by
  cases stored : s.core.copying with
  | none => exact copy_authority_origin_absent s.core _ stored (copy_origin_prepare s.core message)
  | some copy =>
    have empty := copying_call_empty s support copy stored
    have unpaused := copying_unpaused s.core copy support.paused stored
    have busy : s.core.copying.isSome = true := by rw [stored]; rfl
    cases message <;> simp only [Supervisor.prepare,matching,empty,Option.any_none,unpaused,ack,beginCall,busy,
      Bool.false_and,Bool.not_false,Bool.true_or,Bool.or_true,ite_true,Bool.false_eq_true,ite_false]
    all_goals repeat' first
      | exact copy_authority_plan_quiet s _ support.binding support.profiles support.paused rfl rfl rfl
      | exact copy_authority_plan_empty s.core _ rfl
      | exact copy_authority_plan_fault s.core
      | exact copy_authority_plan_accepted s support _
      | exact copy_authority_plan_presented s support _ _ _ _
      | exact copy_authority_plan_request s support _
      | exact copy_authority_plan_copied s support _
      | exact copy_authority_plan_completion s support _ _ _
      | exact copy_authority_plan_reload s support _
      | (solve | exact copy_authority_plan_published s support _ _ _ (by assumption) rfl rfl)
      | split
      | dsimp only
end LakeportSession.Supervisor.Driver
