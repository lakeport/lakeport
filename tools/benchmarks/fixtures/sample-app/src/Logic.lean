-- Sample protocol fixture Lean logic+proof file (NOT a real compiled Lakeport app benchmark)
namespace BenchSample

-- LP_BENCH_LOGIC_START
def benchStepDelta : Nat := 1
def benchLogicTag : String := "initial-logic"
theorem benchStepDelta_pos : benchStepDelta > 0 := by decide
-- LP_BENCH_LOGIC_END

end BenchSample
