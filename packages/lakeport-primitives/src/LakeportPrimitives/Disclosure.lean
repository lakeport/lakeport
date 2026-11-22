import LakeportPrimitives.Core

/-!
# `LakeportPrimitives.Disclosure` — `Tabs`, `Accordion`, and `Collapsible` Primitives

Headless disclosure & navigation primitives:
- `Tabs`: horizontal/vertical orientation, `.automatic` (arrow focus activates tab) or `.manual`
  (Enter/Space activates focused tab) activation mode, first-class WAI-ARIA `tablist`/`tab`/`tabpanel`.
- `Accordion`: `.single (collapsible : Bool)` or `.multiple` expansion modes, vertical keyboard
  navigation, `data-state="open"|"closed"`.
- `Collapsible`: single expandable disclosure section with `Controllable Bool` and `Presence`.
-/

namespace LakeportPrimitives

open LakeportStyle ViewApi

/-! ## Tabs -/

inductive TabsActivationMode where
  | automatic
  | manual
  deriving Repr, DecidableEq, Inhabited

structure TabsState where
  value : Controllable String
  focusedValue : Option String := none
  orientation : Orientation := .horizontal
  dir : Direction := .ltr
  activationMode : TabsActivationMode := .automatic
  deriving Repr, DecidableEq

def TabsState.activeValue (s : TabsState) : String := s.value.current

namespace Tabs

def init (defaultValue : String) (orientation : Orientation := .horizontal)
    (activationMode : TabsActivationMode := .automatic) (dir : Direction := .ltr) : TabsState :=
  { value := .mkUncontrolled defaultValue
    focusedValue := some defaultValue
    orientation, dir, activationMode }

def activeValue (s : TabsState) : String := s.value.current

def selectTab (s : TabsState) (items : List RovingItem) (id : String) : TabsState × Option String :=
  match items.find? (·.id == id) with
  | some it =>
    if it.disabled then (s, none)
    else
      let (vNext, emitted) := s.value.update id
      ({ s with value := vNext, focusedValue := some id }, emitted)
  | none => (s, none)

def handleKey (s : TabsState) (items : List RovingItem) (key : KeyData) : TabsState × Option String :=
  if key.key == "Enter" || key.key == " " then
    match s.focusedValue with
    | some fid => selectTab s items fid
    | none => (s, none)
  else
    let rf : RovingFocusState := {
      orientation := s.orientation
      dir := s.dir
      loop := true
      currentId := s.focusedValue.orElse fun _ => some (activeValue s)
    }
    let (rfNext, moved) := RovingFocus.handleKey rf items key
    if !moved then (s, none)
    else
      match rfNext.currentId with
      | some nextId =>
        match s.activationMode with
        | .automatic => selectTab s items nextId
        | .manual => ({ s with focusedValue := some nextId }, none)
      | none => (s, none)

def list {E F : Type} (orientation : Orientation := .horizontal) (onKeyDown : Option E := none)
    (attrs : Attrs := {}) (slots : List (List (Child E F))) : StyledView E F :=
  containerEl .div attrs
    { role := some .tablist
      orientation := some orientation }
    (optBinding .keyDown onKeyDown) true slots

def trigger {E F : Type} (value : String) (active : Bool) (panelId : String)
    (onSelect : E) (disabled : Bool := false) (orientation : Orientation := .horizontal)
    (attrs : Attrs := {}) (slots : List (List (Child E F))) : StyledView E F :=
  buttonEl attrs
    { id := some s!"tab-{value}"
      role := some .tab
      tabIndex := some (if active && !disabled then 0 else -1)
      selected := some active
      controls := some panelId
      disabled := some disabled
      orientation := some orientation
      dataState := some (if active then "active" else "inactive") }
    [⟨.click, onSelect⟩] (!disabled) slots

def content {E F : Type} (value : String) (active : Bool) (triggerId : String)
    (orientation : Orientation := .horizontal) (attrs : Attrs := {})
    (slots : List (List (Child E F))) : StyledView E F :=
  containerEl .div attrs
    { id := some s!"tabpanel-{value}"
      role := some .tabpanel
      tabIndex := some (if active then 0 else -1)
      labelledBy := some triggerId
      hidden := some (!active)
      orientation := some orientation
      dataState := some (if active then "active" else "inactive") }
    [] true slots

end Tabs

/-! ## Accordion -/

inductive AccordionMode where
  | single (collapsible : Bool := true)
  | multiple
  deriving Repr, DecidableEq, Inhabited

structure AccordionState where
  mode : AccordionMode := .single true
  openItems : List String := []
  focusedItem : Option String := none
  deriving Repr, DecidableEq, Inhabited

namespace Accordion

def init (mode : AccordionMode := .single true) (defaultOpen : List String := []) : AccordionState :=
  let normalized :=
    match mode with
    | .single _ => defaultOpen.take 1
    | .multiple => defaultOpen.eraseDups
  { mode, openItems := normalized }

def isOpen (s : AccordionState) (itemId : String) : Bool :=
  s.openItems.contains itemId

def toggle (s : AccordionState) (itemId : String) : AccordionState :=
  let currentlyOpen := s.openItems.contains itemId
  let nextOpen :=
    match s.mode with
    | .single collapsible =>
      if currentlyOpen then
        if collapsible then [] else [itemId]
      else
        [itemId]
    | .multiple =>
      if currentlyOpen then s.openItems.filter (· != itemId)
      else s.openItems ++ [itemId]
  { s with openItems := nextOpen, focusedItem := some itemId }

def handleKey (s : AccordionState) (items : List RovingItem) (key : KeyData) : AccordionState :=
  let rf : RovingFocusState := {
    orientation := .vertical
    loop := true
    currentId := s.focusedItem
  }
  let (rfNext, moved) := RovingFocus.handleKey rf items key
  if moved then { s with focusedItem := rfNext.currentId }
  else if key.key == "Enter" || key.key == " " then
    match s.focusedItem with
    | some fid => toggle s fid
    | none => s
  else s

def root {E F : Type} (orientation : Orientation := .vertical) (attrs : Attrs := {})
    (slots : List (List (Child E F))) : StyledView E F :=
  containerEl .div attrs { orientation := some orientation } [] true slots

def item {E F : Type} (isOpen : Bool) (disabled : Bool := false) (attrs : Attrs := {})
    (slots : List (List (Child E F))) : StyledView E F :=
  containerEl .div attrs
    { dataState := some (if isOpen then "open" else "closed")
      disabled := some disabled }
    [] true slots

def trigger {E F : Type} (isOpen : Bool) (controlsId : String) (onToggle : E)
    (disabled : Bool := false) (attrs : Attrs := {}) (slots : List (List (Child E F))) : StyledView E F :=
  buttonEl attrs
    { expanded := some isOpen
      controls := some controlsId
      disabled := some disabled
      dataState := some (if isOpen then "open" else "closed") }
    [⟨.click, onToggle⟩] (!disabled) slots

def content {E F : Type} (id : String) (isOpen : Bool) (attrs : Attrs := {})
    (slots : List (List (Child E F))) : StyledView E F :=
  containerEl .div attrs
    { id := some id
      role := some .region
      hidden := some (!isOpen)
      dataState := some (if isOpen then "open" else "closed") }
    [] true slots

end Accordion

def AccordionState.isOpen := Accordion.isOpen
def AccordionState.toggle := Accordion.toggle

/-! ## Collapsible -/

structure CollapsibleState where
  openState : Controllable Bool := .mkUncontrolled false
  presence : PresenceState := .unmounted
  disabled : Bool := false
  deriving Repr, DecidableEq

def CollapsibleState.isOpen (s : CollapsibleState) : Bool := s.openState.current

namespace Collapsible

def init (defaultOpen : Bool := false) (disabled : Bool := false) : CollapsibleState :=
  { openState := .mkUncontrolled defaultOpen
    presence := Presence.ofBool defaultOpen
    disabled }

def isOpen (s : CollapsibleState) : Bool := s.openState.current

def toggle (s : CollapsibleState) (animated : Bool := false) : CollapsibleState × Option Bool :=
  if s.disabled then (s, none)
  else
    let (os, emitted) := s.openState.update (!isOpen s)
    let pres := Presence.transition animated s.presence (if os.current then .openRequested else .closeRequested)
    ({ s with openState := os, presence := pres }, emitted)

def root {E F : Type} (isOpen : Bool) (disabled : Bool := false) (attrs : Attrs := {})
    (slots : List (List (Child E F))) : StyledView E F :=
  containerEl .div attrs
    { dataState := some (if isOpen then "open" else "closed")
      disabled := some disabled }
    [] true slots

def trigger {E F : Type} (isOpen : Bool) (controlsId : String) (onToggle : E)
    (disabled : Bool := false) (attrs : Attrs := {}) (slots : List (List (Child E F))) : StyledView E F :=
  buttonEl attrs
    { expanded := some isOpen
      controls := some controlsId
      disabled := some disabled
      dataState := some (if isOpen then "open" else "closed") }
    [⟨.click, onToggle⟩] (!disabled) slots

def content {E F : Type} (id : String) (isOpen : Bool) (attrs : Attrs := {})
    (slots : List (List (Child E F))) : StyledView E F :=
  containerEl .div attrs
    { id := some id
      hidden := some (!isOpen)
      dataState := some (if isOpen then "open" else "closed") }
    [] true slots

end Collapsible

end LakeportPrimitives
