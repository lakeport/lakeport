import LakeportEffects.Plugin
import LakeportJson.Codec

/-! Versioned local voice-note contract. Native capture/decoder/hardware and owner
authorization remain trusted; the actual frontend command admission is pure. -/
namespace LakeportMediaDevice.Audio
open LakeportEffects LakeportJson

def plugin := "dev.lakeport.media-device"
def ownerEvent := "audio.owner.v1"
def maxBytes := 32768
def maxDurationMs := 8000

structure Capabilities where
  version : Nat
  record : Bool
  playback : Bool
  persistence : Bool
  chooseFile : Bool
  maxBytes : Nat
  maxDurationMs : Nat
  mime : String
  foregroundOnly : Bool
  deriving Repr, DecidableEq

def decodeCapabilities (raw : String) : Option Capabilities := do
  let j ← (Json.parse raw).toOption
  let c ← Capabilities.mk
    <$> (j.getObjValAs? Nat "version").toOption
    <*> (j.getObjValAs? Bool "record").toOption
    <*> (j.getObjValAs? Bool "playback").toOption
    <*> (j.getObjValAs? Bool "persistence").toOption
    <*> (j.getObjValAs? Bool "chooseFile").toOption
    <*> (j.getObjValAs? Nat "maxBytes").toOption
    <*> (j.getObjValAs? Nat "maxDurationMs").toOption
    <*> (j.getObjValAs? String "mime").toOption
    <*> (j.getObjValAs? Bool "foregroundOnly").toOption
  if c.version == 1 && c.maxBytes == maxBytes && c.maxDurationMs == maxDurationMs &&
      c.mime == "audio/mp4" && c.foregroundOnly then some c else none

def capabilities : PluginMethod Unit Capabilities :=
  ⟨plugin, "audio.capabilities.v1", fun _ => "{}", decodeCapabilities⟩

def Capabilities.valid (c : Capabilities) : Bool :=
  c.version == 1 && c.foregroundOnly && c.maxBytes == LakeportMediaDevice.Audio.maxBytes &&
    c.maxDurationMs == LakeportMediaDevice.Audio.maxDurationMs && c.mime == "audio/mp4"

structure File where
  handle : String
  name : String
  mime : String
  byteLength : Nat
  durationMs : Nat
  id : String := ""
  deriving Repr, DecidableEq, Inhabited

def decodeFile (j : Json) : Option File := do
  let f ← File.mk
    <$> (j.getObjValAs? String "handle").toOption
    <*> (j.getObjValAs? String "name").toOption
    <*> (j.getObjValAs? String "mime").toOption
    <*> (j.getObjValAs? Nat "byteLength").toOption
    <*> (j.getObjValAs? Nat "durationMs").toOption
    <*> pure ((j.getObjValAs? String "id").toOption.getD "")
  if !f.handle.isEmpty && f.handle.utf8ByteSize ≤ 128 && f.name.utf8ByteSize ≤ 255 && f.id.utf8ByteSize ≤ 128 && f.mime == "audio/mp4" &&
      f.byteLength > 0 && f.byteLength ≤ maxBytes && f.durationMs > 0 && f.durationMs ≤ maxDurationMs
    then some f else none

inductive Command where
  | record | pauseRecord | resumeRecord | stopRecord | cancelRecord
  | play (handle : String) (volumePermille : Nat := 1000) (ratePermille : Nat := 1000)
  | pausePlay | resumePlay | stopPlay | seek (positionMs : Nat)
  | save (handle : String) | restore | chooseFile
  deriving Repr, DecidableEq

def Command.name : Command → String
  | .record => "record.start" | .pauseRecord => "record.pause" | .resumeRecord => "record.resume"
  | .stopRecord => "record.stop" | .cancelRecord => "record.cancel"
  | .play .. => "play" | .pausePlay => "play.pause" | .resumePlay => "play.resume"
  | .stopPlay => "play.stop" | .seek _ => "play.seek" | .save _ => "note.save" | .restore => "note.restore" | .chooseFile => "note.choose"
def Command.valid : Command → Bool
  | .play h v r => !h.isEmpty && h.utf8ByteSize ≤ 128 && v ≤ 1000 && r ≥ 500 && r ≤ 2000
  | .save h => !h.isEmpty && h.utf8ByteSize ≤ 128
  | .seek n => n ≤ maxDurationMs
  | _ => true
def Command.fields : Command → List (String × Json)
  | .play h v r => [("handle", toJson h), ("volumePermille", toJson v), ("ratePermille", toJson r)]
  | .save h => [("handle", toJson h)]
  | .seek n => [("positionMs", toJson n)]
  | _ => []
def Command.supported (c : Capabilities) : Command → Bool
  | .record | .pauseRecord | .resumeRecord | .stopRecord | .cancelRecord => c.record
  | .save _ | .restore => c.persistence
  | .chooseFile => c.chooseFile
  | _ => c.playback

def admit (caps : Option Capabilities) (owner : String) (command : Command) (g : EffectIdGen) :
    Except PluginError (EffectReq × EffectIdGen) :=
  if owner.isEmpty || owner.utf8ByteSize > 128 || !command.valid then
    .error ⟨.invalidArgs, "Invalid voice-note command"⟩
  else if caps.any (fun c => c.valid && command.supported c) then
    .ok (g.pluginInvoke plugin ("audio." ++ command.name ++ ".v1")
      (Json.mkObj (("owner", toJson owner) :: command.fields)).compress)
  else .error ⟨.unavailable, "Voice-note capability not negotiated"⟩

theorem missing_rejected (owner : String) (command : Command) (g : EffectIdGen)
    (h : (owner.isEmpty || owner.utf8ByteSize > 128 || !command.valid) = false) :
    admit none owner command g = .error ⟨.unavailable, "Voice-note capability not negotiated"⟩ := by
  simp [admit, h]

inductive Event where
  | owner (token : String)
  | recorded (file : File)
  | state (kind : String)
  | progress (positionMs durationMs : Nat)
  | error (code : Nat) (message : String)
  deriving Repr

def decodeEvent (raw : String) : Option Event := do
  let j ← (Json.parse raw).toOption
  if let some owner := (j.getObjValAs? String "owner").toOption then
    if !owner.isEmpty && owner.utf8ByteSize ≤ 128 then some (.owner owner) else none
  else
    let kind ← (j.getObjValAs? String "type").toOption
    if kind == "recorded" then Event.recorded <$> decodeFile j
    else if kind == "progress" then do
      let position ← (j.getObjValAs? Nat "positionMs").toOption
      let duration ← (j.getObjValAs? Nat "durationMs").toOption
      if position ≤ maxDurationMs && duration ≤ maxDurationMs then some (.progress position duration) else none
    else if kind == "error" then do
      let code ← (j.getObjValAs? Nat "code").toOption
      let message ← (j.getObjValAs? String "message").toOption
      if code ≤ 6 then some (.error code message) else none
    else if ["recording", "recordingPaused", "playing", "playbackPaused", "stopped", "ended", "recordingCancelled"].contains kind
      then some (.state kind) else none

def events : PluginStream Unit Event := ⟨plugin, ownerEvent, fun _ => "{}", decodeEvent⟩
end LakeportMediaDevice.Audio
