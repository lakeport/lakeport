import Lakeport.App.Gates
open Lakeport Lakeport.App Lakeport.Signals ViewApi
variable (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan)
example (state : Canonical s) (handle : RawHandle) (budget : Nat) (result : TargetRead s state handle budget) :
    budget < result.remaining := by
  have bound := result.bound
  omega
