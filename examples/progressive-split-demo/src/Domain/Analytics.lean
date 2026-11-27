import Deferred.Surface
/-!
# `Domain.Analytics` — Deferred compiled-Lean cohort forecasting & sensitivity engine

All functions in this module are compiled into `chunk-deferred.wasm` and are unreachable during
`/` startup. Every runtime entry point takes explicit parameters so Lean's module initializer
(`initialize_Domain_Analytics`) performs zero eager allocations at boot.
-/
namespace Domain.Analytics
open Deferred.Surface

structure CohortSeed where
  id : Nat
  name : String
  segment : String
  enterprise : Bool
  startingArrK : Nat
  quarterlyRetentionBps : Nat
  expansionBps : Nat
  grossMarginPct : Nat
  deriving DecidableEq

structure CohortProjection where
  id : Nat
  name : String
  segment : String
  enterprise : Bool
  startingArrK : Nat
  projectedArrK : Nat
  netRetentionPct : Nat
  riskAdjustedArrK : Nat
  paybackMonths : Nat
  healthScore : Nat
  deriving DecidableEq

structure AnalyticsSummary where
  scenarioName : String
  scenarioFormula : String
  totalStartArrK : Nat
  totalProjectedArrK : Nat
  totalRiskAdjustedArrK : Nat
  weightedNetRetentionPct : Nat
  avgHealthScore : Nat
  cohorts : List CohortProjection
  deriving DecidableEq

def clampPct (n : Nat) : Nat :=
  min n 100

theorem clampPct_le_100 (n : Nat) : clampPct n ≤ 100 :=
  Nat.min_le_right n 100

/-- Apply one quarter of retention (`retBps ≤ 10000`) before expansion. -/
def retainQuarter (arrK retBps : Nat) : Nat :=
  (arrK * min retBps 10000) / 10000

theorem retainQuarter_le_input (arrK retBps : Nat) :
    retainQuarter arrK retBps ≤ arrK := by
  unfold retainQuarter
  have hle : min retBps 10000 ≤ 10000 := Nat.min_le_right retBps 10000
  have hmul : arrK * min retBps 10000 ≤ 10000 * arrK := by
    rw [Nat.mul_comm 10000 arrK]
    exact Nat.mul_le_mul_left arrK hle
  exact Nat.div_le_of_le_mul hmul

def scenarioExpansionDeltaBps (scenarioId : Nat) : Nat :=
  match scenarioId with
  | 0 => 180
  | 1 => 460
  | _ => 40

def scenarioRiskHaircutBps (scenarioId : Nat) : Nat :=
  match scenarioId with
  | 0 => 450
  | 1 => 250
  | _ => 1150

def scenarioLabel (scenarioId : Nat) : String :=
  match scenarioId with
  | 0 => "Baseline Plan"
  | 1 => "Expansion Velocity"
  | _ => "Stress Downside"

def scenarioFormulaText (scenarioId horizon sweeps : Nat) : String :=
  s!"{scenarioLabel scenarioId} · {horizon}Q compound horizon · {sweeps} sensitivity sweeps"

/-- Deterministic sensitivity sweep bonus bounded in `[0, 320]` bps. -/
def sweepStressAdjustmentBps (sweepCount cohortId : Nat) : Nat :=
  match sweepCount with
  | 0 => 0
  | n + 1 => ((n * 73 + cohortId * 41 + 19) % 321)

theorem sweepStressAdjustmentBps_le_320 (sweepCount cohortId : Nat) :
    sweepStressAdjustmentBps sweepCount cohortId ≤ 320 := by
  cases sweepCount with
  | zero => exact Nat.zero_le 320
  | succ n => exact Nat.le_of_lt_succ (Nat.mod_lt (n * 73 + cohortId * 41 + 19) (by decide))

/-- Compound `quarters` of retention + scenario expansion + sensitivity adjustment. -/
def compoundArrK (arrK retBps expBps scenarioId sweepCount cohortId : Nat) : Nat → Nat
  | 0 => arrK
  | q + 1 =>
    let retained := retainQuarter arrK retBps
    let effExp := expBps + scenarioExpansionDeltaBps scenarioId + sweepStressAdjustmentBps sweepCount (cohortId + q)
    let expanded := retained + (arrK * effExp) / 10000
    compoundArrK expanded retBps expBps scenarioId sweepCount cohortId q

def computeHealthScore (netRetPct marginPct haircutBps : Nat) : Nat :=
  let raw := (netRetPct * 6 + marginPct * 4) / 10
  let penalty := haircutBps / 100
  clampPct (raw - penalty)

def computePaybackMonths (enterprise : Bool) (marginPct netRetPct : Nat) : Nat :=
  let base := if enterprise then 16 else 11
  let bonus := if netRetPct >= 115 then 3 else if netRetPct >= 105 then 1 else 0
  let marginAdj := if marginPct >= 80 then 2 else 0
  max 4 (base - bonus - marginAdj)

def seedCohorts (_ : Unit) : List CohortSeed := [
  { id := 101, name := "Q1 Global FinServ", segment := "Enterprise · Banking", enterprise := true,
    startingArrK := 1420, quarterlyRetentionBps := 9760, expansionBps := 410, grossMarginPct := 84 },
  { id := 102, name := "Q2 Cloud Platform", segment := "Enterprise · Infra", enterprise := true,
    startingArrK := 1180, quarterlyRetentionBps := 9690, expansionBps := 380, grossMarginPct := 82 },
  { id := 103, name := "Q3 Mid-Market SaaS", segment := "Growth · Commercial", enterprise := false,
    startingArrK := 760, quarterlyRetentionBps := 9420, expansionBps := 290, grossMarginPct := 77 },
  { id := 104, name := "Q4 Regulated Health", segment := "Enterprise · Health", enterprise := true,
    startingArrK := 990, quarterlyRetentionBps := 9810, expansionBps := 350, grossMarginPct := 85 },
  { id := 105, name := "Q4 Developer Teams", segment := "Velocity · PLG", enterprise := false,
    startingArrK := 540, quarterlyRetentionBps := 9310, expansionBps := 340, grossMarginPct := 79 }
]

def projectOneCohort (scenarioId horizon sweeps : Nat) (seed : CohortSeed) : CohortProjection :=
  let proj := compoundArrK seed.startingArrK seed.quarterlyRetentionBps seed.expansionBps scenarioId sweeps seed.id horizon
  let netRetPct := if seed.startingArrK == 0 then 100 else (proj * 100) / seed.startingArrK
  let haircut := scenarioRiskHaircutBps scenarioId
  let riskAdj := (proj * (10000 - min haircut 9000)) / 10000
  let health := computeHealthScore netRetPct seed.grossMarginPct haircut
  let payback := computePaybackMonths seed.enterprise seed.grossMarginPct netRetPct
  { id := seed.id
    name := seed.name
    segment := seed.segment
    enterprise := seed.enterprise
    startingArrK := seed.startingArrK
    projectedArrK := proj
    netRetentionPct := netRetPct
    riskAdjustedArrK := riskAdj
    paybackMonths := payback
    healthScore := health }

def sumStartArr : List CohortProjection → Nat
  | [] => 0
  | c :: cs => c.startingArrK + sumStartArr cs

def sumProjectedArr : List CohortProjection → Nat
  | [] => 0
  | c :: cs => c.projectedArrK + sumProjectedArr cs

def sumRiskAdjustedArr : List CohortProjection → Nat
  | [] => 0
  | c :: cs => c.riskAdjustedArrK + sumRiskAdjustedArr cs

def sumHealth : List CohortProjection → Nat
  | [] => 0
  | c :: cs => c.healthScore + sumHealth cs

def evaluateAnalytics (scenarioId horizonQuarters : Nat) (enterpriseOnly : Bool) (sweepCount : Nat) : AnalyticsSummary :=
  let seeds := (seedCohorts ()).filter fun c => if enterpriseOnly then c.enterprise else true
  let rows := seeds.map (projectOneCohort scenarioId horizonQuarters sweepCount)
  let totalStart := sumStartArr rows
  let totalProj := sumProjectedArr rows
  let totalRisk := sumRiskAdjustedArr rows
  let netRet := if totalStart == 0 then 100 else (totalProj * 100) / totalStart
  let avgH := if rows.isEmpty then 0 else sumHealth rows / rows.length
  { scenarioName := scenarioLabel scenarioId
    scenarioFormula := scenarioFormulaText scenarioId horizonQuarters sweepCount
    totalStartArrK := totalStart
    totalProjectedArrK := totalProj
    totalRiskAdjustedArrK := totalRisk
    weightedNetRetentionPct := netRet
    avgHealthScore := avgH
    cohorts := rows }

def nextRevision (rev : Nat) : Nat :=
  rev + 1

theorem nextRevision_strict_mono (rev : Nat) : rev < nextRevision rev :=
  Nat.lt_succ_self rev

end Domain.Analytics
