import LakeportWeb.Session2.Step
namespace Lakeport.Web.Session2
open Host Host.Protocol Host.Renderer Signals DataCodec

theorem boot_machine (spec : Spec D Msg Meta Ref CE IE E F C) (pending : Pending spec)
    (replica : ConsistentReplica E F) (ops : List Host.Op)
    (source : replica.replica.committed.tree = (spec.producer.view pending.genesis).tree ∧
      replica.replica.allocation.epoch = pending.epoch.toCore ∧ replica.replica.lastValueWriteGen ≤ 1) :
    (mountReady spec pending replica ops source).machine =
      (Machine.stageRemount (bootSeed spec pending replica) replica ops).state := rfl

theorem boot_genesis (spec : Spec D Msg Meta Ref CE IE E F C) (pending : Pending spec)
    (replica : ConsistentReplica E F) (ops : List Host.Op)
    (source : replica.replica.committed.tree = (spec.producer.view pending.genesis).tree ∧
      replica.replica.allocation.epoch = pending.epoch.toCore ∧ replica.replica.lastValueWriteGen ≤ 1) :
    (mountReady spec pending replica ops source).genesisAppCommit = spec.appCommit pending.genesis := rfl

theorem mountReady_boot_fields (spec : Spec D Msg Meta Ref CE IE E F C)
    (pending : Pending spec) (replica : ConsistentReplica E F) (ops : List Host.Op)
    (source : replica.replica.committed.tree = (spec.producer.view pending.genesis).tree ∧
      replica.replica.allocation.epoch = pending.epoch.toCore ∧ replica.replica.lastValueWriteGen ≤ 1) :
    let ready := mountReady spec pending replica ops source
    ready.machine.phase = .awaitRemountAck 1 ∧ ready.machine.generation = 1 ∧
      ready.machine.commitId = 0 ∧ ready.machine.nextTransportSeq = 1 ∧ ready.machine.held = none ∧
      ready.machine.remountAttempted = true ∧ ready.machine.undispatched = none := by
  simp [mountReady,bootSeed,Machine.stageRemount]

theorem initialAck_machine_step (spec : Spec D Msg Meta Ref CE IE E F C)
    (pending : Pending spec) (replica : ConsistentReplica E F) (ops : List Host.Op)
    (source : replica.replica.committed.tree = (spec.producer.view pending.genesis).tree ∧
      replica.replica.allocation.epoch = pending.epoch.toCore ∧ replica.replica.lastValueWriteGen ≤ 1) :
    let ready := mountReady spec pending replica ops source
    Machine.step ready.machine ⟨⟨pending.epoch.toCore,1,true⟩,.ack 1 0⟩ =
      Machine.stageAckEmpty ready.machine := by
  simp [mountReady,bootSeed,Machine.step,Machine.prepare,Machine.preparePayload,Machine.deliver,
    Machine.stageRemount,Machine.stageAckEmpty]

theorem initialize_correspondence (spec : Spec D Msg Meta Ref CE IE E F C) (pending : Pending spec)
    (candidate : Prepared spec)
    (done : preparePending spec pending ⟨pending.epoch,0,.initialize⟩ = .prepared candidate) :
    ∃ replica ops, prepareInitial spec pending = .ok (replica,ops) ∧
      candidate.next.machine = (Machine.stageRemount (bootSeed spec pending replica) replica ops).state ∧
      candidate.ops = ops ∧ candidate.next.genesisAppCommit = spec.appCommit pending.genesis := by
  simp [preparePending,Payload.valid] at done
  split at done
  · unfold rendererFailure at done
    split at done <;> contradiction
  · rename_i replica ops initial
    cases done
    exact ⟨replica,ops,initial,rfl,rfl,rfl⟩

theorem ack_machine (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec) (held : Held C)
    (commit : held.commitId = old.machine.commitId) :
    (acknowledgedReady spec old held commit).machine = (Machine.stageAck old.machine held).state := rfl

theorem ack_ordered_images (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (held : Held C) (commit : held.commitId = old.machine.commitId) (seq : Nat) (images : List Bytes)
    (related : Images spec.assignedImage (assignedTerms held.commitId held.commands) images) :
    prepareHeldAck spec old held commit seq = .prepared
      (prepared spec (acknowledgedReady spec old held commit) (.presented held.commitId) []
        (stampedImages held.commitId images) none false seq []) := by
  simp [prepareHeldAck, commonImages_images spec.assignedImage (assignedTerms held.commitId held.commands) images related]

theorem decision_refusal (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (records : List TextRecord)
    (recordsExact : TextRecordsExact old.machine.replica.replica.mounted records)
    (consistent : TextConsistent old.machine.replica.replica.mounted records)
    (idle : old.machine.phase = .idle) (seq : Nat) (kind : CallClass) (reason : Ref) :
    prepareDecision spec old records recordsExact consistent idle seq kind (.notConsumed reason) =
      .rejected (.refused reason) := rfl

theorem accepted_image (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (records : List TextRecord)
    (recordsExact : TextRecordsExact old.machine.replica.replica.mounted records)
    (consistent : TextConsistent old.machine.replica.replica.mounted records)
    (idle : old.machine.phase = .idle) (seq : Nat) (kind : CallClass)
    (next : D) (commands : List C) (metadata : Meta) (consumed : Bool) (candidate : Prepared spec)
    (done : prepareDecision spec old records recordsExact consistent idle seq kind
      (.accepted next commands metadata consumed) = .prepared candidate) :
    candidate.next.machine.domain = next ∧ candidate.app = some metadata ∧
      candidate.inputConsumed = consumed ∧
      candidate.next.machine.held = some ⟨old.machine.commitId+1,commands⟩ := by
  dsimp only [prepareDecision] at done
  split at done
  · unfold rendererFailure at done
    split at done <;> contradiction
  · split at done
    · contradiction
    · cases done
      exact ⟨rfl,rfl,rfl,rfl⟩
theorem noCommit_image (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (records : List TextRecord)
    (recordsExact : TextRecordsExact old.machine.replica.replica.mounted records)
    (consistent : TextConsistent old.machine.replica.replica.mounted records)
    (idle : old.machine.phase = .idle) (seq : Nat) (cause : NoCommitCause)
    (metadata : Option Meta) (consumed : Bool) (candidate : Prepared spec)
    (done : prepareNoCommit spec old records recordsExact consistent idle seq cause metadata consumed = .prepared candidate) :
    candidate.next.machine.domain = old.machine.domain ∧ candidate.app = metadata ∧
      candidate.inputConsumed = consumed ∧ candidate.next.machine.commitId = old.machine.commitId := by
  dsimp only [prepareNoCommit] at done
  split at done
  · unfold rendererFailure at done
    split at done <;> contradiction
  · rename_i structural ops hprep
    cases done
    cases ops <;> exact ⟨rfl,rfl,rfl,rfl⟩
end Lakeport.Web.Session2
