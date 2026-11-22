import LakeportEffects.Plugin
/-! Versioned binary HTTP contract. No LP2 tags change. Host TLS/network execution
is trusted; these proofs cover the actual pure codecs/admission functions only. -/
namespace LakeportTransport
open LakeportEffects

def pluginId := "dev.lakeport.transport"

structure Request where
  id : String
  method : HttpMethod := .get
  url : String
  headers : List (String × String) := []
  bodyBase64 : String := ""
  timeoutMs : Nat := 30000
  maxBytes : Nat := 8388608
  followRedirects : Bool := false
  deriving Repr, DecidableEq, Inhabited

structure Response where
  status : Nat
  url : String
  headers : List (String × String)
  bodyBase64 : String
  deriving Repr, DecidableEq, Inhabited

def encodeRequest (r : Request) : String :=
  WirePack.packPair r.id <| WirePack.packPair r.method.asString <|
  WirePack.packPair r.url <| WirePack.packPair (WirePack.encodeHeaders r.headers) <|
  WirePack.packPair r.bodyBase64 <| WirePack.packPair (toString r.timeoutMs) <|
  WirePack.packPair (toString r.maxBytes) <|
  WirePack.packPair (if r.followRedirects then "follow" else "error") "omit"

def encodeResponse (r : Response) : String :=
  WirePack.packPair (Nat.repr r.status) <| WirePack.packPair r.url <|
  WirePack.packPair (WirePack.encodeHeaders r.headers) r.bodyBase64

def decodeResponse (s : String) : Option Response := do
  let (status, rest) ← WirePack.unpackPair s
  let (url, rest) ← WirePack.unpackPair rest
  let (headers, body) ← WirePack.unpackPair rest
  return ⟨← parseDecimalNat? status, url, ← WirePack.decodeHeaders headers, body⟩

theorem response_roundtrip (r : Response) : decodeResponse (encodeResponse r) = some r := by
  cases r
  simp [decodeResponse, encodeResponse, WirePack.unpackPair_packPair,
    parseDecimalNat?_repr, WirePack.decodeHeaders_encodeHeaders]

/-- Capability strings must match a known complete token; malformed/unknown probes
never enable this contract. Probe again after reconnect or host replacement. -/
def admits (capabilities : String) : Bool := capabilities == "http-binary.v1"
theorem old_host_rejected : admits "" = false := rfl
theorem known_host_admitted : admits "http-binary.v1" = true := rfl

def requestMethod : PluginMethod Request Response where
  pluginId := pluginId
  method := "request.v1"
  encodeReq := encodeRequest
  decodeResp := decodeResponse

def capabilitiesMethod : PluginMethod Unit String where
  pluginId := pluginId
  method := "capabilities.v1"
  encodeReq := fun _ => ""
  decodeResp := some

def cancelMethod : PluginMethod String Bool where
  pluginId := pluginId
  method := "cancel.v1"
  encodeReq := id
  decodeResp := fun s => if s = "0" then some false else if s = "1" then some true else none

/-- Callers cannot issue through this guarded helper until the frontend understands
and the operational host advertises the same version. Direct raw effect creation
is outside this helper's guarantee. -/
def admitsMethod (cap : String) (method : HttpMethod) : Bool :=
  admits cap || (cap == "http-binary-get-head-post-put-delete-options.v1" && method != .patch)

def admittedRequest (cap : String) (g : EffectIdGen) (r : Request) : Option (EffectReq × EffectIdGen) :=
  if admitsMethod cap r.method then some (requestMethod.invoke g r) else none

theorem unsupported_admission (g : EffectIdGen) (r : Request) :
    admittedRequest "" g r = none := by
  simp [admittedRequest, admitsMethod, admits]

theorem productive_admission (g : EffectIdGen) (r : Request) :
    admittedRequest "http-binary.v1" g r = some (requestMethod.invoke g r) := rfl

theorem missing_host_settles (id : Nat) (msg : String) :
    requestMethod.settle? id (.pluginError id .unsupportedPlatform msg) =
      some (.rejected ⟨.unsupportedPlatform, msg⟩) :=
  PluginMethod.settle?_unsupported _ _ _
end LakeportTransport
