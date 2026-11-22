import LakeportEffects.Plugin
import LakeportJson.Codec
/-!
# `LakeportDevicePlatform.Share` — Native OS Share Sheet
-/
namespace LakeportDevicePlatform.Share
open LakeportEffects LakeportJson

def pluginId : String := "dev.lakeport.device-platform"

structure Capabilities where
  available : Bool
  shareText : Bool
  shareUrl : Bool
  shareFiles : Bool
  backend : String := "unavailable"
  deriving Repr, DecidableEq, Inhabited

def decodeCapabilities (raw : String) : Option Capabilities := do
  let j ← (Json.parse raw).toOption
  some {
    available := (j.getObjValAs? Bool "available").toOption.getD false,
    shareText := (j.getObjValAs? Bool "shareText").toOption.getD false,
    shareUrl := (j.getObjValAs? Bool "shareUrl").toOption.getD false,
    shareFiles := (j.getObjValAs? Bool "shareFiles").toOption.getD false,
    backend := (j.getObjValAs? String "backend").toOption.getD "unavailable"
  }

structure ShareFile where
  name : String
  mime : String
  dataBase64 : String
  deriving Repr, DecidableEq, Inhabited

structure ShareRequest where
  title : Option String := none
  text : Option String := none
  url : Option String := none
  files : List ShareFile := []
  deriving Repr, DecidableEq, Inhabited

def ShareRequest.valid (r : ShareRequest) : Bool :=
  (r.text.isSome || r.url.isSome || !r.files.isEmpty) && r.files.length ≤ 16

structure ShareResult where
  completed : Bool
  activityType : Option String := none
  deriving Repr, DecidableEq, Inhabited

def decodeShareResult (raw : String) : Option ShareResult := do
  let j ← (Json.parse raw).toOption
  let completed := (j.getObjValAs? Bool "completed").toOption.getD false
  let act := (j.getObjValAs? (Option String) "activityType").toOption.join
  some { completed, activityType := act }

def encodeShareRequest (r : ShareRequest) : String :=
  let filesJson : List Json := r.files.map fun f =>
    Json.mkObj [("name", toJson f.name), ("mime", toJson f.mime), ("dataBase64", toJson f.dataBase64)]
  let fields : List (String × Json) :=
    (match r.title with | some t => [("title", toJson t)] | none => []) ++
    (match r.text with | some t => [("text", toJson t)] | none => []) ++
    (match r.url with | some u => [("url", toJson u)] | none => []) ++
    (if r.files.isEmpty then [] else [("files", Json.arr filesJson.toArray)])
  (Json.mkObj fields).compress

def capabilitiesMethod : PluginMethod Unit Capabilities :=
  ⟨pluginId, "share.capabilities.v1", fun _ => "{}", decodeCapabilities⟩

def presentMethod : PluginMethod ShareRequest ShareResult :=
  ⟨pluginId, "share.present.v1", encodeShareRequest, decodeShareResult⟩

theorem empty_share_invalid :
    ({ : ShareRequest }).valid = false := by decide

end LakeportDevicePlatform.Share
