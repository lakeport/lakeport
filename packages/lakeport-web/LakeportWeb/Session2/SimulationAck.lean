import LakeportWeb.Session2.SimulationControl
namespace Lakeport.Web.Session2
open Host Host.Protocol Host.Renderer Signals DataCodec

theorem prepareAck_mirror (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (request : Request) (gate : EnvelopeGate old.machine request) (generation commit : Nat)
    (requestAck : request.payload = .ack generation commit) :
    AllPrepared (Mirrors spec (.ready old) request)
      (prepareAck spec old request.transportSeq generation commit) := by
  cases phase : old.machine.phase with
  | idle => simp [prepareAck,phase,AllPrepared]
  | retired => simp [prepareAck,phase,AllPrepared]
  | awaitAck expected =>
      simp only [prepareAck,phase]
      split
      · trivial
      · rename_i validGeneration
        split
        · trivial
        · rename_i validCommit
          split
          · trivial
          · rename_i held heldExact
            split
            · trivial
            · rename_i validHeld
              have accepted : Machine.preparePayload old.machine (.ack generation commit) =
                  .ok (Machine.stageAck old.machine held) := by
                simp [Machine.preparePayload,phase,validGeneration,validCommit,heldExact,validHeld]
              exact heldAck_mirror spec old request gate generation commit requestAck held
                (old.machineInvariant.2.1 held heldExact).1 accepted
  | awaitRemountAck expected =>
      simp only [prepareAck,phase]
      split
      · trivial
      · rename_i validGeneration
        split
        · trivial
        · rename_i validCommit
          split
          · rename_i heldExact
            have accepted : Machine.preparePayload old.machine (.ack generation commit) =
                .ok (Machine.stageAckEmpty old.machine) := by
              simp [Machine.preparePayload,phase,validGeneration,validCommit,heldExact]
            exact emptyAck_mirror spec old request gate generation commit requestAck accepted
          · rename_i held heldExact
            split
            · trivial
            · rename_i validHeld
              have accepted : Machine.preparePayload old.machine (.ack generation commit) =
                  .ok (Machine.stageAck old.machine held) := by
                simp [Machine.preparePayload,phase,validGeneration,validCommit,heldExact,validHeld]
              exact heldAck_mirror spec old request gate generation commit requestAck held
                (old.machineInvariant.2.1 held heldExact).1 accepted
end Lakeport.Web.Session2
