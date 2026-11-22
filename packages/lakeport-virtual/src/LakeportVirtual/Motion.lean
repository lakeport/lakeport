import LakeportStyle.StyledView
import LakeportEffects.Plugin
import LakeportVirtual.Json
/-!
# `LakeportVirtual.Motion` — Declarative 120Hz UI-Thread Gesture & Spring Graph API

Inspired by Reanimated / SwiftUI springs without per-frame Lean round-trips:
* Pure fixed-point milli-unit configuration (`SpringConfig`, `TimingConfig`, `InterpolationSpec`,
  `GestureBinding`, `MotionGraph`) — deterministic, NaN-free, kernel-checkable.
* The native/web UI-thread driver (`lp_gesture_spring.c` / `motion.js`) executes springs,
  timings, interpolations, and gesture tracking directly at 60/120Hz via `CADisplayLink` /
  `Choreographer` / `GdkFrameClock` / `DirectComposition` / `requestAnimationFrame`.
* Lean is notified ONLY on discrete state transitions (`DiscreteMotionEvent`: gesture start/end,
  snap threshold crossed, detent changed, sheet dismissed, swipe-back committed/cancelled,
  spring settled, long-press triggered).
-/
namespace LakeportVirtual

abbrev SharedValueId := Nat
abbrev SurfaceId     := Nat
abbrev GestureId     := Nat

/-- Declarative spring physics in fixed-point milli-units (e.g. `stiffnessMilli = 180000` => `180.0`). -/
structure SpringConfig where
  stiffnessMilli      : Nat := 180000
  dampingMilli        : Nat := 20000
  massMilli           : Nat := 1000
  initialVelocityMilli : Int := 0
  restDispMilli       : Nat := 500
  restSpeedMilli      : Nat := 500
  overshootClamping   : Bool := false
  deriving Repr, DecidableEq, Inhabited

namespace SpringConfig

def default : SpringConfig := {}

def bouncy : SpringConfig :=
  { stiffnessMilli := 260000, dampingMilli := 14000, massMilli := 1000 }

def snappy : SpringConfig :=
  { stiffnessMilli := 380000, dampingMilli := 30000, massMilli := 900 }

def gentle : SpringConfig :=
  { stiffnessMilli := 120000, dampingMilli := 18000, massMilli := 1200 }

end SpringConfig

inductive EasingKind where
  | linear
  | easeIn
  | easeOut
  | easeInOut
  | cubicBezier (x1Milli y1Milli x2Milli y2Milli : Int)
  deriving Repr, DecidableEq, Inhabited

structure TimingConfig where
  durationMs : Nat := 250
  easing     : EasingKind := .easeInOut
  deriving Repr, DecidableEq, Inhabited

structure DecayConfig where
  velocityMilli     : Int := 0
  decelerationMilli : Nat := 998
  clampMinMilli     : Option Int := none
  clampMaxMilli     : Option Int := none
  deriving Repr, DecidableEq, Inhabited

/-- Declarative animation transition attached to a `SharedValue`. -/
inductive MotionTransition where
  | immediate (targetMilli : Int)
  | withSpring (targetMilli : Int) (cfg : SpringConfig := .default)
  | withTiming (targetMilli : Int) (cfg : TimingConfig := {})
  | withDecay (cfg : DecayConfig := {})
  deriving Repr, DecidableEq

/-- Reduced-motion accessibility downgrade: snaps spring/timing transitions immediately. -/
def resolveForReducedMotion (reducedMotion : Bool) (t : MotionTransition) : MotionTransition :=
  if !reducedMotion then t
  else match t with
    | .withSpring target _ => .immediate target
    | .withTiming target _ => .immediate target
    | .withDecay _ => .immediate 0
    | .immediate target => .immediate target

theorem resolveForReducedMotion_true_is_immediate (t : MotionTransition) :
    ∃ target, resolveForReducedMotion true t = .immediate target := by
  cases t <;> simp [resolveForReducedMotion]

theorem resolveForReducedMotion_false_id (t : MotionTransition) :
    resolveForReducedMotion false t = t := by
  rfl

/-- Extrapolation policy outside an `InterpolationSpec`'s input domain. -/
inductive ExtrapolateMode where
  | clamp
  | extend
  | identity
  deriving Repr, DecidableEq, Inhabited

/-- Two-stop linear interpolation in fixed-point integer units (`inLo < inHi`). -/
structure LinearInterp where
  inLo             : Int
  inHi             : Int
  outLo            : Int
  outHi            : Int
  extrapolateLeft  : ExtrapolateMode := .clamp
  extrapolateRight : ExtrapolateMode := .clamp
  deriving Repr, DecidableEq, Inhabited

/-- Exact integer fixed-point linear interpolation with extrapolation modes (zero NaN). -/
def evalLinearInterp (spec : LinearInterp) (x : Int) : Int :=
  let dx := spec.inHi - spec.inLo
  if dx == 0 then spec.outLo
  else if x ≤ spec.inLo then
    match spec.extrapolateLeft with
    | .clamp => spec.outLo
    | .identity => x
    | .extend => spec.outLo + ((x - spec.inLo) * (spec.outHi - spec.outLo)) / dx
  else if x ≥ spec.inHi then
    match spec.extrapolateRight with
    | .clamp => spec.outHi
    | .identity => x
    | .extend => spec.outLo + ((x - spec.inLo) * (spec.outHi - spec.outLo)) / dx
  else
    spec.outLo + ((x - spec.inLo) * (spec.outHi - spec.outLo)) / dx

theorem evalLinearInterp_clamp_left (spec : LinearInterp) (x : Int)
    (hmode : spec.extrapolateLeft = .clamp) (hle : x ≤ spec.inLo) :
    evalLinearInterp spec x = spec.outLo := by
  simp [evalLinearInterp, hle, hmode]

theorem evalLinearInterp_clamp_right (spec : LinearInterp) (x : Int)
    (hdx : spec.inHi - spec.inLo ≠ 0) (hlt : spec.inLo < spec.inHi)
    (hmode : spec.extrapolateRight = .clamp) (hge : x ≥ spec.inHi) :
    evalLinearInterp spec x = spec.outHi := by
  unfold evalLinearInterp
  have h1 : (spec.inHi - spec.inLo == 0) = false := by
    simp [beq_eq_false_iff_ne, hdx]
  have h2 : ¬ (x ≤ spec.inLo) := by omega
  simp [h1, h2, hge, hmode]

/-- Visual compositor property updated on the UI thread (no Lean round-trip). -/
inductive VisualProp where
  | translateX | translateY | scale | scaleX | scaleY | rotateDeg
  | opacity | clipTop | clipRight | clipBottom | clipLeft | borderRadius | backdropOpacity
  deriving Repr, DecidableEq, Inhabited

structure VisualBinding where
  sharedValue : SharedValueId
  prop        : VisualProp
  interp      : Option LinearInterp := none
  deriving Repr, DecidableEq, Inhabited

inductive GestureKind where
  | pan | swipe | pinch | rotation | longPress | dragToDismiss | edgeSwipeBack
  deriving Repr, DecidableEq, Inhabited

inductive GestureAxis where
  | both | horizontal | vertical
  deriving Repr, DecidableEq, Inhabited

structure GestureSpec where
  id                : GestureId
  kind              : GestureKind
  axis              : GestureAxis := .both
  targetSvX         : SharedValueId := 0
  targetSvY         : SharedValueId := 0
  targetSvScale     : SharedValueId := 0
  targetSvRotation  : SharedValueId := 0
  activationSlopPx  : Nat := 6
  edgeWidthPx       : Nat := 28
  containerExtentPx : Nat := 400
  dismissThresholdPx : Nat := 160
  velocityThreshold : Nat := 500
  longPressMs       : Nat := 450
  detentsPx         : List Nat := []
  dismissible       : Bool := true
  snapSpring        : SpringConfig := .default
  deriving Repr, DecidableEq, Inhabited

/-- Discrete motion events sent from UI-thread driver back to Lean (never per-frame). -/
inductive DiscreteMotionEvent where
  | gestureStart (gestureId : GestureId)
  | gestureEnd (gestureId : GestureId) (valueMilli velocityMilli : Int)
  | snapThresholdCrossed (svId : SharedValueId) (crossed : Bool)
  | springSettled (svId : SharedValueId) (finalMilli : Int)
  | sheetDismissed (gestureId : GestureId)
  | detentChanged (gestureId : GestureId) (detentIdx : Nat) (offsetPx : Nat)
  | swipeBackCommitted (gestureId : GestureId)
  | swipeBackCancelled (gestureId : GestureId)
  | longPressTriggered (gestureId : GestureId)
  | swipeDetected (gestureId : GestureId) (direction : Int)
  deriving Repr, DecidableEq

/-- Declarative motion surface graph lowered to `NativeValue` for the host UI-thread driver. -/
structure MotionSurfaceSpec where
  surfaceId     : SurfaceId
  gestureKind   : GestureKind := .pan
  spring        : SpringConfig := .bouncy
  reducedMotion : Bool := false
  detentsPx     : List Nat := []
  dismissible   : Bool := true
  maxDragPx     : Nat := 220
  snapThresholdPx : Nat := 110
  deriving Repr, DecidableEq, Inhabited

def GestureKind.asString : GestureKind → String
  | .pan => "pan"
  | .swipe => "swipe"
  | .pinch => "pinch"
  | .rotation => "rotation"
  | .longPress => "longPress"
  | .dragToDismiss => "dragToDismiss"
  | .edgeSwipeBack => "edgeSwipeBack"

private def natListToNativeArray : List Nat → ViewApi.NativeArray
  | [] => .nil
  | n :: rest => .cons (.integer (Int.ofNat n)) (natListToNativeArray rest)

/-- Serialize `MotionSurfaceSpec` into portable typed `ViewApi.NativeValue` properties. -/
def MotionSurfaceSpec.toNativeProps (spec : MotionSurfaceSpec) : List (String × ViewApi.NativeValue) :=
  [ ("surfaceId", .integer (Int.ofNat spec.surfaceId)),
    ("gestureKind", .string spec.gestureKind.asString),
    ("stiffnessMilli", .integer (Int.ofNat spec.spring.stiffnessMilli)),
    ("dampingMilli", .integer (Int.ofNat spec.spring.dampingMilli)),
    ("massMilli", .integer (Int.ofNat spec.spring.massMilli)),
    ("reducedMotion", .boolean spec.reducedMotion),
    ("dismissible", .boolean spec.dismissible),
    ("maxDragPx", .integer (Int.ofNat spec.maxDragPx)),
    ("snapThresholdPx", .integer (Int.ofNat spec.snapThresholdPx)),
    ("detentsPx", .array (natListToNativeArray spec.detentsPx)) ]

/-- Render a UI-thread-driven 120Hz `MotionSurface` (`<native-view view="dev.lakeport.motion.surface">`)
    with graceful semantic fallback children when the native view plugin is absent. -/
def motionSurface {E F : Type}
    (spec : MotionSurfaceSpec)
    (attrs : LakeportStyle.Attrs := {})
    (children : List (List (LakeportStyle.Child E F)) := []) : LakeportStyle.StyledView E F :=
  let mergedAttrs : LakeportStyle.Attrs := {
    attrs with
    dataAttrs := attrs.dataAttrs ++ [
      ("lp-motion-surface", toString spec.surfaceId),
      ("lp-motion-gesture", spec.gestureKind.asString),
      ("lp-motion-reduced", if spec.reducedMotion then "true" else "false")
    ]
  }
  LakeportStyle.nativeView "dev.lakeport.motion.surface" mergedAttrs spec.toNativeProps children

/-! ## `LakeportEffects.Plugin` Typed Descriptors (`dev.lakeport.motion`) -/

def motionPluginId : String := "dev.lakeport.motion"

/-- Typed capabilities snapshot reported by the native/web motion driver. -/
structure MotionCapabilities where
  version                : Nat := 1
  driver                 : String
  targetHz               : Nat
  reducedMotionSupported : Bool
  sceneTransformHook     : Bool := false
  deriving Repr, DecidableEq, Inhabited

/-- Strictly parse `MotionCapabilities` from a JSON object payload. -/
def MotionCapabilities.fromJson? (raw : String) : Option MotionCapabilities := do
  let v ← Json.parse raw
  match v with
  | .obj _ =>
    let driver ← v.getString? "driver"
    let targetHz ← v.getNat? "targetHz"
    let reducedMotionSupported ← v.getBool? "reducedMotionSupported"
    let version ← match v.getField? "version" with
      | none => some 1
      | some f => f.asNat?
    let sceneTransformHook ← match v.getField? "sceneTransformHook" with
      | none => some false
      | some f => f.asBool?
    pure { version, driver, targetHz, reducedMotionSupported, sceneTransformHook }
  | _ => none

/-- Strictly parse `setReducedMotion.v1` response (`{"ok": bool, "reducedMotion": bool}`).
    Returns `none` if malformed JSON, non-object, missing acknowledgement, or `"ok": false`. -/
def decodeSetReducedMotionResp (raw : String) : Option Bool := do
  let v ← Json.parse raw
  match v with
  | .obj _ =>
    let ack ← match v.getBool? "ok" with
      | some b => some b
      | none => v.getBool? "applied"
    if !ack then none
    else
      match v.getBool? "reducedMotion" with
      | some rm => some rm
      | none => some true
  | _ => none

private def parseNaturalId (v : Json.Value) (keys : List String) : Option Nat :=
  keys.findSome? fun k =>
    match v.getField? k with
    | some (.num n) => if n.intVal ≥ 0 then some n.intVal.toNat else none
    | some (.str s) =>
      -- Handle web SharedValue ids like "s1:x" or plain numeric strings "42"
      let digits := s.toList.dropWhile (fun c => !('0'.toNat ≤ c.toNat && c.toNat ≤ '9'.toNat))
        |>.takeWhile (fun c => '0'.toNat ≤ c.toNat && c.toNat ≤ '9'.toNat)
      if digits.isEmpty then none
      else some (digits.foldl (fun acc c => acc * 10 + (c.toNat - '0'.toNat)) 0)
    | _ => none

private def parseMilliField (v : Json.Value) (milliKey floatKey : String) (defaultVal : Int := 0) : Option Int :=
  match v.getField? milliKey with
  | some f => f.asInt?
  | none =>
    match v.getField? floatKey with
    | some f => f.asMilli?
    | none => some defaultVal

/-- Strictly parse a `DiscreteMotionEvent` JSON payload emitted by the C or Web motion driver. -/
def DiscreteMotionEvent.fromJson? (raw : String) : Option DiscreteMotionEvent := do
  let v ← Json.parse raw
  match v with
  | .obj _ =>
    let evType ← v.getString? "type"
    let id ← parseNaturalId v ["gestureId", "surfaceId", "sourceId", "svId"]
    match evType with
    | "gestureStart" => some (.gestureStart id)
    | "gestureEnd" =>
      let valM ← parseMilliField v "valueMilli" "value" 0
      let velM ← parseMilliField v "velocityMilli" "velocity" 0
      some (.gestureEnd id valM velM)
    | "snapThresholdCrossed" =>
      let crossed ← v.getBool? "crossed"
      some (.snapThresholdCrossed id crossed)
    | "springSettled" =>
      let finalM ← parseMilliField v "finalMilli" "value" 0
      some (.springSettled id finalM)
    | "sheetDismissed" => some (.sheetDismissed id)
    | "detentChanged" =>
      let detentIdx ← v.getNat? "detentIdx"
      let offsetPx ← match v.getNat? "offsetPx" with
        | some n => some n
        | none =>
          match v.getNat? "value" with
          | some n => some n
          | none => some 0
      some (.detentChanged id detentIdx offsetPx)
    | "swipeBackCommitted" => some (.swipeBackCommitted id)
    | "swipeBackCancelled" => some (.swipeBackCancelled id)
    | "longPressTriggered" => some (.longPressTriggered id)
    | "swipeDetected" =>
      let direction ← v.getInt? "direction"
      some (.swipeDetected id direction)
    | _ => none
  | _ => none

/-- Query host motion driver capabilities (refresh rate, driver name, reduced-motion support). -/
def motionCapabilitiesMethod : LakeportEffects.PluginMethod Unit MotionCapabilities where
  pluginId := motionPluginId
  method := "capabilities.v1"
  encodeReq := fun () => "{}"
  decodeResp := MotionCapabilities.fromJson?

/-- Synchronize reduced-motion accessibility setting to the UI-thread C/Web driver. -/
def motionSetReducedMotionMethod : LakeportEffects.PluginMethod Bool Bool where
  pluginId := motionPluginId
  method := "setReducedMotion.v1"
  encodeReq := fun b => if b then "{\"reducedMotion\":true}" else "{\"reducedMotion\":false}"
  decodeResp := decodeSetReducedMotionResp

/-- Subscribe to discrete motion transitions emitted by the UI-thread driver. -/
def motionEventsStream : LakeportEffects.PluginStream Unit DiscreteMotionEvent where
  pluginId := motionPluginId
  event := "events.v1"
  encodeCfg := fun () => "{}"
  decodeEvent := DiscreteMotionEvent.fromJson?

end LakeportVirtual
