import LakeportEffects.Plugin
import LakeportJson.Codec
/-!
# `LakeportMediaDevice.Canvas` — Cross-Platform 2D Canvas Drawing Surface

Typed Lakeport plugin + `<native-view>` contract (`dev.lakeport.media.canvas`) backed by:
- Web: HTML5 `<canvas>` (`CanvasRenderingContext2D`) + `toDataURL("image/png")`
- iOS / macOS: CoreGraphics (`CGContext` / `CGBitmapContext` in `UIView`/`NSView`) + PNG readback
- Android: `android.graphics.Canvas` + `Bitmap` in custom `View` + `Bitmap.compress(PNG)`
- Linux: GTK4 `GtkDrawingArea` + Cairo (`cairo_t` / `cairo_image_surface`) + `cairo_surface_write_to_png_stream`
- Windows: Win32 child `HWND` + Direct2D / GDI+ bitmap surface + PNG readback
-/
namespace LakeportMediaDevice.Canvas
open LakeportEffects LakeportJson

def pluginId : String := "dev.lakeport.media-device"
def viewType : String := "dev.lakeport.media.canvas"
def maxDimension : Nat := 4096
def maxBatchOps : Nat := 4096

structure Capabilities where
  available : Bool
  backend : String
  snapshotPng : Bool := true
  maxDimension : Nat := 4096
  deriving Repr, DecidableEq, Inhabited

def decodeCapabilities (raw : String) : Option Capabilities := do
  let j ← (Json.parse raw).toOption
  let avail ← (j.getObjValAs? Bool "available").toOption
  let backend := (j.getObjValAs? String "backend").toOption.getD "unknown"
  let snap := (j.getObjValAs? Bool "snapshotPng").toOption.getD true
  let maxD := (j.getObjValAs? Nat "maxDimension").toOption.getD 4096
  some { available := avail, backend, snapshotPng := snap, maxDimension := maxD }

def capabilitiesMethod : PluginMethod Unit Capabilities :=
  ⟨pluginId, "canvas.capabilities.v1", fun _ => "{}", decodeCapabilities⟩

inductive DrawOp where
  | clearRect (x y w h : JsonNumber)
  | fillRect (x y w h : JsonNumber)
  | strokeRect (x y w h : JsonNumber)
  | fillCircle (cx cy r : JsonNumber)
  | strokeCircle (cx cy r : JsonNumber)
  | line (x1 y1 x2 y2 : JsonNumber)
  | fillText (text : String) (x y : JsonNumber) (fontSize : JsonNumber := ⟨14, 0⟩)
  | setFillColor (hex : String)
  | setStrokeColor (hex : String)
  | setLineWidth (width : JsonNumber)
  | setAlpha (alpha : JsonNumber)
  | save
  | restore
  | translate (dx dy : JsonNumber)
  | scale (sx sy : JsonNumber)
  | rotate (radians : JsonNumber)
  deriving Repr, DecidableEq, Inhabited

def DrawOp.encodeJson : DrawOp → Json
  | .clearRect x y w h => Json.mkObj [("op", toJson "clearRect"), ("x", Json.num x), ("y", Json.num y), ("w", Json.num w), ("h", Json.num h)]
  | .fillRect x y w h => Json.mkObj [("op", toJson "fillRect"), ("x", Json.num x), ("y", Json.num y), ("w", Json.num w), ("h", Json.num h)]
  | .strokeRect x y w h => Json.mkObj [("op", toJson "strokeRect"), ("x", Json.num x), ("y", Json.num y), ("w", Json.num w), ("h", Json.num h)]
  | .fillCircle cx cy r => Json.mkObj [("op", toJson "fillCircle"), ("cx", Json.num cx), ("cy", Json.num cy), ("r", Json.num r)]
  | .strokeCircle cx cy r => Json.mkObj [("op", toJson "strokeCircle"), ("cx", Json.num cx), ("cy", Json.num cy), ("r", Json.num r)]
  | .line x1 y1 x2 y2 => Json.mkObj [("op", toJson "line"), ("x1", Json.num x1), ("y1", Json.num y1), ("x2", Json.num x2), ("y2", Json.num y2)]
  | .fillText text x y fs => Json.mkObj [("op", toJson "fillText"), ("text", toJson text), ("x", Json.num x), ("y", Json.num y), ("fontSize", Json.num fs)]
  | .setFillColor hex => Json.mkObj [("op", toJson "setFillColor"), ("color", toJson hex)]
  | .setStrokeColor hex => Json.mkObj [("op", toJson "setStrokeColor"), ("color", toJson hex)]
  | .setLineWidth w => Json.mkObj [("op", toJson "setLineWidth"), ("width", Json.num w)]
  | .setAlpha a => Json.mkObj [("op", toJson "setAlpha"), ("alpha", Json.num a)]
  | .save => Json.mkObj [("op", toJson "save")]
  | .restore => Json.mkObj [("op", toJson "restore")]
  | .translate dx dy => Json.mkObj [("op", toJson "translate"), ("dx", Json.num dx), ("dy", Json.num dy)]
  | .scale sx sy => Json.mkObj [("op", toJson "scale"), ("sx", Json.num sx), ("sy", Json.num sy)]
  | .rotate rad => Json.mkObj [("op", toJson "rotate"), ("radians", Json.num rad)]

structure DrawRequest where
  canvasId : String
  width : Nat
  height : Nat
  ops : List DrawOp
  deriving Repr, DecidableEq, Inhabited

def validCanvasId (id : String) : Bool :=
  let cs := id.toList
  !cs.isEmpty && cs.length ≤ 64 &&
  cs.all (fun c => ('a' ≤ c && c ≤ 'z') || ('A' ≤ c && c ≤ 'Z') || ('0' ≤ c && c ≤ '9') || c == '-' || c == '_')

def DrawRequest.valid (r : DrawRequest) : Bool :=
  validCanvasId r.canvasId &&
  r.width ≥ 1 && r.width ≤ maxDimension &&
  r.height ≥ 1 && r.height ≤ maxDimension &&
  r.ops.length ≤ maxBatchOps

def DrawRequest.encode (r : DrawRequest) : String :=
  (Json.mkObj [
    ("schema", toJson "lakeport.media.canvas.draw/1"),
    ("canvasId", toJson r.canvasId),
    ("width", toJson r.width),
    ("height", toJson r.height),
    ("ops", Json.arr (r.ops.map DrawOp.encodeJson).toArray)
  ]).compress

structure SnapshotResult where
  mime : String
  width : Nat
  height : Nat
  dataBase64 : String
  deriving Repr, DecidableEq, Inhabited

def decodeSnapshotResult (raw : String) : Option SnapshotResult := do
  let j ← (Json.parse raw).toOption
  let mime ← (j.getObjValAs? String "mime").toOption
  let width ← (j.getObjValAs? Nat "width").toOption
  let height ← (j.getObjValAs? Nat "height").toOption
  let b64 ← (j.getObjValAs? String "dataBase64").toOption
  some { mime, width, height, dataBase64 := b64 }

def drawChecked (cap : Capabilities) (req : DrawRequest) : Except PluginError String :=
  if !cap.available then
    .error ⟨.unavailable, "2D Canvas backend unavailable on host"⟩
  else if !req.valid then
    .error ⟨.invalidArgs, "invalid canvasId, dimensions, or op batch size"⟩
  else
    .ok req.encode

def drawMethod : PluginMethod DrawRequest Bool :=
  ⟨pluginId, "canvas.draw.v1", DrawRequest.encode,
   fun s => if s == "1" || s == "true" then some true else some false⟩

def snapshotMethod : PluginMethod String SnapshotResult :=
  ⟨pluginId, "canvas.snapshot.v1",
   fun cid => (Json.mkObj [("schema", toJson "lakeport.media.canvas.snapshot/1"), ("canvasId", toJson cid)]).compress,
   decodeSnapshotResult⟩

def clearMethod : PluginMethod String Bool :=
  ⟨pluginId, "canvas.clear.v1",
   fun cid => (Json.mkObj [("schema", toJson "lakeport.media.canvas.clear/1"), ("canvasId", toJson cid)]).compress,
   fun s => if s == "1" || s == "true" then some true else some false⟩

theorem canvas_rejects_oversized_dims :
    ({ canvasId := "c1", width := 8192, height := 200, ops := [] : DrawRequest }).valid = false := by decide

theorem canvas_rejects_empty_id :
    ({ canvasId := "", width := 200, height := 200, ops := [] : DrawRequest }).valid = false := by decide

theorem canvas_accepts_valid :
    ({ canvasId := "chart_1", width := 640, height := 480, ops := [] : DrawRequest }).valid = true := by decide

theorem canvas_unnegotiated_rejects (req : DrawRequest) :
    drawChecked { available := false, backend := "none" } req =
      .error ⟨.unavailable, "2D Canvas backend unavailable on host"⟩ := rfl

end LakeportMediaDevice.Canvas
