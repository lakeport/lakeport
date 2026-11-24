import LakeportHost.Renderer.CompleteDiff

open Lakeport Lakeport.Host Lakeport.Host.Renderer

namespace OperationsDetachRegression
private def nodeId (n : Nat) : NodeId :=
  (Host.nextNodeId { epoch := ⟨1, 0, 0⟩, nextId := n, capacity := n + 1 }).getD
    ((Host.nextNodeId { epoch := ⟨1, 0, 0⟩, nextId := 0, capacity := 1 }).get (by decide))
private def leaf (n : Nat) (rest : HostForest := .nil) : HostForest :=
  .node (nodeId n, .text s!"props-{n}") .nil rest
private def fixture : HostForest :=
  .node (nodeId 0, .element {}) (leaf 7) (leaf 7 (leaf 8))

theorem duplicate_child_before_sibling :
    fixture.detach (nodeId 7) =
      some (.node (nodeId 0, .element {}) .nil (leaf 7 (leaf 8)), leaf 7) := by
  simp only [HostForest.detach_eq_ref]
  rfl

def main : IO Unit := do
  for f in [(Forest.nil : HostForest), fixture, leaf 1 (leaf 2 (leaf 3))] do
    for n in [0, 1, 2, 3, 7, 8, 99] do
      let actual := HostForest.detach f (nodeId n)
      let expected := HostForest.detachRef f (nodeId n)
      let ok := match actual, expected with
        | none, none => true
        | some (r, c), some (s, d) => forestEq r s && forestEq c d
        | _, _ => false
      unless ok == true do throw (IO.userError "detach reference mismatch")
  -- Bounded deep/branch parity; repeatedly drop results to exercise RC teardown.
  for depth in [1, 16, 64, 128] do
    let deep := (Array.range depth).foldl (fun kids i =>
      Forest.node (nodeId (i + 1), .element {}) kids .nil) (leaf 0)
    let branch := (Array.range 32).foldl (fun rest i =>
      Forest.node (nodeId (i + 32), .element {}) deep rest) .nil
    for f in [deep, branch] do
      for n in [0, 1, depth / 2, depth, 999] do
        for _ in [0:3] do
          let ok := match HostForest.detach f (nodeId n), HostForest.detachRef f (nodeId n) with
            | none, none => true
            | some (r, c), some (s, d) => forestEq r s && forestEq c d
            | _, _ => false
          unless ok == true do throw (IO.userError "bounded deep/branch detach mismatch")
  IO.println "OPERATIONS_DETACH_REGRESSION_COMPLETE"
end OperationsDetachRegression

def main : IO Unit := OperationsDetachRegression.main
