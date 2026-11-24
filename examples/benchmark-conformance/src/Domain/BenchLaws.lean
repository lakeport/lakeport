import Domain.BenchState

/-!
# `Domain.BenchLaws` — Kernel-checked domain invariants for the conformance fixture

All theorems below are verified by Lean's kernel on every `lakeport check` / `build` / `dev`
rebuild and depend on `benchStepDelta_pos` so logic edits cannot weaken the positive-step
invariant silently. Zero `sorry`, zero custom axioms.
-/
namespace Domain.BenchLaws
open Domain.BenchState

theorem increment_strictly_increases (s : BenchState) :
    s.count < (applyEvent s .inc).count := by
  simpa [applyEvent] using Nat.lt_add_of_pos_right (n := s.count) benchStepDelta_pos

theorem increment_preserves_draft (s : BenchState) :
    (applyEvent s .inc).draft = s.draft := rfl

theorem edit_preserves_count (s : BenchState) (text : String) :
    (applyEdit s .draft text).count = s.count := rfl

theorem reset_clears_count (s : BenchState) :
    (applyEvent s .reset).count = 0 := rfl

end Domain.BenchLaws
