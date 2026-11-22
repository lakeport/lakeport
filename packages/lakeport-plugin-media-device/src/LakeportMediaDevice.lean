import LakeportEffects.Plugin
import LakeportJson.Codec
import LakeportMediaDevice.Video
import LakeportMediaDevice.Audio
import LakeportMediaDevice.Canvas
import LakeportMediaDevice.WebView
import LakeportMediaDevice.Camera
/-! Version 1 frontend contracts. No new LP2 tag; OS glue remains trusted.
Capability admission is the function applications call to create commands. -/
namespace LakeportMediaDevice
open LakeportEffects LakeportJson

def pluginId := "dev.lakeport.media-device"
structure Capabilities where
  version : Nat
  methods : List String
  streams : List String
  deriving DecidableEq, Repr

def decodeCapabilities (raw : String) : Option Capabilities := do
  let j ← (Json.parse raw).toOption
  let v ← (j.getObjValAs? Nat "version").toOption
  if v != 1 then none else do
    let methods ← (j.getObjValAs? (List String) "methods").toOption
    let streams ← (j.getObjValAs? (List String) "streams").toOption
    some ⟨v, methods, streams⟩

def capabilities : PluginMethod Unit Capabilities :=
  ⟨pluginId, "v1.capabilities", fun _ => "{}", decodeCapabilities⟩

inductive Permission where
  | camera | microphone | geolocation
  deriving DecidableEq, Repr

def Permission.name : Permission → String
  | .camera => "camera" | .microphone => "microphone" | .geolocation => "geolocation"

inductive Request where
  | appState | device
  | permission (kind : Permission) (request : Bool)
  | vibrate (durationMs : Nat)
  | appChanges | networkChanges
  | location (highAccuracy : Bool)
  | capture (kind : Permission)
  | audio (uri : String)
  | motion
  deriving DecidableEq, Repr

def Request.name : Request → String
  | .appState | .appChanges => "v1.appState"
  | .device => "v1.device"
  | .permission .. => "v1.permission"
  | .vibrate .. => "v1.vibrate"
  | .networkChanges => "v1.network"
  | .location .. => "v1.location"
  | .capture .. => "v1.capture"
  | .audio .. => "v1.audio"
  | .motion => "v1.motion"

def Request.streaming : Request → Bool
  | .appChanges | .networkChanges | .location .. | .capture .. | .audio .. | .motion => true
  | _ => false

def Request.valid : Request → Bool
  | .vibrate n => n ≤ 10000
  | .capture .geolocation => false
  | .audio uri => !uri.isEmpty
  | _ => true

private def obj (fields : List (String × Json)) : String := (Json.mkObj fields).compress

def Request.payload : Request → String
  | .permission kind request => obj [("kind", toJson kind.name), ("request", toJson request)]
  | .vibrate n => obj [("duration", toJson n)]
  | .location accuracy => obj [("highAccuracy", toJson accuracy)]
  | .capture kind => obj [("kind", toJson kind.name)]
  | .audio uri => obj [("uri", toJson uri)]
  | _ => "{}"

/-- Operational advertisement is necessary, never proof of permission/hardware success. -/
def supports (caps : Option Capabilities) (r : Request) : Bool :=
  match caps with
  | none => false
  | some c => c.version == 1 &&
      (if r.streaming then c.streams else c.methods).contains r.name

/-- Actual command admission: no command or ID allocation on rejected/old negotiation. -/
def admit (caps : Option Capabilities) (r : Request) (g : EffectIdGen) :
    Except PluginError (EffectReq × EffectIdGen) :=
  if !r.valid then .error ⟨.invalidArgs, "invalid media/device request"⟩
  else if supports caps r then
    .ok (if r.streaming then g.pluginSubscribe pluginId r.name r.payload
         else g.pluginInvoke pluginId r.name r.payload)
  else .error ⟨.unavailable, "media/device capability not negotiated"⟩

theorem missing_negotiation_rejects (r : Request) (g : EffectIdGen) (h : r.valid = true) :
    admit none r g = .error ⟨.unavailable, "media/device capability not negotiated"⟩ := by
  simp [admit, h, supports]

theorem unadvertised_rejects (c : Option Capabilities) (r : Request) (g : EffectIdGen)
    (hv : r.valid = true) (hc : supports c r = false) :
    admit c r g = .error ⟨.unavailable, "media/device capability not negotiated"⟩ := by
  simp [admit, hv, hc]

theorem invalid_rejects (c : Option Capabilities) (r : Request) (g : EffectIdGen)
    (h : r.valid = false) :
    admit c r g = .error ⟨.invalidArgs, "invalid media/device request"⟩ := by
  simp [admit, h]

theorem admitted_uses_actual_payload (c : Option Capabilities) (r : Request) (g : EffectIdGen)
    (hv : r.valid = true) (hc : supports c r = true) :
    admit c r g = .ok (if r.streaming then g.pluginSubscribe pluginId r.name r.payload
        else g.pluginInvoke pluginId r.name r.payload) := by
  simp [admit, hv, hc]

-- Productive witness prevents a reject-everything admission implementation.
theorem device_success (g : EffectIdGen) :
    admit (some ⟨1, ["v1.device"], []⟩) .device g =
      .ok (g.pluginInvoke pluginId "v1.device" "{}") := rfl
end LakeportMediaDevice
