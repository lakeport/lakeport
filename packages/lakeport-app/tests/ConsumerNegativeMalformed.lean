import ConsumerPositiveClaims
open ConsumerPositiveClaims ReactiveApp Lakeport.App Lakeport.Signals
example : decodeEvent viewPlan (canonical AppSlice.initial) Routes.eventCode .unit =
    .ok current := by rfl
