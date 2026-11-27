import LakeportHost.Renderer.Diff

open Lakeport Lakeport.Host Lakeport.Host.Renderer

private def b0 : HState := ⟨⟨1, 0, 0⟩, 0, 8, .nil⟩
private def i0 : NodeId := (b0.nextNodeId).get (by decide)
private def b1 : HState := (runOp b0 (.create i0 (.element {}))).toOption.getD b0
private def i1 : NodeId := (b1.nextNodeId).get (by decide)
private def b2 : HState := (runOp b1 (.create i1 (.text "one"))).toOption.getD b1
private def i2 : NodeId := (b2.nextNodeId).get (by decide)
private def b3 : HState := (runOp b2 (.create i2 (.text "two"))).toOption.getD b2
private def b4 : HState := (runOp b3 (.place i1 (some i0) 0)).toOption.getD b3
private def b5 : HState := (runOp b4 (.place i2 (some i0) 1)).toOption.getD b4
private def swapped : HState :=
  (runOp b5 (.place i2 (some i0) 0)).toOption.getD b5
private def errOf (r : Except HostErr HState) : Option HostErr :=
  match r with | .error e => some e | .ok _ => none

private def b4Expected : HState :=
  ⟨⟨1, 0, 0⟩, 3, 8,
    .node (i0, .element {}) (.node (i1, .text "one") .nil .nil)
      (.node (i2, .text "two") .nil .nil)⟩

private def b5Expected : HState :=
  ⟨⟨1, 0, 0⟩, 3, 8,
    .node (i0, .element {})
      (.node (i1, .text "one") .nil (.node (i2, .text "two") .nil .nil)) .nil⟩

private def swappedExpected : HState :=
  ⟨⟨1, 0, 0⟩, 3, 8,
    .node (i0, .element {})
      (.node (i2, .text "two") .nil (.node (i1, .text "one") .nil .nil)) .nil⟩

private theorem b4_eq : b4 = b4Expected := by
  unfold b4 runOp
  simp only [HostForest.detach_eq_ref]
  rfl

private theorem b5_eq : b5 = b5Expected := by
  unfold b5
  rw [b4_eq]
  unfold runOp
  simp only [HostForest.detach_eq_ref]
  rfl

private theorem swapped_eq : swapped = swappedExpected := by
  unfold swapped
  rw [b5_eq]
  unfold runOp
  simp only [HostForest.detach_eq_ref]
  rfl

example : b5.forest.rootIds = [i0] := by rw [b5_eq]; rfl
example : b5.forest.kidsOf i0 = some [i1, i2] := by rw [b5_eq]; decide
example : swapped.forest.kidsOf i0 = some [i2, i1] := by rw [swapped_eq]; decide
example : (emit b5 swapped).toOption = some [.place i2 (some i0) 0] := by
  rw [b5_eq, swapped_eq]
  unfold emit placeFast placeWithFallbackWith validatePlacement runBatch runOp
  simp only [HostForest.detach_eq_ref]
  decide
example : (emit b5 b5).toOption = some [] := by
  rw [b5_eq]
  unfold emit placeFast placeWithFallbackWith validatePlacement runBatch
  decide
example : (runBatch b5 [.place i2 (some i0) 0]).toOption.map
    (fun s => s.forest.kidsOf i0) = some (some [i2, i1]) := by
  rw [b5_eq]
  unfold runBatch runOp
  simp only [HostForest.detach_eq_ref]
  decide
example : (runOp b5 (.remove i0)).toOption.map
    (fun s => (s.forest.ids, s.nextId)) = some ([], 3) := by
  rw [b5_eq]; decide
example : errOf (runOp b5 (.place i0 (some i1) 0)) = some .cycle := by
  rw [b5_eq]
  unfold runOp
  simp only [HostForest.detach_eq_ref]
  decide
example : errOf (runOp b5 (.place i2 (some i1) 0)) = some .wrongKind := by
  rw [b5_eq]
  unfold runOp
  simp only [HostForest.detach_eq_ref]
  decide
example : errOf (runOp b5 (.create i0 (.element {}))) = some .duplicateId := by
  rw [b5_eq]; decide
example : (runBatch b5 [.setText i1 "changed", .setElement i1 {content := .input {value := "bad", field := ()}} (.write "bad")]).toOption = none := by
  rw [b5_eq]; decide
example : propsDiff i0 (.element {content := .input {value := "echo", field := ()}, label := "label", enabled := true})
    (.element {content := .input {value := "echo", field := ()}, label := "label", enabled := true}) = [] := by decide
example : propsDiff i0 (.element {content := .input {value := "edited", field := ()}, label := "label", enabled := true})
    (.element {content := .input {value := "old", field := ()}, label := "label", enabled := true}) = [.setElement i0 {content := .input {value := "old", field := ()}, label := "label", enabled := true} .preserve] := by decide

/-- A dropped move leaves a distinguishable child order. -/
example : b5.forest.kidsOf i0 ≠ swapped.forest.kidsOf i0 := by
  rw [b5_eq, swapped_eq]; decide
/-- Reusing an old id is rejected even after an earlier subtree removal. -/
example : errOf (runOp ((runOp b5 (.remove i0)).toOption.getD b5)
    (.create i0 (.element {}))) = some .nonFreshId := by
  rw [b5_eq]; decide

#print axioms Lakeport.Host.Renderer.runBatch_append
#print axioms Lakeport.Host.Renderer.propsDiff_refl
#print axioms Lakeport.Host.Renderer.propsDiff_setters
#print axioms Lakeport.Host.Renderer.runOp_create_valid
#print axioms Lakeport.Host.Renderer.runOp_remove_valid
#print axioms Lakeport.Host.Renderer.runOp_setText_valid
#print axioms Lakeport.Host.Renderer.runOp_valid
#print axioms Lakeport.Host.Renderer.runOp_valid
#print axioms Lakeport.Host.Renderer.runOp_valid
#print axioms Lakeport.Host.Renderer.runOp_place_valid
#print axioms Lakeport.Host.Renderer.runOp_valid
#print axioms Lakeport.Host.Renderer.runBatch_valid
#print axioms Lakeport.Host.Renderer.HostForest.childrenLegal_insertSibling
#print axioms Lakeport.Host.Renderer.fixList_trace
#print axioms Lakeport.Host.Renderer.fixList_exact_from
#print axioms Lakeport.Host.Renderer.fixChildren_trace
#print axioms Lakeport.Host.Renderer.emit_trace
#print axioms Lakeport.Host.Renderer.emit_success_valid
#print axioms Lakeport.Host.Renderer.pruneBatch_removeAbsentIds_eq_trim
#print axioms Lakeport.Host.Renderer.removeAbsent_batch_success
#print axioms Lakeport.Host.Renderer.HostForest.parentOf_directEdge
#print axioms Lakeport.Host.Renderer.HostForest.ext_of_observations
#print axioms Lakeport.Host.Renderer.compatible_trim_ids
#print axioms Lakeport.Host.Renderer.compatible_remove_create_success
#print axioms Lakeport.Host.Renderer.propsDiff_success
#print axioms Lakeport.Host.Renderer.setKeptLabels_success
#print axioms Lakeport.Host.Renderer.runBatch_setters_frame
#print axioms Lakeport.Host.Renderer.compatible_base_setters_success
#print axioms Lakeport.Host.Renderer.compatible_base_invariant
#print axioms Lakeport.Host.Renderer.place_root_preserves_invariant
#print axioms Lakeport.Host.Renderer.place_below_preserves_invariant
#print axioms Lakeport.Host.Renderer.place_target_success
#print axioms Lakeport.Host.Renderer.fixList_success
#print axioms Lakeport.Host.Renderer.fixList_exact_children
#print axioms Lakeport.Host.Renderer.HostForest.propsOf_capable_of_directEdge
#print axioms Lakeport.Host.Renderer.HostForest.detach_parent_outside_of_target_edges
#print axioms Lakeport.Host.Renderer.HostForest.runOp_place_inside
#print axioms Lakeport.Host.Renderer.fixList_preserves_exact_other_kids
#print axioms Lakeport.Host.Renderer.fixChildren_success
#print axioms Lakeport.Host.Renderer.roots_subset_of_same_kids
#print axioms Lakeport.Host.Renderer.finishPlacement
#print axioms Lakeport.Host.Renderer.compatible_emit_correct
