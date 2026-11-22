import LakeportWeb.Session2.SimulationPrep
namespace Lakeport.Web.Session2
open Host Host.Protocol Host.Renderer Signals DataCodec

theorem bootstrap_mirror (spec : Spec D Msg Meta Ref CE IE E F C) (pending : Pending spec)
    (request : Request) (epoch : request.epoch.toCore = pending.epoch.toCore)
    (sequence : request.transportSeq = 0) (initialRequest : request.payload = .initialize)
    (replica : ConsistentReplica E F) (ops : List Host.Op)
    (source : replica.replica.committed.tree = (spec.producer.view pending.genesis).tree ∧
      replica.replica.allocation.epoch = pending.epoch.toCore ∧ replica.replica.lastValueWriteGen ≤ 1) :
    Mirrors spec (.pending pending) request
      (prepared spec (mountReady spec pending replica ops source) (.remounting 1) ops [] none false request.transportSeq []) := by
  refine ⟨bootSeed spec pending replica,
    ⟨⟨request.epoch.toCore,request.transportSeq,true⟩,.preparedRecovery .hostInvariant 0 (.ok (replica,ops))⟩,?_,?_⟩
  · simp [projectedInput,prepared,initialRequest,mountReady,Machine.stageRemount]
  · simp [Machine.step,Machine.prepare,Machine.preparePayload,Machine.deliver,bootSeed,
      epoch,sequence,mountReady,prepared,Machine.stageRemount]

theorem preparePending_mirror (spec : Spec D Msg Meta Ref CE IE E F C) (pending : Pending spec)
    (request : Request) :
    AllPrepared (Mirrors spec (.pending pending) request) (preparePending spec pending request) := by
  unfold preparePending
  split
  · trivial
  · rename_i epoch
    split
    · trivial
    · rename_i sequence
      split
      · trivial
      · cases payload : request.payload <;> simp only [payload]
        case «initialize» =>
          split
          · exact rendererFailure_allPrepared _ _
          · rename_i replica ops done
            have epochEq : request.epoch.toCore = pending.epoch.toCore := by simpa using epoch
            have sequenceEq : request.transportSeq = 0 := by simpa using sequence
            exact bootstrap_mirror spec pending request epochEq sequenceEq payload replica ops
              (prepareInitial_source spec pending replica ops done)
        all_goals trivial
end Lakeport.Web.Session2
