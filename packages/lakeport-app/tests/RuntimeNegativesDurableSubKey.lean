import Lakeport.App.Gates
open Lakeport Lakeport.App Lakeport.Signals ViewApi
variable (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan)
example (key : SubKey) : durableCheck s.declarations (subKeyCode key) = true := by
  simp [durableCheck, subKeyCode, localSafe]
