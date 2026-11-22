import LakeportTransport.Binary
import LakeportEffects.Codec
/-! Versioned pull contract: frontend descriptors precede host advertisement.
Only hosts returning the exact stream capability admit this protocol. No LP2 ABI
or old capability meaning changes. Native streaming remains separately evidenced. -/
namespace LakeportTransport.Stream
open LakeportEffects
/-- Canonical envelope allowance after LPDT/plugin and scoped JSON overhead. -/
def chunkWireBudget : Nat := 785280

theorem chunkWireBudget_from_effectLimits :
    chunkWireBudget = 3 * ((effectLimits.maxBytes - 1024 - 512) / 4) := by decide
structure Opened where
  handle : String
  status : Nat
  url : String
  headers : List (String × String)
  deriving Repr, DecidableEq, Inhabited
structure Chunk where
  offset : Nat
  eof : Bool
  bodyBase64 : String
  deriving Repr, DecidableEq, Inhabited
structure Read where
  handle : String
  maxBytes : Nat := 262144
  deriving Repr, DecidableEq, Inhabited

def decodeOpened (raw : String) : Option Opened := do
  let (handle, rest) ← WirePack.unpackPair raw
  let (status, rest) ← WirePack.unpackPair rest
  let (url, headers) ← WirePack.unpackPair rest
  return ⟨handle, ← parseDecimalNat? status, url, ← WirePack.decodeHeaders headers⟩
def encodeChunk (c : Chunk) : String :=
  WirePack.packPair (Nat.repr c.offset) (WirePack.packPair (if c.eof then "1" else "0") c.bodyBase64)
def decodeChunk (raw : String) : Option Chunk := do
  let (offset, rest) ← WirePack.unpackPair raw
  let (eof, body) ← WirePack.unpackPair rest
  let eof ← if eof = "1" then some true else if eof = "0" then some false else none
  return ⟨← parseDecimalNat? offset, eof, body⟩

theorem chunk_roundtrip (c : Chunk) : decodeChunk (encodeChunk c) = some c := by
  cases c with
  | mk offset eof body => cases eof <;>
    simp [encodeChunk, decodeChunk, WirePack.unpackPair_packPair, parseDecimalNat?_repr]

def capability : PluginMethod Unit String :=
  ⟨pluginId, "capabilities.stream.v1", fun _ => "", some⟩
def openStream : PluginMethod Request Opened :=
  ⟨pluginId, "open.stream.v1", encodeRequest, decodeOpened⟩
def readStream : PluginMethod Read Chunk :=
  ⟨pluginId, "read.stream.v1", fun r => WirePack.packPair r.handle (toString r.maxBytes), decodeChunk⟩
def closeStream : PluginMethod String Bool :=
  ⟨pluginId, "close.stream.v1", id, fun raw => if raw = "1" then some true else if raw = "0" then some false else none⟩
def admits (raw : String) : Bool := raw == "http-pull.v1"

def admitsMethod (raw : String) (method : HttpMethod) : Bool :=
  admits raw || (raw == "http-pull-get-head-post-put-delete-options.v1" && method != .patch)

def admittedOpen (advertisement : String) (g : EffectIdGen) (r : Request) : Option (EffectReq × EffectIdGen) :=
  if admitsMethod advertisement r.method then some (openStream.invoke g r) else none

theorem old_host_rejected (g : EffectIdGen) (r : Request) : admittedOpen "http-binary.v1" g r = none := by simp [admittedOpen, admitsMethod, admits]
theorem productive_open (g : EffectIdGen) (r : Request) :
    admittedOpen "http-pull.v1" g r = some (openStream.invoke g r) := rfl

structure Cursor where
  offset : Nat := 0
  limit : Nat := 8388608
  closed : Bool := false
  deriving Repr, DecidableEq, Inhabited

/-- Client executes this admission before appending bytes. Reject stale/repeated
chunks, oversized reads, total overflow, empty nonterminals and data-bearing EOF. -/
def accept (s : Cursor) (chunk : Chunk) : Option Cursor :=
  if s.closed || chunk.offset != s.offset then none else
  match decodeBase64 chunk.bodyBase64 with
  | none => none
  | some bytes =>
    if _bound : s.offset + bytes.size ≤ s.limit then
      if bytes.size > chunkWireBudget || (chunk.eof && !bytes.isEmpty) || (!chunk.eof && bytes.isEmpty) then none
      else some { s with offset := s.offset + bytes.size, closed := chunk.eof }
    else none

theorem accept_bounded (s : Cursor) (chunk : Chunk) (next : Cursor)
    (h : accept s chunk = some next) : next.offset ≤ next.limit := by
  unfold accept at h
  split at h
  · contradiction
  · split at h
    · contradiction
    · split at h
      · rename_i bound
        split at h
        · contradiction
        · cases h; exact bound
      · contradiction

theorem closed_rejects (s : Cursor) (chunk : Chunk) : accept { s with closed := true } chunk = none := by
  simp [accept]
example : accept {} ⟨0, false, "AAEC"⟩ = some ⟨3, 8388608, false⟩ := by decide
example : accept ⟨3, 8388608, false⟩ ⟨0, false, "AAEC"⟩ = none := by decide
example : accept ⟨3, 8388608, false⟩ ⟨3, true, ""⟩ = some ⟨3, 8388608, true⟩ := by decide
example : accept ⟨0, 2, false⟩ ⟨0, false, "AAEC"⟩ = none := by decide
end LakeportTransport.Stream
