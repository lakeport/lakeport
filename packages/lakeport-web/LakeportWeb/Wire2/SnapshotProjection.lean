import LakeportWeb.Wire2.ModelLaws
import LakeportWeb.Wire2.CodecSupport
import LakeportWeb.Session2.ActualFields
namespace Lakeport.Web.Wire2.Model
open Lakeport Host Host.Protocol Host.Renderer

def wideBinding (binding : Snapshot.Binding) : Session2.SnapshotBinding :=
  ⟨binding.hostEpoch.map UInt32.toNat,binding.requestSeq.toNat,binding.generation.toNat,
    binding.presentationCommit.toNat,⟨binding.appCommit.toNat⟩,binding.count.toNat,binding.imageBytes.toNat⟩
def wideSnapshot (message : Snapshot.Message) : Session2.Snapshot := ⟨wideBinding message.binding,message.images⟩

theorem epoch_exact (value : Wire.Request.HostEpoch Nat) (image : Wire.Request.HostEpoch UInt32)
    (done : epoch value = .ok image) : image.map UInt32.toNat = value := by
  unfold epoch at done
  obtain ⟨owner,ownerDone,more⟩ := (DataCodec.except_bind_ok _ _ _).mp done
  obtain ⟨lifetime,lifetimeDone,more⟩ := (DataCodec.except_bind_ok _ _ _).mp more
  obtain ⟨reload,reloadDone,finished⟩ := (DataCodec.except_bind_ok _ _ _).mp more
  change Except.ok (Wire.Request.HostEpoch.mk owner lifetime reload) = .ok image at finished
  cases finished
  simp only [Wire.Request.HostEpoch.map]
  rw [narrow_exact _ _ ownerDone,narrow_exact _ _ lifetimeDone,narrow_exact _ _ reloadDone]

private theorem checked_images_exact (images projected : List Wire.Raw.Bytes)
    (done : images.mapM (fun bytes => do
      let _ ← narrow bytes.length
      pure bytes) = .ok projected) : projected = images := by
  have one (bytes image : Wire.Raw.Bytes) (done : (do
      let _ ← narrow bytes.length
      pure bytes : Except Error Wire.Raw.Bytes) = .ok image) :
      (Except.ok image : Except Error Wire.Raw.Bytes) = .ok bytes := by
    obtain ⟨length,checked,finished⟩ := (DataCodec.except_bind_ok _ _ _).mp done
    change Except.ok bytes = .ok image at finished
    cases finished
    rfl
  have round := CodecSupport.mapM_roundtrip _ (fun bytes => (Except.ok bytes : Except Error Wire.Raw.Bytes))
    one images projected done
  have mapOk (values : List Wire.Raw.Bytes) :
      values.mapM (fun bytes => (Except.ok bytes : Except Error Wire.Raw.Bytes)) = .ok values := by
    induction values with
    | nil => rfl
    | cons value values ih => simp [List.mapM_cons,ih]
  rw [mapOk] at round
  exact Except.ok.inj round

theorem snapshot_exact (value : Session2.Snapshot) (image : Snapshot.Message)
    (done : snapshot value = .ok image) : wideSnapshot image = value := by
  unfold snapshot at done
  dsimp only at done
  split at done
  · contradiction
  · split at done
    · contradiction
    · obtain ⟨hostEpoch,epochDone,more⟩ := (DataCodec.except_bind_ok _ _ _).mp done
      obtain ⟨seq,seqDone,more⟩ := (DataCodec.except_bind_ok _ _ _).mp more
      obtain ⟨generation,generationDone,more⟩ := (DataCodec.except_bind_ok _ _ _).mp more
      obtain ⟨commit,commitDone,more⟩ := (DataCodec.except_bind_ok _ _ _).mp more
      obtain ⟨appCommit,appDone,more⟩ := (DataCodec.except_bind_ok _ _ _).mp more
      obtain ⟨count,countDone,more⟩ := (DataCodec.except_bind_ok _ _ _).mp more
      obtain ⟨total,totalDone,more⟩ := (DataCodec.except_bind_ok _ _ _).mp more
      obtain ⟨images,imagesDone,finished⟩ := (DataCodec.except_bind_ok _ _ _).mp more
      change Except.ok (Snapshot.Message.mk ⟨hostEpoch,seq,generation,commit,appCommit,count,total⟩ images) = .ok image at finished
      cases finished
      unfold wideSnapshot wideBinding
      rw [epoch_exact _ _ epochDone,narrow_exact _ _ seqDone,narrow_exact _ _ generationDone,
        narrow_exact _ _ commitDone,narrow_exact _ _ appDone,narrow_exact _ _ countDone,
        narrow_exact _ _ totalDone,checked_images_exact _ _ imagesDone]

def ModelSnapshotValid (value : Session2.Snapshot) : Prop :=
  value.binding.count = value.images.length ∧ value.binding.imageBytes = Snapshot.byteTotal value.images

theorem byteTotal_eq (images : List Wire.Raw.Bytes) :
    Snapshot.byteTotal images = Producer.CommandBytes.byteTotal images := by
  induction images with
  | nil => rfl
  | cons image images ih => simpa [Snapshot.byteTotal,Producer.CommandBytes.byteTotal] using congrArg (image.length + ·) ih

private theorem snapshot_image_valid (spec : Session2.Spec D Msg Meta Ref CE IE E F C)
    (candidate : Session2.Prepared spec) (value : Session2.Snapshot)
    (safe : Session2.SnapshotImages spec candidate) (present : candidate.snapshot = some value) :
    ModelSnapshotValid value := by
  cases mode : spec.mode <;> cases outcome : candidate.outcome <;>
    simp only [Session2.SnapshotImages,mode,outcome] at safe
  all_goals first
    | (rw [safe] at present; contradiction)
    | (obtain ⟨snapshot,held,snapshotEq,heldEq,commitEq,images,bindingEq⟩ := safe
       have same := Option.some.inj (snapshotEq.symm.trans present)
       subst snapshot
       have count := Session2.images_count spec.assignedImage (Session2.assignedTerms held.commitId held.commands) value.images
         (Session2.commonImages_sound _ _ _ images)
       rw [ModelSnapshotValid,bindingEq]
       exact ⟨by simpa using count.symm,(byteTotal_eq value.images).symm⟩)

theorem prepare_snapshot_valid (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (prior : Session2.State spec)
    (request : Session2.Request) (candidate : Session2.Prepared spec) (value : Session2.Snapshot)
    (prepared : Session2.prepare spec prior request = .prepared candidate)
    (present : candidate.snapshot = some value) : ModelSnapshotValid value := by
  have safe : Session2.ByteSafe spec prior candidate := by
    simpa only [prepared,Session2.AllPrepared] using Session2.prepare_bytes spec prior request
  exact snapshot_image_valid spec candidate value safe.2 present

theorem installed_snapshot_valid (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (prior : Session2.State spec)
    (request : Session2.Request) (verdict : Session2.EncodeVerdict) (candidate : Session2.Prepared spec)
    (value : Session2.Snapshot) (installed : Session2.step spec prior request verdict = .installed candidate)
    (present : candidate.snapshot = some value) : ModelSnapshotValid value :=
  snapshot_image_valid spec candidate value (Session2.step_installed_bytes spec prior request verdict candidate installed).2.2 present
end Lakeport.Web.Wire2.Model
