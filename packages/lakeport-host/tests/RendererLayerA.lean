import LakeportHost.Renderer.Reconcile

open Lakeport.Host Lakeport.Host.Renderer

private def epoch0 : Lakeport.Epoch := ⟨0, 0, 0⟩
private def allocation0 (capacity : Nat) : Allocation :=
  ⟨epoch0, 0, capacity⟩

private def emptyChecked (capacity : Nat) : CheckedMounted Nat Nat :=
  ⟨allocation0 capacity, .nil, by
    simp [ValidMounted, allocation0, Forest.labels, legalMountedChildren,
      uniqueMountedSegments]⟩

private def checkedText : ViewApi.CheckedView Nat Nat :=
  ⟨.text "checked", by simp [ViewApi.View.valid]⟩

example : (reconcileCheckedView (emptyChecked 1) checkedText).isOk = true := by
  simp [reconcileCheckedView, emptyChecked, checkedText, allocation0,
    lowerChecked, lower, reconcile, chooseNode, findMatch?, Allocation.mint,
    Allocation.nextNodeId, Allocation.hostTree, nextNodeId, Forest.findSibling?]
  rfl
example : (reconcileCheckedView (emptyChecked 0) checkedText).isOk = false := by
  simp [reconcileCheckedView, emptyChecked, checkedText, allocation0,
    lowerChecked, lower, reconcile, chooseNode, findMatch?, Allocation.mint,
    Allocation.nextNodeId, Allocation.hostTree, nextNodeId, Forest.findSibling?]
  rfl

private def target3 : Target Nat Nat :=
  .node (.position 0, (.element {}))
    (.node (.position 0, .text "first") .nil
      (.node (.position 1, .element {content := .button, label := "go", enabled := true, bindings := .ofList [⟨.click, 17⟩]}) .nil .nil))
    .nil

private def serials (result : Except HostErr (Mounted Nat Nat × Allocation)) : List Nat :=
  match result with
  | .error _ => []
  | .ok (m, _) => (m.labels).map (fun a => a.1.serial)

private def isExhausted (result : Except HostErr (Mounted Nat Nat × Allocation)) : Bool :=
  match result with
  | .error .allocationExhausted => true
  | _ => false

example : serials (reconcile (allocation0 3) .nil target3) = [0, 1, 2] := by decide
example : isExhausted (reconcile (allocation0 2) .nil target3) = true := by decide
example : ValidTarget target3 := by
  simp [ValidTarget, target3, legalTargetChildren, uniqueTargetSegments,
    targetSiblingSegments, Forest.siblings, TargetNode.kind, TargetNode.props, Lakeport.Host.Props.allowsChildren, ViewApi.ElementProps.map, ViewApi.ElementContent.map]
example : (match reconcile (allocation0 3) .nil target3 with
  | .ok (m, a) => ValidMounted a m
  | .error _ => False) := by
  simp [ValidMounted, target3, allocation0, epoch0, reconcile, chooseNode,
    findMatch?, Allocation.mint, Allocation.nextNodeId, Allocation.hostTree,
    nextNodeId, Forest.findSibling?, Forest.labels, legalMountedChildren,
    uniqueMountedSegments, siblingSegments, Forest.siblings, TargetNode.kind, TargetNode.props, Lakeport.Host.Props.allowsChildren, ViewApi.ElementProps.map, ViewApi.ElementContent.map]

private def target3Refresh : Target Nat Nat :=
  .node (.position 0, (.element {}))
    (.node (.position 0, .text "updated") .nil
      (.node (.position 1, .element {content := .button, label := "new route", enabled := false, bindings := .ofList [⟨.click, 99⟩]}) .nil .nil))
    .nil

private def keyedBefore : Target Nat Nat :=
  .node (.position 0, (.element {}))
    (.node (.keyed ⟨7, 1, 10⟩, .text "a") .nil
      (.node (.keyed ⟨7, 1, 11⟩, .text "b") .nil .nil)) .nil

private def keyedAfter : Target Nat Nat :=
  .node (.position 0, (.element {}))
    (.node (.keyed ⟨7, 1, 11⟩, .text "b2") .nil
      (.node (.keyed ⟨7, 1, 10⟩, .text "a2") .nil .nil)) .nil

example : (do
    let (mounted, allocation) ← reconcile (allocation0 3) .nil keyedBefore
    let (reordered, next) ← reconcile allocation mounted keyedAfter
    pure (reordered.labels.map (fun (x : NodeId × Segment × TargetNode Nat Nat) => x.1.serial),
      next.nextId)) = .ok ([0, 2, 1], 3) := by rfl

example : (do
    let (mounted, allocation) ← reconcile (allocation0 3) .nil
      (.node (.position 0, (.element {}))
        (.node (.position 0, .text "old") .nil .nil) .nil : Target Nat Nat)
    let (changed, next) ← reconcile allocation mounted
      (.node (.position 0, (.element {}))
        (.node (.position 0, .element {content := .button, label := "new", enabled := true, bindings := .ofList [⟨.click, 7⟩]}) .nil .nil) .nil : Target Nat Nat)
    pure (changed.labels.map (fun (x : NodeId × Segment × TargetNode Nat Nat) => x.1.serial),
      next.nextId)) = .ok ([0, 2], 3) := by rfl

/-- A reachable mount can refresh props and typed routing without consuming IDs. -/
example : (do
    let (mounted, allocation) ← reconcile (allocation0 3) .nil target3
    let (refreshed, next) ← reconcile allocation mounted target3Refresh
    pure (refreshed.labels.map (fun (x : NodeId × Segment × TargetNode Nat Nat) => x.1.serial), next.nextId)) =
    .ok ([0, 1, 2], 3) := by rfl

/-- The reused button receives the new route and props, not the old payload. -/
example : (do
    let (mounted, allocation) ← reconcile (allocation0 3) .nil target3
    let (refreshed, _) ← reconcile allocation mounted target3Refresh
    pure (match lookupMounted refreshed [.position 0, .position 1] with
      | some (_, .element props) => props.label == "new route" && !props.enabled && (props.bindings.values.map (fun (b : ViewApi.ElementBinding Nat) => b.handler)).contains 99
      | _ => false)) = .ok true := by rfl

/-- Removing a node then adding it again consumes a new serial. -/
example : (do
    let (mounted, allocation) ← reconcile (allocation0 2) .nil
      (.node (.position 0, .text "first") .nil .nil : Target Nat Nat)
    let (_, afterRemoval) ← reconcile allocation mounted (.nil : Target Nat Nat)
    let (readded, afterReadd) ← reconcile afterRemoval (.nil : Mounted Nat Nat)
      (.node (.position 0, .text "again") .nil .nil : Target Nat Nat)
    pure (readded.labels.map (fun (x : NodeId × Segment × TargetNode Nat Nat) => x.1.serial), afterReadd.nextId)) =
    .ok ([1], 2) := by rfl

/-- Allocation exhaustion cannot return a partial mount or frontier. -/
example : (do
    let (mounted, allocation) ← reconcile (allocation0 2) .nil
      (.node (.position 0, .text "first") .nil .nil : Target Nat Nat)
    reconcile allocation mounted target3) = .error .allocationExhausted := by rfl

example (id : NodeId) (oldRoute newRoute : Nat) :
    reconcile (allocation0 0)
      (.node (id, .position 0, .element {content := .button, label := "old", enabled := true, bindings := .ofList [⟨.click, oldRoute⟩]}) .nil .nil : Mounted Nat Nat)
      (.node (.position 0, .element {content := .button, label := "new", enabled := false, bindings := .ofList [⟨.click, newRoute⟩]}) .nil .nil : Target Nat Nat) =
      .ok ((.node (id, .position 0, .element {content := .button, label := "new", enabled := false, bindings := .ofList [⟨.click, newRoute⟩]}) .nil .nil : Mounted Nat Nat),
        allocation0 0) := by rfl

example : (reconcile (allocation0 0) .nil (.nil : Target Nat Nat)).isOk = true := by decide

#print axioms Lakeport.Host.Renderer.reconcile_target_erasure
#print axioms Lakeport.Host.Renderer.reconcile_allocation
#print axioms Lakeport.Host.Renderer.reconcile_head_reuses
#print axioms Lakeport.Host.Renderer.reconcile_head_fresh
#print axioms Lakeport.Host.Renderer.Forest.findSibling?_sound
#print axioms Lakeport.Host.Renderer.chooseNode_id_source
#print axioms Lakeport.Host.Renderer.reconcile_id_provenance
#print axioms Lakeport.Host.Renderer.reconcile_ids_bounded
#print axioms Lakeport.Host.Renderer.reconcile_address_provenance
#print axioms Lakeport.Host.Renderer.reconcile_fresh_range
#print axioms Lakeport.Host.Renderer.reconcile_ids_nodup
#print axioms Lakeport.Host.Renderer.reconcile_valid_mounted
#print axioms Lakeport.Host.Renderer.reconcileChecked
#print axioms Lakeport.Host.Renderer.lowerChecked_valid
#print axioms Lakeport.Host.Renderer.lookupTarget_lower_element
#print axioms Lakeport.Host.Renderer.lookupTarget_lower_element
#print axioms Lakeport.Host.Renderer.reconcile_reused_kind_paths
#print axioms Lakeport.Host.Renderer.reconcileCheckedView
#print axioms Lakeport.Host.Renderer.reconcileChecked_isOk
#print axioms Lakeport.Host.Renderer.reconcile_success_if_capacity
#print axioms Lakeport.Host.Renderer.reconcile_error_only_exhaustion
#print axioms Lakeport.Host.Renderer.reconcile_empty_exact_count
