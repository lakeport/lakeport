import LakeportWeb.Session2.Delivery
namespace Lakeport.Web.Session2
open Host Host.Protocol Host.Renderer Signals DataCodec

/-- Public images are only ack-issued images. Internal committed snapshots are
    prepared separately, including the empty batch, and only in coordinator mode. -/
def prepared (spec : Spec D Msg Meta Ref CE IE E F C) (next : Ready spec)
    (outcome : Machine.Outcome) (ops : List Host.Op) (presented : List CommandImage)
    (app : Option Meta) (consumed : Bool) (requestSeq : Nat) (committedImages : List Bytes) : Prepared spec :=
  let binding : SnapshotBinding :=
    ⟨Wire.Request.HostEpoch.ofCore next.machine.epoch, requestSeq, next.machine.generation,
      next.machine.commitId, spec.appCommit next.machine.domain, committedImages.length,
      Producer.CommandBytes.byteTotal committedImages⟩
  let snapshot := match spec.mode, outcome with
    | .coordinator, .committed _ => some ⟨binding,committedImages⟩
    | _, _ => none
  ⟨next,outcome,ops,presented,app,consumed,requestSeq,
    spec.producer.readiness next.machine.domain,snapshot⟩

def rendererFailure {spec : Spec D Msg Meta Ref CE IE E F C} (error : HostErr) : Preparation spec :=
  if error == .allocationExhausted then .rejected (.resource .allocationExhausted)
  else .internalFault (.renderer error)

def prepareNoCommit (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (records : List TextRecord)
    (recordsExact : TextRecordsExact old.machine.replica.replica.mounted records)
    (consistent : TextConsistent old.machine.replica.replica.mounted records)
    (idle : old.machine.phase = .idle) (seq : Nat) (cause : NoCommitCause)
    (metadata : Option Meta) (consumed : Bool) : Preparation spec :=
  match done : prepareViewChecked old.machine.replica old.machine.replica.replica.committed
      records recordsExact consistent (old.machine.generation+1) with
  | .error error => rendererFailure error
  | .ok (candidate,ops) =>
      let coherent := prepareViewChecked_coherent old.machine.replica
        old.machine.replica.replica.committed records recordsExact consistent (old.machine.generation+1)
        candidate ops (Nat.le_trans old.writeGenerationBound (Nat.le_succ _)) done
      let write := prepareViewChecked_noCommitBound spec old records recordsExact consistent candidate ops done
      let next := noCommitReady spec old cause candidate ops
        (coherent.1.trans old.viewCoherent) (coherent.2.1.trans old.hostEpochCoherent) write idle
      .prepared (prepared spec next (.noCommit cause) ops [] metadata consumed seq [])

/-- Refusals precede renderer/text preparation. Successful command checking is
    earned before constructing the next Ready proof. -/
def prepareDecision (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (records : List TextRecord)
    (recordsExact : TextRecordsExact old.machine.replica.replica.mounted records)
    (consistent : TextConsistent old.machine.replica.replica.mounted records)
    (idle : old.machine.phase = .idle) (seq : Nat) (kind : CallClass)
    (decision : ProducerNeutral.Decision D C Meta Ref) : Preparation spec :=
  match decision with
  | .notConsumed reason => .rejected (.refused reason)
  | .consumedNoCommit metadata => prepareNoCommit spec old records recordsExact consistent idle seq (spec.consumedCause metadata).toNoCommit (some metadata) true
  | .accepted domain commands metadata consumed =>
      match done : prepareViewChecked old.machine.replica (spec.producer.view domain)
          records recordsExact consistent (old.machine.generation+1) with
      | .error error => rendererFailure error
      | .ok (candidate,ops) =>
          match encoded : spec.batch kind (old.machine.commitId+1) commands with
          | .error error => .rejected (.command error)
          | .ok images =>
              let coherent := prepareViewChecked_coherent old.machine.replica (spec.producer.view domain)
                records recordsExact consistent (old.machine.generation+1) candidate ops
                (Nat.le_trans old.writeGenerationBound (Nat.le_succ _)) done
              let relation := batch_images spec.assignedImage (spec.profile.bounds kind) (assignedTerms (old.machine.commitId+1) commands) images encoded
              let encodable := images_encodable spec.assignedImage (assignedTerms (old.machine.commitId+1) commands) images relation
              let next := committedReady spec old domain commands candidate ops coherent.1
                (coherent.2.1.trans old.hostEpochCoherent) coherent.2.2 encodable
              .prepared (prepared spec next (.committed (old.machine.commitId+1)) ops []
                (some metadata) consumed seq images)
end Lakeport.Web.Session2
