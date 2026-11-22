import LakeportSession.Supervisor.DriverAwaitBindingCore
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem idle_awaiting_none (s : Supervisor.State) (idleNow : idle s = true) : s.awaiting = none := by
  cases present : s.awaiting with
  | none => rfl
  | some pub => simp [idle,present] at idleNow

theorem await_binding_idle (s next : Supervisor.State) (awaiting : next.awaiting = s.awaiting)
    (idleNow : idle s = true) : AwaitBinding next :=
  await_binding_empty next (awaiting.trans (idle_awaiting_none s idleNow))

theorem await_binding_reload (s : Supervisor.State) (message : Message) (old : AwaitBinding s) :
    AwaitBinding (reloadStep s message).state := by
  cases message <;> simp only [reloadStep]
  all_goals repeat' first
    | exact await_binding_frame s _ old rfl rfl
    | exact await_binding_candidate_fault s _ old
    | exact await_binding_empty _ rfl
    | exact await_binding_install _ _ rfl rfl
    | (solve | apply await_binding_idle s; rfl; simp_all)
    | split
    | dsimp only
  all_goals
    rename_i next published
    exact await_binding_frame next _ (await_binding_published s next _ published old) rfl rfl

end LakeportSession.Supervisor.Driver
