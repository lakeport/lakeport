import LakeportWeb.Session2.SimulationPrep
namespace Lakeport.Web.Session2
open Host Host.Protocol Host.Renderer Signals DataCodec

theorem heldAck_mirror (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (request : Request) (gate : EnvelopeGate old.machine request) (generation commit : Nat)
    (requestAck : request.payload = .ack generation commit) (held : Held C)
    (sameCommit : held.commitId = old.machine.commitId)
    (accepted : Machine.preparePayload old.machine (.ack generation commit) = .ok (Machine.stageAck old.machine held)) :
    AllPrepared (Mirrors spec (.ready old) request)
      (prepareHeldAck spec old held sameCommit request.transportSeq) := by
  unfold prepareHeldAck
  split
  · trivial
  · rename_i images encoded
    let next := acknowledgedReady spec old held sameCommit
    let candidate := prepared spec next (.presented held.commitId) [] (stampedImages held.commitId images)
      none false request.transportSeq []
    change Mirrors spec (.ready old) request candidate
    refine ⟨old.machine,⟨⟨request.epoch.toCore,request.transportSeq,true⟩,.ack generation commit⟩,?_,?_⟩
    · simp [projectedInput,candidate,prepared,requestAck]
    · rw [machine_prepared old.machine request gate _ _ accepted]
      refine ⟨rfl,rfl,rfl,?_⟩
      exact (stamped_ids held.commitId held.commands images
        (by simpa using (images_count spec.assignedImage (assignedTerms held.commitId held.commands) images (commonImages_sound _ _ _ encoded)))).symm

theorem emptyAck_mirror (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (request : Request) (gate : EnvelopeGate old.machine request) (generation commit : Nat)
    (requestAck : request.payload = .ack generation commit)
    (accepted : Machine.preparePayload old.machine (.ack generation commit) = .ok (Machine.stageAckEmpty old.machine)) :
    Mirrors spec (.ready old) request
      (prepared spec (acknowledgedEmptyReady spec old) (.presented old.machine.commitId) [] []
        none false request.transportSeq []) := by
  refine ⟨old.machine,⟨⟨request.epoch.toCore,request.transportSeq,true⟩,.ack generation commit⟩,?_,?_⟩
  · simp [projectedInput,prepared,requestAck]
  · rw [machine_prepared old.machine request gate _ _ accepted]
    exact ⟨rfl,rfl,rfl,rfl⟩
end Lakeport.Web.Session2
