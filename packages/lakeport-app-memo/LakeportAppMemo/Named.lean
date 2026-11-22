import LakeportAppMemo.Initialize
namespace Lakeport.AppMemo
open App Signals Memo.Bounded

def oprepareNamedExternal (limits : Limits) (s : Schema) (plan : RuntimePlan s) (registry : CheckedTxnRegistry s)
    (old : OptimizedState limits plan) (reference : TxnRef s.declarations) (fuel : Nat) :
    Except TxnActivationError (DecisionRun limits s plan old.aggregate) :=
  if old.aggregate.terminal || !old.aggregate.enabled then .ok ⟨.halted, {}⟩
  else if !old.aggregate.observers.dirty.isEmpty then .ok ⟨.deferred, {}⟩
  else (activateTxn registry reference).map (fun program => oprepareExternal limits s plan old program fuel)

def oprepareNamedTermExternal (limits : Limits) (s : Schema) (plan : RuntimePlan s) (registry : CheckedTxnRegistry s)
    (old : OptimizedState limits plan) (codeId : Nat) (code : DataCode) (term : Term) (fuel : Nat) :
    Except TxnActivationError (DecisionRun limits s plan old.aggregate) :=
  if old.aggregate.terminal || !old.aggregate.enabled then .ok ⟨.halted, {}⟩
  else if !old.aggregate.observers.dirty.isEmpty then .ok ⟨.deferred, {}⟩
  else (checkTxnRef s codeId code term).bind (fun reference => oprepareNamedExternal limits s plan registry old reference fuel)

theorem oprepareNamedExternal_exact (limits : Limits) (s : Schema) (plan : RuntimePlan s) (registry : CheckedTxnRegistry s)
    (old : OptimizedState limits plan) (reference : TxnRef s.declarations) (fuel : Nat) :
    (oprepareNamedExternal limits s plan registry old reference fuel).map (fun result => eraseDecision result.decision) =
      prepareNamedExternal s plan registry old.aggregate reference fuel := by
  unfold oprepareNamedExternal prepareNamedExternal
  split
  · rfl
  · split
    · rfl
    · cases activated : activateTxn registry reference <;> simp [Except.map, oprepareExternal_exact]

theorem oprepareNamedTermExternal_exact (limits : Limits) (s : Schema) (plan : RuntimePlan s) (registry : CheckedTxnRegistry s)
    (old : OptimizedState limits plan) (codeId : Nat) (code : DataCode) (term : Term) (fuel : Nat) :
    (oprepareNamedTermExternal limits s plan registry old codeId code term fuel).map (fun result => eraseDecision result.decision) =
      prepareNamedTermExternal s plan registry old.aggregate codeId code term fuel := by
  unfold oprepareNamedTermExternal prepareNamedTermExternal
  split
  · rfl
  · split
    · rfl
    · cases checked : checkTxnRef s codeId code term with
      | error error => rfl
      | ok reference =>
        simpa only [Except.bind, Except.map] using
          oprepareNamedExternal_exact limits s plan registry old reference fuel
end Lakeport.AppMemo
