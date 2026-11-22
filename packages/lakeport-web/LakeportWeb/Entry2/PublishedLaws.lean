import LakeportWeb.Entry2.InstalledLaws
import LakeportWeb.Entry2.EnterLaws
namespace Lakeport.Web.Entry2
open Lakeport Host.Renderer Wire2
variable {D Msg Meta Ref CE IE : Type}

theorem enter_installed_bytes (adapter : Adapter Meta Ref CE IE)
    (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (prior : Session2.State spec)
    (raw : Wire.Raw.Bytes) (caps : Caps) (next : Session2.Prepared spec) (output : Outputs)
    (validCaps : allowed caps = true)
    (installed : enter adapter spec prior raw caps = .installed next output) :
    ∃ decoded value words,
      Request2.decode raw = .ok decoded ∧
      Session2.prepare spec prior (Model.request decoded) = .prepared next ∧
      shape next = .ok () ∧ project adapter spec (Model.request decoded) next = .ok value ∧
      narrowNeeds (needs value) = .ok words ∧
      (needs value).needPublic ≤ caps.publicCap.toNat ∧
      (needs value).needHeld ≤ caps.heldCap.toNat ∧
      Reply2.encode value.publicMessage = .ok output.publicBytes ∧
      Snapshot.encodeOptional value.snapshot = .ok output.heldBytes ∧
      output.publicBytes.length = (needs value).needPublic ∧
      output.heldBytes.length = (needs value).needHeld := by
  cases decodedRaw : Request2.decode raw with
  | error error =>
    obtain ⟨wire,_,actual,_,_⟩ := enter_decode_error adapter spec prior raw caps error validCaps decodedRaw
    rw [actual] at installed
    contradiction
  | ok decoded =>
    rw [enter_decoded adapter spec prior raw caps decoded validCaps decodedRaw] at installed
    cases preparation : Session2.prepare spec prior (Model.request decoded) with
    | internalFault fault => simp [preparation,finish] at installed
    | rejected reason =>
      cases mapped : adapter.rejection reason with
      | ok wire => simp [preparation,finish,mapped] at installed
      | error error => cases error <;> simp [preparation,finish,mapped] at installed
    | prepared candidate =>
      have admitted : admit adapter spec (Model.request decoded) candidate caps = .installed next output := by
        simpa [preparation,finish] using installed
      obtain ⟨equal,value,words,shaped,projected,narrowed,publicFit,heldFit,publicDone,heldDone,publicSize,heldSize⟩ :=
        admit_installed_bytes adapter spec (Model.request decoded) candidate next caps output admitted
      subst next
      exact ⟨decoded,value,words,rfl,preparation,shaped,projected,narrowed,publicFit,heldFit,
        publicDone,heldDone,publicSize,heldSize⟩
end Lakeport.Web.Entry2
