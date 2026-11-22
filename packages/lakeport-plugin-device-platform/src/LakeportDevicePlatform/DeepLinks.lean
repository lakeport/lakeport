import LakeportEffects.Plugin
import LakeportJson.Codec
/-!
# `LakeportDevicePlatform.DeepLinks` — Deep Links, Universal Links & App Links Intake
Pure kernel-verifiable scheme allowlist blocks dangerous external URLs (`javascript:`, `data:`, `file://`).
-/
namespace LakeportDevicePlatform.DeepLinks
open LakeportEffects LakeportJson

def pluginId : String := "dev.lakeport.device-platform"

private def asciiLower (c : Char) : Char :=
  if 'A' ≤ c && c ≤ 'Z' then Char.ofNat (c.toNat + 32) else c

private def hasPrefixChars : List Char → List Char → Bool
  | [], _ => true
  | _, [] => false
  | p :: ps, s :: ss => p == asciiLower s && hasPrefixChars ps ss

private def blockedExternalSchemes : List (List Char) :=
  ["javascript:".toList, "data:".toList, "file:".toList, "vbscript:".toList]

def validExternalUrlChars (cs : List Char) : Bool :=
  !cs.isEmpty && cs.length ≤ 4096 &&
  !(blockedExternalSchemes.any (fun pre => hasPrefixChars pre cs)) &&
  (hasPrefixChars "https://".toList cs ||
   hasPrefixChars "http://".toList cs ||
   hasPrefixChars "mailto:".toList cs ||
   hasPrefixChars "tel:".toList cs)

def validExternalUrl (url : String) : Bool :=
  validExternalUrlChars url.toList

structure DeepLinkEvent where
  url : String
  source : String := "unknown"
  timestampMs : Nat := 0
  deriving Repr, DecidableEq, Inhabited

def decodeDeepLinkEvent (raw : String) : Option DeepLinkEvent := do
  let j ← (Json.parse raw).toOption
  let url ← (j.getObjValAs? String "url").toOption
  let source := (j.getObjValAs? String "source").toOption.getD "unknown"
  let ts := (j.getObjValAs? Nat "timestampMs").toOption.getD 0
  some { url, source, timestampMs := ts }

def initialUrlMethod : PluginMethod Unit (Option String) :=
  ⟨pluginId, "deeplinks.initialUrl.v1",
   fun _ => "{}",
   fun raw => do
     let j ← (Json.parse raw).toOption
     some ((j.getObjValAs? (Option String) "url").toOption.join)⟩

def eventsStream : PluginStream Unit DeepLinkEvent :=
  ⟨pluginId, "deeplinks.events.v1", fun _ => "{}", decodeDeepLinkEvent⟩

def openExternalChecked (url : String) : Except PluginError String :=
  if !validExternalUrl url then
    .error ⟨.invalidArgs, "disallowed or invalid external URL scheme"⟩
  else
    .ok <| (Json.mkObj [("url", toJson url)]).compress

def openExternalMethod : PluginMethod String Bool :=
  ⟨pluginId, "deeplinks.openExternal.v1",
   fun url => (Json.mkObj [("url", toJson url)]).compress,
   fun raw => do
     let j ← (Json.parse raw).toOption
     (j.getObjValAs? Bool "opened").toOption⟩

theorem external_blocks_javascript :
    validExternalUrlChars "javascript:alert(1)".toList = false := by decide

theorem external_blocks_file :
    validExternalUrlChars "file:///etc/passwd".toList = false := by decide

theorem external_allows_https :
    validExternalUrlChars "https://lakeport.dev/docs".toList = true := by decide

theorem external_allows_mailto :
    validExternalUrlChars "mailto:hello@lakeport.dev".toList = true := by decide

end LakeportDevicePlatform.DeepLinks
