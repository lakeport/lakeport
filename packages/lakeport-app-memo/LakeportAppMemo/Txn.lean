import LakeportAppMemo.Cache
import LakeportAppMemo.Unfold
namespace Lakeport.AppMemo
open App Signals Memo.Bounded

structure OScratch (limits : Limits) (schema : Schema) where
  scratch : Scratch schema
  cache : VCache limits schema scratch.state.canonical

structure TxnRun (limits : Limits) (schema : Schema) (α : Type) where
  result : Except TxnFault (α × OScratch limits schema)
  work : Work

def eraseTxn (result : TxnRun limits schema α) : Except TxnFault (α × Scratch schema) :=
  result.result.map (fun (value, state) => (value, state.scratch))

/-- Events scan immediately; declarations merely transport along canonical equality. -/
def actionCache (schema : Schema) (old : Staged schema) (action : Action schema) (step : Nat)
    (p : Lakeport.Prepared (Staged schema) Term) (done : applyAction schema old action step = .ok p)
    (cache : VCache limits schema old.canonical) : VCache limits schema p.state.canonical × Work :=
  match action with
  | .event _ => (cache.rebase p.state.canonical, {scanned := cache.entries.length})
  | .subscribe declaration => (cache.transport (subscribe_canonical schema old declaration step p done).symm, {})
  | .unsubscribe key => (cache.transport (unsubscribe_canonical schema old key step p done).symm, {})

def orun (limits : Limits) (schema : Schema) (depth : Nat) (program : TxnM schema α)
    (before : OScratch limits schema) : TxnRun limits schema α :=
  match program with
  | .pure value => ⟨.ok (value, before), {}⟩
  | .reject => ⟨.error ⟨.rejected, before.scratch.step, none, []⟩, {}⟩
  | .dispatch action next =>
    match done : applyAction schema before.scratch.state action before.scratch.step with
    | .error fault => ⟨.error fault, {}⟩
    | .ok p =>
      let moved := actionCache schema before.scratch.state action before.scratch.step p done before.cache
      let tail := orun limits schema depth next
        ⟨⟨p.state, before.scratch.commands ++ p.commands, before.scratch.remaining, before.scratch.step + 1⟩, moved.1⟩
      ⟨tail.result, moved.2.add tail.work⟩
  | .read body next =>
    let read := readBody limits schema before.scratch.state.canonical depth [] body before.scratch.remaining before.cache
    match read.result with
    | .outOfFuel => ⟨.error ⟨.fuel, before.scratch.step, none, []⟩, read.work⟩
    | .done (.fault error) _ _ _ _ =>
      ⟨.error ⟨.semantic, before.scratch.step, some (faultHandle error), before.scratch.state.canonical.table.authority.issued⟩, read.work⟩
    | .done (.ok value) _ _ remaining _ =>
      let tail := orun limits schema depth (next value)
        ⟨{before.scratch with remaining := remaining, step := before.scratch.step + 1}, read.cache⟩
      ⟨tail.result, read.work.add tail.work⟩

theorem orun_exact (limits : Limits) (schema : Schema) (depth : Nat) (program : TxnM schema α)
    (before : OScratch limits schema) :
    eraseTxn (orun limits schema depth program before) = run schema depth program before.scratch := by
  induction program generalizing before with
  | pure value => rfl
  | reject => rfl
  | dispatch action next ih =>
    rw [run_dispatch]
    unfold orun
    split
    · rename_i fault he; simp only [he]; rfl
    · rename_i p he; simp only [he]; exact ih _
  | read body next ih =>
    rw [run_read]
    have eq := readBody_exact limits schema before.scratch.state.canonical depth [] body before.scratch.remaining before.cache
    unfold orun
    generalize hr : readBody limits schema before.scratch.state.canonical depth [] body before.scratch.remaining before.cache = read at *
    rw [← eq]
    cases read with
    | mk result cache work =>
      cases result with
      | outOfFuel => rfl
      | done outcome direct footprint remaining bound =>
        cases outcome with
        | fault error => rfl
        | ok value => exact ih value _

theorem orun_noninterference (limits : Limits) (schema : Schema) (depth : Nat) (program : TxnM schema α)
    (before : Scratch schema) (a b : VCache limits schema before.state.canonical) :
    eraseTxn (orun limits schema depth program ⟨before, a⟩) =
      eraseTxn (orun limits schema depth program ⟨before, b⟩) :=
  (orun_exact limits schema depth program ⟨before, a⟩).trans
    (orun_exact limits schema depth program ⟨before, b⟩).symm
end Lakeport.AppMemo
