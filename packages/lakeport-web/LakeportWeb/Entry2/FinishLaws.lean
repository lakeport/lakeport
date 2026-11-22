import LakeportWeb.Entry2.AdmissionLaws
namespace Lakeport.Web.Entry2
open Lakeport Host.Renderer Wire2
variable {D Msg Meta Ref CE IE : Type}

theorem finish_computed_delivery (adapter : Adapter Meta Ref CE IE)
    (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (prior : Session2.State spec)
    (request : Session2.Request) (preparation : Session2.Preparation spec) (caps : Caps) :
    ∃ verdict, Result.verdict (finish adapter spec request preparation caps) = some verdict ∧
      verdict ≠ .preflight ∧
      Result.core prior (finish adapter spec request preparation caps) =
        some (Session2.deliver spec prior preparation verdict) := by
  cases preparation with
  | prepared candidate => exact admit_computed_delivery adapter spec prior request candidate caps
  | internalFault fault => exact ⟨.ok,by simp [finish,Result.verdict,Result.core,Session2.deliver]⟩
  | rejected reason =>
    cases mapped : adapter.rejection reason with
    | ok wire =>
      cases reason <;> simp [finish,mapped,Result.verdict,Result.core,Session2.deliver]
    | error error =>
      cases error <;> cases reason <;> simp [finish,mapped,Result.verdict,Result.core,Session2.deliver]

theorem finish_core_at_computed_verdict (adapter : Adapter Meta Ref CE IE)
    (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (prior : Session2.State spec)
    (request : Session2.Request) (preparation : Session2.Preparation spec) (caps : Caps) :
    Result.core prior (finish adapter spec request preparation caps) =
      (Result.verdict (finish adapter spec request preparation caps)).map
        (Session2.deliver spec prior preparation) := by
  obtain ⟨verdict,computed,_,core⟩ := finish_computed_delivery adapter spec prior request preparation caps
  rw [computed]
  exact core

theorem finish_rejected_core (adapter : Adapter Meta Ref CE IE)
    (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (prior : Session2.State spec)
    (request : Session2.Request) (reason : Session2.Reject Ref CE IE) (caps : Caps) :
    Result.core prior (finish adapter spec request (.rejected reason) caps) = some (.rejected prior reason) := by
  cases mapped : adapter.rejection reason with
  | ok wire => simp [finish,mapped,Result.core]
  | error error => cases error <;> simp [finish,mapped,Result.core]

theorem finish_rejected_cap_independent (adapter : Adapter Meta Ref CE IE)
    (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (request : Session2.Request)
    (reason : Session2.Reject Ref CE IE) (left right : Caps) :
    finish adapter spec request (.rejected reason) left =
      finish adapter spec request (.rejected reason) right := rfl
end Lakeport.Web.Entry2
