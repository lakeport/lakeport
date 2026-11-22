import LakeportAppMemo.View
namespace Lakeport.AppMemo
open App Signals Memo.Bounded

def oreadTarget (limits : Limits) (s : Schema) (state : Canonical s) (depth budget step : Nat)
    (handle : RawHandle) (cache : VCache limits s state) : CachedResult limits s state (TargetRead s state handle budget) :=
  let target : TypedHandle handle.outputCode := ⟨handle, rfl⟩
  let read := readBody limits s state depth [] (.read target .pure) budget cache
  let result := match evaluated : read.result with
    | .outOfFuel => .error ⟨.fuel, step, none, []⟩
    | .done (.fault error) _ _ _ _ => .error ⟨.semantic, step, some (faultHandle error), state.table.authority.issued⟩
    | .done (.ok value) direct footprint remaining bound =>
      .ok (⟨value, remaining, bound, by
        have semantic := staged_read_sound s state depth budget (.read target .pure) (.ok value) direct footprint remaining bound
          ((readBody_exact limits s state depth [] (.read target .pure) budget cache).symm.trans evaluated)
        cases semantic with
        | body_read_ok h next readValue outcome direct readFoot tailFoot read tail =>
          cases tail
          exact ⟨readFoot, read⟩⟩ : TargetRead s state handle budget)
  ⟨result, read.cache, read.work⟩

theorem oreadTarget_exact (limits : Limits) (s : Schema) (state : Canonical s) (depth budget step : Nat)
    (handle : RawHandle) (cache : VCache limits s state) :
    (oreadTarget limits s state depth budget step handle cache).result = readTarget s state depth budget step handle := by
  unfold oreadTarget readTarget
  simp only
  split <;> rename_i evaluated
  all_goals
    have eq := readBody_exact limits s state depth [] (.read (⟨handle, rfl⟩ : TypedHandle handle.outputCode) .pure) budget cache
    rw [evaluated] at eq
    split <;> rename_i referenceEq
    all_goals
      have same := eq.trans referenceEq
      cases same
      try rfl
end Lakeport.AppMemo
