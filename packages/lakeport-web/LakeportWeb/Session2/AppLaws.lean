import LakeportWeb.Session2.FirstLaws
import LakeportWeb.Session2.App
namespace Lakeport.Web.Session2.App
open Lakeport.App Producer Signals DataCodec Host Host.Protocol Host.Renderer

theorem mount_success (s : Schema) (plan : RuntimePlan s) (companion : Companion s plan)
    (commandLimits descriptorLimits : Limits) (profile : Profile) (fuel : Nat) (mode : Mode)
    (spec : AppSpec s plan)
    (done : mount s plan companion commandLimits descriptorLimits profile fuel mode = .ok spec) :
    ∃ mounted descriptor, CommandBytes.mount s commandLimits = .ok mounted ∧
      CommandBytes.encodeDescriptor descriptorLimits (CommandBytes.configurationOf s mounted.limits) = .ok descriptor ∧
      spec = specification s plan companion mounted descriptor profile fuel mode := by
  unfold mount at done
  obtain ⟨mounted, mountedDone, more⟩ := (except_bind_ok _ _ _).mp done
  have checked := (CommandBytes.map_error_success _ _ _).mp mountedDone
  obtain ⟨descriptor, descriptorDone, finished⟩ := (except_bind_ok _ _ _).mp more
  have encoded := (CommandBytes.map_error_success _ _ _).mp descriptorDone
  exact ⟨mounted,descriptor,checked,encoded,(Except.ok.inj finished).symm⟩

def Offset (spec : AppSpec s plan) (ready : Ready spec) : Prop :=
  ready.machine.domain.commitId.value = ready.genesisAppCommit.value + ready.machine.commitId

theorem boot_offset (s : Schema) (plan : RuntimePlan s) (companion : Companion s plan)
    (mounted : CommandBytes.Mounted s) (descriptor : Bytes) (profile : Profile) (fuel : Nat) (mode : Mode)
    (pending : Pending (specification s plan companion mounted descriptor profile fuel mode))
    (replica : ConsistentReplica Term Term) (ops : List Host.Op)
    (source : replica.replica.committed.tree =
        ((specification s plan companion mounted descriptor profile fuel mode).producer.view pending.genesis).tree ∧
      replica.replica.allocation.epoch = pending.epoch.toCore ∧ replica.replica.lastValueWriteGen ≤ 1) :
    Offset _ (mountReady _ pending replica ops source) := by
  simp [Offset,mountReady,bootSeed,Machine.stageRemount,specification]

theorem accepted_offset (spec : AppSpec s plan) (old : Ready spec) (offset : Offset spec old)
    (proposal : Proposal s plan old.machine.domain) (candidate : ConsistentReplica Term Term)
    (ops : List Host.Op)
    (view : candidate.replica.committed.tree = (spec.producer.view proposal.prepared.state).tree)
    (epoch : candidate.replica.allocation.epoch = old.machine.epoch)
    (write : candidate.replica.lastValueWriteGen ≤ old.machine.generation+1)
    (encodable : ∀ term ∈ assignedTerms (old.machine.commitId+1) proposal.prepared.commands, ∃ bytes, spec.assignedImage term = .ok bytes) :
    Offset spec (committedReady spec old proposal.prepared.state proposal.prepared.commands candidate ops view epoch write encodable) := by
  change proposal.prepared.state.commitId.value = old.genesisAppCommit.value + (old.machine.commitId+1)
  have step := proposal.commitStep
  unfold Offset at offset
  omega

theorem ack_offset (spec : AppSpec s plan) (old : Ready spec) (offset : Offset spec old)
    (held : Held Term) (commit : held.commitId = old.machine.commitId) :
    Offset spec (acknowledgedReady spec old held commit) := offset

theorem ack_empty_offset (spec : AppSpec s plan) (old : Ready spec) (offset : Offset spec old) :
    Offset spec (acknowledgedEmptyReady spec old) := offset

theorem remount_offset (spec : AppSpec s plan) (old : Ready spec) (offset : Offset spec old)
    (candidate : ConsistentReplica Term Term) (ops : List Host.Op)
    (view : candidate.replica.committed.tree = (spec.producer.view old.machine.domain).tree)
    (epoch : candidate.replica.allocation.epoch = old.machine.epoch)
    (write : candidate.replica.lastValueWriteGen ≤ old.machine.generation+1) :
    Offset spec (remountedReady spec old candidate ops view epoch write) := offset

theorem retire_offset (spec : AppSpec s plan) (old : Ready spec) (offset : Offset spec old) :
    Offset spec (retiredReady spec old) := offset

theorem accepted_full_report (spec : AppSpec s plan) (old : Ready spec)
    (records : List TextRecord)
    (recordsExact : TextRecordsExact old.machine.replica.replica.mounted records)
    (consistent : TextConsistent old.machine.replica.replica.mounted records)
    (idle : old.machine.phase = .idle) (seq : Nat) (kind : CallClass)
    (proposal : Proposal s plan old.machine.domain) (candidate : Prepared spec)
    (done : prepareDecision spec old records recordsExact consistent idle seq kind
      (AppAdapter.adapt old.machine.domain (.accepted proposal)) = .prepared candidate) :
    ∃ metadata, candidate.app = some metadata ∧
      (⟨candidate.next.machine.domain,proposal.prepared.commands,metadata.disposition,
        metadata.diagnostic,candidate.inputConsumed⟩ : Report plan) =
      applyHost old.machine.domain true (.prepared proposal) := by
  have image := accepted_image spec old records recordsExact consistent idle seq kind
    proposal.prepared.state proposal.prepared.commands
    ⟨acceptedDisposition proposal.kind,proposal.diagnostic⟩ (proposal.kind == .external) candidate done
  refine ⟨⟨acceptedDisposition proposal.kind,proposal.diagnostic⟩,image.2.1,?_⟩
  rw [image.1,image.2.2.1]
  rfl

theorem rejected_full_report (spec : AppSpec s plan) (old : Ready spec)
    (records : List TextRecord)
    (recordsExact : TextRecordsExact old.machine.replica.replica.mounted records)
    (consistent : TextConsistent old.machine.replica.replica.mounted records)
    (idle : old.machine.phase = .idle) (seq : Nat) (kind : CallClass)
    (diagnostic : ExternalAbort) (candidate : Prepared spec)
    (done : prepareDecision spec old records recordsExact consistent idle seq kind
      (AppAdapter.adapt old.machine.domain (.consumedReject diagnostic)) = .prepared candidate) :
    ∃ metadata, candidate.app = some metadata ∧
      (⟨candidate.next.machine.domain,[],metadata.disposition,metadata.diagnostic,candidate.inputConsumed⟩ : Report plan) =
        applyHost old.machine.domain true (.rejected diagnostic) := by
  have image := noCommit_image spec old records recordsExact consistent idle seq (spec.consumedCause (⟨.rejected,some diagnostic⟩ : AppAdapter.Metadata)).toNoCommit
    (some (⟨.rejected,some diagnostic⟩ : AppAdapter.Metadata)) true candidate done
  refine ⟨⟨.rejected,some diagnostic⟩,image.2.1,?_⟩
  rw [image.1,image.2.2.1]
  rfl
end Lakeport.Web.Session2.App
