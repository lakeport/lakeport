import LakeportWeb.Session2.Spec
import LakeportHost.Renderer.TextInvariant
import LakeportHost.Renderer.Machine
import LakeportWeb.Wire.Epochs
namespace Lakeport.Web.Session2
open Host Host.Protocol Host.Renderer Signals
open Lakeport.Web.Wire.Request (HostEpoch)

def Spec.ConsumedCause.toNoCommit : Spec.ConsumedCause → NoCommitCause
  | .denied => .denied
  | .noHandler => .noHandler

theorem Spec.ConsumedCause.not_observation (cause : Spec.ConsumedCause) :
    cause.toNoCommit ≠ .observationOnly := by cases cause <;> decide

inductive Payload where
  | initialize | retire | drain
  | capture (serial capturedGen : Nat) (kind : EventKind) (compSeq : Nat)
      (text : String) (origin : Origin)
  | elementCapture (serial capturedGen : Nat) (event : ViewApi.ElementEvent)
  | ack (generation hostDeliveryCommit : Nat)
  | presentationFailed (generation : Nat)
  | recoverHostInvariant (generation : Nat)
  | named (messageId : Nat) (bytes : DataCodec.Bytes)
  deriving Repr, DecidableEq
structure Request where
  epoch : HostEpoch Nat
  transportSeq : Nat
  payload : Payload
  deriving Repr, DecidableEq

/-- The verdict models a later complete-output encoder/copy boundary. -/
inductive EncodeVerdict where
  | preflight
  | ok
  | capacity (needPublic needHeld : Nat)
  | resource (reason : Machine.ResourceReason)
  | fault
  deriving Repr, DecidableEq

structure Pending (spec : Spec D Msg Meta Ref CE IE E F C) where
  epoch : HostEpoch Nat
  capacity : Nat
  genesis : D

/-- Holds canonical common-codec images, including corrective empty batches.
    Originating input/drain bounds are not reapplied by this invariant. -/
def HeldEncodable (image : Host.Protocol.CommandId → C → Except ε DataCodec.Bytes)
    (held : Option (Held C)) : Prop :=
  ∀ h, held = some h → ∀ term ∈ assignedTerms h.commitId h.commands, ∃ bytes, image term.1 term.2 = .ok bytes

structure Ready (spec : Spec D Msg Meta Ref CE IE E F C) where
  machine : Machine.State D C (ConsistentReplica E F)
  machineInvariant : Machine.Invariant machine
  viewCoherent : machine.replica.replica.committed.tree = (spec.producer.view machine.domain).tree
  hostEpochCoherent : machine.replica.replica.allocation.epoch = machine.epoch
  writeGenerationBound : machine.replica.replica.lastValueWriteGen ≤ machine.generation
  heldEncodable : HeldEncodable spec.commandImage machine.held
  genesisAppCommit : AppCommit

inductive State (spec : Spec D Msg Meta Ref CE IE E F C) where
  | pending (value : Pending spec)
  | ready (value : Ready spec)

structure SnapshotBinding where
  hostEpoch : HostEpoch Nat
  requestSeq : Nat
  generation : Generation
  presentationCommit : CommitId
  appCommit : AppCommit
  count : Nat
  imageBytes : Nat

/-- Transient output; the caller supplies its own Flight token externally. -/
structure Snapshot where
  binding : SnapshotBinding
  images : List DataCodec.Bytes
end Lakeport.Web.Session2
