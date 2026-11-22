import LakeportWeb.Session2.Control
namespace Lakeport.Web.Session2
open Host Host.Protocol Host.Renderer Signals

def remountedReady (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (candidate : ConsistentReplica E F) (ops : List Host.Op)
    (view : candidate.replica.committed.tree = (spec.producer.view old.machine.domain).tree)
    (epoch : candidate.replica.allocation.epoch = old.machine.epoch)
    (write : candidate.replica.lastValueWriteGen ≤ old.machine.generation+1) : Ready spec :=
  let result := Machine.stageRemount old.machine candidate ops
  ⟨result.state, Machine.stageRemount_invariant old.machine candidate ops old.machineInvariant,
    view,epoch,write,old.heldEncodable,old.genesisAppCommit⟩

def prepareRetire (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec) (seq : Nat) : Preparation spec :=
  .prepared (prepared spec (retiredReady spec old) .retired [] [] none false seq [])

def prepareRemount (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec) (seq : Nat) : Preparation spec :=
  match done : prepareRemountChecked old.machine.replica old.machine.replica.replica.committed
      (old.machine.generation+1) with
  | .error error => rendererFailure error
  | .ok (candidate,ops) =>
      let coherent := prepareRemountChecked_coherent old.machine.replica old.machine.replica.replica.committed
        (old.machine.generation+1) candidate ops (Nat.le_trans old.writeGenerationBound (Nat.le_succ _)) done
      let next := remountedReady spec old candidate ops (coherent.1.trans old.viewCoherent)
        (coherent.2.1.trans old.hostEpochCoherent) coherent.2.2
      .prepared (prepared spec next (.remounting (old.machine.generation+1)) ops [] none false seq [])

def prepareRecovery (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec) (seq generation : Nat) : Preparation spec :=
  if old.machine.phase != .idle then .rejected (.transport .wrongPhase)
  else if generation != old.machine.generation then .rejected (.transport .wrongRecoveryGeneration)
  else prepareRemount spec old seq

def preparePresentationFailed (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (seq generation : Nat) : Preparation spec :=
  match old.machine.phase with
  | .awaitAck expected =>
      if generation != expected || generation != old.machine.generation then .rejected (.transport .wrongAckGeneration)
      else prepareRemount spec old seq
  | .awaitRemountAck expected =>
      if generation != expected || generation != old.machine.generation then .rejected (.transport .wrongAckGeneration)
      else prepareRetire spec old seq
  | .idle | .retired => .rejected (.transport .wrongAckPhase)
end Lakeport.Web.Session2
