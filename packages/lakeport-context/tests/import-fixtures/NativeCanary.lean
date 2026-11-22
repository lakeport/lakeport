module
import Lean
public section

namespace Lakeport.Context.ImportCanary

/-- Produces an actual native proof dependency on stock Lean 4.35. -/
theorem nativeArithmetic : (2 + 3 : Nat) = 5 := by
  native_decide

theorem ordinaryArithmetic : (2 + 3 : Nat) = 5 := by
  decide

@[extern c "lakeport_canary_c" llvm "lakeport_canary_llvm"]
def backendTarget (n : Nat) : Nat := n

end Lakeport.Context.ImportCanary
