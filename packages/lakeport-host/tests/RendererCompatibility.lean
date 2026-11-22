import LakeportHost.Renderer.Compatibility

open Lakeport.Host Lakeport.Host.Renderer

private def epoch0 : Lakeport.Epoch := ⟨0, 0, 0⟩
private def allocation0 (capacity : Nat) : Allocation := ⟨epoch0, 0, capacity⟩

private theorem empty_valid (capacity : Nat) :
    ValidMounted (allocation0 capacity) (.nil : Mounted Nat Nat) := by
  simp [ValidMounted, allocation0, Forest.labels, legalMountedChildren,
    uniqueMountedSegments]

private def checkedInput : ViewApi.CheckedView Nat Nat :=
  ⟨.element {content := .input {value := "committed", field := 8}, label := "Field"} [], by simp [ViewApi.View.valid, ViewApi.ElementProps.valid]⟩

private theorem checkedInput_capacity :
    (allocation0 1).nextId + (lowerChecked checkedInput).labels.length ≤
      (allocation0 1).capacity := by
  simp [allocation0, checkedInput, lowerChecked, lower, fromSingletons, Forest.labels]

/-- A core CheckedView has an inhabited successful compatibility bridge. -/
example : ∃ m a',
    reconcile (allocation0 1) .nil (lowerChecked checkedInput) = .ok (m, a') ∧
      Compatible (hostState (allocation0 1) (.nil : Mounted Nat Nat))
        (hostState a' m) := by
  obtain ⟨m, a', h, _⟩ := reconcile_success_if_capacity
    (lowerChecked checkedInput) (allocation0 1) (.nil : Mounted Nat Nat)
    checkedInput_capacity
  exact ⟨m, a', h, reconcile_compatible (allocation0 1) .nil
    (lowerChecked checkedInput) m a' (empty_valid 1)
    (lowerChecked_valid checkedInput) h⟩

private def textRecord : TextRecord :=
  ⟨((allocation0 1).nextNodeId).get (by decide), "physical", some "physical",
    true, 1, 0, none⟩

private def effectiveHasPhysicalValue : Bool :=
  match reconcile (allocation0 1) .nil (lowerChecked checkedInput) with
  | .error _ => false
  | .ok (m, _) =>
    match lookupMounted (effectiveNew [textRecord] m) [.position 0] with
    | some (_, .element p) => p.input?.any (fun i => i.value == "physical" && i.field == 8)
    | _ => false

example : effectiveHasPhysicalValue = true := by
  simp [effectiveHasPhysicalValue, checkedInput, lowerChecked, lower,
    allocation0, reconcile, chooseNode, findMatch?, Allocation.mint,
    Allocation.nextNodeId, Allocation.hostTree, nextNodeId, Forest.findSibling?,
    effectiveNew, effectiveNode, TargetNode.mapInputValue, effectiveInputValue, findText?, textRecord,
    lookupMounted, fromSingletons, ViewApi.ElementProps.input?, ViewApi.ElementContent.map]

/-- Text projection remains structurally compatible with a live input record. -/
example : ∃ m a',
    reconcile (allocation0 1) .nil (lowerChecked checkedInput) = .ok (m, a') ∧
      Compatible (hostState (allocation0 1)
        (observedOld [textRecord] (.nil : Mounted Nat Nat)))
        (hostState a' (effectiveNew [textRecord] m)) := by
  obtain ⟨m, a', h, _⟩ := reconcile_success_if_capacity
    (lowerChecked checkedInput) (allocation0 1) (.nil : Mounted Nat Nat)
    checkedInput_capacity
  exact ⟨m, a', h, reconcile_text_compatible [textRecord] [textRecord]
    (allocation0 1) .nil (lowerChecked checkedInput) m a'
    (empty_valid 1) (lowerChecked_valid checkedInput) h⟩

#print axioms Lakeport.Host.Renderer.matchedFacts_addresses
#print axioms Lakeport.Host.Renderer.matchedFacts_subset_old
#print axioms Lakeport.Host.Renderer.reconcile_keptFacts
#print axioms Lakeport.Host.Renderer.reconcile_old_contains_iff_serial_lt
#print axioms Lakeport.Host.Renderer.reconcile_new_id_range
#print axioms Lakeport.Host.Renderer.reconcile_common_observations
#print axioms Lakeport.Host.Renderer.reconcile_compatible
#print axioms Lakeport.Host.Renderer.ValidMounted_map_sameShape
#print axioms Lakeport.Host.Renderer.reconcile_text_compatible
