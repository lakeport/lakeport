import LakeportPrimitives.Core

/-!
# `LakeportPrimitives.Slider` — Continuous Accessible Slider Primitive

Headless range slider with:
- Exact integer bounds & optional step quantization (`step > 0` quantizes, `step == 0` is continuous clamping)
- Continuous pointer drag (`pointerDown`, `pointerMove`, `pointerUp`) mapped from `ViewApi.LayoutRect`
  and `ViewApi.NodeRef` (`valueFromPointerX`, `valueFromPointerY`, `valueFromPointerData`) as well as
  direct `(trackStart, trackLength)` geometry
- Exact basis-points percentage formatting (`percentBps`, `percentString`, e.g., `"37.5%"`) projected
  into `--lp-slider-percent` without coarse bucket quantization
- Full WAI-ARIA APG Slider keyboard interaction:
  `ArrowRight`/`ArrowUp` (+step), `ArrowLeft`/`ArrowDown` (-step),
  `PageUp` (+largeStep), `PageDown` (-largeStep), `Home` (min), `End` (max)
-/

namespace LakeportPrimitives

open LakeportStyle ViewApi

structure SliderState where
  min : Int := 0
  max : Int := 100
  /-- Step size; `step > 0` quantizes values to multiples of `step` from `min`; `step == 0` leaves values continuous within `[min, max]`. -/
  step : Int := 1
  largeStep : Int := 10
  value : Controllable Int := .mkUncontrolled 50
  orientation : Orientation := .horizontal
  disabled : Bool := false
  dragging : Bool := false
  /-- Optional imperative `NodeRef` attached to the slider track for `LayoutChannel` geometry measurement. -/
  trackRef : Option ViewApi.NodeRef := none
  deriving Repr, DecidableEq

namespace Slider

/-- Clamp `v` into `[lo, hi]` (when `hi < lo`, returns `lo`). -/
def clamp (lo hi v : Int) : Int :=
  if hi < lo then lo
  else if v < lo then lo
  else if v > hi then hi
  else v

/-- Snap `v` to the nearest step relative to `lo` when `step > 0`, clamped into `[lo, hi]`.
    When `step <= 0`, clamps continuously into `[lo, hi]` without quantizing. -/
def snapToStep (lo hi step v : Int) : Int :=
  let clamped := clamp lo hi v
  if step <= 0 then clamped
  else if step == 1 then clamped
  else
    let offset := clamped - lo
    let half := step / 2
    let snapped := lo + ((offset + half) / step) * step
    clamp lo hi snapped

def init (defaultValue : Int := 50) (min : Int := 0) (max : Int := 100)
    (step : Int := 1) (largeStep : Int := 10) (orientation : Orientation := .horizontal)
    (disabled : Bool := false) (trackRef : Option ViewApi.NodeRef := none) : SliderState :=
  let normStep := if step < 0 then 0 else step
  let normLarge := if largeStep <= 0 then (if normStep > 0 then normStep * 10 else 10) else largeStep
  { min, max, step := normStep, largeStep := normLarge
    value := .mkUncontrolled (snapToStep min max normStep defaultValue)
    orientation, disabled, trackRef }

def currentValue (s : SliderState) : Int :=
  clamp s.min s.max s.value.current

/-- Exact percentage in basis points (`0..10000`, i.e., `0.01%` precision) along `[min, max]`. -/
def percentBps (s : SliderState) : Nat :=
  let span := s.max - s.min
  if span <= 0 then 0
  else
    let v := currentValue s - s.min
    let bps := (v * 10000 + span / 2) / span
    if bps < 0 then 0 else if bps > 10000 then 10000 else bps.toNat

/-- Formatted exact percentage string (e.g., `"37.5%"`, `"33.33%"`, `"100%"`). -/
def percentString (s : SliderState) : String :=
  formatPercentBps (percentBps s)

/-- Integer percentage `[0, 100]` of the current slider value along `[min, max]`. -/
def percent (s : SliderState) : Nat :=
  let span := s.max - s.min
  if span <= 0 then 0
  else
    let v := currentValue s - s.min
    let p := (v * 100) / span
    if p < 0 then 0 else if p > 100 then 100 else p.toNat

def setValue (s : SliderState) (raw : Int) : SliderState × Option Int :=
  if s.disabled then (s, none)
  else
    let next := snapToStep s.min s.max s.step raw
    let (vNext, emitted) := s.value.update next
    ({ s with value := vNext }, emitted)

def stepBy (s : SliderState) (delta : Int) : SliderState × Option Int :=
  setValue s (currentValue s + delta)

/-- Map a pointer coordinate along a track `[trackStart, trackStart + trackLength]` to a clamped
    (and step-quantized when `step > 0`) value. -/
def valueFromPointer (s : SliderState) (pointerCoord trackStart trackLength : Int) : Int :=
  if trackLength <= 0 then currentValue s
  else
    let rel := clamp 0 trackLength (pointerCoord - trackStart)
    let raw := s.min + (rel * (s.max - s.min) + trackLength / 2) / trackLength
    snapToStep s.min s.max s.step raw

/-- Map horizontal pointer X coordinate (milli-px, matching `PointerData.x` & `LayoutRect.x/width`)
    into `[min, max]` (quantized to `step` only when `step > 0`). -/
def valueFromPointerX (s : SliderState) (pointerX : Int) (track : ViewApi.LayoutRect) : Int :=
  valueFromPointer s pointerX track.x (Int.ofNat track.width)

/-- Map vertical pointer Y coordinate (milli-px, bottom = `min`, top = `max`)
    into `[min, max]` (quantized to `step` only when `step > 0`). -/
def valueFromPointerY (s : SliderState) (pointerY : Int) (track : ViewApi.LayoutRect) : Int :=
  let trackLen := Int.ofNat track.height
  if trackLen <= 0 then currentValue s
  else
    let rel := clamp 0 trackLen (track.bottom - pointerY)
    let raw := s.min + (rel * (s.max - s.min) + trackLen / 2) / trackLen
    snapToStep s.min s.max s.step raw

/-- Orientation-aware value mapping directly from `ViewApi.PointerData` and measured `ViewApi.LayoutRect`. -/
def valueFromPointerData (s : SliderState) (ptr : ViewApi.PointerData) (track : ViewApi.LayoutRect) : Int :=
  match s.orientation with
  | .horizontal => valueFromPointerX s ptr.x track
  | .vertical => valueFromPointerY s ptr.y track

def pointerDown (s : SliderState) (pointerCoord trackStart trackLength : Int) :
    SliderState × Option Int :=
  if s.disabled then (s, none)
  else
    let (s1, emitted) := setValue s (valueFromPointer s pointerCoord trackStart trackLength)
    ({ s1 with dragging := true }, emitted)

def pointerMove (s : SliderState) (pointerCoord trackStart trackLength : Int) :
    SliderState × Option Int :=
  if s.disabled || !s.dragging then (s, none)
  else setValue s (valueFromPointer s pointerCoord trackStart trackLength)

/-- Continuous pointer-down handler using measured `LayoutRect` geometry. -/
def pointerDownFromData (s : SliderState) (ptr : ViewApi.PointerData) (track : ViewApi.LayoutRect) :
    SliderState × Option Int :=
  if s.disabled then (s, none)
  else
    let (s1, emitted) := setValue s (valueFromPointerData s ptr track)
    ({ s1 with dragging := true }, emitted)

/-- Continuous pointer-move handler using measured `LayoutRect` geometry. -/
def pointerMoveFromData (s : SliderState) (ptr : ViewApi.PointerData) (track : ViewApi.LayoutRect) :
    SliderState × Option Int :=
  if s.disabled || !s.dragging then (s, none)
  else setValue s (valueFromPointerData s ptr track)

/-- Resolve `trackRef` from `LayoutChannel` and handle pointer-down. -/
def pointerDownFromChannel (s : SliderState) (ptr : ViewApi.PointerData) (ch : ViewApi.LayoutChannel) :
    SliderState × Option Int :=
  match s.trackRef.bind ch.latestRect? with
  | some track => pointerDownFromData s ptr track
  | none => (s, none)

/-- Resolve `trackRef` from `LayoutChannel` and handle continuous pointer-move drag. -/
def pointerMoveFromChannel (s : SliderState) (ptr : ViewApi.PointerData) (ch : ViewApi.LayoutChannel) :
    SliderState × Option Int :=
  match s.trackRef.bind ch.latestRect? with
  | some track => pointerMoveFromData s ptr track
  | none => (s, none)

def pointerUp (s : SliderState) : SliderState :=
  { s with dragging := false }

def handleKey (s : SliderState) (key : KeyData) : SliderState × Option Int :=
  if s.disabled then (s, none)
  else
    let kStep := if s.step > 0 then s.step else 1
    match key.key with
    | "ArrowRight" | "ArrowUp" => stepBy s kStep
    | "ArrowLeft" | "ArrowDown" => stepBy s (-kStep)
    | "PageUp" => stepBy s s.largeStep
    | "PageDown" => stepBy s (-s.largeStep)
    | "Home" => setValue s s.min
    | "End" => setValue s s.max
    | _ => (s, none)

def root {E F : Type} (s : SliderState) (onKeyDown : Option E := none)
    (onPointerDown : Option E := none) (onPointerMove : Option E := none)
    (onPointerUp : Option E := none) (label : String := "") (attrs : Attrs := {})
    (slots : List (List (Child E F))) : StyledView E F :=
  let pctStr := percentString s
  let mergedAttrs : Attrs := {
    attrs with
    styleVars := mergePairs [("--lp-slider-percent", pctStr)] attrs.styleVars
    nodeRef := attrs.nodeRef.orElse fun _ => s.trackRef
  }
  containerEl .div mergedAttrs
    { orientation := some s.orientation
      disabled := some s.disabled
      dataState := some (if s.dragging then "dragging" else "idle")
      label := if label.isEmpty then none else some label }
    (optBinding .keyDown onKeyDown ++ optBinding .pointerDown onPointerDown ++
     optBinding .pointerMove onPointerMove ++ optBinding .pointerUp onPointerUp)
    (!s.disabled) slots

def thumb {E F : Type} (s : SliderState) (label : String := "") (attrs : Attrs := {}) :
    StyledView E F :=
  let pctStr := percentString s
  let mergedAttrs : Attrs := {
    attrs with
    styleVars := mergePairs [("--lp-slider-percent", pctStr)] attrs.styleVars
  }
  containerEl .span mergedAttrs
    { role := some .slider
      tabIndex := some (if s.disabled then -1 else 0)
      orientation := some s.orientation
      valueMin := some s.min
      valueMax := some s.max
      valueNow := some (currentValue s)
      valueText := some pctStr
      disabled := some s.disabled
      label := if label.isEmpty then none else some label }
    [] (!s.disabled) []

end Slider

def SliderState.currentValue := Slider.currentValue
def SliderState.percent := Slider.percent
def SliderState.percentBps := Slider.percentBps
def SliderState.percentString := Slider.percentString

end LakeportPrimitives
