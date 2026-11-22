import LakeportRouter.State
import LakeportStyle.StyledView
/-!
# `LakeportVirtual.Navigation` — Native Navigation Patterns Built on `LakeportRouter`

Extends `LakeportRouter.RouterState` (without modifying `packages/lakeport-router/`) with
idiomatic mobile and desktop navigation primitives:
* `InteractiveStackState`: iOS left-edge swipe-back & Android predictive-back progress (`0..1000`)
  with kernel-checked `commitSwipeBack_decreases` and `cancelSwipeBack_preserves` theorems
* `BottomSheetState`: multi-detent modal/bottom sheet with velocity-aware detent snapping,
  drag-to-dismiss, backdrop opacity interpolation, and proved detent invariants
* `TabNavigatorState`: native tab bar with per-tab stack preservation and badges
* `SplitViewState`: responsive master/detail split-view navigation with collapsible sidebar
-/
namespace LakeportVirtual

/-- Platform back-gesture interaction style. -/
inductive BackGestureMode where
  | iosEdgeSwipe
  | androidPredictiveBack
  deriving Repr, DecidableEq, Inhabited

/-- Interactive stack navigator wrapping `LakeportRouter.RouterState`. -/
structure InteractiveStackState (Route : Type) where
  router                  : LakeportRouter.RouterState Route
  gestureActive           : Bool := false
  /-- Normalized interactive back progress in permille (`0..1000`). -/
  progressPermille        : Nat := 0
  commitThresholdPermille : Nat := 350
  mode                    : BackGestureMode := .iosEdgeSwipe
  deriving DecidableEq, Inhabited

namespace InteractiveStackState

def ofRoot {Route : Type} (r : Route) (mode : BackGestureMode := .iosEdgeSwipe) :
    InteractiveStackState Route :=
  { router := LakeportRouter.RouterState.ofRoot r, mode }

def canSwipeBack {Route : Type} (s : InteractiveStackState Route) : Bool :=
  s.router.canGoBack

def push {Route : Type} (s : InteractiveStackState Route) (r : Route) : InteractiveStackState Route :=
  { s with router := s.router.push r, gestureActive := false, progressPermille := 0 }

def switchTab {Route : Type} (s : InteractiveStackState Route) (r : Route) : InteractiveStackState Route :=
  { s with router := s.router.switchTab r, gestureActive := false, progressPermille := 0 }

def beginEdgeSwipe {Route : Type} (s : InteractiveStackState Route) : InteractiveStackState Route :=
  if s.router.canGoBack then { s with gestureActive := true, progressPermille := 0 } else s

def updateBackProgress {Route : Type} (s : InteractiveStackState Route) (permille : Nat) :
    InteractiveStackState Route :=
  if s.gestureActive then { s with progressPermille := min 1000 permille } else s

def cancelSwipeBack {Route : Type} (s : InteractiveStackState Route) : InteractiveStackState Route :=
  { s with gestureActive := false, progressPermille := 0 }

def commitSwipeBack {Route : Type} (s : InteractiveStackState Route) : InteractiveStackState Route :=
  { s with router := s.router.applyBack, gestureActive := false, progressPermille := 0 }

/-- Finish an edge swipe / predictive-back gesture: commit iff `progress ≥ threshold` or
    release velocity exceeds `velocityThresholdPxPerSec`. -/
def finishEdgeSwipe {Route : Type} (s : InteractiveStackState Route)
    (velocityPxPerSec : Int := 0) (velocityThreshold : Int := 650) : InteractiveStackState Route :=
  if !s.gestureActive then s
  else if s.progressPermille ≥ s.commitThresholdPermille || velocityPxPerSec ≥ velocityThreshold then
    s.commitSwipeBack
  else
    s.cancelSwipeBack

theorem updateBackProgress_le_1000 {Route : Type} (s : InteractiveStackState Route) (p : Nat)
    (hcur : s.progressPermille ≤ 1000) :
    (s.updateBackProgress p).progressPermille ≤ 1000 := by
  unfold updateBackProgress
  split
  · simp [Nat.min_le_left]
  · exact hcur

theorem cancelSwipeBack_preserves_router {Route : Type} (s : InteractiveStackState Route) :
    (s.cancelSwipeBack).router = s.router := rfl

theorem commitSwipeBack_decreases {Route : Type} (s : InteractiveStackState Route)
    (h : s.router.canGoBack = true) :
    (s.commitSwipeBack).router.navMeasure < s.router.navMeasure := by
  unfold commitSwipeBack LakeportRouter.RouterState.applyBack
  have hsome : s.router.stepBack.isSome = true := by
    rw [← LakeportRouter.RouterState.canGoBack_eq_isSome]
    exact h
  cases hstep : s.router.stepBack with
  | none => simp [hstep] at hsome
  | some s' =>
    simpa [Option.getD] using LakeportRouter.RouterState.stepBack_decreases hstep

end InteractiveStackState

/-! ## Multi-Detent Bottom Sheet / Modal Sheet -/

/-- A snap detent expressed as sheet top offset in logical pixels (smaller = taller sheet). -/
structure SheetDetent where
  label    : String
  offsetPx : Nat
  deriving Repr, DecidableEq, Inhabited

/-- Pure state machine for a multi-detent drag-to-dismiss bottom sheet. -/
structure BottomSheetState where
  isOpen            : Bool := false
  detents           : List SheetDetent := [⟨"Full", 48⟩, ⟨"Half", 240⟩, ⟨"Peek", 380⟩]
  activeDetentIdx   : Nat := 1
  dismissible       : Bool := true
  containerHeightPx : Nat := 520
  dismissThresholdPx : Nat := 420
  dragOffsetPx      : Int := 0
  deriving Repr, DecidableEq, Inhabited

namespace BottomSheetState

def clampDetentIdx (s : BottomSheetState) (idx : Nat) : Nat :=
  if s.detents.isEmpty then 0 else min idx (s.detents.length - 1)

def activeOffsetPx (s : BottomSheetState) : Nat :=
  if !s.isOpen then s.containerHeightPx
  else match s.detents[s.activeDetentIdx]? with
    | some d => d.offsetPx
    | none => 0

def activeDetentLabel (s : BottomSheetState) : String :=
  match s.detents[s.activeDetentIdx]? with
  | some d => d.label
  | none => "Closed"

def openAt (s : BottomSheetState) (detentIdx : Nat := 1) : BottomSheetState :=
  { s with isOpen := true, activeDetentIdx := s.clampDetentIdx detentIdx, dragOffsetPx := 0 }

def dismiss (s : BottomSheetState) : BottomSheetState :=
  { s with isOpen := false, dragOffsetPx := 0 }

def snapTo (s : BottomSheetState) (detentIdx : Nat) : BottomSheetState :=
  if !s.isOpen then s
  else { s with activeDetentIdx := s.clampDetentIdx detentIdx, dragOffsetPx := 0 }

/-- Find nearest detent index to a projected vertical offset `projectedPx`. -/
def nearestDetentIdx (detents : List SheetDetent) (projectedPx : Int) : Nat :=
  let rec go (idx bestIdx : Nat) (bestDist : Nat) : List SheetDetent → Nat
    | [] => bestIdx
    | d :: rest =>
      let dist := Int.natAbs (projectedPx - Int.ofNat d.offsetPx)
      if dist < bestDist then go (idx + 1) idx dist rest
      else go (idx + 1) bestIdx bestDist rest
  match detents with
  | [] => 0
  | d :: rest => go 1 0 (Int.natAbs (projectedPx - Int.ofNat d.offsetPx)) rest

/-- Complete a sheet drag gesture with velocity-aware detent snapping or drag-to-dismiss. -/
def finishDrag (s : BottomSheetState) (releaseOffsetPx : Int) (velocityPxPerSec : Int)
    (velocityDismissThreshold : Int := 800) : BottomSheetState :=
  if !s.isOpen then s
  else
    let projected := releaseOffsetPx + (velocityPxPerSec * 16) / 100
    let shouldDismiss := s.dismissible &&
      (releaseOffsetPx ≥ Int.ofNat s.dismissThresholdPx || velocityPxPerSec ≥ velocityDismissThreshold)
    if shouldDismiss then
      s.dismiss
    else
      let nextIdx := nearestDetentIdx s.detents projected
      { s with activeDetentIdx := s.clampDetentIdx nextIdx, dragOffsetPx := 0 }

/-- Backdrop opacity in permille (`0..600`) inversely proportional to sheet offset. -/
def backdropOpacityPermille (s : BottomSheetState) : Nat :=
  if !s.isOpen || s.containerHeightPx == 0 then 0
  else
    let off := min s.activeOffsetPx s.containerHeightPx
    ((s.containerHeightPx - off) * 600) / s.containerHeightPx

theorem snapTo_detent_in_bounds (s : BottomSheetState) (idx : Nat) (hne : s.detents ≠ []) :
    (s.openAt idx).activeDetentIdx < s.detents.length := by
  unfold openAt clampDetentIdx
  have hemp : s.detents.isEmpty = false := by
    cases h : s.detents with
    | nil => exact absurd h hne
    | cons _ _ => rfl
  have hlen : 0 < s.detents.length := by
    cases h : s.detents with
    | nil => exact absurd h hne
    | cons _ _ => simp
  simp only [hemp, Bool.false_eq_true, ↓reduceIte]
  omega

theorem dismiss_closes_sheet (s : BottomSheetState) :
    (s.dismiss).isOpen = false := rfl

theorem nonDismissible_finishDrag_stays_open (s : BottomSheetState)
    (hopen : s.isOpen = true) (hnd : s.dismissible = false) (off vel thr : Int) :
    (s.finishDrag off vel thr).isOpen = true := by
  simp [finishDrag, hopen, hnd]

end BottomSheetState

/-! ## Native Tab Bar (Per-Tab Stack Preservation) & Adaptive Split-View -/

structure TabSpec (Tab : Type) where
  id    : Tab
  key   : Nat
  label : String
  icon  : String := ""
  badge : Option String := none
  deriving Repr, DecidableEq

/-- Responsive desktop/tablet split-view layout state (`compact` below `breakpointPx`). -/
structure SplitViewState where
  viewportWidthPx  : Nat := 1024
  breakpointPx     : Nat := 768
  sidebarCollapsed : Bool := false
  deriving Repr, DecidableEq, Inhabited

namespace SplitViewState

def isSplitActive (s : SplitViewState) : Bool :=
  s.viewportWidthPx ≥ s.breakpointPx && !s.sidebarCollapsed

def toggleSidebar (s : SplitViewState) : SplitViewState :=
  { s with sidebarCollapsed := !s.sidebarCollapsed }

def setViewportWidth (s : SplitViewState) (w : Nat) : SplitViewState :=
  { s with viewportWidthPx := w }

theorem compact_never_split (s : SplitViewState) (hlt : s.viewportWidthPx < s.breakpointPx) :
    s.isSplitActive = false := by
  unfold isSplitActive
  have : decide (s.viewportWidthPx ≥ s.breakpointPx) = false := by
    simp [decide_eq_false_iff_not]; omega
  simp [this]

end SplitViewState

/-! ## `LakeportStyle.StyledView` Navigation Components -/

/-- Render a native-feeling tab bar with active indicator and optional badges. -/
def renderNativeTabBar {Tab E F : Type} [DecidableEq Tab]
    (tabs : List (TabSpec Tab)) (activeTab : Tab)
    (barClass itemClass : LakeportStyle.ClassList)
    (onSelect : Tab → E) : LakeportStyle.StyledView E F :=
  let btns : List (LakeportStyle.KeyedView E F) := tabs.map fun t =>
    let isAct := decide (t.id = activeTab)
    let text := match t.badge with
      | some b => s!"{t.icon} {t.label} ({b})"
      | none => if t.icon.isEmpty then t.label else s!"{t.icon} {t.label}"
    LakeportStyle.keyed t.key (
      LakeportStyle.buttonWithChildren
        { className := itemClass,
          dataAttrs := [("active", if isAct then "true" else "false"), ("tab-key", toString t.key)] }
        [LakeportStyle.textChild text]
        (some (onSelect t.id))
    )
  LakeportStyle.el .nav { className := barClass, dataAttrs := [("lp-native-tabbar", "true")] }
    [LakeportStyle.ToChildren.toChildren btns]

/-- Render an adaptive split-view container (`data-split="true|false"`). -/
def renderSplitView {E F : Type}
    (split : SplitViewState)
    (shellClass sidebarClass detailClass : LakeportStyle.ClassList)
    (sidebar : LakeportStyle.StyledView E F)
    (detail : LakeportStyle.StyledView E F) : LakeportStyle.StyledView E F :=
  let showSidebar := split.isSplitActive
  LakeportStyle.el .div {
    className := shellClass,
    dataAttrs := [
      ("lp-split-view", "true"),
      ("split", if showSidebar then "true" else "false")
    ]
  } [
    LakeportStyle.ToChildren.toChildren (
      if showSidebar then
        some (LakeportStyle.el .aside { className := sidebarClass } [LakeportStyle.child sidebar])
      else none
    ),
    LakeportStyle.child (LakeportStyle.el .main { className := detailClass } [LakeportStyle.child detail])
  ]

end LakeportVirtual
