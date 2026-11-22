import LakeportEffects.Plugin
import LakeportJson.Codec
/-!
# `LakeportDevicePlatform.Permissions` — Unified Runtime Permissions API
Cross-platform permission check, request, rationale, and OS settings deep-link.
-/
namespace LakeportDevicePlatform.Permissions
open LakeportEffects LakeportJson

def pluginId : String := "dev.lakeport.device-platform"

inductive PermissionKind where
  | camera
  | microphone
  | locationWhenInUse
  | locationAlways
  | notifications
  | photos
  | biometrics
  | bluetooth
  | clipboardRead
  deriving Repr, DecidableEq, Inhabited

def PermissionKind.toTag : PermissionKind → String
  | .camera => "camera"
  | .microphone => "microphone"
  | .locationWhenInUse => "locationWhenInUse"
  | .locationAlways => "locationAlways"
  | .notifications => "notifications"
  | .photos => "photos"
  | .biometrics => "biometrics"
  | .bluetooth => "bluetooth"
  | .clipboardRead => "clipboardRead"

inductive PermissionStatus where
  | granted
  | limited
  | denied
  | permanentlyDenied
  | prompt
  | restricted
  | unavailable
  deriving Repr, DecidableEq, Inhabited

def PermissionStatus.ofTag : String → PermissionStatus
  | "granted" => .granted
  | "limited" => .limited
  | "denied" => .denied
  | "permanentlyDenied" => .permanentlyDenied
  | "prompt" => .prompt
  | "restricted" => .restricted
  | _ => .unavailable

def PermissionStatus.isUsable : PermissionStatus → Bool
  | .granted | .limited => true
  | _ => false

structure PermissionResult where
  kind : String
  status : PermissionStatus
  canAskAgain : Bool := false
  shouldShowRationale : Bool := false
  note : String := ""
  deriving Repr, DecidableEq, Inhabited

def decodePermissionResult (raw : String) : Option PermissionResult := do
  let j ← (Json.parse raw).toOption
  let kind := (j.getObjValAs? String "kind").toOption.getD ""
  let st := PermissionStatus.ofTag ((j.getObjValAs? String "status").toOption.getD "unavailable")
  let canAsk := (j.getObjValAs? Bool "canAskAgain").toOption.getD false
  let rationale := (j.getObjValAs? Bool "shouldShowRationale").toOption.getD false
  let note := (j.getObjValAs? String "note").toOption.getD ""
  some { kind, status := st, canAskAgain := canAsk, shouldShowRationale := rationale, note }

def checkMethod : PluginMethod PermissionKind PermissionResult :=
  ⟨pluginId, "permissions.check.v1",
   fun k => (Json.mkObj [("kind", toJson k.toTag)]).compress,
   decodePermissionResult⟩

def requestMethod : PluginMethod PermissionKind PermissionResult :=
  ⟨pluginId, "permissions.request.v1",
   fun k => (Json.mkObj [("kind", toJson k.toTag)]).compress,
   decodePermissionResult⟩

def rationaleMethod : PluginMethod PermissionKind Bool :=
  ⟨pluginId, "permissions.rationale.v1",
   fun k => (Json.mkObj [("kind", toJson k.toTag)]).compress,
   fun raw => do
     let j ← (Json.parse raw).toOption
     (j.getObjValAs? Bool "shouldShowRationale").toOption⟩

def openSettingsMethod : PluginMethod Unit Bool :=
  ⟨pluginId, "permissions.openSettings.v1",
   fun _ => "{}",
   fun raw => do
     let j ← (Json.parse raw).toOption
     (j.getObjValAs? Bool "opened").toOption⟩

theorem granted_is_usable : PermissionStatus.granted.isUsable = true := rfl
theorem denied_not_usable : PermissionStatus.denied.isUsable = false := rfl
theorem permanently_denied_not_usable : PermissionStatus.permanentlyDenied.isUsable = false := rfl

end LakeportDevicePlatform.Permissions
