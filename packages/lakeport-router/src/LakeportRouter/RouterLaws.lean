import LakeportRouter.State
/-!
# `LakeportRouter.RouterLaws` — Proof-Only Navigation Stack, Sheet, Drawer & Back-Priority Laws

Pure theorem leaf module (`0` runtime definitions, `[proof-only, 0 B C]`, `0 sorryAx`).
-/
namespace LakeportRouter.RouterState

theorem ofRoot_activeRoute {Route : Type} (r : Route) :
    (ofRoot r).activeRoute = r := rfl

theorem ofRoot_stackTop {Route : Type} (r : Route) :
    (ofRoot r).stackTop = r := rfl

theorem ofRoot_stackDepth {Route : Type} (r : Route) :
    (ofRoot r).stackDepth = 1 := rfl

theorem ofRoot_navMeasure {Route : Type} (r : Route) :
    (ofRoot r).navMeasure = 0 := rfl

theorem ofRoot_canGoBack {Route : Type} (r : Route) :
    (ofRoot r).canGoBack = false := rfl

theorem ofRoot_stepBack {Route : Type} (r : Route) :
    (ofRoot r).stepBack = none := rfl

theorem applyBack_ofRoot {Route : Type} (r : Route) :
    (ofRoot r).applyBack = ofRoot r := rfl

theorem switchTab_activeRoute {Route : Type} (s : RouterState Route) (r : Route) :
    (s.switchTab r).activeRoute = r := rfl

theorem switchTab_navMeasure {Route : Type} (s : RouterState Route) (r : Route) :
    (s.switchTab r).navMeasure = 0 := rfl

theorem switchTab_canGoBack {Route : Type} (s : RouterState Route) (r : Route) :
    (s.switchTab r).canGoBack = false := rfl

theorem switchTab_idempotent {Route : Type} (s : RouterState Route) (r : Route) :
    (s.switchTab r).switchTab r = s.switchTab r := rfl

theorem push_activeRoute {Route : Type} (s : RouterState Route) (r : Route) :
    (s.push r).activeRoute = r := rfl

theorem push_stackTop {Route : Type} (s : RouterState Route) (r : Route) :
    (s.push r).stackTop = r := rfl

theorem push_stackDepth {Route : Type} (s : RouterState Route) (r : Route) :
    (s.push r).stackDepth = s.stackDepth + 1 := by
  simp [push, stackDepth]
  omega

theorem push_canGoBack {Route : Type} (s : RouterState Route) (r : Route) :
    (s.push r).canGoBack = true := rfl

theorem stepBack_push {Route : Type} (s : RouterState Route) (r : Route) :
    (s.push r).stepBack = some { s with sheet := none, drawerOpen := false } := rfl

theorem openSheet_activeRoute {Route : Type} (s : RouterState Route) (r : Route) :
    (s.openSheet r).activeRoute = r := rfl

theorem openSheet_canGoBack {Route : Type} (s : RouterState Route) (r : Route) :
    (s.openSheet r).canGoBack = true := rfl

theorem stepBack_openSheet {Route : Type} (s : RouterState Route) (r : Route) :
    (s.openSheet r).stepBack = some { s with sheet := none, drawerOpen := false } := rfl

theorem closeSheet_idempotent {Route : Type} (s : RouterState Route) :
    s.closeSheet.closeSheet = s.closeSheet := rfl

theorem toggleDrawer_involutive {Route : Type} (s : RouterState Route) :
    s.toggleDrawer.toggleDrawer = s := by
  rcases s with ⟨root, pushed, sheet, d⟩
  cases d <;> rfl

theorem navMeasure_eq_zero_iff {Route : Type} (s : RouterState Route) :
    s.navMeasure = 0 ↔ s.canGoBack = false := by
  rcases s with ⟨root, pushed, sheet, d⟩
  cases sheet <;> cases d <;> cases pushed <;> simp [navMeasure, canGoBack]

/-- Location navigation retains every component, for every presentation. -/
theorem activeLocation_navigateLocation {Route : Type} (classify : Route → Presentation)
    (s : RouterState Route) (l : Location Route) :
    (s.navigateLocation classify l).activeLocation = l := by
  cases h : classify l.route <;> simp [navigateLocation, navigateRoute, h,
    switchTab, push, openSheet, withLocation, activeLocation, stackTopLocation]

theorem activeLocation_push {Route : Type} (s : RouterState Route) (r : Route) :
    (s.push r).activeLocation = ⟨r, none, none⟩ := rfl

end LakeportRouter.RouterState
