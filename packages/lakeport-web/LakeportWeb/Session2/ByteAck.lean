import LakeportWeb.Session2.ByteCapture
namespace Lakeport.Web.Session2
open Host Host.Protocol Host.Renderer Signals DataCodec

theorem prepareAck_bytes (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (request : Request) (gate : EnvelopeGate old.machine request) (generation commit : Nat)
    (requestAck : request.payload = .ack generation commit) :
    AllPrepared (ByteSafe spec (.ready old))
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
              exact heldAck_byteSafe spec old held heldExact
                (old.machineInvariant.2.1 held heldExact).1 request.transportSeq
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
            exact emptyAck_byteSafe spec old heldExact request.transportSeq
          · rename_i held heldExact
            split
            · trivial
            · rename_i validHeld
              exact heldAck_byteSafe spec old held heldExact
                (old.machineInvariant.2.1 held heldExact).1 request.transportSeq
end Lakeport.Web.Session2
