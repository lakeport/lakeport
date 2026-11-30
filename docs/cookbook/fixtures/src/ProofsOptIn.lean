/-! Cookbook fixture for `docs/cookbook/proofs-opt-in.md`. -/
namespace Cookbook.ProofsOptIn

-- Step 1: Plain app state module (compiles and ships with zero proofs)
structure Counter where
  value : Nat := 0
  maxValue : Nat := 10
  deriving DecidableEq, Repr, Inhabited

def increment (c : Counter) : Counter :=
  { c with value := min (c.value + 1) c.maxValue }

def reset (c : Counter) : Counter :=
  { c with value := 0 }

-- Step 2: Optional laws (add later in `src/CounterLaws.lean`; erased to 0 bytes at codegen)
theorem reset_value (c : Counter) : (reset c).value = 0 :=
  rfl

theorem increment_le_max (c : Counter) : (increment c).value ≤ c.maxValue :=
  Nat.min_le_right (c.value + 1) c.maxValue

end Cookbook.ProofsOptIn
