import Lakeport.App.Driver
namespace Lakeport.AppMemo
open App Signals

theorem subscribe_canonical (s : Schema) (old : Staged s) (decl : SubDecl) (step : Nat)
    (p : Lakeport.Prepared (Staged s) Term)
    (done : applyAction s old (.subscribe decl) step = .ok p) : p.state.canonical = old.canonical := by
  simp only [applyAction] at done
  split at done
  · cases done
  · cases done; rfl

theorem unsubscribe_canonical (s : Schema) (old : Staged s) (key : SubKey) (step : Nat)
    (p : Lakeport.Prepared (Staged s) Term)
    (done : applyAction s old (.unsubscribe key) step = .ok p) : p.state.canonical = old.canonical := by
  simp only [applyAction] at done
  split at done
  · cases done
  · cases done; rfl

/-- Additive branch equations over the independent frozen oracle. -/
theorem run_dispatch (s : Schema) (depth : Nat) (action : Action s) (next : TxnM s α) (before : Scratch s) :
    run s depth (.dispatch action next) before =
      match applyAction s before.state action before.step with
      | .error fault => .error fault
      | .ok p => run s depth next ⟨p.state, before.commands ++ p.commands, before.remaining, before.step + 1⟩ := rfl

theorem run_read (s : Schema) (depth : Nat) (body : ReadM s.declarations β)
    (next : β → TxnM s α) (before : Scratch s) :
    run s depth (.read body next) before =
      match runBody (fun stack h budget => valAt (graphOf s before.state.canonical) s.registry depth stack h budget)
        [] body before.remaining with
      | .outOfFuel => .error ⟨.fuel, before.step, none, []⟩
      | .done (.fault error) _ _ _ _ => .error ⟨.semantic, before.step, some (faultHandle error), before.state.canonical.table.authority.issued⟩
      | .done (.ok value) _ _ remaining _ =>
        run s depth (next value) {before with remaining := remaining, step := before.step + 1} := by
  rw [run]
  split <;> simp_all
end Lakeport.AppMemo
