import LakeportWeb.Entry2.Composition
namespace Lakeport.Web.Entry2
open Lakeport Host.Renderer Wire2
variable {D Msg Meta Ref CE IE : Type}

theorem admit_installed_bytes (adapter : Adapter Meta Ref CE IE)
    (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (request : Session2.Request)
    (candidate next : Session2.Prepared spec) (caps : Caps) (output : Outputs)
    (installed : admit adapter spec request candidate caps = .installed next output) :
    next = candidate ∧ ∃ value words,
      shape candidate = .ok () ∧ project adapter spec request candidate = .ok value ∧
      narrowNeeds (needs value) = .ok words ∧
      (needs value).needPublic ≤ caps.publicCap.toNat ∧
      (needs value).needHeld ≤ caps.heldCap.toNat ∧
      Reply2.encode value.publicMessage = .ok output.publicBytes ∧
      Snapshot.encodeOptional value.snapshot = .ok output.heldBytes ∧
      output.publicBytes.length = (needs value).needPublic ∧
      output.heldBytes.length = (needs value).needHeld := by
  cases hs : shape candidate with
  | error error => simp [admit,hs] at installed
  | ok _ =>
    cases hp : project adapter spec request candidate with
    | error error => cases error <;> simp [admit,hs,hp,rangeResult] at installed
    | ok value =>
      cases hn : narrowNeeds (needs value) with
      | error error => simp [admit,hs,hp,hn,rangeResult] at installed
      | ok words =>
        by_cases cap : (needs value).needPublic > caps.publicCap.toNat ∨
            (needs value).needHeld > caps.heldCap.toNat
        · simp [admit,hs,hp,hn,cap] at installed
        · cases he : Reply2.encode value.publicMessage with
          | error error => simp [admit,hs,hp,hn,cap,he] at installed
          | ok publicBytes =>
            cases hh : Snapshot.encodeOptional value.snapshot with
            | error error => simp [admit,hs,hp,hn,cap,he,hh] at installed
            | ok heldBytes =>
              have same : candidate = next ∧ Outputs.mk publicBytes heldBytes = output := by
                simpa [admit,hs,hp,hn,cap,he,hh] using installed
              rcases same with ⟨rfl,rfl⟩
              have heldSize : heldBytes.length = (needs value).needHeld := by
                cases present : value.snapshot with
                | none => have empty : heldBytes = [] := by simpa [Snapshot.encodeOptional,present] using hh.symm
                          simp [empty,needs,present]
                | some snapshot =>
                  have encoded : Snapshot.encode snapshot = .ok heldBytes := by simpa [Snapshot.encodeOptional,present] using hh
                  simpa [needs,present] using (Snapshot.encode_size_exact _ _ encoded).1
              exact ⟨rfl,value,words,rfl,rfl,hn,by omega,by omega,he,hh,
                (Reply2.encode_size_exact _ _ he).1,heldSize⟩
end Lakeport.Web.Entry2
