import LakeportHost.Element.Target
import LakeportHost.Renderer.Compatibility
open Lakeport Lakeport.Host ViewApi

def check (ok : Bool) (message : String) : IO Unit :=
  unless ok do throw (IO.userError message)

def main : IO Unit := do
  let initial : HostTree := {epoch := ⟨0,0,0⟩, capacity := 20}
  let some parent := nextNodeId initial | throw (IO.userError "allocation failed")
  let p : ElementProps Unit Unit := {content := .button, label := "icon"}
  let .ok created := checkedOp initial (.create parent (.element p)) |
    throw (IO.userError "create element rejected")
  let some child := nextNodeId created | throw (IO.userError "allocation failed")
  let .ok created := checkedOp created (.create child (.text "child")) |
    throw (IO.userError "create text rejected")
  let .ok nested := checkedOp created (.place child (some parent) 0) |
    throw (IO.userError "button children rejected")
  check (wellFormed nested) "invalid resulting graph"
  let leaf : ElementProps Unit Unit := {content := .image {src := "x"}}
  let rejected := applyOp nested (.setElement parent leaf .preserve)
  check (rejected.error == some .wrongKind) "incompatible mount key was not rejected"
  check (rejected.state == nested) "failed update was not atomic"
  let disabled := {p with enabled := false}
  let .ok changed := checkedOp nested (.setElement parent disabled .preserve) |
    throw (IO.userError "set element rejected")
  check (wellFormed changed) "set element invalid"
  let mounted : Renderer.Mounted Unit Unit :=
    .node (parent, .position 0, .element disabled) .nil .nil
  let envelope : Protocol.ElementEnvelope :=
    ⟨initial.epoch, 0, parent, ⟨.click, ()⟩⟩
  match Element.admit mounted initial.epoch 0 .idle envelope with
  | .error .disabled => pure ()
  | _ => throw (IO.userError "disabled typed event admitted")
  let view : View Unit Unit := .element p [(.keyed ⟨0,0,1⟩, .text "child")]
  match Renderer.lower view (.position 0) with
  | .node (_, .element _) (.node (_, .text "child") .nil .nil) .nil => pure ()
  | _ => throw (IO.userError "production lower lost element children")
  let allocation : Renderer.Allocation := ⟨initial.epoch, 2, 20⟩
  let old : Renderer.Mounted Unit Unit :=
    .node (parent, .position 0, .element p)
      (.node (child, .position 0, .text "child") .nil .nil) .nil
  let target : Renderer.Target Unit Unit :=
    .node (.position 0, .element leaf) .nil .nil
  check ((Renderer.findMatch? old (.position 0) (.element leaf)).isNone)
    "category-changing node matched"
  let .ok (remounted, afterAllocation) := Renderer.reconcile allocation old target |
    throw (IO.userError "category-changing reconciliation failed")
  check (afterAllocation.nextId == 3) "replacement did not allocate"
  check (remounted.labels.map (fun a => a.1.serial) == [2])
    "replacement retained old identity or children"
  let beforeState := Renderer.hostState allocation old
  let afterState := Renderer.hostState afterAllocation remounted
  let .ok ops := Renderer.emit beforeState afterState |
    throw (IO.userError "replacement diff rejected")
  let .ok applied := Renderer.runBatch beforeState ops |
    throw (IO.userError "replacement operations failed")
  check (applied.forest.labels == afterState.forest.labels) "replacement labels differ"
  check (applied.forest.rootIds == afterState.forest.rootIds) "replacement order differs"
  IO.println "production element host checks passed"

#print axioms Lakeport.Host.checkedOp_valid
#print axioms Lakeport.Host.batch_error_atomic
#print axioms Lakeport.Host.Renderer.lower_singleton
#print axioms Lakeport.Host.Element.admit_disabled
