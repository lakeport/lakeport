import LakeportWeb.Session2.ByteBoot
namespace Lakeport.Web.Session2
open Host Host.Protocol Host.Renderer Signals DataCodec

theorem prepareRetire_bytes (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec) (seq : Nat) :
    AllPrepared (ByteSafe spec (.ready old)) (prepareRetire spec old seq) := by
  apply noncommand_byteSafe <;> intro commit impossible <;> cases impossible

theorem prepareRemount_bytes (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec) (seq : Nat) :
    AllPrepared (ByteSafe spec (.ready old)) (prepareRemount spec old seq) := by
  unfold prepareRemount
  split
  · exact rendererFailure_allPrepared _ _
  · apply noncommand_byteSafe <;> intro commit impossible <;> cases impossible

theorem prepareRecovery_bytes (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec) (seq generation : Nat) :
    AllPrepared (ByteSafe spec (.ready old)) (prepareRecovery spec old seq generation) := by
  unfold prepareRecovery
  split
  · trivial
  · split
    · trivial
    · exact prepareRemount_bytes spec old seq

theorem preparePresentationFailed_bytes (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec) (seq generation : Nat) :
    AllPrepared (ByteSafe spec (.ready old)) (preparePresentationFailed spec old seq generation) := by
  cases phase : old.machine.phase with
  | idle => simp [preparePresentationFailed,phase,AllPrepared]
  | retired => simp [preparePresentationFailed,phase,AllPrepared]
  | awaitAck expected =>
      simp only [preparePresentationFailed,phase]
      split
      · trivial
      · exact prepareRemount_bytes spec old seq
  | awaitRemountAck expected =>
      simp only [preparePresentationFailed,phase]
      split
      · trivial
      · exact prepareRetire_bytes spec old seq
end Lakeport.Web.Session2
