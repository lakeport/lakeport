import LakeportEffects.Plugin
import LakeportJson.Codec
/-!
# `LakeportMediaDevice.Camera` — Camera Capture & Multi-File / Photo Picker

Unified v1 facade for camera still-photo capture and multi-file/photo selection across all 6 targets:
- Web: `getUserMedia` + offscreen canvas JPEG/PNG capture; `<input type="file" multiple>` / File System Access API
- iOS / macOS: `UIImagePickerController` / `AVCaptureSession` + `PHPickerViewController` / `NSOpenPanel`
- Android: `MediaStore.ACTION_IMAGE_CAPTURE` + `Intent.ACTION_OPEN_DOCUMENT` (`EXTRA_ALLOW_MULTIPLE`)
- Linux: GTK4 `GtkFileDialog` / xdg-desktop-portal FileChooser; V4L2 camera probe (`/dev/video0`)
- Windows: Win32 `IFileOpenDialog` (`FOS_ALLOWMULTISELECT`); Media Foundation camera device probe
-/
namespace LakeportMediaDevice.Camera
open LakeportEffects LakeportJson

def pluginId : String := "dev.lakeport.media-device"

inductive CameraFacing where
  | back | front
  deriving Repr, DecidableEq, Inhabited

def CameraFacing.toTag : CameraFacing → String
  | .back => "back" | .front => "front"

structure Capabilities where
  cameraCapture : Bool
  photoPicker : Bool
  filePicker : Bool
  multiSelect : Bool
  backend : String
  note : String := ""
  deriving Repr, DecidableEq, Inhabited

def decodeCapabilities (raw : String) : Option Capabilities := do
  let j ← (Json.parse raw).toOption
  let cam := (j.getObjValAs? Bool "cameraCapture").toOption.getD false
  let photo := (j.getObjValAs? Bool "photoPicker").toOption.getD false
  let file := (j.getObjValAs? Bool "filePicker").toOption.getD false
  let multi := (j.getObjValAs? Bool "multiSelect").toOption.getD false
  let backend := (j.getObjValAs? String "backend").toOption.getD "unknown"
  let note := (j.getObjValAs? String "note").toOption.getD ""
  some { cameraCapture := cam, photoPicker := photo, filePicker := file, multiSelect := multi, backend, note }

def capabilitiesMethod : PluginMethod Unit Capabilities :=
  ⟨pluginId, "camera.capabilities.v1", fun _ => "{}", decodeCapabilities⟩

structure CapturePhotoRequest where
  facing : CameraFacing := .back
  quality : Nat := 85
  maxWidth : Nat := 1920
  maxHeight : Nat := 1920
  deriving Repr, DecidableEq, Inhabited

def CapturePhotoRequest.valid (r : CapturePhotoRequest) : Bool :=
  r.quality ≥ 1 && r.quality ≤ 100 &&
  r.maxWidth ≥ 64 && r.maxWidth ≤ 8192 &&
  r.maxHeight ≥ 64 && r.maxHeight ≤ 8192

structure PickFilesRequest where
  accept : List String := ["*/*"]
  multiple : Bool := false
  maxCount : Nat := 10
  maxBytesPerFile : Nat := 10485760
  deriving Repr, DecidableEq, Inhabited

def PickFilesRequest.valid (r : PickFilesRequest) : Bool :=
  !r.accept.isEmpty && r.accept.length ≤ 32 &&
  r.maxCount ≥ 1 && r.maxCount ≤ 50 &&
  r.maxBytesPerFile ≥ 1 && r.maxBytesPerFile ≤ 52428800

structure PickedMedia where
  name : String
  mime : String
  byteLength : Nat
  width : Option Nat := none
  height : Option Nat := none
  dataBase64 : Option String := none
  handle : Option String := none
  deriving Repr, DecidableEq, Inhabited

def decodePickedMedia (j : Json) : Option PickedMedia := do
  let name ← (j.getObjValAs? String "name").toOption
  let mime ← (j.getObjValAs? String "mime").toOption
  let byteLength ← (j.getObjValAs? Nat "byteLength").toOption
  let width := (j.getObjValAs? (Option Nat) "width").toOption.join
  let height := (j.getObjValAs? (Option Nat) "height").toOption.join
  let dataBase64 := (j.getObjValAs? (Option String) "dataBase64").toOption.join
  let handle := (j.getObjValAs? (Option String) "handle").toOption.join
  some { name, mime, byteLength, width, height, dataBase64, handle }

def captureChecked (cap : Capabilities) (req : CapturePhotoRequest) : Except PluginError String :=
  if !cap.cameraCapture then
    .error ⟨.unavailable, "camera capture unavailable on host"⟩
  else if !req.valid then
    .error ⟨.invalidArgs, "invalid camera capture parameters"⟩
  else
    .ok <| (Json.mkObj [
      ("schema", toJson "lakeport.media.camera.capture/1"),
      ("facing", toJson req.facing.toTag),
      ("quality", toJson req.quality),
      ("maxWidth", toJson req.maxWidth),
      ("maxHeight", toJson req.maxHeight)
    ]).compress

def pickChecked (cap : Capabilities) (req : PickFilesRequest) : Except PluginError String :=
  if !cap.filePicker && !cap.photoPicker then
    .error ⟨.unavailable, "file/photo picker unavailable on host"⟩
  else if !req.valid then
    .error ⟨.invalidArgs, "invalid picker request"⟩
  else
    .ok <| (Json.mkObj [
      ("schema", toJson "lakeport.media.picker.files/1"),
      ("accept", toJson req.accept),
      ("multiple", toJson req.multiple),
      ("maxCount", toJson req.maxCount),
      ("maxBytesPerFile", toJson req.maxBytesPerFile)
    ]).compress

def capturePhotoMethod : PluginMethod CapturePhotoRequest PickedMedia :=
  ⟨pluginId, "camera.capturePhoto.v1",
   fun req => (Json.mkObj [
     ("schema", toJson "lakeport.media.camera.capture/1"),
     ("facing", toJson req.facing.toTag),
     ("quality", toJson req.quality),
     ("maxWidth", toJson req.maxWidth),
     ("maxHeight", toJson req.maxHeight)
   ]).compress,
   fun raw => do
     let j ← (Json.parse raw).toOption
     decodePickedMedia j⟩

def pickFilesMethod : PluginMethod PickFilesRequest (List PickedMedia) :=
  ⟨pluginId, "picker.pickFiles.v1",
   fun req => (Json.mkObj [
     ("schema", toJson "lakeport.media.picker.files/1"),
     ("accept", toJson req.accept),
     ("multiple", toJson req.multiple),
     ("maxCount", toJson req.maxCount),
     ("maxBytesPerFile", toJson req.maxBytesPerFile)
   ]).compress,
   fun raw => do
     let j ← (Json.parse raw).toOption
     let arr ← (j.getObjValAs? (List Json) "files").toOption
     arr.mapM decodePickedMedia⟩

theorem capture_rejects_zero_quality :
    ({ quality := 0 : CapturePhotoRequest }).valid = false := by decide

theorem picker_rejects_excess_count :
    ({ maxCount := 100 : PickFilesRequest }).valid = false := by decide

theorem camera_unnegotiated_rejects (req : CapturePhotoRequest) :
    captureChecked { cameraCapture := false, photoPicker := false, filePicker := false, multiSelect := false, backend := "none" } req =
      .error ⟨.unavailable, "camera capture unavailable on host"⟩ := rfl

end LakeportMediaDevice.Camera
