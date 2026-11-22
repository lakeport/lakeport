import LakeportStyle.App

/-! Boundary guarantees of the complete-element root. Styles and semantic props
are admitted together; no shadow, trailer or second capacity admission exists. -/
namespace LakeportStyle.StyledApp
open Lakeport.Web Lakeport.Web.Entry2

variable {D Msg E F C : Type} (ctx : Ctx D Msg E F C)
  (request : ByteArray) (publicCap heldCap : UInt32)

theorem step_preflight (gated : allowed ⟨publicCap, heldCap⟩ = false) :
    (step ctx request publicCap heldCap).kind = .preflight ∧
      (step ctx request publicCap heldCap).next = ctx ∧
      (step ctx request publicCap heldCap).pub = ByteArray.empty ∧
      (step ctx request publicCap heldCap).held = ByteArray.empty :=
  Root.stepWith_gated appAdapter ctx request publicCap heldCap gated

theorem step_next_of_not_installed
    (h : (step ctx request publicCap heldCap).kind ≠ .installed) :
    (step ctx request publicCap heldCap).next = ctx :=
  Root.stepWith_next_of_not_installed appAdapter ctx request publicCap heldCap h

theorem step_refused_sizes (h : (step ctx request publicCap heldCap).kind = .refused) :
    (step ctx request publicCap heldCap).pub.size = 56 ∧
      (step ctx request publicCap heldCap).held.size = 0 :=
  Root.stepWith_sizes_refused appAdapter ctx request publicCap heldCap h

theorem step_undecoded_sizes (h : (step ctx request publicCap heldCap).kind = .undecoded) :
    (step ctx request publicCap heldCap).pub.size = 56 ∧
      (step ctx request publicCap heldCap).held.size = 0 :=
  Root.stepWith_sizes_undecoded appAdapter ctx request publicCap heldCap h

theorem step_terminal_sizes (h : (step ctx request publicCap heldCap).kind = .terminal) :
    (step ctx request publicCap heldCap).pub.size = 0 ∧
      (step ctx request publicCap heldCap).held.size = 0 :=
  Root.stepWith_sizes_terminal appAdapter ctx request publicCap heldCap h

-- Like the earlier styled root, installation itself earns admissible caps.
-- This deliberately adds no valid-cap premise to the caller's guarantee.
theorem step_installed_fit (h : (step ctx request publicCap heldCap).kind = .installed) :
    1 ≤ (step ctx request publicCap heldCap).pub.size ∧
      (step ctx request publicCap heldCap).pub.size ≤ publicCap.toNat ∧
      (step ctx request publicCap heldCap).held.size ≤ heldCap.toNat := by
  have valid : allowed ⟨publicCap, heldCap⟩ = true := by
    cases gated : allowed ⟨publicCap, heldCap⟩ with
    | false =>
      have preflight := (step_preflight ctx request publicCap heldCap gated).1
      rw [h] at preflight
      contradiction
    | true => rfl
  exact Root.stepWith_installed_fit appAdapter ctx request publicCap heldCap valid h

theorem step_nonpreflight (validCaps : allowed ⟨publicCap, heldCap⟩ = true) :
    (step ctx request publicCap heldCap).kind ≠ .preflight :=
  Root.stepWith_nonpreflight appAdapter ctx request publicCap heldCap validCaps

end LakeportStyle.StyledApp
