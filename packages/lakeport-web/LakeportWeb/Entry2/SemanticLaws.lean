import LakeportWeb.Entry2.PublishedLaws
namespace Lakeport.Web.Entry2
open Lakeport Host.Renderer Wire2
variable {D Msg Meta Ref CE IE : Type}

theorem project_semantic (adapter : Adapter Meta Ref CE IE)
    (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (request : Session2.Request)
    (candidate : Session2.Prepared spec) (value : Projected)
    (_done : project adapter spec request candidate = .ok value) :
    value.publicMessage.fields.valid = true := value.publicMessage.valid

/-- The actual installed outbound bytes decode to a checked semantic message. -/
theorem enter_installed_semantic (adapter : Adapter Meta Ref CE IE)
    (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (prior : Session2.State spec)
    (raw : Wire.Raw.Bytes) (caps : Caps) (next : Session2.Prepared spec) (output : Outputs)
    (validCaps : allowed caps = true)
    (installed : enter adapter spec prior raw caps = .installed next output) :
    ∃ message : Reply2.Message, Reply2.decode output.publicBytes = .ok message ∧
      message.fields.valid = true := by
  obtain ⟨decoded,value,words,_,_,_,_,_,_,_,encoded,_⟩ :=
    enter_installed_bytes adapter spec prior raw caps next output validCaps installed
  exact ⟨value.publicMessage,Reply2.decode_encode _ _ encoded,value.publicMessage.valid⟩
end Lakeport.Web.Entry2
