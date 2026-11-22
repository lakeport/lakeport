import LakeportWeb.Session2.AppOffsetCapture
namespace Lakeport.Web.Session2.App
open Lakeport.App Producer Signals DataCodec Host Host.Protocol Host.Renderer
section
variable {s : Schema} {plan : RuntimePlan s} {companion : Companion s plan}
  {mounted : CommandBytes.Mounted s} {descriptor : Bytes} {profile : Profile} {fuel : Nat} {mode : Mode}
local notation "configured" => specification s plan companion mounted descriptor profile fuel mode

theorem heldAck_offset_all (old : Ready configured) (offset : Offset configured old)
    (held : Held Term) (commit : held.commitId = old.machine.commitId) (seq : Nat) :
    AllPrepared (fun candidate => Offset configured candidate.next) (prepareHeldAck configured old held commit seq) := by
  unfold prepareHeldAck
  split
  · trivial
  · exact offset

theorem ack_offset_all (old : Ready configured) (offset : Offset configured old)
    (seq generation commit : Nat) :
    AllPrepared (fun candidate => Offset configured candidate.next)
      (prepareAck configured old seq generation commit) := by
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
              exact heldAck_offset_all old offset held
                (old.machineInvariant.2.1 held heldExact).1 seq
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
            exact offset
          · rename_i held heldExact
            split
            · trivial
            · rename_i validHeld
              exact heldAck_offset_all old offset held
                (old.machineInvariant.2.1 held heldExact).1 seq
end
end Lakeport.Web.Session2.App
