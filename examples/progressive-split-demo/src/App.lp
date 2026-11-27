import LakeportRouter
import Routes
import Deferred.Surface
import Domain.Overview
/-!
# `App` — Core `/` Release Readiness shell & progressive route boundary

Compiled into `core.wasm`. Does **not** import `Domain.Analytics` or `Components.AnalyticsStudio`.
Clicking `Analytics Studio (/analytics)` emits a verified outbound `NavCmd` (`push "/analytics"`),
causing `boot.mjs` to fetch, SHA-256 verify, instantiate, and activate `chunk-deferred.wasm` on
demand before dispatching `NAVIGATE "/analytics"`.
-/
namespace App
open Lakeport Lakeport.Signals LakeportStyle LakeportRouter
open Routes Deferred.Surface Domain.Overview
open Lakeport.DataCodec (Bytes)

structure AppState where
  overview : OverviewState
  router : RouterState AppRoute
  deferred : Option DeferredSlot

inductive OutCmd where
  | saveRev (rev : Nat)
  | navPush (url : String)

inductive Msg where
  | saved (rev : Nat)
  | router (msg : RouterMsg)

abbrev AV := StyledView AppEvent AppField

def initialState : AppState where
  overview := Domain.Overview.initial
  router := RouterState.ofRoot .overview
  deferred := none

def encodeOutCmd : OutCmd → Except LakeportStyle.CommandError Bytes
  | .saveRev rev => Named.natCommandImage (.nat rev)
  | .navPush url =>
    (DataCodec.encodePayload LakeportRouter.routerLimits
      ⟨0, .prod .nat .string, .pair (.nat 1) (.string url)⟩).mapError .codec

def applyNavigateRoute (s : AppState) (r : AppRoute) : AppState :=
  { s with router := navigateAppRoute s.router r }

def applyNavigateUrl (s : AppState) (url : String) : AppState :=
  match parseLocation url with
  | some loc =>
    let next := applyNavigateRoute s loc.route
    { next with router := next.router.withLocation loc }
  | none => s

def applyBackStep (s : AppState) : AppState :=
  { s with router := s.router.applyBack }

def applyAppEvent (s : AppState) : AppEvent → AppState × List OutCmd
  | .overview ev =>
    let (ov', revs) := Domain.Overview.applyEvent s.overview ev
    ({ s with overview := ov' }, revs.map OutCmd.saveRev)
  | .analytics _ =>
    (s, [])
  | .goOverview =>
    (applyNavigateRoute s .overview, [OutCmd.navPush "/"])
  | .requestAnalytics =>
    match s.deferred with
    | some _ => (applyNavigateRoute s .analytics, [OutCmd.navPush "/analytics"])
    | none => (s, [OutCmd.navPush "/analytics"])
  | .stepBack =>
    (applyBackStep s, [])

def applyAppEdit (s : AppState) (f : AppField) (text : String) : Option (AppState × List OutCmd) :=
  (Domain.Overview.applyEdit s.overview f text).map fun (ov', revs) =>
    ({ s with overview := ov' }, revs.map OutCmd.saveRev)

def filterChip (cur : FilterKind) (target : FilterKind) (label : String) (cnt : Nat) : AV :=
  <button class="ps-chip" data-active={cur == target} onClick={AppEvent.overview (.setFilter target)}>
    {label} · {cnt}
  </button>

def gateRowView (g : ReleaseGate) : KeyedView AppEvent AppField :=
  <div key={g.id} class="ps-gate-row" data-verified={g.verified} data-gate-id={s!"{g.id}"}>
    <div class="ps-gate-info">
      <p class="ps-gate-title">{g.title}</p>
      <p class="ps-gate-meta">
        Owner: {g.owner} · {if g.critical then "Critical gate" else "Standard gate"} · {if g.verified then "Verified ✓" else "Pending"}
      </p>
    </div>
    <button class="ps-btn" data-action="toggle-gate" onClick={AppEvent.overview (.toggleGate g.id)}>
      {if g.verified then "Reopen" else "Mark Verified"}
    </button>
  </div>

def draftErrorView : Option String → Option AV
  | some err => some <p class="ps-error">{err}</p>
  | none => none

def overviewMainView (ov : OverviewState) (deferredReady : Bool) : AV :=
  let vis := visibleGates ov
  let total := ov.gates.length
  let verified := countVerified ov.gates
  let pending := countPending ov.gates
  let critical := countCritical ov.gates
  <main class="ps-main" data-surface="overview">
    <section class="ps-card">
      <div class="ps-kpi-grid">
        <div class="ps-kpi">
          <p class="ps-kpi-label">Verified Gates</p>
          <p class="ps-kpi-value" data-kpi="verified">{verified} / {total}</p>
          <p class="ps-kpi-note">Kernel-checked countVerified ≤ total</p>
        </div>
        <div class="ps-kpi">
          <p class="ps-kpi-label">Pending Items</p>
          <p class="ps-kpi-value" data-kpi="pending">{pending}</p>
          <p class="ps-kpi-note">{critical} critical release gates</p>
        </div>
        <div class="ps-kpi">
          <p class="ps-kpi-label">Deferred Analytics Chunk</p>
          <p class="ps-kpi-value" data-kpi="chunk-state">
            {if deferredReady then "Instantiated" else "Unloaded (Lazy)"}
          </p>
          <p class="ps-kpi-note">
            {if deferredReady then "chunk-deferred.wasm active in table" else "0 bytes fetched on /"}
          </p>
        </div>
      </div>
    </section>

    <section class="ps-card">
      <div class="ps-composer">
        <input class="ps-input" label="New release gate" placeholder="Add a release readiness gate…"
               value={ov.draftTitle} field={AppField.newGateTitle} error={ov.draftError}
               data-invalid={ov.draftError.isSome} onKeyDown={AppEvent.overview .addGate} />
        <button class="ps-btn ps-btn-primary" data-action="add-gate" onClick={AppEvent.overview .addGate}>
          Add Gate
        </button>
      </div>
      {draftErrorView ov.draftError}

      <div class="ps-toolbar">
        <input class="ps-input" label="Filter gates" placeholder="Search gate title or owner…"
               value={ov.searchQuery} field={AppField.searchQuery} />
        {filterChip ov.filter .all "All" total}
        {filterChip ov.filter .pendingOnly "Pending" pending}
        {filterChip ov.filter .criticalOnly "Critical" critical}
        <button class="ps-btn" disabled={verified == 0} data-action="clear-verified"
                onClick={AppEvent.overview .clearVerified}>
          Archive Verified
        </button>
      </div>

      <div class="ps-gate-list">
        {vis.map gateRowView}
        {showIf vis.isEmpty <p class="ps-empty">No release gates match the active filter.</p>}
      </div>
    </section>
  </main>

def unmountedAnalyticsFallback : AV :=
  <main class="ps-main" data-surface="analytics-pending">
    <section class="ps-card">
      <p class="ps-empty">Deferred analytics module is not yet mounted. Activate /analytics to load chunk-deferred.wasm.</p>
    </section>
  </main>

def headerView (s : AppState) : AV :=
  let onAnalytics := s.router.activeRoute == .analytics
  let saving := isSaving s.overview
  <header class="ps-header">
    <div class="ps-header-top">
      <div class="ps-brand">
        <h1 class="ps-title">Release Readiness &amp; Cohort Analytics</h1>
        <p class="ps-subtitle">
          Compiled Lean 4 WebAssembly · Progressive Split-Wasm Architecture
        </p>
      </div>
      <div class="ps-status-row">
        <span class="ps-pill" data-tone="deferred" data-deferred-mounted={s.deferred.isSome}>
          {if s.deferred.isSome then "Analytics Chunk: Mounted" else "Analytics Chunk: Deferred"}
        </span>
        <span class="ps-pill" data-tone="ready" data-save-state={if saving then "saving" else "saved"}>
          {if saving then "Syncing revision…" else "State synchronized"}
        </span>
      </div>
    </div>
    <div class="ps-nav">
      <div class="ps-nav-tabs">
        <button class="ps-tab-btn" data-route-tab="overview" data-active={!onAnalytics}
                onClick={AppEvent.goOverview}>
          Release Overview (/)
        </button>
        <button class="ps-tab-btn" data-route-tab="analytics" data-active={onAnalytics}
                onClick={AppEvent.requestAnalytics}>
          Analytics Studio (/analytics)
        </button>
      </div>
      <span class="ps-pill" data-current-route={displayPath s.router.activeRoute}>
        Route: {displayPath s.router.activeRoute} · LawfulUrlCodec {if roundTripVerified s.router.activeRoute then "✓" else "!"}
      </span>
    </div>
  </header>

def activeRouteView (s : AppState) : AV :=
  match s.router.activeRoute with
  | .overview => overviewMainView s.overview s.deferred.isSome
  | .analytics =>
    match s.deferred with
    | some slot => slot.renderedView
    | none => unmountedAnalyticsFallback

def appView (s : AppState) : AV :=
  <RouterShell url={displayPath s.router.activeRoute} canBack={s.router.canGoBack}>
    <div class="ps-shell">
      {headerView s}
      {activeRouteView s}
      <footer class="ps-footer">
        Lakeport Progressive Split-Wasm · Core route (/) runs before chunk-deferred.wasm is fetched.
      </footer>
    </div>
  </RouterShell>

def decodeNamed (id : Nat) (bytes : Bytes) : Except InboundError Msg :=
  if id == 1 then (Named.decodeNat bytes).map Msg.saved
  else match decodeRouterNamed? id bytes with
    | some r => r.map Msg.router
    | none => .error (.codec .badTag)

def totalCommitRev (s : AppState) : Nat :=
  s.overview.commitRev + (match s.deferred with | some d => d.revision | none => 0)

def app : StyledApp AppState Msg AppEvent AppField OutCmd where
  initial := fun _ => initialState
  view := appView
  handleEvent := fun s handler event => match event with
    | ⟨.click, _⟩ => some (applyAppEvent s handler)
    | ⟨.keyDown, key⟩ =>
      if key.«repeat» then none
      else if key.key == "Enter" then some (applyAppEvent s handler)
      else none
    | _ => none
  edit := applyAppEdit
  message := fun s m => match m with
    | .saved rev => ({ s with overview := applyAck s.overview rev }, [])
    | .router (.navigate url) => (applyNavigateUrl s url, [])
    | .router .back => (applyBackStep s, [])
  decodeNamed := decodeNamed
  commandImage := fun _ => encodeOutCmd
  appCommit := totalCommitRev
  descriptor := "progressive-split-demo/1"

end App
