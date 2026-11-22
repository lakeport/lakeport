import Lakeport.App.Gates
open Lakeport Lakeport.App Lakeport.Signals ViewApi
variable (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan)
example (head : SubId) (tail : List SubId) (queue : old.observers.dirty = head :: tail) :
    (administrativeBase old head tail queue true).observers.dirty = head :: tail := by rfl
