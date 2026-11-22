import LakeportPrimitives.Core

/-!
# `LakeportPrimitives.Display` — `Progress`, `Separator`, `Avatar`, and `ScrollArea` Primitives

Headless display & layout primitives:
- `Progress`: determinate (`some value`) & indeterminate (`none`) progress bar with exact
  fractional percentage formatting (`clampPercentBps`, `percentString`, e.g., `"37.5%"`)
  clamped to `[0, 100]` and first-class `role := .progressbar`
- `Separator`: semantic core `<hr>` (`LakeportStyle.hr`) with `role := .none` (decorative)
  or `role := .separator`
- `Avatar`: explicit image loading lifecycle (`idle | loading | loaded | error`) with automatic fallback
- `ScrollArea`: viewport + scrollbar thumb geometry calculation (`thumbRatio`, `thumbOffsetPercent`)
-/

namespace LakeportPrimitives

open LakeportStyle ViewApi

/-! ## Progress -/

namespace Progress

/-- Integer percentage `[0, 100]` (clamped). -/
def clampPercent (value : Option Nat) (maxVal : Nat := 100) : Option Nat :=
  value.map fun v =>
    if maxVal == 0 then 100
    else min 100 ((v * 100) / maxVal)

/-- Exact percentage in basis points `[0, 10000]` (`0.01%` precision, rounded to nearest bp and clamped). -/
def clampPercentBps (value : Option Nat) (maxVal : Nat := 100) : Option Nat :=
  value.map fun v =>
    if maxVal == 0 then 10000
    else min 10000 ((v * 10000 + maxVal / 2) / maxVal)

/-- Formatted exact fractional percentage string (e.g., `some "37.5%"` for `375 / 1000`),
    or `none` when indeterminate (`value = none`). -/
def percentString (value : Option Nat) (maxVal : Nat := 100) : Option String :=
  (clampPercentBps value maxVal).map formatPercentBps

def dataState (value : Option Nat) (maxVal : Nat := 100) : String :=
  match value with
  | none => "indeterminate"
  | some v => if v >= maxVal && maxVal > 0 then "complete" else "loading"

def root {E F : Type} (value : Option Nat) (maxVal : Nat := 100) (label : String := "")
    (attrs : Attrs := {}) (slots : List (List (Child E F))) : StyledView E F :=
  let pctVars : List (String × String) :=
    match percentString value maxVal with
    | some pctStr => [("--lp-progress-percent", pctStr), ("--lp-progress-value", pctStr)]
    | none => [("--lp-progress-value", "indeterminate")]
  let mergedAttrs : Attrs := {
    attrs with
    styleVars := mergePairs pctVars attrs.styleVars
  }
  containerEl .div mergedAttrs
    { role := some .progressbar
      valueMin := some 0
      valueMax := some (Int.ofNat maxVal)
      valueNow := value.map fun v => Int.ofNat (min v maxVal)
      valueText := percentString value maxVal
      dataState := some (dataState value maxVal)
      label := if label.isEmpty then none else some label }
    [] true slots

def indicator {E F : Type} (value : Option Nat) (maxVal : Nat := 100) (attrs : Attrs := {}) :
    StyledView E F :=
  let pctVars : List (String × String) :=
    match percentString value maxVal with
    | some pctStr => [("--lp-progress-percent", pctStr), ("--lp-progress-value", pctStr)]
    | none => [("--lp-progress-value", "indeterminate")]
  let mergedAttrs : Attrs := {
    attrs with
    styleVars := mergePairs pctVars attrs.styleVars
  }
  containerEl .div mergedAttrs
    { dataState := some (dataState value maxVal) }
    [] true []

end Progress

/-! ## Separator -/

namespace Separator

/-- Semantic `<hr>` element (`LakeportStyle.hr`) with `role := .none` when decorative
    or `role := .separator` + `orientation` when semantic. -/
def root {E F : Type} (orientation : Orientation := .horizontal) (decorative : Bool := true)
    (attrs : Attrs := {}) : StyledView E F :=
  hrEl attrs
    { role := some (if decorative then .none else .separator)
      orientation := if decorative then none else some orientation
      dataState := none }

end Separator

/-! ## Avatar -/

inductive AvatarLoadStatus where
  | idle
  | loading
  | loaded
  | error
  deriving Repr, DecidableEq, Inhabited

namespace Avatar

def showImage : AvatarLoadStatus → Bool
  | .loaded => true
  | _ => false

def showFallback : AvatarLoadStatus → Bool
  | .loaded => false
  | _ => true

def root {E F : Type} (attrs : Attrs := {}) (slots : List (List (Child E F))) : StyledView E F :=
  containerEl .span attrs {} [] true slots

def image {E F : Type} (src : String) (alt : String := "") (status : AvatarLoadStatus := .loaded)
    (attrs : Attrs := {}) : Option (StyledView E F) :=
  if showImage status && !src.isEmpty then
    some (LakeportStyle.img src attrs alt .cover)
  else
    none

def fallback {E F : Type} (status : AvatarLoadStatus := .idle) (attrs : Attrs := {})
    (slots : List (List (Child E F))) : Option (StyledView E F) :=
  if showFallback status then
    some (containerEl .span attrs {} [] true slots)
  else
    none

end Avatar

/-! ## ScrollArea -/

inductive ScrollAreaType where
  | auto
  | always
  | scroll
  | hover
  deriving Repr, DecidableEq, Inhabited

structure ScrollMetrics where
  viewportSize : Nat
  contentSize : Nat
  scrollOffset : Nat
  deriving Repr, DecidableEq, Inhabited

structure ScrollbarGeometry where
  visible : Bool
  thumbPercent : Nat
  offsetPercent : Nat
  deriving Repr, DecidableEq, Inhabited

namespace ScrollArea

/-- Compute scrollbar visibility, thumb length %, and thumb offset % from pure Nat metrics. -/
def computeGeometry (m : ScrollMetrics) (minThumbPercent : Nat := 12) : ScrollbarGeometry :=
  if m.contentSize <= m.viewportSize || m.contentSize == 0 then
    { visible := false, thumbPercent := 100, offsetPercent := 0 }
  else
    let rawThumb := (m.viewportSize * 100) / m.contentSize
    let thumb := min 100 (max minThumbPercent rawThumb)
    let maxScroll := m.contentSize - m.viewportSize
    let clampedOffset := min m.scrollOffset maxScroll
    let trackRemaining := 100 - thumb
    let offset := if maxScroll == 0 then 0 else (clampedOffset * trackRemaining) / maxScroll
    { visible := true, thumbPercent := thumb, offsetPercent := offset }

def root {E F : Type} (kind : ScrollAreaType := .hover) (attrs : Attrs := {})
    (slots : List (List (Child E F))) : StyledView E F :=
  let kindStr := match kind with
    | .auto => "auto" | .always => "always" | .scroll => "scroll" | .hover => "hover"
  let mergedAttrs : Attrs := {
    attrs with
    dataAttrs := mergePairs [("scroll-type", kindStr)] attrs.dataAttrs
  }
  containerEl .div mergedAttrs {} [] true slots

def viewport {E F : Type} (onScroll : Option E := none) (attrs : Attrs := {})
    (slots : List (List (Child E F))) : StyledView E F :=
  containerEl .div attrs {} (optBinding .scroll onScroll) true slots

end ScrollArea

end LakeportPrimitives
