import LakeportWeb.Session2.SimulationControl
namespace Lakeport.Web.Session2
open Host Host.Protocol Host.Renderer Signals DataCodec

def remountPayload (request : Request) (replica : ConsistentReplica E F) (ops : List Host.Op) :
    Option (Machine.Payload D C (ConsistentReplica E F)) :=
  match request.payload with
  | .recoverHostInvariant generation => some (.preparedRecovery .hostInvariant generation (.ok (replica,ops)))
  | .presentationFailed generation => some (.presentationFailed generation (.ok (replica,ops)))
  | _ => none

theorem remount_mirror (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (request : Request) (gate : EnvelopeGate old.machine request)
    (replica : ConsistentReplica E F) (ops : List Host.Op)
    (view : replica.replica.committed.tree = (spec.producer.view old.machine.domain).tree)
    (epoch : replica.replica.allocation.epoch = old.machine.epoch)
    (write : replica.replica.lastValueWriteGen ≤ old.machine.generation+1)
    (payload : Machine.Payload D C (ConsistentReplica E F))
    (projected : remountPayload request replica ops = some payload)
    (accepted : Machine.preparePayload old.machine payload = .ok (Machine.stageRemount old.machine replica ops)) :
    Mirrors spec (.ready old) request
      (prepared spec (remountedReady spec old replica ops view epoch write)
        (.remounting (old.machine.generation+1)) ops [] none false request.transportSeq []) := by
  refine ⟨old.machine,⟨⟨request.epoch.toCore,request.transportSeq,true⟩,payload⟩,?_,?_⟩
  · change (remountPayload request replica ops).map
        (fun p => (old.machine, (⟨⟨request.epoch.toCore,request.transportSeq,true⟩,p⟩ : ModelInput D E F C))) = _
    rw [projected]
    rfl
  · rw [machine_prepared old.machine request gate _ _ accepted]
    exact ⟨rfl,rfl,rfl,rfl⟩

def retirePayload (request : Request) (replica : ConsistentReplica E F) :
    Option (Machine.Payload D C (ConsistentReplica E F)) :=
  match request.payload with
  | .retire => some .retire
  | .presentationFailed generation => some (.presentationFailed generation (.ok (replica,[])))
  | _ => none

theorem retired_mirror (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (request : Request) (gate : EnvelopeGate old.machine request)
    (payload : Machine.Payload D C (ConsistentReplica E F))
    (projected : retirePayload request old.machine.replica = some payload)
    (accepted : Machine.preparePayload old.machine payload = .ok (Machine.stageRetire old.machine)) :
    AllPrepared (Mirrors spec (.ready old) request) (prepareRetire spec old request.transportSeq) := by
  refine ⟨old.machine,⟨⟨request.epoch.toCore,request.transportSeq,true⟩,payload⟩,?_,?_⟩
  · change (retirePayload request old.machine.replica).map
        (fun p => (old.machine, (⟨⟨request.epoch.toCore,request.transportSeq,true⟩,p⟩ : ModelInput D E F C))) = _
    rw [projected]
    rfl
  · rw [machine_prepared old.machine request gate _ _ accepted]
    exact ⟨rfl,rfl,rfl,rfl⟩

theorem prepareRecovery_mirror (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (request : Request) (gate : EnvelopeGate old.machine request) (generation : Nat)
    (original : request.payload = .recoverHostInvariant generation) :
    AllPrepared (Mirrors spec (.ready old) request) (prepareRecovery spec old request.transportSeq generation) := by
  unfold prepareRecovery
  split
  · trivial
  · rename_i validPhase
    split
    · trivial
    · rename_i validGeneration
      unfold prepareRemount
      split
      · exact rendererFailure_allPrepared _ _
      · rename_i replica ops done
        let coherent := prepareRemountChecked_coherent old.machine.replica old.machine.replica.replica.committed
          (old.machine.generation+1) replica ops (Nat.le_trans old.writeGenerationBound (Nat.le_succ _)) done
        apply remount_mirror spec old request gate replica ops (coherent.1.trans old.viewCoherent)
          (coherent.2.1.trans old.hostEpochCoherent) coherent.2.2
          (.preparedRecovery .hostInvariant generation (.ok (replica,ops)))
        · simp [remountPayload,original]
        · simp [Machine.preparePayload,validPhase,validGeneration]

theorem preparePresentationFailed_mirror (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (request : Request) (gate : EnvelopeGate old.machine request) (generation : Nat)
    (original : request.payload = .presentationFailed generation) :
    AllPrepared (Mirrors spec (.ready old) request) (preparePresentationFailed spec old request.transportSeq generation) := by
  cases phase : old.machine.phase with
  | idle => simp [preparePresentationFailed,phase,AllPrepared]
  | retired => simp [preparePresentationFailed,phase,AllPrepared]
  | awaitAck expected =>
      simp only [preparePresentationFailed,phase]
      split
      · trivial
      · rename_i validGeneration
        unfold prepareRemount
        split
        · exact rendererFailure_allPrepared _ _
        · rename_i replica ops done
          let coherent := prepareRemountChecked_coherent old.machine.replica old.machine.replica.replica.committed
            (old.machine.generation+1) replica ops (Nat.le_trans old.writeGenerationBound (Nat.le_succ _)) done
          apply remount_mirror spec old request gate replica ops (coherent.1.trans old.viewCoherent)
            (coherent.2.1.trans old.hostEpochCoherent) coherent.2.2
            (.presentationFailed generation (.ok (replica,ops)))
          · simp [remountPayload,original]
          · simp [Machine.preparePayload,phase,validGeneration]
  | awaitRemountAck expected =>
      simp only [preparePresentationFailed,phase]
      split
      · trivial
      · rename_i validGeneration
        apply retired_mirror spec old request gate
          (.presentationFailed generation (.ok (old.machine.replica,[])))
        · simp [retirePayload,original]
        · simp [Machine.preparePayload,phase,validGeneration]
end Lakeport.Web.Session2
