import LakeportAppMemo.Queued
namespace Lakeport.AppMemo
open App Signals Memo.Bounded

structure InitRun (limits : Limits) (plan : RuntimePlan s) where
  result : Except ExternalAbort (OptimizedState limits plan)
  work : Work

def eraseInit (result : InitRun limits plan) : Except ExternalAbort (Aggregate plan) :=
  result.result.map OptimizedState.aggregate

def oinitializeApp (limits : Limits) (plan : RuntimePlan s) (term : Term)
    (table : IdentityTable s.declarations) (subscriptions : SubTable) (fuel : Nat) : InitRun limits plan :=
  match admitted : admitCanonical s term table with
  | .error _ => ⟨.error ⟨.schema, 0, .none⟩, {}⟩
  | .ok canonical =>
    if validSubs : SubsWF canonical.table s.reactions s.maxSubscriptions subscriptions then
      let state : Staged s := ⟨canonical, subscriptions⟩
      let valid : StagedWF s state := ⟨(admitted_preserves s term table canonical admitted).2.2, validSubs⟩
      let settled := olowerAndSettle limits plan.view plan.lowering 0 {} plan.depth
        ⟨⟨state, [], fuel, 0⟩, VCache.empty limits s canonical⟩ valid
      match settled.result with
      | .error fault => ⟨.error (sanitize table fault), settled.work⟩
      | .ok work =>
        ⟨.ok ⟨aggregateOfSettlement plan work.value.settlement ⟨0⟩ plan.jobsBudget true false, work.cache⟩, settled.work⟩
    else ⟨.error ⟨.schema, 0, .none⟩, {}⟩

theorem oinitializeApp_exact (limits : Limits) (plan : RuntimePlan s) (term : Term)
    (table : IdentityTable s.declarations) (subscriptions : SubTable) (fuel : Nat) :
    eraseInit (oinitializeApp limits plan term table subscriptions fuel) = initializeApp plan term table subscriptions fuel := by
  unfold eraseInit oinitializeApp initializeApp
  dsimp only
  split <;> rename_i admitted
  all_goals
    symm
    split <;> rename_i refAdmitted
    all_goals
      have same := admitted.symm.trans refAdmitted
      cases same
      try rfl
  symm
  split
  · rename_i validSubs
    try simp only [validSubs, ↓reduceDIte]
    have eq := olowerAndSettle_exact limits plan.view plan.lowering 0 {} plan.depth
      (⟨⟨⟨_, subscriptions⟩, [], fuel, 0⟩, VCache.empty limits s _⟩ : OScratch limits s)
      ⟨(admitted_preserves s term table _ admitted).2.2, validSubs⟩
    split <;> rename_i completed
    all_goals
      simp only [eraseLower, completed, Except.map] at eq
      symm
      split <;> rename_i refEq
      all_goals
        have same := eq.trans refEq
        cases same
        try rfl
  · rename_i invalidSubs
    simp only [invalidSubs, ↓reduceDIte]
    rfl
end Lakeport.AppMemo
