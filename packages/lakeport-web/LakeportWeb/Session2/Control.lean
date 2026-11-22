import LakeportWeb.Session2.Prepare
namespace Lakeport.Web.Session2
open Host Host.Protocol Host.Renderer Signals DataCodec

def Payload.valid : Payload → Bool
  | .capture _ _ kind compSeq text origin =>
      (if kind == .click then text.isEmpty && compSeq == 0 && origin == .captured else true) &&
      (if origin == .resync then kind == .input else true)
  | _ => true

def preparePending (spec : Spec D Msg Meta Ref CE IE E F C) (pending : Pending spec)
    (request : Request) : Preparation spec :=
  if request.epoch.toCore != pending.epoch.toCore then .rejected (.transport (.legacy .epoch))
  else if request.transportSeq != 0 then .rejected (.transport (.legacy .sequence))
  else if !request.payload.valid then .rejected (.transport (.legacy .malformed))
  else match request.payload with
    | .initialize =>
        match done : prepareInitial spec pending with
        | .error error => rendererFailure error
        | .ok (candidate,ops) =>
            let next := mountReady spec pending candidate ops (prepareInitial_source spec pending candidate ops done)
            .prepared (prepared spec next (.remounting 1) ops [] none false request.transportSeq [])
    | .ack .. | .presentationFailed .. => .rejected (.transport .wrongAckPhase)
    | _ => .rejected (.transport .wrongPhase)

theorem preparePending_wrong_epoch (spec : Spec D Msg Meta Ref CE IE E F C)
    (pending : Pending spec) (request : Request)
    (wrong : request.epoch.toCore ≠ pending.epoch.toCore) :
    preparePending spec pending request = .rejected (.transport (.legacy .epoch)) := by
  simp [preparePending,wrong]

theorem preparePending_wrong_sequence (spec : Spec D Msg Meta Ref CE IE E F C)
    (pending : Pending spec) (request : Request)
    (epoch : request.epoch.toCore = pending.epoch.toCore) (wrong : request.transportSeq ≠ 0) :
    preparePending spec pending request = .rejected (.transport (.legacy .sequence)) := by
  simp [preparePending,epoch,wrong]

def stampedImages (commit : CommitId) (images : List Bytes) : List CommandImage :=
  images.zipIdx.map fun (bytes,index) => ⟨⟨commit,index⟩,bytes⟩

def prepareHeldAck (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (held : Held C) (commit : held.commitId = old.machine.commitId) (seq : Nat) : Preparation spec :=
  match commonImages spec.assignedImage (assignedTerms held.commitId held.commands) with
  | .error error => .internalFault (.heldImage error)
  | .ok images =>
      let next := acknowledgedReady spec old held commit
      .prepared (prepared spec next (.presented held.commitId) [] (stampedImages held.commitId images)
        none false seq [])

/-- Ack uses held commands and the common image only; no input/drain bounds. -/
def prepareAck (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (seq generation commitId : Nat) : Preparation spec :=
  match old.machine.phase with
  | .awaitAck expected =>
      if generation != expected || generation != old.machine.generation then
        .rejected (.transport .wrongAckGeneration)
      else if commitId != old.machine.commitId then .rejected (.transport .wrongAckCommit)
      else match heldExact : old.machine.held with
        | none => .rejected (.transport .wrongAckCommit)
        | some held =>
            if held.commitId != commitId then .rejected (.transport .wrongAckCommit)
            else prepareHeldAck spec old held (old.machineInvariant.2.1 held heldExact).1 seq
  | .awaitRemountAck expected =>
      if generation != expected || generation != old.machine.generation then
        .rejected (.transport .wrongAckGeneration)
      else if commitId != old.machine.commitId then .rejected (.transport .wrongAckCommit)
      else match heldExact : old.machine.held with
        | none =>
            let next := acknowledgedEmptyReady spec old
            .prepared (prepared spec next (.presented old.machine.commitId) [] [] none false seq [])
        | some held =>
            if held.commitId != commitId then .rejected (.transport .wrongAckCommit)
            else prepareHeldAck spec old held (old.machineInvariant.2.1 held heldExact).1 seq
  | .idle | .retired => .rejected (.transport .wrongAckPhase)
end Lakeport.Web.Session2
