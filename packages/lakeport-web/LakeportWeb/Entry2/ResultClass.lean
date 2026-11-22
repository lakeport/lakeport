import LakeportWeb.Entry2.Types
namespace Lakeport.Web.Entry2

/-- Actual Result constructor class. It is not an encoding verdict or a domain-commit flag. -/
inductive ResultClass where
  | preflight | undecoded | refused | installed | terminal
  deriving Repr, DecidableEq

variable {D Msg Meta Ref CE IE : Type} {spec : Session2.Spec D Msg Meta Ref CE IE E F C}

def Result.resultClass : Result spec → ResultClass
  | .preflight => .preflight
  | .undecoded .. => .undecoded
  | .refused .. => .refused
  | .installed .. => .installed
  | .terminal .. => .terminal

theorem resultClass_preflight_iff (r : Result spec) :
    r.resultClass = .preflight ↔ r = .preflight := by cases r <;> simp [Result.resultClass]

theorem resultClass_undecoded_iff (r : Result spec) :
    r.resultClass = .undecoded ↔ ∃ error wire, r = .undecoded error wire := by
  cases r <;> simp [Result.resultClass]

theorem resultClass_refused_iff (r : Result spec) :
    r.resultClass = .refused ↔ ∃ reason wire, r = .refused reason wire := by
  cases r <;> simp [Result.resultClass]

theorem resultClass_installed_iff (r : Result spec) :
    r.resultClass = .installed ↔ ∃ candidate output, r = .installed candidate output := by
  cases r <;> simp [Result.resultClass]

theorem resultClass_terminal_iff (r : Result spec) :
    r.resultClass = .terminal ↔ ∃ cause, r = .terminal cause := by
  cases r <;> simp [Result.resultClass]

/-- A malformed request constructor cannot be installed, independently of verdict conventions. -/
theorem undecoded_ne_installed (error : Wire2.Request2.Error) (wire : Wire2.Reject.RequestDecode) :
    (Result.undecoded error wire : Result spec).resultClass ≠ .installed := by simp [Result.resultClass]
end Lakeport.Web.Entry2
