import LegacyWire
import LakeportWeb.Entry2.ConcreteLaws
namespace LegacyWire.Entry2Laws
open Lakeport Lakeport.Web Lakeport.Web.Wire2 Lakeport.Web.Entry2

def adapter : Adapter Session2.Legacy.Metadata Session2.Legacy.Refusal
    Producer.CommandBytes.EncodeError LegacyDifferential.InboundError :=
  ⟨Model.legacyMetadata,LegacyWire.reject⟩


theorem reject_errorImage (value : LegacyWire.Rejection) : ErrorImage (LegacyWire.reject value) (· = .outOfRange) := by
  cases value with
  | transport _ | refused _ | inbound _ | resource _ => exact errorImage_ok _ _
  | command error => exact errorImage_map (commandFailure_errorImage error) RejectX.Reason.base
  | capacity needPublic needHeld =>
      unfold LegacyWire.reject
      exact errorImage_bind (errorImage_narrow needPublic _ rfl) (fun _ =>
        errorImage_bind (errorImage_narrow needHeld _ rfl) (fun _ => errorImage_ok _ _))

theorem reject_error_outOfRange (value : LegacyWire.Rejection) (error : Model.Error)
    (done : LegacyWire.reject value = .error error) : error = .outOfRange := reject_errorImage value error done

theorem resource_coherence (reason : Host.Renderer.Machine.ResourceReason) :
    LegacyWire.reject (.resource reason) = .ok (.base (.resource (Model.resource reason))) := rfl

theorem capacity_coherence (needPublic needHeld : Nat) (publicWord heldWord : UInt32)
    (publicDone : Model.narrow needPublic = .ok publicWord)
    (heldDone : Model.narrow needHeld = .ok heldWord) :
    LegacyWire.reject (.capacity needPublic needHeld) = .ok (.base (.capacity publicWord heldWord)) := by
  simp [LegacyWire.reject,publicDone,heldDone,bind,Except.bind]
end LegacyWire.Entry2Laws
