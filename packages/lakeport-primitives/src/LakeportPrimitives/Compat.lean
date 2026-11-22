import LakeportStyle.StyledView

/-!
# `LakeportPrimitives.Compat` — First-Class Core ARIA, Semantic Elements & Attribute Projection

Projects `lakeport-primitives` accessibility and behavioral metadata directly onto
`lakeport-core`'s first-class `ViewApi.A11yProps` (`ElementProps.a11y` / `LakeportStyle.Attrs.a11y`),
first-class semantic elements (`dialog`, `select`, `option`, `optgroup`, `label`, `form`, `hr`, `link`),
`NodeRef`, `LifecycleHooks`, and `EventBindingPolicy`.

- All 17 first-class WAI-ARIA & focus fields (`id`, `role`, `tabIndex`, `ariaLabel`,
  `ariaLabelledBy`, `ariaDescribedBy`, `ariaExpanded`, `ariaSelected`, `ariaChecked`,
  `ariaPressed`, `ariaDisabled`, `ariaHidden`, `ariaLive`, `ariaModal`, `ariaControls`,
  `ariaCurrent`, `focusCommand`) project exclusively into `ViewApi.A11yProps` and NEVER
  leak into `data-role` or `data-aria-*` hacks.
- Standard Radix CSS styling hooks (`data-state`, `data-side`, `data-align`,
  `data-orientation`, `data-disabled`, `data-highlighted`) remain in `dataAttrs`.
- Supplemental WAI-ARIA attributes that `ViewApi.A11yProps` does not yet have dedicated
  fields for (`aria-activedescendant`, `aria-orientation`, `aria-valuemin/max/now/text`,
  `aria-atomic`, `aria-haspopup`, `aria-level`, `aria-multiselectable`, `aria-required`,
  `aria-invalid`, `aria-readonly`, `aria-busy`) are clearly separated and emitted as
  supplemental `dataAttrs` metadata.
- Guarantees `ElementBindings` uniqueness by first-write-wins deduplication so composed
  primitives (`Slot` / `asChild`) never violate `ViewApi.ElementBindings.unique`.
- Strictly avoids reserved runtime `data-*` keys (`node`, `dragging`, `drag-over`,
  `lp-native-mounted`).
-/

namespace LakeportPrimitives

open LakeportStyle ViewApi

/-- Tri-state checked value matching WAI-ARIA `aria-checked` and Radix `CheckedState`. -/
inductive CheckedState where
  | unchecked
  | checked
  | indeterminate
  deriving Repr, DecidableEq, Inhabited

namespace CheckedState

def ofBool (b : Bool) : CheckedState :=
  if b then .checked else .unchecked

def toBool : CheckedState → Bool
  | .checked => true
  | _ => false

def toggle : CheckedState → CheckedState
  | .checked => .unchecked
  | .unchecked => .checked
  | .indeterminate => .checked

def toAriaTriState : CheckedState → ViewApi.AriaTriState
  | .unchecked => .false
  | .checked => .true
  | .indeterminate => .mixed

def ofAriaTriState : ViewApi.AriaTriState → CheckedState
  | .false => .unchecked
  | .true => .checked
  | .mixed => .indeterminate

def toAriaString : CheckedState → String
  | .unchecked => "false"
  | .checked => "true"
  | .indeterminate => "mixed"

def toDataState : CheckedState → String
  | .unchecked => "unchecked"
  | .checked => "checked"
  | .indeterminate => "indeterminate"

end CheckedState

/-- Component orientation matching WAI-ARIA `aria-orientation` and Radix `data-orientation`. -/
inductive Orientation where
  | horizontal
  | vertical
  deriving Repr, DecidableEq, Inhabited

namespace Orientation

def toString : Orientation → String
  | .horizontal => "horizontal"
  | .vertical => "vertical"

end Orientation

/-- Reading direction matching Radix `Direction`. -/
inductive Direction where
  | ltr
  | rtl
  deriving Repr, DecidableEq, Inhabited

namespace Direction

def toString : Direction → String
  | .ltr => "ltr"
  | .rtl => "rtl"

end Direction

/-- Re-export core `ViewApi.AriaLive` directly to avoid duplicate definitions. -/
abbrev AriaLive := ViewApi.AriaLive

/-- Format basis points (`0..10000`, clamped to `10000`) as an exact decimal percentage string
    without trailing zeros (e.g., `3750` -> `"37.5%"`, `3333` -> `"33.33%"`, `10000` -> `"100%"`). -/
def formatPercentBps (bps : Nat) : String :=
  let clamped := min 10000 bps
  let whole := clamped / 100
  let frac := clamped % 100
  if frac == 0 then
    s!"{whole}%"
  else if frac % 10 == 0 then
    s!"{whole}.{frac / 10}%"
  else if frac < 10 then
    s!"{whole}.0{frac}%"
  else
    s!"{whole}.{frac}%"

/-- Typed WAI-ARIA, focus command, and Radix styling-hook attributes.
    Every first-class field supported by `ViewApi.A11yProps` is projected directly into
    `ElementProps.a11y` via `AriaProps.toA11yProps`. -/
structure AriaProps where
  -- First-class `ViewApi.A11yProps` fields (NEVER projected into `data-role` / `data-aria-*`)
  id : Option String := none
  role : Option ViewApi.AriaRole := none
  tabIndex : Option Int := none
  label : Option String := none
  labelledBy : Option String := none
  describedBy : Option String := none
  expanded : Option Bool := none
  selected : Option Bool := none
  checked : Option CheckedState := none
  pressed : Option ViewApi.AriaTriState := none
  disabled : Option Bool := none
  hidden : Option Bool := none
  live : Option ViewApi.AriaLive := none
  modal : Option Bool := none
  controls : Option String := none
  current : Option ViewApi.AriaCurrent := none
  focusCommand : Option ViewApi.FocusCommand := none
  -- Supplemental WAI-ARIA attributes not yet represented as dedicated `ViewApi.A11yProps` fields
  activeDescendant : Option String := none
  orientation : Option Orientation := none
  valueMin : Option Int := none
  valueMax : Option Int := none
  valueNow : Option Int := none
  valueText : Option String := none
  atomic : Option Bool := none
  hasPopup : Option String := none
  level : Option Nat := none
  multiSelectable : Option Bool := none
  required : Option Bool := none
  invalid : Option Bool := none
  readOnly : Option Bool := none
  busy : Option Bool := none
  -- Standard Radix CSS styling hooks (projected into `data-*` attributes)
  /-- Radix `data-state` value (e.g. `"open"`, `"closed"`, `"active"`, `"inactive"`, `"on"`, `"off"`). -/
  dataState : Option String := none
  /-- Radix `data-side` value (e.g. `"top"`, `"right"`, `"bottom"`, `"left"`). -/
  dataSide : Option String := none
  /-- Radix `data-align` value (e.g. `"start"`, `"center"`, `"end"`). -/
  dataAlign : Option String := none
  /-- Highlighted item marker (`data-highlighted`). -/
  highlighted : Bool := false
  deriving Repr, DecidableEq, Inhabited

namespace AriaProps

private def optBool (b : Option Bool) : Option String :=
  b.map fun v => if v then "true" else "false"

private def optInt (n : Option Int) : Option String :=
  n.map toString

private def optNat (n : Option Nat) : Option String :=
  n.map toString

/-- Project all 17 first-class accessibility fields directly onto `ViewApi.A11yProps`. -/
def toA11yProps (a : AriaProps) : ViewApi.A11yProps := {
  id := a.id
  role := a.role
  tabIndex := a.tabIndex
  ariaLabel := a.label
  ariaLabelledBy := a.labelledBy
  ariaDescribedBy := a.describedBy
  ariaExpanded := a.expanded
  ariaSelected := a.selected
  ariaChecked := a.checked.map CheckedState.toAriaTriState
  ariaPressed := a.pressed
  ariaDisabled := a.disabled
  ariaHidden := a.hidden
  ariaLive := a.live
  ariaModal := a.modal
  ariaControls := a.controls
  ariaCurrent := a.current
  focusCommand := a.focusCommand
}

/-- Project ONLY Radix CSS styling hooks (`data-state`, `data-side`, `data-align`,
    `data-orientation`, `data-disabled`, `data-highlighted`) and supplemental ARIA attributes
    not yet covered by `ViewApi.A11yProps`.

    First-class `ViewApi.A11yProps` fields (`id`, `role`, `tabIndex`, `ariaLabel`,
    `ariaLabelledBy`, `ariaDescribedBy`, `ariaExpanded`, `ariaSelected`, `ariaChecked`,
    `ariaPressed`, `ariaDisabled`, `ariaHidden`, `ariaLive`, `ariaModal`, `ariaControls`,
    `ariaCurrent`, `focusCommand`) are NEVER emitted here. -/
def toDataAttrs (a : AriaProps) : List (String × String) :=
  LakeportStyle.attrList [
    -- Radix CSS styling hooks
    ("state", a.dataState),
    ("side", a.dataSide),
    ("align", a.dataAlign),
    ("orientation", a.orientation.map Orientation.toString),
    ("disabled", match a.disabled with | some true => some "true" | _ => none),
    ("highlighted", if a.highlighted then some "true" else none),
    -- Supplemental WAI-ARIA attributes not yet present in `ViewApi.A11yProps`
    ("aria-activedescendant", a.activeDescendant),
    ("aria-orientation", a.orientation.map Orientation.toString),
    ("aria-valuemin", optInt a.valueMin),
    ("aria-valuemax", optInt a.valueMax),
    ("aria-valuenow", optInt a.valueNow),
    ("aria-valuetext", a.valueText),
    ("aria-atomic", optBool a.atomic),
    ("aria-haspopup", a.hasPopup),
    ("aria-level", optNat a.level),
    ("aria-multiselectable", optBool a.multiSelectable),
    ("aria-required", optBool a.required),
    ("aria-invalid", optBool a.invalid),
    ("aria-readonly", optBool a.readOnly),
    ("aria-busy", optBool a.busy)
  ]

/-- Merge two `AriaProps` records; fields set in `override` win over `base`. -/
def merge (base override : AriaProps) : AriaProps := {
  id := override.id.orElse fun _ => base.id
  role := override.role.orElse fun _ => base.role
  tabIndex := override.tabIndex.orElse fun _ => base.tabIndex
  label := override.label.orElse fun _ => base.label
  labelledBy := override.labelledBy.orElse fun _ => base.labelledBy
  describedBy := override.describedBy.orElse fun _ => base.describedBy
  expanded := override.expanded.orElse fun _ => base.expanded
  selected := override.selected.orElse fun _ => base.selected
  checked := override.checked.orElse fun _ => base.checked
  pressed := override.pressed.orElse fun _ => base.pressed
  disabled := override.disabled.orElse fun _ => base.disabled
  hidden := override.hidden.orElse fun _ => base.hidden
  live := override.live.orElse fun _ => base.live
  modal := override.modal.orElse fun _ => base.modal
  controls := override.controls.orElse fun _ => base.controls
  current := override.current.orElse fun _ => base.current
  focusCommand := override.focusCommand.orElse fun _ => base.focusCommand
  activeDescendant := override.activeDescendant.orElse fun _ => base.activeDescendant
  orientation := override.orientation.orElse fun _ => base.orientation
  valueMin := override.valueMin.orElse fun _ => base.valueMin
  valueMax := override.valueMax.orElse fun _ => base.valueMax
  valueNow := override.valueNow.orElse fun _ => base.valueNow
  valueText := override.valueText.orElse fun _ => base.valueText
  atomic := override.atomic.orElse fun _ => base.atomic
  hasPopup := override.hasPopup.orElse fun _ => base.hasPopup
  level := override.level.orElse fun _ => base.level
  multiSelectable := override.multiSelectable.orElse fun _ => base.multiSelectable
  required := override.required.orElse fun _ => base.required
  invalid := override.invalid.orElse fun _ => base.invalid
  readOnly := override.readOnly.orElse fun _ => base.readOnly
  busy := override.busy.orElse fun _ => base.busy
  dataState := override.dataState.orElse fun _ => base.dataState
  dataSide := override.dataSide.orElse fun _ => base.dataSide
  dataAlign := override.dataAlign.orElse fun _ => base.dataAlign
  highlighted := override.highlighted || base.highlighted
}

end AriaProps

/-- Deduplicate key/value pairs keeping the last value per key (later override wins). -/
def mergePairs (base override : List (String × String)) : List (String × String) :=
  let overriddenKeys := override.map Prod.fst
  let kept := base.filter fun (k, _) => !overriddenKeys.contains k
  kept ++ override

/-- Attach `AriaProps` to `LakeportStyle.Attrs`, projecting first-class fields into `attrs.a11y`
    (with user `attrs.a11y` overrides taking precedence) and preserving `nodeRef`, `lifecycle`,
    `eventPolicies`, `styleVars`, and user `dataAttrs`. -/
def withAria (attrs : Attrs) (aria : AriaProps) : Attrs :=
  { attrs with
    a11y := ViewApi.A11yProps.merge aria.toA11yProps attrs.a11y
    dataAttrs := mergePairs aria.toDataAttrs attrs.dataAttrs }

/-- Attach optional `NodeRef`, `LifecycleHooks`, and `EventBindingPolicy` list onto `Attrs`. -/
def withCoreMeta (attrs : Attrs) (nodeRef : Option NodeRef := none)
    (lifecycle : Option LifecycleHooks := none)
    (eventPolicies : List EventBindingPolicy := []) : Attrs :=
  { attrs with
    nodeRef := nodeRef.orElse fun _ => attrs.nodeRef
    lifecycle := lifecycle.orElse fun _ => attrs.lifecycle
    eventPolicies := attrs.eventPolicies ++ eventPolicies }

/-- Split a whitespace-separated CSS class string into a `LakeportStyle.ClassList`. -/
def classListOfString (s : String) : ClassList :=
  let toks := (s.splitOn " ").filter (!·.isEmpty)
  ⟨toks⟩

/-- Merge two `ClassList` values by concatenation. -/
def mergeClasses (a b : ClassList) : ClassList :=
  ⟨a.tokens ++ b.tokens⟩

/-- Deduplicate `ElementBinding` list keeping the first binding for each `ElementEventKind`. -/
def dedupBindingsGo {E : Type} (seen : List ElementEventKind) :
    List (ElementBinding E) → List (ElementBinding E)
  | [] => []
  | b :: rest =>
    if seen.contains b.kind then dedupBindingsGo seen rest
    else b :: dedupBindingsGo (b.kind :: seen) rest

theorem dedupBindingsGo_spec {E : Type} (seen : List ElementEventKind) (bs : List (ElementBinding E)) :
    ((dedupBindingsGo seen bs).map (·.kind)).Nodup ∧
      ∀ k ∈ (dedupBindingsGo seen bs).map (·.kind), k ∉ seen := by
  induction bs generalizing seen with
  | nil => simp [dedupBindingsGo]
  | cons b rest ih =>
    simp only [dedupBindingsGo]
    split
    · exact ih seen
    · rename_i hnot
      obtain ⟨hnd, hfresh⟩ := ih (b.kind :: seen)
      refine ⟨?_, ?_⟩
      · simp only [List.map_cons, List.nodup_cons]
        exact ⟨fun hm => hfresh b.kind hm List.mem_cons_self, hnd⟩
      · intro k hk
        simp only [List.map_cons, List.mem_cons] at hk
        rcases hk with rfl | hk
        · simpa using hnot
        · intro hmem
          exact hfresh k hk (List.mem_cons_of_mem _ hmem)

/-- Total constructor for `ElementBindings E` from any raw list (first handler per event kind wins). -/
def mkBindings {E : Type} (bs : List (ElementBinding E)) : ElementBindings E :=
  ⟨dedupBindingsGo [] bs, (dedupBindingsGo_spec [] bs).1⟩

/-- Merge two `ElementBindings`; bindings in `primary` take precedence on conflicting event kinds. -/
def mergeBindings {E : Type} (primary fallback : ElementBindings E) : ElementBindings E :=
  mkBindings (primary.values ++ fallback.values)

/-- Optional event binding helper. -/
def optBinding {E : Type} (kind : ElementEventKind) (handler : Option E) : List (ElementBinding E) :=
  match handler with
  | some h => [⟨kind, h⟩]
  | none => []

/-- Construct a checked container element with first-class `A11yProps`, `Attrs`, `nodeRef`,
    `lifecycle`, `eventPolicies`, bindings, and child slots. -/
def containerEl {E F : Type} (tag : ContainerTag) (attrs : Attrs := {}) (aria : AriaProps := {})
    (bindings : List (ElementBinding E) := []) (enabled : Bool := true)
    (slots : List (List (Child E F)) := []) : StyledView E F :=
  let finalEnabled := enabled && !(aria.disabled.getD false)
  let label := aria.label.getD (attrs.a11y.ariaLabel.getD "")
  LakeportStyle.element (withAria attrs aria)
    { content := .container tag
      label := label
      enabled := finalEnabled
      bindings := mkBindings bindings }
    slots

/-- Construct a checked semantic `<button>` with first-class `A11yProps`, `Attrs`, bindings, and child slots. -/
def buttonEl {E F : Type} (attrs : Attrs := {}) (aria : AriaProps := {})
    (bindings : List (ElementBinding E) := []) (enabled : Bool := true)
    (slots : List (List (Child E F)) := []) : StyledView E F :=
  let finalEnabled := enabled && !(aria.disabled.getD false)
  let label := aria.label.getD (attrs.a11y.ariaLabel.getD "")
  LakeportStyle.element (withAria attrs aria)
    { content := .button
      label := label
      enabled := finalEnabled
      bindings := mkBindings bindings }
    slots

/-- Construct a checked semantic `<input>` / `<textarea>` with first-class `A11yProps` and `Attrs`. -/
def inputEl {E F : Type} (inputProps : ElementInput F) (attrs : Attrs := {}) (aria : AriaProps := {})
    (bindings : List (ElementBinding E) := []) (enabled : Bool := true) : StyledView E F :=
  let finalEnabled := enabled && !(aria.disabled.getD false)
  let label := aria.label.getD (attrs.a11y.ariaLabel.getD "")
  LakeportStyle.element (withAria attrs aria)
    { content := .input inputProps
      label := label
      enabled := finalEnabled
      bindings := mkBindings bindings }
    []

/-- Construct a checked semantic `<dialog>` using core `LakeportStyle.dialog`. -/
def dialogEl {E F : Type} (isOpen : Bool) (modal : Bool := true) (attrs : Attrs := {})
    (aria : AriaProps := {}) (bindings : List (ElementBinding E) := [])
    (slots : List (List (Child E F)) := []) : StyledView E F :=
  let label := aria.label.getD (attrs.a11y.ariaLabel.getD "")
  LakeportStyle.dialog (withAria attrs aria) { isOpen, modal } slots (mkBindings bindings) label

/-- Construct a checked semantic `<select>` using core `LakeportStyle.select`. -/
def selectEl {E F : Type} (props : SelectProps) (attrs : Attrs := {}) (aria : AriaProps := {})
    (bindings : List (ElementBinding E) := []) (enabled : Bool := true)
    (slots : List (List (Child E F)) := []) : StyledView E F :=
  let finalEnabled := enabled && !(aria.disabled.getD false)
  let label := aria.label.getD (attrs.a11y.ariaLabel.getD "")
  LakeportStyle.select (withAria attrs aria) props slots (mkBindings bindings) label finalEnabled

/-- Construct a checked semantic `<option>` using core `LakeportStyle.option`. -/
def optionEl {E F : Type} (props : OptionProps) (attrs : Attrs := {}) (aria : AriaProps := {})
    (slots : List (List (Child E F)) := []) : StyledView E F :=
  let label := aria.label.getD (attrs.a11y.ariaLabel.getD "")
  LakeportStyle.option (withAria attrs aria) props slots label

/-- Construct a checked semantic `<optgroup>` using core `LakeportStyle.optgroup`. -/
def optgroupEl {E F : Type} (props : OptGroupProps) (attrs : Attrs := {}) (aria : AriaProps := {})
    (slots : List (List (Child E F)) := []) : StyledView E F :=
  LakeportStyle.optgroup (withAria attrs aria) props slots

/-- Construct a checked semantic `<label>` using core `LakeportStyle.labelEl`. -/
def labelEl {E F : Type} (htmlFor : Option String := none) (attrs : Attrs := {})
    (aria : AriaProps := {}) (slots : List (List (Child E F)) := []) : StyledView E F :=
  LakeportStyle.labelEl (withAria attrs aria) { htmlFor } slots

/-- Construct a checked semantic `<form>` using core `LakeportStyle.form`. -/
def formEl {E F : Type} (props : FormProps := {}) (attrs : Attrs := {}) (aria : AriaProps := {})
    (bindings : List (ElementBinding E) := []) (slots : List (List (Child E F)) := []) : StyledView E F :=
  let label := aria.label.getD (attrs.a11y.ariaLabel.getD "")
  LakeportStyle.form (withAria attrs aria) props slots (mkBindings bindings) label

/-- Construct a checked semantic `<hr>` separator using core `LakeportStyle.hr`. -/
def hrEl {E F : Type} (attrs : Attrs := {}) (aria : AriaProps := {}) : StyledView E F :=
  LakeportStyle.hr (withAria attrs aria)

/-- Construct a checked semantic `<a>` link using core `LakeportStyle.link`. -/
def linkEl {E F : Type} (props : LinkProps) (attrs : Attrs := {}) (aria : AriaProps := {})
    (bindings : List (ElementBinding E) := []) (enabled : Bool := true)
    (slots : List (List (Child E F)) := []) : StyledView E F :=
  let finalEnabled := enabled && !(aria.disabled.getD false)
  let label := aria.label.getD (attrs.a11y.ariaLabel.getD "")
  LakeportStyle.link (withAria attrs aria) props slots (mkBindings bindings) label finalEnabled

end LakeportPrimitives
