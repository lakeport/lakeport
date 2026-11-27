import Deferred.Surface
import Domain.Analytics
import_css StudioCss from "./AnalyticsStudio.css"
/-!
# `Components.AnalyticsStudio` — Deferred `.lp` TSX Cohort Analytics Studio

Compiled into `chunk-deferred.wasm` alongside `Domain.Analytics` and instantiated on demand when
the user navigates to `/analytics`.
-/
namespace Components.AnalyticsStudio
open LakeportStyle Deferred.Surface Domain.Analytics

abbrev AV := StyledView AppEvent AppField

def findSelectedOrFirst (selectedId : Nat) (rows : List CohortProjection) : Option CohortProjection :=
  match rows.find? (fun r => r.id == selectedId) with
  | some c => some c
  | none => rows.head?

def cohortRowView (selectedId : Nat) (c : CohortProjection) : KeyedView AppEvent AppField :=
  <div key={c.id} class={StudioCss.cohortRow} data-selected={c.id == selectedId} data-cohort-id={s!"{c.id}"}>
    <div class={StudioCss.cohortMeta}>
      <p class={StudioCss.cohortName}>{c.name} · {c.segment}</p>
      <p class={StudioCss.cohortStats}>
        Start ${c.startingArrK}k → Projected ${c.projectedArrK}k · Risk-adj ${c.riskAdjustedArrK}k · NDR {c.netRetentionPct}% · Health {c.healthScore}/100
      </p>
    </div>
    <button class={StudioCss.ctrlBtn} data-active={c.id == selectedId}
            data-action={s!"select-cohort-{c.id}"}
            onClick={AppEvent.analytics (.selectCohort c.id)}>
      {if c.id == selectedId then "Selected Cohort" else "Inspect Cohort"}
    </button>
  </div>

def cohortDetailView (analystNote : String) : Option CohortProjection → Option AV
  | some c =>
    some
      <div class={StudioCss.detailBox} data-selected-cohort={s!"{c.id}"}>
        <p class={StudioCss.cohortName}>
          Selected Spotlight: {c.name} · Payback {c.paybackMonths} months · Risk-Adj ${c.riskAdjustedArrK}k
        </p>
        <div class={StudioCss.noteRow}>
          <input class={StudioCss.noteInput} label="Analyst forecast note"
                 placeholder="Record scenario assumption or sign-off note…"
                 value={analystNote} field={AppField.analystNote} />
          <span data-analyst-note-preview="true">
            {if analystNote.isEmpty then "No analyst note recorded" else s!"Note: {analystNote}"}
          </span>
        </div>
      </div>
  | none => none

def renderStudio (scenarioId horizonQuarters : Nat) (enterpriseOnly : Bool)
    (sweepCount selectedCohort : Nat) (analystNote : String) : AV :=
  let summary := evaluateAnalytics scenarioId horizonQuarters enterpriseOnly sweepCount
  let activeCohort := findSelectedOrFirst selectedCohort summary.cohorts
  <main class={StudioCss.studio} data-surface="analytics-studio">
    <section class={StudioCss.banner}>
      <div class={StudioCss.bannerText}>
        <p class={StudioCss.kicker}>Deferred WebAssembly Chunk · Domain.Analytics + Components.AnalyticsStudio</p>
        <h2 class={StudioCss.heading}>Cohort Retention &amp; ARR Sensitivity Studio</h2>
        <p class={StudioCss.sub} data-analytics-formula="true">{summary.scenarioFormula}</p>
      </div>
      <div class={StudioCss.btnGroup}>
        <button class={StudioCss.ctrlBtn} data-active={true} data-action="run-sweep"
                onClick={AppEvent.analytics .runSweep}>
          Run Sensitivity Sweep ({sweepCount})
        </button>
        <button class={StudioCss.ctrlBtn} data-action="reset-sweep"
                onClick={AppEvent.analytics .resetSweep}>
          Reset Sweep
        </button>
      </div>
    </section>

    <section class={StudioCss.controlsBar}>
      <div class={StudioCss.btnGroup}>
        <button class={StudioCss.ctrlBtn} data-scenario="0" data-active={scenarioId == 0}
                onClick={AppEvent.analytics (.selectScenario 0)}>
          Baseline Plan
        </button>
        <button class={StudioCss.ctrlBtn} data-scenario="1" data-active={scenarioId == 1}
                onClick={AppEvent.analytics (.selectScenario 1)}>
          Expansion Velocity
        </button>
        <button class={StudioCss.ctrlBtn} data-scenario="2" data-active={scenarioId == 2}
                onClick={AppEvent.analytics (.selectScenario 2)}>
          Stress Downside
        </button>
      </div>
      <div class={StudioCss.btnGroup}>
        <button class={StudioCss.ctrlBtn} data-horizon="4" data-active={horizonQuarters == 4}
                onClick={AppEvent.analytics (.setHorizon 4)}>
          4Q Horizon
        </button>
        <button class={StudioCss.ctrlBtn} data-horizon="8" data-active={horizonQuarters == 8}
                onClick={AppEvent.analytics (.setHorizon 8)}>
          8Q Horizon
        </button>
        <button class={StudioCss.ctrlBtn} data-horizon="12" data-active={horizonQuarters == 12}
                onClick={AppEvent.analytics (.setHorizon 12)}>
          12Q Horizon
        </button>
        <button class={StudioCss.ctrlBtn} data-action="toggle-enterprise" data-active={enterpriseOnly}
                onClick={AppEvent.analytics .toggleEnterpriseOnly}>
          {if enterpriseOnly then "Enterprise Only ✓" else "All Segments"}
        </button>
      </div>
    </section>

    <section class={StudioCss.metricsGrid}>
      <div class={StudioCss.metricCard}>
        <p class={StudioCss.metricLabel}>Projected ARR</p>
        <p class={StudioCss.metricValue} data-analytics-kpi="projected-arr">${summary.totalProjectedArrK}k</p>
        <p class={StudioCss.metricSub}>From ${summary.totalStartArrK}k starting base</p>
      </div>
      <div class={StudioCss.metricCard}>
        <p class={StudioCss.metricLabel}>Risk-Adjusted ARR</p>
        <p class={StudioCss.metricValue} data-analytics-kpi="risk-arr">${summary.totalRiskAdjustedArrK}k</p>
        <p class={StudioCss.metricSub}>Scenario: {summary.scenarioName}</p>
      </div>
      <div class={StudioCss.metricCard}>
        <p class={StudioCss.metricLabel}>Weighted Net Retention</p>
        <p class={StudioCss.metricValue} data-analytics-kpi="ndr">{summary.weightedNetRetentionPct}%</p>
        <p class={StudioCss.metricSub}>Proved quarterly retention bound</p>
      </div>
      <div class={StudioCss.metricCard}>
        <p class={StudioCss.metricLabel}>Portfolio Health</p>
        <p class={StudioCss.metricValue} data-analytics-kpi="health">{summary.avgHealthScore} / 100</p>
        <p class={StudioCss.metricSub}>{summary.cohorts.length} active cohorts modeled</p>
      </div>
    </section>

    <section class={StudioCss.cohortPanel}>
      <div class={StudioCss.cohortList}>
        {summary.cohorts.map (cohortRowView selectedCohort)}
      </div>
      {cohortDetailView analystNote activeCohort}
    </section>
  </main>

def buildSlot (scenarioId horizonQuarters : Nat) (enterpriseOnly : Bool)
    (sweepCount selectedCohort : Nat) (analystNote : String) (revision : Nat) : DeferredSlot :=
  { scenarioId
    horizonQuarters
    enterpriseOnly
    sweepCount
    selectedCohort
    analystNote
    revision
    renderedView := renderStudio scenarioId horizonQuarters enterpriseOnly sweepCount selectedCohort analystNote }

def initSlot (_ : Unit) : DeferredSlot :=
  buildSlot 0 4 false 0 101 "" 1

def applyAnalyticsEvent (slot : DeferredSlot) (act : AnalyticsAction) : DeferredSlot :=
  let rev := nextRevision slot.revision
  match act with
  | .selectScenario sid =>
    buildSlot sid slot.horizonQuarters slot.enterpriseOnly slot.sweepCount slot.selectedCohort slot.analystNote rev
  | .setHorizon q =>
    buildSlot slot.scenarioId q slot.enterpriseOnly slot.sweepCount slot.selectedCohort slot.analystNote rev
  | .toggleEnterpriseOnly =>
    buildSlot slot.scenarioId slot.horizonQuarters (!slot.enterpriseOnly) slot.sweepCount slot.selectedCohort slot.analystNote rev
  | .runSweep =>
    buildSlot slot.scenarioId slot.horizonQuarters slot.enterpriseOnly (slot.sweepCount + 1) slot.selectedCohort slot.analystNote rev
  | .resetSweep =>
    buildSlot slot.scenarioId slot.horizonQuarters slot.enterpriseOnly 0 slot.selectedCohort slot.analystNote rev
  | .selectCohort cid =>
    buildSlot slot.scenarioId slot.horizonQuarters slot.enterpriseOnly slot.sweepCount cid slot.analystNote rev

def applyAnalyticsNote (slot : DeferredSlot) (note : String) : DeferredSlot :=
  buildSlot slot.scenarioId slot.horizonQuarters slot.enterpriseOnly slot.sweepCount slot.selectedCohort note (nextRevision slot.revision)

end Components.AnalyticsStudio
