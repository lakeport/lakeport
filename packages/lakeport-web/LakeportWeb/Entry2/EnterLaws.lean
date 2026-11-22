import LakeportWeb.Entry2.FinishLaws
namespace Lakeport.Web.Entry2
open Lakeport Host.Renderer Wire2
variable {D Msg Meta Ref CE IE : Type}

theorem enter_decoded_computed_step (adapter : Adapter Meta Ref CE IE)
    (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (prior : Session2.State spec)
    (raw : Wire.Raw.Bytes) (caps : Caps) (decoded : Request2.Request)
    (validCaps : allowed caps = true) (decodedRaw : Request2.decode raw = .ok decoded) :
    Result.core prior (enter adapter spec prior raw caps) =
      (Result.verdict (enter adapter spec prior raw caps)).map
        (Session2.step spec prior (Model.request decoded)) := by
  rw [enter_decoded adapter spec prior raw caps decoded validCaps decodedRaw]
  obtain ⟨verdict,computed,nonpreflight,core⟩ := finish_computed_delivery adapter spec prior
    (Model.request decoded) (Session2.prepare spec prior (Model.request decoded)) caps
  rw [computed]
  simpa [Session2.step,nonpreflight] using core

theorem enter_decode_error (adapter : Adapter Meta Ref CE IE)
    (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (prior : Session2.State spec)
    (raw : Wire.Raw.Bytes) (caps : Caps) (error : Request2.Error)
    (validCaps : allowed caps = true) (decodedRaw : Request2.decode raw = .error error) :
    ∃ wire, Model.requestDecode error = some wire ∧
      enter adapter spec prior raw caps = .undecoded error wire ∧
      Result.core prior (enter adapter spec prior raw caps) = none ∧
      Result.outputs (enter adapter spec prior raw caps) =
        ⟨fixedBytes (.base (.requestDecode wire)),[]⟩ := by
  obtain ⟨wire,mapped⟩ := Model.requestDecode_total_on_decode_error raw error decodedRaw
  exact ⟨wire,mapped,by simp [enter,validCaps,decodedRaw,mapped,Result.core,Result.outputs]⟩

theorem enter_no_requestMapping (adapter : Adapter Meta Ref CE IE)
    (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (prior : Session2.State spec)
    (raw : Wire.Raw.Bytes) (caps : Caps) (error : Request2.Error) :
    enter adapter spec prior raw caps ≠ .terminal (.requestMapping error) := by
  by_cases validCaps : allowed caps = true
  · cases decodedRaw : Request2.decode raw with
    | error error =>
      obtain ⟨wire,_,actual,_,_⟩ := enter_decode_error adapter spec prior raw caps error validCaps decodedRaw
      rw [actual]
      simp
    | ok decoded =>
      rw [enter_decoded adapter spec prior raw caps decoded validCaps decodedRaw]
      cases preparation : Session2.prepare spec prior (Model.request decoded) with
      | internalFault fault => simp [finish]
      | rejected reason =>
        cases mapped : adapter.rejection reason with
        | ok wire => simp [finish,mapped]
        | error error => cases error <;> simp [finish,mapped]
      | prepared candidate =>
        obtain ⟨verdict,computed,_,_⟩ := admit_computed_delivery adapter spec prior (Model.request decoded) candidate caps
        intro impossible
        have gone : Result.verdict (admit adapter spec (Model.request decoded) candidate caps) = none := by
          simpa [finish,Result.verdict] using congrArg Result.verdict impossible
        rw [computed] at gone
        contradiction
  · have gated : allowed caps = false := Bool.eq_false_iff.mpr validCaps
    rw [enter_preflight adapter spec prior raw caps gated]
    simp
end Lakeport.Web.Entry2
namespace Lakeport.Web.Entry2
open Lakeport Host.Renderer Wire2
variable {D Msg Meta Ref CE IE : Type}

/-- Lexically malformed requests never reach Session2, for every prior state,
    including pending/ready and arbitrary epoch/sequence combinations. -/
theorem enter_semantic_malformed (adapter : Adapter Meta Ref CE IE)
    (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (prior : Session2.State spec)
    (raw : Wire.Raw.Bytes) (caps : Caps) (fields : Request2.Structural.Request)
    (validCaps : allowed caps = true)
    (encoded : Request2.Structural.encode fields = .ok raw)
    (invalid : fields.payload.valid = false) :
    enter adapter spec prior raw caps = .undecoded .invalidRecord .invalidRecord ∧
    Result.core prior (enter adapter spec prior raw caps) = none ∧
    Result.outputs (enter adapter spec prior raw caps) =
      ⟨fixedBytes (.base (.requestDecode .invalidRecord)),[]⟩ := by
  have bad := Request2.decode_semantic_invalid fields raw encoded invalid
  simp [enter,validCaps,bad,Model.requestDecode,Result.core,Result.outputs]
end Lakeport.Web.Entry2
