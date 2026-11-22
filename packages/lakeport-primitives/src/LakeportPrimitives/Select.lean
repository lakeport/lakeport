import LakeportPrimitives.Core

/-!
# `LakeportPrimitives.Select` — Accessible Select / Listbox & Native `<select>` Primitive

Headless select control matching Radix UI `Select` AND supporting native/hybrid semantic
`<select>` / `<option>` / `<optgroup>` elements (`LakeportStyle.select`, `option`, `optgroup`):
- Controlled or uncontrolled selected value (`Controllable (Option String)`)
- Custom listbox mode: `role := .combobox` trigger (`ariaExpanded`, `ariaControls`) and
  `role := .listbox` / `role := .option` (`ariaSelected`) popup
- Native/hybrid mode: `Select.nativeSelect` emitting real `ElementContent.select`,
  `ElementContent.option`, and `ElementContent.optgroup` elements with `.change` binding
- Keyboard ArrowUp/ArrowDown, Home/End, printable typeahead search skipping disabled options
- Tracks `scrollTargetIdx` so hosts can scroll the highlighted option into view
- Enter / Space confirms highlighted option; Escape closes without mutating selection
-/

namespace LakeportPrimitives

open LakeportStyle ViewApi

structure SelectOption where
  value : String
  label : String
  disabled : Bool := false
  group : Option String := none
  deriving Repr, DecidableEq, Inhabited

def SelectOption.toRoving (o : SelectOption) : RovingItem :=
  { id := o.value, label := o.label, disabled := o.disabled }

structure SelectState where
  value : Controllable (Option String) := .mkUncontrolled none
  isOpen : Bool := false
  roving : RovingFocusState := { orientation := .vertical, loop := false }
  scrollTargetIdx : Option Nat := none
  deriving Repr, DecidableEq

def SelectState.currentValue (s : SelectState) : Option String := s.value.current

namespace Select

def init (defaultValue : Option String := none) : SelectState :=
  { value := .mkUncontrolled defaultValue
    isOpen := false
    roving := { orientation := .vertical, loop := false, currentId := defaultValue } }

def currentValue (s : SelectState) : Option String :=
  s.value.current

def currentLabel (s : SelectState) (options : List SelectOption) (placeholder : String := "Select...") :
    String :=
  match currentValue s |>.bind fun v => options.find? (·.value == v) with
  | some opt => opt.label
  | none => placeholder

private def optionIndex (options : List SelectOption) (val : String) : Option Nat :=
  let rec go (i : Nat) : List SelectOption → Option Nat
    | [] => none
    | o :: rest => if o.value == val then some i else go (i + 1) rest
  go 0 options

def openSelect (s : SelectState) (options : List SelectOption) : SelectState :=
  let active := (currentValue s).orElse fun _ => RovingFocus.focusFirst (options.map SelectOption.toRoving)
  let idx := active.bind (optionIndex options)
  { s with isOpen := true, roving := { s.roving with currentId := active }, scrollTargetIdx := idx }

def closeSelect (s : SelectState) : SelectState :=
  { s with isOpen := false }

def toggle (s : SelectState) (options : List SelectOption) : SelectState :=
  if s.isOpen then closeSelect s else openSelect s options

def selectValue (s : SelectState) (options : List SelectOption) (val : String) :
    SelectState × Option (Option String) :=
  match options.find? (·.value == val) with
  | some opt =>
    if opt.disabled then (s, none)
    else
      let (vNext, emitted) := s.value.update (some val)
      let idx := optionIndex options val
      ({ s with value := vNext, isOpen := false,
                roving := { s.roving with currentId := some val },
                scrollTargetIdx := idx }, emitted)
  | none => (s, none)

def handleKey (s : SelectState) (options : List SelectOption) (key : KeyData) (nowMs : Nat := 0) :
    SelectState × Option (Option String) :=
  if !s.isOpen then
    if key.key == "Enter" || key.key == " " || key.key == "ArrowDown" || key.key == "ArrowUp" then
      (openSelect s options, none)
    else
      (s, none)
  else if key.key == "Escape" then
    (closeSelect s, none)
  else if key.key == "Enter" || key.key == " " then
    match s.roving.currentId with
    | some val => selectValue s options val
    | none => (closeSelect s, none)
  else
    let (nextRoving, _) := RovingFocus.handleKey s.roving (options.map SelectOption.toRoving) key nowMs
    let idx := nextRoving.currentId.bind (optionIndex options)
    ({ s with roving := nextRoving, scrollTargetIdx := idx }, none)

/-! ### Custom Accessible Listbox Mode (`combobox` + `listbox` + `option`) -/

def trigger {E F : Type} (isOpen : Bool) (controlsId : String) (onToggle : E)
    (onKeyDown : Option E := none) (disabled : Bool := false) (attrs : Attrs := {})
    (slots : List (List (Child E F))) : StyledView E F :=
  buttonEl attrs
    { role := some .combobox
      hasPopup := some "listbox"
      expanded := some isOpen
      controls := some controlsId
      disabled := some disabled
      dataState := some (if isOpen then "open" else "closed") }
    ([⟨.click, onToggle⟩] ++ optBinding .keyDown onKeyDown) (!disabled) slots

def content {E F : Type} (isOpen : Bool) (id : String) (onKeyDown : Option E := none)
    (attrs : Attrs := {}) (slots : List (List (Child E F))) : StyledView E F :=
  containerEl .div attrs
    { id := some id
      role := some .listbox
      dataState := some (if isOpen then "open" else "closed") }
    (optBinding .keyDown onKeyDown) true slots

def item {E F : Type} (value : String) (selected : Bool) (highlighted : Bool := false)
    (disabled : Bool := false) (onSelect : E) (attrs : Attrs := {})
    (slots : List (List (Child E F))) : StyledView E F :=
  buttonEl attrs
    { id := some s!"select-option-{value}"
      role := some .option
      selected := some selected
      disabled := some disabled
      highlighted := highlighted
      dataState := some (if selected then "checked" else "unchecked") }
    [⟨.click, onSelect⟩] (!disabled) slots

/-! ### Native / Hybrid Semantic `<select>` / `<option>` / `<optgroup>` Mode -/

def nativeOption {E F : Type} (opt : SelectOption) (selected : Bool) (attrs : Attrs := {}) :
    StyledView E F :=
  optionEl { value := opt.value, selected := selected, disabled := opt.disabled } attrs
    { selected := some selected, disabled := some opt.disabled } [textChild opt.label]

def nativeOptGroup {E F : Type} (groupLabel : String) (options : List SelectOption)
    (selectedValue : Option String) (disabled : Bool := false) (attrs : Attrs := {}) :
    StyledView E F :=
  let optViews : List (KeyedView E F) := options.zipIdx.map fun (opt, idx) =>
    keyed idx (nativeOption opt (selectedValue == some opt.value))
  optgroupEl { label := groupLabel, disabled := disabled } attrs {} [ToChildren.toChildren optViews]

/-- Group options by `opt.group` (preserving order of first appearance) and emit real
    `<select>`, `<option>`, and `<optgroup>` elements via `LakeportStyle.select`. -/
def nativeSelect {E F : Type} (id : String) (selectedValue : Option String)
    (options : List SelectOption) (onChange : Option E := none)
    (name : Option String := none) (required : Bool := false) (disabled : Bool := false)
    (form : Option String := none) (error : Option String := none)
    (label : String := "") (attrs : Attrs := {}) : StyledView E F :=
  let groupNames : List (Option String) :=
    (options.map (·.group)).eraseDups
  let childViews : List (KeyedView E F) :=
    groupNames.zipIdx.flatMap fun (grpOpt, gIdx) =>
      let matching := options.filter (·.group == grpOpt)
      match grpOpt with
      | some grpName =>
        [keyed (gIdx * 1000) (nativeOptGroup grpName matching selectedValue disabled)]
      | none =>
        matching.zipIdx.map fun (opt, oIdx) =>
          keyed (gIdx * 1000 + oIdx + 1) (nativeOption opt (selectedValue == some opt.value))
  selectEl
    { value := selectedValue.getD ""
      name := name
      required := required
      form := form
      error := error }
    attrs
    { id := some id
      label := if label.isEmpty then none else some label
      disabled := some disabled
      required := if required then some true else none
      invalid := if error.isSome then some true else none }
    (optBinding .change onChange)
    (!disabled)
    [ToChildren.toChildren childViews]

end Select

end LakeportPrimitives
