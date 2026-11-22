module
import Lean
public section
namespace PrefreezeFixture
axiom TypeOnly : Type
axiom bodyOnly : TypeOnly
private axiom privateOnly : Nat
noncomputable def bodySubject : TypeOnly := bodyOnly
def typeSubject (x : TypeOnly) : TypeOnly := x
private noncomputable def hidden : Nat := privateOnly
noncomputable def privateSubject : Nat := hidden
def unrelated : Nat := 31
mutual
  inductive Left where
  | base : Left
  | step : Right → Left
  inductive Right where
  | step : Left → Right
end
def mutualSubject : Left := .base
unsafe def executableNine : Nat := 9
@[implemented_by executableNine] def logicalSeven : Nat := 7
def viaSeven : Nat := logicalSeven
partial def partialSubject (n : Nat) : Nat :=
  if n == 0 then 0 else partialSubject (n - 1)
@[extern "lean_nat_add"] def externalAdd (a b : Nat) : Nat := a + b
noncomputable opaque opaqueSubject : Nat := privateOnly
theorem sorrySubject : True := by sorry
end PrefreezeFixture
