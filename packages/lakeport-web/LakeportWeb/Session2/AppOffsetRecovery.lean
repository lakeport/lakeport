import LakeportWeb.Session2.AppOffsetControl
namespace Lakeport.Web.Session2.App
open Lakeport.App Producer Signals DataCodec Host Host.Protocol Host.Renderer
section
variable {s : Schema} {plan : RuntimePlan s} {companion : Companion s plan}
  {mounted : CommandBytes.Mounted s} {descriptor : Bytes} {profile : Profile} {fuel : Nat} {mode : Mode}
local notation "configured" => specification s plan companion mounted descriptor profile fuel mode

theorem retire_offset_all (old : Ready configured) (offset : Offset configured old) (seq : Nat) :
    AllPrepared (fun candidate => Offset configured candidate.next) (prepareRetire configured old seq) := by
  exact offset

theorem remount_offset_all (old : Ready configured) (offset : Offset configured old) (seq : Nat) :
    AllPrepared (fun candidate => Offset configured candidate.next) (prepareRemount configured old seq) := by
  unfold prepareRemount
  split
  · exact rendererFailure_allPrepared _ _
  · exact offset

theorem recovery_offset_all (old : Ready configured) (offset : Offset configured old) (seq generation : Nat) :
    AllPrepared (fun candidate => Offset configured candidate.next) (prepareRecovery configured old seq generation) := by
  unfold prepareRecovery
  split
  · trivial
  · split
    · trivial
    · exact remount_offset_all old offset seq

theorem presentationFailed_offset_all (old : Ready configured) (offset : Offset configured old) (seq generation : Nat) :
    AllPrepared (fun candidate => Offset configured candidate.next) (preparePresentationFailed configured old seq generation) := by
  cases phase : old.machine.phase with
  | idle => simp [preparePresentationFailed,phase,AllPrepared]
  | retired => simp [preparePresentationFailed,phase,AllPrepared]
  | awaitAck expected =>
      simp only [preparePresentationFailed,phase]
      split
      · trivial
      · exact remount_offset_all old offset seq
  | awaitRemountAck expected =>
      simp only [preparePresentationFailed,phase]
      split
      · trivial
      · exact retire_offset_all old offset seq
end
end Lakeport.Web.Session2.App
