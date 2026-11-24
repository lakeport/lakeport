/-!
# `Domain.BenchState` — Pure state model and benchmark-mutated logic+proof block

State transitions execute inside compiled Lean Wasm (zero JS semantic fallback).
The bounded `LP_BENCH_LOGIC_START`..`LP_BENCH_LOGIC_END` section is mutated on
disposable copies by `tools/benchmarks/lib/edits.mjs` during `edit_lean_logic_proof`,
`edit_failure_retains_gen`, and `edit_slow_proof_retains_gen`.
-/
namespace Domain.BenchState

-- LP_BENCH_LOGIC_START
def benchStepDelta : Nat := 1
def benchLogicTag : String := "initial-logic"
theorem benchStepDelta_pos : benchStepDelta > 0 := by decide
-- LP_BENCH_LOGIC_END

structure BenchState where
  count : Nat := 0
  commit : Nat := 0
  draft : String := "lakeport-state-probe"
  deriving DecidableEq, Inhabited

inductive BenchEvent where
  | inc
  | reset
  deriving DecidableEq, Inhabited

inductive BenchField where
  | draft
  deriving DecidableEq, Inhabited

def initial : BenchState := {}

def applyEvent (s : BenchState) : BenchEvent → BenchState
  | .inc => { s with count := s.count + benchStepDelta, commit := s.commit + 1 }
  | .reset => { s with count := 0, commit := s.commit + 1 }

def applyEdit (s : BenchState) : BenchField → String → BenchState
  | .draft, text => { s with draft := text, commit := s.commit + 1 }

end Domain.BenchState
