import LakeportPrimitives.Compat

/-!
# `LakeportPrimitives.Core` — Foundational Headless UI Utilities (Radix Core Equivalent)

Pure, deterministic, formally verifiable core utilities powering all `lakeport-primitives`:
1. `Slot` / `asChild` prop merging onto a child `StyledView` root while preserving `View.valid`,
   `a11y` (`ViewApi.A11yProps.merge`), `nodeRef`, `lifecycle`, and `eventPolicies`.
2. `Controllable` — controlled & uncontrolled state abstraction.
3. `Presence` — mount / unmount animation lifecycle state machine.
4. `PortalStack` — top-level overlay layer stacking manager emitting `data-lp-portal-layer`,
   z-index CSS variables, semantic `<dialog>` / `ariaModal` metadata, and top-layer dismissal.
5. `DismissableLayer` — Escape key & outside-pointer dismissal respecting top-most portal layer.
6. `FocusScope` — focus trapping, Tab/Shift+Tab cycling, `ViewApi.FocusCommand` emission,
   `NodeRef` binding, and focus restoration on unmount.
7. `RovingFocusGroup` — arrow-key (horizontal/vertical, LTR/RTL), Home/End, and typeahead navigation
   (100% total, zero panic indexing).
8. `Popper` — anchor-relative floating positioning with side flip, shift, and clamping backed by
   `ViewApi.LayoutChannel`, `ViewApi.LayoutRect`, and `ViewApi.NodeRef`.
-/

namespace LakeportPrimitives

open LakeportStyle ViewApi

/-! ## 1. `Slot` / `asChild` Prop Merging -/

/-- Props that a primitive can either render on its own wrapper tag or merge into its child (`asChild`). -/
structure SlotProps (E F : Type) where
  attrs : Attrs := {}
  aria : AriaProps := {}
  bindings : List (ElementBinding E) := []
  enabled : Bool := true
  asChild : Bool := false
  deriving Inhabited

namespace Slot

/-- Merge two `Attrs` records: concatenates classes, merges `styleVars` / `dataAttrs`,
    merges `a11y` via `ViewApi.A11yProps.merge`, appends `eventPolicies`, and preserves
    `nodeRef`, `lifecycle`, `draggable`, and `dropZone` (`child` overrides). -/
def mergeAttrs (slot child : Attrs) : Attrs := {
  className := mergeClasses slot.className child.className
  styleVars := mergePairs slot.styleVars child.styleVars
  dataAttrs := mergePairs slot.dataAttrs child.dataAttrs
  draggable := child.draggable.orElse fun _ => slot.draggable
  dropZone := child.dropZone.orElse fun _ => slot.dropZone
  a11y := ViewApi.A11yProps.merge slot.a11y child.a11y
  eventPolicies := slot.eventPolicies ++ child.eventPolicies
  nodeRef := child.nodeRef.orElse fun _ => slot.nodeRef
  lifecycle := child.lifecycle.orElse fun _ => slot.lifecycle
}

/-- Merge two `ViewApi.Presentation` records; `child` overrides colliding keys and appends classes. -/
def mergePresentation (slot child : Presentation) : Presentation :=
  let cls :=
    if slot.className.isEmpty then child.className
    else if child.className.isEmpty then slot.className
    else slot.className ++ " " ++ child.className
  { className := cls
    styleVars := mergePairs slot.styleVars child.styleVars
    dataAttrs := mergePairs slot.dataAttrs child.dataAttrs }

/-- Merge `SlotProps` directly onto the root element of an existing `StyledView`.
    Merges `a11y` via `ViewApi.A11yProps.merge`, `eventPolicies`, `nodeRef`, and `lifecycle`
    so `asChild` never drops accessibility or imperative metadata.
    If the child is a bare text node, wraps it in a `<span>` so semantics are never dropped.
    Preserves `View.valid = true` unconditionally. -/
def mergeOnto {E F : Type} (sp : SlotProps E F) (childView : StyledView E F) : StyledView E F :=
  let slotAttrs := withAria sp.attrs sp.aria
  let slotPres := slotAttrs.presentation
  let slotBindings := mkBindings sp.bindings
  let slotLabel := sp.aria.label.getD (sp.attrs.a11y.ariaLabel.getD "")
  let slotEnabled := sp.enabled && !(sp.aria.disabled.getD false)
  match htree : childView.tree with
  | .element p cs =>
    let mergedProps : ElementProps E F := {
      p with
      label := if p.label.isEmpty then slotLabel else p.label
      enabled := p.enabled && slotEnabled
      bindings := mergeBindings p.bindings slotBindings
      presentation := mergePresentation slotPres p.presentation
      draggable := p.draggable.orElse fun _ => slotAttrs.draggable.map fun n => ⟨n⟩
      dropZone := p.dropZone.orElse fun _ => slotAttrs.dropZone.map fun n => ⟨n⟩
      a11y := ViewApi.A11yProps.merge slotAttrs.a11y p.a11y
      eventPolicies := slotAttrs.eventPolicies ++ p.eventPolicies
      nodeRef := p.nodeRef.orElse fun _ => slotAttrs.nodeRef
      lifecycle := p.lifecycle.orElse fun _ => slotAttrs.lifecycle
    }
    have hvalid : (View.element mergedProps cs).valid = true := by
      have hv := childView.valid
      rw [htree] at hv
      simpa [View.valid, ElementProps.valid, mergedProps] using hv
    ⟨.element mergedProps cs, hvalid⟩
  | .text _ =>
    containerEl .span sp.attrs sp.aria sp.bindings sp.enabled [child childView]

theorem mergeOnto_valid {E F : Type} (sp : SlotProps E F) (childView : StyledView E F) :
    (mergeOnto sp childView).tree.valid = true :=
  (mergeOnto sp childView).valid

theorem mergeOnto_element_a11y {E F : Type} (sp : SlotProps E F) (childView : StyledView E F)
    (p : ElementProps E F) (cs : List (ChildAddress × View E F))
    (h : childView.tree = .element p cs) :
    ∃ p', (mergeOnto sp childView).tree = .element p' cs ∧
      p'.a11y = ViewApi.A11yProps.merge (withAria sp.attrs sp.aria).a11y p.a11y ∧
      p'.nodeRef = (p.nodeRef.orElse fun _ => (withAria sp.attrs sp.aria).nodeRef) ∧
      p'.lifecycle = (p.lifecycle.orElse fun _ => (withAria sp.attrs sp.aria).lifecycle) ∧
      p'.eventPolicies = (withAria sp.attrs sp.aria).eventPolicies ++ p.eventPolicies := by
  unfold mergeOnto
  split
  · rename_i p0 cs0 heq
    rw [h] at heq
    cases heq
    exact ⟨_, rfl, rfl, rfl, rfl, rfl⟩
  · rename_i s heq
    rw [h] at heq
    cases heq

/-- Render using `asChild` when enabled and a single child view is provided; otherwise wrap in `fallbackTag`. -/
def render {E F : Type} (fallbackTag : ContainerTag) (sp : SlotProps E F)
    (childOpt : Option (StyledView E F) := none)
    (slots : List (List (Child E F)) := []) : StyledView E F :=
  if sp.asChild then
    match childOpt with
    | some cv => mergeOnto sp cv
    | none => containerEl fallbackTag sp.attrs sp.aria sp.bindings sp.enabled slots
  else
    let allSlots := match childOpt with
      | some cv => [child cv] ++ slots
      | none => slots
    containerEl fallbackTag sp.attrs sp.aria sp.bindings sp.enabled allSlots

end Slot

/-! ## 2. `ControllableState` -/

/-- Supports both controlled (`controlled = some v`) and uncontrolled (`controlled = none`) usage. -/
structure Controllable (α : Type) where
  controlled : Option α := none
  internal : α
  deriving Repr, DecidableEq

namespace Controllable

def mkUncontrolled {α : Type} (defaultValue : α) : Controllable α :=
  { controlled := none, internal := defaultValue }

def mkControlled {α : Type} (value : α) : Controllable α :=
  { controlled := some value, internal := value }

def isControlled {α : Type} (c : Controllable α) : Bool :=
  c.controlled.isSome

/-- The active value: controlled value when supplied, otherwise internal state. -/
def current {α : Type} (c : Controllable α) : α :=
  c.controlled.getD c.internal

/-- Request a transition to `next`.
    In uncontrolled mode, updates `internal`; in controlled mode, keeps `controlled` intact
    and returns `emitted = some next` so the parent can update its state. -/
def update {α : Type} [BEq α] (c : Controllable α) (next : α) : Controllable α × Option α :=
  let changed := !(c.current == next)
  let emitted := if changed then some next else none
  match c.controlled with
  | some _ => (c, emitted)
  | none => ({ c with internal := next }, emitted)

/-- Update the externally controlled prop while preserving internal fallback state. -/
def syncControlled {α : Type} (c : Controllable α) (next : Option α) : Controllable α :=
  { c with controlled := next }

end Controllable

/-! ## 3. `Presence` (Mount/Unmount Animation Lifecycle) -/

inductive PresenceState where
  | unmounted
  | mounting
  | mounted
  | unmounting
  deriving Repr, DecidableEq, Inhabited

inductive PresenceEvent where
  | openRequested
  | closeRequested
  | animationStart
  | animationEnd
  deriving Repr, DecidableEq, Inhabited

namespace Presence

def ofBool (isOpen : Bool) : PresenceState :=
  if isOpen then .mounted else .unmounted

def isMounted : PresenceState → Bool
  | .unmounted => false
  | _ => true

def dataState : PresenceState → String
  | .mounting | .mounted => "open"
  | .unmounting | .unmounted => "closed"

/-- Transition `PresenceState`. When `animated = false`, open/close skip intermediate phases. -/
def transition (animated : Bool := true) : PresenceState → PresenceEvent → PresenceState
  | .unmounted, .openRequested => if animated then .mounting else .mounted
  | .unmounted, .closeRequested => .unmounted
  | .unmounted, .animationStart => .unmounted
  | .unmounted, .animationEnd => .unmounted
  | .mounting, .openRequested => .mounting
  | .mounting, .closeRequested => if animated then .unmounting else .unmounted
  | .mounting, .animationStart => .mounting
  | .mounting, .animationEnd => .mounted
  | .mounted, .openRequested => .mounted
  | .mounted, .closeRequested => if animated then .unmounting else .unmounted
  | .mounted, .animationStart => .mounted
  | .mounted, .animationEnd => .mounted
  | .unmounting, .openRequested => if animated then .mounting else .mounted
  | .unmounting, .closeRequested => .unmounting
  | .unmounting, .animationStart => .unmounting
  | .unmounting, .animationEnd => .unmounted

end Presence

abbrev PresenceState.isMounted := Presence.isMounted
abbrev PresenceState.dataState := Presence.dataState
abbrev PresenceState.transition (s : PresenceState) (ev : PresenceEvent) (animated : Bool := true) : PresenceState :=
  Presence.transition animated s ev

/-! ## 4. `Portal` & Overlay Layer Stacking -/

inductive PortalLayerKind where
  | popover
  | dropdown
  | tooltip
  | sheet
  | dialog
  | alertDialog
  | toast
  deriving Repr, DecidableEq, Inhabited

namespace PortalLayerKind

def toString : PortalLayerKind → String
  | .popover => "popover"
  | .dropdown => "dropdown"
  | .tooltip => "tooltip"
  | .sheet => "sheet"
  | .dialog => "dialog"
  | .alertDialog => "alertdialog"
  | .toast => "toast"

def isDialogLike : PortalLayerKind → Bool
  | .dialog | .alertDialog | .sheet => true
  | _ => false

end PortalLayerKind

structure PortalEntry where
  id : String
  kind : PortalLayerKind
  modal : Bool := false
  deriving Repr, DecidableEq, Inhabited

/-- Ordered overlay layer stack (tail is top-most visually and receives Escape first). -/
structure PortalStack where
  entries : List PortalEntry := []
  baseZIndex : Nat := 50
  zStep : Nat := 10
  deriving Repr, DecidableEq, Inhabited

namespace PortalStack

def empty : PortalStack := {}

def contains (s : PortalStack) (id : String) : Bool :=
  s.entries.any (·.id == id)

def entryOf? (s : PortalStack) (id : String) : Option PortalEntry :=
  s.entries.find? (·.id == id)

/-- Push (or promote to top) a portal entry. -/
def push (s : PortalStack) (entry : PortalEntry) : PortalStack :=
  let filtered := s.entries.filter (·.id != entry.id)
  { s with entries := filtered ++ [entry] }

/-- Remove a portal entry by id. -/
def remove (s : PortalStack) (id : String) : PortalStack :=
  { s with entries := s.entries.filter (·.id != id) }

/-- Top-most overlay entry, if any. -/
def top (s : PortalStack) : Option PortalEntry :=
  s.entries.getLast?

def isTopMost (s : PortalStack) (id : String) : Bool :=
  match s.top with
  | some e => e.id == id
  | none => false

/-- Return 0-based index of `id` in stack. -/
def indexOf? (s : PortalStack) (id : String) : Option Nat :=
  let rec go (i : Nat) : List PortalEntry → Option Nat
    | [] => none
    | e :: rest => if e.id == id then some i else go (i + 1) rest
  go 0 s.entries

/-- Compute z-index for a given layer position. -/
def zIndexAt (s : PortalStack) (pos : Nat) : Nat :=
  s.baseZIndex + pos * s.zStep

/-- Compute z-index for a portal entry by id (falls back to top-most + 1 if absent). -/
def zIndex (s : PortalStack) (id : String) : Nat :=
  match s.indexOf? id with
  | some idx => s.zIndexAt idx
  | none => s.zIndexAt s.entries.length

/-- Modal backdrop sits 1 layer below its portal content. -/
def backdropZIndex (s : PortalStack) (id : String) : Nat :=
  s.zIndex id - 1

/-- Whether any active modal overlay is present on the stack. -/
def hasModal (s : PortalStack) : Bool :=
  s.entries.any (·.modal)

/-- Top-most modal overlay id, if any. -/
def topModalId (s : PortalStack) : Option String :=
  (s.entries.filter (·.modal)).getLast?.map (·.id)

/-- Dismiss only the top-most layer when Escape is pressed, returning the updated stack and dismissed entry. -/
def dismissTopOnEscape (s : PortalStack) (key : KeyData) : PortalStack × Option PortalEntry :=
  if key.key == "Escape" then
    match s.top with
    | some entry => (s.remove entry.id, some entry)
    | none => (s, none)
  else
    (s, none)

/-- Render children inside a top-level portal layer with `data-lp-portal-layer`, `--lp-z-index`,
    `--lp-portal-backdrop-z`, top-layer ordering markers, and semantic `<dialog>` / `ariaModal`
    when the entry is modal or dialog-like. -/
def renderLayer {E F : Type} (s : PortalStack) (id : String) (attrs : Attrs := {})
    (aria : AriaProps := {}) (bindings : List (ElementBinding E) := [])
    (slots : List (List (Child E F))) : StyledView E F :=
  let z := s.zIndex id
  let bz := s.backdropZIndex id
  let entryOpt := s.entryOf? id
  let kindStr := (entryOpt.map fun e => e.kind.toString).getD "layer"
  let isTop := s.entries.isEmpty || s.isTopMost id
  let layerAttrs : Attrs := {
    attrs with
    styleVars := mergePairs [
      ("--lp-z-index", toString z),
      ("--lp-portal-backdrop-z", toString bz)
    ] attrs.styleVars
    dataAttrs := mergePairs [
      ("lp-portal-layer", id),
      ("portal-layer", id),
      ("portal-kind", kindStr),
      ("portal-z", toString z),
      ("portal-topmost", if isTop then "true" else "false")
    ] attrs.dataAttrs
  }
  match entryOpt with
  | some entry =>
    if entry.modal || entry.kind.isDialogLike then
      let defaultRole : AriaRole :=
        match entry.kind with
        | .alertDialog => .alertdialog
        | _ => .dialog
      let layerAria := AriaProps.merge
        { id := some id, role := some defaultRole, modal := some entry.modal, dataState := some "open" }
        aria
      dialogEl true entry.modal layerAttrs layerAria bindings slots
    else
      let layerAria := AriaProps.merge { id := some id, dataState := some "open" } aria
      containerEl .div layerAttrs layerAria bindings true slots
  | none =>
    let layerAria := AriaProps.merge { id := some id } aria
    containerEl .div layerAttrs layerAria bindings true slots

/-- Render a top-level portal root container hosting all active overlays outside clipped ancestors. -/
def renderRoot {E F : Type} (s : PortalStack) (attrs : Attrs := {})
    (layers : List (List (Child E F))) : StyledView E F :=
  let rootAttrs : Attrs := {
    attrs with
    styleVars := mergePairs [("--lp-portal-base-z", toString s.baseZIndex)] attrs.styleVars
    dataAttrs := mergePairs [
      ("lp-portal-root", "true"),
      ("portal-count", toString s.entries.length),
      ("portal-modal", if s.hasModal then "true" else "false")
    ] attrs.dataAttrs
  }
  containerEl .div rootAttrs {} [] true layers

end PortalStack

/-! ## 5. `DismissableLayer` -/

inductive DismissReason where
  | escapeKey
  | pointerDownOutside
  | focusOutside
  | interactOutside
  deriving Repr, DecidableEq, Inhabited

structure DismissableConfig where
  dismissOnEscape : Bool := true
  dismissOnPointerDownOutside : Bool := true
  dismissOnFocusOutside : Bool := false
  disableOutsidePointerEvents : Bool := false
  deriving Repr, DecidableEq, Inhabited

namespace DismissableLayer

/-- Decide whether a keydown event should dismiss layer `layerId`.
    Only the top-most layer in `stack` responds to Escape (preventing stacked dialogs
    from all closing simultaneously). -/
def handleKey (cfg : DismissableConfig) (stack : PortalStack) (layerId : String)
    (key : KeyData) : Option DismissReason :=
  if cfg.dismissOnEscape && key.key == "Escape" && (stack.entries.isEmpty || stack.isTopMost layerId) then
    some .escapeKey
  else
    none

/-- Decide whether an outside pointer-down should dismiss layer `layerId`. -/
def handlePointerDownOutside (cfg : DismissableConfig) (stack : PortalStack) (layerId : String) :
    Option DismissReason :=
  if cfg.dismissOnPointerDownOutside && (stack.entries.isEmpty || stack.isTopMost layerId) then
    some .pointerDownOutside
  else
    none

/-- Decide whether an outside focus shift should dismiss layer `layerId`. -/
def handleFocusOutside (cfg : DismissableConfig) (stack : PortalStack) (layerId : String) :
    Option DismissReason :=
  if cfg.dismissOnFocusOutside && (stack.entries.isEmpty || stack.isTopMost layerId) then
    some .focusOutside
  else
    none

end DismissableLayer

/-! ## 6. `FocusScope` (Focus Trap, `FocusCommand` Emission, `NodeRef` & Restore) -/

structure FocusScopeState where
  trapped : Bool := true
  loop : Bool := true
  focusableIds : List String := []
  activeId : Option String := none
  restoreId : Option String := none
  /-- Declarative `ViewApi.FocusCommand` emitted on mount, Tab cycling, and unmount restore. -/
  pendingCommand : Option ViewApi.FocusCommand := none
  /-- Optional imperative `NodeRef` attached to the focus-scope container. -/
  containerRef : Option ViewApi.NodeRef := none
  /-- Optional mapping from element id to imperative `NodeRef` for `NodeCommand` emission. -/
  itemRefs : List (String × ViewApi.NodeRef) := []
  deriving Repr, DecidableEq, Inhabited

namespace FocusScope

/-- Mount a focus scope, recording `previousActiveId` for restoration and emitting a
    `FocusCommand.focus` for the initial target element. -/
def mount (trapped : Bool := true) (loop : Bool := true)
    (focusableIds : List String) (previousActiveId : Option String := none)
    (initialFocusId : Option String := none)
    (containerRef : Option ViewApi.NodeRef := none)
    (itemRefs : List (String × ViewApi.NodeRef) := []) : FocusScopeState :=
  let target :=
    match initialFocusId with
    | some id => if focusableIds.contains id then some id else focusableIds.head?
    | none => focusableIds.head?
  { trapped, loop, focusableIds, activeId := target, restoreId := previousActiveId,
    pendingCommand := target.map FocusCommand.focus,
    containerRef, itemRefs }

/-- Unmount the focus scope, emitting a `FocusCommand.focus` to `restoreId` (or `FocusCommand.blur`
    on the active element if no restore target was recorded) and returning the restored id. -/
def unmount (s : FocusScopeState) : FocusScopeState × Option String :=
  let cmd : Option FocusCommand :=
    match s.restoreId with
    | some rid => some (.focus rid)
    | none => s.activeId.map FocusCommand.blur
  ({ s with activeId := none, trapped := false, pendingCommand := cmd }, s.restoreId)

/-- Unmount the focus scope and return both the updated state and the emitted `FocusCommand`. -/
def unmountWithCommand (s : FocusScopeState) : FocusScopeState × Option FocusCommand :=
  let (next, _) := unmount s
  (next, next.pendingCommand)

private def findIndex? (xs : List String) (target : String) : Option Nat :=
  let rec go (i : Nat) : List String → Option Nat
    | [] => none
    | x :: rest => if x == target then some i else go (i + 1) rest
  go 0 xs

/-- Move focus forward (Tab) inside the focus scope and emit `FocusCommand.focus`. -/
def tabForward (s : FocusScopeState) : FocusScopeState :=
  match s.focusableIds with
  | [] => { s with activeId := none, pendingCommand := none }
  | first :: _ =>
    let len := s.focusableIds.length
    let nextActive : Option String :=
      match s.activeId.bind (findIndex? s.focusableIds) with
      | none => some first
      | some idx =>
        if idx + 1 < len then
          s.focusableIds[idx + 1]?
        else if s.loop || s.trapped then
          some first
        else
          s.activeId
    { s with activeId := nextActive, pendingCommand := nextActive.map FocusCommand.focus }

/-- Move focus backward (Shift+Tab) inside the focus scope and emit `FocusCommand.focus`. -/
def tabBackward (s : FocusScopeState) : FocusScopeState :=
  match s.focusableIds with
  | [] => { s with activeId := none, pendingCommand := none }
  | _ =>
    let last := s.focusableIds.getLast?
    let nextActive : Option String :=
      match s.activeId.bind (findIndex? s.focusableIds) with
      | none => last
      | some 0 =>
        if s.loop || s.trapped then last else s.activeId
      | some (idx + 1) =>
        s.focusableIds[idx]?
    { s with activeId := nextActive, pendingCommand := nextActive.map FocusCommand.focus }

/-- Programmatically request focus on an element id within the scope. -/
def requestFocus (s : FocusScopeState) (id : String) : FocusScopeState :=
  { s with activeId := some id, pendingCommand := some (.focus id) }

/-- Programmatically request blur on an element id within the scope. -/
def requestBlur (s : FocusScopeState) (id : String) : FocusScopeState :=
  let nextActive := if s.activeId == some id then none else s.activeId
  { s with activeId := nextActive, pendingCommand := some (.blur id) }

/-- Clear `pendingCommand` after host reconciliation acknowledges it. -/
def clearCommand (s : FocusScopeState) : FocusScopeState :=
  { s with pendingCommand := none }

/-- Handle Tab / Shift+Tab keydown within the scope. Returns updated state and whether key was handled. -/
def handleKey (s : FocusScopeState) (key : KeyData) : FocusScopeState × Bool :=
  if key.key == "Tab" && s.trapped then
    if key.modifiers.shift then (tabBackward s, true)
    else (tabForward s, true)
  else
    (s, false)

/-- Project `pendingCommand` onto an imperative `ViewApi.NodeCommand` when a `NodeRef` is registered. -/
def imperativeCommand (s : FocusScopeState) : Option NodeCommand :=
  match s.pendingCommand with
  | some (.focus targetId) =>
    (s.itemRefs.lookup targetId).map fun ref => { ref, command := .focus }
  | some (.blur targetId) =>
    (s.itemRefs.lookup targetId).map fun ref => { ref, command := .blur }
  | none => none

/-- Attach `FocusScopeState`'s `pendingCommand` and `containerRef` onto `Attrs`. -/
def applyToAttrs (s : FocusScopeState) (attrs : Attrs := {}) : Attrs :=
  { attrs with
    a11y := ViewApi.A11yProps.merge { focusCommand := s.pendingCommand } attrs.a11y
    nodeRef := s.containerRef.orElse fun _ => attrs.nodeRef }

/-- Build `Attrs` for a focusable item inside the scope, wiring its `a11y.id`, `tabIndex`,
    matching `a11y.focusCommand`, and registered `NodeRef`. -/
def itemAttrs (s : FocusScopeState) (id : String) (attrs : Attrs := {}) : Attrs :=
  let cmd : Option FocusCommand :=
    match s.pendingCommand with
    | some (.focus tid) => if tid == id then some (.focus tid) else none
    | some (.blur tid) => if tid == id then some (.blur tid) else none
    | none => none
  { attrs with
    a11y := ViewApi.A11yProps.merge
      { id := some id, tabIndex := some 0, focusCommand := cmd } attrs.a11y
    nodeRef := (s.itemRefs.lookup id).orElse fun _ => attrs.nodeRef }

/-- Render a focus-trapped container emitting `a11y.focusCommand`, `nodeRef`, and `keyDown` binding. -/
def scopeContainer {E F : Type} (s : FocusScopeState) (onKeyDown : Option E := none)
    (attrs : Attrs := {}) (aria : AriaProps := {})
    (slots : List (List (Child E F))) : StyledView E F :=
  let mergedAria : AriaProps :=
    AriaProps.merge { focusCommand := s.pendingCommand } aria
  let mergedAttrs : Attrs :=
    { attrs with nodeRef := s.containerRef.orElse fun _ => attrs.nodeRef }
  containerEl .div mergedAttrs mergedAria (optBinding .keyDown onKeyDown) true slots

end FocusScope

def FocusScopeState.tabForward := FocusScope.tabForward
def FocusScopeState.tabBackward := FocusScope.tabBackward
def FocusScopeState.unmount := FocusScope.unmount
def FocusScopeState.unmountWithCommand := FocusScope.unmountWithCommand
def FocusScopeState.handleKey := FocusScope.handleKey
def FocusScopeState.requestFocus := FocusScope.requestFocus
def FocusScopeState.requestBlur := FocusScope.requestBlur
def FocusScopeState.clearCommand := FocusScope.clearCommand
def FocusScopeState.imperativeCommand := FocusScope.imperativeCommand

/-! ## 7. `RovingFocusGroup` (Arrow Keys, Home/End, Typeahead) -/

structure RovingItem where
  id : String
  label : String := ""
  disabled : Bool := false
  deriving Repr, DecidableEq, Inhabited

structure RovingFocusState where
  orientation : Orientation := .horizontal
  dir : Direction := .ltr
  loop : Bool := true
  currentId : Option String := none
  typeaheadBuffer : String := ""
  lastTypeaheadMs : Nat := 0
  deriving Repr, DecidableEq, Inhabited

namespace RovingFocus

/-- Filter to enabled items in document order. -/
def enabledItems (items : List RovingItem) : List RovingItem :=
  items.filter (!·.disabled)

private def indexOfItem (items : List RovingItem) (id : String) : Option Nat :=
  let rec go (i : Nat) : List RovingItem → Option Nat
    | [] => none
    | x :: rest => if x.id == id then some i else go (i + 1) rest
  go 0 items

/-- Move to the first enabled item. -/
def focusFirst (items : List RovingItem) : Option String :=
  (enabledItems items).head?.map (·.id)

/-- Move to the last enabled item. -/
def focusLast (items : List RovingItem) : Option String :=
  (enabledItems items).getLast?.map (·.id)

/-- Step forward (+1) or backward (-1) across enabled items, skipping all disabled items.
    Uses total indexing (`get?`) with zero panic operations. -/
def step (items : List RovingItem) (currentId : Option String) (forward : Bool) (loop : Bool := true) :
    Option String :=
  let enabled := enabledItems items
  match enabled with
  | [] => none
  | first :: _ =>
    let len := enabled.length
    match currentId.bind (indexOfItem enabled) with
    | none => if forward then some first.id else enabled.getLast?.map (·.id)
    | some idx =>
      if forward then
        if idx + 1 < len then (enabled[idx + 1]?).map (·.id)
        else if loop then some first.id
        else (enabled[idx]?).map (·.id)
      else
        match idx with
        | 0 => if loop then enabled.getLast?.map (·.id) else some first.id
        | k + 1 => (enabled[k]?).map (·.id)

/-- Lowercase ASCII helper for deterministic, locale-independent typeahead matching. -/
def toLowerAscii (s : String) : String :=
  String.ofList (s.toList.map Char.toLower)

/-- Typeahead search starting after `currentId`, wrapping around enabled items. -/
def findTypeahead (items : List RovingItem) (currentId : Option String) (query : String) :
    Option String :=
  let q := toLowerAscii query
  if q.isEmpty then none
  else
    let enabled := enabledItems items
    let startIdx := match currentId.bind (indexOfItem enabled) with
      | some idx => (idx + 1) % max 1 enabled.length
      | none => 0
    let rotated := enabled.drop startIdx ++ enabled.take startIdx
    (rotated.find? fun it => (toLowerAscii it.label).startsWith q).map (·.id)

/-- Determine if a key string is a single printable character for typeahead. -/
def isPrintableChar (key : String) : Bool :=
  match key.toList with
  | [c] => c.toNat >= 32 && c.toNat != 127 && c != ' '
  | _ => false

/-- Handle arrow keys, Home/End, and printable typeahead on a `RovingFocusGroup`. -/
def handleKey (st : RovingFocusState) (items : List RovingItem) (key : KeyData)
    (nowMs : Nat := 0) (typeaheadResetMs : Nat := 500) : RovingFocusState × Bool :=
  if key.modifiers.control || key.modifiers.alt || key.modifiers.«meta» then
    (st, false)
  else
    let nextKey :=
      match st.orientation, st.dir with
      | .horizontal, .ltr => key.key == "ArrowRight"
      | .horizontal, .rtl => key.key == "ArrowLeft"
      | .vertical, _ => key.key == "ArrowDown"
    let prevKey :=
      match st.orientation, st.dir with
      | .horizontal, .ltr => key.key == "ArrowLeft"
      | .horizontal, .rtl => key.key == "ArrowRight"
      | .vertical, _ => key.key == "ArrowUp"
    if nextKey then
      ({ st with currentId := step items st.currentId true st.loop }, true)
    else if prevKey then
      ({ st with currentId := step items st.currentId false st.loop }, true)
    else if key.key == "Home" then
      ({ st with currentId := focusFirst items }, true)
    else if key.key == "End" then
      ({ st with currentId := focusLast items }, true)
    else if isPrintableChar key.key then
      let freshBuf :=
        if nowMs >= st.lastTypeaheadMs && nowMs - st.lastTypeaheadMs <= typeaheadResetMs then
          st.typeaheadBuffer ++ key.key
        else
          key.key
      let found := findTypeahead items st.currentId freshBuf
      let nextId := found.orElse fun _ => st.currentId
      ({ st with currentId := nextId, typeaheadBuffer := freshBuf, lastTypeaheadMs := nowMs }, found.isSome)
    else
      (st, false)

end RovingFocus

/-! ## 8. `Popper` / Floating Positioning (`LayoutChannel` & `LayoutRect` Backed) -/

inductive Side where
  | top
  | right
  | bottom
  | left
  deriving Repr, DecidableEq, Inhabited

namespace Side

def toString : Side → String
  | .top => "top"
  | .right => "right"
  | .bottom => "bottom"
  | .left => "left"

def opposite : Side → Side
  | .top => .bottom
  | .bottom => .top
  | .left => .right
  | .right => .left

end Side

inductive Align where
  | start
  | center
  | «end»
  deriving Repr, DecidableEq, Inhabited

namespace Align

def toString : Align → String
  | .start => "start"
  | .center => "center"
  | .«end» => "end"

end Align

/-- Integer-pixel rectangle (logical px; deterministic across all targets, no NaN/Inf). -/
structure Rect where
  x : Int := 0
  y : Int := 0
  width : Int := 0
  height : Int := 0
  deriving Repr, DecidableEq, Inhabited

namespace Rect

/-- Convert a core `ViewApi.LayoutRect` (thousandths of a logical pixel / milli-px) into logical px. -/
def ofLayoutRect (r : ViewApi.LayoutRect) : Rect :=
  { x := r.x / 1000
    y := r.y / 1000
    width := Int.ofNat (r.width / 1000)
    height := Int.ofNat (r.height / 1000) }

/-- Extract the viewport bounds (logical px) from a measured `ViewApi.LayoutRect`, if reported. -/
def viewportOfLayoutRect? (r : ViewApi.LayoutRect) : Option Rect :=
  if r.viewportWidth > 0 && r.viewportHeight > 0 then
    some { x := 0, y := 0, width := Int.ofNat (r.viewportWidth / 1000), height := Int.ofNat (r.viewportHeight / 1000) }
  else
    none

end Rect

/-- Pair of imperative `NodeRef` handles used by `Popper` to measure anchor and floating content via `LayoutChannel`. -/
structure PopperMeasurementRefs where
  anchorRef : ViewApi.NodeRef
  contentRef : ViewApi.NodeRef
  deriving Repr, DecidableEq, Inhabited

structure PopperConfig where
  side : Side := .bottom
  align : Align := .center
  sideOffset : Int := 4
  alignOffset : Int := 0
  avoidCollisions : Bool := true
  collisionPadding : Int := 8
  deriving Repr, DecidableEq, Inhabited

structure PopperPlacement where
  x : Int
  y : Int
  actualSide : Side
  actualAlign : Align
  deriving Repr, DecidableEq, Inhabited

namespace Popper

private def clampInt (lo hi v : Int) : Int :=
  if hi < lo then lo
  else if v < lo then lo
  else if v > hi then hi
  else v

private def rawCoords (anchor content : Rect) (side : Side) (align : Align)
    (sideOffset alignOffset : Int) : Int × Int :=
  let alignX := match align with
    | .start => anchor.x + alignOffset
    | .center => anchor.x + (anchor.width - content.width) / 2 + alignOffset
    | .«end» => anchor.x + anchor.width - content.width + alignOffset
  let alignY := match align with
    | .start => anchor.y + alignOffset
    | .center => anchor.y + (anchor.height - content.height) / 2 + alignOffset
    | .«end» => anchor.y + anchor.height - content.height + alignOffset
  match side with
  | .top => (alignX, anchor.y - content.height - sideOffset)
  | .bottom => (alignX, anchor.y + anchor.height + sideOffset)
  | .left => (anchor.x - content.width - sideOffset, alignY)
  | .right => (anchor.x + anchor.width + sideOffset, alignY)

private def overflowsSide (viewport content : Rect) (side : Side) (x y pad : Int) : Bool :=
  match side with
  | .top => y < viewport.y + pad
  | .bottom => y + content.height > viewport.y + viewport.height - pad
  | .left => x < viewport.x + pad
  | .right => x + content.width > viewport.x + viewport.width - pad

/-- Compute collision-aware floating position relative to `anchor` within `viewport`
    with side flip, cross-axis shift, and viewport clamping. -/
def computePosition (anchor content viewport : Rect) (cfg : PopperConfig := {}) : PopperPlacement :=
  let (x0, y0) := rawCoords anchor content cfg.side cfg.align cfg.sideOffset cfg.alignOffset
  let (side1, x1, y1) :=
    if cfg.avoidCollisions && overflowsSide viewport content cfg.side x0 y0 cfg.collisionPadding then
      let flipped := cfg.side.opposite
      let (fx, fy) := rawCoords anchor content flipped cfg.align cfg.sideOffset cfg.alignOffset
      if !overflowsSide viewport content flipped fx fy cfg.collisionPadding then
        (flipped, fx, fy)
      else
        (cfg.side, x0, y0)
    else
      (cfg.side, x0, y0)
  let (finalX, finalY) :=
    if cfg.avoidCollisions then
      let minX := viewport.x + cfg.collisionPadding
      let maxX := viewport.x + viewport.width - content.width - cfg.collisionPadding
      let minY := viewport.y + cfg.collisionPadding
      let maxY := viewport.y + viewport.height - content.height - cfg.collisionPadding
      (clampInt minX maxX x1, clampInt minY maxY y1)
    else
      (x1, y1)
  { x := finalX, y := finalY, actualSide := side1, actualAlign := cfg.align }

/-- Compute floating position directly from measured core `ViewApi.LayoutRect` values (milli-px). -/
def computeFromLayoutRects (anchorLayout contentLayout : ViewApi.LayoutRect)
    (cfg : PopperConfig := {})
    (fallbackViewport : Rect := { x := 0, y := 0, width := 1024, height := 768 }) : PopperPlacement :=
  let anchor := Rect.ofLayoutRect anchorLayout
  let content := Rect.ofLayoutRect contentLayout
  let viewport :=
    (Rect.viewportOfLayoutRect? anchorLayout).orElse (fun _ => Rect.viewportOfLayoutRect? contentLayout)
      |>.getD fallbackViewport
  computePosition anchor content viewport cfg

/-- Enqueue synchronous `NodeCommand.measure` requests for both anchor and floating content on `LayoutChannel`. -/
def requestMeasurements (ch : ViewApi.LayoutChannel) (refs : PopperMeasurementRefs) :
    List ViewApi.NodeCommand × ViewApi.LayoutChannel :=
  let (_, cmdA, ch1) := ch.requestMeasure refs.anchorRef
  let (_, cmdC, ch2) := ch1.requestMeasure refs.contentRef
  ([cmdA, cmdC], ch2)

/-- Compute anchor-relative floating coordinates from measurements already resolved in `LayoutChannel`. -/
def computeFromChannel (ch : ViewApi.LayoutChannel) (refs : PopperMeasurementRefs)
    (cfg : PopperConfig := {})
    (fallbackViewport : Rect := { x := 0, y := 0, width := 1024, height := 768 }) :
    Option PopperPlacement :=
  match ch.latestRect? refs.anchorRef, ch.latestRect? refs.contentRef with
  | some anchorLayout, some contentLayout =>
    some (computeFromLayoutRects anchorLayout contentLayout cfg fallbackViewport)
  | _, _ => none

/-- Measure both anchor and content synchronously via `LayoutChannel.measureSync` and compute placement. -/
def measureAndCompute (ch : ViewApi.LayoutChannel) (refs : PopperMeasurementRefs)
    (hostMeasure : ViewApi.NodeRef → ViewApi.LayoutRect)
    (cfg : PopperConfig := {})
    (fallbackViewport : Rect := { x := 0, y := 0, width := 1024, height := 768 }) :
    PopperPlacement × ViewApi.LayoutChannel :=
  let (anchorLayout, ch1) := ch.measureSync refs.anchorRef hostMeasure
  let (contentLayout, ch2) := ch1.measureSync refs.contentRef hostMeasure
  (computeFromLayoutRects anchorLayout contentLayout cfg fallbackViewport, ch2)

/-- Attach the anchor `NodeRef` to an anchor element's `Attrs` for `LayoutChannel` measurement. -/
def anchorAttrs (ref : ViewApi.NodeRef) (attrs : Attrs := {}) : Attrs :=
  { attrs with nodeRef := some ref }

/-- Project `PopperPlacement` into CSS custom properties (`--lp-popper-x`, `--lp-popper-y`),
    `data-side` / `data-align`, and optional content `NodeRef`. -/
def toAttrs (p : PopperPlacement) (attrs : Attrs := {})
    (contentRef : Option ViewApi.NodeRef := none) : Attrs := {
  attrs with
  styleVars := mergePairs [
    ("--lp-popper-x", s!"{p.x}px"),
    ("--lp-popper-y", s!"{p.y}px")
  ] attrs.styleVars
  dataAttrs := mergePairs [
    ("side", p.actualSide.toString),
    ("align", p.actualAlign.toString)
  ] attrs.dataAttrs
  nodeRef := contentRef.orElse fun _ => attrs.nodeRef
}

end Popper

end LakeportPrimitives
