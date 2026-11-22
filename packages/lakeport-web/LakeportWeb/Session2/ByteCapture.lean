import LakeportWeb.Session2.BytePrep
namespace Lakeport.Web.Session2
open Host Host.Protocol Host.Renderer Signals DataCodec

theorem prepareElementCapture_bytes (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (request : Request) (gate : EnvelopeGate old.machine request)
    (serial capturedGen : Nat) (event : ViewApi.ElementEvent)
    (idle : old.machine.phase = .idle) :
    AllPrepared (ByteSafe spec (.ready old))
      (prepareElementCapture spec old request serial capturedGen event idle) := by
  unfold prepareElementCapture
  split
  · trivial
  · split
    · trivial
    · exact prepareInput_bytes spec old request gate old.machine.replica.replica.textRecords
        old.machine.replica.replica.textExact old.machine.replica.consistent idle _

theorem prepareCapture_bytes (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (request : Request) (gate : EnvelopeGate old.machine request)
    (serial capturedGen : Nat) (kind : EventKind) (compSeq : Nat) (text : String) (origin : Origin)
    (idle : old.machine.phase = .idle) :
    AllPrepared (ByteSafe spec (.ready old))
      (prepareCapture spec old request serial capturedGen kind compSeq text origin idle) := by
  unfold prepareCapture
  split
  · split
    · split
      · trivial
      · split
        · trivial
        · split
          · trivial
          · exact prepareNoCommit_bytes spec old request gate old.machine.replica.replica.textRecords
              old.machine.replica.replica.textExact old.machine.replica.consistent idle .observationOnly none false
    · trivial
  · rename_i nodeId resolved
    try dsimp only
    split
    · trivial
    · rename_i admitted done
      let envelope : Protocol.Envelope :=
        ⟨request.epoch.toCore,request.transportSeq,capturedGen,nodeId,kind,compSeq,text,origin⟩
      let preserved := admitCapture_preserves_text old.machine.replica.replica.mounted
        old.machine.epoch old.machine.phase old.machine.replica.replica.lastValueWriteGen
        old.machine.generation old.machine.replica.replica.textRecords envelope admitted
        old.machine.replica.replica.textExact old.machine.replica.consistent done
      try dsimp only
      split
      · exact prepareNoCommit_bytes spec old request gate admitted.records preserved.1 preserved.2 idle
          .observationOnly none false
      · exact prepareInput_bytes spec old request gate admitted.records preserved.1 preserved.2 idle _
end Lakeport.Web.Session2
