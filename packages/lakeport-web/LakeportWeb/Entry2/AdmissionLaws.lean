import LakeportWeb.Entry2.Composition
namespace Lakeport.Web.Entry2
open Lakeport Host.Renderer Wire2
variable {D Msg Meta Ref CE IE : Type}

theorem admit_computed_delivery (adapter : Adapter Meta Ref CE IE)
    (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (prior : Session2.State spec)
    (request : Session2.Request) (candidate : Session2.Prepared spec) (caps : Caps) :
    ∃ verdict, Result.verdict (admit adapter spec request candidate caps) = some verdict ∧
      verdict ≠ .preflight ∧
      Result.core prior (admit adapter spec request candidate caps) =
        some (Session2.deliver spec prior (.prepared candidate) verdict) := by
  cases hs : shape candidate with
  | error error => exact ⟨.fault,by simp [admit,hs,Result.verdict,Result.core,Session2.deliver]⟩
  | ok _ =>
    cases hp : project adapter spec request candidate with
    | error error =>
      cases error <;> simp [admit,hs,hp,rangeResult,Result.verdict,Result.core,Session2.deliver]
    | ok value =>
      cases hn : narrowNeeds (needs value) with
      | error error =>
        exact ⟨.resource .wireValueOutOfRange,by
          simp [admit,hs,hp,hn,rangeResult,Result.verdict,Result.core,Session2.deliver]⟩
      | ok words =>
        by_cases cap : (needs value).needPublic > caps.publicCap.toNat ∨
            (needs value).needHeld > caps.heldCap.toNat
        · exact ⟨.capacity (needs value).needPublic (needs value).needHeld,by
            simp [admit,hs,hp,hn,cap,Result.verdict,Result.core,Session2.deliver]⟩
        · cases he : Reply2.encode value.publicMessage with
          | error error => exact ⟨.fault,by
              simp [admit,hs,hp,hn,cap,he,Result.verdict,Result.core,Session2.deliver]⟩
          | ok publicBytes =>
            cases hh : Snapshot.encodeOptional value.snapshot with
            | error error => exact ⟨.fault,by
                simp [admit,hs,hp,hn,cap,he,hh,Result.verdict,Result.core,Session2.deliver]⟩
            | ok heldBytes => exact ⟨.ok,by
                simp [admit,hs,hp,hn,cap,he,hh,Result.verdict,Result.core,Session2.deliver]⟩

theorem admit_core_at_computed_verdict (adapter : Adapter Meta Ref CE IE)
    (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (prior : Session2.State spec)
    (request : Session2.Request) (candidate : Session2.Prepared spec) (caps : Caps) :
    Result.core prior (admit adapter spec request candidate caps) =
      (Result.verdict (admit adapter spec request candidate caps)).map
        (Session2.deliver spec prior (.prepared candidate)) := by
  obtain ⟨verdict,computed,_,core⟩ := admit_computed_delivery adapter spec prior request candidate caps
  rw [computed]
  exact core

theorem admit_shape_error (adapter : Adapter Meta Ref CE IE)
    (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (request : Session2.Request)
    (candidate : Session2.Prepared spec) (caps : Caps) (error : Model.Error)
    (failed : shape candidate = .error error) :
    admit adapter spec request candidate caps = .terminal (.encoder (.shape error)) := by
  simp [admit,failed]

theorem admit_capacity_bytes (adapter : Adapter Meta Ref CE IE)
    (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (request : Session2.Request)
    (candidate : Session2.Prepared spec) (caps : Caps) (value : Projected) (words : Needs32)
    (shaped : shape candidate = .ok ())
    (projected : project adapter spec request candidate = .ok value)
    (narrowed : narrowNeeds (needs value) = .ok words)
    (overflow : (needs value).needPublic > caps.publicCap.toNat ∨
      (needs value).needHeld > caps.heldCap.toNat) :
    admit adapter spec request candidate caps =
      .refused (.capacity (needs value).needPublic (needs value).needHeld)
        (.base (.capacity words.publicWord words.heldWord)) ∧
    Result.outputs (admit adapter spec request candidate caps) =
      ⟨fixedBytes (.base (.capacity words.publicWord words.heldWord)),[]⟩ ∧
    Result.verdict (admit adapter spec request candidate caps) =
      some (.capacity (needs value).needPublic (needs value).needHeld) := by
  simp [admit,shaped,projected,narrowed,overflow,Result.outputs,Result.verdict]

end Lakeport.Web.Entry2
