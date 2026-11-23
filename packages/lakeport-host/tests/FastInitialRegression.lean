import LakeportHost.Renderer.CompleteDiff
import LakeportHost.Renderer.Correctness
import LakeportHost.Renderer.Diff.FastPlacementProof

open Lakeport Lakeport.Host Lakeport.Host.Renderer ViewApi

/-! ### Axiom Audit of New Indexed Initial-Phase Definitions, Proofs & Wired Entrypoints -/

#print axioms Lakeport.Host.Renderer.labelsFast_eq
#print axioms Lakeport.Host.Renderer.forestEq_eq_true_iff
#print axioms Lakeport.Host.Renderer.indexForest_getElem?
#print axioms Lakeport.Host.Renderer.indexForest_contains
#print axioms Lakeport.Host.Renderer.nodup_of_indexForestCount_size_eq
#print axioms Lakeport.Host.Renderer.nodup_of_indexAndLabels_size_eq
#print axioms Lakeport.Host.Renderer.hvalid_of_checks
#print axioms Lakeport.Host.Renderer.removeAbsentRev_eq
#print axioms Lakeport.Host.Renderer.allAbsentIndexed_eq_ref
#print axioms Lakeport.Host.Renderer.trimCheckedIndexed_eq_ref
#print axioms Lakeport.Host.Renderer.trimCheckedIndexed_fst
#print axioms Lakeport.Host.Renderer.trimCheckedIndexed_snd
#print axioms Lakeport.Host.Renderer.createFreshRev_eq
#print axioms Lakeport.Host.Renderer.freshLabelsRev_eq
#print axioms Lakeport.Host.Renderer.ofLeafList_cons
#print axioms Lakeport.Host.Renderer.concatSiblings_eq_ref
#print axioms Lakeport.Host.Renderer.concatSiblings_ofLeafList
#print axioms Lakeport.Host.Renderer.updatePropsIndexed_eq_ref
#print axioms Lakeport.Host.Renderer.updatePropsIndexed_nil
#print axioms Lakeport.Host.Renderer.updatePropsIndexed_node
#print axioms Lakeport.Host.Renderer.ids_updatePropsIndexed
#print axioms Lakeport.Host.Renderer.rootIds_updatePropsIndexed
#print axioms Lakeport.Host.Renderer.kidsOf_updatePropsIndexed
#print axioms Lakeport.Host.Renderer.propsOf_updatePropsIndexed
#print axioms Lakeport.Host.Renderer.Complete.propsDiffFast_eq
#print axioms Lakeport.Host.Renderer.Complete.setKeptCheckedRev_spec
#print axioms Lakeport.Host.Renderer.Complete.setKept_self_of_nodup
#print axioms Lakeport.Host.Renderer.Complete.emitFastCore_spec
#print axioms Lakeport.Host.Renderer.Complete.emitFastCore_fst
#print axioms Lakeport.Host.Renderer.Complete.emitFastCore_snd
#print axioms Lakeport.Host.Renderer.Complete.initialFast_eq
#print axioms Lakeport.Host.Renderer.Complete.emit_eq_unoptimized
#print axioms Lakeport.Host.Renderer.Complete.emit_trace
#print axioms Lakeport.Host.Renderer.Complete.compatible_emit_correct
#print axioms Lakeport.Host.Renderer.Complete.compatible_emit_actual_correct
#print axioms Lakeport.Host.Renderer.Complete.emit_writes
#print axioms Lakeport.Host.Renderer.Complete.emit_initializations
#print axioms Lakeport.Host.Renderer.Complete.emit_refines_reference
#print axioms Lakeport.Host.Renderer.emitPresented_correct
#print axioms Lakeport.Host.Renderer.emitPresented_actual_correct
#print axioms Lakeport.Host.Renderer.prepareViewChecked_success_of_reconcile
#print axioms Lakeport.Host.Renderer.prepareViewChecked_error_only_exhaustion

namespace FastInitialRegression

private def epoch : Lakeport.Epoch := ⟨1, 0, 0⟩

private def mkNodeId (serial : Nat) : NodeId :=
  (Host.nextNodeId { epoch := epoch, nextId := serial, capacity := serial + 1 }).getD
    ((Host.nextNodeId { epoch := epoch, nextId := 0, capacity := 1 }).get (by decide))

private def n0 : NodeId := mkNodeId 0
private def n1 : NodeId := mkNodeId 1
private def n2 : NodeId := mkNodeId 2
private def n3 : NodeId := mkNodeId 3
private def n4 : NodeId := mkNodeId 4
private def n5 : NodeId := mkNodeId 5
private def n6 : NodeId := mkNodeId 6
private def n7 : NodeId := mkNodeId 7
private def n8 : NodeId := mkNodeId 8
private def n9 : NodeId := mkNodeId 9

private def containerProps : Host.Props := .element {}
private def itemProps (i : Nat) : Host.Props := .text s!"item-{i}"
private def editedTextProps (i : Nat) : Host.Props := .text s!"edited-{i}"
private def inputProps (val : String) (enabled : Bool := true) : Host.Props :=
  .element { content := .input { value := val, field := (), placeholder := "p" }, enabled := enabled }

private def buildSiblings (items : List (NodeId × Host.Props)) : HostForest :=
  items.foldr (fun label acc => .node label .nil acc) .nil

private def mkContainerState (parentId : NodeId) (children : List (NodeId × Host.Props))
    (nextId cap : Nat) : HState :=
  ⟨epoch, nextId, cap, .node (parentId, containerProps) (buildSiblings children) .nil⟩

private def mkRootsState (roots : List (NodeId × Host.Props)) (nextId cap : Nat) : HState :=
  ⟨epoch, nextId, cap, buildSiblings roots⟩

private def mkNestedState (groups : List (NodeId × List (NodeId × Host.Props)))
    (nextId cap : Nat) : HState :=
  let forest := groups.foldr
    (fun (pid, kids) acc => .node (pid, containerProps) (buildSiblings kids) acc) .nil
  ⟨epoch, nextId, cap, forest⟩

/-! ### Kernel-Checked Productive and Malformed/Adversarial Witnesses (`by decide`) -/

private def wNoopState : HState :=
  mkContainerState n0 [(n1, .text "a"), (n2, inputProps "v")] 3 16

theorem witness_noop_initialFast_and_emit :
    Complete.initialFast wNoopState.forest wNoopState.forest wNoopState.forest wNoopState.forest = [] ∧
    Complete.emit wNoopState.forest wNoopState.forest wNoopState wNoopState = .ok [] :=
  ⟨rfl, rfl⟩

private def wTextEditedState : HState :=
  mkContainerState n0 [(n1, .text "b"), (n2, inputProps "v")] 3 16

theorem witness_text_value_edit :
    Complete.initialFast wNoopState.forest wNoopState.forest wNoopState.forest wTextEditedState.forest =
      [.setText n1 "b"] ∧
    Complete.emit wNoopState.forest wNoopState.forest wNoopState wTextEditedState =
      .ok [.setText n1 "b"] ∧
    runBatch wNoopState [.setText n1 "b"] = .ok wTextEditedState :=
  ⟨rfl, rfl, rfl⟩

private def wInputEditedState : HState :=
  mkContainerState n0 [(n1, .text "a"), (n2, inputProps "v2")] 3 16

theorem witness_input_value_edit :
    let ops := Complete.initialFast wNoopState.forest wInputEditedState.forest wNoopState.forest wInputEditedState.forest
    ops.flatMap physicalWrites = [(n2, "v2")] ∧
    Complete.emit wNoopState.forest wInputEditedState.forest wNoopState wInputEditedState = .ok ops ∧
    runBatch wNoopState ops = .ok wInputEditedState :=
  ⟨rfl, rfl, rfl⟩

private def wPhysDivergedForest : HostForest :=
  (mkContainerState n0 [(n1, .text "a"), (n2, inputProps "typed-by-user")] 3 16).forest

theorem witness_input_physical_baseline_differs_same_modeled_old :
    let ops := Complete.initialFast wNoopState.forest wPhysDivergedForest wNoopState.forest wNoopState.forest
    ops = Complete.initialReference wNoopState.forest wPhysDivergedForest wNoopState.forest wNoopState.forest ∧
    ops.flatMap physicalWrites = [(n2, "v")] ∧
    Complete.emit wNoopState.forest wPhysDivergedForest wNoopState wNoopState = .ok ops ∧
    runBatch wNoopState ops = .ok wNoopState :=
  ⟨rfl, rfl, rfl, rfl⟩

private def wSemDiffForest : HostForest :=
  (mkContainerState n0 [(n1, .text "a"), (n2, inputProps "older-sem")] 3 16).forest

theorem witness_input_physical_matches_preserves :
    let ops := Complete.initialFast wSemDiffForest wNoopState.forest wNoopState.forest wNoopState.forest
    ops = Complete.initialReference wSemDiffForest wNoopState.forest wNoopState.forest wNoopState.forest ∧
    ops.length = 1 ∧
    ops.flatMap physicalWrites = [] ∧
    Complete.emit wSemDiffForest wNoopState.forest wNoopState wNoopState = .ok ops ∧
    runBatch wNoopState ops = .ok wNoopState :=
  ⟨rfl, rfl, rfl, rfl, rfl⟩

private def wNestedOld : HState :=
  mkNestedState [(n0, [(n1, .text "a"), (n2, inputProps "keep")]), (n3, [(n4, .text "drop")])] 5 16

private def wNestedNew : HState :=
  mkNestedState [(n0, [(n2, inputProps "keep"), (n5, inputProps "fresh")]), (n3, [(n1, .text "moved")])] 6 16

private def nestedBase : HState :=
  ⟨epoch, 6, 16, .node (n0, containerProps)
    (buildSiblings [(n1, .text "moved"), (n2, inputProps "keep")])
    (.node (n3, containerProps) .nil (.node (n5, inputProps "fresh") .nil .nil))⟩
private theorem nested_base_eq :
    runBatch wNestedOld (Complete.initialReference wNestedOld.forest wNestedOld.forest
      wNestedOld.forest wNestedNew.forest) = .ok nestedBase := rfl

private theorem nested_place_eq :
    placeFast nestedBase wNestedNew = .ok (wNestedNew, [.place n5 (some n0) 2, .place n1 (some n3) 0]) := by
  unfold placeFast placeWithFallbackWith
  have hp : planPlacement nestedBase wNestedNew = [.place n5 (some n0) 2, .place n1 (some n3) 0] := by decide
  rw [hp]
  simp only [validatePlacement, runBatch, runOp, HostForest.detach_eq_ref]
  rfl

private theorem nested_emit_eq :
    Complete.emit wNestedOld.forest wNestedOld.forest wNestedOld wNestedNew =
      .ok (Complete.initialReference wNestedOld.forest wNestedOld.forest wNestedOld.forest wNestedNew.forest ++ [.place n5 (some n0) 2, .place n1 (some n3) 0]) := by
  rw [Complete.emit_eq_unoptimized]
  change (do
    let base ← runBatch wNestedOld (Complete.initialReference wNestedOld.forest wNestedOld.forest wNestedOld.forest wNestedNew.forest)
    let (_, placed) ← placeFast base wNestedNew
    pure (Complete.initialReference wNestedOld.forest wNestedOld.forest wNestedOld.forest wNestedNew.forest ++ placed)) = _
  rw [nested_base_eq]
  dsimp only [bind, Except.bind]
  rw [nested_place_eq]
  rfl

theorem witness_root_nested_insert_delete_reparent :
    match Complete.emit wNestedOld.forest wNestedOld.forest wNestedOld wNestedNew with
    | .ok ops =>
        runBatch wNestedOld ops = .ok wNestedNew ∧
        ops.flatMap physicalInitializations = [(n5, "fresh")] ∧
        ops.flatMap physicalWrites = []
    | .error _ => False := by
  rw [nested_emit_eq]
  refine ⟨?_, rfl, rfl⟩
  rw [runBatch_append, nested_base_eq]
  exact placeFast_trace _ _ _ _ nested_place_eq

private def wDupForest : HostForest :=
  .node (n0, .text "first") .nil (.node (n0, .text "second") .nil .nil)

private def wDupState : HState := ⟨epoch, 2, 16, wDupForest⟩

theorem witness_malformed_duplicate_id_first_lookup :
    (indexForest wDupForest)[n0.serial]? = some (.text "first") ∧
    (indexForest wDupForest)[n0.serial]? = wDupForest.propsOf n0 ∧
    Complete.initialFast wDupForest wDupForest wDupForest wDupForest =
      Complete.initialReference wDupForest wDupForest wDupForest wDupForest ∧
    Complete.initialFast wDupForest wDupForest wDupForest wDupForest = [.setText n0 "second"] ∧
    (Complete.emitFastCore wDupForest wDupForest wDupState wDupState).1 = [.setText n0 "second"] ∧
    (Complete.emitFastCore wDupForest wDupForest wDupState wDupState).2 =
      runBatch wDupState [.setText n0 "second"] :=
  ⟨rfl, rfl, rfl, rfl, rfl, rfl⟩

private def wBadCapState : HState := ⟨epoch, 5, 3, wNoopState.forest⟩

theorem witness_malformed_nextId_gt_capacity :
    Complete.emitFastCore wBadCapState.forest wBadCapState.forest wBadCapState wTextEditedState =
      (Complete.initialReference wBadCapState.forest wBadCapState.forest wBadCapState.forest wTextEditedState.forest,
       runBatch wBadCapState
         (Complete.initialReference wBadCapState.forest wBadCapState.forest wBadCapState.forest wTextEditedState.forest)) :=
  rfl

private def wBrokenKeptClosedNew : HState :=
  mkRootsState [(n1, .text "a")] 3 16

theorem witness_malformed_broken_keptClosed :
    Complete.emitFastCore wNoopState.forest wNoopState.forest wNoopState wBrokenKeptClosedNew =
      (Complete.initialReference wNoopState.forest wNoopState.forest wNoopState.forest wBrokenKeptClosedNew.forest,
       runBatch wNoopState
         (Complete.initialReference wNoopState.forest wNoopState.forest wNoopState.forest wBrokenKeptClosedNew.forest)) :=
  Prod.ext (Complete.emitFastCore_fst _ _ _ _) (Complete.emitFastCore_snd _ _ _ _)

private def wKindMismatchNew : HState :=
  mkContainerState n0 [(n1, containerProps), (n2, inputProps "v")] 3 16

theorem witness_malformed_kind_mismatch :
    Complete.emitFastCore wNoopState.forest wNoopState.forest wNoopState wKindMismatchNew =
      (Complete.initialReference wNoopState.forest wNoopState.forest wNoopState.forest wKindMismatchNew.forest,
       runBatch wNoopState
         (Complete.initialReference wNoopState.forest wNoopState.forest wNoopState.forest wKindMismatchNew.forest)) ∧
    Complete.emit wNoopState.forest wNoopState.forest wNoopState wKindMismatchNew =
      Complete.emitReference wNoopState.forest wNoopState.forest wNoopState wKindMismatchNew :=
  ⟨rfl, rfl⟩

private def wTightOld : HState :=
  mkContainerState n0 [(n1, .text "a")] 2 2

private def wTightNew : HState :=
  mkContainerState n0 [(n1, .text "a"), (n2, .text "overflow")] 3 3

theorem witness_allocation_exhaustion_refusal :
    Complete.emit wTightOld.forest wTightOld.forest wTightOld wTightNew =
      .error .allocationExhausted ∧
    Complete.emitReference wTightOld.forest wTightOld.forest wTightOld wTightNew =
      .error .allocationExhausted :=
  ⟨rfl, rfl⟩

/-- Exact previous emitter with `placeFast` (RHS of `Complete.emit_eq_unoptimized`),
    explicitly distinct from older left-to-right `Complete.emitReference`. -/
private def priorEmitWithPlaceFast (semantic physical : HostForest) (old new : HState) :
    Except HostErr (List Host.Op) :=
  let initial := Complete.initialReference semantic physical old.forest new.forest
  match runBatch old initial with
  | .error e => .error e
  | .ok base =>
    match placeFast base new with
    | .error e => .error e
    | .ok (_, placed) => .ok (initial ++ placed)


private theorem prior_emit_eq (semantic physical : HostForest) (old new : HState) :
    Complete.emit semantic physical old new = priorEmitWithPlaceFast semantic physical old new := by
  rw [Complete.emit_eq_unoptimized]
  dsimp only [priorEmitWithPlaceFast, Complete.initialReference]
  cases hb : runBatch old (removeAbsent old.forest new.forest ++ createFresh old.forest new.forest ++
      Complete.setKept semantic physical old.forest new.forest) with
  | error err => rfl
  | ok base =>
    dsimp only [bind, Except.bind]
    cases hp : placeFast base new with
    | error err => rfl
    | ok pair => cases pair; rfl

/-! ### `setOps.length > 4` Guard-Refusal, Combined `rem + fresh + >4`, and Separation Witnesses -/

-- 1. `setOps.length > 4` with `keptKindsOk = false` (element-to-element `mountKey` mismatch)
private def wGt4KindOld : HState :=
  mkContainerState n0
    [(n1, .text "a1"), (n2, .text "a2"), (n3, .text "a3"),
     (n4, .text "a4"), (n5, .text "a5"), (n6, inputProps "v6")] 7 32

private def wGt4KindNew : HState :=
  mkContainerState n0
    [(n1, .text "b1"), (n2, .text "b2"), (n3, .text "b3"),
     (n4, .text "b4"), (n5, .text "b5"), (n6, containerProps)] 7 32

theorem witness_gt4_guard_refusal_keptKindsOk_false :
    let initRef := Complete.initialReference wGt4KindOld.forest wGt4KindOld.forest wGt4KindOld.forest wGt4KindNew.forest
    initRef.length = 6 ∧
    Complete.initialFast wGt4KindOld.forest wGt4KindOld.forest wGt4KindOld.forest wGt4KindNew.forest = initRef ∧
    Complete.emitFastCore wGt4KindOld.forest wGt4KindOld.forest wGt4KindOld wGt4KindNew =
      (initRef, runBatch wGt4KindOld initRef) ∧
    (Complete.emitFastCore wGt4KindOld.forest wGt4KindOld.forest wGt4KindOld wGt4KindNew).2 =
      .error .wrongKind ∧
    Complete.emit wGt4KindOld.forest wGt4KindOld.forest wGt4KindOld wGt4KindNew = .error .wrongKind ∧
    Complete.emit wGt4KindOld.forest wGt4KindOld.forest wGt4KindOld wGt4KindNew =
      priorEmitWithPlaceFast wGt4KindOld.forest wGt4KindOld.forest wGt4KindOld wGt4KindNew ∧
    Complete.emit wGt4KindOld.forest wGt4KindOld.forest wGt4KindOld wGt4KindNew =
      Complete.emitReference wGt4KindOld.forest wGt4KindOld.forest wGt4KindOld wGt4KindNew :=
  ⟨rfl, rfl, rfl, rfl, rfl, rfl, rfl⟩

-- 2. `setOps.length > 4` with `keptClosed = false` (removing parent `n0` while editing 6 kept descendants)
private def wGt4ClosedOld : HState :=
  mkContainerState n0
    [(n1, .text "a1"), (n2, .text "a2"), (n3, .text "a3"),
     (n4, .text "a4"), (n5, .text "a5"), (n6, .text "a6")] 7 32

private def wGt4ClosedNew : HState :=
  mkRootsState
    [(n1, .text "b1"), (n2, .text "b2"), (n3, .text "b3"),
     (n4, .text "b4"), (n5, .text "b5"), (n6, .text "b6")] 7 32

theorem witness_gt4_guard_refusal_keptClosed_false :
    let initRef := Complete.initialReference wGt4ClosedOld.forest wGt4ClosedOld.forest wGt4ClosedOld.forest wGt4ClosedNew.forest
    initRef.length = 7 ∧
    Complete.initialFast wGt4ClosedOld.forest wGt4ClosedOld.forest wGt4ClosedOld.forest wGt4ClosedNew.forest = initRef ∧
    Complete.emitFastCore wGt4ClosedOld.forest wGt4ClosedOld.forest wGt4ClosedOld wGt4ClosedNew =
      (initRef, runBatch wGt4ClosedOld initRef) ∧
    (Complete.emitFastCore wGt4ClosedOld.forest wGt4ClosedOld.forest wGt4ClosedOld wGt4ClosedNew).2 =
      .error .missingTarget ∧
    Complete.emit wGt4ClosedOld.forest wGt4ClosedOld.forest wGt4ClosedOld wGt4ClosedNew = .error .missingTarget ∧
    Complete.emit wGt4ClosedOld.forest wGt4ClosedOld.forest wGt4ClosedOld wGt4ClosedNew =
      priorEmitWithPlaceFast wGt4ClosedOld.forest wGt4ClosedOld.forest wGt4ClosedOld wGt4ClosedNew ∧
    Complete.emit wGt4ClosedOld.forest wGt4ClosedOld.forest wGt4ClosedOld wGt4ClosedNew =
      Complete.emitReference wGt4ClosedOld.forest wGt4ClosedOld.forest wGt4ClosedOld wGt4ClosedNew := by
  refine ⟨rfl, rfl,
    Prod.ext (Complete.emitFastCore_fst _ _ _ _) (Complete.emitFastCore_snd _ _ _ _),
    ?_, ?_, ?_, ?_⟩
  · rewrite [Complete.emitFastCore_snd]; rfl
  · rewrite [Complete.emit_eq_unoptimized]; rfl
  · rewrite [Complete.emit_eq_unoptimized]; rfl
  · rewrite [Complete.emit_eq_unoptimized]; rfl

-- 3. `setOps.length > 4` with `newNoDup = false` (duplicate kept ID `n1` in `new` with 7 setters)
private def wGt4NewDupNew : HState :=
  mkContainerState n0
    [(n1, .text "b1"), (n2, .text "b2"), (n3, .text "b3"),
     (n4, .text "b4"), (n5, .text "b5"), (n6, .text "b6"), (n1, .text "c1")] 7 32

theorem witness_gt4_guard_refusal_newNoDup_false :
    let initRef := Complete.initialReference wGt4ClosedOld.forest wGt4ClosedOld.forest wGt4ClosedOld.forest wGt4NewDupNew.forest
    initRef.length = 7 ∧
    Complete.initialFast wGt4ClosedOld.forest wGt4ClosedOld.forest wGt4ClosedOld.forest wGt4NewDupNew.forest = initRef ∧
    Complete.emitFastCore wGt4ClosedOld.forest wGt4ClosedOld.forest wGt4ClosedOld wGt4NewDupNew =
      (initRef, runBatch wGt4ClosedOld initRef) ∧
    Complete.emit wGt4ClosedOld.forest wGt4ClosedOld.forest wGt4ClosedOld wGt4NewDupNew =
      priorEmitWithPlaceFast wGt4ClosedOld.forest wGt4ClosedOld.forest wGt4ClosedOld wGt4NewDupNew := by
  exact ⟨rfl, rfl, rfl, prior_emit_eq _ _ _ _⟩

-- 4. Combined `remOps ≠ [] ∧ fresh ≠ [] ∧ setOps.length > 4` with 4-way semantic/physical separation
private def wGt4CombOld : HState :=
  mkContainerState n0
    [(n1, .text "a1"), (n2, .text "a2"), (n3, .text "a3"),
     (n4, inputProps "v4"), (n5, inputProps "v5"),
     (n6, .text "drop6"), (n7, .text "drop7")] 8 32

private def wGt4CombSem : HostForest :=
  (mkContainerState n0
    [(n1, .text "a1"), (n2, .text "a2"), (n3, .text "a3"),
     (n4, inputProps "v4"), (n5, inputProps "old-sem5"),
     (n6, .text "drop6"), (n7, .text "drop7")] 8 32).forest

private def wGt4CombPhys : HostForest :=
  (mkContainerState n0
    [(n1, .text "a1"), (n2, .text "a2"), (n3, .text "a3"),
     (n4, inputProps "user-typed-4"), (n5, inputProps "v5"),
     (n6, .text "drop6"), (n7, .text "drop7")] 8 32).forest

private def wGt4CombNew : HState :=
  mkContainerState n0
    [(n1, .text "b1"), (n2, .text "b2"), (n3, .text "b3"),
     (n4, inputProps "v4"), (n5, inputProps "v5"),
     (n8, inputProps "fresh8"), (n9, .text "fresh9")] 10 32

private def combBase : HState :=
  ⟨epoch, 10, 32, .node (n0, containerProps)
    (buildSiblings [(n1, .text "b1"), (n2, .text "b2"), (n3, .text "b3"),
      (n4, inputProps "v4"), (n5, inputProps "v5")])
    (.node (n8, inputProps "fresh8") .nil (.node (n9, .text "fresh9") .nil .nil))⟩
private theorem comb_base_eq :
    runBatch wGt4CombOld (Complete.initialReference wGt4CombSem wGt4CombPhys
      wGt4CombOld.forest wGt4CombNew.forest) = .ok combBase := rfl

private theorem comb_place_eq :
    placeFast combBase wGt4CombNew = .ok (wGt4CombNew, [.place n9 (some n0) 5, .place n8 (some n0) 5]) := by
  unfold placeFast placeWithFallbackWith
  have hp : planPlacement combBase wGt4CombNew = [.place n9 (some n0) 5, .place n8 (some n0) 5] := by decide
  rw [hp]
  simp only [validatePlacement, runBatch, runOp, HostForest.detach_eq_ref]
  rfl

private theorem comb_emit_eq :
    Complete.emit wGt4CombSem wGt4CombPhys wGt4CombOld wGt4CombNew =
      .ok (Complete.initialReference wGt4CombSem wGt4CombPhys wGt4CombOld.forest wGt4CombNew.forest ++ [.place n9 (some n0) 5, .place n8 (some n0) 5]) := by
  rw [Complete.emit_eq_unoptimized]
  change (do
    let base ← runBatch wGt4CombOld (Complete.initialReference wGt4CombSem wGt4CombPhys wGt4CombOld.forest wGt4CombNew.forest)
    let (_, placed) ← placeFast base wGt4CombNew
    pure (Complete.initialReference wGt4CombSem wGt4CombPhys wGt4CombOld.forest wGt4CombNew.forest ++ placed)) = _
  rw [comb_base_eq]
  dsimp only [bind, Except.bind]
  rw [comb_place_eq]
  rfl

theorem witness_gt4_combined_rem_fresh_and_setOps :
    let initRef := Complete.initialReference wGt4CombSem wGt4CombPhys wGt4CombOld.forest wGt4CombNew.forest
    initRef.length = 9 ∧
    Complete.initialFast wGt4CombSem wGt4CombPhys wGt4CombOld.forest wGt4CombNew.forest = initRef ∧
    Complete.emitFastCore wGt4CombSem wGt4CombPhys wGt4CombOld wGt4CombNew =
      (initRef, runBatch wGt4CombOld initRef) ∧
    Complete.emit wGt4CombSem wGt4CombPhys wGt4CombOld wGt4CombNew =
      priorEmitWithPlaceFast wGt4CombSem wGt4CombPhys wGt4CombOld wGt4CombNew ∧
    (match Complete.emit wGt4CombSem wGt4CombPhys wGt4CombOld wGt4CombNew with
     | .ok ops =>
         runBatch wGt4CombOld ops = .ok wGt4CombNew ∧
         ops.flatMap physicalWrites = [(n4, "v4")] ∧
         ops.flatMap physicalInitializations = [(n8, "fresh8")]
     | .error _ => False) := by
  refine ⟨rfl, rfl,
    Prod.ext (Complete.emitFastCore_fst _ _ _ _) (Complete.emitFastCore_snd _ _ _ _),
    prior_emit_eq _ _ _ _, ?_⟩
  rw [comb_emit_eq]
  refine ⟨?_, rfl, rfl⟩
  rw [runBatch_append, comb_base_eq]
  exact placeFast_trace _ _ _ _ comb_place_eq

-- 5. Combined `remOps ≠ [] ∧ fresh ≠ [] ∧ setOps.length > 4` capacity exhaustion refusal
private def wGt4CombTightOld : HState :=
  { wGt4CombOld with capacity := 9 }

private def wGt4CombTightNew : HState :=
  { wGt4CombNew with capacity := 9 }

theorem witness_gt4_combined_rem_fresh_alloc_exhausted :
    let initRef := Complete.initialReference wGt4CombSem wGt4CombPhys wGt4CombTightOld.forest wGt4CombTightNew.forest
    Complete.emitFastCore wGt4CombSem wGt4CombPhys wGt4CombTightOld wGt4CombTightNew =
      (initRef, .error .allocationExhausted) ∧
    Complete.emit wGt4CombSem wGt4CombPhys wGt4CombTightOld wGt4CombTightNew =
      .error .allocationExhausted ∧
    Complete.emit wGt4CombSem wGt4CombPhys wGt4CombTightOld wGt4CombTightNew =
      priorEmitWithPlaceFast wGt4CombSem wGt4CombPhys wGt4CombTightOld wGt4CombTightNew ∧
    Complete.emitReference wGt4CombSem wGt4CombPhys wGt4CombTightOld wGt4CombTightNew =
      .error .allocationExhausted := by
  refine ⟨?_, ?_, ?_, rfl⟩
  · apply Prod.ext
    · exact Complete.emitFastCore_fst _ _ _ _
    · rewrite [Complete.emitFastCore_snd]; rfl
  · rewrite [Complete.emit_eq_unoptimized]; rfl
  · rewrite [Complete.emit_eq_unoptimized]; rfl

-- 6. Explicit separation: `Complete.emit` equals prior emitter with `placeFast` (`emit_eq_unoptimized`),
--    strictly distinct in op sequence from older left-to-right `Complete.emitReference` while refining it.
private def wSepReorderNew : HState :=
  mkContainerState n0
    [(n2, .text "b2"), (n3, .text "b3"), (n4, .text "b4"),
     (n5, .text "b5"), (n6, .text "b6"), (n1, .text "b1")] 7 32

private def exceptOpsEq (a b : Except HostErr (List Op)) : Bool :=
  match a, b with
  | .ok o1, .ok o2 => o1 == o2
  | .error e1, .error e2 => e1 == e2
  | _, _ => false

private def sepBase : HState :=
  mkContainerState n0 [(n1, .text "b1"), (n2, .text "b2"), (n3, .text "b3"),
    (n4, .text "b4"), (n5, .text "b5"), (n6, .text "b6")] 7 32

private theorem sep_base_eq :
    runBatch wGt4ClosedOld (Complete.initialReference wGt4ClosedOld.forest wGt4ClosedOld.forest
      wGt4ClosedOld.forest wSepReorderNew.forest) = .ok sepBase := rfl


private theorem sep_place_eq :
    placeFast sepBase wSepReorderNew = .ok (wSepReorderNew, [.place n1 (some n0) 5]) := by
  unfold placeFast placeWithFallbackWith
  have hp : planPlacement sepBase wSepReorderNew = [.place n1 (some n0) 5] := by decide
  rw [hp]
  simp only [validatePlacement, runBatch, runOp, HostForest.detach_eq_ref]
  rfl

private theorem sep_emit_eq :
    Complete.emit wGt4ClosedOld.forest wGt4ClosedOld.forest wGt4ClosedOld wSepReorderNew =
      .ok (Complete.initialReference wGt4ClosedOld.forest wGt4ClosedOld.forest wGt4ClosedOld.forest wSepReorderNew.forest ++ [.place n1 (some n0) 5]) := by
  rw [Complete.emit_eq_unoptimized]
  change (do
    let base ← runBatch wGt4ClosedOld (Complete.initialReference wGt4ClosedOld.forest wGt4ClosedOld.forest wGt4ClosedOld.forest wSepReorderNew.forest)
    let (_, placed) ← placeFast base wSepReorderNew
    pure (Complete.initialReference wGt4ClosedOld.forest wGt4ClosedOld.forest wGt4ClosedOld.forest wSepReorderNew.forest ++ placed)) = _
  rw [sep_base_eq]
  dsimp only [bind, Except.bind]
  rw [sep_place_eq]
  rfl

private theorem sep_reference_place_eq :
    placeReference sepBase wSepReorderNew =
      .ok (wSepReorderNew, [.place n2 (some n0) 0, .place n3 (some n0) 1,
        .place n4 (some n0) 2, .place n5 (some n0) 3, .place n6 (some n0) 4]) := by
  dsimp only [sepBase, wSepReorderNew, mkContainerState, buildSiblings]
  simp only [placeReference, List.foldr, HostForest.rootIds, fixChildren, fixList, runOp, HostForest.detach_eq_ref]
  rfl

private theorem sep_reference_emit_eq :
    Complete.emitReference wGt4ClosedOld.forest wGt4ClosedOld.forest wGt4ClosedOld wSepReorderNew =
      .ok (Complete.initialReference wGt4ClosedOld.forest wGt4ClosedOld.forest
        wGt4ClosedOld.forest wSepReorderNew.forest ++
          [.place n2 (some n0) 0, .place n3 (some n0) 1, .place n4 (some n0) 2,
            .place n5 (some n0) 3, .place n6 (some n0) 4]) := by
  unfold Complete.emitReference
  change (do
    let base ← runBatch wGt4ClosedOld (Complete.initialReference wGt4ClosedOld.forest
      wGt4ClosedOld.forest wGt4ClosedOld.forest wSepReorderNew.forest)
    let (_, placed) ← placeReference base wSepReorderNew
    pure (Complete.initialReference wGt4ClosedOld.forest wGt4ClosedOld.forest
      wGt4ClosedOld.forest wSepReorderNew.forest ++ placed)) = _
  rw [sep_base_eq]
  dsimp only [bind, Except.bind]
  rw [sep_reference_place_eq]
  rfl

theorem witness_emit_eq_prior_placeFast_separate_from_emitReference :
    Complete.emit wGt4ClosedOld.forest wGt4ClosedOld.forest wGt4ClosedOld wSepReorderNew =
      priorEmitWithPlaceFast wGt4ClosedOld.forest wGt4ClosedOld.forest wGt4ClosedOld wSepReorderNew ∧
    exceptOpsEq
      (Complete.emit wGt4ClosedOld.forest wGt4ClosedOld.forest wGt4ClosedOld wSepReorderNew)
      (Complete.emitReference wGt4ClosedOld.forest wGt4ClosedOld.forest wGt4ClosedOld wSepReorderNew) = false ∧
    (match Complete.emit wGt4ClosedOld.forest wGt4ClosedOld.forest wGt4ClosedOld wSepReorderNew,
           Complete.emitReference wGt4ClosedOld.forest wGt4ClosedOld.forest wGt4ClosedOld wSepReorderNew with
     | .ok optOps, .ok refOps =>
         (optOps != refOps) = true ∧
         runBatch wGt4ClosedOld optOps = .ok wSepReorderNew ∧
         runBatch wGt4ClosedOld refOps = .ok wSepReorderNew ∧
         optOps.flatMap physicalWrites = refOps.flatMap physicalWrites ∧
         optOps.flatMap physicalInitializations = refOps.flatMap physicalInitializations
     | _, _ => False) := by
  refine ⟨prior_emit_eq _ _ _ _, ?_, ?_⟩
  · rw [sep_emit_eq, sep_reference_emit_eq]; rfl
  · rw [sep_emit_eq, sep_reference_emit_eq]
    refine ⟨rfl, ?_, ?_, rfl, rfl⟩
    · rw [runBatch_append, sep_base_eq]
      exact placeFast_trace _ _ _ _ sep_place_eq
    · rw [runBatch_append, sep_base_eq]
      exact placeReference_trace _ _ _ _ sep_reference_place_eq

/-! ### Direct Tail-Recursive Helper Witnesses (`updatePropsIndexed`, `trimCheckedIndexed`, `allAbsentIndexed`, `concatSiblings`, `ofLeafList`) -/

private def wBranchTree : HostForest :=
  .node (n0, containerProps)
    (.node (n1, containerProps)
      (.node (n2, .text "a2") .nil (.node (n3, .text "a3") .nil .nil))
      (.node (n4, .text "a4") .nil .nil))
    (.node (n5, containerProps)
      (.node (n6, .text "a6") .nil .nil)
      (.node (n7, .text "a7") .nil .nil))

private def wBranchUpdateTarget : HostForest :=
  .node (n0, containerProps)
    (.node (n1, containerProps)
      (.node (n2, .text "b2") .nil .nil)
      (.node (n4, .text "b4") .nil .nil))
    (.node (n5, containerProps)
      (.node (n6, .text "b6") .nil .nil)
      (.node (n7, .text "b7") .nil .nil))

private def wBranchUpdatedExpected : HostForest :=
  .node (n0, containerProps)
    (.node (n1, containerProps)
      (.node (n2, .text "b2") .nil (.node (n3, .text "a3") .nil .nil))
      (.node (n4, .text "b4") .nil .nil))
    (.node (n5, containerProps)
      (.node (n6, .text "b6") .nil .nil)
      (.node (n7, .text "b7") .nil .nil))

private def wBranchTrimOkExpected : HostForest :=
  .node (n0, containerProps)
    (.node (n1, containerProps)
      (.node (n2, .text "a2") .nil .nil)
      (.node (n4, .text "a4") .nil .nil))
    (.node (n5, containerProps)
      (.node (n6, .text "a6") .nil .nil)
      (.node (n7, .text "a7") .nil .nil))

private def wBranchBrokenTarget : HostForest :=
  .node (n0, containerProps)
    (.node (n2, .text "a2") .nil (.node (n4, .text "a4") .nil .nil))
    (.node (n5, containerProps)
      (.node (n6, .text "a6") .nil .nil)
      (.node (n7, .text "a7") .nil .nil))

private def wBranchTrimBrokenExpected : HostForest :=
  .node (n0, containerProps)
    (.node (n4, .text "a4") .nil .nil)
    (.node (n5, containerProps)
      (.node (n6, .text "a6") .nil .nil)
      (.node (n7, .text "a7") .nil .nil))

theorem witness_tailrec_updateProps_deep_and_branching :
    let idx := indexForest wBranchUpdateTarget
    updatePropsIndexed idx wBranchTree = wBranchUpdatedExpected ∧
    updatePropsIndexed idx wBranchTree = updatePropsIndexedRef idx wBranchTree := by
  refine ⟨?_, updatePropsIndexed_eq_ref _ _⟩
  rewrite [updatePropsIndexed_eq_ref]
  rfl

theorem witness_tailrec_trim_allAbsent_branching :
    let okIdx := indexForest wBranchUpdateTarget
    let badIdx := indexForest wBranchBrokenTarget
    trimCheckedIndexed okIdx wBranchTree = (wBranchTrimOkExpected, true) ∧
    trimCheckedIndexed badIdx wBranchTree = (wBranchTrimBrokenExpected, false) ∧
    allAbsentIndexed okIdx (.node (n3, .text "a3") .nil .nil) = true ∧
    allAbsentIndexed badIdx (.node (n2, .text "a2") .nil (.node (n3, .text "a3") .nil .nil)) = false := by
  refine ⟨?_, ?_, ?_, ?_⟩
  · rewrite [trimCheckedIndexed_eq_ref]; rfl
  · rewrite [trimCheckedIndexed_eq_ref]; rfl
  · rewrite [allAbsentIndexed_eq_ref]; rfl
  · rewrite [allAbsentIndexed_eq_ref]; rfl

theorem witness_tailrec_concat_ofLeafList_dup_fallback :
    let leaves := [(n8, .text "x8"), (n9, .text "x9")]
    ofLeafList leaves = .node (n8, .text "x8") .nil (.node (n9, .text "x9") .nil .nil) ∧
    concatSiblings wBranchTree (ofLeafList leaves) = concatSiblingsRef wBranchTree (ofLeafList leaves) ∧
    concatSiblings wBranchTree (ofLeafList leaves) = appendLabels wBranchTree leaves :=
  ⟨rfl, rfl, rfl⟩

#print axioms witness_noop_initialFast_and_emit
#print axioms witness_text_value_edit
#print axioms witness_input_value_edit
#print axioms witness_input_physical_baseline_differs_same_modeled_old
#print axioms witness_input_physical_matches_preserves
#print axioms witness_root_nested_insert_delete_reparent
#print axioms witness_malformed_duplicate_id_first_lookup
#print axioms witness_malformed_nextId_gt_capacity
#print axioms witness_malformed_broken_keptClosed
#print axioms witness_malformed_kind_mismatch
#print axioms witness_allocation_exhaustion_refusal
#print axioms witness_gt4_guard_refusal_keptKindsOk_false
#print axioms witness_gt4_guard_refusal_keptClosed_false
#print axioms witness_gt4_guard_refusal_newNoDup_false
#print axioms witness_gt4_combined_rem_fresh_and_setOps
#print axioms witness_gt4_combined_rem_fresh_alloc_exhausted
#print axioms witness_emit_eq_prior_placeFast_separate_from_emitReference
#print axioms witness_tailrec_updateProps_deep_and_branching
#print axioms witness_tailrec_trim_allAbsent_branching
#print axioms witness_tailrec_concat_ofLeafList_dup_fallback

/-! ### Exhaustive 4!/5!, Adversarial, and Bounded Benchmark Harness -/

private def check (name : String) (ok : Bool) : IO Unit := do
  unless ok do throw (IO.userError s!"FAIL: {name}")

private def stateEq (a b : HState) : Bool :=
  a.epoch == b.epoch && a.nextId == b.nextId && a.capacity == b.capacity &&
  forestEq a.forest b.forest

private def exceptStateEq (a b : Except HostErr HState) : Bool :=
  match a, b with
  | .ok s1, .ok s2 => stateEq s1 s2
  | .error e1, .error e2 => e1 == e2
  | _, _ => false

private def checkExactInitialAndEmit (name : String) (semantic physical : HostForest)
    (old new : HState) : IO Unit := do
  let refInit := Complete.initialReference semantic physical old.forest new.forest
  let fastInit := Complete.initialFast semantic physical old.forest new.forest
  check s!"{name}: initialFast == initialReference" (fastInit == refInit)
  let core := Complete.emitFastCore semantic physical old new
  let refBase := runBatch old refInit
  check s!"{name}: emitFastCore.1 == initialReference" (core.1 == refInit)
  check s!"{name}: emitFastCore.2 == runBatch old initialReference" (exceptStateEq core.2 refBase)
  let optRes := Complete.emit semantic physical old new
  let priorRes := priorEmitWithPlaceFast semantic physical old new
  check s!"{name}: emit == priorEmitWithPlaceFast" (exceptOpsEq optRes priorRes)
  let refRes := Complete.emitReference semantic physical old new
  match optRes, refRes with
  | .ok optOps, .ok refOps =>
    let .ok optState := runBatch old optOps |
      throw (IO.userError s!"{name}: runBatch optOps failed")
    let .ok refState := runBatch old refOps |
      throw (IO.userError s!"{name}: runBatch refOps failed")
    check s!"{name}: optState == refState" (stateEq optState refState)
    check s!"{name}: physicalWrites equal"
      (optOps.flatMap physicalWrites == refOps.flatMap physicalWrites)
    check s!"{name}: physicalInitializations equal"
      (optOps.flatMap physicalInitializations == refOps.flatMap physicalInitializations)
  | .error e1, .error e2 =>
    check s!"{name}: matching error ({repr e1} vs {repr e2})" (e1 == e2)
  | _, _ =>
    throw (IO.userError s!"{name}: emit vs emitReference ok/error mismatch")

private def allPerms : List α → List (List α)
  | [] => [[]]
  | x :: xs =>
      (allPerms xs).flatMap fun p =>
        let rec insertEverywhere (pre post : List α) : List (List α) :=
          match post with
          | [] => [pre ++ [x]]
          | y :: ys => (pre ++ x :: y :: ys) :: insertEverywhere (pre ++ [y]) ys
        insertEverywhere [] p

private def runExhaustiveAndAdversarial : IO Unit := do
  -- 1. Exhaustive 4! = 24 permutations (text children + root siblings + input physical divergence)
  let items4 := [1, 2, 3, 4].map fun i => (mkNodeId i, itemProps i)
  let old4 := mkContainerState n0 items4 5 32
  let perms4 := allPerms items4
  check "4! count == 24" (perms4.length == 24)
  for p in perms4 do
    let new4 := mkContainerState n0 p 5 32
    checkExactInitialAndEmit "4!-container" old4.forest old4.forest old4 new4
    let rOld4 := mkRootsState items4 5 32
    let rNew4 := mkRootsState p 5 32
    checkExactInitialAndEmit "4!-roots" rOld4.forest rOld4.forest rOld4 rNew4
  -- 4! with input elements where semantic/physical/old/new all vary
  let inItems4 := [1, 2, 3, 4].map fun i => (mkNodeId i, inputProps s!"v{i}" true)
  let inOld4 := mkContainerState n0 inItems4 5 32
  let inSem4 := (mkContainerState n0 ([1, 2, 3, 4].map fun i =>
    (mkNodeId i, inputProps (if i % 2 == 0 then s!"sem{i}" else s!"v{i}") true)) 5 32).forest
  let inPhys4 := (mkContainerState n0 ([1, 2, 3, 4].map fun i =>
    (mkNodeId i, inputProps (if i % 2 == 1 then s!"phys{i}" else s!"v{i}") true)) 5 32).forest
  for p in allPerms inItems4 do
    let edited := p.map fun (id, pr) =>
      if id == mkNodeId 2 then (id, inputProps "new2" false) else (id, pr)
    let inNew4 := mkContainerState n0 edited 5 32
    checkExactInitialAndEmit "4!-input-policy" inSem4 inPhys4 inOld4 inNew4

  -- 2. Exhaustive 5! = 120 permutations
  let items5 := [1, 2, 3, 4, 5].map fun i => (mkNodeId i, itemProps i)
  let old5 := mkContainerState n0 items5 6 32
  let perms5 := allPerms items5
  check "5! count == 120" (perms5.length == 120)
  for p in perms5 do
    let new5 := mkContainerState n0 p 6 32
    checkExactInitialAndEmit "5!-container" old5.forest old5.forest old5 new5

  -- 3. SetOps threshold boundaries (0, 1, 4, 5, 10 edits)
  let items12 := (List.range 12).map fun i => (mkNodeId (i + 1), itemProps (i + 1))
  let old12 := mkContainerState n0 items12 13 64
  for k in [0, 1, 4, 5, 10, 12] do
    let edited := items12.mapIdx fun i (id, p) =>
      if i < k then (id, editedTextProps (i + 1)) else (id, p)
    let new12 := mkContainerState n0 edited 13 64
    checkExactInitialAndEmit s!"threshold-k={k}" old12.forest old12.forest old12 new12

  -- 4. Adversarial & malformed cases
  -- 4a. Duplicate IDs in old, new, semantic, physical
  let dupNew := HState.mk epoch 4 16 (.node (n0, .text "first") .nil (.node (n0, .text "third") .nil .nil))
  checkExactInitialAndEmit "adv-dup-old-new" wDupForest wDupForest wDupState dupNew
  checkExactInitialAndEmit "adv-dup-noop-malformed" wDupForest wDupForest wDupState wDupState
  let dupElemOld : HostForest :=
    .node (n1, inputProps "first") .nil (.node (n1, inputProps "second") .nil .nil)
  let dupElemPhys : HostForest :=
    .node (n1, inputProps "phys-first") .nil (.node (n1, inputProps "phys-second") .nil .nil)
  let dupElemState : HState := ⟨epoch, 3, 16, dupElemOld⟩
  checkExactInitialAndEmit "adv-dup-element-phys" dupElemOld dupElemPhys dupElemState dupElemState

  -- 4b. Invalid nextId > capacity, serial >= nextId, illegal text with child
  checkExactInitialAndEmit "adv-nextId-gt-cap" wBadCapState.forest wBadCapState.forest wBadCapState wTextEditedState
  let badSerialState : HState := ⟨epoch, 2, 16, wNoopState.forest⟩
  checkExactInitialAndEmit "adv-serial-ge-nextId" badSerialState.forest badSerialState.forest badSerialState wTextEditedState
  let illegalTextChild : HState := ⟨epoch, 3, 16, .node (n0, .text "bad") (.node (n1, .text "kid") .nil .nil) .nil⟩
  let illegalTextNew : HState := ⟨epoch, 3, 16, .node (n0, .text "bad2") (.node (n1, .text "kid") .nil .nil) .nil⟩
  checkExactInitialAndEmit "adv-illegal-text-child" illegalTextChild.forest illegalTextChild.forest illegalTextChild illegalTextNew

  -- 4c. Broken KeptClosed, mountKey/kind mismatch, non-contiguous fresh serials, allocation exhaustion
  checkExactInitialAndEmit "adv-broken-keptClosed" wNoopState.forest wNoopState.forest wNoopState wBrokenKeptClosedNew
  checkExactInitialAndEmit "adv-kind-mismatch" wNoopState.forest wNoopState.forest wNoopState wKindMismatchNew
  let nonContigNew : HState := mkContainerState n0 [(n1, .text "a"), (n2, inputProps "v"), (n5, .text "gap")] 6 16
  checkExactInitialAndEmit "adv-non-contiguous-fresh" wNoopState.forest wNoopState.forest wNoopState nonContigNew
  checkExactInitialAndEmit "adv-alloc-exhausted" wTightOld.forest wTightOld.forest wTightOld wTightNew

  -- 4d. `setOps.length > 4` guard refusals, combined `rem + fresh + >4`, capacity exhaustion, and placeFast separation
  checkExactInitialAndEmit "gt4-keptKindsOk-false" wGt4KindOld.forest wGt4KindOld.forest wGt4KindOld wGt4KindNew
  checkExactInitialAndEmit "gt4-keptClosed-false" wGt4ClosedOld.forest wGt4ClosedOld.forest wGt4ClosedOld wGt4ClosedNew
  checkExactInitialAndEmit "gt4-newNoDup-false" wGt4ClosedOld.forest wGt4ClosedOld.forest wGt4ClosedOld wGt4NewDupNew
  checkExactInitialAndEmit "gt4-combined-rem-fresh-setOps" wGt4CombSem wGt4CombPhys wGt4CombOld wGt4CombNew
  checkExactInitialAndEmit "gt4-combined-alloc-exhausted" wGt4CombSem wGt4CombPhys wGt4CombTightOld wGt4CombTightNew
  checkExactInitialAndEmit "gt4-sep-placeFast-vs-emitReference" wGt4ClosedOld.forest wGt4ClosedOld.forest wGt4ClosedOld wSepReorderNew
  check "gt4-sep-placeFast-differs-from-emitReference"
    (!exceptOpsEq
      (Complete.emit wGt4ClosedOld.forest wGt4ClosedOld.forest wGt4ClosedOld wSepReorderNew)
      (Complete.emitReference wGt4ClosedOld.forest wGt4ClosedOld.forest wGt4ClosedOld wSepReorderNew))

  -- 5. Direct tail-recursive helper parity against reference specs (flat n=500, deep depth=200, 3-level branching)
  let checkHelperParity (label : String) (oldF newF : HostForest)
      (tailLeaves : List (NodeId × Host.Props)) : IO Unit := do
    let newIdx := indexForest newF
    check s!"{label}: updatePropsIndexed == ref"
      (forestEq (updatePropsIndexed newIdx oldF) (updatePropsIndexedRef newIdx oldF))
    let (tf, tok) := trimCheckedIndexed newIdx oldF
    let (rf, rok) := trimCheckedIndexedRef newIdx oldF
    check s!"{label}: trimCheckedIndexed.1 == ref.1" (forestEq tf rf)
    check s!"{label}: trimCheckedIndexed.2 == ref.2" (tok == rok)
    check s!"{label}: allAbsentIndexed == ref"
      (allAbsentIndexed newIdx oldF == allAbsentIndexedRef newIdx oldF)
    let leafF := ofLeafList tailLeaves
    check s!"{label}: ofLeafList == buildSiblings" (forestEq leafF (buildSiblings tailLeaves))
    check s!"{label}: concatSiblings == ref"
      (forestEq (concatSiblings oldF leafF) (concatSiblingsRef oldF leafF))
  -- 5a. Flat n=500 with 10% edits + 10% removals + fresh leaves
  let flatOldList := (List.range 500).map fun i => (mkNodeId (i + 1), itemProps (i + 1))
  let flatOldF : HostForest := .node (n0, containerProps) (ofLeafList flatOldList) .nil
  let flatNewList := ((List.range 450).map fun i =>
    let k := i + 1
    (mkNodeId k, if k % 10 == 0 then editedTextProps k else itemProps k))
  let flatNewF : HostForest := .node (n0, containerProps) (ofLeafList flatNewList) .nil
  let flatFresh := (List.range 20).map fun i => (mkNodeId (600 + i), itemProps (600 + i))
  checkHelperParity "tailrec-flat-500" flatOldF flatNewF flatFresh
  -- 5b. Deep chain depth=200 (kept + broken-KeptClosed)
  let mkDeep (depth : Nat) (leafTxt : String) : HostForest :=
    (List.range depth).foldl
      (fun acc i => .node (mkNodeId (depth - 1 - i), containerProps) acc .nil)
      (.node (mkNodeId depth, .text leafTxt) .nil .nil)
  let deepOld := mkDeep 200 "deep-old"
  let deepNew := mkDeep 200 "deep-new"
  let deepBroken : HostForest := .node (mkNodeId 200, .text "orphan") .nil .nil
  checkHelperParity "tailrec-deep-200" deepOld deepNew [(mkNodeId 300, .text "f300")]
  checkHelperParity "tailrec-deep-200-broken" deepOld deepBroken [(mkNodeId 301, .text "f301")]
  -- 5c. 3-level branching forest (4 x 4 x 4 = 64 leaves + 20 containers)
  let buildBranch3 (editAll : Bool) (dropMid : Bool) : HostForest :=
    let gList := (List.range 4).map fun g =>
      let gid := mkNodeId (1 + g)
      let subList := (List.range 4).filterMap fun s =>
        if dropMid && s == 2 then none
        else
          let sid := mkNodeId (10 + g * 4 + s)
          let leaves := (List.range 4).map fun l =>
            let lid := mkNodeId (100 + g * 16 + s * 4 + l)
            (lid, if editAll then editedTextProps (g * 16 + s * 4 + l) else itemProps (g * 16 + s * 4 + l))
          some (sid, ofLeafList leaves)
      let subForest := subList.reverse.foldl (fun acc (sid, lf) => .node (sid, containerProps) lf acc) .nil
      (gid, subForest)
    gList.reverse.foldl (fun acc (gid, sf) => .node (gid, containerProps) sf acc) .nil
  let brOld := buildBranch3 false false
  let brNew := buildBranch3 true true
  checkHelperParity "tailrec-branch-3level" brOld brNew [(mkNodeId 500, .text "br500"), (mkNodeId 501, .text "br501")]
  -- 5d. Direct allAbsentIndexed == true parity on disjoint deep & branching forests (never short-circuiting at node 0)
  let disjointDeepIdx := indexForest (.node (mkNodeId 9000, .text "disjoint-deep") .nil .nil)
  check "tailrec-deep-200-allAbsent-true == ref"
    (allAbsentIndexed disjointDeepIdx deepOld == allAbsentIndexedRef disjointDeepIdx deepOld)
  check "tailrec-deep-200-allAbsent-true == true"
    (allAbsentIndexed disjointDeepIdx deepOld == true)
  let disjointBranchIdx := indexForest (.node (mkNodeId 9001, .text "disjoint-branch") .nil .nil)
  check "tailrec-branch-3level-allAbsent-true == ref"
    (allAbsentIndexed disjointBranchIdx brOld == allAbsentIndexedRef disjointBranchIdx brOld)
  check "tailrec-branch-3level-allAbsent-true == true"
    (allAbsentIndexed disjointBranchIdx brOld == true)
  -- 5e. Deep (depth=20) and 3x3x3 branching >4-edit end-to-end Complete.emit parity against emitReference
  let mkDeepEditForest (depth : Nat) (editEven : Bool) (leafTxt : String) : HostForest :=
    (List.range depth).foldl
      (fun acc i =>
        let nid := depth - 1 - i
        let p :=
          if editEven && nid % 2 == 0 then
            .element { enabled := false }
          else
            containerProps
        .node (mkNodeId nid, p) acc .nil)
      (.node (mkNodeId depth, .text leafTxt) .nil .nil)
  let deepGt4Old : HState := ⟨epoch, 25, 64, mkDeepEditForest 20 false "leaf-old"⟩
  let deepGt4New : HState := ⟨epoch, 25, 64, mkDeepEditForest 20 true "leaf-new"⟩
  checkExactInitialAndEmit "tailrec-deep-20-gt4-edits" deepGt4Old.forest deepGt4Old.forest deepGt4Old deepGt4New
  let buildBranch3x3x3 (editAll : Bool) (dropMid : Bool) (extraFresh : Bool) : HostForest :=
    let gList := (List.range 3).map fun g =>
      let gid := mkNodeId (1 + g)
      let subList := (List.range 3).filterMap fun s =>
        if dropMid && s == 1 then none
        else
          let sid := mkNodeId (10 + g * 3 + s)
          let leaves := (List.range 3).map fun l =>
            let lid := mkNodeId (100 + g * 9 + s * 3 + l)
            (lid, if editAll then editedTextProps (g * 9 + s * 3 + l) else itemProps (g * 9 + s * 3 + l))
          some (sid, ofLeafList leaves)
      let subForest := subList.reverse.foldl (fun acc (sid, lf) => .node (sid, containerProps) lf acc) .nil
      (gid, subForest)
    let base := gList.reverse.foldl (fun acc (gid, sf) => .node (gid, containerProps) sf acc) .nil
    if extraFresh then
      concatSiblings base (ofLeafList [(mkNodeId 200, .text "fresh200"), (mkNodeId 201, .text "fresh201")])
    else
      base
  let brGt4Old : HState := ⟨epoch, 200, 300, buildBranch3x3x3 false false false⟩
  let brGt4New : HState := ⟨epoch, 202, 300, buildBranch3x3x3 true true true⟩
  checkExactInitialAndEmit "tailrec-branch-3x3x3-gt4-mixed" brGt4Old.forest brGt4Old.forest brGt4Old brGt4New

  IO.println "FAST_INITIAL_REGRESSION_OK (4!=24x3, 5!=120, thresholds, adversarial, gt4-guards+combined, tailrec-helpers+deep-branch-gt4 all exact)"

/-! ### Bounded Native Benchmark Harness -/

private def mkTextItems (n : Nat) (offset : Nat := 1) : Array (NodeId × Host.Props) :=
  (Array.range n).map fun i => (mkNodeId (i + offset), itemProps (i + offset))

private def mkInputItems (n : Nat) (offset : Nat := 1) (prefixStr : String := "v") (enabled : Bool := true) :
    Array (NodeId × Host.Props) :=
  (Array.range n).map fun i => (mkNodeId (i + offset), inputProps s!"{prefixStr}-{i + offset}" enabled)

private def rotateHeadToTail (arr : Array α) : Array α :=
  if h : 1 < arr.size then
    (arr.extract 1 arr.size).push (arr[0]'(Nat.lt_trans Nat.zero_lt_one h))
  else arr

private def lcgPerm (arr : Array α) (seed : UInt64) : Array α := Id.run do
  let mut a := arr
  let mut s := seed
  let n := a.size
  for i in [0:n] do
    s := s * 6364136223846793005 + 1442695040888963407
    let rem := n - i
    let j := i + ((s >>> 33).toNat % rem)
    if h1 : i < a.size then
      if h2 : j < a.size then
        let tmp := a[i]
        a := a.set i a[j]
        if h2' : j < a.size then
          a := a.set j tmp
  return a

private def timeNs (act : Unit → α) : IO (Nat × α) := do
  let t0 ← IO.monoNanosNow
  let r := act ()
  let t1 ← IO.monoNanosNow
  return (t1 - t0, r)

private def sortNat (xs : Array Nat) : Array Nat :=
  xs.qsort (· < ·)

private def statsStr (samplesNs : Array Nat) : String :=
  if samplesNs.isEmpty then "n=0"
  else
    let s := sortNat samplesNs
    let n := s.size
    let minUs := s[0]! / 1000
    let medUs := s[n / 2]! / 1000
    let maxUs := s[n - 1]! / 1000
    let p95Str :=
      if n ≥ 20 then
        let idx := (n * 95 + 99) / 100 - 1
        let clamped := if idx < n then idx else n - 1
        toString (s[clamped]! / 1000)
      else "n/a"
    s!"n={n},min={minUs},med={medUs},p95={p95Str},max={maxUs}"

private def rawUsStr (samplesNs : Array Nat) : String :=
  String.intercalate "," (samplesNs.toList.map fun ns => toString (ns / 1000))

private def benchCase (label : String) (warmup samples : Nat)
    (semantic physical : HostForest) (old new : HState) : IO Unit := do
  -- Warmup
  for _ in [0:warmup] do
    let _ := Complete.initialFast semantic physical old.forest new.forest
    let _ := Complete.emitFastCore semantic physical old new
    let _ := Complete.emit semantic physical old new
  let mut initNs : Array Nat := #[]
  let mut coreNs : Array Nat := #[]
  let mut runBatchNs : Array Nat := #[]
  let mut placeNs : Array Nat := #[]
  let mut fullNs : Array Nat := #[]
  let mut opSummary := ""
  for i in [0:samples] do
    let (ti, initOps) ← timeNs fun () => Complete.initialFast semantic physical old.forest new.forest
    let (tc, (_, baseRes)) ← timeNs fun () => Complete.emitFastCore semantic physical old new
    let (tr, _) ← timeNs fun () => runBatch old initOps
    let (tp, pStatus) ← match baseRes with
      | .error e => pure (0, s!"ERR({repr e})")
      | .ok base => do
        let (dt, pr) ← timeNs fun () => placeFast base new
        match pr with
        | .ok (_, pops) => pure (dt, toString pops.length)
        | .error e => pure (dt, s!"PERR({repr e})")
    let (tf, fullRes) ← timeNs fun () => Complete.emit semantic physical old new
    initNs := initNs.push ti
    coreNs := coreNs.push tc
    runBatchNs := runBatchNs.push tr
    placeNs := placeNs.push tp
    fullNs := fullNs.push tf
    if i == 0 then
      let fStatus := match fullRes with
        | .ok ops => s!"ok({ops.length})"
        | .error e => s!"err({repr e})"
      opSummary := s!"initOps={initOps.length},place={pStatus},full={fStatus}"
  IO.println s!"BENCH_OPT {label} | {opSummary} | init_us({statsStr initNs}) | core_us({statsStr coreNs}) | runBatch_us({statsStr runBatchNs}) | place_us({statsStr placeNs}) | full_us({statsStr fullNs})"
  IO.println s!"RAW_OPT_FULL_US {label} | {rawUsStr fullNs}"

private def buildNestedReparentWorkload (n : Nat) : HState × HState :=
  let numGroups := 10
  let perGroup := n / numGroups
  let baseNext := numGroups + n + 1
  let cap := n * 3 + 1000
  let oldGroups := (List.range numGroups).map fun g =>
    let pid := mkNodeId g
    let kids := (List.range perGroup).map fun j =>
      let idx := numGroups + g * perGroup + j
      (mkNodeId idx, itemProps idx)
    (pid, kids)
  let old := mkNestedState oldGroups baseNext cap
  -- Reparent first child of each group to next group, drop last child of each group, add 1 fresh child to each group, edit 1 child
  let newGroups := (List.range numGroups).map fun g =>
    let pid := mkNodeId g
    let prevG := (g + numGroups - 1) % numGroups
    let incomingIdx := numGroups + prevG * perGroup
    let incoming := (mkNodeId incomingIdx, editedTextProps incomingIdx)
    let ownKept := (List.range (if perGroup ≥ 2 then perGroup - 2 else 0)).map fun j =>
      let idx := numGroups + g * perGroup + (j + 1)
      let p := if j == 0 then editedTextProps idx else itemProps idx
      (mkNodeId idx, p)
    let freshIdx := baseNext + g
    let fresh := (mkNodeId freshIdx, itemProps freshIdx)
    (pid, incoming :: ownKept ++ [fresh])
  let new := mkNestedState newGroups (baseNext + numGroups) cap
  (old, new)

private def runBench (sizes : List Nat) (warmup samples : Nat) : IO Unit := do
  let p0 := mkNodeId 0
  for n in sizes do
    let items := mkTextItems n 1
    let old := mkContainerState p0 items.toList (n + 1) (n * 2 + 1000)
    -- 1. noop
    benchCase s!"n={n} noop" warmup samples old.forest old.forest old old
    -- 2. text-edit-1
    let itemsE1 := items.set! (n / 2) (mkNodeId (n / 2 + 1), editedTextProps (n / 2 + 1))
    let newE1 := mkContainerState p0 itemsE1.toList (n + 1) (n * 2 + 1000)
    benchCase s!"n={n} text-edit-1" warmup samples old.forest old.forest old newE1
    -- 3. text-edit-10pct
    let itemsE10 := items.mapIdx fun i (id, p) =>
      if i % 10 == 0 then (id, editedTextProps (i + 1)) else (id, p)
    let newE10 := mkContainerState p0 itemsE10.toList (n + 1) (n * 2 + 1000)
    benchCase s!"n={n} text-edit-10pct" warmup samples old.forest old.forest old newE10
    -- 4. text-edit-100pct
    let itemsEAll := items.mapIdx fun i (id, _) => (id, editedTextProps (i + 1))
    let newEAll := mkContainerState p0 itemsEAll.toList (n + 1) (n * 2 + 1000)
    benchCase s!"n={n} text-edit-100pct" warmup samples old.forest old.forest old newEAll
    -- 5. input-edit-10pct (input value + enabled edits, sem = phys = old)
    let inOldItems := mkInputItems n 1 "committed" true
    let inOld := mkContainerState p0 inOldItems.toList (n + 1) (n * 2 + 1000)
    let inEditedItems := inOldItems.mapIdx fun i (id, p) =>
      if i % 10 == 0 then (id, inputProps s!"edited-{i + 1}" false) else (id, p)
    let inEdited := mkContainerState p0 inEditedItems.toList (n + 1) (n * 2 + 1000)
    benchCase s!"n={n} input-edit-10pct" warmup samples inOld.forest inOld.forest inOld inEdited
    -- 6. input-phys-diff-same-old-10pct (old == new == semantic, physical differs on 10% inputs)
    let inPhysItems := inOldItems.mapIdx fun i (id, p) =>
      if i % 10 == 0 then (id, inputProps s!"phys-{i + 1}" true) else (id, p)
    let inPhys := (mkContainerState p0 inPhysItems.toList (n + 1) (n * 2 + 1000)).forest
    benchCase s!"n={n} input-phys-diff-same-old-10pct" warmup samples inOld.forest inPhys inOld inOld
    -- 7. input-4way-diff-10pct (semantic, physical, old, new all distinct)
    let inSemItems := inOldItems.mapIdx fun i (id, p) =>
      if i % 10 == 0 then (id, inputProps s!"semantic-{i + 1}" true) else (id, p)
    let inSem := (mkContainerState p0 inSemItems.toList (n + 1) (n * 2 + 1000)).forest
    let inNew4Items := inOldItems.mapIdx fun i (id, p) =>
      if i % 10 == 0 then (id, inputProps s!"committed-{i + 1}" false) else (id, p)
    let inNew4 := mkContainerState p0 inNew4Items.toList (n + 1) (n * 2 + 1000)
    benchCase s!"n={n} input-4way-diff-10pct" warmup samples inSem inPhys inOld inNew4
    -- 8. head-to-tail
    let h2t := mkContainerState p0 (rotateHeadToTail items).toList (n + 1) (n * 2 + 1000)
    benchCase s!"n={n} head-to-tail" warmup samples old.forest old.forest old h2t
    -- 9. del+prepend-10pct
    let k := n / 10
    let kept := items.extract k n
    let fresh := mkTextItems k (n + 1)
    let delPre := mkContainerState p0 (fresh ++ kept).toList (n + 1 + k) (n * 2 + 1000)
    benchCase s!"n={n} del+prepend-10pct" warmup samples old.forest old.forest old delPre
    -- 10. nested-reparent-add-del
    let (nestOld, nestNew) := buildNestedReparentWorkload n
    benchCase s!"n={n} nested-reparent-add-del" warmup samples nestOld.forest nestOld.forest nestOld nestNew
    -- 11. reverse
    let rev := mkContainerState p0 items.reverse.toList (n + 1) (n * 2 + 1000)
    benchCase s!"n={n} reverse" warmup samples old.forest old.forest old rev
    -- 12. random-42
    let rnd := mkContainerState p0 (lcgPerm items 42).toList (n + 1) (n * 2 + 1000)
    benchCase s!"n={n} random-42" warmup samples old.forest old.forest old rnd
    -- 13. alloc-exhausted
    let oldTight := mkContainerState p0 items.toList (n + 1) (n + 1)
    let newOver := mkContainerState p0 (items.push (mkNodeId (n + 1), itemProps (n + 1))).toList (n + 2) (n + 2)
    benchCase s!"n={n} alloc-exhausted" warmup samples oldTight.forest oldTight.forest oldTight newOver

def main (args : List String) : IO Unit := do
  match args with
  | ["--bench"] => runBench [100, 500, 2000] 2 20
  | ["--bench", sizeStr] =>
    match sizeStr.toNat? with
    | some sz => runBench [sz] 2 20
    | none => throw (IO.userError s!"invalid size: {sizeStr}")
  | ["--bench", sizeStr, samplesStr] =>
    match sizeStr.toNat?, samplesStr.toNat? with
    | some sz, some smp => runBench [sz] 2 smp
    | _, _ => throw (IO.userError s!"invalid args: {args}")
  | _ => runExhaustiveAndAdversarial

end FastInitialRegression

def main (args : List String) : IO Unit := FastInitialRegression.main args

#print axioms FastInitialRegression.prior_emit_eq
#print axioms FastInitialRegression.nested_base_eq
#print axioms FastInitialRegression.nested_place_eq
#print axioms FastInitialRegression.nested_emit_eq
#print axioms FastInitialRegression.comb_base_eq
#print axioms FastInitialRegression.comb_place_eq
#print axioms FastInitialRegression.comb_emit_eq
#print axioms FastInitialRegression.sep_base_eq
#print axioms FastInitialRegression.sep_place_eq
#print axioms FastInitialRegression.sep_emit_eq
#print axioms FastInitialRegression.sep_reference_place_eq
#print axioms FastInitialRegression.sep_reference_emit_eq
