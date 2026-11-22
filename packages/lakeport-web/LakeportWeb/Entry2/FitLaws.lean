import LakeportWeb.Entry2.Composition
namespace Lakeport.Web.Entry2
open Lakeport Host.Renderer Wire2
variable {D Msg Meta Ref CE IE : Type}

theorem admit_fit_productive (adapter : Adapter Meta Ref CE IE)
    (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (request : Session2.Request)
    (candidate : Session2.Prepared spec) (caps : Caps) (value : Projected) (words : Needs32)
    (validCaps : allowed caps = true) (shaped : shape candidate = .ok ())
    (projected : project adapter spec request candidate = .ok value)
    (narrowed : narrowNeeds (needs value) = .ok words)
    (publicFit : (needs value).needPublic ≤ caps.publicCap.toNat)
    (heldFit : (needs value).needHeld ≤ caps.heldCap.toNat) :
    ∃ output, admit adapter spec request candidate caps = .installed candidate output ∧
      Reply2.encode value.publicMessage = .ok output.publicBytes ∧
      Snapshot.encodeOptional value.snapshot = .ok output.heldBytes ∧
      output.publicBytes.length = (needs value).needPublic ∧
      output.heldBytes.length = (needs value).needHeld := by
  have capsBound : 56 ≤ caps.publicCap.toNat ∧ caps.publicCap.toNat ≤ Wire.Raw.maxBytes ∧
      caps.heldCap.toNat ≤ Wire.Raw.maxBytes := of_decide_eq_true validCaps
  obtain ⟨publicBytes,publicDone⟩ := Reply2.encode_productive value.publicMessage
    (Nat.le_trans publicFit capsBound.2.1)
    (project_success_payloadAdmitted adapter request candidate value projected)
  have publicSize := (Reply2.encode_size_exact _ _ publicDone).1
  have optional : ∃ heldBytes, Snapshot.encodeOptional value.snapshot = .ok heldBytes ∧
      heldBytes.length = (needs value).needHeld := by
    cases present : value.snapshot with
    | none => exact ⟨[],rfl,by simp [needs,present]⟩
    | some snapshot =>
      have valid := project_snapshot_valid adapter request candidate value snapshot projected present
      have snapshotFit : Snapshot.frameSize snapshot ≤ Wire.Raw.maxBytes := by
        have fit := Nat.le_trans heldFit capsBound.2.2
        simpa [needs,present] using fit
      obtain ⟨bytes,done⟩ := Snapshot.encode_productive snapshot valid snapshotFit
      exact ⟨bytes,done,by simpa [needs,present] using (Snapshot.encode_size_exact _ _ done).1⟩
  obtain ⟨heldBytes,heldDone,heldSize⟩ := optional
  refine ⟨⟨publicBytes,heldBytes⟩,?_,publicDone,heldDone,publicSize,heldSize⟩
  have bounded : ¬((needs value).needPublic > caps.publicCap.toNat ∨
      (needs value).needHeld > caps.heldCap.toNat) := by omega
  simp [admit,shaped,projected,narrowed,bounded,publicDone,heldDone]
end Lakeport.Web.Entry2
