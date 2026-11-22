import LakeportAppMemo.External
namespace Lakeport.AppMemo
open App Signals Memo.Bounded

inductive OQueuedDecision (limits : Limits) (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan) (oldEntries : Memo.Cache s.declarations) where
  | prepared (proposal : OProposal limits s plan old) (queued : proposal.proposal.kind ≠ .external)
      (adminCache : proposal.proposal.kind = .adminConsumed ∨ proposal.proposal.kind = .skipped →
        proposal.cache.entries = oldEntries)
  | idle (notReady : old.ready ≠ .drainObserver)

structure QueuedRun (limits : Limits) (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan) (oldEntries : Memo.Cache s.declarations) where
  decision : OQueuedDecision limits s plan old oldEntries
  work : Work

def eraseQueued : OQueuedDecision limits s plan old oldEntries → QueuedDecision s plan old
  | .prepared p queued _ => .prepared p.proposal queued
  | .idle notReady => .idle notReady

def oqueuedAdmin (limits : Limits) (s : Schema) (plan : RuntimePlan s) (old : OptimizedState limits plan)
    (head : SubId) (tail : List SubId) (queue : old.aggregate.observers.dirty = head :: tail)
    (attempt : Bool) (diagnostic : Option ExternalAbort) (safe : SafeDiagnostic old.aggregate diagnostic)
    (work : Work) : QueuedRun limits s plan old.aggregate old.cache.entries :=
  ⟨.prepared ⟨adminProposal s plan old.aggregate head tail queue attempt diagnostic safe, old.cache⟩
    (by cases attempt <;> simp [adminProposal]) (by intro _; rfl), work⟩

def oqueuedObserver (limits : Limits) (s : Schema) (plan : RuntimePlan s) (old : OptimizedState limits plan)
    (result : Lowered limits plan.view budget) (positive : 0 < old.aggregate.jobsLeft) (work : Work) :
    QueuedRun limits s plan old.aggregate old.cache.entries :=
  ⟨.prepared ⟨observerProposal s plan old.aggregate result.value positive, result.cache⟩
    (by simp [observerProposal]) (by intro impossible; rcases impossible with h | h <;> contradiction), work⟩

@[simp] theorem oqueuedAdmin_exact (limits : Limits) (s : Schema) (plan : RuntimePlan s) (old : OptimizedState limits plan)
    (head : SubId) (tail : List SubId) (queue : old.aggregate.observers.dirty = head :: tail)
    (attempt : Bool) (diagnostic : Option ExternalAbort) (safe : SafeDiagnostic old.aggregate diagnostic) (work : Work) :
    eraseQueued (oqueuedAdmin limits s plan old head tail queue attempt diagnostic safe work).decision =
      queuedAdmin s plan old.aggregate head tail queue attempt diagnostic safe := rfl

@[simp] theorem oqueuedObserver_exact (limits : Limits) (s : Schema) (plan : RuntimePlan s) (old : OptimizedState limits plan)
    (result : Lowered limits plan.view budget) (positive : 0 < old.aggregate.jobsLeft) (work : Work) :
    eraseQueued (oqueuedObserver limits s plan old result positive work).decision =
      queuedObserver s plan old.aggregate result.value positive := rfl

def oprepareQueuedCore (limits : Limits) (s : Schema) (plan : RuntimePlan s)
    (old : OptimizedState limits plan) (fuel : Nat) : QueuedRun limits s plan old.aggregate old.cache.entries :=
  if stopped : old.aggregate.terminal || !old.aggregate.enabled then
    ⟨.idle (by simp [Aggregate.ready, readiness, stopped]), {}⟩
  else match queue : old.aggregate.observers.dirty with
  | [] => ⟨.idle (by unfold Aggregate.ready readiness; split <;> simp_all), {}⟩
  | head :: tail =>
    if positive : 0 < old.aggregate.jobsLeft then
      match recordFound : old.aggregate.staged.subscriptions.records.find? (fun record => record.id == head),
          valueFound : old.aggregate.observers.values.find? (fun value => value.subId == head) with
      | some record, some value =>
        if admitted : DeclOK old.aggregate.staged.canonical.table s.reactions record.declaration then
          let base : OptimizedState limits plan := ⟨administrativeBase old.aggregate head tail queue true, old.cache⟩
          match activated : reactionTxn s plan.reactions record.declaration value.lastAttempted value.lastSeen with
          | .error _ => False.elim (by
              obtain ⟨program, ready⟩ := reaction_on_valid_subscription s plan old.aggregate head record value recordFound valueFound admitted
              simp_all)
          | .ok program =>
            let before : OScratch limits s := ⟨⟨base.aggregate.staged, [], fuel, 0⟩, base.cache⟩
            let txn := orun limits s plan.depth program before
            match executed : txn.result with
            | .error fault => oqueuedAdmin limits s plan old head tail queue true
                (some (sanitize old.aggregate.staged.canonical.table fault)) (fault_diagnostic_safe old.aggregate fault) txn.work
            | .ok (_, scratch) =>
              let actual := orun_ok before scratch () executed
              let settled := olowerAndSettle limits plan.view plan.lowering base.aggregate.staged.subscriptions.next base.aggregate.observers plan.depth scratch
                (run_preserves s plan.depth program before.scratch scratch.scratch () base.aggregate.stagedValid actual).1
              match settled.result with
              | .error fault => oqueuedAdmin limits s plan old head tail queue true
                  (some (sanitize old.aggregate.staged.canonical.table fault)) (fault_diagnostic_safe old.aggregate fault) (txn.work.add settled.work)
              | .ok work => oqueuedObserver limits s plan old work positive (txn.work.add settled.work)
        else oqueuedAdmin limits s plan old head tail queue false none (no_diagnostic_safe old.aggregate) {}
      | _, _ => oqueuedAdmin limits s plan old head tail queue false none (no_diagnostic_safe old.aggregate) {}
    else oqueuedAdmin limits s plan old head tail queue false none (no_diagnostic_safe old.aggregate) {}

-- Full independent-reference decision equality includes diagnostic/queue metadata.
theorem oprepareQueuedCore_exact (limits : Limits) (s : Schema) (plan : RuntimePlan s)
    (old : OptimizedState limits plan) (fuel : Nat) :
    eraseQueued (oprepareQueuedCore limits s plan old fuel).decision = prepareQueuedCore s plan old.aggregate fuel := by
  unfold oprepareQueuedCore prepareQueuedCore
  dsimp only
  split
  · rfl
  · split <;> rename_i queue
    all_goals
      symm
      split <;> rename_i refQueue
      all_goals
        have same := queue.symm.trans refQueue
        cases same
        try rfl
    symm
    rename_i head tail
    split <;> try simp_all
    · rename_i positive stopped
      try simp only [positive, ↓reduceDIte]
      split <;> try simp_all
      · rename_i record value recordFound valueFound
        symm
        split
        · rename_i refRecord refValue refRecordEq refValueEq
          have sameR := recordFound.symm.trans refRecordEq
          have sameV := valueFound.symm.trans refValueEq
          cases sameR
          cases sameV
          symm
          split <;> try simp_all
          · rename_i admitted
            split
            · contradiction
            · rename_i program activated
              symm
              split <;> rename_i refActivated
              all_goals
                have same := activated.symm.trans refActivated
                cases same
                try contradiction
              symm
              let before : OScratch limits s := ⟨⟨(administrativeBase old.aggregate head tail queue true).staged, [], fuel, 0⟩, old.cache⟩
              split
              · rename_i fault executed
                change (orun limits s plan.depth program before).result = .error fault at executed
                have eq := orun_exact limits s plan.depth program before
                simp only [eraseTxn, executed, Except.map] at eq
                symm
                split <;> rename_i refEq
                all_goals
                  have same := eq.trans refEq
                  cases same
                  try rfl
              · rename_i unit scratch executed
                cases unit
                change (orun limits s plan.depth program before).result = .ok ((), scratch) at executed
                have actual := orun_ok before scratch () executed
                symm
                split <;> rename_i refEq
                all_goals
                  have same := actual.symm.trans refEq
                  cases same
                symm
                have eq := olowerAndSettle_exact limits plan.view plan.lowering
                  (administrativeBase old.aggregate head tail queue true).staged.subscriptions.next
                  (administrativeBase old.aggregate head tail queue true).observers plan.depth scratch
                  (run_preserves s plan.depth program before.scratch scratch.scratch ()
                    (administrativeBase old.aggregate head tail queue true).stagedValid actual).1
                split <;> rename_i completed
                all_goals
                  simp only [eraseLower, completed, Except.map] at eq
                  symm
                  split <;> rename_i refEq
                  all_goals
                    have same := eq.trans refEq
                    cases same
                    try rfl
        · simp_all
def oprepareQueued (limits : Limits) (s : Schema) (plan : RuntimePlan s)
    (old : OptimizedState limits plan) (fuel : Nat) : DecisionRun limits s plan old.aggregate :=
  let result := oprepareQueuedCore limits s plan old fuel
  let decision := match result.decision with
    | .prepared proposal _ _ => ODecision.prepared proposal
    | .idle _ => if old.aggregate.terminal || !old.aggregate.enabled then .halted else .deferred
  ⟨decision, result.work⟩

theorem oprepareQueued_exact (limits : Limits) (s : Schema) (plan : RuntimePlan s)
    (old : OptimizedState limits plan) (fuel : Nat) :
    eraseDecision (oprepareQueued limits s plan old fuel).decision = prepareQueued s plan old.aggregate fuel := by
  unfold oprepareQueued prepareQueued
  dsimp only
  split <;> rename_i decisionEq
  all_goals
    have eq := oprepareQueuedCore_exact limits s plan old fuel
    rw [decisionEq] at eq
    symm
    split <;> rename_i refEq
    all_goals
      have same := eq.trans refEq
      cases same
      try rfl
  cases stopped : old.aggregate.terminal || !old.aggregate.enabled <;> rfl

def orunQueued (limits : Limits) (s : Schema) (plan : RuntimePlan s)
    (old : OptimizedState limits plan) (accept : Bool) (fuel : Nat) : OReport limits plan :=
  oapplyHost old accept (oprepareQueued limits s plan old fuel)

theorem orunQueued_exact (limits : Limits) (s : Schema) (plan : RuntimePlan s)
    (old : OptimizedState limits plan) (accept : Bool) (fuel : Nat) :
    eraseReport (orunQueued limits s plan old accept fuel) = runQueued s plan old.aggregate accept fuel := by
  rw [orunQueued, oapplyHost_exact, oprepareQueued_exact]
  rfl
end Lakeport.AppMemo
