import LakeportHost.Renderer.Reconcile
import LakeportHost.Renderer.Operations

open Lakeport Lakeport.Host Lakeport.Host.Renderer ViewApi

private def base : HostTree := {epoch := ⟨0,0,0⟩, capacity := 20}
private def parentId : NodeId := (nextNodeId base).get (by decide)
private def childId : NodeId := (nextNodeId {base with nextId := 1}).get (by decide)
private def container : ElementProps Unit Unit := {content := .button, label := "icon"}
private def leaf : ElementProps Unit Unit := {content := .image {src := "x"}}
private def populated : HState :=
  {epoch := base.epoch, nextId := 2, capacity := 20,
   forest := .node (parentId, .element container)
     (.node (childId, .text "child") .nil .nil) .nil}

example : HValid populated := by
  unfold HValid HostForest.valid
  decide +kernel
example : (TargetNode.element container).kind ≠ (TargetNode.element leaf).kind := by decide +kernel
example : runOp populated (.setElement parentId leaf .preserve) = .error .wrongKind := by rfl
example : runOp populated (.setElement parentId {container with enabled := false} .preserve) =
    .ok {populated with forest := (populated.forest.changeProps parentId
      (.element {container with enabled := false}))} := by rfl
example : ValidTarget (lower (.element container [(.keyed ⟨0,0,1⟩, .text "child")]) (.position 0)) :=
  lower_valid _ _ (by decide +kernel)
example : (View.element leaf [(.keyed ⟨0,0,1⟩, .text "child")] : View Unit Unit).valid = false := by
  decide +kernel

#print axioms Lakeport.Host.Renderer.lower_valid
#print axioms Lakeport.Host.Renderer.runOp_setElement_valid
#print axioms Lakeport.Host.Renderer.runOp_valid

-- A category-changing raw setter remains rejected; reconciliation replaces it.
example : ¬ HValid {populated with forest :=
    (populated.forest.changeProps parentId (.element leaf))} := by
  unfold HValid HostForest.valid
  decide +kernel
example : ¬ ∃ done, runBatch populated [.setElement parentId leaf .preserve] = .ok done := by
  have hr : runOp populated (.setElement parentId leaf .preserve) = .error .wrongKind := by rfl
  simp [runBatch, hr, bind, Except.bind]

example (a b : Props) (h : a.kind = b.kind) :
    a.allowsChildren = b.allowsChildren := Props.same_kind_allowsChildren a b h

example : ElementBindings.check ([⟨.click, ()⟩, ⟨.click, ()⟩] : List (ElementBinding Unit)) = none := by
  decide +kernel
