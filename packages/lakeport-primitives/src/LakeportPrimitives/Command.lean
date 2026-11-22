import LakeportPrimitives.Core

/-!
# `LakeportPrimitives.Command` — Filterable Command Palette Primitive (cmdk-style)

Headless command palette supporting:
- Deterministic substring / fuzzy subsequence scoring (`Command.score`)
- Keyword & group matching
- Automatic filtering & re-highlighting of the first matching enabled item
- Keyboard ArrowUp/ArrowDown, Home/End, Enter (select), Escape (dismiss)
- First-class WAI-ARIA `combobox` + `listbox` + `option` semantics
-/

namespace LakeportPrimitives

open LakeportStyle ViewApi

structure CommandItemSpec where
  id : String
  label : String
  group : String := "General"
  keywords : List String := []
  shortcut : Option String := none
  disabled : Bool := false
  deriving Repr, DecidableEq, Inhabited

structure CommandState where
  isOpen : Bool := false
  query : String := ""
  activeId : Option String := none
  deriving Repr, DecidableEq, Inhabited

inductive CommandAction where
  | none
  | selectItem (id : String)
  | dismiss
  deriving Repr, DecidableEq, Inhabited

namespace Command

private def containsSubstr (hay needle : String) : Bool :=
  if needle.isEmpty then true else (hay.splitOn needle).length > 1

private def isSubsequence : List Char → List Char → Bool
  | [], _ => true
  | _ :: _, [] => false
  | n :: ns, h :: hs => if n == h then isSubsequence ns hs else isSubsequence (n :: ns) hs

/-- Deterministic match score (0 = no match, higher = stronger match). -/
def score (query : String) (item : CommandItemSpec) : Nat :=
  let q := RovingFocus.toLowerAscii query.trimAscii.toString
  if q.isEmpty then 100
  else
    let lbl := RovingFocus.toLowerAscii item.label
    if lbl == q then 1000
    else if lbl.startsWith q then 800
    else if containsSubstr lbl q then 600
    else if item.keywords.any fun kw => containsSubstr (RovingFocus.toLowerAscii kw) q then 500
    else if containsSubstr (RovingFocus.toLowerAscii item.group) q then 400
    else if isSubsequence q.toList lbl.toList then 200
    else 0

/-- Filter items matching `query`, preserving group order while dropping non-matches. -/
def filterItems (query : String) (items : List CommandItemSpec) : List CommandItemSpec :=
  items.filter fun it => score query it > 0

def firstEnabledId (items : List CommandItemSpec) : Option String :=
  (items.find? (!·.disabled)).map (·.id)

def setQuery (s : CommandState) (items : List CommandItemSpec) (q : String) : CommandState :=
  let visible := filterItems q items
  let nextActive :=
    match s.activeId with
    | some aid =>
      if visible.any fun it => it.id == aid && !it.disabled then some aid
      else firstEnabledId visible
    | none => firstEnabledId visible
  { s with query := q, activeId := nextActive }

def openPalette (s : CommandState) (items : List CommandItemSpec) : CommandState :=
  let visible := filterItems s.query items
  { s with isOpen := true, activeId := firstEnabledId visible }

def closePalette (s : CommandState) : CommandState :=
  { s with isOpen := false, query := "", activeId := none }

def handleKey (s : CommandState) (items : List CommandItemSpec) (key : KeyData) :
    CommandState × CommandAction :=
  let visible := filterItems s.query items
  if key.key == "Escape" then
    (closePalette s, .dismiss)
  else if key.key == "Enter" then
    match s.activeId.bind fun aid => visible.find? fun it => it.id == aid && !it.disabled with
    | some it => (closePalette s, .selectItem it.id)
    | none => (s, .none)
  else
    let rovingItems := visible.map fun it => ({ id := it.id, label := it.label, disabled := it.disabled } : RovingItem)
    let rf : RovingFocusState := { orientation := .vertical, loop := true, currentId := s.activeId }
    let (rfNext, _) := RovingFocus.handleKey rf rovingItems key
    ({ s with activeId := rfNext.currentId }, .none)

def root {E F : Type} (onKeyDown : Option E := none) (label : String := "Command menu")
    (attrs : Attrs := {}) (slots : List (List (Child E F))) : StyledView E F :=
  containerEl .div attrs
    { label := some label }
    (optBinding .keyDown onKeyDown) true slots

def input {E F : Type} (value : String) (field : F) (placeholder : String := "Type a command or search...")
    (controlsId : String := "command-list") (activeDescendant : Option String := none)
    (onKeyDown : Option E := none) (attrs : Attrs := {}) : StyledView E F :=
  inputEl { value, field, placeholder, inputType := .search } attrs
    { role := some .combobox
      expanded := some true
      controls := some controlsId
      activeDescendant := activeDescendant }
    (optBinding .keyDown onKeyDown) true

def list {E F : Type} (id : String := "command-list") (attrs : Attrs := {})
    (slots : List (List (Child E F))) : StyledView E F :=
  containerEl .div attrs
    { id := some id
      role := some .listbox }
    [] true slots

def item {E F : Type} (id : String) (selected : Bool) (disabled : Bool := false)
    (onSelect : E) (attrs : Attrs := {}) (slots : List (List (Child E F))) : StyledView E F :=
  buttonEl attrs
    { id := some s!"cmd-item-{id}"
      role := some .option
      selected := some selected
      disabled := some disabled
      highlighted := selected }
    [⟨.click, onSelect⟩] (!disabled) slots

end Command

end LakeportPrimitives
