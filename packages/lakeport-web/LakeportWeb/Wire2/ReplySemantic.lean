import LakeportWeb.Wire2.Productivity
namespace Lakeport.Web.Wire2.Reply2
open Structural

/-- Semantic constraints on the current public header. Readiness is producer-owned. -/
def Structural.Header.valid (h : Header) : Bool :=
  h.releasedThrough ≤ h.hostDeliveryCommit &&
  (match h.held with
   | none => h.phase != .awaitAck
   | some held =>
     (h.phase == .awaitAck || h.phase == .awaitRemountAck) &&
     held.commitId == h.hostDeliveryCommit &&
     (held.count == 0 || h.releasedThrough < held.commitId)) &&
  (h.undispatched.isNone || h.phase == .retired) &&
  (match h.outcome with
   | .committed => h.phase == .awaitAck
   | .presented => h.phase == .idle
   | .remounting => h.phase == .awaitRemountAck
   | .retired => h.phase == .retired
   | .noCommit _ => h.phase == .idle ||
       (h.phase == .awaitAck && match h.held with | some held => held.count == 0 | none => false))

/-- App metadata and readiness retain arbitrary adapter/producer domains. An initial
    descriptor is never accompanied by released commands. -/
def Structural.Message.valid (m : Structural.Message) : Bool :=
  m.header.valid &&
  (match m.header.outcome with
   | .presented | .retired => m.ops.isEmpty
   | .noCommit _ => m.ops.isEmpty == (m.header.phase == .idle)
   | _ => true) &&
  (m.presented.isEmpty || m.header.outcome == .presented) &&
  m.presented.zipIdx.all (fun (cmd,index) =>
    cmd.commitId == m.header.hostDeliveryCommit && cmd.commitId != 0 &&
    cmd.index.toNat == index && m.header.hostDeliveryCommit ≤ m.header.releasedThrough) &&
  (m.appInfo.isNone || m.presented.isEmpty)

/-- Public semantic messages cannot be constructed without a kernel checked witness. -/
structure Message where
  fields : Structural.Message
  valid : fields.valid = true
  deriving Repr

def check (fields : Structural.Message) : Except Structural.Error Message :=
  if h : fields.valid = true then .ok ⟨fields,h⟩ else .error .invalidHeader

def encode (message : Message) : Except Structural.Error Wire.Raw.Bytes := Structural.encode message.fields
def frameSize (message : Message) : Nat := Structural.frameSize message.fields
def PayloadAdmitted (message : Message) : Prop := Structural.PayloadAdmitted message.fields

theorem check_sound (fields : Structural.Message) (message : Message)
    (done : check fields = .ok message) : message.fields = fields := by
  unfold check at done
  split at done <;> cases done
  rfl

theorem check_refuses (fields : Structural.Message) (invalid : fields.valid = false) :
    check fields = .error .invalidHeader := by simp [check,invalid]

theorem encode_productive (message : Message) (fit : frameSize message ≤ Wire.Raw.maxBytes)
    (payload : PayloadAdmitted message) : ∃ bytes, encode message = .ok bytes :=
  Structural.encode_productive message.fields fit payload

end Lakeport.Web.Wire2.Reply2
namespace Lakeport.Web.Wire2.Reply2
 theorem encode_size_exact (message : Message) (bytes : Wire.Raw.Bytes)
    (done : encode message = .ok bytes) : bytes.length = frameSize message ∧ bytes.length ≤ Wire.Raw.maxBytes :=
  Structural.encode_size_exact message.fields bytes done
end Lakeport.Web.Wire2.Reply2
