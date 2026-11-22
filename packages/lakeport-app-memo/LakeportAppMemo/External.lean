import LakeportAppMemo.State
namespace Lakeport.AppMemo
open App Signals Memo.Bounded

def oprepareExternal (limits : Limits) (s : Schema) (plan : RuntimePlan s)
    (old : OptimizedState limits plan) (program : TxnM s Unit) (fuel : Nat) :
    DecisionRun limits s plan old.aggregate :=
  if old.aggregate.terminal || !old.aggregate.enabled then ⟨.halted, {}⟩
  else if !old.aggregate.observers.dirty.isEmpty then ⟨.deferred, {}⟩
  else
    let before : OScratch limits s := ⟨⟨old.aggregate.staged, [], fuel, 0⟩, old.cache⟩
    let txn := orun limits s plan.depth program before
    match executed : txn.result with
    | .error fault => ⟨.rejected (sanitize old.aggregate.staged.canonical.table fault), txn.work⟩
    | .ok (_, scratch) =>
      let actual := orun_ok before scratch () executed
      let settled := olowerAndSettle limits plan.view plan.lowering old.aggregate.staged.subscriptions.next
        old.aggregate.observers plan.depth scratch
        (run_preserves s plan.depth program before.scratch scratch.scratch () old.aggregate.stagedValid actual).1
      match settled.result with
      | .error fault => ⟨.rejected (sanitize old.aggregate.staged.canonical.table fault), txn.work.add settled.work⟩
      | .ok work => ⟨.prepared ⟨externalProposal s plan old.aggregate work.value, work.cache⟩, txn.work.add settled.work⟩

theorem oprepareExternal_exact (limits : Limits) (s : Schema) (plan : RuntimePlan s)
    (old : OptimizedState limits plan) (program : TxnM s Unit) (fuel : Nat) :
    eraseDecision (oprepareExternal limits s plan old program fuel).decision =
      prepareExternal s plan old.aggregate program fuel := by
  unfold oprepareExternal prepareExternal
  split
  · rfl
  · split
    · rfl
    · dsimp only
      split <;> rename_i executed
      · have eq := orun_exact limits s plan.depth program (⟨⟨old.aggregate.staged, [], fuel, 0⟩, old.cache⟩ : OScratch limits s)
        simp only [eraseTxn, executed, Except.map] at eq
        symm
        split <;> rename_i refEq
        all_goals
          have same := eq.trans refEq
          cases same
          try rfl
      · rename_i unit scratch
        cases unit
        have actual := orun_ok (⟨⟨old.aggregate.staged, [], fuel, 0⟩, old.cache⟩ : OScratch limits s) scratch () executed
        symm
        split <;> rename_i refEq
        all_goals
          have same := actual.symm.trans refEq
          cases same
        symm
        have eq := olowerAndSettle_exact limits plan.view plan.lowering old.aggregate.staged.subscriptions.next
          old.aggregate.observers plan.depth scratch
          (run_preserves s plan.depth program _ scratch.scratch () old.aggregate.stagedValid actual).1
        split <;> rename_i completed
        all_goals
          simp only [eraseLower, completed, Except.map] at eq
          symm
          split <;> rename_i refEq
          all_goals
            have same := eq.trans refEq
            cases same
            try rfl

def ostepExternal (limits : Limits) (s : Schema) (plan : RuntimePlan s)
    (old : OptimizedState limits plan) (accept : Bool) (program : TxnM s Unit) (fuel : Nat) : OReport limits plan :=
  oapplyHost old accept (oprepareExternal limits s plan old program fuel)

theorem ostepExternal_exact (limits : Limits) (s : Schema) (plan : RuntimePlan s)
    (old : OptimizedState limits plan) (accept : Bool) (program : TxnM s Unit) (fuel : Nat) :
    eraseReport (ostepExternal limits s plan old accept program fuel) =
      stepExternal s plan old.aggregate accept program fuel := by
  rw [ostepExternal, oapplyHost_exact, oprepareExternal_exact]
  rfl
end Lakeport.AppMemo
