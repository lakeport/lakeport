import LakeportEffects.Plugin
import LakeportJson.Codec
/-!
# `LakeportDevicePlatform.Clipboard` — Text, HTML & Image/MIME Clipboard
-/
namespace LakeportDevicePlatform.Clipboard
open LakeportEffects LakeportJson

def pluginId : String := "dev.lakeport.device-platform"

structure Capabilities where
  available : Bool
  readText : Bool
  writeText : Bool
  readImage : Bool
  writeImage : Bool
  backend : String := "unavailable"
  deriving Repr, DecidableEq, Inhabited

def decodeCapabilities (raw : String) : Option Capabilities := do
  let j ← (Json.parse raw).toOption
  some {
    available := (j.getObjValAs? Bool "available").toOption.getD false,
    readText := (j.getObjValAs? Bool "readText").toOption.getD false,
    writeText := (j.getObjValAs? Bool "writeText").toOption.getD false,
    readImage := (j.getObjValAs? Bool "readImage").toOption.getD false,
    writeImage := (j.getObjValAs? Bool "writeImage").toOption.getD false,
    backend := (j.getObjValAs? String "backend").toOption.getD "unavailable"
  }

structure ClipboardItem where
  mime : String := "text/plain"
  text : Option String := none
  dataBase64 : Option String := none
  deriving Repr, DecidableEq, Inhabited

def ClipboardItem.valid (item : ClipboardItem) : Bool :=
  !item.mime.isEmpty && item.mime.length ≤ 128 &&
  (item.text.isSome || item.dataBase64.isSome)

def encodeItem (item : ClipboardItem) : String :=
  let base : List (String × Json) := [("mime", toJson item.mime)]
  let withText := match item.text with
    | some t => base ++ [("text", toJson t)]
    | none => base
  let withBin := match item.dataBase64 with
    | some b => withText ++ [("dataBase64", toJson b)]
    | none => withText
  (Json.mkObj withBin).compress

def decodeItem (raw : String) : Option ClipboardItem := do
  let j ← (Json.parse raw).toOption
  let mime := (j.getObjValAs? String "mime").toOption.getD "text/plain"
  let text := (j.getObjValAs? (Option String) "text").toOption.join
  let dataBase64 := (j.getObjValAs? (Option String) "dataBase64").toOption.join
  some { mime, text, dataBase64 }

def capabilitiesMethod : PluginMethod Unit Capabilities :=
  ⟨pluginId, "clipboard.capabilities.v1", fun _ => "{}", decodeCapabilities⟩

def readMethod : PluginMethod (Option String) ClipboardItem :=
  ⟨pluginId, "clipboard.read.v1",
   fun preferredMime => match preferredMime with
     | some m => (Json.mkObj [("mime", toJson m)]).compress
     | none => "{}",
   decodeItem⟩

def writeMethod : PluginMethod ClipboardItem Unit :=
  ⟨pluginId, "clipboard.write.v1", encodeItem, fun _ => some ()⟩

theorem empty_clipboard_item_invalid :
    ({ mime := "text/plain", text := none, dataBase64 := none : ClipboardItem }).valid = false := by decide

theorem text_clipboard_item_valid :
    ({ mime := "text/plain", text := some "hello" : ClipboardItem }).valid = true := by decide

end LakeportDevicePlatform.Clipboard
