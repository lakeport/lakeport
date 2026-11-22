import App
import Domain.BoardLaws

/- Pure application integration proofs; these do not certify physical input on any host. -/
namespace TestIntegration
open Domain.Board

theorem dragDrop_message_id : LakeportStyle.Named.dragDropId = 2 := rfl

theorem dropped_uses_domain (s : App.AppState) (taskId zone : Nat) :
    (App.app.message s (.dropped taskId zone)).1.board = (drop s.board taskId zone).1 := rfl

theorem dropped_preserves_ids (s : App.AppState) (taskId zone : Nat) (h : IdsOk s.board) :
    IdsOk (App.app.message s (.dropped taskId zone)).1.board :=
  drop_idsOk h taskId zone

theorem dropped_preserves_count (s : App.AppState) (taskId zone : Nat) :
    (App.app.message s (.dropped taskId zone)).1.board.tasks.length = s.board.tasks.length :=
  drop_preserves_task_count s.board taskId zone

theorem dropped_lands_in_target (s : App.AppState) (taskId zone : Nat) (c : Column)
    (h : IdsOk s.board) (hz : Column.ofCode zone = some c) :
    ∀ u ∈ (App.app.message s (.dropped taskId zone)).1.board.tasks,
      u.id = taskId → u.column = c :=
  drop_lands_in_target s.board taskId zone c h.1 hz

theorem dropped_keeps_router (s : App.AppState) (taskId zone : Nat) :
    (App.app.message s (.dropped taskId zone)).1.router = s.router := rfl

theorem ssg_routes : Routes.parseAppUrl "/" = some .board ∧
    Routes.parseAppUrl "/motion" = some .motion ∧
    Routes.parseAppUrl "/router" = some .router := by decide

end TestIntegration
