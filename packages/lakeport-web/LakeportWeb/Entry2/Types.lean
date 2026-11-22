import LakeportWeb.Wire2.ReplySemanticDecode
import LakeportWeb.Wire2.ModelRejectX
namespace Lakeport.Web.Entry2
open Lakeport Host.Renderer Wire2

structure Caps where
  publicCap : UInt32
  heldCap : UInt32
structure Outputs where
  publicBytes : Wire.Raw.Bytes
  heldBytes : Wire.Raw.Bytes
structure Adapter (Meta Ref CE IE : Type) where
  metadata : Meta → Except Model.Error Reply2.Structural.Metadata
  rejection : Session2.Reject Ref CE IE → Except Model.Error RejectX.Reason
structure Projected where
  publicMessage : Reply2.Message
  snapshot : Option Snapshot.Message
structure Needs where
  needPublic : Nat
  needHeld : Nat
  deriving Repr, DecidableEq
structure Needs32 where
  publicWord : UInt32
  heldWord : UInt32
  deriving Repr, DecidableEq

inductive EncoderDiagnostic where
  | shape (error : Model.Error)
  | projection (error : Model.Error)
  | reply (error : Reply2.Structural.Error)
  | snapshot (error : Snapshot.Error)
inductive Terminal (Ref CE IE : Type) where
  | fault (fault : Session2.Fault CE)
  | encoder (diagnostic : EncoderDiagnostic)
  | rejectionMapping (reason : Session2.Reject Ref CE IE) (error : Model.Error)
  | requestMapping (error : Request2.Error)
inductive Result (spec : Session2.Spec D Msg Meta Ref CE IE E F C) where
  | preflight
  | undecoded (error : Request2.Error) (wire : Reject.RequestDecode)
  | refused (reason : Session2.Reject Ref CE IE) (wire : RejectX.Reason)
  | installed (candidate : Session2.Prepared spec) (outputs : Outputs)
  | terminal (cause : Terminal Ref CE IE)

def allowed (caps : Caps) : Bool :=
  decide (56 ≤ caps.publicCap.toNat ∧ caps.publicCap.toNat ≤ Wire.Raw.maxBytes ∧
    caps.heldCap.toNat ≤ Wire.Raw.maxBytes)
def fixedBytes (reason : RejectX.Reason) : Wire.Raw.Bytes :=
  Wire.Raw.encodeBody (RejectX.frame reason)

variable {D Msg Meta Ref CE IE : Type} {spec : Session2.Spec D Msg Meta Ref CE IE E F C}

def Result.state (prior : Session2.State spec) : Result spec → Session2.State spec
  | .installed candidate _ => .ready candidate.next
  | _ => prior

def Result.core (prior : Session2.State spec) : Result spec → Option (Session2.Delivery spec)
  | .preflight => some (.preflight prior)
  | .undecoded .. => none
  | .refused reason _ => some (.rejected prior reason)
  | .installed candidate _ => some (.installed candidate)
  | .terminal (.fault fault) => some (.internalFault prior fault)
  | .terminal (.encoder _) => some (.internalFault prior .modeledEncoder)
  | .terminal (.rejectionMapping reason _) => some (.rejected prior reason)
  | .terminal (.requestMapping _) => none

def Result.outputs : Result spec → Outputs
  | .preflight | .terminal _ => ⟨[],[]⟩
  | .undecoded _ wire => ⟨fixedBytes (.base (.requestDecode wire)),[]⟩
  | .refused _ wire => ⟨fixedBytes wire,[]⟩
  | .installed _ outputs => outputs

def Result.verdict : Result spec → Option Session2.EncodeVerdict
  | .preflight => some .preflight
  | .undecoded .. => none
  | .refused (.capacity p h) _ => some (.capacity p h)
  | .refused (.resource reason) _ => some (.resource reason)
  | .refused _ _ => some .ok
  | .installed .. => some .ok
  | .terminal (.fault _) => some .ok
  | .terminal (.encoder _) => some .fault
  | .terminal (.rejectionMapping ..) => some .ok
  | .terminal (.requestMapping _) => none

def erase (prior : Session2.State spec) (result : Result spec) :
    Session2.State spec × (Wire.Raw.Bytes × Wire.Raw.Bytes) :=
  (Result.state prior result, (Result.outputs result).publicBytes, (Result.outputs result).heldBytes)

theorem fixedBytes_encode (reason : RejectX.Reason) :
    RejectX.encode reason = .ok (fixedBytes reason) := RejectX.encode_productive reason

theorem fixedBytes_length (reason : RejectX.Reason) : (fixedBytes reason).length = 56 :=
  RejectX.encode_size_exact reason _ (fixedBytes_encode reason)

theorem preflight_erase (prior : Session2.State spec) :
    erase prior (.preflight : Result spec) = (prior,[],[]) := rfl

theorem terminal_erase (prior : Session2.State spec) (cause : Terminal Ref CE IE) :
    erase prior (.terminal cause) = (prior,[],[]) := rfl

theorem refused_state (prior : Session2.State spec) (reason : Session2.Reject Ref CE IE) (wire : RejectX.Reason) :
    Result.state prior (.refused reason wire) = prior := rfl

theorem refused_core (prior : Session2.State spec) (reason : Session2.Reject Ref CE IE) (wire : RejectX.Reason) :
    Result.core prior (.refused reason wire) = some (.rejected prior reason) := rfl

theorem rejectionMapping_core (prior : Session2.State spec) (reason : Session2.Reject Ref CE IE) (error : Model.Error) :
    Result.core prior (.terminal (.rejectionMapping reason error)) = some (.rejected prior reason) := rfl

theorem undecoded_core (prior : Session2.State spec) (error : Request2.Error) (wire : Reject.RequestDecode) :
    Result.core prior (.undecoded error wire) = none := rfl

theorem installed_erase (prior : Session2.State spec) (candidate : Session2.Prepared spec) (outputs : Outputs) :
    erase prior (.installed candidate outputs) = (.ready candidate.next,outputs.publicBytes,outputs.heldBytes) := rfl

theorem refused_capacity_verdict (p h : Nat) (wire : RejectX.Reason) :
    Result.verdict (.refused (.capacity p h) wire : Result spec) = some (.capacity p h) := rfl

theorem refused_resource_verdict (reason : Host.Renderer.Machine.ResourceReason) (wire : RejectX.Reason) :
    Result.verdict (.refused (.resource reason) wire : Result spec) = some (.resource reason) := rfl

theorem encoder_verdict (diagnostic : EncoderDiagnostic) :
    Result.verdict (.terminal (.encoder diagnostic) : Result spec) = some .fault := rfl

theorem rejected_all_verdicts (prior : Session2.State spec) (reason : Session2.Reject Ref CE IE)
    (wire : RejectX.Reason) (verdict : Session2.EncodeVerdict) :
    Result.core prior (.refused reason wire) =
      some (Session2.deliver spec prior (.rejected reason) verdict) := rfl

theorem fault_all_verdicts (prior : Session2.State spec) (fault : Session2.Fault CE)
    (verdict : Session2.EncodeVerdict) :
    Result.core prior (.terminal (.fault fault)) =
      some (Session2.deliver spec prior (.internalFault fault) verdict) := rfl
end Lakeport.Web.Entry2
