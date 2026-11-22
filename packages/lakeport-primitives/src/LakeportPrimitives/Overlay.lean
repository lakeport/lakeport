import LakeportPrimitives.Core

/-!
# `LakeportPrimitives.Overlay` — `Popover`, `HoverCard`, and `Tooltip` Primitives

Headless floating overlay primitives backed by `Controllable`, `Presence`, `Popper`
(`LayoutChannel` + `LayoutRect` + `NodeRef`), `DismissableLayer`, and real core pointer
hover events (`ElementEventKind.pointerEnter` / `ElementEventKind.pointerLeave`):
- `Popover`: click-triggered anchored content with Esc/outside dismiss and collision-aware positioning.
- `HoverCard`: pointer-hover (`pointerEnter`/`pointerLeave`) & focus delayed preview card
  (`openDelayMs` / `closeDelayMs`) with Escape dismissal.
- `Tooltip`: WAI-ARIA `role="tooltip"` with shared `TooltipProvider` delay + skip-delay warm window
  and real `pointerEnter`/`pointerLeave` + `focus`/`blur` + `keyDown` bindings.
-/

namespace LakeportPrimitives

open LakeportStyle ViewApi

/-! ## Popover -/

structure PopoverState where
  openState : Controllable Bool := .mkUncontrolled false
  presence : PresenceState := .unmounted
  popper : PopperConfig := { side := .bottom, align := .center, sideOffset := 4 }
  dismiss : DismissableConfig := {}
  layerId : String := "popover"
  deriving Repr, DecidableEq

def PopoverState.isOpen (s : PopoverState) : Bool := s.openState.current

namespace Popover

def init (defaultOpen : Bool := false) (popper : PopperConfig := {}) (layerId : String := "popover") :
    PopoverState :=
  { openState := .mkUncontrolled defaultOpen
    presence := Presence.ofBool defaultOpen
    popper, layerId }

def isOpen (s : PopoverState) : Bool := s.openState.current

def setOpen (s : PopoverState) (next : Bool) (animated : Bool := false) : PopoverState × Option Bool :=
  let (os, emitted) := s.openState.update next
  let pres := Presence.transition animated s.presence (if os.current then .openRequested else .closeRequested)
  ({ s with openState := os, presence := pres }, emitted)

def toggle (s : PopoverState) (animated : Bool := false) : PopoverState × Option Bool :=
  setOpen s (!isOpen s) animated

def handleKey (s : PopoverState) (stack : PortalStack) (key : KeyData) :
    PopoverState × Option DismissReason :=
  if !isOpen s then (s, none)
  else
    match DismissableLayer.handleKey s.dismiss stack s.layerId key with
    | some r => ((setOpen s false).1, some r)
    | none => (s, none)

def trigger {E F : Type} (isOpen : Bool) (controlsId : String) (onToggle : E)
    (attrs : Attrs := {}) (enabled : Bool := true) (slots : List (List (Child E F))) : StyledView E F :=
  buttonEl attrs
    { hasPopup := some "dialog"
      expanded := some isOpen
      controls := some controlsId
      dataState := some (if isOpen then "open" else "closed") }
    [⟨.click, onToggle⟩] enabled slots

def content {E F : Type} (isOpen : Bool) (id : String) (side : Side := .bottom)
    (align : Align := .center) (onKeyDown : Option E := none) (attrs : Attrs := {})
    (slots : List (List (Child E F)))
    (placement : Option PopperPlacement := none) : StyledView E F :=
  let effectiveSide := (placement.map (·.actualSide)).getD side
  let effectiveAlign := (placement.map (·.actualAlign)).getD align
  let placedAttrs := match placement with
    | some p => Popper.toAttrs p attrs
    | none => attrs
  containerEl .div placedAttrs
    { id := some id
      role := some .dialog
      dataState := some (if isOpen then "open" else "closed")
      dataSide := some effectiveSide.toString
      dataAlign := some effectiveAlign.toString }
    (optBinding .keyDown onKeyDown) true slots

end Popover

/-! ## HoverCard -/

inductive HoverPhase where
  | closed
  | opening (elapsedMs : Nat)
  | open_
  | closing (elapsedMs : Nat)
  deriving Repr, DecidableEq, Inhabited

structure HoverCardState where
  phase : HoverPhase := .closed
  openDelayMs : Nat := 700
  closeDelayMs : Nat := 300
  popper : PopperConfig := { side := .bottom, align := .center, sideOffset := 4 }
  deriving Repr, DecidableEq

namespace HoverCard

def isOpen (s : HoverCardState) : Bool :=
  match s.phase with
  | .open_ | .closing _ => true
  | _ => false

def pointerEnter (s : HoverCardState) : HoverCardState :=
  match s.phase with
  | .open_ | .closing _ => { s with phase := .open_ }
  | .closed => if s.openDelayMs == 0 then { s with phase := .open_ } else { s with phase := .opening 0 }
  | .opening _ => s

def pointerLeave (s : HoverCardState) : HoverCardState :=
  match s.phase with
  | .closed | .opening _ => { s with phase := .closed }
  | .open_ => if s.closeDelayMs == 0 then { s with phase := .closed } else { s with phase := .closing 0 }
  | .closing _ => s

def handleKey (s : HoverCardState) (key : KeyData) : HoverCardState × Bool :=
  if key.key == "Escape" && isOpen s then
    ({ s with phase := .closed }, true)
  else
    (s, false)

def tick (s : HoverCardState) (deltaMs : Nat) : HoverCardState :=
  match s.phase with
  | .opening elapsed =>
    let next := elapsed + deltaMs
    if next >= s.openDelayMs then { s with phase := .open_ } else { s with phase := .opening next }
  | .closing elapsed =>
    let next := elapsed + deltaMs
    if next >= s.closeDelayMs then { s with phase := .closed } else { s with phase := .closing next }
  | other => { s with phase := other }

/-- HoverCard trigger binding real `ElementEventKind.pointerEnter` and `ElementEventKind.pointerLeave`
    alongside keyboard `focus`, `blur`, and `keyDown` (Escape). -/
def trigger {E F : Type} (isOpen : Bool) (controlsId : String := "hover-card")
    (onPointerEnter : Option E := none) (onPointerLeave : Option E := none)
    (onFocus : Option E := none) (onBlur : Option E := none)
    (onKeyDown : Option E := none) (attrs : Attrs := {})
    (slots : List (List (Child E F))) : StyledView E F :=
  containerEl .span attrs
    { expanded := some isOpen
      controls := some controlsId
      dataState := some (if isOpen then "open" else "closed") }
    (optBinding .pointerEnter onPointerEnter ++
     optBinding .pointerLeave onPointerLeave ++
     optBinding .focus onFocus ++
     optBinding .blur onBlur ++
     optBinding .keyDown onKeyDown)
    true slots

def content {E F : Type} (isOpen : Bool) (side : Side := .bottom) (align : Align := .center)
    (attrs : Attrs := {}) (slots : List (List (Child E F)))
    (id : Option String := none)
    (onPointerEnter : Option E := none) (onPointerLeave : Option E := none)
    (onKeyDown : Option E := none)
    (placement : Option PopperPlacement := none) : StyledView E F :=
  let effectiveSide := (placement.map (·.actualSide)).getD side
  let effectiveAlign := (placement.map (·.actualAlign)).getD align
  let placedAttrs := match placement with
    | some p => Popper.toAttrs p attrs
    | none => attrs
  containerEl .div placedAttrs
    { id := id
      dataState := some (if isOpen then "open" else "closed")
      dataSide := some effectiveSide.toString
      dataAlign := some effectiveAlign.toString }
    (optBinding .pointerEnter onPointerEnter ++
     optBinding .pointerLeave onPointerLeave ++
     optBinding .keyDown onKeyDown)
    true slots

end HoverCard

def HoverCardState.isOpen := HoverCard.isOpen
def HoverCardState.pointerEnter := HoverCard.pointerEnter
def HoverCardState.pointerLeave := HoverCard.pointerLeave
def HoverCardState.handleKey := HoverCard.handleKey
def HoverCardState.tick := HoverCard.tick

/-! ## Tooltip & TooltipProvider -/

/-- Shared provider state implementing Radix `delayDuration` & `skipDelayDuration` warm-window behavior. -/
structure TooltipProviderState where
  delayDurationMs : Nat := 700
  skipDelayDurationMs : Nat := 300
  activeTooltipId : Option String := none
  /-- Remaining warm-window ms during which subsequent tooltips open instantaneously. -/
  skipDelayRemainingMs : Nat := 0
  pendingId : Option String := none
  pendingElapsedMs : Nat := 0
  deriving Repr, DecidableEq, Inhabited

namespace Tooltip

def isOpen (p : TooltipProviderState) (id : String) : Bool :=
  p.activeTooltipId == some id

/-- Pointer enter on tooltip trigger `id`. Opens immediately if skip-delay warm window is active. -/
def pointerEnter (p : TooltipProviderState) (id : String) : TooltipProviderState :=
  if p.activeTooltipId == some id then p
  else if p.activeTooltipId.isSome || p.skipDelayRemainingMs > 0 || p.delayDurationMs == 0 then
    { p with activeTooltipId := some id, pendingId := none, pendingElapsedMs := 0, skipDelayRemainingMs := 0 }
  else
    { p with pendingId := some id, pendingElapsedMs := 0 }

/-- Keyboard focus opens tooltip immediately per WAI-ARIA APG Tooltip pattern. -/
def focusOpen (p : TooltipProviderState) (id : String) : TooltipProviderState :=
  { p with activeTooltipId := some id, pendingId := none, pendingElapsedMs := 0, skipDelayRemainingMs := 0 }

/-- Pointer leave or blur closes tooltip `id` and starts the skip-delay warm window. -/
def close (p : TooltipProviderState) (id : String) : TooltipProviderState :=
  if p.activeTooltipId == some id then
    { p with activeTooltipId := none, pendingId := none, pendingElapsedMs := 0,
             skipDelayRemainingMs := p.skipDelayDurationMs }
  else if p.pendingId == some id then
    { p with pendingId := none, pendingElapsedMs := 0 }
  else
    p

/-- Escape dismisses any open tooltip immediately without warm window. -/
def handleKey (p : TooltipProviderState) (key : KeyData) : TooltipProviderState × Bool :=
  if key.key == "Escape" && (p.activeTooltipId.isSome || p.pendingId.isSome) then
    ({ p with activeTooltipId := none, pendingId := none, pendingElapsedMs := 0, skipDelayRemainingMs := 0 }, true)
  else
    (p, false)

/-- Advance provider timers by `deltaMs`. -/
def tick (p : TooltipProviderState) (deltaMs : Nat) : TooltipProviderState :=
  let p1 :=
    match p.pendingId with
    | some pid =>
      let elapsed := p.pendingElapsedMs + deltaMs
      if elapsed >= p.delayDurationMs then
        { p with activeTooltipId := some pid, pendingId := none, pendingElapsedMs := 0 }
      else
        { p with pendingElapsedMs := elapsed }
    | none => p
  let nextSkip :=
    if p1.activeTooltipId.isNone && p1.skipDelayRemainingMs > 0 then
      p1.skipDelayRemainingMs - deltaMs
    else
      p1.skipDelayRemainingMs
  { p1 with skipDelayRemainingMs := nextSkip }

/-- Tooltip trigger binding real `ElementEventKind.pointerEnter` & `ElementEventKind.pointerLeave`
    in addition to `focus`, `blur`, `click`, and `keyDown` (Escape). -/
def trigger {E F : Type} (tooltipId : String) (onFocus : Option E := none)
    (onBlur : Option E := none) (onClick : Option E := none) (onKeyDown : Option E := none)
    (attrs : Attrs := {}) (slots : List (List (Child E F)))
    (onPointerEnter : Option E := none) (onPointerLeave : Option E := none) : StyledView E F :=
  containerEl .span attrs
    { describedBy := some tooltipId }
    (optBinding .pointerEnter onPointerEnter ++
     optBinding .pointerLeave onPointerLeave ++
     optBinding .focus onFocus ++
     optBinding .blur onBlur ++
     optBinding .click onClick ++
     optBinding .keyDown onKeyDown)
    true slots

def content {E F : Type} (tooltipId : String) (isOpen : Bool) (side : Side := .top)
    (attrs : Attrs := {}) (slots : List (List (Child E F)))
    (placement : Option PopperPlacement := none) : StyledView E F :=
  let effectiveSide := (placement.map (·.actualSide)).getD side
  let placedAttrs := match placement with
    | some p => Popper.toAttrs p attrs
    | none => attrs
  containerEl .div placedAttrs
    { id := some tooltipId
      role := some .tooltip
      dataState := some (if isOpen then "delayed-open" else "closed")
      dataSide := some effectiveSide.toString }
    [] true slots

end Tooltip

end LakeportPrimitives
