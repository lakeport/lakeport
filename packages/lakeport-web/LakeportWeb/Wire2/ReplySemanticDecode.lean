import LakeportWeb.Wire2.ReplySemantic
import LakeportWeb.Wire2.ReplyDecode
namespace Lakeport.Web.Wire2.Reply2

def decodeFrame (frame : Wire.Raw.Frame) : Except Structural.Error Message := do
  let fields ← Structural.decodeFrame frame
  check fields

def decode (bytes : Wire.Raw.Bytes) : Except Structural.Error Message := do
  let frame ← (Wire.Raw.decodeCount bytes).mapError Structural.Error.raw
  decodeFrame frame

theorem decode_sound (bytes : Wire.Raw.Bytes) (message : Message)
    (_done : decode bytes = .ok message) : message.fields.valid = true := message.valid

theorem encode_valid (message : Message) (bytes : Wire.Raw.Bytes)
    (_done : encode message = .ok bytes) : message.fields.valid = true := message.valid
end Lakeport.Web.Wire2.Reply2
namespace Lakeport.Web.Wire2.Reply2
@[ext] theorem Message.ext (a b : Message) (h : a.fields = b.fields) : a = b := by
  cases a; cases b; cases h; rfl

theorem check_complete (message : Message) : check message.fields = .ok message := by
  simp only [check, message.valid, dite_true]

theorem decode_encode (message : Message) (bytes : Wire.Raw.Bytes)
    (done : encode message = .ok bytes) : decode bytes = .ok message := by
  have raw := Structural.decode_encode message.fields bytes done
  unfold Structural.decode at raw
  unfold decode decodeFrame
  cases h : Wire.Raw.decodeCount bytes <;> simp_all [Except.mapError,bind,Except.bind,check_complete]

theorem encode_decode (bytes : Wire.Raw.Bytes) (message : Message)
    (done : decode bytes = .ok message) : encode message = .ok bytes := by
  unfold decode at done
  obtain ⟨frame,parsed,rest⟩ := (Lakeport.DataCodec.except_bind_ok _ _ _).mp done
  unfold decodeFrame at rest
  obtain ⟨fields,decoded,checked⟩ := (Lakeport.DataCodec.except_bind_ok _ _ _).mp rest
  have equal := check_sound fields message checked
  apply Structural.encode_decode bytes message.fields
  unfold Structural.decode
  rw [equal]
  cases h : Wire.Raw.decodeCount bytes <;> simp_all [Except.mapError,bind,Except.bind]
end Lakeport.Web.Wire2.Reply2
namespace Lakeport.Web.Wire2.Reply2

theorem header_valid (message : Message) : message.fields.header.valid = true := by
  have h := message.valid
  simp only [Structural.Message.valid, Bool.and_eq_true] at h
  exact h.1.1.1.1

theorem presented_order (message : Message) :
    message.fields.presented.zipIdx.all (fun (cmd,index) =>
      cmd.commitId == message.fields.header.hostDeliveryCommit && cmd.commitId != 0 &&
      cmd.index.toNat == index && message.fields.header.hostDeliveryCommit ≤ message.fields.header.releasedThrough) = true := by
  have h := message.valid
  simp only [Structural.Message.valid, Bool.and_eq_true] at h
  exact h.1.2

theorem encode_succeeds_iff (message : Message) :
    (∃ bytes, encode message = .ok bytes) ↔ frameSize message ≤ Wire.Raw.maxBytes ∧ PayloadAdmitted message :=
  Structural.encode_succeeds_iff message.fields
end Lakeport.Web.Wire2.Reply2
