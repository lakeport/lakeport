import Lakeport.App.Gates
open Lakeport Lakeport.App Lakeport.Signals ViewApi
variable (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan)
example : (applyHost old true (.deferred : Decision s plan old)).inputConsumed = true := by rfl
