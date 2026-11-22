import LakeportShadcn.Cn
import LakeportPrimitives.Controls
import LakeportPrimitives.Slider

/-!
# `LakeportShadcn.Forms` — Form Controls (`Form`, `Input`, `Textarea`, `Label`, `Checkbox`, `Switch`, `RadioGroup`, `Slider`, `Toggle`, `ToggleGroup`)

Faithful shadcn/ui v4 form inputs and controls wrapping `LakeportPrimitives.Controls` and `Slider`:
- `Form` emits core `LakeportStyle.form` (`ElementContent.form`) with `.submit` binding
- `Label` emits core `LakeportStyle.labelEl` (`ElementContent.label { htmlFor }`)
- `Input` / `Textarea` pass `InputType`, `required`, `readOnly`, `autoComplete`, `name`, `form`, `min`/`max`/`step`
- `Slider` binds continuous pointer drag (`pointerDown`, `pointerMove`, `pointerUp`) + `NodeRef` track
  geometry and exact `--lp-slider-percent` without coarse bucketed width classes
-/

namespace LakeportShadcn

open LakeportStyle ViewApi LakeportPrimitives

/-! ## Form -/

def Form {E F : Type} (onSubmit : Option E := none) (noValidate : Bool := false)
    (valid : Option Bool := none) (label : String := "") (className : String := "")
    (attrs : Attrs := {}) (children : List (List (Child E F))) : StyledView E F :=
  LakeportPrimitives.Form.root onSubmit noValidate valid label
    (withCn ["flex flex-col gap-4", className] attrs) children

def FormField {E F : Type} (className : String := "") (attrs : Attrs := {})
    (children : List (List (Child E F))) : StyledView E F :=
  containerEl .div (withCn ["grid gap-2", className] attrs) {} [] true children

def FormDescription {E F : Type} (text : String) (id : Option String := none)
    (className : String := "") (attrs : Attrs := {}) : StyledView E F :=
  containerEl .p (withCn ["text-muted-foreground text-sm", className] attrs)
    { id := id } [] true [textChild text]

def FormMessage {E F : Type} (text : String) (id : Option String := none)
    (className : String := "") (attrs : Attrs := {}) : StyledView E F :=
  containerEl .p (withCn ["text-destructive text-sm font-medium", className] attrs)
    { id := id, role := some .alert } [] true [textChild text]

/-! ## Input & Textarea -/

def Input {E F : Type} (value : String) (field : F) (placeholder : String := "")
    (error : Option String := none) (disabled : Bool := false) (label : String := "")
    (className : String := "") (attrs : Attrs := {})
    (inputType : ViewApi.InputType := .text) (required : Bool := false)
    (readOnly : Bool := false) (autoComplete : Option String := none)
    (name : Option String := none) (form : Option String := none)
    (min : Option String := none) (max : Option String := none)
    (step : Option String := none) (id : Option String := none) : StyledView E F :=
  let invalidCls := if error.isSome then "border-destructive ring-destructive/20" else ""
  inputEl
    { value, field, error, placeholder, mode := .singleLine
      inputType, required, readOnly, autoComplete, name, form, min, max, step }
    (withCn ["flex h-9 w-full min-w-0 rounded-md border border-input bg-transparent px-3 py-1 text-sm text-foreground shadow-xs transition-colors outline-none placeholder:text-muted-foreground focus-visible:border-ring focus-visible:ring-ring/50 focus-visible:ring-[3px] disabled:cursor-not-allowed disabled:opacity-50", invalidCls, className] attrs)
    { id := id
      label := if label.isEmpty then none else some label
      invalid := if error.isSome then some true else none
      required := if required then some true else none
      readOnly := if readOnly then some true else none
      disabled := some disabled }
    [] (!disabled)

def Textarea {E F : Type} (value : String) (field : F) (placeholder : String := "")
    (error : Option String := none) (disabled : Bool := false) (label : String := "")
    (className : String := "") (attrs : Attrs := {})
    (required : Bool := false) (readOnly : Bool := false)
    (autoComplete : Option String := none) (name : Option String := none)
    (form : Option String := none) (id : Option String := none) : StyledView E F :=
  let invalidCls := if error.isSome then "border-destructive ring-destructive/20" else ""
  inputEl
    { value, field, error, placeholder, mode := .multiline
      required, readOnly, autoComplete, name, form }
    (withCn ["flex min-h-20 w-full rounded-md border border-input bg-transparent px-3 py-2 text-sm text-foreground shadow-xs transition-colors outline-none placeholder:text-muted-foreground focus-visible:border-ring focus-visible:ring-ring/50 focus-visible:ring-[3px] disabled:cursor-not-allowed disabled:opacity-50", invalidCls, className] attrs)
    { id := id
      label := if label.isEmpty then none else some label
      invalid := if error.isSome then some true else none
      required := if required then some true else none
      readOnly := if readOnly then some true else none
      disabled := some disabled }
    [] (!disabled)

/-! ## Label -/

/-- Semantic `<label htmlFor=...>` component backed by core `LakeportStyle.labelEl`. -/
def Label {E F : Type} (text : String) (disabled : Bool := false) (className : String := "")
    (attrs : Attrs := {}) (htmlFor : Option String := none) : StyledView E F :=
  LakeportPrimitives.Label.root htmlFor
    (withCn ["flex items-center gap-2 text-sm leading-none font-medium select-none text-foreground",
             clsWhen disabled "opacity-50 cursor-not-allowed", className] attrs)
    { disabled := if disabled then some true else none }
    [textChild text]

/-! ## Checkbox -/

def Checkbox {E F : Type} (checkState : CheckedState) (onToggle : E)
    (onKeyDown : Option E := none) (disabled : Bool := false) (label : String := "")
    (className : String := "") (attrs : Attrs := {}) : StyledView E F :=
  let activeCls := match checkState with
    | .unchecked => "bg-transparent border-input"
    | .checked | .indeterminate => "bg-primary text-primary-foreground border-primary"
  let glyph := match checkState with
    | .unchecked => ""
    | .checked => "✓"
    | .indeterminate => "−"
  LakeportPrimitives.Checkbox.root checkState onToggle onKeyDown disabled label
    (withCn ["inline-flex size-4 shrink-0 items-center justify-center rounded-[4px] border shadow-xs transition-shadow outline-none focus-visible:border-ring focus-visible:ring-ring/50 focus-visible:ring-[3px] disabled:cursor-not-allowed disabled:opacity-50 cursor-pointer text-[11px] leading-none font-bold", activeCls, className] attrs)
    [child (LakeportPrimitives.Checkbox.indicator checkState {} [textChild glyph])]

/-! ## Switch -/

def Switch {E F : Type} (checked : Bool) (onToggle : E) (onKeyDown : Option E := none)
    (disabled : Bool := false) (label : String := "") (className : String := "")
    (attrs : Attrs := {}) : StyledView E F :=
  let trackCls := if checked then "bg-primary justify-end" else "bg-input justify-start"
  let thumbView : StyledView E F :=
    LakeportPrimitives.Switch.thumb checked
      (withCn ["pointer-events-none block size-4 rounded-full bg-background shadow-sm transition-transform"] {})
  LakeportPrimitives.Switch.root checked onToggle onKeyDown disabled label
    (withCn ["inline-flex h-5 w-9 shrink-0 items-center rounded-full border-2 border-transparent p-0.5 shadow-xs transition-colors outline-none focus-visible:border-ring focus-visible:ring-ring/50 focus-visible:ring-[3px] disabled:cursor-not-allowed disabled:opacity-50 cursor-pointer", trackCls, className] attrs)
    [child thumbView]

/-! ## RadioGroup & RadioGroupItem -/

def RadioGroup {E F : Type} (orientation : Orientation := .vertical) (disabled : Bool := false)
    (onKeyDown : Option E := none) (label : String := "") (className : String := "")
    (attrs : Attrs := {}) (children : List (List (Child E F))) : StyledView E F :=
  let layoutCls := match orientation with
    | .vertical => "flex flex-col gap-3"
    | .horizontal => "flex flex-row items-center gap-4"
  LakeportPrimitives.RadioGroup.root orientation disabled onKeyDown label
    (withCn [layoutCls, className] attrs) children

def RadioGroupItem {E F : Type} (value : String) (checked : Bool) (onSelect : E)
    (disabled : Bool := false) (label : String := "") (className : String := "")
    (attrs : Attrs := {}) : StyledView E F :=
  let ringCls := if checked then "border-primary" else "border-input"
  let dotView : Option (StyledView E F) :=
    if checked then
      some (containerEl .span (withCn ["block size-2 rounded-full bg-primary"] {}) {} [] true [])
    else none
  LakeportPrimitives.RadioGroup.item value checked onSelect disabled label
    (withCn ["inline-flex aspect-square size-4 shrink-0 items-center justify-center rounded-full border bg-transparent shadow-xs transition-colors outline-none focus-visible:border-ring focus-visible:ring-ring/50 focus-visible:ring-[3px] disabled:cursor-not-allowed disabled:opacity-50 cursor-pointer", ringCls, className] attrs)
    [match dotView with | some d => child d | none => []]

/-! ## Slider (Continuous Pointer Drag + Exact Percentage CSS Variable) -/

/-- Accessible continuous Slider supporting pointer drag (`pointerDown`, `pointerMove`, `pointerUp`)
    with `NodeRef` track measurement, full keyboard navigation, and exact `--lp-slider-percent`
    width rendering (no coarse bucket quantization). -/
def Slider {E F : Type} (state : SliderState) (onKeyDown : Option E := none)
    (onPointerDown : Option E := none) (onPointerMove : Option E := none)
    (onPointerUp : Option E := none)
    (label : String := "Slider") (className : String := "") (attrs : Attrs := {})
    (trackRef : Option ViewApi.NodeRef := none) : StyledView E F :=
  let pctStr := state.percentString
  let effectiveTrackRef := trackRef.orElse fun _ => state.trackRef
  let fillView : StyledView E F :=
    containerEl .div
      { (withCn ["lp-slider-range h-full bg-primary rounded-full transition-all w-[var(--lp-slider-percent)]"] {}) with
        styleVars := [("--lp-slider-percent", pctStr)] }
      {} [] true []
  let trackView : StyledView E F :=
    containerEl .div
      { (withCn ["relative h-2 flex-1 overflow-hidden rounded-full bg-muted flex items-center cursor-pointer"] {}) with
        nodeRef := effectiveTrackRef }
      {} [] true [child fillView]
  let thumbView : StyledView E F :=
    LakeportPrimitives.Slider.thumb state label
      (withCn ["block size-4 shrink-0 rounded-full border border-primary bg-background shadow-sm cursor-grab"] {})
  LakeportPrimitives.Slider.root state onKeyDown onPointerDown onPointerMove onPointerUp label
    { (withCn ["relative flex w-full touch-none items-center gap-3 select-none", className] attrs) with
      nodeRef := effectiveTrackRef.orElse fun _ => attrs.nodeRef }
    [child trackView, child thumbView]

/-! ## Toggle & ToggleGroup -/

inductive ToggleVariant where
  | default
  | outline
  deriving Repr, DecidableEq, Inhabited

def ToggleVariant.toString : ToggleVariant → String
  | .default => "default"
  | .outline => "outline"

inductive ToggleSize where
  | sm
  | default
  | lg
  deriving Repr, DecidableEq, Inhabited

def ToggleSize.toString : ToggleSize → String
  | .sm => "sm"
  | .default => "default"
  | .lg => "lg"

def toggleVariantsConfig : VariantConfig where
  base := "inline-flex items-center justify-center gap-2 rounded-md text-sm font-medium transition-colors outline-none focus-visible:border-ring focus-visible:ring-ring/50 focus-visible:ring-[3px] disabled:pointer-events-none disabled:opacity-50 cursor-pointer"
  variants := [
    { name := "variant"
      options := [
        ("default", "bg-transparent hover:bg-muted hover:text-muted-foreground"),
        ("outline", "border border-input bg-transparent shadow-xs hover:bg-accent hover:text-accent-foreground")
      ] },
    { name := "size"
      options := [
        ("default", "h-9 px-2.5 min-w-9"),
        ("sm", "h-8 px-2 min-w-8 text-xs"),
        ("lg", "h-10 px-3 min-w-10")
      ] }
  ]
  defaultVariants := [("variant", "default"), ("size", "default")]

def Toggle {E F : Type} (pressed : Bool) (onToggle : E) (variant : ToggleVariant := .default)
    (size : ToggleSize := .default) (disabled : Bool := false) (label : String := "")
    (className : String := "") (attrs : Attrs := {})
    (children : List (List (Child E F))) : StyledView E F :=
  let pressedCls := if pressed then "bg-accent text-accent-foreground" else ""
  let cls := cnList (cva toggleVariantsConfig [("variant", variant.toString), ("size", size.toString)]
    (pressedCls ++ " " ++ className)) [attrs.className.render]
  LakeportPrimitives.Toggle.root pressed onToggle disabled label { attrs with className := cls } children

def ToggleGroup {E F : Type} (orientation : Orientation := .horizontal) (disabled : Bool := false)
    (onKeyDown : Option E := none) (className : String := "") (attrs : Attrs := {})
    (children : List (List (Child E F))) : StyledView E F :=
  LakeportPrimitives.ToggleGroup.root orientation disabled onKeyDown
    (withCn ["inline-flex items-center gap-1 rounded-md p-1 bg-muted/40 border border-border", className] attrs)
    children

def ToggleGroupItem {E F : Type} (pressed : Bool) (onToggle : E)
    (variant : ToggleVariant := .default) (size : ToggleSize := .default)
    (disabled : Bool := false) (label : String := "") (className : String := "")
    (attrs : Attrs := {}) (children : List (List (Child E F))) : StyledView E F :=
  Toggle pressed onToggle variant size disabled label className attrs children

end LakeportShadcn
