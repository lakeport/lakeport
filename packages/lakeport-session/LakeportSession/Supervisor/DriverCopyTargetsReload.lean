import LakeportSession.Supervisor.DriverCopyTargetSupport
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open CopySafety

theorem copy_authority_plan_reload (s : State) (support : CopyTargetSupport s) (message : Message) :
    CopyAuthorityPlan s.core (reloadStep s.core message) := by
  cases stored : s.core.copying with
  | none => exact copy_authority_origin_absent s.core _ stored (copy_origin_reload s.core message)
  | some copy =>
    have empty := copying_call_empty s support copy stored
    have unpaused := copying_unpaused s.core copy support.paused stored
    have blocked : idle s.core = false := by simp only [idle,stored,Option.isNone_some,Bool.and_false,Bool.false_and]
    have notPaused : (s.core.phase != .activePendingPatch) = true := by
      cases phase : s.core.phase <;> simp_all [paused]
    cases message <;> simp only [reloadStep,matching,empty,Option.any_none,blocked,notPaused,
      Bool.false_and,Bool.not_false,Bool.true_or,Bool.or_true,ite_true]
    all_goals repeat' first
      | exact copy_authority_plan_quiet s _ support.binding support.profiles support.paused rfl rfl rfl
      | split
      | dsimp only
end LakeportSession.Supervisor.Driver
