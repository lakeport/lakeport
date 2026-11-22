import LakeportAppMemo
import AppMemoFixtures
import Lean
open Lean Elab Command
namespace AppMemoIRAudit

/-- Fuel makes audit incompleteness explicit; this is tooling, not production. -/
def refs (fuel : Nat) (body : IR.FnBody) : List Name × Nat × Bool :=
  match fuel with
  | 0 => ([],0,false)
  | n+1 =>
    let combine := fun (a b : List Name × Nat × Bool) => (a.1 ++ b.1, a.2.1 + b.2.1, a.2.2 && b.2.2)
    match body with
    | .vdecl _ _ e tail =>
      let r := refs n tail
      match e with
      | .fap name _ | .pap name _ => (name :: r.1,r.2.1,r.2.2)
      | .ap _ _ => (r.1,r.2.1+1,r.2.2)
      | _ => r
    | .jdecl _ _ value tail => combine (refs n value) (refs n tail)
    | .set _ _ _ tail | .setTag _ _ tail | .uset _ _ _ tail | .sset _ _ _ _ _ tail |
      .inc _ _ _ _ tail | .dec _ _ _ _ tail | .del _ tail => refs n tail
    | .case _ _ _ alternatives => alternatives.toList.foldl (fun acc alt => combine acc (refs n alt.body)) ([],0,true)
    | _ => ([],0,true)

def walk (env : Environment) (fuel : Nat) (todo seen : List Name) : CommandElabM Unit := do
  match fuel with
  | 0 => throwError "IR closure fuel exhausted"
  | n+1 =>
    match todo with
    | [] => pure ()
    | name :: tail =>
      if name ∈ seen then walk env n tail seen
      else
        match IR.findEnvDecl env name with
        | none =>
          logInfo m!"IR MISSING {name}"
          walk env n tail (name::seen)
        | some (.extern ..) =>
          logInfo m!"IR EXTERN {name}"
          walk env n tail (name::seen)
        | some (.fdecl _ _ _ body _) =>
          let result := refs 10000 body
          if !result.2.2 then throwError "IR body traversal incomplete {name}"
          let edges := String.intercalate "," (result.1.map toString)
          logInfo m!"IR BODY {name}\t{result.2.1}\t{edges}"
          walk env n (result.1 ++ tail) (name::seen)

elab "audit_app_memo_ir" : command => do
  let roots := [`Lakeport.AppMemo.ostepExternal,`Lakeport.AppMemo.orunQueued,
    `Lakeport.AppMemo.oinitializeApp,`Lakeport.AppMemo.oprepareNamedExternal,
    `Lakeport.AppMemo.oprepareNamedTermExternal,`AppMemoFixtures.appInitial,
    `AppMemoFixtures.Diamond.cold,`RuntimeSmoke.plan,`ReactiveApp.Rows.runtime]
  for root in roots do logInfo m!"IR ROOT {root}"
  walk (← getEnv) 100000 roots []
end AppMemoIRAudit
audit_app_memo_ir
