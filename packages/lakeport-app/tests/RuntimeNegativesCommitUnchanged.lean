import Lakeport.App.Gates
open Lakeport Lakeport.App Lakeport.Signals ViewApi
variable (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan)
example (proposal : Proposal s plan old) :
    (applyHost old true (.prepared proposal)).state.commitId.value = old.commitId.value := by
  rw [accepted_commit_once old proposal]
  omega
