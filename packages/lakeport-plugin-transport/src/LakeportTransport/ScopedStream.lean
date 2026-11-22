import LakeportTransport.Stream
import LakeportEffects.Codec
import LakeportJson.Codec
/-! Negotiated scoped stream v2. Resource JSON shape1 is used without changing
unscoped stream v1. Native lookup/lifetime enforcement remains a separate host
obligation. Client checks below execute before accepting returned bytes. -/
namespace LakeportTransport.ScopedStream
open LakeportEffects LakeportJson
structure Owner where
  epoch : String
  maxHandles : Nat
  maxReadBytes : Nat
  maxBufferedBytes : Nat
  deriving Repr, DecidableEq, Inhabited
structure Resource where
  ownerEpoch : String
  id : String
  mime : String
  byteLength : Option Nat
  deriving Repr, DecidableEq, Inhabited
structure Opened where
  resource : Resource
  status : Nat
  url : String
  headers : List (String × String)
  deriving Repr, DecidableEq, Inhabited
structure Open where
  ownerEpoch : String
  request : Request
  deriving Repr, DecidableEq, Inhabited
structure Read where
  ownerEpoch : String
  id : String
  offset : Nat
  maxBytes : Nat := 262144
  deriving Repr, DecidableEq, Inhabited
structure Release where
  ownerEpoch : String
  id : String
  deriving Repr, DecidableEq, Inhabited
structure Chunk where
  ownerEpoch : String
  id : String
  offset : Nat
  dataBase64 : String
  eof : Bool
  deriving Repr, DecidableEq, Inhabited

/-- Deployment policy derived from canonical 1MiB effect admission. Reserve 1KiB
for LPDT/plugin envelopes, then 512 bytes for scoped JSON metadata before base64.
Hosts advertise the resulting read budget; owner buffer limits still apply. -/
def wireBudget : Nat := effectLimits.maxBytes - 1024
def readBudget : Nat := 3 * ((wireBudget - 512) / 4)

private def maxWireInteger : Nat := 9007199254740991

private def object (fields : List (String × Json)) : String := (Json.mkObj fields).compress
private def exact (j : Json) (keys : List String) : Bool :=
  match j with
  | .obj fields => fields.size == keys.length && keys.all (fun key => (fields.toList.filter (fun field => field.1 == key)).length == 1)
  | _ => false
private def field (j : Json) (α : Type) [FromJson α] (key : String) : Option α := (j.getObjValAs? α key).toOption
private def parse (raw : String) : Option Json :=
  if raw.utf8ByteSize > wireBudget then none else (Json.parse raw).toOption
private def uuid (s : String) : Bool :=
  s.length == 36 && s.toList.zipIdx.all (fun (c,i) =>
    if [8,13,18,23].contains i then c == '-' else
      ('0' ≤ c && c ≤ '9') || ('a' ≤ c && c ≤ 'f') || ('A' ≤ c && c ≤ 'F'))
private def opaqueId (s : String) : Bool :=
  !s.isEmpty && s.length ≤ 128 && s.toList.all (fun c => c.toNat < 128 && (c.isAlphanum || c == '-' || c == '_'))
private def mime (s : String) : Bool :=
  !s.isEmpty && s.utf8ByteSize ≤ 255 && s.toList.all (fun c => c != '\r' && c != '\n' && c != '\x00')

def decodeOwner (raw : String) : Option Owner := do
  let j ← parse raw
  if !exact j ["schema","ownerEpoch","maxHandles","maxReadBytes","maxBufferedBytes"] then none else do
  if (← field j String "schema") != "lakeport.http.owner/2" then none else do
  let epoch ← field j String "ownerEpoch"
  let handles ← field j Nat "maxHandles"
  let read ← field j Nat "maxReadBytes"
  let buffered ← field j Nat "maxBufferedBytes"
  if !uuid epoch || handles == 0 || handles > 64 || read == 0 || read > readBudget || buffered == 0 || buffered > 16777216 then none
  else some ⟨epoch, handles, read, buffered⟩

def decodeResource (j : Json) : Option Resource := do
  if !exact j ["schema","ownerEpoch","id","kind","mime","byteLength"] then none else do
  if (← field j String "schema") != "lakeport.resource/1" || (← field j String "kind") != "stream" then none else do
  let epoch ← field j String "ownerEpoch"
  let id ← field j String "id"
  let contentType ← field j String "mime"
  let length ← field j (Option Nat) "byteLength"
  if !uuid epoch || !opaqueId id || !mime contentType || length.any (fun n => n > maxWireInteger) then none
  else some ⟨epoch, id, contentType, length⟩

def decodeOpened (raw : String) : Option Opened := do
  let j ← parse raw
  if !exact j ["schema","resource","status","url","headers"] then none else do
  if (← field j String "schema") != "lakeport.http.opened/2" then none else do
  let resource ← (j.getObjVal? "resource").toOption >>= decodeResource
  let status ← field j Nat "status"
  if status < 100 || status > 599 then none else
    return ⟨resource, status, ← field j String "url", ← field j (List (String × String)) "headers"⟩

def encodeOpen (r : Open) : String := object [
  ("schema", toJson "lakeport.http.open/2"), ("ownerEpoch", toJson r.ownerEpoch), ("request", toJson (encodeRequest r.request))]
def encodeRead (r : Read) : String := object [
  ("schema", toJson "lakeport.resource.read/1"), ("ownerEpoch", toJson r.ownerEpoch), ("id", toJson r.id),
  ("offset", toJson r.offset), ("maxBytes", toJson r.maxBytes)]
def encodeRelease (r : Release) : String := object [
  ("schema", toJson "lakeport.resource.release/1"), ("ownerEpoch", toJson r.ownerEpoch), ("id", toJson r.id)]
def decodeChunk (raw : String) : Option Chunk := do
  let j ← parse raw
  if !exact j ["schema","ownerEpoch","id","offset","dataBase64","eof"] then none else do
  if (← field j String "schema") != "lakeport.resource.chunk/1" then none else do
  let owner ← field j String "ownerEpoch"
  let id ← field j String "id"
  let data ← field j String "dataBase64"
  let offset ← field j Nat "offset"
  if !uuid owner || !opaqueId id || data.utf8ByteSize > (wireBudget - 512) || offset > maxWireInteger then none else
    return ⟨owner, id, offset, data, ← field j Bool "eof"⟩

def capabilities : PluginMethod Unit String := ⟨pluginId, "capabilities.scoped.stream.v2", fun _ => "", some⟩
def ownerSession : PluginStream Unit Owner := ⟨pluginId, "owner.stream.v2", fun _ => "", decodeOwner⟩
def openStream : PluginMethod Open Opened := ⟨pluginId, "open.scoped.stream.v2", encodeOpen, decodeOpened⟩
def readStream : PluginMethod Read Chunk := ⟨pluginId, "read.scoped.stream.v2", encodeRead, decodeChunk⟩
def releaseStream : PluginMethod Release Bool :=
  ⟨pluginId, "release.scoped.stream.v2", encodeRelease, fun s => if s = "1" then some true else if s = "0" then some false else none⟩

def admitsMethod (raw : String) (method : HttpMethod) : Bool :=
  raw == "http-pull-owned.v2" || (raw == "http-pull-owned-get-head-post-put-delete-options.v2" && method != .patch)

def admittedOpen (cap : String) (owner : Owner) (g : EffectIdGen) (r : Open) : Option (EffectReq × EffectIdGen) :=
  if !admitsMethod cap r.request.method || r.ownerEpoch != owner.epoch || !uuid owner.epoch ||
      (encodeOpen r).utf8ByteSize > wireBudget then none
  else
    let result := openStream.invoke g r
    match encodeEffectReqBytes result.1 with
    | .error _ => none
    | .ok _ => some result

/-- Actual executed admission witnesses successful canonical effect encoding. -/
theorem admittedOpen_encodable (cap : String) (owner : Owner) (g : EffectIdGen)
    (r : Open) (result : EffectReq × EffectIdGen)
    (h : admittedOpen cap owner g r = some result) :
    ∃ bytes, encodeEffectReqBytes result.1 = .ok bytes := by
  unfold admittedOpen at h
  split at h
  · contradiction
  · dsimp only at h
    split at h
    · contradiction
    · rename_i bytes he
      cases h
      exact ⟨bytes, he⟩

structure Cursor where
  owner : Owner
  resource : Resource
  base : Stream.Cursor := {}
  active : Bool := true
  deriving Repr, DecidableEq, Inhabited

def start (owner : Owner) (opened : Opened) (limit : Nat) : Option Cursor :=
  if opened.resource.ownerEpoch != owner.epoch || !uuid owner.epoch || !opaqueId opened.resource.id then none
  else some ⟨owner, opened.resource, { limit }, true⟩

private def admittedChunk (s : Cursor) (r : Read) (chunk : Chunk) : Option Stream.Chunk := do
  if r.ownerEpoch != s.owner.epoch || r.id != s.resource.id || chunk.ownerEpoch != s.owner.epoch ||
      chunk.id != s.resource.id || r.offset != s.base.offset || chunk.offset != r.offset ||
      r.maxBytes == 0 || r.maxBytes > s.owner.maxReadBytes || r.maxBytes > s.owner.maxBufferedBytes || r.maxBytes > readBudget then none else do
  let bytes ← decodeBase64 chunk.dataBase64
  if bytes.size > r.maxBytes then none else some ⟨chunk.offset, chunk.eof, chunk.dataBase64⟩

/-- Execute this client admission before consuming bytes. String equality here is
client correlation, not native authorization; hosts must bind ID to native scope. -/
def accept (s : Cursor) (r : Read) (chunk : Chunk) : Option Cursor :=
  if !s.active then none else do
  let chunk ← admittedChunk s r chunk
  let next ← Stream.accept s.base chunk
  return { s with base := next, active := !next.closed }

def revoke (s : Cursor) : Cursor := { s with active := false, base := { s.base with closed := true } }

theorem revoked_rejects (s : Cursor) (r : Read) (c : Chunk) : accept (revoke s) r c = none := by
  simp [accept, revoke]

theorem accept_bounded (s : Cursor) (r : Read) (c : Chunk) (next : Cursor)
    (h : accept s r c = some next) : next.base.offset ≤ next.base.limit := by
  unfold accept at h
  split at h
  · contradiction
  · cases hc : admittedChunk s r c with
    | none => simp [hc] at h
    | some chunk =>
      simp only [hc] at h
      change (Stream.accept s.base chunk).bind (fun advanced =>
        some { s with base := advanced, active := !advanced.closed }) = some next at h
      simp only [Option.bind] at h
      cases hn : Stream.accept s.base chunk with
      | none => simp [hn] at h
      | some advanced =>
        simp only [hn, Option.some.injEq] at h
        cases h
        exact Stream.accept_bounded _ _ _ hn
end LakeportTransport.ScopedStream
