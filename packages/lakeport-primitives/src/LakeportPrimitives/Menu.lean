import LakeportPrimitives.Core

/-!
# `LakeportPrimitives.Menu` — `DropdownMenu` & `ContextMenu` Primitives

Headless menu primitives supporting:
- Normal items, checkbox items (`role="menuitemcheckbox"`), radio groups & radio items
  (`role="menuitemradio"`), submenus (`activeSubmenu`), labels, and semantic `<hr>` separators
- Vertical `RovingFocusGroup` navigation (ArrowUp/ArrowDown, Home/End, printable typeahead)
- ArrowRight / ArrowLeft submenu open & close
- Enter / Space item activation and Escape / outside-pointer dismissal
- `ContextMenu` tracks anchor coordinates `(x, y)` and supports `.contextMenu` event binding
-/

namespace LakeportPrimitives

open LakeportStyle ViewApi

inductive MenuItemKind where
  | action
  | checkbox (checkState : CheckedState)
  | radio (group : String) (selected : Bool)
  | submenu (submenuId : String)
  deriving Repr, DecidableEq, Inhabited

structure MenuItemSpec where
  id : String
  label : String
  kind : MenuItemKind := .action
  disabled : Bool := false
  shortcut : Option String := none
  deriving Repr, DecidableEq, Inhabited

def MenuItemSpec.toRoving (m : MenuItemSpec) : RovingItem :=
  { id := m.id, label := m.label, disabled := m.disabled }

structure MenuState where
  openState : Controllable Bool := .mkUncontrolled false
  roving : RovingFocusState := { orientation := .vertical, loop := true }
  activeSubmenu : Option String := none
  anchorPoint : Option (Int × Int) := none
  layerId : String := "menu"
  deriving Repr, DecidableEq

inductive MenuAction where
  | none
  | selectItem (id : String)
  | openSubmenu (submenuId : String)
  | closeSubmenu
  | dismiss (reason : DismissReason)
  deriving Repr, DecidableEq, Inhabited

def MenuState.isOpen (s : MenuState) : Bool := s.openState.current

namespace Menu

def init (defaultOpen : Bool := false) (layerId : String := "menu") : MenuState :=
  { openState := .mkUncontrolled defaultOpen, layerId }

def isOpen (s : MenuState) : Bool := s.openState.current

def openMenu (s : MenuState) (items : List MenuItemSpec) (point : Option (Int × Int) := none) :
    MenuState :=
  let (os, _) := s.openState.update true
  let first := RovingFocus.focusFirst (items.map MenuItemSpec.toRoving)
  { s with openState := os, roving := { s.roving with currentId := first },
           activeSubmenu := none, anchorPoint := point }

def closeMenu (s : MenuState) : MenuState :=
  let (os, _) := s.openState.update false
  { s with openState := os, activeSubmenu := none, roving := { s.roving with currentId := none } }

def toggle (s : MenuState) (items : List MenuItemSpec) : MenuState :=
  if isOpen s then closeMenu s else openMenu s items

/-- Handle keyboard navigation, submenu expansion, activation, typeahead, and Escape dismissal. -/
def handleKey (s : MenuState) (items : List MenuItemSpec) (stack : PortalStack)
    (key : KeyData) (nowMs : Nat := 0) : MenuState × MenuAction :=
  if !isOpen s then (s, .none)
  else if key.key == "Escape" then
    match s.activeSubmenu with
    | some _ => ({ s with activeSubmenu := none }, .closeSubmenu)
    | none =>
      match DismissableLayer.handleKey {} stack s.layerId key with
      | some reason => (closeMenu s, .dismiss reason)
      | none => (s, .none)
  else if key.key == "ArrowRight" then
    match s.roving.currentId.bind fun cid => items.find? (·.id == cid) with
    | some item =>
      match item.kind with
      | .submenu sid => ({ s with activeSubmenu := some sid }, .openSubmenu sid)
      | _ => (s, .none)
    | none => (s, .none)
  else if key.key == "ArrowLeft" then
    match s.activeSubmenu with
    | some _ => ({ s with activeSubmenu := none }, .closeSubmenu)
    | none => (s, .none)
  else if key.key == "Enter" || key.key == " " then
    match s.roving.currentId.bind fun cid => items.find? (·.id == cid) with
    | some item =>
      if item.disabled then (s, .none)
      else
        match item.kind with
        | .submenu sid => ({ s with activeSubmenu := some sid }, .openSubmenu sid)
        | _ => (closeMenu s, .selectItem item.id)
    | none => (s, .none)
  else
    let (nextRoving, _) := RovingFocus.handleKey s.roving (items.map MenuItemSpec.toRoving) key nowMs
    ({ s with roving := nextRoving }, .none)

def trigger {E F : Type} (isOpen : Bool) (controlsId : String) (onToggle : E)
    (onKeyDown : Option E := none) (attrs : Attrs := {}) (enabled : Bool := true)
    (slots : List (List (Child E F))) : StyledView E F :=
  buttonEl attrs
    { hasPopup := some "menu"
      expanded := some isOpen
      controls := some controlsId
      dataState := some (if isOpen then "open" else "closed") }
    ([⟨.click, onToggle⟩] ++ optBinding .keyDown onKeyDown) enabled slots

def content {E F : Type} (isOpen : Bool) (id : String) (onKeyDown : Option E := none)
    (attrs : Attrs := {}) (slots : List (List (Child E F))) : StyledView E F :=
  containerEl .div attrs
    { id := some id
      role := some .menu
      orientation := some .vertical
      dataState := some (if isOpen then "open" else "closed") }
    (optBinding .keyDown onKeyDown) true slots

def item {E F : Type} (id : String) (highlighted : Bool := false) (disabled : Bool := false)
    (onSelect : E) (attrs : Attrs := {}) (slots : List (List (Child E F))) : StyledView E F :=
  buttonEl attrs
    { id := some id
      role := some .menuitem
      disabled := some disabled
      highlighted := highlighted }
    [⟨.click, onSelect⟩] (!disabled) slots

def checkboxItem {E F : Type} (id : String) (checkState : CheckedState) (highlighted : Bool := false)
    (disabled : Bool := false) (onToggle : E) (attrs : Attrs := {})
    (slots : List (List (Child E F))) : StyledView E F :=
  buttonEl attrs
    { id := some id
      role := some .menuitemcheckbox
      checked := some checkState
      dataState := some checkState.toDataState
      disabled := some disabled
      highlighted := highlighted }
    [⟨.click, onToggle⟩] (!disabled) slots

def radioItem {E F : Type} (id : String) (selected : Bool) (highlighted : Bool := false)
    (disabled : Bool := false) (onSelect : E) (attrs : Attrs := {})
    (slots : List (List (Child E F))) : StyledView E F :=
  buttonEl attrs
    { id := some id
      role := some .menuitemradio
      checked := some (CheckedState.ofBool selected)
      dataState := some (if selected then "checked" else "unchecked")
      disabled := some disabled
      highlighted := highlighted }
    [⟨.click, onSelect⟩] (!disabled) slots

def label {E F : Type} (text : String) (attrs : Attrs := {}) : StyledView E F :=
  containerEl .div attrs {} [] true [textChild text]

def separator {E F : Type} (attrs : Attrs := {}) : StyledView E F :=
  hrEl attrs { role := some .separator, orientation := some .horizontal }

end Menu

/-- `DropdownMenu` shares the `Menu` engine with click-triggered anchor semantics. -/
abbrev DropdownMenuState := MenuState
/-- `ContextMenu` shares the `Menu` engine with pointer `(x, y)` anchor semantics. -/
abbrev ContextMenuState := MenuState

namespace ContextMenu

def openAt (s : ContextMenuState) (items : List MenuItemSpec) (x y : Int) : ContextMenuState :=
  Menu.openMenu s items (some (x, y))

/-- ContextMenu trigger wrapper binding real `ElementEventKind.contextMenu` (and optional `longPress`). -/
def trigger {E F : Type} (onContextMenu : E) (onLongPress : Option E := none)
    (attrs : Attrs := {}) (slots : List (List (Child E F))) : StyledView E F :=
  containerEl .div attrs {}
    ([⟨.contextMenu, onContextMenu⟩] ++ optBinding .longPress onLongPress)
    true slots

end ContextMenu

end LakeportPrimitives
