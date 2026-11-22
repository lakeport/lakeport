import LakeportWeb.Session2.SimulationPublic
namespace Lakeport.Web.Session2
open Host Host.Protocol Host.Renderer Signals DataCodec

def heldTerms (old : ModelState D E F C) : List C :=
  match old.held with | none => [] | some held => held.commands

/-- The public Presented batch is the common encoding of actual prior held Terms.
    No input/drain bounds or supplied image relation appear at this boundary. -/
def PublicImages (spec : Spec D Msg Meta Ref CE IE E F C) (prior : State spec) (candidate : Prepared spec) : Prop :=
  match candidate.outcome with
  | .presented commit => ∃ old : Ready spec, prior = .ready old ∧ ∃ images,
      commonImages spec.assignedImage (assignedTerms old.machine.commitId (heldTerms old.machine)) = .ok images ∧
      candidate.presented = stampedImages commit images
  | _ => candidate.presented = []

def SnapshotImages (spec : Spec D Msg Meta Ref CE IE E F C) (candidate : Prepared spec) : Prop :=
  match spec.mode,candidate.outcome with
  | .coordinator,.committed commit => ∃ snapshot held,
      candidate.snapshot = some snapshot ∧ candidate.next.machine.held = some held ∧ held.commitId = commit ∧
      commonImages spec.assignedImage (assignedTerms held.commitId held.commands) = .ok snapshot.images ∧
      snapshot.binding = ⟨Wire.Request.HostEpoch.ofCore candidate.next.machine.epoch,
        candidate.requestSeq,candidate.next.machine.generation,commit,spec.appCommit candidate.next.machine.domain,
        held.commands.length,Producer.CommandBytes.byteTotal snapshot.images⟩
  | _,_ => candidate.snapshot = none

def ByteSafe (spec : Spec D Msg Meta Ref CE IE E F C) (prior : State spec) (candidate : Prepared spec) : Prop :=
  PublicImages spec prior candidate ∧ SnapshotImages spec candidate

theorem noncommand_byteSafe (spec : Spec D Msg Meta Ref CE IE E F C) (prior : State spec) (next : Ready spec)
    (outcome : Machine.Outcome) (ops : List Host.Op) (metadata : Option Meta) (consumed : Bool) (seq : Nat)
    (notPresented : ∀ commit, outcome ≠ .presented commit) (notCommitted : ∀ commit, outcome ≠ .committed commit) :
    ByteSafe spec prior (prepared spec next outcome ops [] metadata consumed seq []) := by
  cases outcome <;> cases mode : spec.mode <;>
    simp_all [ByteSafe,PublicImages,SnapshotImages,prepared]

theorem committed_byteSafe (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (next : D) (commands : List C) (replica : ConsistentReplica E F) (ops : List Host.Op)
    (view : replica.replica.committed.tree = (spec.producer.view next).tree)
    (epoch : replica.replica.allocation.epoch = old.machine.epoch)
    (write : replica.replica.lastValueWriteGen ≤ old.machine.generation+1)
    (encodable : ∀ term ∈ assignedTerms (old.machine.commitId+1) commands, ∃ bytes, spec.assignedImage term = .ok bytes)
    (metadata : Meta) (consumed : Bool) (seq : Nat) (images : List Bytes)
    (related : Images spec.assignedImage (assignedTerms (old.machine.commitId+1) commands) images) :
    ByteSafe spec (.ready old)
      (prepared spec (committedReady spec old next commands replica ops view epoch write encodable)
        (.committed (old.machine.commitId+1)) ops [] (some metadata) consumed seq images) := by
  constructor
  · rfl
  · cases mode : spec.mode with
    | publicOnly => simp [SnapshotImages,prepared,mode]
    | coordinator =>
        simp only [SnapshotImages,prepared,mode]
        let snapshot : Snapshot :=
          ⟨⟨Wire.Request.HostEpoch.ofCore old.machine.epoch,seq,old.machine.generation+1,old.machine.commitId+1,
            spec.appCommit next,images.length,Producer.CommandBytes.byteTotal images⟩,images⟩
        refine ⟨snapshot,⟨old.machine.commitId+1,commands⟩,?_,rfl,rfl,?_,?_⟩
        · simp [prepared,mode,snapshot,committedReady,Machine.stageCommit]
        · exact commonImages_images spec.assignedImage (assignedTerms (old.machine.commitId+1) commands) images related
        · have length := images_count spec.assignedImage (assignedTerms (old.machine.commitId+1) commands) images related
          simp [snapshot,committedReady,Machine.stageCommit,length]

theorem heldAck_byteSafe (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (held : Held C) (heldExact : old.machine.held = some held)
    (commit : held.commitId = old.machine.commitId) (seq : Nat) :
    AllPrepared (ByteSafe spec (.ready old)) (prepareHeldAck spec old held commit seq) := by
  unfold prepareHeldAck
  split
  · trivial
  · rename_i images encoded
    constructor
    · refine ⟨old,rfl,images,?_,rfl⟩
      simpa [heldTerms,heldExact,commit] using encoded
    · cases mode : spec.mode <;> simp [SnapshotImages,prepared,mode]

theorem emptyAck_byteSafe (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (heldEmpty : old.machine.held = none) (seq : Nat) :
    ByteSafe spec (.ready old)
      (prepared spec (acknowledgedEmptyReady spec old) (.presented old.machine.commitId) [] [] none false seq []) := by
  constructor
  · exact ⟨old,rfl,[],by simp [heldTerms,heldEmpty,commonImages,commonItems,assignedTerms],rfl⟩
  · cases mode : spec.mode <;> simp [SnapshotImages,prepared,mode]
end Lakeport.Web.Session2
