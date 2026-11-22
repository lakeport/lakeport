import Lakeport.App.Gates
open Lakeport Lakeport.App Lakeport.Signals ViewApi
variable (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan)
example (proposal : Proposal s plan old) (admin : proposal.kind = .adminConsumed ∨ proposal.kind = .skipped) :
    (applyHost old true (.prepared proposal)).commands = [.unit] := by
  obtain ⟨head, tail, queue, state, tree, removed, commands, commit, jobs⟩ := administrative_consumed_contract s plan old proposal admin
  rw [commands]
  rfl
