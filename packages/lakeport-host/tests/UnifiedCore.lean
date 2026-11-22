import LakeportHost.Renderer.Candidate
import LakeportHost.Renderer.OriginalView
open Lakeport Lakeport.Host Lakeport.Host.Renderer ViewApi

-- A numeric positional address never aliases an authored identity, even all-zero.
example : ChildAddress.position 0 ≠ .keyed ⟨0, 0, 0⟩ := by decide
example : (View.group [.text "child"] : View Nat Nat) =
    .element {} [(.position 0, .text "child")] := rfl
example : (View.element {} [(.position 0, .text "one"),
    (.keyed ⟨0,0,0⟩, .text "two")] : View Nat Nat).valid = true := by simp [View.valid, ElementProps.valid, ElementContent.allowsChildren]
example : (View.element {} [(.position 0, .text "one"),
    (.position 0, .text "two")] : View Nat Nat).valid = false := by simp [View.valid, ElementProps.valid, ElementContent.allowsChildren]

private def allocation : Allocation := ⟨⟨0,0,0⟩, 0, 1⟩
private def id0 : NodeId := allocation.nextNodeId.get (by decide)
private def props : ElementProps Nat Nat :=
  {content := .input {value := "application", field := 7}, label := "Field"}
private def mounted : Mounted Nat Nat :=
  .node (id0, .position 0, .element props) .nil .nil
private def record : TextRecord :=
  ⟨id0, "composing", some "composing", true, 1, 0, none⟩

-- The old universal committed/effective equality is false in the desired design.
-- Full application props and physical composition observations are distinct.
example : committedNew [record] mounted = mounted := rfl
example : (hostState allocation (committedNew [record] mounted)).forest.propsOf id0 =
    some (.element (props.map (fun _ => ()) (fun _ => ()))) := by decide
example : ((hostState allocation (effectiveNew [record] mounted)).forest.propsOf id0).bind
    propsInputValue? = some "composing" := by decide
example : committedNew [record] mounted ≠ effectiveNew [record] mounted := by
  intro h
  have hx := congrArg (fun m => ((hostState allocation m).forest.propsOf id0).bind propsInputValue?) h
  have : (some "application" : Option String) = some "composing" := hx
  exact (by decide : (some "application" : Option String) ≠ some "composing") this

#print axioms prepareViewChecked_success_of_reconcile
#print axioms prepareViewChecked_error_only_exhaustion
#print axioms prepareViewChecked_exact_candidate_host
#print axioms no_physical_mutations_composing_rebuilt
#print axioms composing_physical_preserved
