import LakeportRouter.Url
/-!
# `LakeportRouter.State` — pure multi-layer navigation state machine

Models root tabs, pushed stack screens, modal/side sheets, and a navigation drawer, with
deterministic back-navigation priority (`sheet` → `drawer` → `pushed` stack) and a proved
decreasing termination measure (`stepBack_decreases`, `canGoBack_eq_isSome`).
-/
namespace LakeportRouter

/-- How a route is presented when navigated to by URL or deep link. -/
inductive Presentation where
  | tab
  | push
  | sheet
  deriving DecidableEq, Inhabited

/-- Pure router state over typed `Route`. -/
structure RouterState (Route : Type) where
  root : Location Route
  pushed : List (Location Route) := []
  sheet : Option (Location Route) := none
  drawerOpen : Bool := false
  deriving DecidableEq, Inhabited

namespace RouterState

/-- Initial router state rooted at `r` with empty stack, no sheet, and closed drawer. -/
def ofRoot {Route : Type} (r : Route) : RouterState Route :=
  { root := ⟨r, none, none⟩ }

/-- Top of the main stack (`pushed` head if non-empty, otherwise `root`). -/
def stackTopLocation {Route : Type} (s : RouterState Route) : Location Route :=
  match s.pushed with
  | r :: _ => r
  | [] => s.root

/-- Domain route at the top of the main stack. -/
def stackTop {Route : Type} (s : RouterState Route) : Route := s.stackTopLocation.route

/-- Full visible location; sheets override the main stack. -/
def activeLocation {Route : Type} (s : RouterState Route) : Location Route :=
  s.sheet.getD s.stackTopLocation

/-- Domain route of the visible location. -/
def activeRoute {Route : Type} (s : RouterState Route) : Route := s.activeLocation.route

/-- Number of entries on the stack (`root` plus `pushed`). -/
def stackDepth {Route : Type} (s : RouterState Route) : Nat :=
  1 + s.pushed.length

/-- Whether `popStack` will remove a pushed route. -/
def canPopStack {Route : Type} (s : RouterState Route) : Bool :=
  !s.pushed.isEmpty

/-- Switch root tab, clearing pushed stack, active sheet, and drawer. -/
def switchTab {Route : Type} (s : RouterState Route) (r : Route) : RouterState Route :=
  let _ := s
  { root := ⟨r, none, none⟩, pushed := [], sheet := none, drawerOpen := false }

/-- Push a route onto the stack, closing any transient sheet or drawer. -/
def push {Route : Type} (s : RouterState Route) (r : Route) : RouterState Route :=
  { s with pushed := ⟨r, none, none⟩ :: s.pushed, sheet := none, drawerOpen := false }

/-- Pop the top pushed route if present; no-op at root. -/
def popStack {Route : Type} (s : RouterState Route) : RouterState Route :=
  match s.pushed with
  | _ :: rest => { s with pushed := rest }
  | [] => s

/-- Present `r` as a responsive sheet, closing the drawer if open. -/
def openSheet {Route : Type} (s : RouterState Route) (r : Route) : RouterState Route :=
  { s with sheet := some ⟨r, none, none⟩, drawerOpen := false }

/-- Dismiss the active sheet if any. -/
def closeSheet {Route : Type} (s : RouterState Route) : RouterState Route :=
  { s with sheet := none }

/-- Explicitly open or close the navigation drawer. -/
def setDrawer {Route : Type} (s : RouterState Route) (open_ : Bool) : RouterState Route :=
  { s with drawerOpen := open_ }

/-- Toggle the navigation drawer. -/
def toggleDrawer {Route : Type} (s : RouterState Route) : RouterState Route :=
  { s with drawerOpen := !s.drawerOpen }

/-- One back-navigation step: dismiss sheet first, then close drawer, then pop stack. -/
def stepBack {Route : Type} (s : RouterState Route) : Option (RouterState Route) :=
  match s.sheet with
  | some _ => some { s with sheet := none }
  | none =>
    if s.drawerOpen then
      some { s with drawerOpen := false }
    else
      match s.pushed with
      | _ :: rest => some { s with pushed := rest }
      | [] => none

/-- Total back transition (returns `s` unchanged when at root with no overlays). -/
def applyBack {Route : Type} (s : RouterState Route) : RouterState Route :=
  (stepBack s).getD s

/-- True iff `stepBack` produces a transition. -/
def canGoBack {Route : Type} (s : RouterState Route) : Bool :=
  s.sheet.isSome || s.drawerOpen || !s.pushed.isEmpty

/-- Well-founded termination measure strictly decreased by every `stepBack`. -/
def navMeasure {Route : Type} (s : RouterState Route) : Nat :=
  (if s.sheet.isSome then 1 else 0) + (if s.drawerOpen then 1 else 0) + s.pushed.length

/-- Replace the complete active entry. -/
def withLocation {Route : Type} (s : RouterState Route) (l : Location Route) : RouterState Route :=
  match s.sheet, s.pushed with
  | some _, _ => { s with sheet := some l }
  | none, _ :: rest => { s with pushed := l :: rest }
  | none, [] => { s with root := l }

/-- Canonical URL path of `s.activeRoute` under `c`. -/
def currentUrl {Route : Type} (c : UrlCodec Route) (s : RouterState Route) : String :=
  c.formatUrl s.activeLocation

/-- Transition to `r` according to its `Presentation` class (`.tab`, `.push`, `.sheet`). -/
def navigateRoute {Route : Type} (classify : Route → Presentation) (s : RouterState Route)
    (r : Route) : RouterState Route :=
  match classify r with
  | .tab => s.switchTab r
  | .push => s.push r
  | .sheet => s.openSheet r

/-- Navigate a complete location while classifying only its domain route. -/
def navigateLocation {Route : Type} (classify : Route → Presentation)
    (s : RouterState Route) (l : Location Route) : RouterState Route :=
  (navigateRoute classify s l.route).withLocation l

/-- Parse `rawUrl` with `c` (defaulting to `fallback`) and apply `navigateRoute`. -/
def navigateUrl {Route : Type} (c : UrlCodec Route) (classify : Route → Presentation)
    (fallback : Route) (s : RouterState Route) (rawUrl : String) : RouterState Route :=
  let l := (c.parseUrl rawUrl).getD ⟨fallback, none, none⟩
  s.navigateLocation classify l

theorem stepBack_decreases {Route : Type} {s s' : RouterState Route}
    (h : s.stepBack = some s') : s'.navMeasure < s.navMeasure := by
  rcases s with ⟨root, pushed, sheet, drawerOpen⟩
  cases sheet with
  | some r =>
    dsimp [stepBack] at h
    cases h
    cases drawerOpen <;> dsimp [navMeasure, Option.isSome] <;> omega
  | none =>
    cases drawerOpen with
    | true =>
      dsimp [stepBack] at h
      cases h
      dsimp [navMeasure, Option.isSome]
      omega
    | false =>
      cases pushed with
      | nil =>
        dsimp [stepBack] at h
        cases h
      | cons hd rest =>
        dsimp [stepBack] at h
        cases h
        dsimp [navMeasure, Option.isSome]
        omega

theorem canGoBack_eq_isSome {Route : Type} (s : RouterState Route) :
    s.canGoBack = s.stepBack.isSome := by
  rcases s with ⟨root, pushed, sheet, drawerOpen⟩
  cases sheet <;> cases drawerOpen <;> cases pushed <;> rfl

theorem activeRoute_navigateRoute {Route : Type} (classify : Route → Presentation)
    (s : RouterState Route) (r : Route) :
    (s.navigateRoute classify r).activeRoute = r := by
  unfold navigateRoute
  cases classify r <;> rfl

end RouterState
end LakeportRouter
