import LakeportSession.Supervisor.DriverCopyTargetsReload
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open CopySafety

theorem copy_authority_plan_copied (s : State) (support : CopyTargetSupport s) (copy : Copy) :
    CopyAuthorityPlan s.core (copied s.core copy) := by
  unfold copied
  repeat' first
    | exact copy_authority_plan_quiet s _ support.binding support.profiles support.paused rfl rfl rfl
    | exact copy_authority_plan_empty s.core _ rfl
    | split
    | dsimp only

theorem completion_teardown_empty (s : Supervisor.State) (origin : OriginId) (principal : Nat) (payload : Payload) :
    quarantineIds (completion s origin principal payload).directives = [] ∧
      retirementIds (completion s origin principal payload).directives = [] := by
  unfold completion
  repeat' first | exact ⟨rfl,rfl⟩ | split | dsimp only

theorem copy_authority_plan_completion (s : State) (support : CopyTargetSupport s) (origin : OriginId) (principal : Nat) (payload : Payload) :
    CopyAuthorityPlan s.core (completion s.core origin principal payload) := by
  obtain ⟨quarantines,retirements⟩ := completion_teardown_empty s.core origin principal payload
  apply copy_authority_plan_quiet_inherited s _ support.binding support.profiles support.paused ?_ quarantines retirements
  intro copy stored
  rcases delta_completion s.core (.typedPlan ByteArray.empty) origin principal payload copy stored with inherited | fresh
  · exact inherited
  · cases fresh.1

theorem copy_authority_plan_published (s : State) (support : CopyTargetSupport s) (next : Supervisor.State)
    (actions : List Action) (directives : List Directive) (published : publishActions s.core actions = some next)
    (quarantines : quarantineIds directives = []) (retirements : retirementIds directives = []) :
    CopyAuthorityPlan s.core (ok next directives actions) :=
  copy_authority_plan_quiet s _ support.binding support.profiles support.paused
    (published_copying s.core next actions published) quarantines retirements
end LakeportSession.Supervisor.Driver
