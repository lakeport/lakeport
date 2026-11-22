import ConsumerPositiveClaims
open ConsumerPositiveClaims ReactiveApp Lakeport.App
example : decodeEvent viewPlan (canonical AppSlice.initial) Routes.eventCode
    (Routes.eventTerm stale) = .ok stale := by rfl
