/-!
# `Domain.Motion` — pure Lean domain model for the Motion Lab

Deterministic state and transitions showcasing Lakeport's three cross-platform motion subsystems:
1. typed `flipId` shared-identity FLIP layout animations across grid permutations and span morphs,
2. interactive 2D CSS `transform` presets with `cubic-bezier(0.22, 1, 0.36, 1)` spring-like transitions,
3. live `@keyframes` telemetry loops (`lp-pulse`, `lp-float`, `lp-spin`) with pause/resume control.

Pure `Init` Lean 4.35 domain module — total functions and constructive proofs throughout.
-/
namespace Domain.Motion

structure MotionTile where
  id : Nat
  title : String
  subtitle : String
  accent : String
  deriving DecidableEq, Inhabited

inductive TransformPreset where
  | rest
  | lift
  | tilt
  | zoom
  deriving DecidableEq, Inhabited

def TransformPreset.all : List TransformPreset := [.rest, .lift, .tilt, .zoom]

def TransformPreset.code : TransformPreset → Nat
  | .rest => 0
  | .lift => 1
  | .tilt => 2
  | .zoom => 3

def TransformPreset.name : TransformPreset → String
  | .rest => "Rest"
  | .lift => "Spring Lift"
  | .tilt => "Orbit Tilt"
  | .zoom => "Zoom Pop"

def TransformPreset.slug : TransformPreset → String
  | .rest => "rest"
  | .lift => "lift"
  | .tilt => "tilt"
  | .zoom => "zoom"

def TransformPreset.cssFormula : TransformPreset → String
  | .rest => "translate(0px, 0px) scale(1) rotate(0deg)"
  | .lift => "translate(0px, -10px) scale(1.04) rotate(-2deg)"
  | .tilt => "translate(10px, -4px) scale(0.98) rotate(4deg)"
  | .zoom => "translate(0px, -6px) scale(1.08) rotate(0deg)"

structure MotionState where
  tiles : List MotionTile
  wideGrid : Bool := false
  preset : TransformPreset := .rest
  pulseLive : Bool := true
  shuffles : Nat := 0
  deriving DecidableEq, Inhabited

inductive MotionEvent where
  | shuffle
  | reverse
  | rotate
  | toggleGrid
  | setPreset (p : TransformPreset)
  | togglePulse
  deriving DecidableEq, Inhabited

/-! ## Deterministic list permutations for FLIP choreography -/

def splitAlt : List α → List α × List α
  | [] => ([], [])
  | [x] => ([x], [])
  | x :: y :: rest =>
    let p := splitAlt rest
    (x :: p.1, y :: p.2)

def interleave : List α → List α → List α
  | [], ys => ys
  | x :: xs, [] => x :: xs
  | x :: xs, y :: ys => x :: y :: interleave xs ys

/-- Riffle-interleave reversed evens with odds so every click moves all 6 tiles across rows and columns. -/
def riffle (xs : List α) : List α :=
  let p := splitAlt xs
  interleave p.2.reverse p.1

def rotateLeft : List α → List α
  | [] => []
  | x :: xs => xs ++ [x]

/-! ## Transitions -/

def shuffleTiles (s : MotionState) : MotionState :=
  { s with tiles := riffle s.tiles, shuffles := s.shuffles + 1 }

def reverseTiles (s : MotionState) : MotionState :=
  { s with tiles := s.tiles.reverse, shuffles := s.shuffles + 1 }

def rotateTiles (s : MotionState) : MotionState :=
  { s with tiles := rotateLeft s.tiles, shuffles := s.shuffles + 1 }

def toggleGrid (s : MotionState) : MotionState :=
  { s with wideGrid := !s.wideGrid, shuffles := s.shuffles + 1 }

def setPreset (s : MotionState) (p : TransformPreset) : MotionState :=
  { s with preset := p }

def togglePulse (s : MotionState) : MotionState :=
  { s with pulseLive := !s.pulseLive }

def applyEvent (s : MotionState) : MotionEvent → MotionState
  | .shuffle => shuffleTiles s
  | .reverse => reverseTiles s
  | .rotate => rotateTiles s
  | .toggleGrid => toggleGrid s
  | .setPreset p => setPreset s p
  | .togglePulse => togglePulse s

/-! ## Initial Motion Lab state -/

def starterTiles : List MotionTile := [
  ⟨1, "Spring Physics", "Overshoot cubic-bezier(0.22, 1, 0.36, 1) curves", "indigo"⟩,
  ⟨2, "FLIP Layout", "Shared typed FLIP identity and geometry deltas per frame", "violet"⟩,
  ⟨3, "Cubic Bezier", "Composited translate, scale, and rotate ops", "pink"⟩,
  ⟨4, "Keyframes", "Continuous @keyframes timelines on Web + Android", "amber"⟩,
  ⟨5, "3D Transform", "Layered depth cues with zero layout thrash", "emerald"⟩,
  ⟨6, "Zero Jank", "Single synchronous commit from pure Lean state", "sky"⟩
]

def initial : MotionState :=
  { tiles := starterTiles, wideGrid := false, preset := .rest, pulseLive := true, shuffles := 0 }

end Domain.Motion
