/- Isolated generated-initializer failure fixture for ABI3 lifecycle testing. -/
namespace LakeportShimInitFailure

initialize do
  throw (IO.userError "ABI3 fixture initializer failure")

@[export lp_fixture_init_state]
def exportInitState (_ : Unit) : Nat := 0

@[export lp_fixture_step]
def exportStep (s : Nat) (_ : ByteArray) (_ : UInt32) : Nat × ByteArray :=
  (s, ByteArray.empty)

end LakeportShimInitFailure
