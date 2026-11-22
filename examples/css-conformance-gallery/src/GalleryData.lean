import LakeportRouter
import LakeportEffects
import Routes
import Domain.Interactions
/-!
# `GalleryData` — Pure Catalog Metadata, Interactive Controls, & `LakeportEffects` State

Pure `Init` + `LakeportRouter` + `LakeportEffects` + `Routes` + `Domain.Interactions` only.
Zero `Float`, zero `Std.*` / `Lean.*` / `Lake.*` imports, zero `sorry`.
-/
namespace GalleryData
open LakeportRouter LakeportEffects Routes Domain

/-! ## Category Catalog Metadata (556-Case Measured Baseline Catalog) -/

structure CategoryInfo where
  idx : Nat
  id : String
  title : String
  minRequired : Nat
  caseCount : Nat
  route : GalleryRoute
  highlights : String
  sampleRule : String

def categories : List CategoryInfo := [
  { idx := 1
    id := "01-cascade-layers"
    title := "Cascade Layers & !important"
    minRequired := 45
    caseCount := 48
    route := .cascade
    highlights := "@layer ordering, nested sublayers, unlayered > layered normal, !important layer inversion"
    sampleRule := "@layer reset, tokens, base, components, utilities;" },
  { idx := 2
    id := "02-custom-vars"
    title := "Custom Properties & var()"
    minRequired := 40
    caseCount := 42
    route := .cascade
    highlights := "--* inheritance, nested fallbacks var(--a, var(--b, 24px)), inline styleVars, cycle rejection"
    sampleRule := "width: var(--card-w, var(--fallback-w, 220px));" },
  { idx := 3
    id := "03-specificity-selectors"
    title := "W3C Specificity & Selectors"
    minRequired := 45
    caseCount := 48
    route := .cascade
    highlights := "(a,b,c) specificity, :hover/:focus/:active/:disabled, [data-*] attrs, > vs descendant"
    sampleRule := "div.card[data-featured=\"true\"]:hover { border-color: var(--color-primary); }" },
  { idx := 4
    id := "04-css-math-units"
    title := "CSS Math & Viewport Units"
    minRequired := 50
    caseCount := 54
    route := .mathUnits
    highlights := "calc(), min(), max(), clamp() combining px, rem, em, %, vw, and vh"
    sampleRule := "width: clamp(140px, calc(40% + 2rem), 320px);" },
  { idx := 5
    id := "05-flexbox"
    title := "Flexbox Layout Engine"
    minRequired := 65
    caseCount := 68
    route := .flexbox
    highlights := "row/col/reverse, flex-grow, weighted shrink * basis, wrap, gap, 6 justify modes, margin: auto"
    sampleRule := "flex: 0 2 240px; min-width: 0; margin-left: auto;" },
  { idx := 6
    id := "06-grid"
    title := "CSS Grid Track & Placement"
    minRequired := 65
    caseCount := 68
    route := .grid
    highlights := "px/rem/%/fr tracks, minmax(), repeat(), span N & 1 / -1, grid-auto-flow: row dense"
    sampleRule := "grid-template-columns: repeat(3, minmax(0, 1fr)); grid-auto-flow: row dense;" },
  { idx := 7
    id := "07-box-aspect"
    title := "Box Sizing & Aspect Ratio"
    minRequired := 45
    caseCount := 48
    route := .boxAspect
    highlights := "border-box vs content-box, aspect-ratio 1/1 · 16/9 · 4/3, min/max clamping, overflow: hidden"
    sampleRule := "box-sizing: border-box; aspect-ratio: 16 / 9; max-height: 180px;" },
  { idx := 8
    id := "08-position-zindex"
    title := "Positioning & Z-Index"
    minRequired := 40
    caseCount := 42
    route := .positionZ
    highlights := "relative offsets, absolute 4-edge inset pinning, fixed viewport overlays, z-index order"
    sampleRule := "position: absolute; top: 12px; right: 16px; bottom: 12px; left: 16px; z-index: 10;" },
  { idx := 9
    id := "09-typography-ahem"
    title := "Deterministic Ahem Typography"
    minRequired := 40
    caseCount := 42
    route := .typography
    highlights := "1000-upem Ahem 1em square glyphs, half-leading line-height, letter-spacing, multi-line wrap"
    sampleRule := "font-family: Ahem; font-size: 20px; line-height: 1.25; letter-spacing: 2px;" },
  { idx := 10
    id := "10-pseudo-visuals"
    title := "Pseudo-Elements & Surfaces"
    minRequired := 35
    caseCount := 36
    route := .pseudoDecor
    highlights := "::before / ::after generated boxes, linear & radial gradients, multi-layer box-shadow, radii"
    sampleRule := ".card::before { content: \"\"; width: 4px; background: linear-gradient(135deg, #4f46e5, #ec4899); }" },
  { idx := 11
    id := "11-media-responsive"
    title := "Responsive @media & Color Scheme"
    minRequired := 30
    caseCount := 32
    route := .overview
    highlights := "min-width, max-width, Level 4 (width >= 768px), prefers-color-scheme across 375/768/1280"
    sampleRule := "@media (width >= 768px) and (prefers-color-scheme: dark) { ... }" },
  { idx := 12
    id := "12-controls-reftests"
    title := "Controls & W3C Reftests"
    minRequired := 25
    caseCount := 28
    route := .controls
    highlights := "appearance: none <button>/<input>/<textarea> parity + 28 subject==reference 0.0px reftests"
    sampleRule := "appearance: none; -webkit-appearance: none; box-sizing: border-box;" }
]

def sumCases : List CategoryInfo → Nat
  | [] => 0
  | c :: cs => c.caseCount + sumCases cs

def totalCaseCount : Nat := sumCases categories

theorem totalCaseCount_eq : totalCaseCount = 556 := by decide
theorem totalCaseCount_ge_525 : totalCaseCount ≥ 525 := by decide

/-! ## Suite Size & Target Inventory

`suiteCaseCount` is the size of the expanded oracle suite (`oracle/`), stated as a suite size only:
which engines pass it is decided by the oracle conformance report, never by this badge text.
The per-category catalog above remains the 556-case measured baseline. -/

def suiteCaseCount : Nat := 1040
def suiteCaseLabel : String := "1,040"

theorem baseline_le_suite : totalCaseCount ≤ suiteCaseCount := by decide

def nativeWebTargets : List String := ["Web", "Android", "iOS", "macOS", "Linux", "Windows"]

def targetCount : Nat := nativeWebTargets.length

theorem targetCount_eq : targetCount = 6 := by decide

def targetListLabel : String := ", ".intercalate nativeWebTargets

/-- Live W3C red-occlusion canaries mounted by `Views.ReftestCanaries`. -/
def canaryCount : Nat := 16

/-! ## Interactive Option Enums & Kernel Round-Trip Proofs -/

inductive ThemePref where
  | system | light | dark
  deriving DecidableEq, Inhabited

namespace ThemePref
def code : ThemePref → Nat | .system => 0 | .light => 1 | .dark => 2
def ofCode : Nat → Option ThemePref | 0 => some .system | 1 => some .light | 2 => some .dark | _ => none
theorem ofCode_code (t : ThemePref) : ofCode t.code = some t := by cases t <;> rfl
def attrVal : ThemePref → Option String | .system => none | .light => some "light" | .dark => some "dark"
def label : ThemePref → String | .system => "Auto Theme" | .light => "Light" | .dark => "Dark"
def next : ThemePref → ThemePref | .system => .dark | .dark => .light | .light => .system
end ThemePref

inductive FlexJustify where
  | flexStart | center | flexEnd | spaceBetween | spaceAround | spaceEvenly
  deriving DecidableEq, Inhabited

namespace FlexJustify
def all : List FlexJustify := [.flexStart, .center, .flexEnd, .spaceBetween, .spaceAround, .spaceEvenly]
def code : FlexJustify → Nat
  | .flexStart => 0 | .center => 1 | .flexEnd => 2
  | .spaceBetween => 3 | .spaceAround => 4 | .spaceEvenly => 5
def ofCode : Nat → Option FlexJustify
  | 0 => some .flexStart | 1 => some .center | 2 => some .flexEnd
  | 3 => some .spaceBetween | 4 => some .spaceAround | 5 => some .spaceEvenly | _ => none
theorem ofCode_code (j : FlexJustify) : ofCode j.code = some j := by cases j <;> rfl
def cssName : FlexJustify → String
  | .flexStart => "flex-start" | .center => "center" | .flexEnd => "flex-end"
  | .spaceBetween => "space-between" | .spaceAround => "space-around" | .spaceEvenly => "space-evenly"
end FlexJustify

inductive GridFlowMode where
  | row | dense | fullSpan
  deriving DecidableEq, Inhabited

namespace GridFlowMode
def all : List GridFlowMode := [.row, .dense, .fullSpan]
def code : GridFlowMode → Nat | .row => 0 | .dense => 1 | .fullSpan => 2
def ofCode : Nat → Option GridFlowMode | 0 => some .row | 1 => some .dense | 2 => some .fullSpan | _ => none
theorem ofCode_code (g : GridFlowMode) : ofCode g.code = some g := by cases g <;> rfl
def slug : GridFlowMode → String | .row => "row" | .dense => "dense" | .fullSpan => "full-span"
def label : GridFlowMode → String | .row => "auto-flow: row" | .dense => "auto-flow: row dense" | .fullSpan => "Banner 1 / -1 + span 2"
end GridFlowMode

inductive AspectPreset where
  | widescreen | classic | square
  deriving DecidableEq, Inhabited

namespace AspectPreset
def all : List AspectPreset := [.widescreen, .classic, .square]
def code : AspectPreset → Nat | .widescreen => 0 | .classic => 1 | .square => 2
def ofCode : Nat → Option AspectPreset | 0 => some .widescreen | 1 => some .classic | 2 => some .square | _ => none
theorem ofCode_code (a : AspectPreset) : ofCode a.code = some a := by cases a <;> rfl
def slug : AspectPreset → String | .widescreen => "16-9" | .classic => "4-3" | .square => "1-1"
def label : AspectPreset → String | .widescreen => "16 / 9" | .classic => "4 / 3" | .square => "1 / 1"
end AspectPreset

inductive TransformMode where
  | neutral | lift | tilt | zoom
  deriving DecidableEq, Inhabited

namespace TransformMode
def all : List TransformMode := [.neutral, .lift, .tilt, .zoom]
def code : TransformMode → Nat | .neutral => 0 | .lift => 1 | .tilt => 2 | .zoom => 3
def ofCode : Nat → Option TransformMode
  | 0 => some .neutral | 1 => some .lift | 2 => some .tilt | 3 => some .zoom | _ => none
theorem ofCode_code (m : TransformMode) : ofCode m.code = some m := by cases m <;> rfl
def slug : TransformMode → String | .neutral => "neutral" | .lift => "lift" | .tilt => "tilt" | .zoom => "zoom"
def label : TransformMode → String | .neutral => "Identity" | .lift => "TranslateY(-8px)" | .tilt => "Rotate(-2deg) Scale(1.03)" | .zoom => "Scale(1.06)"
def formula : TransformMode → String
  | .neutral => "transform: translate3d(0, 0, 0) scale(1)"
  | .lift => "transform: translateY(-8px) scale(1.02)"
  | .tilt => "transform: translateY(-4px) rotate(-2deg) scale(1.03)"
  | .zoom => "transform: scale(1.06)"
end TransformMode

/-! ## Editable Fields & Events -/

inductive GalleryField where
  | search
  | controlSample
  | controlNotes
  | httpProbeUrl
  deriving DecidableEq, Inhabited

inductive GalleryEvent where
  | goTo (r : GalleryRoute)
  | toggleDrawer
  | closeDrawer
  | stepBack
  | cycleTheme
  | toggleAhemMode
  | clearSearch
  | toggleCascadeImportant
  | setMathStep (step : Nat)
  | setFlexJustify (j : FlexJustify)
  | toggleFlexDirection
  | setGridFlow (g : GridFlowMode)
  | toggleBoxSizing
  | setAspectPreset (a : AspectPreset)
  | toggleZOrder
  | setAhemFontPx (px : Nat)
  | togglePseudoGlow
  | shuffleFlipTiles
  | reverseFlipTiles
  | setTransformMode (m : TransformMode)
  | toggleKeyframes
  | toggleControlDisabled
  | resetControlTexts
  | toggleCanaryOutlines
  -- Interactions Lab
  | dndReset
  | dndAdvance (itemId : Nat)
  | vtJump (row : Nat)
  | vtPagePrev
  | vtPageNext
  -- LakeportEffects triggers
  | fxSaveSnapshot
  | fxLoadSnapshot
  | fxDeleteSnapshot
  | fxStartBenchmarkTimer
  | fxSetTimerMs (ms : Nat)
  | fxCopySummaryJson
  | fxTriggerHaptic
  | fxCycleHapticStyle
  | fxProbeHttp
  deriving DecidableEq, Inhabited

/-! ## Effects Substate & Full Application State -/

def kvStorageKey : String := "lakeport.css-gallery.snapshot.v1"

structure MotionTile where
  id : Nat
  title : String
  spec : String
  accent : String

def lookupTileMeta : Nat → MotionTile
  | 1 => { id := 1, title := "Cascade @layer", spec := "48 cases · 0.0px", accent := "indigo" }
  | 2 => { id := 2, title := "Flexbox §9.7", spec := "68 cases · 0.0px", accent := "emerald" }
  | 3 => { id := 3, title := "CSS Grid Dense", spec := "68 cases · 0.0px", accent := "sky" }
  | 4 => { id := 4, title := "Math clamp()", spec := "54 cases · 0.0px", accent := "amber" }
  | 5 => { id := 5, title := "Ahem 1000-upem", spec := "42 cases · 80x20", accent := "violet" }
  | _ => { id := 6, title := "W3C Canaries", spec := "16 pairs · red = fail", accent := "rose" }

structure EffectsState where
  idGen : EffectIdGen := EffectIdGen.init
  sentCount : Nat := 0
  ackCount : Nat := 0
  lastReq : String := "Ready — click any effect action below"
  lastResp : String := "Awaiting host acknowledgement / EffectResp (named 5)"
  kvStatus : String := "No snapshot persisted yet"
  kvLastValue : String := ""
  timerMs : Nat := 120
  timerRuns : Nat := 0
  timerInFlight : Option Nat := none
  clipboardStatus : String := "Idle"
  hapticStyle : HapticStyle := .success
  hapticCount : Nat := 0
  httpUrl : String := "/index.html"
  httpStatus : String := "Idle"

structure GalleryState where
  router : RouterState GalleryRoute := RouterState.ofRoot .overview
  theme : ThemePref := .system
  ahemMode : Bool := false
  searchQuery : String := ""
  cascadeImportant : Bool := false
  mathStep : Nat := 1
  flexJustify : FlexJustify := .spaceBetween
  flexColumn : Bool := false
  gridFlow : GridFlowMode := .dense
  contentBoxMode : Bool := false
  aspectPreset : AspectPreset := .widescreen
  zFrontSwapped : Bool := false
  ahemFontPx : Nat := 20
  pseudoGlow : Bool := true
  flipOrder : List Nat := [1, 2, 3, 4, 5, 6]
  transformMode : TransformMode := .neutral
  keyframesLive : Bool := true
  controlSample : String := "Lakeport appearance:none parity"
  controlNotes : String := "Identical border-box metrics across Web, Desktop, Android, and iOS."
  controlDisabled : Bool := false
  canaryOutlines : Bool := false
  dnd : DndState := DndState.initial
  vtStart : Nat := 0
  effects : EffectsState := {}
  commitRev : Nat := 0

def initialState : GalleryState := {}

/-! ## Pure Substring Filtering (`Init` `List Char` only) -/

def toLowerAscii (c : Char) : Char :=
  let n := c.toNat
  if 65 ≤ n && n ≤ 90 then Char.ofNat (n + 32) else c

def startsWithChars : List Char → List Char → Bool
  | [], _ => true
  | _ :: _, [] => false
  | p :: ps, s :: ss => p == s && startsWithChars ps ss

def containsChars : List Char → List Char → Bool
  | [], _ => true
  | pat, [] => pat.isEmpty
  | pat, s :: ss => startsWithChars pat (s :: ss) || containsChars pat ss

def containsSubstrCI (haystack needle : String) : Bool :=
  let n := needle.toList.map toLowerAscii
  let h := haystack.toList.map toLowerAscii
  containsChars n h

def matchesFilter (q : String) (c : CategoryInfo) : Bool :=
  if q == "" then true
  else
    containsSubstrCI c.id q ||
    containsSubstrCI c.title q ||
    containsSubstrCI c.highlights q ||
    containsSubstrCI c.sampleRule q

def visibleCategories (s : GalleryState) : List CategoryInfo :=
  categories.filter (matchesFilter s.searchQuery)

/-! ## KV Snapshot Encoding/Decoding (`route|ahem|theme|query`) -/

def encodeSnapshot (s : GalleryState) : String :=
  let rSlug := s.router.activeRoute.slug
  let ahemStr := if s.ahemMode then "1" else "0"
  let themeStr := match s.theme with | .system => "system" | .light => "light" | .dark => "dark"
  s!"{rSlug}|{ahemStr}|{themeStr}|{s.searchQuery}"

def applyDecodedSnapshot (s : GalleryState) (raw : String) : GalleryState :=
  match raw.splitOn "|" with
  | rSlug :: ahemFlag :: themeStr :: queryParts =>
    let route := (routeCodec.ofSegments [rSlug]).getD s.router.activeRoute
    let ahem := ahemFlag == "1"
    let th :=
      if themeStr == "dark" then ThemePref.dark
      else if themeStr == "light" then ThemePref.light
      else ThemePref.system
    let q := "|".intercalate queryParts
    { s with
      router := navigateGalleryRoute s.router route
      ahemMode := ahem
      theme := th
      searchQuery := q }
  | _ => s

def conformanceSummaryJson (s : GalleryState) : String :=
  "{\"schema\":\"lakeport-css-conformance-summary/1\"," ++
  s!"\"suiteCases\":{suiteCaseCount}," ++
  s!"\"baselineCatalogCases\":{totalCaseCount}," ++
  "\"categories\":12," ++
  s!"\"targets\":{targetCount}," ++
  s!"\"reftestCanaries\":{canaryCount}," ++
  "\"engineResults\":\"see oracle/conformance-report.json\"," ++
  s!"\"dndMoves\":{s.dnd.moves}," ++
  s!"\"virtualStart\":{s.vtStart}," ++
  s!"\"activeRoute\":\"{routeCodec.formatPath s.router.activeRoute}\"," ++
  s!"\"ahemMode\":{if s.ahemMode then "true" else "false"}}"

def nextHapticStyle : HapticStyle → HapticStyle
  | .light => .medium
  | .medium => .heavy
  | .heavy => .success
  | .success => .warning
  | .warning => .error
  | .error => .light

def shuffleList : List Nat → List Nat
  | a :: b :: c :: d :: e :: f :: rest => c :: a :: f :: b :: e :: d :: rest
  | xs => xs.reverse

end GalleryData
