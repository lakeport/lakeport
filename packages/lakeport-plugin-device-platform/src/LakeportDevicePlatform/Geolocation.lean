import LakeportEffects.Plugin
import LakeportJson.Codec
/-!
# `LakeportDevicePlatform.Geolocation` — Cross-Platform Geolocation (Lossless `JsonNumber`)
-/
namespace LakeportDevicePlatform.Geolocation
open LakeportEffects LakeportJson

def pluginId : String := "dev.lakeport.device-platform"

structure Capabilities where
  available : Bool
  highAccuracySupported : Bool
  backgroundSupported : Bool := false
  backend : String := "unavailable"
  note : String := ""
  deriving Repr, DecidableEq, Inhabited

def decodeCapabilities (raw : String) : Option Capabilities := do
  let j ← (Json.parse raw).toOption
  let available := (j.getObjValAs? Bool "available").toOption.getD false
  let highAcc := (j.getObjValAs? Bool "highAccuracySupported").toOption.getD false
  let bg := (j.getObjValAs? Bool "backgroundSupported").toOption.getD false
  let backend := (j.getObjValAs? String "backend").toOption.getD "unavailable"
  let note := (j.getObjValAs? String "note").toOption.getD ""
  some { available, highAccuracySupported := highAcc, backgroundSupported := bg, backend, note }

structure PositionRequest where
  highAccuracy : Bool := false
  timeoutMs : Nat := 15000
  maximumAgeMs : Nat := 0
  deriving Repr, DecidableEq, Inhabited

def PositionRequest.valid (r : PositionRequest) : Bool :=
  r.timeoutMs ≥ 100 && r.timeoutMs ≤ 300000

structure Position where
  latitude : JsonNumber
  longitude : JsonNumber
  accuracyMeters : JsonNumber
  altitudeMeters : Option JsonNumber := none
  headingDegrees : Option JsonNumber := none
  speedMps : Option JsonNumber := none
  timestampMs : Nat := 0
  deriving Repr, DecidableEq, Inhabited

def decodePosition (raw : String) : Option Position := do
  let j ← (Json.parse raw).toOption
  let lat ← (j.getObjValAs? JsonNumber "latitude").toOption
  let lon ← (j.getObjValAs? JsonNumber "longitude").toOption
  let acc ← (j.getObjValAs? JsonNumber "accuracyMeters").toOption
  let alt := (j.getObjValAs? (Option JsonNumber) "altitudeMeters").toOption.join
  let head := (j.getObjValAs? (Option JsonNumber) "headingDegrees").toOption.join
  let spd := (j.getObjValAs? (Option JsonNumber) "speedMps").toOption.join
  let ts := (j.getObjValAs? Nat "timestampMs").toOption.getD 0
  some {
    latitude := lat, longitude := lon, accuracyMeters := acc,
    altitudeMeters := alt, headingDegrees := head, speedMps := spd, timestampMs := ts
  }

def capabilitiesMethod : PluginMethod Unit Capabilities :=
  ⟨pluginId, "geolocation.capabilities.v1", fun _ => "{}", decodeCapabilities⟩

def currentPositionMethod : PluginMethod PositionRequest Position :=
  ⟨pluginId, "geolocation.currentPosition.v1",
   fun req => (Json.mkObj [
     ("highAccuracy", toJson req.highAccuracy),
     ("timeoutMs", toJson req.timeoutMs),
     ("maximumAgeMs", toJson req.maximumAgeMs)
   ]).compress,
   decodePosition⟩

def watchStream : PluginStream PositionRequest Position :=
  ⟨pluginId, "geolocation.watch.v1",
   fun req => (Json.mkObj [
     ("highAccuracy", toJson req.highAccuracy),
     ("timeoutMs", toJson req.timeoutMs),
     ("maximumAgeMs", toJson req.maximumAgeMs)
   ]).compress,
   decodePosition⟩

theorem timeout_zero_rejected :
    ({ timeoutMs := 0 : PositionRequest }).valid = false := by decide

end LakeportDevicePlatform.Geolocation
