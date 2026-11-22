import LakeportPrimitives.Core

/-!
# `LakeportPrimitives.Controls` — `Label`, `Form`, `Switch`, `Checkbox`, `RadioGroup`, `Toggle`, `ToggleGroup`

Headless form & selection controls with first-class `ViewApi.A11yProps` roles/states,
core semantic elements (`label`, `form`, native `InputType.checkbox`/`radio`), and keyboard interactions:
- `Label`: semantic `<label htmlFor=...>` (`LakeportStyle.labelEl`)
- `Form`: semantic `<form>` (`LakeportStyle.form`) with `.submit` binding and validation state
- `Switch`: `role := .«switch»`, `ariaChecked : AriaTriState`, Space/Enter toggle
- `Checkbox`: tri-state `CheckedState` (`unchecked | checked | indeterminate`), `role := .checkbox`, Space toggle, plus `nativeInput` (`InputType.checkbox`)
- `RadioGroup`: `role := .radiogroup` / `role := .radio`, arrow keys both move focus and select, plus `nativeItem` (`InputType.radio`)
- `Toggle`: two-state pressable button (`ariaPressed : AriaTriState`, `data-state="on"|"off"`)
- `ToggleGroup`: `.single` or `.multiple` selection with `RovingFocusGroup`
-/

namespace LakeportPrimitives

open LakeportStyle ViewApi

/-! ## Label -/

namespace Label

/-- Semantic `<label>` element linked to an input id via `htmlFor`. -/
def root {E F : Type} (htmlFor : Option String := none) (attrs : Attrs := {})
    (aria : AriaProps := {}) (slots : List (List (Child E F))) : StyledView E F :=
  labelEl htmlFor attrs aria slots

end Label

/-! ## Form -/

namespace Form

/-- Semantic `<form>` element with typed `FormProps` and `.submit` event binding. -/
def root {E F : Type} (onSubmit : Option E := none) (noValidate : Bool := false)
    (valid : Option Bool := none) (label : String := "") (attrs : Attrs := {})
    (slots : List (List (Child E F))) : StyledView E F :=
  formEl { noValidate, valid } attrs
    { role := some .form
      label := if label.isEmpty then none else some label }
    (optBinding .submit onSubmit) slots

/-- Semantic `<fieldset>` grouping form controls. -/
def fieldset {E F : Type} (disabled : Bool := false) (attrs : Attrs := {})
    (slots : List (List (Child E F))) : StyledView E F :=
  containerEl .fieldset attrs { disabled := some disabled } [] (!disabled) slots

/-- Semantic `<legend>` caption for a `<fieldset>`. -/
def legend {E F : Type} (text : String) (attrs : Attrs := {}) : StyledView E F :=
  containerEl .legend attrs {} [] true [textChild text]

end Form

/-! ## Switch -/

structure SwitchState where
  checked : Controllable Bool := .mkUncontrolled false
  disabled : Bool := false
  deriving Repr, DecidableEq

def SwitchState.isChecked (s : SwitchState) : Bool := s.checked.current

namespace Switch

def init (defaultChecked : Bool := false) (disabled : Bool := false) : SwitchState :=
  { checked := .mkUncontrolled defaultChecked, disabled }

def isChecked (s : SwitchState) : Bool := s.checked.current

def toggle (s : SwitchState) : SwitchState × Option Bool :=
  if s.disabled then (s, none)
  else
    let (next, emitted) := s.checked.update (!isChecked s)
    ({ s with checked := next }, emitted)

def handleKey (s : SwitchState) (key : KeyData) : SwitchState × Option Bool :=
  if key.key == " " || key.key == "Enter" then toggle s else (s, none)

def root {E F : Type} (checked : Bool) (onToggle : E) (onKeyDown : Option E := none)
    (disabled : Bool := false) (label : String := "") (attrs : Attrs := {})
    (slots : List (List (Child E F))) : StyledView E F :=
  buttonEl attrs
    { role := some .«switch»
      checked := some (CheckedState.ofBool checked)
      disabled := some disabled
      dataState := some (if checked then "checked" else "unchecked")
      label := if label.isEmpty then none else some label }
    ([⟨.click, onToggle⟩] ++ optBinding .keyDown onKeyDown) (!disabled) slots

def thumb {E F : Type} (checked : Bool) (attrs : Attrs := {}) : StyledView E F :=
  containerEl .span attrs
    { dataState := some (if checked then "checked" else "unchecked") }
    [] true []

end Switch

/-! ## Checkbox -/

structure CheckboxState where
  checked : Controllable CheckedState := .mkUncontrolled .unchecked
  disabled : Bool := false
  deriving Repr, DecidableEq

def CheckboxState.state (s : CheckboxState) : CheckedState := s.checked.current

namespace Checkbox

def init (defaultChecked : CheckedState := .unchecked) (disabled : Bool := false) : CheckboxState :=
  { checked := .mkUncontrolled defaultChecked, disabled }

def state (s : CheckboxState) : CheckedState := s.checked.current

def toggle (s : CheckboxState) : CheckboxState × Option CheckedState :=
  if s.disabled then (s, none)
  else
    let (next, emitted) := s.checked.update (state s).toggle
    ({ s with checked := next }, emitted)

def handleKey (s : CheckboxState) (key : KeyData) : CheckboxState × Option CheckedState :=
  if key.key == " " then toggle s else (s, none)

def root {E F : Type} (checkState : CheckedState) (onToggle : E) (onKeyDown : Option E := none)
    (disabled : Bool := false) (label : String := "") (attrs : Attrs := {})
    (slots : List (List (Child E F))) : StyledView E F :=
  buttonEl attrs
    { role := some .checkbox
      checked := some checkState
      disabled := some disabled
      dataState := some checkState.toDataState
      label := if label.isEmpty then none else some label }
    ([⟨.click, onToggle⟩] ++ optBinding .keyDown onKeyDown) (!disabled) slots

/-- Native `<input type="checkbox">` supporting tri-state `checked` + `indeterminate`, `name`, `form`, `required`. -/
def nativeInput {E F : Type} (checkState : CheckedState) (field : F)
    (onChange : Option E := none) (disabled : Bool := false) (required : Bool := false)
    (name : Option String := none) (form : Option String := none)
    (label : String := "") (attrs : Attrs := {}) : StyledView E F :=
  inputEl
    { value := checkState.toDataState
      field := field
      inputType := .checkbox
      checked := checkState == .checked
      indeterminate := checkState == .indeterminate
      required := required
      name := name
      form := form }
    attrs
    { role := some .checkbox
      checked := some checkState
      disabled := some disabled
      required := if required then some true else none
      dataState := some checkState.toDataState
      label := if label.isEmpty then none else some label }
    (optBinding .change onChange) (!disabled)

def indicator {E F : Type} (checkState : CheckedState) (attrs : Attrs := {})
    (slots : List (List (Child E F))) : StyledView E F :=
  containerEl .span attrs
    { dataState := some checkState.toDataState }
    [] true slots

end Checkbox

/-! ## RadioGroup -/

structure RadioGroupState where
  value : Controllable (Option String) := .mkUncontrolled none
  orientation : Orientation := .vertical
  dir : Direction := .ltr
  loop : Bool := true
  disabled : Bool := false
  deriving Repr, DecidableEq

def RadioGroupState.currentValue (s : RadioGroupState) : Option String := s.value.current

namespace RadioGroup

def init (defaultValue : Option String := none) (orientation : Orientation := .vertical)
    (disabled : Bool := false) : RadioGroupState :=
  { value := .mkUncontrolled defaultValue, orientation, disabled }

def currentValue (s : RadioGroupState) : Option String := s.value.current

def select (s : RadioGroupState) (items : List RovingItem) (val : String) :
    RadioGroupState × Option (Option String) :=
  if s.disabled then (s, none)
  else
    match items.find? (·.id == val) with
    | some it =>
      if it.disabled then (s, none)
      else
        let (vNext, emitted) := s.value.update (some val)
        ({ s with value := vNext }, emitted)
    | none => (s, none)

def handleKey (s : RadioGroupState) (items : List RovingItem) (key : KeyData) :
    RadioGroupState × Option (Option String) :=
  if s.disabled then (s, none)
  else
    let rf : RovingFocusState := {
      orientation := s.orientation
      dir := s.dir
      loop := s.loop
      currentId := currentValue s
    }
    let (rfNext, moved) := RovingFocus.handleKey rf items key
    if moved then
      match rfNext.currentId with
      | some nextVal => select s items nextVal
      | none => (s, none)
    else (s, none)

def root {E F : Type} (orientation : Orientation := .vertical) (disabled : Bool := false)
    (onKeyDown : Option E := none) (label : String := "") (attrs : Attrs := {})
    (slots : List (List (Child E F))) : StyledView E F :=
  containerEl .div attrs
    { role := some .radiogroup
      orientation := some orientation
      disabled := some disabled
      label := if label.isEmpty then none else some label }
    (optBinding .keyDown onKeyDown) (!disabled) slots

def item {E F : Type} (value : String) (checked : Bool) (onSelect : E)
    (disabled : Bool := false) (label : String := "") (attrs : Attrs := {})
    (slots : List (List (Child E F))) : StyledView E F :=
  buttonEl attrs
    { id := some s!"radio-{value}"
      role := some .radio
      tabIndex := some (if checked && !disabled then 0 else -1)
      checked := some (CheckedState.ofBool checked)
      disabled := some disabled
      dataState := some (if checked then "checked" else "unchecked")
      label := if label.isEmpty then none else some label }
    [⟨.click, onSelect⟩] (!disabled) slots

/-- Native `<input type="radio">` variant bound to a radio group `name`. -/
def nativeItem {E F : Type} (value : String) (checked : Bool) (field : F) (name : String)
    (onChange : Option E := none) (disabled : Bool := false) (required : Bool := false)
    (form : Option String := none) (label : String := "") (attrs : Attrs := {}) : StyledView E F :=
  inputEl
    { value := value
      field := field
      inputType := .radio
      checked := checked
      required := required
      name := some name
      form := form }
    attrs
    { id := some s!"radio-{value}"
      role := some .radio
      checked := some (CheckedState.ofBool checked)
      disabled := some disabled
      dataState := some (if checked then "checked" else "unchecked")
      label := if label.isEmpty then none else some label }
    (optBinding .change onChange) (!disabled)

end RadioGroup

/-! ## Toggle -/

structure ToggleState where
  pressed : Controllable Bool := .mkUncontrolled false
  disabled : Bool := false
  deriving Repr, DecidableEq

def ToggleState.isPressed (s : ToggleState) : Bool := s.pressed.current

namespace Toggle

def init (defaultPressed : Bool := false) (disabled : Bool := false) : ToggleState :=
  { pressed := .mkUncontrolled defaultPressed, disabled }

def isPressed (s : ToggleState) : Bool := s.pressed.current

def toggle (s : ToggleState) : ToggleState × Option Bool :=
  if s.disabled then (s, none)
  else
    let (next, emitted) := s.pressed.update (!isPressed s)
    ({ s with pressed := next }, emitted)

def root {E F : Type} (pressed : Bool) (onToggle : E) (disabled : Bool := false)
    (label : String := "") (attrs : Attrs := {}) (slots : List (List (Child E F))) : StyledView E F :=
  buttonEl attrs
    { pressed := some (AriaTriState.ofBool pressed)
      disabled := some disabled
      dataState := some (if pressed then "on" else "off")
      label := if label.isEmpty then none else some label }
    [⟨.click, onToggle⟩] (!disabled) slots

end Toggle

/-! ## ToggleGroup -/

inductive ToggleGroupMode where
  | single
  | multiple
  deriving Repr, DecidableEq, Inhabited

structure ToggleGroupState where
  mode : ToggleGroupMode := .single
  selected : List String := []
  focused : Option String := none
  orientation : Orientation := .horizontal
  disabled : Bool := false
  deriving Repr, DecidableEq, Inhabited

def ToggleGroupState.isSelected (s : ToggleGroupState) (value : String) : Bool :=
  s.selected.contains value

namespace ToggleGroup

def init (mode : ToggleGroupMode := .single) (defaultSelected : List String := [])
    (orientation : Orientation := .horizontal) : ToggleGroupState :=
  let norm := match mode with
    | .single => defaultSelected.take 1
    | .multiple => defaultSelected.eraseDups
  { mode, selected := norm, orientation }

def isSelected (s : ToggleGroupState) (value : String) : Bool :=
  s.selected.contains value

def toggle (s : ToggleGroupState) (value : String) : ToggleGroupState :=
  if s.disabled then s
  else
    let active := s.selected.contains value
    let next := match s.mode with
      | .single => if active then [] else [value]
      | .multiple => if active then s.selected.filter (· != value) else s.selected ++ [value]
    { s with selected := next, focused := some value }

def handleKey (s : ToggleGroupState) (items : List RovingItem) (key : KeyData) : ToggleGroupState :=
  if s.disabled then s
  else
    let rf : RovingFocusState := { orientation := s.orientation, loop := true, currentId := s.focused }
    let (rfNext, moved) := RovingFocus.handleKey rf items key
    if moved then { s with focused := rfNext.currentId }
    else if key.key == "Enter" || key.key == " " then
      match s.focused with
      | some fid => toggle s fid
      | none => s
    else s

def root {E F : Type} (orientation : Orientation := .horizontal) (disabled : Bool := false)
    (onKeyDown : Option E := none) (attrs : Attrs := {})
    (slots : List (List (Child E F))) : StyledView E F :=
  containerEl .div attrs
    { role := some .group
      orientation := some orientation
      disabled := some disabled }
    (optBinding .keyDown onKeyDown) (!disabled) slots

def item {E F : Type} (pressed : Bool) (onToggle : E) (disabled : Bool := false)
    (label : String := "") (attrs : Attrs := {}) (slots : List (List (Child E F))) : StyledView E F :=
  Toggle.root pressed onToggle disabled label attrs slots

end ToggleGroup

end LakeportPrimitives
