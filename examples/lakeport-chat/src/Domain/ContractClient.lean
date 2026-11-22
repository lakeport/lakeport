import HarborContract.Api
namespace Harbor.Contract.Client
open LakeportEffects

/-- Each published version has an actual client encoder/decoder. No wildcard version case:
adding a version fails client compilation until its implementation is supplied. -/
structure Handler (v : Version) where
  encode : Request v → String
  decode : String → Option (Response v)

def handler : (v : Version) → Handler v
  | .v1 => ⟨V1.encodeRequest, V1.decodeResponse⟩
  | .v2 => ⟨Wire.encode, Wire.decode⟩

/-- Existing UI uses the V2 data model. A V1-only backend remains offline. -/
def accepts (a : Advertisement) : Bool := a.versions.contains .v2

/-- Exhaustive mapping keeps every V2 command's capability requirement reviewable. -/
def required : Wire.Frame → Option Capability
  | .send _ _ thread _ _ _ => if thread.isEmpty then none else some .threads
  | .threadNew .. => some .threads
  | .postNew .. => some .forum
  | .toggleReact .. => some .reactions
  | .togglePin .. => some .pins
  | .toggleSolved .. => some .solved
  | .typing .. => some .typing
  | .user .. | .guild .. | .chan .. | .msg .. | .thread .. | .react .. | .pin ..
  | .solved .. | .ack .. | .presence .. | .error .. | .pong | .sub .. | .ping => none

def isCommand : Wire.Frame → Bool
  | .send .. | .threadNew .. | .postNew .. | .toggleReact .. | .togglePin ..
  | .toggleSolved .. | .typing .. | .sub .. | .ping => true
  | .user .. | .guild .. | .chan .. | .msg .. | .thread .. | .react .. | .pin ..
  | .solved .. | .ack .. | .presence .. | .error .. | .pong => false

structure Gate where
  advertisement : Option Advertisement := none
  pending : Option Nat := none
  deferred : List EffectReq := []
  probingLegacy : Bool := false
  error : String := "Backend capabilities have not been negotiated"
  deriving Repr

def Gate.ready (g : Gate) : Bool := g.advertisement.any accepts

def Gate.permitsFrame (g : Gate) (body : String) : Bool :=
  match g.advertisement, Wire.decode body with
  | some a, some frame => accepts a && isCommand frame && ((required frame).all a.capabilities.contains)
  | _, _ => false

/-- Apply the same gate to queued retries, direct HTTP actions and socket actions. -/
def Gate.permits (g : Gate) : EffectReq → Bool
  | .wsConnect .. | .httpGet .. => g.ready
  | .httpPost _ _ body | .wsSend _ _ body => g.permitsFrame body
  | .httpRequest .. | .httpStream .. | .wsSendBytes .. => false
  | _ => true

/-- A reconnect replaces the previous negotiation. Reuse the bootstrap request identity for
capability discovery; the bootstrap itself is held until that request completes. -/
def Gate.prepare (g : Gate) (endpoint : String) (effects : List EffectReq) : Gate × List EffectReq :=
  let bootstrap := effects.find? fun
    | .httpGet _ url => (url.splitOn "/api/bootstrap").length > 1
    | _ => false
  match bootstrap with
  | some (.httpGet id _) =>
    let held := effects.filter fun
      | .httpGet .. | .wsConnect .. => true
      | _ => false
    let retained := effects.filter fun
      | .httpGet .. | .wsConnect .. | .httpPost .. | .wsSend .. => false
      | .httpRequest .. | .httpStream .. | .wsSendBytes .. => false
      | _ => true
    ({ advertisement := none, pending := some id, deferred := held, error := "Checking backend capabilities" },
      retained ++ [.httpGet id (endpoint ++ "/api/capabilities")])
  | _ => (g, effects.filter g.permits)

/-- Legacy bootstrap recognition checks every nonblank line, including a V2-only USER record.
It grants baseline messages only; no optional capability is inferred from existing data. -/
def legacyAdvertisement (body : String) : Option Advertisement := do
  let lines := (Wire.splitSep '\n' body.toList).filter (fun cs => !cs.isEmpty)
  let frames ← lines.mapM (fun cs => Wire.decode (String.ofList cs))
  if frames.any (fun | .user .. => true | _ => false) then
    some ⟨[.v2], []⟩
  else none

def Gate.complete (g : Gate) (id status : Nat) (body : String) (freshId : Nat) : Gate × List EffectReq :=
  if g.pending != some id then (g, []) else
    if status == 404 && !g.probingLegacy then
      match g.deferred.find? (fun | .httpGet .. => true | _ => false) with
      | some (.httpGet _ url) =>
        ({ g with pending := some freshId, probingLegacy := true,
                  error := "Checking legacy backend protocol" }, [.httpGet freshId url])
      | _ => ({ error := "Missing bootstrap for legacy negotiation" }, [])
    else
      let ok := status >= 200 && status < 300
      let a := if !ok then none else if g.probingLegacy then legacyAdvertisement body
        else parseAdvertisement (Wire.decodeFields body)
      match a with
      | some a =>
        if accepts a then
          let next : Gate := { advertisement := some a, error := "" }
          let deferred := if g.probingLegacy then g.deferred.filter (fun | .httpGet .. => false | _ => true)
            else g.deferred
          (next, deferred.filter next.permits)
        else ({ error := "Backend does not support lp1v2" }, [])
      | none => ({ error := "Missing, unknown or invalid backend capabilities" }, [])
end Harbor.Contract.Client
