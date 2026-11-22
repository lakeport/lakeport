import LakeportEffects.Plugin
import LakeportJson.Codec
/-! Typed native video contract over existing plugin/native-view surfaces.
These are executed frontend admission decisions, not proofs of OS decoder or
presentation behavior. Native owner authorization and URL parsing remain trusted. -/
namespace LakeportMediaDevice.Video
open LakeportEffects LakeportJson

def pluginId := "dev.lakeport.media-device"
def viewType := "dev.lakeport.media.video"
def ownerEvent := "media.owner.v1"

structure Capabilities where
  version : Nat
  views : List String
  ownerStream : String
  deriving DecidableEq, Repr

def decodeCapabilities (raw : String) : Option Capabilities := do
  let j ← (Json.parse raw).toOption
  let version ← (j.getObjValAs? Nat "version").toOption
  let views ← (j.getObjValAs? (List String) "views").toOption
  let stream ← (j.getObjValAs? String "ownerStream").toOption
  if version == 1 then some ⟨version, views, stream⟩ else none

def capabilities : PluginMethod Unit Capabilities :=
  ⟨pluginId, "media.capabilities.v1", fun _ => "{}", decodeCapabilities⟩

inductive Source where
  | asset (relative : String)
  | remote (url : String)
  | handle (token : String)
  deriving DecidableEq, Repr, Inhabited

def Source.valid : Source → Bool
  | .asset p => !p.isEmpty && p.utf8ByteSize ≤ 8192 && !p.startsWith "/" &&
      !(p.splitOn "/").any (fun c => c == "." || c == "..") &&
      p.toList.all (fun c => c != '\\' && c != '%' && c != '?' && c != '#' && c.toNat ≥ 32 && c.toNat != 127)
  | .remote u => u.utf8ByteSize ≤ 8192 &&
      ((u.startsWith "https://" && u.length > 8) || (u.startsWith "http://" && u.length > 7)) &&
      u.toList.all (fun c => c.toNat ≥ 32 && c.toNat != 127)
  | .handle h => !h.isEmpty && h.utf8ByteSize ≤ 128

inductive Fit where
  | contain | cover | fill
  deriving DecidableEq, Repr, Inhabited
def Fit.name : Fit → String
  | .contain => "contain" | .cover => "cover" | .fill => "fill"

structure Props where
  owner : String
  id : String
  source : Source
  paused : Bool := true
  muted : Bool := false
  repeats : Bool := false
  controls : Bool := false
  fit : Fit := .contain
  volumePermille : Nat := 1000
  ratePermille : Nat := 1000
  progressMs : Nat := 250
  seek : Option (String × Nat) := none
  deriving DecidableEq, Repr

def Props.valid (p : Props) : Bool :=
  !p.owner.isEmpty && p.owner.utf8ByteSize ≤ 128 && !p.id.isEmpty && p.id.utf8ByteSize ≤ 64 &&
  p.source.valid && p.volumePermille ≤ 1000 && p.ratePermille ≤ 4000 &&
  p.progressMs ≥ 50 && p.progressMs ≤ 5000 && p.seek.all (fun (id, ms) =>
    !id.isEmpty && id.utf8ByteSize ≤ 128 && ms ≤ 86400000)

def Props.encode (p : Props) : String :=
  let source := match p.source with
    | .asset path => [("src", toJson ("asset:/" ++ path))]
    | .remote url => [("src", toJson url)]
    | .handle handle => [("handle", toJson handle)]
  let seek := p.seek.toList.flatMap fun (id, ms) => [("seekId", toJson id), ("seekMillis", toJson ms)]
  (Json.mkObj ([("owner", toJson p.owner), ("id", toJson p.id),
    ("paused", toJson p.paused), ("muted", toJson p.muted), ("repeat", toJson p.repeats),
    ("controls", toJson p.controls), ("fit", toJson p.fit.name),
    ("volumePermille", toJson p.volumePermille), ("ratePermille", toJson p.ratePermille),
    ("progressMs", toJson p.progressMs)] ++ source ++ seek)).compress

def supports (caps : Option Capabilities) : Bool := caps.any fun c =>
  c.version == 1 && c.views.contains viewType && c.ownerStream == ownerEvent

/-- Use successful props only after capability and native owner negotiation.
The host still authorizes the owner and performs actual OS operation admission. -/
def admit (caps : Option Capabilities) (p : Props) : Except PluginError String :=
  if !p.valid then .error ⟨.invalidArgs, "Invalid native video properties"⟩
  else if supports caps then .ok p.encode
  else .error ⟨.unavailable, "Native video capability not negotiated"⟩

inductive Event where
  | owner (token : String)
  | view (id kind : String) (fields : Json)

def decodeEvent (raw : String) : Option Event := do
  let j ← (Json.parse raw).toOption
  match (j.getObjValAs? String "owner").toOption with
  | some token => if token.isEmpty || token.utf8ByteSize > 128 then none else some (.owner token)
  | none => do
    let id ← (j.getObjValAs? String "id").toOption
    let kind ← (j.getObjValAs? String "type").toOption
    if id.isEmpty || id.utf8ByteSize > 64 ||
        !["loadStart", "load", "progress", "playing", "paused", "waiting", "buffered", "end", "seeked", "error", "renderingStart"].contains kind then none
    else some (.view id kind j)

def events : PluginStream Unit Event := ⟨pluginId, ownerEvent, fun _ => "{}", decodeEvent⟩

theorem invalid_rejected (caps : Option Capabilities) (p : Props) (h : p.valid = false) :
    admit caps p = .error ⟨.invalidArgs, "Invalid native video properties"⟩ := by simp [admit, h]

theorem missing_capability_rejected (p : Props) (h : p.valid = true) :
    admit none p = .error ⟨.unavailable, "Native video capability not negotiated"⟩ := by
  simp [admit, supports, h]

end LakeportMediaDevice.Video
