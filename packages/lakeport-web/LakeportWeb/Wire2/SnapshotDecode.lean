import LakeportWeb.Wire2.Snapshot
namespace Lakeport.Web.Wire2.Snapshot
open Wire.Raw

def parseHeader (r : Record) : Except Error Binding :=
  match r.tag,r.numbers,r.texts,r.payload with
  | 0x2700,[owner,lifetime,reload,seq,gen,commit,app,count,total],[],none =>
      .ok ⟨⟨owner,lifetime,reload⟩,seq,gen,commit,app,count,total⟩
  | _,_,_,_ => .error .invalidRecord

def parseImage (r : Record) : Except Error Bytes :=
  match r.tag,r.numbers,r.texts,r.payload with
  | 0x2701,length::words,[],none => (Pack.decode ⟨length,words⟩).mapError Error.pack
  | _,_,_,_ => .error .invalidRecord

def decodeFrame (frame : Frame) : Except Error Message := do
  if frame.schemaVersion != 3 then .error .invalidSchema else
  match frame.records with
  | [] => .error .invalidRecord
  | r::rest => do
      let binding ← parseHeader r
      let images ← rest.mapM parseImage
      if binding.count.toNat ≠ images.length then .error .count else
      if binding.imageBytes.toNat ≠ byteTotal images then .error .imageBytes else
      pure ⟨binding,images⟩

def decode (bytes : Bytes) : Except Error Message := do
  let frame ← (Wire.Raw.decodeCount bytes).mapError Error.raw
  decodeFrame frame

def decodeOptional (bytes : Bytes) : Except Error (Option Message) :=
  if bytes.isEmpty then .ok none else do pure (some (← decode bytes))
end Lakeport.Web.Wire2.Snapshot
