import LakeportWeb.Session2.Render
import LakeportWeb.Session2.Images
namespace Lakeport.Web.Session2
open Host Host.Protocol Host.Renderer Signals

def committedReady (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (next : D) (commands : List C) (candidate : ConsistentReplica E F)
    (ops : List Host.Op)
    (view : candidate.replica.committed.tree = (spec.producer.view next).tree)
    (epoch : candidate.replica.allocation.epoch = old.machine.epoch)
    (write : candidate.replica.lastValueWriteGen ≤ old.machine.generation+1)
    (encodable : ∀ term ∈ assignedTerms (old.machine.commitId+1) commands, ∃ bytes, spec.assignedImage term = .ok bytes) : Ready spec :=
  let result := Machine.stageCommit old.machine next candidate ops commands
  ⟨result.state, Machine.stageCommit_invariant old.machine next candidate ops commands old.machineInvariant,
   view, epoch, write, (by
     intro held exactHeld term member
     cases exactHeld
     exact encodable term member), old.genesisAppCommit⟩

def noCommitReady (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (cause : NoCommitCause) (candidate : ConsistentReplica E F) (ops : List Host.Op)
    (view : candidate.replica.committed.tree = (spec.producer.view old.machine.domain).tree)
    (epoch : candidate.replica.allocation.epoch = old.machine.epoch)
    (write : candidate.replica.lastValueWriteGen ≤
      (if ops.isEmpty then old.machine.generation else old.machine.generation+1))
    (idle : old.machine.phase = .idle) : Ready spec := by
  let result := Machine.stageNoCommit old.machine cause candidate ops
  refine ⟨result.state, Machine.stageNoCommit_invariant old.machine cause candidate ops old.machineInvariant idle,
    ?_, ?_, ?_, ?_, old.genesisAppCommit⟩
  · cases ops <;> simpa [result, Machine.stageNoCommit] using view
  · cases ops <;> simpa [result, Machine.stageNoCommit] using epoch
  · cases ops <;> simpa [result, Machine.stageNoCommit] using write
  · cases ops with
    | nil => exact old.heldEncodable
    | cons op rest => simp [result, Machine.stageNoCommit, HeldEncodable, assignedTerms]

def acknowledgedReady (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (held : Held C) (commit : held.commitId = old.machine.commitId) : Ready spec :=
  let result := Machine.stageAck old.machine held
  ⟨result.state, Machine.stageAck_invariant old.machine held old.machineInvariant commit,
    old.viewCoherent, old.hostEpochCoherent, old.writeGenerationBound,
    (by intro h impossible; cases impossible), old.genesisAppCommit⟩

def acknowledgedEmptyReady (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec) : Ready spec :=
  let result := Machine.stageAckEmpty old.machine
  ⟨result.state, Machine.stageAckEmpty_invariant old.machine old.machineInvariant,
    old.viewCoherent, old.hostEpochCoherent, old.writeGenerationBound,
    (by intro h impossible; cases impossible), old.genesisAppCommit⟩
theorem prepareViewChecked_noCommitBound
    (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (staged : List TextRecord)
    (hExact : TextRecordsExact old.machine.replica.replica.mounted staged)
    (hConsistent : TextConsistent old.machine.replica.replica.mounted staged)
    (candidate : ConsistentReplica E F) (ops : List Host.Op)
    (h : prepareViewChecked old.machine.replica
      old.machine.replica.replica.committed staged hExact hConsistent
      (old.machine.generation + 1) = .ok (candidate, ops)) :
    candidate.replica.lastValueWriteGen ≤
      (if ops.isEmpty then old.machine.generation else old.machine.generation + 1) := by
  have hp := prepareViewChecked_source old.machine.replica
    old.machine.replica.replica.committed staged hExact hConsistent
    (old.machine.generation + 1) candidate ops h
  have hGen := prepareView_generation_exact old.machine.replica.replica
    old.machine.replica.replica.committed staged hExact hConsistent
    (old.machine.generation + 1) candidate.replica ops hp
  cases ops with
  | nil => simpa [hGen, hasValueWrite] using old.writeGenerationBound
  | cons op rest =>
      simpa using (prepareViewChecked_coherent old.machine.replica
        old.machine.replica.replica.committed staged hExact hConsistent
        (old.machine.generation + 1) candidate (op :: rest)
        (Nat.le_trans old.writeGenerationBound (Nat.le_succ _)) h).2.2


def retiredReady (spec : Spec D Msg Meta Ref CE IE E F C)
    (old : Ready spec) : Ready spec :=
  let staged := Machine.stageRetire old.machine
  ⟨staged.state, Machine.stageRetire_invariant old.machine old.machineInvariant,
   old.viewCoherent, old.hostEpochCoherent,
   old.writeGenerationBound, (by intro h impossible; cases impossible), old.genesisAppCommit⟩


end Lakeport.Web.Session2
