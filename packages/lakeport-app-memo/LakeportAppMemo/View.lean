import LakeportAppMemo.Txn
namespace Lakeport.AppMemo
open App Signals ViewApi Memo.Bounded

structure CachedResult (limits : Limits) (schema : Schema) (canonical : Canonical schema) (α : Type) where
  result : Except TxnFault α
  cache : VCache limits schema canonical
  work : Work

def prepareViewCore (plan : ViewPlan s) (state : Canonical s) (budget step : Nat)
    (evaluated : Res (Val s.declarations plan.inputCode) budget) :
    Except TxnFault (PreparedView plan state budget) :=
  match checkProjection s state with
  | .error _ => .error ⟨.schema, step, none, []⟩
  | .ok _ =>
    if planCodesKnown plan then
      match evaluated with
      | .outOfFuel => .error ⟨.fuel, step, none, []⟩
      | .done (.fault error) _ _ _ _ =>
          .error ⟨.semantic, step, some (faultHandle error), state.table.authority.issued⟩
      | .done (.ok input) _ _ remaining bound =>
        match plan.render input with
        | .error error => .error ⟨viewErrorCategory error, step, none, []⟩
        | .ok typedTree =>
          let tree := typedTree.map plan.eventRepr.toTerm plan.fieldRepr.toTerm
          match checkView tree with
          | none => .error ⟨.invalidView, step, none, []⟩
          | some checked => if routes : payloadCheck plan state checked.tree = true then
              .ok ⟨input, checked, remaining, bound, routes⟩
            else .error ⟨.schema, step, none, []⟩
    else .error ⟨.schema, step, none, []⟩


def oprepareView (limits : Limits) (plan : ViewPlan s) (state : Canonical s) (depth budget step : Nat)
    (cache : VCache limits s state) : CachedResult limits s state (PreparedView plan state budget) :=
  -- The read is lazy under the same reference prechecks.
  match checkProjection s state with
  | .error _ => ⟨.error ⟨.schema, step, none, []⟩, cache, {}⟩
  | .ok _ =>
    if planCodesKnown plan then
      let read := readBody limits s state depth [] (plan.readInputs state) budget cache
      ⟨prepareViewCore plan state budget step read.result, read.cache, read.work⟩
    else ⟨.error ⟨.schema, step, none, []⟩, cache, {}⟩

theorem oprepareView_exact (limits : Limits) (plan : ViewPlan s) (state : Canonical s) (depth budget step : Nat)
    (cache : VCache limits s state) :
    (oprepareView limits plan state depth budget step cache).result = prepareView plan state depth budget step := by
  unfold oprepareView
  split
  · rename_i error checked; simp [prepareView, checked]
  · rename_i checked checkedEq
    split
    · rename_i known
      simp only [CachedResult.result, readBody_exact]
      unfold prepareViewCore prepareView
      simp only [checkedEq, known, ↓reduceIte]
      repeat first | rfl | (split <;> simp_all)
    · rename_i unknown; simp [prepareView, checkedEq, unknown]
end Lakeport.AppMemo
