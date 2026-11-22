import LakeportEffects.Plugin
import LakeportJson.Codec
/-!
# `LakeportDevicePlatform.Biometrics` — OS Biometric Authentication
- iOS / macOS: `LAContext` (Face ID / Touch ID / Optic ID)
- Android: `BiometricPrompt` / `BiometricManager`
- Windows: WinRT `UserConsentVerifier` (Windows Hello)
- Linux: Polkit (`org.freedesktop.PolicyKit1`) D-Bus probe
- Web: WebAuthn platform authenticator probe (`isUserVerifyingPlatformAuthenticatorAvailable`)
-/
namespace LakeportDevicePlatform.Biometrics
open LakeportEffects LakeportJson

def pluginId : String := "dev.lakeport.device-platform"

inductive BiometryType where
  | none | faceId | touchId | fingerprint | iris | windowsHello | polkit | webAuthnPlatform
  deriving Repr, DecidableEq, Inhabited

def BiometryType.ofTag : String → BiometryType
  | "faceId" => .faceId
  | "touchId" => .touchId
  | "fingerprint" => .fingerprint
  | "iris" => .iris
  | "windowsHello" => .windowsHello
  | "polkit" => .polkit
  | "webAuthnPlatform" => .webAuthnPlatform
  | _ => .none

structure Capabilities where
  available : Bool
  enrolled : Bool
  biometryType : BiometryType
  deviceCredentialFallback : Bool := false
  backend : String := "unavailable"
  note : String := ""
  deriving Repr, DecidableEq, Inhabited

def decodeCapabilities (raw : String) : Option Capabilities := do
  let j ← (Json.parse raw).toOption
  let available := (j.getObjValAs? Bool "available").toOption.getD false
  let enrolled := (j.getObjValAs? Bool "enrolled").toOption.getD false
  let bt := BiometryType.ofTag ((j.getObjValAs? String "biometryType").toOption.getD "none")
  let fallback := (j.getObjValAs? Bool "deviceCredentialFallback").toOption.getD false
  let backend := (j.getObjValAs? String "backend").toOption.getD "unavailable"
  let note := (j.getObjValAs? String "note").toOption.getD ""
  some { available, enrolled, biometryType := bt, deviceCredentialFallback := fallback, backend, note }

structure AuthRequest where
  reason : String
  allowDeviceCredential : Bool := true
  cancelLabel : String := "Cancel"
  deriving Repr, DecidableEq, Inhabited

def AuthRequest.valid (r : AuthRequest) : Bool :=
  !r.reason.isEmpty && r.reason.length ≤ 256 && r.cancelLabel.length ≤ 64

structure AuthResult where
  authenticated : Bool
  usedDeviceCredential : Bool := false
  biometryType : BiometryType := .none
  error : Option String := none
  deriving Repr, DecidableEq, Inhabited

def decodeAuthResult (raw : String) : Option AuthResult := do
  let j ← (Json.parse raw).toOption
  let authenticated := (j.getObjValAs? Bool "authenticated").toOption.getD false
  let usedCred := (j.getObjValAs? Bool "usedDeviceCredential").toOption.getD false
  let bt := BiometryType.ofTag ((j.getObjValAs? String "biometryType").toOption.getD "none")
  let err := (j.getObjValAs? (Option String) "error").toOption.join
  some { authenticated, usedDeviceCredential := usedCred, biometryType := bt, error := err }

def capabilitiesMethod : PluginMethod Unit Capabilities :=
  ⟨pluginId, "biometrics.capabilities.v1", fun _ => "{}", decodeCapabilities⟩

def authenticateChecked (cap : Capabilities) (req : AuthRequest) : Except PluginError String :=
  if !cap.available then
    .error ⟨.unavailable, "biometric authentication unavailable on host"⟩
  else if !req.valid then
    .error ⟨.invalidArgs, "biometric reason must be non-empty (<=256 chars)"⟩
  else
    .ok <| (Json.mkObj [
      ("reason", toJson req.reason),
      ("allowDeviceCredential", toJson req.allowDeviceCredential),
      ("cancelLabel", toJson req.cancelLabel)
    ]).compress

def authenticateMethod : PluginMethod AuthRequest AuthResult :=
  ⟨pluginId, "biometrics.authenticate.v1",
   fun req => (Json.mkObj [
     ("reason", toJson req.reason),
     ("allowDeviceCredential", toJson req.allowDeviceCredential),
     ("cancelLabel", toJson req.cancelLabel)
   ]).compress,
   decodeAuthResult⟩

theorem empty_reason_rejected :
    ({ reason := "" : AuthRequest }).valid = false := by decide

theorem unavailable_biometrics_rejected (req : AuthRequest) :
    authenticateChecked { available := false, enrolled := false, biometryType := .none } req =
      .error ⟨.unavailable, "biometric authentication unavailable on host"⟩ := rfl

end LakeportDevicePlatform.Biometrics
