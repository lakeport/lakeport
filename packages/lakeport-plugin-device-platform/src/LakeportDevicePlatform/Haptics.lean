import LakeportEffects.Plugin
import LakeportJson.Codec
/-!
# `LakeportDevicePlatform.Haptics` — Cross-Platform Tactile Feedback
-/
namespace LakeportDevicePlatform.Haptics
open LakeportEffects LakeportJson

def pluginId : String := "dev.lakeport.device-platform"

inductive ImpactStyle where
  | light | medium | heavy | rigid | soft
  deriving Repr, DecidableEq, Inhabited

def ImpactStyle.toTag : ImpactStyle → String
  | .light => "light" | .medium => "medium" | .heavy => "heavy" | .rigid => "rigid" | .soft => "soft"

inductive NotificationFeedback where
  | success | warning | error
  deriving Repr, DecidableEq, Inhabited

def NotificationFeedback.toTag : NotificationFeedback → String
  | .success => "success" | .warning => "warning" | .error => "error"

structure Capabilities where
  available : Bool
  impactSupported : Bool
  notificationSupported : Bool
  selectionSupported : Bool
  vibrateSupported : Bool
  backend : String := "unavailable"
  deriving Repr, DecidableEq, Inhabited

def decodeCapabilities (raw : String) : Option Capabilities := do
  let j ← (Json.parse raw).toOption
  some {
    available := (j.getObjValAs? Bool "available").toOption.getD false,
    impactSupported := (j.getObjValAs? Bool "impactSupported").toOption.getD false,
    notificationSupported := (j.getObjValAs? Bool "notificationSupported").toOption.getD false,
    selectionSupported := (j.getObjValAs? Bool "selectionSupported").toOption.getD false,
    vibrateSupported := (j.getObjValAs? Bool "vibrateSupported").toOption.getD false,
    backend := (j.getObjValAs? String "backend").toOption.getD "unavailable"
  }

def validDurationMs (ms : Nat) : Bool := ms ≤ 5000

def capabilitiesMethod : PluginMethod Unit Capabilities :=
  ⟨pluginId, "haptics.capabilities.v1", fun _ => "{}", decodeCapabilities⟩

def impactMethod : PluginMethod ImpactStyle Unit :=
  ⟨pluginId, "haptics.impact.v1",
   fun s => (Json.mkObj [("style", toJson s.toTag)]).compress,
   fun _ => some ()⟩

def notificationMethod : PluginMethod NotificationFeedback Unit :=
  ⟨pluginId, "haptics.notification.v1",
   fun n => (Json.mkObj [("type", toJson n.toTag)]).compress,
   fun _ => some ()⟩

def selectionMethod : PluginMethod Unit Unit :=
  ⟨pluginId, "haptics.selection.v1", fun _ => "{}", fun _ => some ()⟩

def vibrateMethod : PluginMethod Nat Unit :=
  ⟨pluginId, "haptics.vibrate.v1",
   fun ms => (Json.mkObj [("durationMs", toJson ms)]).compress,
   fun _ => some ()⟩

theorem vibrate_duration_bounded : validDurationMs 5001 = false := by decide
theorem vibrate_duration_ok : validDurationMs 100 = true := by decide

end LakeportDevicePlatform.Haptics
