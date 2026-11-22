import LakeportAppMemo.Lower
namespace Lakeport.AppMemo
open App Signals Memo.Bounded
variable {s : Schema} {limits : Limits} {plan : RuntimePlan s}

structure OptimizedState (limits : Limits) (plan : RuntimePlan s) where
  aggregate : Aggregate plan
  cache : VCache limits s aggregate.staged.canonical

structure OProposal (limits : Limits) (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan) where
  proposal : Proposal s plan old
  cache : VCache limits s proposal.prepared.state.staged.canonical

inductive ODecision (limits : Limits) (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan) where
  | prepared (proposal : OProposal limits s plan old)
  | rejected (diagnostic : ExternalAbort)
  | deferred
  | halted

def eraseDecision : ODecision limits s plan old → Decision s plan old
  | .prepared p => .prepared p.proposal
  | .rejected d => .rejected d
  | .deferred => .deferred
  | .halted => .halted

structure DecisionRun (limits : Limits) (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan) where
  decision : ODecision limits s plan old
  work : Work

structure OReport (limits : Limits) (plan : RuntimePlan s) where
  state : OptimizedState limits plan
  commands : List Term
  disposition : Disposition
  diagnostic : Option ExternalAbort
  inputConsumed : Bool
  work : Work

def eraseReport (report : OReport limits plan) : Report plan :=
  ⟨report.state.aggregate, report.commands, report.disposition, report.diagnostic, report.inputConsumed⟩

def oapplyHost (old : OptimizedState limits plan) (accept : Bool)
    (attempt : DecisionRun limits s plan old.aggregate) : OReport limits plan :=
  match attempt.decision with
  | .prepared p => if accept then
      ⟨⟨p.proposal.prepared.state, p.cache⟩, p.proposal.prepared.commands,
        acceptedDisposition p.proposal.kind, p.proposal.diagnostic, p.proposal.kind == .external, attempt.work⟩
    else ⟨old, [], .hostRejected, none, false, attempt.work⟩
  | .rejected diagnostic => ⟨old, [], .rejected, some diagnostic, true, attempt.work⟩
  | .deferred => ⟨old, [], .deferred, none, false, attempt.work⟩
  | .halted => ⟨old, [], .halted, none, false, attempt.work⟩

theorem oapplyHost_exact (old : OptimizedState limits plan) (accept : Bool)
    (attempt : DecisionRun limits s plan old.aggregate) :
    eraseReport (oapplyHost old accept attempt) = applyHost old.aggregate accept (eraseDecision attempt.decision) := by
  cases attempt with
  | mk decision work => cases decision <;> cases accept <;> rfl

theorem oapplyHost_exact_old (old : OptimizedState limits plan) (accept : Bool)
    (attempt : DecisionRun limits s plan old.aggregate)
    (denied : (oapplyHost old accept attempt).disposition = .rejected ∨
      (oapplyHost old accept attempt).disposition = .deferred ∨
      (oapplyHost old accept attempt).disposition = .halted ∨
      (oapplyHost old accept attempt).disposition = .hostRejected) :
    (oapplyHost old accept attempt).state = old := by
  cases attempt with
  | mk decision work =>
    cases decision with
    | rejected diagnostic => rfl
    | deferred => rfl
    | halted => rfl
    | prepared p =>
      cases accept with
      | false => rfl
      | true => cases kind : p.proposal.kind <;> simp [oapplyHost, acceptedDisposition, kind] at denied
end Lakeport.AppMemo
