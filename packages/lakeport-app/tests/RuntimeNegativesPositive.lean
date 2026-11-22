import Lakeport.App.Gates
open Lakeport Lakeport.App Lakeport.Signals ViewApi
variable (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan)
example (proposal : Proposal s plan old) :
    (applyHost old true (.prepared proposal)).state.commitId.value = old.commitId.value + 1 :=
  accepted_commit_once old proposal
example : (applyHost old true (.deferred : Decision s plan old)).inputConsumed = false := rfl
example (head : SubId) (tail : List SubId) (queue : old.observers.dirty = head :: tail) :
    (administrativeBase old head tail queue true).observers.dirty = tail := rfl
example (proposal : Proposal s plan old) (skipped : proposal.kind = .skipped) :
    (applyHost old true (.prepared proposal)).state.observers.values = old.observers.values :=
  skipped_attempted_unchanged s plan old proposal skipped
example (state : Canonical s) (handle : RawHandle) (budget : Nat) (result : TargetRead s state handle budget) :
    result.remaining ≤ budget := result.bound
example (key : SubKey) : ¬ Durable s.declarations (subKeyCode key) := subKey_not_durable s.declarations key
example (proposal : Proposal s plan old) (admin : proposal.kind = .adminConsumed ∨ proposal.kind = .skipped) :
    (applyHost old true (.prepared proposal)).commands = [] := by
  obtain ⟨head, tail, queue, state, tree, removed, commands, commit, jobs⟩ := administrative_consumed_contract s plan old proposal admin
  exact commands
