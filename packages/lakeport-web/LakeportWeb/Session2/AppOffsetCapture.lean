import LakeportWeb.Session2.AppOffsetPrep
namespace Lakeport.Web.Session2.App
open Lakeport.App Producer Signals DataCodec Host Host.Protocol Host.Renderer
section
variable {s : Schema} {plan : RuntimePlan s} {companion : Companion s plan}
  {mounted : CommandBytes.Mounted s} {descriptor : Bytes} {profile : Profile} {fuel : Nat} {mode : Mode}
local notation "configured" => specification s plan companion mounted descriptor profile fuel mode

theorem elementCapture_offset_all (old : Ready configured) (offset : Offset configured old) (request : Request)
    (serial capturedGen : Nat) (event : ViewApi.ElementEvent) (idle : old.machine.phase = .idle) :
    AllPrepared (fun candidate => Offset configured candidate.next)
      (prepareElementCapture configured old request serial capturedGen event idle) := by
  unfold prepareElementCapture
  split
  · trivial
  · split
    · trivial
    · exact input_offset_all old offset old.machine.replica.replica.textRecords
        old.machine.replica.replica.textExact old.machine.replica.consistent idle request.transportSeq _

theorem capture_offset_all (old : Ready configured) (offset : Offset configured old) (request : Request)
    (serial capturedGen : Nat) (kind : EventKind) (compSeq : Nat) (text : String) (origin : Origin)
    (idle : old.machine.phase = .idle) :
    AllPrepared (fun candidate => Offset configured candidate.next)
      (prepareCapture configured old request serial capturedGen kind compSeq text origin idle) := by
  unfold prepareCapture
  split
  · split
    · split
      · trivial
      · split
        · trivial
        · split
          · trivial
          · exact noCommit_offset_all old offset old.machine.replica.replica.textRecords
              old.machine.replica.replica.textExact old.machine.replica.consistent idle request.transportSeq .observationOnly none false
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
      · exact noCommit_offset_all old offset admitted.records preserved.1 preserved.2 idle request.transportSeq
          .observationOnly none false
      · exact input_offset_all old offset admitted.records preserved.1 preserved.2 idle request.transportSeq _
end
end Lakeport.Web.Session2.App
