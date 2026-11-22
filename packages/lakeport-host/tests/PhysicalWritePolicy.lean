import LakeportHost.Renderer.Operations
import LakeportHost.Renderer.PhysicalPolicy
open Lakeport Lakeport.Host Lakeport.Host.Renderer ViewApi
private def base : HostTree := {epoch := ⟨0,0,0⟩, capacity := 10}
private def nodeId : NodeId := (nextNodeId base).get (by decide)
private def input : ElementProps Unit Unit :=
  {content := .input {value := "committed", field := (), placeholder := "hint"}}
private def state : HState :=
  {epoch := base.epoch, nextId := 1, capacity := 10,
   forest := .node (nodeId, .element input) .nil .nil}
example : physicalWrites (.setElement nodeId input .preserve) = [] := rfl
example : physicalWrites (.setElement nodeId input (.write "committed")) = [(nodeId,"committed")] := rfl
example : physicalInitializations (.create nodeId (.element input)) = [(nodeId,"committed")] := rfl
example : physicalMutations (.create nodeId (.element input)) = [(nodeId,"committed")] := rfl
example : runOp state (.setElement nodeId input (.write "other")) = .error .wrongKind := rfl
example : runOp state (.setElement nodeId {input with content := .button} (.write "committed")) =
    .error .wrongKind := rfl
example : runOp state (.setElement nodeId {input with content := .input {value := "committed", field := (), mode := .multiline}} .preserve) = .error .wrongKind := rfl
example : runOp state (.setElement nodeId {input with enabled := false} .preserve) =
    .ok {state with forest := state.forest.changeProps nodeId (.element {input with enabled := false})} := rfl
#print axioms Lakeport.Host.Renderer.runOp_setElement_valid
#print axioms Lakeport.Host.Renderer.runOp_valid

-- Equal committed props still repair an observed divergence.
example : (elementUpdate nodeId input input (some "physical") (some "committed")).flatMap physicalWrites =
    [(nodeId, "committed")] := rfl
-- A composition-effective value preserves the control while retaining full new props.
example : elementUpdate nodeId input {input with enabled := false}
    (some "physical") (some "physical") =
    [.setElement nodeId {input with enabled := false} .preserve] := rfl
#print axioms Lakeport.Host.Renderer.elementUpdate_policy_valid
#print axioms Lakeport.Host.Renderer.elementUpdate_writes
#print axioms Lakeport.Host.Renderer.elementUpdate_preserve

private def check (name : String) (ok : Bool) : IO Unit :=
  unless ok do throw (IO.userError name)

private def refused : Except HostErr HState → Bool
  | .error .wrongKind => true
  | _ => false

def main : IO Unit := do
  check "same committed props repair physical divergence"
    ((elementUpdate nodeId input input (some "physical") (some "committed")).flatMap physicalWrites ==
      [(nodeId,"committed")])
  check "composing metadata has zero physical writes"
    ((elementUpdate nodeId input {input with enabled := false}
      (some "physical") (some "physical")).flatMap physicalWrites == [])
  check "end composition repairs committed value"
    ((elementUpdate nodeId input input (some "physical") (some "committed")).flatMap physicalWrites ==
      [(nodeId,"committed")])
  check "invalid witness refuses before mutation"
    (refused (runOp state (.setElement nodeId input (.write "other"))))
  check "mode change refuses kept identity"
    (refused (runOp state (.setElement nodeId {input with content := .input {value := "committed", field := (), mode := .multiline}} .preserve)))
  IO.println "5 physical policy runtime checks passed"
