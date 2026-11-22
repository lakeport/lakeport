import LakeportWeb.Wire2.Reply2
namespace Lakeport.Web.Wire2.Snapshot
open Wire.Raw
structure Binding where
  hostEpoch : Wire.Request.HostEpoch UInt32
  requestSeq : UInt32
  generation : UInt32
  presentationCommit : UInt32
  appCommit : UInt32
  count : UInt32
  imageBytes : UInt32
  deriving Repr, DecidableEq
structure Message where
  binding : Binding
  images : List Bytes
  deriving Repr, DecidableEq
inductive Error where
  | invalidSchema | invalidRecord | count | imageBytes | pack (reason : Pack.Error) | raw (reason : Wire.Raw.Error)
  deriving Repr, DecidableEq

def byteTotal (images : List Bytes) : Nat := (images.map List.length).sum

def headerRecord (b : Binding) : Record :=
  ⟨0x2700,[b.hostEpoch.owner,b.hostEpoch.lifetime,b.hostEpoch.reload,b.requestSeq,
    b.generation,b.presentationCommit,b.appCommit,b.count,b.imageBytes],[],none⟩
def imageRecord (image : Bytes) : Except Error Record := do
  let p ← (Pack.encode image).mapError Error.pack
  pure ⟨0x2701,p.byteLength :: p.words,[],none⟩
def frameSize (message : Message) : Nat :=
  16 + recordSize (headerRecord message.binding) +
    (message.images.map (fun b => Reply2.Structural.packedRecordSize 1 b.length)).sum

def encode (message : Message) : Except Error Bytes := do
  if message.binding.count.toNat ≠ message.images.length then .error .count else
  if message.binding.imageBytes.toNat ≠ byteTotal message.images then .error .imageBytes else
  if frameSize message > Wire.Raw.maxBytes then .error (.raw .tooLarge) else
  let records ← message.images.mapM imageRecord
  (Wire.Raw.encode ⟨3,headerRecord message.binding :: records⟩).mapError Error.raw

/-- Absence has no frame; present empty has its complete header frame. -/
def encodeOptional : Option Message → Except Error Bytes
  | none => .ok []
  | some message => encode message
end Lakeport.Web.Wire2.Snapshot
