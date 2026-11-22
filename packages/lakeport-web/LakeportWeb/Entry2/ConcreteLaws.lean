import LakeportWeb.Entry2.ErrorLaws
namespace Lakeport.Web.Entry2
open Lakeport Host.Renderer Wire2

private theorem narrow_range (value : Nat) : ErrorImage (Model.narrow value) (· = .outOfRange) :=
  errorImage_narrow value _ rfl

theorem oldLive_errorImage (value : Signals.RawHandle) : ErrorImage (Model.oldLive value) (· = .outOfRange) := by
  unfold Model.oldLive
  apply errorImage_bind (narrow_range _)
  intro graph
  apply errorImage_bind (narrow_range _)
  intro moduleWord
  apply errorImage_bind (narrow_range _)
  intro namespaceWord
  apply errorImage_bind (narrow_range _)
  intro owner
  apply errorImage_bind (narrow_range _)
  intro index
  apply errorImage_bind (narrow_range _)
  intro generation
  apply errorImage_bind (narrow_range _)
  intro _length
  exact errorImage_ok _ _

theorem subject_errorImage (value : App.SubjectDesc) : ErrorImage (Model.subject value) (· = .outOfRange) := by
  cases value with
  | none => exact errorImage_ok _ _
  | oldLive value => exact errorImage_bind (oldLive_errorImage value) (fun _ => errorImage_ok _ _)
  | tentative index => exact errorImage_bind (narrow_range index) (fun _ => errorImage_ok _ _)

theorem diagnostic_errorImage (value : App.ExternalAbort) : ErrorImage (Model.diagnostic value) (· = .outOfRange) := by
  unfold Model.diagnostic
  exact errorImage_bind (narrow_range value.step) (fun _ =>
    errorImage_bind (subject_errorImage value.subject) (fun _ => errorImage_ok _ _))

theorem appMetadata_errorImage (value : Producer.AppAdapter.Metadata) :
    ErrorImage (Model.appMetadata value) (· = .outOfRange) := by
  unfold Model.appMetadata
  apply errorImage_bind (errorImage_option _ _ _ (fun diagnostic _ => diagnostic_errorImage diagnostic))
  intro _diagnostic
  exact errorImage_ok _ _

theorem appMetadata_error_outOfRange (value : Producer.AppAdapter.Metadata) (error : Model.Error)
    (done : Model.appMetadata value = .error error) : error = .outOfRange := appMetadata_errorImage value error done

theorem commandFailure_errorImage (value : Session2.BatchFailure Producer.CommandBytes.EncodeError) :
    ErrorImage (Model.commandFailure value) (· = .outOfRange) := by
  cases value with
  | tooMany | totalTooLarge => exact errorImage_ok _ _
  | command index error =>
      unfold Model.commandFailure
      apply errorImage_bind (narrow_range index)
      intro _index
      cases error <;> exact errorImage_ok _ _

theorem appReject_errorImage (value : Model.AppRejection) : ErrorImage (Model.appReject value) (· = .outOfRange) := by
  cases value with
  | transport _ | refused _ | inbound _ | resource _ => exact errorImage_ok _ _
  | command error => exact commandFailure_errorImage error
  | capacity needPublic needHeld =>
      unfold Model.appReject
      exact errorImage_bind (narrow_range needPublic) (fun _ =>
        errorImage_bind (narrow_range needHeld) (fun _ => errorImage_ok _ _))

theorem appRejectX_error_outOfRange (value : Model.AppRejection) (error : Model.Error)
    (done : Model.appRejectX value = .error error) : error = .outOfRange := by
  exact errorImage_map (appReject_errorImage value) RejectX.Reason.base error done

theorem legacyMetadata_total (metadata : Session2.Legacy.Metadata) :
    ∃ image, Model.legacyMetadata metadata = .ok image := ⟨_,Model.legacyMetadata_exact metadata⟩

theorem appResource_coherence (reason : Machine.ResourceReason) :
    Model.appRejectX (.resource reason) = .ok (.base (.resource (Model.resource reason))) := rfl

theorem appCapacity_coherence (needPublic needHeld : Nat) (publicWord heldWord : UInt32)
    (publicDone : Model.narrow needPublic = .ok publicWord)
    (heldDone : Model.narrow needHeld = .ok heldWord) :
    Model.appRejectX (.capacity needPublic needHeld) = .ok (.base (.capacity publicWord heldWord)) := by
  simp [Model.appRejectX,Model.appReject,publicDone,heldDone,Except.map,bind,Except.bind]

theorem fixed_resource_encode (reason : Machine.ResourceReason) :
    RejectX.encode (.base (.resource (Model.resource reason))) =
      .ok (fixedBytes (.base (.resource (Model.resource reason)))) := fixedBytes_encode _

theorem fixed_capacity_encode (publicWord heldWord : UInt32) :
    RejectX.encode (.base (.capacity publicWord heldWord)) =
      .ok (fixedBytes (.base (.capacity publicWord heldWord))) := fixedBytes_encode _
end Lakeport.Web.Entry2
