import LakeportStyle.StyledView
import LakeportStyle.Reactive
import Lakeport.Producer.AppAdapter

open ViewApi LakeportStyle

namespace ReactiveComponentTests

/-! ## 1. Extended Event Taxonomy & Propagation Policy -/

#eval do
  let pol : EventPropagationPolicy :=
    { phase := .capture, preventDefault := true, stopPropagation := true, passive := false }
  let m0 : EventDispatchMeta := {}
  let m1 := pol.apply m0
  let m2 := pol.apply m1
  if !(m1 == m2 && m1.defaultPrevented && m1.propagationStopped && m1.phase == EventPhase.capture) then
    throw (IO.userError "EventPropagationPolicy.apply failed")
  let wheelEv : ElementEvent := ⟨.wheel, { deltaX := 0, deltaY := -120, deltaMode := 0, x := 10, y := 20 }⟩
  let biEv : ElementEvent := ⟨.beforeInput, { kind := .insertText, text := "hi", rangeStart := some 0, rangeEnd := some 0 }⟩
  let pt : PointerData := { pointerId := 1, x := 10, y := 20, buttons := 1, pressure := 500 }
  let peEv : ElementEvent := ⟨.pointerEnter, pt⟩
  let plEv : ElementEvent := ⟨.pointerLeave, pt⟩
  let dcEv : ElementEvent := ⟨.doubleClick, pt⟩
  let cmEv : ElementEvent := ⟨.contextMenu, pt⟩
  let lpEv : ElementEvent := ⟨.longPress, pt⟩
  let kinds := [wheelEv.kind, biEv.kind, peEv.kind, plEv.kind, dcEv.kind, cmEv.kind, lpEv.kind]
  if kinds.length != 7 then
    throw (IO.userError "expected 7 extended event kinds")
  IO.println "Extended events & propagation policies passed"

/-! ## 2. Rich Text / Selection / IME / Undo-Redo IR -/

#eval do
  let h0 : TextHistory := TextHistory.init "hello" (some ⟨5, 5, .forward⟩)
  let h1 := h0.push { value := "hello world", selection := some ⟨11, 11, .forward⟩ }
  let h2 := h1.push { value := "hello world!", selection := some ⟨12, 12, .forward⟩ }
  let hUndo := h2.undo
  if hUndo.present.value != "hello world" then
    throw (IO.userError "TextHistory.undo failed")
  let hRedo := hUndo.redo
  if hRedo.present.value != "hello world!" then
    throw (IO.userError "TextHistory.redo failed")
  let clamped := (SelectionRange.mk 99 3 .backward).clamp 10
  if !(clamped.start == 3 && clamped.end == 10) then
    throw (IO.userError "SelectionRange.clamp failed")
  let v : StyledView Nat Nat :=
    richInput {} 1 "hello"
      (selection := some ⟨0, 5, .forward⟩)
      (setSelectionRange := some ⟨2, 4, .none⟩)
      (composition := some { active := true, text := "にほ", rangeStart := 5, rangeEnd := 7 })
      (historyEnabled := true)
      (bindings := .ofList [onBeforeInput 42])
  if !v.tree.valid then
    throw (IO.userError "richInput produced invalid view")
  IO.println "Rich text, selection, IME & undo/redo passed"

/-! ## 3. ComponentStore, LifecycleHooks, NodeRef + LayoutChannel, ErrorBoundary -/

#eval do
  -- ComponentStore
  let k1 : ComponentSlotKey := { componentKey := "popover-1", slot := "open" }
  let k2 : ComponentSlotKey := { componentKey := "popover-2", slot := "open" }
  let s0 : ComponentStore Bool := .empty
  let (_, s1) := s0.getOrInit k1 (fun _ => false)
  let s2 := s1.set k1 true
  let s3 := s2.set k2 false
  let s4 := s3.retain [k1]
  if s4.get? k1 != some true || s4.get? k2 != none then
    throw (IO.userError "ComponentStore retain failed")

  -- LayoutChannel synchronous measurement
  let ref : NodeRef := { id := 7, tag := "anchor" }
  let oracle : NodeRef → LayoutRect := fun r =>
    { x := Int.ofNat (r.id * 1000), y := 2000, width := 120000, height := 40000 }
  let (rect, ch1) := LayoutChannel.empty.measureSync ref oracle
  if rect.width != 120000 || ch1.latestRect? ref != some rect then
    throw (IO.userError "LayoutChannel.measureSync failed")

  -- Lifecycle hooks & ErrorBoundary
  let fallback : SubtreeError → StyledView Nat Nat := fun err =>
    el .div {} [textChild s!"Recovered: {err.message}"]
  let (bState1, bView1) := errorBoundaryRecoverable "card-body" fallback .healthy "v1"
    (.error { boundaryKey := "card-body", kind := .renderFailure, message := "boom", resetKey := "v1" })
  if bView1.textContent != "Recovered: boom" then
    throw (IO.userError "ErrorBoundary failed to isolate error")
  let (bState2, bView2) := errorBoundaryRecoverable "card-body" fallback bState1 "v2"
    (.ok (el .div {} [textChild "Healthy v2"]))
  if bState2 != ErrorBoundaryState.healthy || bView2.textContent != "Healthy v2" then
    throw (IO.userError "ErrorBoundary failed to recover on resetKey change")
  IO.println "ComponentStore, LayoutChannel & ErrorBoundary passed"

/-! ## 4. ReactiveViewState & KeyedReactiveViewState Incremental Reuse -/

structure DemoDomain where
  title : String
  showBadge : Bool
  hiddenAuditCounter : Nat
  items : List (Nat × String)
  deriving DecidableEq

#eval do
  let project : DemoDomain → String × Bool := fun d => (d.title, d.showBadge)
  let renderSlice : String × Bool → StyledView Nat Nat := fun (title, showBadge) =>
    let badgeAttrs : Attrs := ({} : Attrs).withLifecycle { key := "badge", onMount := some 1, onUnmount := some 2 }
    let badge : Option (StyledView Nat Nat) := showIf showBadge (el .span badgeAttrs [textChild "NEW"])
    el .div {} [textChild title, ToChildren.toChildren badge]
  let d0 : DemoDomain := { title := "Hello", showBadge := true, hiddenAuditCounter := 0, items := [(1, "a"), (2, "b")] }
  let st0 : ReactiveViewState DemoDomain (String × Bool) Unit Nat Nat project renderSlice :=
    ReactiveViewState.init project renderSlice d0
  if st0.recomputeCount != 1 || st0.pendingLifecycle != [LifecycleIntent.mount "badge" 1] then
    throw (IO.userError "ReactiveViewState initial mount failed")
  -- Non-visual domain update -> cache hit!
  let d1 := { d0 with hiddenAuditCounter := 99 }
  let st1 := st0.transition d1
  if st1.recomputeCount != 1 || st1.pendingLifecycle != [] then
    throw (IO.userError "ReactiveViewState cache hit failed")
  -- Hide badge -> cache miss + unmount intent!
  let d2 := { d1 with showBadge := false }
  let st2 := st1.transition d2
  if st2.recomputeCount != 2 || st2.pendingLifecycle != [LifecycleIntent.unmount "badge" 2] then
    throw (IO.userError "ReactiveViewState unmount intent failed")
  IO.println "ReactiveViewState incremental reuse & lifecycle intents passed"

/-! ## 5. Axiom Audit (Zero `sorryAx`) -/

#print axioms ViewApi.SelectionRange.clamp_bounds
#print axioms ViewApi.TextHistory.redo_undo_eq
#print axioms ViewApi.EventPropagationPolicy.apply_idempotent
#print axioms ViewApi.ComponentStore.get?_retain_mem
#print axioms ViewApi.ComponentStore.get?_retain_not_mem
#print axioms ViewApi.collectLifecycleHooks_map
#print axioms ViewApi.reconcileLifecycle_self_empty
#print axioms ViewApi.reconcileLifecycle_unmount_iff
#print axioms ViewApi.reconcileLifecycle_mount_iff
#print axioms ViewApi.LayoutChannel.measureSync_updates_latest
#print axioms ViewApi.ErrorBoundary.renderRecoverable_resets_on_key_change
#print axioms Lakeport.Producer.AppAdapter.inputRequest_never_unsupported
#print axioms Lakeport.Producer.AppAdapter.all_event_kinds_dispatched
#print axioms LakeportStyle.ReactiveViewState.view_eq_fullRender
#print axioms LakeportStyle.ReactiveViewState.transition_cache_hit
#print axioms LakeportStyle.KeyedReactiveViewState.cachedView_eq_fullRender
#print axioms LakeportStyle.SignalMemoEngine.init_eq_reference
#print axioms LakeportStyle.SignalMemoEngine.stepExternal_eq_reference
#print axioms LakeportStyle.SignalMemoEngine.drainQueued_eq_reference
#print axioms LakeportStyle.SignalMemoEngine.cache_drop_noninterference

end ReactiveComponentTests
