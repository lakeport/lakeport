import LakeportHost.Renderer.Operations

open Lakeport Lakeport.Host Lakeport.Host.Renderer

namespace OperationsSiblingRegression

private def node (n : Nat) (kids rest : HostForest := .nil) : HostForest :=
  let id := (Host.nextNodeId { epoch := ⟨1, 0, 0⟩, nextId := n, capacity := n + 1 }).getD
    ((Host.nextNodeId { epoch := ⟨1, 0, 0⟩, nextId := 0, capacity := 1 }).get (by decide))
  .node (id, .text "same") kids rest

/-- Includes malformed singleton values and out-of-range indices, without legality premises. -/
theorem exact_parity (f single : HostForest) (index : Nat) :
    HostForest.insertSibling f single index = HostForest.insertSiblingRef f single index :=
  HostForest.insertSibling_eq_ref f single index

#print axioms OperationsSiblingRegression.exact_parity
#print axioms Lakeport.Host.Renderer.HostForest.insertSibling_eq_ref

def main : IO Unit := do
  let forests := [(.nil : HostForest), node 0, node 0 .nil (node 1),
    node 0 (node 2) (node 0 .nil (node 3))]
  let singles := [(.nil : HostForest), node 4, node 4 (node 5), node 4 .nil (node 5)]
  let mut checked := 0
  for f in forests do
    for single in singles do
      for index in [0, 1, 2, 3, 4, 8] do
        let actual := HostForest.insertSibling f single index
        let expected := HostForest.insertSiblingRef f single index
        if reprStr actual != reprStr expected then
          throw (IO.userError s!"insertSibling mismatch at {checked}")
        checked := checked + 1
  IO.println s!"OPERATIONS_SIBLING_COMPLETE cases={checked}"

end OperationsSiblingRegression

def main := OperationsSiblingRegression.main
