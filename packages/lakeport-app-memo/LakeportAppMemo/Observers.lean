import LakeportAppMemo.Target
namespace Lakeport.AppMemo
open App Signals Memo.Bounded

def ocollectObservers (limits : Limits) (s : Schema) (state : Canonical s) (oldNext : Nat) (oldValues : List ObserverValue)
    (depth step : Nat) (records : List SubRecord) (budget : Nat) (cache : VCache limits s state) :
    CachedResult limits s state (ObserverBatch s state oldNext oldValues records budget) :=
  match records with
  | [] => ⟨.ok ⟨[], budget, Nat.le_refl _, .nil⟩, cache, {}⟩
  | record :: records =>
    let readRun := oreadTarget limits s state depth budget step record.declaration.target cache
    match readRun.result with
    | .error fault => ⟨.error fault, readRun.cache, readRun.work⟩
    | .ok read =>
      let attempted : Except TxnFault {term : Term //
          WT s.declarations record.declaration.target.outputCode term ∧
          BaselinePolicy oldNext oldValues record ⟨record.id, read.value.val, term⟩} :=
        if old : record.id < oldNext then
          match found : oldValues.find? (fun previous => previous.subId == record.id) with
          | none => .error ⟨.schema, step, none, []⟩
          | some previous =>
            if typed : WT s.declarations record.declaration.target.outputCode previous.lastAttempted then
              .ok ⟨previous.lastAttempted, typed, by
                simp only [BaselinePolicy, old, ↓reduceIte]
                exact ⟨previous, List.mem_of_find?_eq_some found,
                  by simpa using List.find?_some found, rfl⟩⟩
            else .error ⟨.schema, step, none, []⟩
        else .ok ⟨read.value.val, read.value.property, by simp [BaselinePolicy, old]⟩
      match attempted with
      | .error fault => ⟨.error fault, readRun.cache, readRun.work⟩
      | .ok previous =>
        let tailRun := ocollectObservers limits s state oldNext oldValues depth (step + 1) records read.remaining readRun.cache
        match tailRun.result with
        | .error fault => ⟨.error fault, tailRun.cache, readRun.work.add tailRun.work⟩
        | .ok tail =>
          ⟨.ok ⟨⟨record.id, read.value.val, previous.val⟩ :: tail.values, tail.remaining,
            Nat.le_trans tail.bound read.bound,
            .cons (.intro record _ rfl read.value.property previous.property.1 read.meaning previous.property.2) tail.observed⟩, tailRun.cache, readRun.work.add tailRun.work⟩

theorem ocollectObservers_exact (limits : Limits) (s : Schema) (state : Canonical s)
    (oldNext : Nat) (oldValues : List ObserverValue) (depth step : Nat) (records : List SubRecord)
    (budget : Nat) (cache : VCache limits s state) :
    (ocollectObservers limits s state oldNext oldValues depth step records budget cache).result =
      collectObservers s state oldNext oldValues depth step records budget := by
  induction records generalizing step budget cache with
  | nil => rfl
  | cons record records ih =>
    rw [ocollectObservers, collectObservers]
    dsimp only
    rw [← oreadTarget_exact limits s state depth budget step record.declaration.target cache]
    split
    · rename_i fault eq; simp only [eq]
    · rename_i read eq; simp only [eq]
      split <;> rename_i leftEq
      all_goals
        symm
        split <;> rename_i rightEq
        all_goals
          have same := leftEq.symm.trans rightEq
          cases same
          try rfl
      all_goals
        symm
        rw [← ih _ _ (oreadTarget limits s state depth budget step record.declaration.target cache).cache]
        split <;> simp_all
end Lakeport.AppMemo
