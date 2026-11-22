import LakeportAppMemo.Settle
namespace Lakeport.AppMemo
open App Signals Memo.Bounded

theorem orun_ok (before after : OScratch limits s) (value : α)
    (done : (orun limits s depth program before).result = .ok (value, after)) :
    run s depth program before.scratch = .ok (value, after.scratch) := by
  have eq := orun_exact limits s depth program before
  simp only [eraseTxn, done, Except.map] at eq
  exact eq.symm

structure Lowered (limits : Limits) (plan : ViewPlan s) (budget : Nat) where
  value : SettledWork plan budget
  cache : VCache limits s value.settlement.candidate.staged.canonical

structure LowerRun (limits : Limits) (plan : ViewPlan s) (budget : Nat) where
  result : Except TxnFault (Lowered limits plan budget)
  work : Work

def eraseLower (result : LowerRun limits plan budget) : Except TxnFault (SettledWork plan budget) :=
  result.result.map Lowered.value

def olowerAndSettle (limits : Limits) (plan : ViewPlan s) (lowering : DeclarationPlan s) (oldNext : Nat)
    (oldObservers : ObserverState) (depth : Nat) (before : OScratch limits s) (valid : StagedWF s before.scratch.state) :
    LowerRun limits plan before.scratch.remaining :=
  match loweringProgram lowering before.scratch.state with
  | .error error => ⟨.error ⟨if error = .resource then .resource else .schema, before.scratch.step, none, []⟩, {}⟩
  | .ok program =>
    let txn := orun limits s depth program before
    match executed : txn.result with
    | .error fault => ⟨.error fault, txn.work⟩
    | .ok (_, final) =>
      let actual := orun_ok before final () executed
      let finalValid := (run_preserves s depth program before.scratch final.scratch () valid actual).1
      let settled := osettle limits plan final.scratch.state finalValid oldNext oldObservers depth final.scratch.remaining final.scratch.step final.cache
      match completed : settled.result with
      | .error fault => ⟨.error fault, txn.work.add settled.work⟩
      | .ok result =>
        let value : SettledWork plan before.scratch.remaining :=
          ⟨final.scratch.remaining, run_budget s depth program before.scratch final.scratch () actual, result, final.scratch.commands⟩
        ⟨.ok ⟨value, settled.cache.transport (osettle_canonical result completed).symm⟩, txn.work.add settled.work⟩

theorem olowerAndSettle_exact (limits : Limits) (plan : ViewPlan s) (lowering : DeclarationPlan s) (oldNext : Nat)
    (oldObservers : ObserverState) (depth : Nat) (before : OScratch limits s) (valid : StagedWF s before.scratch.state) :
    eraseLower (olowerAndSettle limits plan lowering oldNext oldObservers depth before valid) =
      lowerAndSettle plan lowering oldNext oldObservers depth before.scratch valid := by
  unfold eraseLower olowerAndSettle lowerAndSettle
  dsimp only
  split <;> rename_i lowerEq
  all_goals
    symm
    split <;> rename_i refEq
    all_goals
      have same := lowerEq.symm.trans refEq
      cases same
      try rfl
  symm
  rename_i program
  split
  · rename_i fault executed
    have eq := orun_exact limits s depth program before
    simp only [eraseTxn, executed, Except.map] at eq
    symm
    split <;> rename_i refEq
    all_goals
      have same := eq.trans refEq
      cases same
      try rfl
  · rename_i unit final executed
    cases unit
    have actual := orun_ok before final () executed
    symm
    split <;> rename_i refEq
    all_goals
      have same := actual.symm.trans refEq
      cases same
    symm
    have eq := osettle_exact limits plan final.scratch.state
      (run_preserves s depth program before.scratch final.scratch () valid actual).1
      oldNext oldObservers depth final.scratch.remaining final.scratch.step final.cache
    split <;> rename_i completed
    all_goals
      rw [completed] at eq
      symm
      split <;> rename_i refEq
      all_goals
        have same := eq.trans refEq
        cases same
        try rfl
end Lakeport.AppMemo
