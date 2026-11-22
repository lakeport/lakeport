import LakeportAppMemo.Observers
namespace Lakeport.AppMemo
open App Signals Memo.Bounded

def osettle (limits : Limits) (plan : ViewPlan s) (state : Staged s) (valid : StagedWF s state)
    (oldNext : Nat) (oldObservers : ObserverState) (depth budget step : Nat)
    (cache : VCache limits s state.canonical) : CachedResult limits s state.canonical (Settlement plan budget) :=
  let viewRun := oprepareView limits plan state.canonical depth budget step cache
  match prepared : viewRun.result with
  | .error fault => ⟨.error fault, viewRun.cache, viewRun.work⟩
  | .ok view =>
    let observerRun := ocollectObservers limits s state.canonical oldNext oldObservers.values depth step
      state.subscriptions.records view.remaining viewRun.cache
    match observerRun.result with
    | .error fault => ⟨.error fault, observerRun.cache, viewRun.work.add observerRun.work⟩
    | .ok observed =>
      let observers : ObserverState := ⟨observed.values, coalesce oldObservers.dirty observed.values⟩
      let result := if checked : ObserverWF s state observers then
        .ok (⟨⟨state, valid, view, observers, checked, observed.remaining, observed.bound⟩,
          observed_coherent s state oldNext oldObservers.values observed.values observed.observed,
          prepareView_sound plan state.canonical depth budget step view
            ((oprepareView_exact limits plan state.canonical depth budget step cache).symm.trans prepared)⟩ : Settlement plan budget)
        else .error ⟨.schema, step, none, []⟩
      ⟨result, observerRun.cache, viewRun.work.add observerRun.work⟩

theorem osettle_exact (limits : Limits) (plan : ViewPlan s) (state : Staged s) (valid : StagedWF s state)
    (oldNext : Nat) (oldObservers : ObserverState) (depth budget step : Nat)
    (cache : VCache limits s state.canonical) :
    (osettle limits plan state valid oldNext oldObservers depth budget step cache).result =
      settle plan state valid oldNext oldObservers depth budget step := by
  unfold osettle settle
  dsimp only
  split <;> rename_i viewEq
  all_goals
    have eq := oprepareView_exact limits plan state.canonical depth budget step cache
    rw [viewEq] at eq
    symm
    split <;> rename_i refEq
    all_goals
      have same := eq.trans refEq
      cases same
      try rfl
  symm
  rw [← ocollectObservers_exact limits s state.canonical oldNext oldObservers.values depth step
    state.subscriptions.records _ (oprepareView limits plan state.canonical depth budget step cache).cache]
  split <;> rename_i obsEq
  · simp only [obsEq]
  · simp only [obsEq]
    repeat first | rfl | (split <;> simp_all)

/-- Every returned successful settlement still has the supplied canonical authority. -/
theorem osettle_canonical (result : Settlement plan budget)
    (done : (osettle limits plan state valid oldNext oldObservers depth budget step cache).result = .ok result) :
    result.candidate.staged.canonical = state.canonical := by
  have exactRun := (osettle_exact limits plan state valid oldNext oldObservers depth budget step cache).symm.trans done
  exact congrArg Staged.canonical (settle_spec plan state valid oldNext oldObservers depth budget step result exactRun).1
end Lakeport.AppMemo
