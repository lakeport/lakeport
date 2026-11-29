import LakeportStyle.Memo
import LakeportAppMemo

/-!
# `LakeportStyle.Reactive` — Fine-Grained Reactive/Memo Engine for Production Views

Connects the proved reactive/memo core (`Lakeport.Signals`, `Lakeport.Memo`,
`Lakeport.AppMemo`, `LakeportStyle.MemoCell`, `LakeportStyle.MemoKeyedList`) and
the component runtime (`ViewApi.ComponentStore`, `LifecycleIntent`, `LayoutChannel`,
`ErrorBoundary`) into a pure, deterministic incremental state container with
kernel-proved observational equivalence to full re-render (`0 sorryAx`).

Three complementary layers are provided:
1. **`ReactiveViewState`:** Single-slice memoized view + component-local slot store +
   lifecycle hook reconciliation + synchronous `LayoutChannel` + subtree `ErrorBoundary`
   registry. On any state transition whose projected view slice `project d` is unchanged,
   the cached `MemoCell` is reused pointer-identically (`0` re-renders, `0` lifecycle churn).
2. **`KeyedReactiveViewState`:** Two-level incremental view combining a `MemoKeyedList`
   row memoizer (reusing unchanged rows in `O(1)` lockstep) with an outer `MemoCell` shell.
3. **`SignalMemoEngine`:** Direct production wrapper over `Lakeport.AppMemo.OptimizedState`
   (`VCache`, `oinitializeApp`, `ostepExternal`, `orunQueued`) carrying kernel-proved
   observational equivalence to unmemoized `Lakeport.App` execution.
-/

namespace LakeportStyle

/-! ## 1. `ReactiveViewState` — Incremental Memoized View + Component Runtime -/

/-- Pure incremental state backing a reactive `StyledApp`:
    holds domain state `domain`, an erased-proof `MemoCell` for the rendered `StyledView`,
    component-local slots (`ComponentStore`), reconciled lifecycle hooks/intents,
    synchronous `LayoutChannel`, and subtree `ErrorBoundary` states. -/
structure ReactiveViewState (D S LocalS E F : Type)
    (project : D → S) (renderSlice : S → StyledView E F) where
  domain : D
  cachedView : MemoCell S (StyledView E F) renderSlice
  aligned : cachedView.input = project domain
  components : ViewApi.ComponentStore LocalS := .empty
  mountedHooks : List ViewApi.LifecycleHooks := []
  pendingLifecycle : List ViewApi.LifecycleIntent := []
  layout : ViewApi.LayoutChannel := .empty
  boundaries : List (String × ViewApi.ErrorBoundaryState) := []
  recomputeCount : Nat := 1

namespace ReactiveViewState

/-- Initialize incremental reactive state from initial domain `d` and optional local slots. -/
def init {D S LocalS E F : Type} (project : D → S) (renderSlice : S → StyledView E F)
    (d : D) (components : ViewApi.ComponentStore LocalS := .empty) :
    ReactiveViewState D S LocalS E F project renderSlice :=
  let cell := MemoCell.init renderSlice (project d)
  let hooks := ViewApi.collectLifecycleHooks cell.get.tree
  { domain := d
    cachedView := cell
    aligned := rfl
    components := components
    mountedHooks := hooks
    pendingLifecycle := ViewApi.reconcileLifecycle [] hooks
    layout := .empty
    boundaries := []
    recomputeCount := 1 }

/-- `O(1)` cached view projection — does not recompute the view tree. -/
@[inline] def view {D S LocalS E F : Type} {project : D → S} {renderSlice : S → StyledView E F}
    (st : ReactiveViewState D S LocalS E F project renderSlice) : StyledView E F :=
  st.cachedView.get

/-- Observational equivalence: the cached `O(1)` view ALWAYS equals full re-render! -/
theorem view_eq_fullRender {D S LocalS E F : Type} {project : D → S}
    {renderSlice : S → StyledView E F}
    (st : ReactiveViewState D S LocalS E F project renderSlice) :
    st.view = renderSlice (project st.domain) := by
  unfold view
  rw [MemoCell.get_eq, st.aligned]

/-- Incremental transition to `nextDomain`:
    * Cache hit (`st.cachedView.input = project nextDomain`): reuses `st.cachedView`
      directly (`0` recomputations, `0` lifecycle churn).
    * Cache miss: refreshes the `MemoCell`, collects new `LifecycleHooks`, and emits
      exact unmount/mount `LifecycleIntent`s. -/
def transition {D S LocalS E F : Type} [DecidableEq S]
    {project : D → S} {renderSlice : S → StyledView E F}
    (st : ReactiveViewState D S LocalS E F project renderSlice)
    (nextDomain : D)
    (nextComponents : ViewApi.ComponentStore LocalS := st.components)
    (nextLayout : ViewApi.LayoutChannel := st.layout)
    (nextBoundaries : List (String × ViewApi.ErrorBoundaryState) := st.boundaries) :
    ReactiveViewState D S LocalS E F project renderSlice :=
  let nextSlice := project nextDomain
  if h : st.cachedView.input = nextSlice then
    { domain := nextDomain
      cachedView := st.cachedView
      aligned := h
      components := nextComponents
      mountedHooks := st.mountedHooks
      pendingLifecycle := []
      layout := nextLayout
      boundaries := nextBoundaries
      recomputeCount := st.recomputeCount }
  else
    let nextCell := st.cachedView.refresh nextSlice
    let nextHooks := ViewApi.collectLifecycleHooks nextCell.get.tree
    let intents := ViewApi.reconcileLifecycle st.mountedHooks nextHooks
    { domain := nextDomain
      cachedView := nextCell
      aligned := MemoCell.refresh_input st.cachedView nextSlice
      components := nextComponents
      mountedHooks := nextHooks
      pendingLifecycle := intents
      layout := nextLayout
      boundaries := nextBoundaries
      recomputeCount := st.recomputeCount + 1 }

@[simp] theorem transition_domain {D S LocalS E F : Type} [DecidableEq S]
    {project : D → S} {renderSlice : S → StyledView E F}
    (st : ReactiveViewState D S LocalS E F project renderSlice)
    (nextDomain : D)
    (nextComponents : ViewApi.ComponentStore LocalS)
    (nextLayout : ViewApi.LayoutChannel)
    (nextBoundaries : List (String × ViewApi.ErrorBoundaryState)) :
    (st.transition nextDomain nextComponents nextLayout nextBoundaries).domain = nextDomain := by
  unfold transition
  dsimp only
  split <;> rfl

/-- Incremental transition preserves observational equivalence to full re-render on every tick. -/
theorem transition_view_eq_fullRender {D S LocalS E F : Type} [DecidableEq S]
    {project : D → S} {renderSlice : S → StyledView E F}
    (st : ReactiveViewState D S LocalS E F project renderSlice)
    (nextDomain : D)
    (nextComponents : ViewApi.ComponentStore LocalS := st.components)
    (nextLayout : ViewApi.LayoutChannel := st.layout)
    (nextBoundaries : List (String × ViewApi.ErrorBoundaryState) := st.boundaries) :
    (st.transition nextDomain nextComponents nextLayout nextBoundaries).view =
      renderSlice (project nextDomain) := by
  rw [view_eq_fullRender, transition_domain]

/-- Cache hit reuses the exact prior `MemoCell` without incrementing `recomputeCount`
    and emits zero lifecycle intents. -/
theorem transition_cache_hit {D S LocalS E F : Type} [DecidableEq S]
    {project : D → S} {renderSlice : S → StyledView E F}
    (st : ReactiveViewState D S LocalS E F project renderSlice)
    (nextDomain : D)
    (hslice : project nextDomain = project st.domain)
    (nextComponents : ViewApi.ComponentStore LocalS := st.components)
    (nextLayout : ViewApi.LayoutChannel := st.layout)
    (nextBoundaries : List (String × ViewApi.ErrorBoundaryState) := st.boundaries) :
    let st' := st.transition nextDomain nextComponents nextLayout nextBoundaries
    st'.cachedView = st.cachedView ∧
      st'.recomputeCount = st.recomputeCount ∧
      st'.pendingLifecycle = [] := by
  have heq : st.cachedView.input = project nextDomain := st.aligned.trans hslice.symm
  simp [transition, heq]

/-- Cache miss recomputes exactly once and reconciles lifecycle intents against the
    new rendered tree's hooks. -/
theorem transition_cache_miss_lifecycle {D S LocalS E F : Type} [DecidableEq S]
    {project : D → S} {renderSlice : S → StyledView E F}
    (st : ReactiveViewState D S LocalS E F project renderSlice)
    (nextDomain : D)
    (hne : project nextDomain ≠ project st.domain)
    (nextComponents : ViewApi.ComponentStore LocalS := st.components)
    (nextLayout : ViewApi.LayoutChannel := st.layout)
    (nextBoundaries : List (String × ViewApi.ErrorBoundaryState) := st.boundaries) :
    let st' := st.transition nextDomain nextComponents nextLayout nextBoundaries
    st'.recomputeCount = st.recomputeCount + 1 ∧
      st'.pendingLifecycle =
        ViewApi.reconcileLifecycle st.mountedHooks
          (ViewApi.collectLifecycleHooks (renderSlice (project nextDomain)).tree) := by
  have hne' : ¬ (st.cachedView.input = project nextDomain) := by
    intro h
    exact hne (h.symm.trans st.aligned)
  simp [transition, hne', MemoCell.refresh_get]

/-- Lookup an `ErrorBoundaryState` by boundary key (defaults to `.healthy`). -/
def boundaryState {D S LocalS E F : Type} {project : D → S} {renderSlice : S → StyledView E F}
    (st : ReactiveViewState D S LocalS E F project renderSlice) (key : String) :
    ViewApi.ErrorBoundaryState :=
  match st.boundaries.find? (fun p => p.1 == key) with
  | some (_, s) => s
  | none => .healthy

/-- Record a synchronous layout measurement response into the state's `LayoutChannel`. -/
def applyLayoutResponse {D S LocalS E F : Type} {project : D → S} {renderSlice : S → StyledView E F}
    (st : ReactiveViewState D S LocalS E F project renderSlice)
    (resp : ViewApi.LayoutMeasurementResponse) :
    ReactiveViewState D S LocalS E F project renderSlice :=
  { st with layout := st.layout.resolveResponse resp }

theorem applyLayoutResponse_stores_rect {D S LocalS E F : Type} {project : D → S}
    {renderSlice : S → StyledView E F}
    (st : ReactiveViewState D S LocalS E F project renderSlice)
    (resp : ViewApi.LayoutMeasurementResponse) :
    (st.applyLayoutResponse resp).layout.latestRect? resp.ref = some resp.rect :=
  ViewApi.LayoutChannel.resolveResponse_stores_rect st.layout resp

end ReactiveViewState

/-! ## 2. `KeyedReactiveViewState` — Fine-Grained Row + Shell Memoization -/

/-- Two-level incremental reactive view:
    * `rowCache : MemoKeyedList Item E F keyOf renderRow` reuses unchanged keyed rows
      in `O(1)` lockstep.
    * `shellCache : MemoCell (Header × List Item) ...` avoids rebuilding the outer shell
      when neither `header` nor `items` changed. -/
structure KeyedReactiveViewState (D Header Item E F : Type)
    (projectHeader : D → Header) (projectItems : D → List Item)
    (keyOf : Item → Nat) (renderRow : Item → StyledView E F)
    (composeShell : Header → List (KeyedView E F) → StyledView E F) where
  domain : D
  header : Header
  headerAligned : header = projectHeader domain
  rowCache : MemoKeyedList Item E F keyOf renderRow
  itemsAligned : rowCache.entries.map Prod.fst = projectItems domain
  cachedView : StyledView E F
  viewCoherent : cachedView = composeShell header rowCache.views

namespace KeyedReactiveViewState

/-- Unmemoized reference render of header and keyed rows for observational equivalence proofs. -/
def fullRender {D Header Item E F : Type}
    (projectHeader : D → Header) (projectItems : D → List Item)
    (keyOf : Item → Nat) (renderRow : Item → StyledView E F)
    (composeShell : Header → List (KeyedView E F) → StyledView E F) (d : D) : StyledView E F :=
  composeShell (projectHeader d) ((projectItems d).map fun x => keyed (keyOf x) (renderRow x))

/-- Initialize a `KeyedReactiveViewState` from initial domain state `d`. -/
def init {D Header Item E F : Type}
    (projectHeader : D → Header) (projectItems : D → List Item)
    (keyOf : Item → Nat) (renderRow : Item → StyledView E F)
    (composeShell : Header → List (KeyedView E F) → StyledView E F) (d : D) :
    KeyedReactiveViewState D Header Item E F projectHeader projectItems keyOf renderRow composeShell :=
  let h := projectHeader d
  let rows := MemoKeyedList.init keyOf renderRow (projectItems d)
  { domain := d
    header := h
    headerAligned := rfl
    rowCache := rows
    itemsAligned := by simp [rows, MemoKeyedList.init, List.map_map, Function.comp_def]
    cachedView := composeShell h rows.views
    viewCoherent := rfl }

/-- Incremental refresh: reuses unchanged keyed rows in `O(1)` lockstep via `MemoKeyedList.refresh`
    and skips rebuilding the shell completely when `(header, items)` are unchanged. -/
def transition {D Header Item E F : Type} [DecidableEq Header] [DecidableEq Item]
    {projectHeader : D → Header} {projectItems : D → List Item}
    {keyOf : Item → Nat} {renderRow : Item → StyledView E F}
    {composeShell : Header → List (KeyedView E F) → StyledView E F}
    (st : KeyedReactiveViewState D Header Item E F projectHeader projectItems keyOf renderRow composeShell)
    (nextDomain : D) :
    KeyedReactiveViewState D Header Item E F projectHeader projectItems keyOf renderRow composeShell :=
  let nextHeader := projectHeader nextDomain
  let nextItems := projectItems nextDomain
  if hh : st.header = nextHeader then
    if hi : st.rowCache.entries.map Prod.fst = nextItems then
      { domain := nextDomain
        header := st.header
        headerAligned := hh
        rowCache := st.rowCache
        itemsAligned := hi
        cachedView := st.cachedView
        viewCoherent := st.viewCoherent }
    else
      let nextRows := st.rowCache.refresh nextItems
      { domain := nextDomain
        header := nextHeader
        headerAligned := rfl
        rowCache := nextRows
        itemsAligned := MemoKeyedList.refresh_items st.rowCache nextItems
        cachedView := composeShell nextHeader nextRows.views
        viewCoherent := rfl }
  else
    let nextRows := st.rowCache.refresh nextItems
    { domain := nextDomain
      header := nextHeader
      headerAligned := rfl
      rowCache := nextRows
      itemsAligned := MemoKeyedList.refresh_items st.rowCache nextItems
      cachedView := composeShell nextHeader nextRows.views
      viewCoherent := rfl }

/-- Observational equivalence: `KeyedReactiveViewState.cachedView` ALWAYS equals `fullRender`! -/
theorem cachedView_eq_fullRender {D Header Item E F : Type}
    {projectHeader : D → Header} {projectItems : D → List Item}
    {keyOf : Item → Nat} {renderRow : Item → StyledView E F}
    {composeShell : Header → List (KeyedView E F) → StyledView E F}
    (st : KeyedReactiveViewState D Header Item E F projectHeader projectItems keyOf renderRow composeShell) :
    st.cachedView = fullRender projectHeader projectItems keyOf renderRow composeShell st.domain := by
  unfold fullRender
  rw [st.viewCoherent, st.headerAligned, MemoKeyedList.views_eq, st.itemsAligned]

theorem transition_cache_hit {D Header Item E F : Type} [DecidableEq Header] [DecidableEq Item]
    {projectHeader : D → Header} {projectItems : D → List Item}
    {keyOf : Item → Nat} {renderRow : Item → StyledView E F}
    {composeShell : Header → List (KeyedView E F) → StyledView E F}
    (st : KeyedReactiveViewState D Header Item E F projectHeader projectItems keyOf renderRow composeShell)
    (nextDomain : D)
    (hh : projectHeader nextDomain = projectHeader st.domain)
    (hi : projectItems nextDomain = projectItems st.domain) :
    (st.transition nextDomain).cachedView = st.cachedView ∧
      (st.transition nextDomain).rowCache = st.rowCache := by
  have h1 : st.header = projectHeader nextDomain := st.headerAligned.trans hh.symm
  have h2 : st.rowCache.entries.map Prod.fst = projectItems nextDomain := st.itemsAligned.trans hi.symm
  simp [transition, h1, h2]

end KeyedReactiveViewState

/-! ## 3. `SignalMemoEngine` — Production Integration of `Lakeport.Signals` / `Lakeport.Memo` / `Lakeport.AppMemo` -/

/-- Direct production engine wrapping `Lakeport.AppMemo.OptimizedState` (`VCache` +
    bounded dependency-tracked incremental recomputation over `Lakeport.App.Schema`
    and `Lakeport.App.RuntimePlan`). -/
structure SignalMemoEngine (limits : Lakeport.Memo.Bounded.Limits)
    {s : Lakeport.App.Schema} (plan : Lakeport.App.RuntimePlan s) where
  state : Lakeport.AppMemo.OptimizedState limits plan

namespace SignalMemoEngine

open Lakeport.App Lakeport.Signals Lakeport.Memo.Bounded Lakeport.AppMemo

/-- Initialize a `SignalMemoEngine` with bounded cache `limits`, runtime `plan`, and initial state `term`. -/
def init (limits : Limits) {s : Schema} (plan : RuntimePlan s) (term : Term)
    (table : IdentityTable s.declarations) (subscriptions : SubTable) (fuel : Nat) :
    Except ExternalAbort (SignalMemoEngine limits plan) :=
  (oinitializeApp limits plan term table subscriptions fuel).result.map SignalMemoEngine.mk

/-- `O(1)` access to the verified checked semantic view from the memoized signal aggregate. -/
@[inline] def view {limits : Limits} {s : Schema} {plan : RuntimePlan s}
    (eng : SignalMemoEngine limits plan) : ViewApi.CheckedView Term Term :=
  eng.state.aggregate.tree

/-- Execute an external transaction `program` against the memoized signal engine. -/
def stepExternal {limits : Limits} {s : Schema} {plan : RuntimePlan s}
    (eng : SignalMemoEngine limits plan) (accept : Bool) (program : TxnM s Unit) (fuel : Nat) :
    OReport limits plan :=
  ostepExternal limits s plan eng.state accept program fuel

/-- Drain queued reactive reactions up to `fuel` iterations. -/
def drainQueued {limits : Limits} {s : Schema} {plan : RuntimePlan s}
    (eng : SignalMemoEngine limits plan) (accept : Bool) (fuel : Nat) :
    OReport limits plan :=
  orunQueued limits s plan eng.state accept fuel

/-- Safely clear the bounded `VCache` without changing observable behavior. -/
def dropCache {limits : Limits} {s : Schema} {plan : RuntimePlan s}
    (eng : SignalMemoEngine limits plan) : SignalMemoEngine limits plan :=
  ⟨⟨eng.state.aggregate, VCache.empty limits s eng.state.aggregate.staged.canonical⟩⟩

theorem init_eq_reference (limits : Limits) {s : Schema} (plan : RuntimePlan s) (term : Term)
    (table : IdentityTable s.declarations) (subscriptions : SubTable) (fuel : Nat) :
    (SignalMemoEngine.init limits plan term table subscriptions fuel).map (fun e => e.state.aggregate) =
      initializeApp plan term table subscriptions fuel := by
  unfold SignalMemoEngine.init
  have h := oinitializeApp_exact limits plan term table subscriptions fuel
  unfold eraseInit at h
  cases hr : (oinitializeApp limits plan term table subscriptions fuel).result with
  | error e => simp [hr] at h ⊢; exact h
  | ok st => simp [hr] at h ⊢; exact h

theorem stepExternal_eq_reference {limits : Limits} {s : Schema} {plan : RuntimePlan s}
    (eng : SignalMemoEngine limits plan) (accept : Bool) (program : TxnM s Unit) (fuel : Nat) :
    eraseReport (eng.stepExternal accept program fuel) =
      Lakeport.App.stepExternal s plan eng.state.aggregate accept program fuel :=
  ostepExternal_exact limits s plan eng.state accept program fuel

theorem drainQueued_eq_reference {limits : Limits} {s : Schema} {plan : RuntimePlan s}
    (eng : SignalMemoEngine limits plan) (accept : Bool) (fuel : Nat) :
    eraseReport (eng.drainQueued accept fuel) =
      Lakeport.App.runQueued s plan eng.state.aggregate accept fuel :=
  orunQueued_exact limits s plan eng.state accept fuel

theorem cache_drop_noninterference {limits : Limits} {s : Schema} {plan : RuntimePlan s}
    (eng : SignalMemoEngine limits plan) (accept : Bool) (program : TxnM s Unit) (fuel : Nat) :
    eraseReport (eng.dropCache.stepExternal accept program fuel) =
      eraseReport (eng.stepExternal accept program fuel) :=
  external_drop_sound eng.state accept program fuel

end SignalMemoEngine

end LakeportStyle
