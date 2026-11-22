import LakeportEffects.Plugin
import LakeportJson.Codec
/-!
# `LakeportStorage.SecureKV` — Cross-Platform Secure Key-Value Storage

Typed Lakeport plugin facade (`dev.lakeport.storage`) for OS-backed secret storage:
- iOS / macOS: Keychain (`SecItemAdd` / `SecItemCopyMatching` / `SecItemDelete`)
- Android: `AndroidKeyStore` AES-256-GCM key wrapping encrypted `SharedPreferences`
- Linux: `libsecret-1` (freedesktop Secret Service D-Bus daemon; fails honestly when headless)
- Windows: DPAPI (`CryptProtectData`) + Windows Credential Manager (`CredWriteW` / `CredReadW`)
- Web: SubtleCrypto AES-GCM non-extractable `CryptoKey` + IndexedDB with explicit `securityLevel`
  metadata (`webSubtleCryptoIndexedDB`, `hardwareBacked = false`) so callers never mistake browser
  storage for hardware-backed OS Keychain/Keystore.
-/
namespace LakeportStorage.SecureKV
open LakeportEffects LakeportJson

def pluginId : String := "dev.lakeport.storage"

/-- Explicit security tier reported by each platform adapter. -/
inductive SecurityLevel where
  | hardwareBackedKeychain
  | encryptedPrefsKeystore
  | osCredentialStore
  | webSubtleCryptoIndexedDB
  | unavailable
  deriving Repr, DecidableEq, Inhabited

def SecurityLevel.toTag : SecurityLevel → String
  | .hardwareBackedKeychain => "hardwareBackedKeychain"
  | .encryptedPrefsKeystore => "encryptedPrefsKeystore"
  | .osCredentialStore => "osCredentialStore"
  | .webSubtleCryptoIndexedDB => "webSubtleCryptoIndexedDB"
  | .unavailable => "unavailable"

def SecurityLevel.ofTag? : String → Option SecurityLevel
  | "hardwareBackedKeychain" => some .hardwareBackedKeychain
  | "encryptedPrefsKeystore" => some .encryptedPrefsKeystore
  | "osCredentialStore" => some .osCredentialStore
  | "webSubtleCryptoIndexedDB" => some .webSubtleCryptoIndexedDB
  | "unavailable" => some .unavailable
  | _ => none

def SecurityLevel.isHardwareBacked : SecurityLevel → Bool
  | .hardwareBackedKeychain => true
  | .encryptedPrefsKeystore => true
  | .osCredentialStore => false
  | .webSubtleCryptoIndexedDB => false
  | .unavailable => false

theorem security_level_honest_web_not_hardware :
    SecurityLevel.webSubtleCryptoIndexedDB.isHardwareBacked = false := rfl

inductive Accessibility where
  | afterFirstUnlock
  | whenUnlocked
  | whenPasscodeSetThisDeviceOnly
  deriving Repr, DecidableEq, Inhabited

def Accessibility.toTag : Accessibility → String
  | .afterFirstUnlock => "afterFirstUnlock"
  | .whenUnlocked => "whenUnlocked"
  | .whenPasscodeSetThisDeviceOnly => "whenPasscodeSetThisDeviceOnly"

structure Capability where
  available : Bool
  securityLevel : SecurityLevel
  hardwareBacked : Bool
  persistent : Bool
  backend : String
  note : String := ""
  deriving Repr, DecidableEq, Inhabited

def Capability.supportsWrite (c : Capability) : Bool :=
  c.available && c.securityLevel != .unavailable

def isIdentChar (c : Char) : Bool :=
  ('a' ≤ c && c ≤ 'z') || ('A' ≤ c && c ≤ 'Z') || ('0' ≤ c && c ≤ '9') ||
  c == '.' || c == '_' || c == '-'

/-- Validate a storage namespace: 1..64 safe ASCII identifier chars, no `..` traversal. -/
def validNamespace (ns : String) : Bool :=
  let cs := ns.toList
  !cs.isEmpty && cs.length ≤ 64 && cs.all isIdentChar &&
  !(cs.zip (cs.drop 1)).any (fun (a, b) => a == '.' && b == '.')

/-- Validate a storage key: 1..256 UTF-8 chars, no NUL bytes. -/
def validKey (k : String) : Bool :=
  let cs := k.toList
  !cs.isEmpty && cs.length ≤ 256 && cs.all (fun c => c != '\x00')

def maxValueBytes : Nat := 262144

theorem namespace_rejects_traversal : validNamespace "../secrets" = false := by decide
theorem namespace_rejects_dotdot : validNamespace "app..prod" = false := by decide
theorem namespace_rejects_slash : validNamespace "app/prod" = false := by decide
theorem namespace_accepts_valid : validNamespace "dev.lakeport.auth_v1" = true := by decide
theorem key_rejects_empty : validKey "" = false := by decide
theorem key_accepts_token : validKey "oauth.refresh_token" = true := by decide

structure SetRequest where
  namespace_ : String := "default"
  key : String
  value : String
  accessibility : Accessibility := .afterFirstUnlock
  deriving Repr, DecidableEq, Inhabited

def SetRequest.valid (r : SetRequest) : Bool :=
  validNamespace r.namespace_ && validKey r.key && r.value.utf8ByteSize ≤ maxValueBytes

structure KeyRequest where
  namespace_ : String := "default"
  key : String
  deriving Repr, DecidableEq, Inhabited

def KeyRequest.valid (r : KeyRequest) : Bool :=
  validNamespace r.namespace_ && validKey r.key

structure NamespaceRequest where
  namespace_ : String := "default"
  deriving Repr, DecidableEq, Inhabited

def NamespaceRequest.valid (r : NamespaceRequest) : Bool :=
  validNamespace r.namespace_

structure GetResult where
  found : Bool
  value : Option String := none
  securityLevel : SecurityLevel := .unavailable
  deriving Repr, DecidableEq, Inhabited

def encodeSetRequest (r : SetRequest) : String :=
  (Json.mkObj [
    ("schema", LakeportJson.toJson "lakeport.storage.kv.set/1"),
    ("namespace", LakeportJson.toJson r.namespace_),
    ("key", LakeportJson.toJson r.key),
    ("value", LakeportJson.toJson r.value),
    ("accessibility", LakeportJson.toJson r.accessibility.toTag)
  ]).compress

def encodeKeyRequest (schema : String) (r : KeyRequest) : String :=
  (Json.mkObj [
    ("schema", LakeportJson.toJson schema),
    ("namespace", LakeportJson.toJson r.namespace_),
    ("key", LakeportJson.toJson r.key)
  ]).compress

def encodeNamespaceRequest (schema : String) (r : NamespaceRequest) : String :=
  (Json.mkObj [
    ("schema", LakeportJson.toJson schema),
    ("namespace", LakeportJson.toJson r.namespace_)
  ]).compress

def decodeCapability (raw : String) : Option Capability := do
  let j ← (Json.parse raw).toOption
  let avail ← (j.getObjValAs? Bool "available").toOption
  let lvlStr ← (j.getObjValAs? String "securityLevel").toOption
  let lvl ← SecurityLevel.ofTag? lvlStr
  let hw := (j.getObjValAs? Bool "hardwareBacked").toOption.getD false
  let pers := (j.getObjValAs? Bool "persistent").toOption.getD false
  let backend := (j.getObjValAs? String "backend").toOption.getD "unknown"
  let note := (j.getObjValAs? String "note").toOption.getD ""
  some { available := avail, securityLevel := lvl, hardwareBacked := hw, persistent := pers, backend, note }

def decodeGetResult (raw : String) : Option GetResult := do
  let j ← (Json.parse raw).toOption
  let found ← (j.getObjValAs? Bool "found").toOption
  let val := (j.getObjValAs? (Option String) "value").toOption.join
  let lvlStr := (j.getObjValAs? String "securityLevel").toOption.getD "unavailable"
  let lvl := SecurityLevel.ofTag? lvlStr |>.getD .unavailable
  some { found, value := if found then val else none, securityLevel := lvl }

def decodeKeysResult (raw : String) : Option (List String) := do
  let j ← (Json.parse raw).toOption
  (j.getObjValAs? (List String) "keys").toOption

def capabilitiesMethod : PluginMethod Unit Capability :=
  ⟨pluginId, "secure.capabilities.v1", fun _ => "", decodeCapability⟩

def setMethod : PluginMethod SetRequest Bool :=
  ⟨pluginId, "secure.set.v1", encodeSetRequest,
   fun s => if s == "1" || s == "true" then some true else if s == "0" || s == "false" then some false else none⟩

def getMethod : PluginMethod KeyRequest GetResult :=
  ⟨pluginId, "secure.get.v1", encodeKeyRequest "lakeport.storage.kv.get/1", decodeGetResult⟩

def deleteMethod : PluginMethod KeyRequest Bool :=
  ⟨pluginId, "secure.delete.v1", encodeKeyRequest "lakeport.storage.kv.delete/1",
   fun s => if s == "1" || s == "true" then some true else if s == "0" || s == "false" then some false else none⟩

def clearMethod : PluginMethod NamespaceRequest Bool :=
  ⟨pluginId, "secure.clear.v1", encodeNamespaceRequest "lakeport.storage.kv.clear/1",
   fun s => if s == "1" || s == "true" then some true else if s == "0" || s == "false" then some false else none⟩

def keysMethod : PluginMethod NamespaceRequest (List String) :=
  ⟨pluginId, "secure.keys.v1", encodeNamespaceRequest "lakeport.storage.kv.keys/1", decodeKeysResult⟩

def setChecked (cap : Capability) (req : SetRequest) : Except PluginError String :=
  if !cap.supportsWrite then
    .error ⟨.unavailable, "secure storage unavailable on host"⟩
  else if !req.valid then
    .error ⟨.invalidArgs, "invalid namespace, key, or value size"⟩
  else
    .ok (encodeSetRequest req)

theorem unnegotiated_set_rejects (req : SetRequest) :
    setChecked { available := false, securityLevel := .unavailable, hardwareBacked := false, persistent := false, backend := "none" } req =
      .error ⟨.unavailable, "secure storage unavailable on host"⟩ := rfl

theorem invalid_key_rejects (cap : Capability) (h : cap.supportsWrite = true) :
    setChecked cap { namespace_ := "default", key := "", value := "secret" } =
      .error ⟨.invalidArgs, "invalid namespace, key, or value size"⟩ := by
  simp [setChecked, h, SetRequest.valid, validKey]

end LakeportStorage.SecureKV
