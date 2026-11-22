import LakeportRouter
/-!
# `Routes` — Typed Gallery Routes & Kernel-Verified `LawfulUrlCodec`

Covers all 14 sections of the Lakeport CSS Conformance Gallery with a proved bidirectional
`UrlCodec` (`LawfulUrlCodec routeCodec`, zero `sorry`) and compact integer event tags (`code` /
`ofCode`, `ofCode_code`). Pure `Init` + `LakeportRouter` only.
-/
namespace Routes
open LakeportRouter

inductive GalleryRoute where
  | overview
  | cascade
  | mathUnits
  | flexbox
  | grid
  | boxAspect
  | positionZ
  | typography
  | pseudoDecor
  | motion
  | controls
  | canaries
  | interactions
  | effects
  deriving DecidableEq, Inhabited

namespace GalleryRoute

def all : List GalleryRoute := [
  .overview, .cascade, .mathUnits, .flexbox, .grid, .boxAspect,
  .positionZ, .typography, .pseudoDecor, .motion, .controls, .canaries, .interactions, .effects
]

def code : GalleryRoute → Nat
  | .overview => 0
  | .cascade => 1
  | .mathUnits => 2
  | .flexbox => 3
  | .grid => 4
  | .boxAspect => 5
  | .positionZ => 6
  | .typography => 7
  | .pseudoDecor => 8
  | .motion => 9
  | .controls => 10
  | .canaries => 11
  | .effects => 12
  | .interactions => 13

def ofCode : Nat → Option GalleryRoute
  | 0 => some .overview
  | 1 => some .cascade
  | 2 => some .mathUnits
  | 3 => some .flexbox
  | 4 => some .grid
  | 5 => some .boxAspect
  | 6 => some .positionZ
  | 7 => some .typography
  | 8 => some .pseudoDecor
  | 9 => some .motion
  | 10 => some .controls
  | 11 => some .canaries
  | 12 => some .effects
  | 13 => some .interactions
  | _ => none

theorem ofCode_code (r : GalleryRoute) : ofCode r.code = some r := by
  cases r <;> rfl

def slug : GalleryRoute → String
  | .overview => "overview"
  | .cascade => "cascade"
  | .mathUnits => "math"
  | .flexbox => "flexbox"
  | .grid => "grid"
  | .boxAspect => "box"
  | .positionZ => "position"
  | .typography => "typography"
  | .pseudoDecor => "pseudo"
  | .motion => "motion"
  | .controls => "controls"
  | .canaries => "canaries"
  | .interactions => "interactions"
  | .effects => "effects"

def label : GalleryRoute → String
  | .overview => "Overview"
  | .cascade => "Cascade & Spec"
  | .mathUnits => "Math & Units"
  | .flexbox => "Flexbox"
  | .grid => "CSS Grid"
  | .boxAspect => "Box & Aspect"
  | .positionZ => "Position & Z"
  | .typography => "Ahem Typography"
  | .pseudoDecor => "Pseudo & Decor"
  | .motion => "Motion & FLIP"
  | .controls => "Controls"
  | .canaries => "Reftest Canaries"
  | .interactions => "Interactions Lab"
  | .effects => "Effects Lab"

def subtitle : GalleryRoute → String
  | .overview => "1,040-case CSS Layout & Cascade Conformance suite across 6 Native & Web targets, live W3C canaries, and multi-engine status"
  | .cascade => "@layer precedence, !important inversion, custom property inheritance, and W3C (a,b,c) specificity"
  | .mathUnits => "calc(), min(), max(), and clamp() across px, rem, em, %, vw, and vh"
  | .flexbox => "Flex row/column directions, proportional grow, weighted shrink * basis, wrap, gap, and auto margins"
  | .grid => "Fixed/fr/minmax/repeat tracks, 1 / -1 & span N placement, and grid-auto-flow: row dense"
  | .boxAspect => "border-box vs content-box geometry, aspect-ratio 1/1 · 16/9 · 4/3, and min/max clamping"
  | .positionZ => "relative offsets, absolute 4-edge inset pinning, fixed overlays, and z-index stacking"
  | .typography => "Deterministic 1000-upem Ahem font metrics, half-leading line-height, tracking, and multi-line wrap"
  | .pseudoDecor => "::before / ::after generated boxes, linear & radial gradients, multi-shadow, and border-radius"
  | .motion => "Keyed FLIP choreography, 2D CSS transforms, and @keyframes loops"
  | .controls => "appearance: none <button>, <input>, and <textarea> cross-platform box parity"
  | .canaries => "16 W3C red-occlusion (#ff0000 under #16a34a) live reftest canaries — any visible red pixel is a layout failure"
  | .interactions => "Pointer drag-and-drop lanes, a proved 1,000-row × 44px virtualized table, crisp vector icons, and live @keyframes"
  | .effects => "Typed LakeportEffects persistence (KV), benchmark timer, clipboard export, haptics, and HTTP probe"

end GalleryRoute

def routeCodec : UrlCodec GalleryRoute where
  toSegments r := [r.slug]
  ofSegments
    | ["overview"] => some .overview
    | ["cascade"] => some .cascade
    | ["math"] => some .mathUnits
    | ["math-units"] => some .mathUnits
    | ["flexbox"] => some .flexbox
    | ["grid"] => some .grid
    | ["box"] => some .boxAspect
    | ["box-aspect"] => some .boxAspect
    | ["position"] => some .positionZ
    | ["position-z"] => some .positionZ
    | ["typography"] => some .typography
    | ["pseudo"] => some .pseudoDecor
    | ["pseudo-decor"] => some .pseudoDecor
    | ["motion"] => some .motion
    | ["controls"] => some .controls
    | ["canaries"] => some .canaries
    | ["interactions"] => some .interactions
    | ["effects"] => some .effects
    | _ => none

instance : LawfulUrlCodec routeCodec where
  ofSegments_toSegments := by
    intro r
    cases r <;> rfl

def roundTripVerified (r : GalleryRoute) : Bool :=
  routeCodec.ofSegments (routeCodec.toSegments r) == some r

theorem roundTripVerified_eq_true (r : GalleryRoute) : roundTripVerified r = true := by
  cases r <;> rfl

def classifyRoute : GalleryRoute → Presentation
  | _ => .tab

def stripQueryAndHashChars : List Char → List Char
  | [] => []
  | '?' :: _ => []
  | '#' :: _ => []
  | c :: cs => c :: stripQueryAndHashChars cs

def isRootUrl (url : String) : Bool :=
  let base := String.ofList (stripQueryAndHashChars url.toList)
  base == "" || base == "/" || base == "/index.html" || base == "lakeport://" || base == "lakeport:///"

def parseLocation (url : String) : Option (Location GalleryRoute) :=
  match routeCodec.parseUrl url with
  | some location => some location
  | none => if isRootUrl (stripHashRoute url) then
      some ⟨.overview, (urlSuffixes url).1, (urlSuffixes url).2⟩ else none

/-- Application domain handling explicitly projects the typed route. -/
def parseGalleryUrl (url : String) : Option GalleryRoute :=
  (parseLocation url).map (·.route)

/-! ## Static (SSG) Route Inventory

Every `[lakeport.web].ssgRoutes` entry in `lakefile.toml`, paired with the route it must parse to.
`ssgPaths_parse` checks the full URL parser (`parseGalleryUrl`) on every path in the kernel. -/

def ssgPaths : List (String × GalleryRoute) := [
  ("/", .overview), ("/overview", .overview), ("/cascade", .cascade), ("/math", .mathUnits),
  ("/flexbox", .flexbox), ("/grid", .grid), ("/box", .boxAspect), ("/position", .positionZ),
  ("/typography", .typography), ("/pseudo", .pseudoDecor), ("/motion", .motion),
  ("/controls", .controls), ("/canaries", .canaries), ("/interactions", .interactions),
  ("/effects", .effects)
]

def ssgPathsAllParse : Bool :=
  ssgPaths.all fun (p, r) => parseGalleryUrl p == some r

theorem ssgPaths_parse : ssgPathsAllParse = true := by decide

/-- Every route has a static path (the inventory is exhaustive). -/
def ssgPathsCoverAll : Bool :=
  GalleryRoute.all.all fun r => ssgPaths.any fun (_, r2) => r2 == r

theorem ssgPaths_cover : ssgPathsCoverAll = true := by decide

def navigateGalleryRoute (s : RouterState GalleryRoute) (r : GalleryRoute) : RouterState GalleryRoute :=
  s.switchTab r

end Routes
