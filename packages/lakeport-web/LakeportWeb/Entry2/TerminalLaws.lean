import LakeportWeb.Entry2.EnterLaws
import LakeportWeb.Entry2.FitLaws
namespace Lakeport.Web.Entry2
open Lakeport Host.Renderer Wire2
variable {D Msg Meta Ref CE IE : Type}

theorem admit_terminal_image (adapter : Adapter Meta Ref CE IE)
    (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (request : Session2.Request)
    (candidate : Session2.Prepared spec) (caps : Caps) (cause : Terminal Ref CE IE)
    (validCaps : allowed caps = true) (shaped : shape candidate = .ok ())
    (terminal : admit adapter spec request candidate caps = .terminal cause) :
    ∃ error, cause = .encoder (.projection error) ∧ error ≠ .outOfRange ∧
      project adapter spec request candidate = .error error := by
  cases projected : project adapter spec request candidate with
  | error error =>
    cases error <;> simp_all [admit,rangeResult]
  | ok value =>
    cases narrowed : narrowNeeds (needs value) with
    | error error => simp [admit,shaped,projected,narrowed,rangeResult] at terminal
    | ok words =>
      by_cases overflow : (needs value).needPublic > caps.publicCap.toNat ∨
          (needs value).needHeld > caps.heldCap.toNat
      · simp [admit,shaped,projected,narrowed,overflow] at terminal
      · have publicFit : (needs value).needPublic ≤ caps.publicCap.toNat := by omega
        have heldFit : (needs value).needHeld ≤ caps.heldCap.toNat := by omega
        obtain ⟨output,installed,_⟩ := admit_fit_productive adapter spec request candidate caps value words
          validCaps shaped projected narrowed publicFit heldFit
        rw [installed] at terminal
        contradiction

theorem finish_prepared_terminal_image (adapter : Adapter Meta Ref CE IE)
    (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (prior : Session2.State spec)
    (request : Session2.Request) (candidate : Session2.Prepared spec)
    (caps : Caps) (cause : Terminal Ref CE IE) (validCaps : allowed caps = true)
    (prepared : Session2.prepare spec prior request = .prepared candidate)
    (terminal : finish adapter spec request (.prepared candidate) caps = .terminal cause) :
    ∃ error, cause = .encoder (.projection error) ∧ error ≠ .outOfRange ∧
      project adapter spec request candidate = .error error :=
  admit_terminal_image adapter spec request candidate caps cause validCaps
    (shape_from_prepare prior request candidate prepared) terminal

end Lakeport.Web.Entry2
