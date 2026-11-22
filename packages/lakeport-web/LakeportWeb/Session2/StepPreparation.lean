import LakeportWeb.Session2.ByteTrace
namespace Lakeport.Web.Session2

theorem step_installed_preparation (spec : Spec D Msg Meta Ref CE IE E F C) (prior : State spec)
    (request : Request) (verdict : EncodeVerdict) (candidate : Prepared spec)
    (installed : step spec prior request verdict = .installed candidate) :
    prepare spec prior request = .prepared candidate := by
  have ok := (step_installed_bytes spec prior request verdict candidate installed).1
  subst verdict
  cases prepared : prepare spec prior request <;> simp [step,deliver,prepared] at installed
  case prepared next => cases installed; rfl
end Lakeport.Web.Session2
