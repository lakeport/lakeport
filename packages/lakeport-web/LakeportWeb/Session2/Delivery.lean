import LakeportWeb.Session2.Staging
namespace Lakeport.Web.Session2
open Host Host.Protocol Host.Renderer Signals

inductive Reject (Ref CE IE : Type) where
  | transport (reason : Machine.TransportReject)
  | refused (reason : Ref)
  | inbound (error : IE)
  | command (error : BatchFailure CE)
  | resource (reason : Machine.ResourceReason)
  | capacity (needPublic needHeld : Nat)

inductive Fault (CE : Type) where
  | renderer (error : HostErr)
  | heldImage (error : BatchFailure CE)
  | invalidInvariant
  | modeledEncoder

structure CommandImage where
  id : CommandId
  bytes : DataCodec.Bytes

/-- A transient pure candidate. No producer callback is retained or rerun by delivery. -/
structure Prepared (spec : Spec D Msg Meta Ref CE IE E F C) where
  next : Ready spec
  outcome : Machine.Outcome
  ops : List Host.Op
  presented : List CommandImage
  app : Option Meta
  inputConsumed : Bool
  requestSeq : Nat
  readiness : ProducerNeutral.Readiness
  snapshot : Option Snapshot

inductive Preparation (spec : Spec D Msg Meta Ref CE IE E F C) where
  | prepared (candidate : Prepared spec)
  | rejected (reason : Reject Ref CE IE)
  | internalFault (fault : Fault CE)

inductive Delivery (spec : Spec D Msg Meta Ref CE IE E F C) where
  | preflight (prior : State spec)
  | installed (candidate : Prepared spec)
  | rejected (prior : State spec) (reason : Reject Ref CE IE)
  | internalFault (prior : State spec) (fault : Fault CE)

/-- This verdict is modeled, not a measured frame/copy result. Rejected preparations
    do not inspect it; refusal therefore cannot become a capacity refusal or NoCommit. -/
def deliver (spec : Spec D Msg Meta Ref CE IE E F C) (prior : State spec)
    (preparation : Preparation spec) (verdict : EncodeVerdict) : Delivery spec :=
  match preparation with
  | .rejected reason => .rejected prior reason
  | .internalFault fault => .internalFault prior fault
  | .prepared candidate =>
      match verdict with
      | .preflight => .preflight prior
      | .ok => .installed candidate
      | .capacity publicNeed held => .rejected prior (.capacity publicNeed held)
      | .resource reason => .rejected prior (.resource reason)
      | .fault => .internalFault prior .modeledEncoder

def Delivery.state : Delivery spec → State spec
  | .installed candidate => .ready candidate.next
  | .preflight prior | .rejected prior _ | .internalFault prior _ => prior

def Delivery.inputConsumed : Delivery spec → Bool
  | .installed candidate => candidate.inputConsumed
  | .preflight .. | .rejected .. | .internalFault .. => false

def Delivery.commands : Delivery spec → List CommandImage
  | .installed candidate => candidate.presented
  | .preflight .. | .rejected .. | .internalFault .. => []

theorem rejected_exact (spec : Spec D Msg Meta Ref CE IE E F C) (prior : State spec)
    (reason : Reject Ref CE IE) (verdict : EncodeVerdict) :
    let delivery := deliver spec prior (.rejected reason) verdict
    delivery.state = prior ∧ delivery.inputConsumed = false ∧ delivery.commands = [] := ⟨rfl,rfl,rfl⟩

theorem capacity_exact (spec : Spec D Msg Meta Ref CE IE E F C) (prior : State spec)
    (candidate : Prepared spec) (publicNeed held : Nat) :
    let delivery := deliver spec prior (.prepared candidate) (.capacity publicNeed held)
    delivery.state = prior ∧ delivery.inputConsumed = false ∧ delivery.commands = [] := ⟨rfl,rfl,rfl⟩
end Lakeport.Web.Session2
