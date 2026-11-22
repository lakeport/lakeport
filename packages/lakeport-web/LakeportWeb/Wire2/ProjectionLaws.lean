import LakeportWeb.Wire2.MetadataLaws
import LakeportWeb.Wire2.SnapshotProjection
import LakeportWeb.Wire2.OutcomeLaws
namespace Lakeport.Web.Wire2.Model
open Lakeport Host Host.Protocol Host.Renderer

theorem reply_fields (metadata : Meta → Except Error Reply2.Structural.Metadata)
    (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (request : Session2.Request)
    (candidate : Session2.Prepared spec) (message : Reply2.Structural.Message)
    (done : replyFields metadata spec request candidate = .ok message) :
    header candidate = .ok message.header ∧ candidate.ops.mapM op = .ok message.ops ∧
      candidate.presented.mapM presented = .ok message.presented ∧
      candidate.app.mapM metadata = .ok message.metadata ∧ appInfo spec request = .ok message.appInfo := by
  unfold replyFields at done
  obtain ⟨headerValue,headerDone,more⟩ := (DataCodec.except_bind_ok _ _ _).mp done
  obtain ⟨ops,opsDone,more⟩ := (DataCodec.except_bind_ok _ _ _).mp more
  obtain ⟨images,imagesDone,more⟩ := (DataCodec.except_bind_ok _ _ _).mp more
  obtain ⟨metadataValue,metadataDone,more⟩ := (DataCodec.except_bind_ok _ _ _).mp more
  obtain ⟨info,infoDone,finished⟩ := (DataCodec.except_bind_ok _ _ _).mp more
  change Except.ok (Reply2.Structural.Message.mk headerValue ops images metadataValue info) = .ok message at finished
  cases finished
  exact ⟨headerDone,opsDone,imagesDone,metadataDone,infoDone⟩

def widePresented (image : Reply2.Structural.Presented) : Session2.CommandImage :=
  ⟨⟨image.commitId.toNat,image.index.toNat⟩,image.bytes⟩

theorem presented_exact (value : Session2.CommandImage) (image : Reply2.Structural.Presented)
    (done : presented value = .ok image) : widePresented image = value := by
  unfold presented at done
  obtain ⟨cid,cidDone,more⟩ := (DataCodec.except_bind_ok _ _ _).mp done
  obtain ⟨index,indexDone,more⟩ := (DataCodec.except_bind_ok _ _ _).mp more
  obtain ⟨length,lengthDone,finished⟩ := (DataCodec.except_bind_ok _ _ _).mp more
  change Except.ok (Reply2.Structural.Presented.mk cid index value.bytes) = .ok image at finished
  cases finished
  unfold widePresented
  rw [narrow_exact _ _ cidDone,narrow_exact _ _ indexDone]

private theorem mapped_exact (forward : α → Except ε β) (wide : β → α)
    (one : ∀ value image, forward value = .ok image → wide image = value)
    (values : List α) (images : List β) (done : values.mapM forward = .ok images) : images.map wide = values := by
  induction values generalizing images with
  | nil => change Except.ok [] = .ok images at done; cases done; rfl
  | cons value values ih =>
      simp only [List.mapM_cons] at done
      obtain ⟨image,first,more⟩ := (DataCodec.except_bind_ok _ _ _).mp done
      obtain ⟨tail,rest,finished⟩ := (DataCodec.except_bind_ok _ _ _).mp more
      change Except.ok (image::tail) = .ok images at finished
      cases finished
      simp [one value image first,ih tail rest]

theorem reply_presented_exact (metadata : Meta → Except Error Reply2.Structural.Metadata)
    (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (request : Session2.Request)
    (candidate : Session2.Prepared spec) (message : Reply2.Structural.Message)
    (done : replyFields metadata spec request candidate = .ok message) :
    message.presented.map widePresented = candidate.presented :=
  mapped_exact presented widePresented presented_exact _ _ (reply_fields metadata spec request candidate message done).2.2.1

theorem reply_app_metadata_exact
    (spec : Session2.Spec D Msg Producer.AppAdapter.Metadata Ref CE IE E F C) (request : Session2.Request)
    (candidate : Session2.Prepared spec) (message : Reply2.Structural.Message)
    (done : replyFields appMetadata spec request candidate = .ok message) :
    message.metadata.bind wideAppMetadata = candidate.app := by
  have projected := (reply_fields appMetadata spec request candidate message done).2.2.2.1
  cases source : candidate.app with
  | none =>
      rw [source] at projected
      change Except.ok none = .ok message.metadata at projected
      rw [← Except.ok.inj projected]
      rfl
  | some value =>
      rw [source,Option.mapM_some] at projected
      cases encoded : appMetadata value with
      | error error => simp [encoded,Except.map] at projected
      | ok image =>
          rw [encoded] at projected
          change Except.ok (some image) = .ok message.metadata at projected
          rw [← Except.ok.inj projected]
          exact appMetadata_exact value image encoded

/-- Ordered words/images are derived from the actual public ACK's prior held
    commands; the wire projection does not select input/drain bounds again. -/
theorem installed_reply_presented (metadata : Meta → Except Error Reply2.Structural.Metadata)
    (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (prior : Session2.State spec)
    (request : Session2.Request) (verdict : Session2.EncodeVerdict) (candidate : Session2.Prepared spec)
    (message : Reply2.Structural.Message) (commit : Nat)
    (installed : Session2.step spec prior request verdict = .installed candidate)
    (ack : candidate.outcome = .presented commit)
    (projected : replyFields metadata spec request candidate = .ok message) :
    ∃ old : Session2.Ready spec, prior = .ready old ∧ ∃ images,
      Session2.commonImages spec.assignedImage (Session2.assignedTerms old.machine.commitId (Session2.heldTerms old.machine)) = .ok images ∧
      message.presented.map widePresented = Session2.stampedImages commit images := by
  obtain ⟨old,priorEq,images,encoded,commands⟩ :=
    Session2.step_presented_images spec prior request verdict candidate commit installed ack
  exact ⟨old,priorEq,images,encoded,(reply_presented_exact metadata spec request candidate message projected).trans commands⟩

theorem reply_appInfo_initialize (metadata : Meta → Except Error Reply2.Structural.Metadata)
    (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (request : Session2.Request)
    (candidate : Session2.Prepared spec) (message : Reply2.Structural.Message) (info : Reply2.Structural.AppInfo)
    (projected : replyFields metadata spec request candidate = .ok message) (present : message.appInfo = some info) :
    request.payload = .initialize ∧ info.mode = mode spec.mode ∧ info.descriptor = spec.descriptor := by
  have encoded := (reply_fields metadata spec request candidate message projected).2.2.2.2
  rw [present] at encoded
  exact appInfo_success_initialize spec request info encoded

theorem installed_reply_appInfo_pending (metadata : Meta → Except Error Reply2.Structural.Metadata)
    (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (prior : Session2.State spec)
    (request : Session2.Request) (verdict : Session2.EncodeVerdict) (candidate : Session2.Prepared spec)
    (message : Reply2.Structural.Message) (info : Reply2.Structural.AppInfo)
    (installed : Session2.step spec prior request verdict = .installed candidate)
    (projected : replyFields metadata spec request candidate = .ok message) (present : message.appInfo = some info) :
    ∃ pending, prior = .pending pending ∧ candidate.outcome = .remounting 1 ∧
      candidate.inputConsumed = false ∧ candidate.app = none :=
  installed_initialize_pending spec prior request verdict candidate
    (reply_appInfo_initialize metadata spec request candidate message info projected present).1 installed
end Lakeport.Web.Wire2.Model
