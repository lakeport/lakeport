import LakeportStyle
/-!
# `Deferred.Surface` — Shared boundary types between core `/` shell and deferred `/analytics`

Contains only passive data records and event/field tags so `App` never imports `Domain.Analytics`
or `Components.AnalyticsStudio`. All analytics forecasting math and view construction reside in
the deferred WebAssembly chunk.
-/
namespace Deferred.Surface

inductive AppField where
  | newGateTitle
  | searchQuery
  | analystNote
  deriving DecidableEq, Inhabited

inductive FilterKind where
  | all
  | pendingOnly
  | criticalOnly
  deriving DecidableEq, Inhabited

inductive OverviewEvent where
  | setFilter (kind : FilterKind)
  | toggleGate (id : Nat)
  | addGate
  | clearVerified
  deriving DecidableEq

inductive AnalyticsAction where
  | selectScenario (id : Nat)
  | setHorizon (quarters : Nat)
  | toggleEnterpriseOnly
  | runSweep
  | resetSweep
  | selectCohort (id : Nat)
  deriving DecidableEq

inductive AppEvent where
  | overview (e : OverviewEvent)
  | analytics (a : AnalyticsAction)
  | goOverview
  | requestAnalytics
  | stepBack
  deriving DecidableEq

/-- Passive state and pre-rendered view slot populated only after `chunk-deferred.wasm` is loaded. -/
structure DeferredSlot where
  scenarioId : Nat
  horizonQuarters : Nat
  enterpriseOnly : Bool
  sweepCount : Nat
  selectedCohort : Nat
  analystNote : String
  revision : Nat
  renderedView : LakeportStyle.StyledView AppEvent AppField

end Deferred.Surface
