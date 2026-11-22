import LakeportWeb.Entry2.EnterLaws
namespace Lakeport.Web.Entry2
open Lakeport Host.Renderer Wire2
variable {D Msg Meta Ref CE IE : Type}

theorem reply_encode_nonempty (message : Reply2.Message) (bytes : Wire.Raw.Bytes)
    (encoded : Reply2.encode message = .ok bytes) : bytes ≠ [] := by
  have exactSize := (Reply2.encode_size_exact message bytes encoded).1
  have positive : 0 < Reply2.frameSize message := by unfold Reply2.frameSize Reply2.Structural.frameSize; omega
  intro empty
  simp [empty] at exactSize
  omega

theorem admit_empty_iff_terminal (adapter : Adapter Meta Ref CE IE)
    (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (request : Session2.Request)
    (candidate : Session2.Prepared spec) (caps : Caps) :
    (Result.outputs (admit adapter spec request candidate caps)).publicBytes = [] ↔
      ∃ cause, admit adapter spec request candidate caps = .terminal cause := by
  have fixed (reason : RejectX.Reason) : fixedBytes reason ≠ [] := by
    have size := fixedBytes_length reason
    intro empty
    simp [empty] at size
  cases hs : shape candidate with
  | error error => simp [admit,hs,Result.outputs]
  | ok _ =>
    cases hp : project adapter spec request candidate with
    | error error => cases error <;> simp [admit,hs,hp,rangeResult,Result.outputs,fixed]
    | ok value =>
      cases hn : narrowNeeds (needs value) with
      | error error => simp [admit,hs,hp,hn,rangeResult,Result.outputs,fixed]
      | ok words =>
        by_cases cap : (needs value).needPublic > caps.publicCap.toNat ∨
            (needs value).needHeld > caps.heldCap.toNat
        · simp [admit,hs,hp,hn,cap,Result.outputs,fixed]
        · cases he : Reply2.encode value.publicMessage with
          | error error => simp [admit,hs,hp,hn,cap,he,Result.outputs]
          | ok publicBytes =>
            have nonempty := reply_encode_nonempty _ _ he
            cases hh : Snapshot.encodeOptional value.snapshot with
            | error error => simp [admit,hs,hp,hn,cap,he,hh,Result.outputs]
            | ok heldBytes => simp [admit,hs,hp,hn,cap,he,hh,Result.outputs,nonempty]

theorem finish_empty_iff_terminal (adapter : Adapter Meta Ref CE IE)
    (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (request : Session2.Request)
    (preparation : Session2.Preparation spec) (caps : Caps) :
    (Result.outputs (finish adapter spec request preparation caps)).publicBytes = [] ↔
      ∃ cause, finish adapter spec request preparation caps = .terminal cause := by
  have fixed (reason : RejectX.Reason) : fixedBytes reason ≠ [] := by
    have size := fixedBytes_length reason
    intro empty
    simp [empty] at size
  cases preparation with
  | prepared candidate => exact admit_empty_iff_terminal adapter spec request candidate caps
  | internalFault fault => simp [finish,Result.outputs]
  | rejected reason =>
    cases mapped : adapter.rejection reason with
    | ok wire => simp [finish,mapped,Result.outputs,fixed]
    | error error => cases error <;> simp [finish,mapped,Result.outputs,fixed]

theorem enter_empty_iff_terminal (adapter : Adapter Meta Ref CE IE)
    (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (prior : Session2.State spec)
    (raw : Wire.Raw.Bytes) (caps : Caps) (validCaps : allowed caps = true) :
    (Result.outputs (enter adapter spec prior raw caps)).publicBytes = [] ↔
      ∃ cause, enter adapter spec prior raw caps = .terminal cause := by
  cases decodedRaw : Request2.decode raw with
  | ok decoded =>
    rw [enter_decoded adapter spec prior raw caps decoded validCaps decodedRaw]
    exact finish_empty_iff_terminal adapter spec _ _ caps
  | error error =>
    obtain ⟨wire,_,actual,_,_⟩ := enter_decode_error adapter spec prior raw caps error validCaps decodedRaw
    rw [actual]
    have nonempty : fixedBytes (.base (.requestDecode wire)) ≠ [] := by
      have size := fixedBytes_length (.base (.requestDecode wire))
      intro empty
      simp [empty] at size
    simp [Result.outputs,nonempty]
end Lakeport.Web.Entry2
