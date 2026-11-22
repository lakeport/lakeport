import LakeportHost.Renderer.Diff.Forest
import LakeportHost.Renderer.Diff.RemoveCreate
import LakeportHost.Renderer.Diff.Setters
import LakeportHost.Renderer.Diff.Placement
/-!
# `LakeportHost.Renderer.Diff` — Re-export Facade

Decomposed into four cohesive submodules:
- `LakeportHost.Renderer.Diff.Forest`: `HostForest` edges, parent/child queries, ranks, detaching, and `ObsEq`.
- `LakeportHost.Renderer.Diff.RemoveCreate`: `Compatible`, `removeAbsent`, `trim`, `createFresh`, and batch removal/creation proofs.
- `LakeportHost.Renderer.Diff.Setters`: `propsDiff`, `setKept`, setter frame lemmas, and base-state readiness proofs.
- `LakeportHost.Renderer.Diff.Placement`: `PlacementInvariant`, sibling placement ordering, and end-to-end `diff` soundness proofs.
-/
