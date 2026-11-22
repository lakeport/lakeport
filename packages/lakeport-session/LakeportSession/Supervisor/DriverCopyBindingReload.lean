import LakeportSession.Supervisor.DriverCopyBindingPlans
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open ActivationSafety

theorem copy_binding_reload (s : Supervisor.State) (message : Message) (old : CopyCurrentBinding s)
    (health : LocalPausedInv s) : CopyCurrentBinding (reloadStep s message).state := by
  cases message with
  | revert id =>
    cases phase : s.phase
    all_goals try
      have active : paused s = true := by simp only [paused,phase]; rfl
      obtain ⟨reload,cut,buffer,presentation,held,patch,candidate,previous,owner,artifact,grants,empty,awaited,barrier,pending⟩ := health active
      simp only [reloadStep]
      repeat' first | exact copy_binding_frame s _ old rfl rfl | exact copy_binding_empty _ empty | split | dsimp only
    all_goals
      simp only [reloadStep,phase]
      repeat' first | exact copy_binding_frame s _ old rfl rfl | split | dsimp only
  | activate id buffer =>
    simp only [reloadStep]
    repeat' first | exact copy_binding_frame s _ old rfl rfl | split | dsimp only
    all_goals
      intro copy stored
      change s.copying = some copy at stored
      have blocked : idle s = false := by simp only [idle,stored,Option.isNone_some,Bool.and_false,Bool.false_and]
      simp_all
  | _ =>
    simp only [reloadStep]
    repeat' first
      | exact copy_binding_frame s _ old rfl rfl
      | exact copy_binding_fault s
      | (solve | exact copy_binding_published s _ _ old (by assumption))
      | split
      | dsimp only
    all_goals
      rename_i next published
      exact copy_binding_published s next _ old published
end LakeportSession.Supervisor.Driver
