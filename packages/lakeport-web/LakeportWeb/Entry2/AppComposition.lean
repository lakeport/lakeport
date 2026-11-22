import LakeportWeb.Entry2.TerminalLaws
namespace Lakeport.Web.Entry2
open Lakeport Host.Renderer Wire2
variable {D Msg Meta Ref CE IE : Type}

def appAdapter : Adapter Producer.AppAdapter.Metadata Producer.Refusal
    Producer.CommandBytes.EncodeError Session2.App.InboundError :=
  ⟨Model.appMetadata,Model.appRejectX⟩

theorem enter_terminal_of_range_images (adapter : Adapter Meta Ref CE IE)
    (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (prior : Session2.State spec)
    (raw : Wire.Raw.Bytes) (caps : Caps) (cause : Terminal Ref CE IE)
    (metadataRange : ∀ metadata error, adapter.metadata metadata = .error error → error = .outOfRange)
    (rejectionRange : ∀ reason error, adapter.rejection reason = .error error → error = .outOfRange)
    (validCaps : allowed caps = true) (terminal : enter adapter spec prior raw caps = .terminal cause) :
    ∃ decoded fault, Request2.decode raw = .ok decoded ∧
      Session2.prepare spec prior (Model.request decoded) = .internalFault fault ∧ cause = .fault fault := by
  cases decodedRaw : Request2.decode raw with
  | error error =>
    obtain ⟨wire,_,actual,_,_⟩ := enter_decode_error adapter spec prior raw caps error validCaps decodedRaw
    rw [actual] at terminal
    contradiction
  | ok decoded =>
    rw [enter_decoded adapter spec prior raw caps decoded validCaps decodedRaw] at terminal
    cases prepared : Session2.prepare spec prior (Model.request decoded) with
    | internalFault fault =>
      have equal : cause = .fault fault := by simpa [prepared,finish] using terminal.symm
      exact ⟨decoded,fault,rfl,prepared,equal⟩
    | rejected reason =>
      cases mapped : adapter.rejection reason with
      | ok wire => simp [prepared,finish,mapped] at terminal
      | error error =>
        have range := rejectionRange reason error mapped
        simp [prepared,finish,mapped,range] at terminal
    | prepared candidate =>
      have actual : finish adapter spec (Model.request decoded) (.prepared candidate) caps = .terminal cause := by
        simpa [prepared] using terminal
      obtain ⟨error,causeEq,nonrange,failed⟩ := finish_prepared_terminal_image adapter spec prior
        (Model.request decoded) candidate caps cause validCaps prepared actual
      have image := project_error_of_prepared adapter spec prior (Model.request decoded) candidate error prepared failed
      rcases image with range | ⟨metadata,_,failed⟩
      · exact False.elim (nonrange range)
      · exact False.elim (nonrange (metadataRange metadata error failed))

theorem app_enter_terminal (spec : Session2.Spec D Msg Producer.AppAdapter.Metadata Producer.Refusal
    Producer.CommandBytes.EncodeError Session2.App.InboundError E F C) (prior : Session2.State spec)
    (raw : Wire.Raw.Bytes) (caps : Caps)
    (cause : Terminal Producer.Refusal Producer.CommandBytes.EncodeError Session2.App.InboundError)
    (validCaps : allowed caps = true) (terminal : enter appAdapter spec prior raw caps = .terminal cause) :
    ∃ decoded fault, Request2.decode raw = .ok decoded ∧
      Session2.prepare spec prior (Model.request decoded) = .internalFault fault ∧ cause = .fault fault :=
  enter_terminal_of_range_images appAdapter spec prior raw caps cause appMetadata_error_outOfRange
    appRejectX_error_outOfRange validCaps terminal
end Lakeport.Web.Entry2
