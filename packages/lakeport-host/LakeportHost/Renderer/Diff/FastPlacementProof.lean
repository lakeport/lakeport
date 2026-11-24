import LakeportHost.Renderer.CompleteDiff

namespace Lakeport.Host.Renderer.FastPlacementProof
open Lakeport Lakeport.Host Lakeport.Host.Renderer

/-! ### Core Soundness, Admission, Fallback, and Observational Refinement Contracts

Note on proof boundary:
- `planPlacement` is an untrusted pure Lean indexed/LIS planner (not itself proved
  optimal or universally sound).
- `validatePlacement`, `placeWithFallbackWith`, `placeFast`, `Renderer.emit`,
  `Complete.emit`, and `emitPresented` ARE kernel-proved below over their actual
  executed definitions: no bad batch from any planner can be admitted, every
  rejected batch falls back to the proved Lean reference `placeReference`, and
  every `Compatible` transition refines the reference emitter observationally.
-/

theorem no_bad_batch_admitted (base target done : HState) (cand : List Host.Op)
    (htargetValid : HValid target) (hinv : PlacementInvariant base target)
    (hadmit : validatePlacement base target cand = some done) :
    (∀ op ∈ cand, IsPlace op) ∧
    runBatch base cand = .ok done ∧
    skeletonEq done.forest target.forest = true ∧
    done = target := by
  obtain ⟨hplaces, hrun, hskel⟩ := validatePlacement_sound base target done cand hadmit
  have heq := validatePlacement_eq_target base target done cand
    hinv.1 htargetValid hinv.2.1 hinv.2.2.1 hinv.2.2.2.1 hinv.2.2.2.2.2.1 hadmit
  exact ⟨hplaces, hrun, hskel, heq⟩

theorem placeWithFallbackWith_adversarial_safe
    (planner : HState → HState → List Host.Op) (base target : HState)
    (htargetValid : HValid target) (hinv : PlacementInvariant base target) :
    (∃ ops, placeWithFallbackWith planner base target = .ok (target, ops) ∧
      runBatch base ops = .ok target ∧ (∀ op ∈ ops, IsPlace op)) ∧
    (validatePlacement base target (planner base target) = none →
      placeWithFallbackWith planner base target = placeReference base target) :=
  ⟨placeWithFallbackWith_success planner base target htargetValid hinv,
   placeWithFallbackWith_reject_eq_reference planner base target⟩

/-- Reference `emitPresented` using `Complete.emitReference`. -/
def emitPresentedReference (oldAllocation newAllocation : Allocation)
    (old new : Mounted E F) (staged : List TextRecord) : Except HostErr (List Op) :=
  Complete.emitReference (eraseMounted old) (eraseMounted (effectiveNew staged new))
    (hostState oldAllocation (observedOld staged old))
    (hostState newAllocation (committedNew staged new))

/-- Observational refinement on the actual production `emitPresented` entrypoint. -/
theorem emitPresented_refines_reference (oldAllocation newAllocation : Allocation)
    (old new : Mounted E F) (staged : List TextRecord)
    (hNew : ValidMounted newAllocation new)
    (hc : Compatible (hostState oldAllocation (observedOld staged old))
      (hostState newAllocation (effectiveNew staged new))) :
    ∃ optOps refOps,
      emitPresented oldAllocation newAllocation old new staged = .ok optOps ∧
      emitPresentedReference oldAllocation newAllocation old new staged = .ok refOps ∧
      runBatch (hostState oldAllocation (observedOld staged old)) optOps =
        .ok (hostState newAllocation (committedNew staged new)) ∧
      runBatch (hostState oldAllocation (observedOld staged old)) refOps =
        .ok (hostState newAllocation (committedNew staged new)) ∧
      optOps.flatMap physicalWrites = refOps.flatMap physicalWrites ∧
      optOps.flatMap physicalInitializations = refOps.flatMap physicalInitializations :=
  Complete.emit_refines_reference _ _ _ _
    (compatible_committed oldAllocation newAllocation old new staged hNew hc)

/-! ### Kernel-Checked Productive & Rejection Witnesses over Actual Executed Functions -/

section Witnesses

private def ep : Lakeport.Epoch := ⟨1, 0, 0⟩
private def w0 : HState := ⟨ep, 0, 16, .nil⟩
private def n0 : NodeId := (w0.nextNodeId).get (by decide)
private def w1 : HState := (runOp w0 (.create n0 (.element {}))).toOption.getD w0
private def n1 : NodeId := (w1.nextNodeId).get (by decide)
private def w2 : HState := (runOp w1 (.create n1 (.text "a"))).toOption.getD w1
private def n2 : NodeId := (w2.nextNodeId).get (by decide)
private def w3 : HState := (runOp w2 (.create n2 (.text "b"))).toOption.getD w2
private def n3 : NodeId := (w3.nextNodeId).get (by decide)
private def w4 : HState := (runOp w3 (.create n3 (.text "c"))).toOption.getD w3
private def n4 : NodeId := (w4.nextNodeId).get (by decide)
private def w5 : HState := (runOp w4 (.create n4 (.text "d"))).toOption.getD w4

/-- Container `n0` with 4 children `[n1, n2, n3, n4]`. -/
private def s4 : HState :=
  (runBatch w5
    [.place n1 (some n0) 0, .place n2 (some n0) 1,
     .place n3 (some n0) 2, .place n4 (some n0) 3]).toOption.getD w5

/-- Head-to-tail rotation: `[n1, n2, n3, n4] → [n2, n3, n4, n1]`. -/
private def s4HeadToTail : HState :=
  (runOp s4 (.place n1 (some n0) 3)).toOption.getD s4

/-- Tail-to-head rotation: `[n1, n2, n3, n4] → [n4, n1, n2, n3]`. -/
private def s4TailToHead : HState :=
  (runOp s4 (.place n4 (some n0) 0)).toOption.getD s4

/-- 4 root siblings `[n1, n2, n3, n4]` under root (`none`) with container `n0` removed. -/
private def r4 : HState :=
  (runOp w5 (.remove n0)).toOption.getD w5

/-- Root head-to-tail rotation: `[n1, n2, n3, n4] → [n2, n3, n4, n1]`. -/
private def r4HeadToTail : HState :=
  (runOp r4 (.place n1 none 3)).toOption.getD r4

/-- Two containers `n0` and `c1` for cross-parent reparenting witness. -/
private def p0 : HState := ⟨ep, 0, 16, .nil⟩
private def c0 : NodeId := (p0.nextNodeId).get (by decide)
private def p1 : HState := (runOp p0 (.create c0 (.element {}))).toOption.getD p0
private def c1 : NodeId := (p1.nextNodeId).get (by decide)
private def p2 : HState := (runOp p1 (.create c1 (.element {}))).toOption.getD p1
private def k0 : NodeId := (p2.nextNodeId).get (by decide)
private def p3 : HState := (runOp p2 (.create k0 (.text "x"))).toOption.getD p2
private def reparentBefore : HState :=
  (runOp p3 (.place k0 (some c0) 0)).toOption.getD p3
private def reparentAfter : HState :=
  (runOp reparentBefore (.place k0 (some c1) 0)).toOption.getD reparentBefore

private def s4Concrete : HState :=
  ⟨ep, 5, 16, .node (n0, .element {})
    (.node (n1, .text "a") .nil
      (.node (n2, .text "b") .nil
        (.node (n3, .text "c") .nil
          (.node (n4, .text "d") .nil .nil)))) .nil⟩

private theorem s4_normalize : s4 = s4Concrete := by
  dsimp only [s4, s4Concrete, w5, w4, w3, w2, w1, w0, n4, n3, n2, n1, n0, ep]
  simp only [runBatch, runOp, HostForest.detach_eq_ref]
  rfl


private def witnessLeafs (xs : List (NodeId × Host.Props)) : HostForest :=
  xs.foldr (fun a rest => .node a .nil rest) .nil

private def s4HeadConcrete : HState :=
  { s4Concrete with
    forest := .node (n0, .element {})
      (witnessLeafs [(n2, .text "b"), (n3, .text "c"), (n4, .text "d"), (n1, .text "a")]) .nil }
private theorem s4HeadToTail_normalize : s4HeadToTail = s4HeadConcrete := by
  dsimp only [s4HeadToTail]
  rw [s4_normalize]
  simp only [runOp, HostForest.detach_eq_ref]
  rfl

private def s4TailConcrete : HState :=
  { s4Concrete with
    forest := .node (n0, .element {})
      (witnessLeafs [(n4, .text "d"), (n1, .text "a"), (n2, .text "b"), (n3, .text "c")]) .nil }
private theorem s4TailToHead_normalize : s4TailToHead = s4TailConcrete := by
  dsimp only [s4TailToHead]
  rw [s4_normalize]
  simp only [runOp, HostForest.detach_eq_ref]
  rfl

private def r4HeadConcrete : HState :=
  ⟨ep, 5, 16, witnessLeafs [(n2, .text "b"), (n3, .text "c"), (n4, .text "d"), (n1, .text "a")]⟩
private theorem r4HeadToTail_normalize : r4HeadToTail = r4HeadConcrete := by
  dsimp only [r4HeadToTail]
  simp only [runOp, HostForest.detach_eq_ref]
  rfl

private def reparentBeforeConcrete : HState :=
  ⟨ep, 3, 16, .node (c0, .element {}) (.node (k0, .text "x") .nil .nil)
    (.node (c1, .element {}) .nil .nil)⟩
private theorem reparentBefore_normalize : reparentBefore = reparentBeforeConcrete := by
  dsimp only [reparentBefore]
  simp only [runOp, HostForest.detach_eq_ref]
  rfl

private def reparentAfterConcrete : HState :=
  ⟨ep, 3, 16, .node (c0, .element {}) .nil
    (.node (c1, .element {}) (.node (k0, .text "x") .nil .nil) .nil)⟩
private theorem reparentAfter_normalize : reparentAfter = reparentAfterConcrete := by
  dsimp only [reparentAfter]
  rw [reparentBefore_normalize]
  simp only [runOp, HostForest.detach_eq_ref]
  rfl

private theorem r4_normalize :
    r4 = ⟨ep, 5, 16, witnessLeafs [(n1, .text "a"), (n2, .text "b"), (n3, .text "c"), (n4, .text "d")]⟩ := rfl

private theorem head_fast_normalize :
    placeFast s4 s4HeadToTail = .ok (s4HeadToTail, [.place n1 (some n0) 3]) := by
  simp only [s4_normalize, s4HeadToTail_normalize]
  unfold placeFast placeWithFallbackWith
  have hp : planPlacement s4Concrete s4HeadConcrete = [.place n1 (some n0) 3] := by decide
  rw [hp]
  simp only [validatePlacement, runBatch, runOp, HostForest.detach_eq_ref]
  rfl

private theorem head_reference_normalize :
    placeReference s4 s4HeadToTail =
      .ok (s4HeadToTail, [.place n2 (some n0) 0, .place n3 (some n0) 1, .place n4 (some n0) 2]) := by
  simp only [s4_normalize, s4HeadToTail_normalize]
  dsimp only [s4Concrete, s4HeadConcrete, s4TailConcrete, r4HeadConcrete, witnessLeafs]
  simp only [placeReference, List.foldr, HostForest.rootIds, fixChildren, fixList, runOp, HostForest.detach_eq_ref]
  rfl

private theorem tail_reference_normalize :
    placeReference s4 s4TailToHead = .ok (s4TailToHead, [.place n4 (some n0) 0]) := by
  simp only [s4_normalize, s4TailToHead_normalize]
  dsimp only [s4Concrete, s4HeadConcrete, s4TailConcrete, r4HeadConcrete, witnessLeafs]
  simp only [placeReference, List.foldr, HostForest.rootIds, fixChildren, fixList, runOp, HostForest.detach_eq_ref]
  rfl

private theorem root_head_reference_normalize :
    placeReference r4 r4HeadToTail =
      .ok (r4HeadToTail, [.place n2 none 0, .place n3 none 1, .place n4 none 2]) := by
  simp only [r4_normalize, r4HeadToTail_normalize]
  dsimp only [s4Concrete, s4HeadConcrete, s4TailConcrete, r4HeadConcrete, witnessLeafs]
  simp only [placeReference, List.foldr, HostForest.rootIds, fixChildren, fixList, runOp, HostForest.detach_eq_ref]
  rfl

-- 1. Productive no-op witness: planner emits [], validator admits it.
theorem witness_noop_plan :
    planPlacement s4 s4 = [] := by
  simp only [s4_normalize]
  first
  | decide
  | simp only [validatePlacement, runBatch, runOp, HostForest.detach_eq_ref]; decide

theorem witness_noop_validated :
    (validatePlacement s4 s4 (planPlacement s4 s4)).isSome = true := by
  rw [witness_noop_plan]
  simp only [s4_normalize]
  first
  | decide
  | simp only [validatePlacement, runBatch, runOp, HostForest.detach_eq_ref]; decide

theorem witness_noop_complete_emit :
    (Complete.emit s4.forest s4.forest s4 s4).toOption = some [] := by
  simp only [s4_normalize]
  first
  | decide
  | simp only [validatePlacement, runBatch, runOp, HostForest.detach_eq_ref]; decide

-- 2. Productive head-to-tail rotation witness:
--    Optimized emits 1 op (admitted by validator); reference emits 3 ops.
theorem witness_headToTail_plan :
    planPlacement s4 s4HeadToTail = [.place n1 (some n0) 3] := by
  simp only [s4_normalize, s4HeadToTail_normalize]
  first
  | decide
  | simp only [validatePlacement, runBatch, runOp, HostForest.detach_eq_ref]; decide

theorem witness_headToTail_validated :
    (validatePlacement s4 s4HeadToTail (planPlacement s4 s4HeadToTail)).isSome = true := by
  rw [witness_headToTail_plan]
  simp only [s4_normalize, s4HeadToTail_normalize]
  first
  | decide
  | simp only [validatePlacement, runBatch, runOp, HostForest.detach_eq_ref]; decide

theorem witness_headToTail_renderer_emit :
    (Renderer.emit s4 s4HeadToTail).toOption = some [.place n1 (some n0) 3] := by
  unfold Renderer.emit
  have hi : removeAbsent s4.forest s4HeadToTail.forest ++
      createFresh s4.forest s4HeadToTail.forest ++ setKept s4.forest s4HeadToTail.forest = [] := by
    simp only [s4_normalize, s4HeadToTail_normalize]
    decide
  rw [hi]
  dsimp only [runBatch, bind, Except.bind]
  rw [head_fast_normalize]
  rfl

theorem witness_headToTail_complete_emit :
    (Complete.emit s4.forest s4.forest s4 s4HeadToTail).toOption =
      some [.place n1 (some n0) 3] := by
  rw [Complete.emit_eq_unoptimized]
  have hi : removeAbsent s4.forest s4HeadToTail.forest ++
      createFresh s4.forest s4HeadToTail.forest ++ Complete.setKept s4.forest s4.forest s4.forest s4HeadToTail.forest = [] := by
    simp only [s4_normalize, s4HeadToTail_normalize]
    decide
  rw [hi]
  dsimp only [runBatch, bind, Except.bind]
  rw [head_fast_normalize]
  rfl

theorem witness_headToTail_reference_nonminimal :
    (Complete.emitReference s4.forest s4.forest s4 s4HeadToTail).toOption =
      some [.place n2 (some n0) 0, .place n3 (some n0) 1, .place n4 (some n0) 2] := by
  unfold Complete.emitReference
  have hi : removeAbsent s4.forest s4HeadToTail.forest ++
      createFresh s4.forest s4HeadToTail.forest ++ Complete.setKept s4.forest s4.forest s4.forest s4HeadToTail.forest = [] := by
    simp only [s4_normalize, s4HeadToTail_normalize]
    decide
  rw [hi]
  dsimp only [runBatch, bind, Except.bind]
  rw [head_reference_normalize]
  rfl

-- 3. Tail-to-head counterexample witness:
--    Both optimized AND reference emit 1 op (refuting research claim of O(N) on tail-to-head).
theorem witness_tailToHead_plan :
    planPlacement s4 s4TailToHead = [.place n4 (some n0) 0] := by
  simp only [s4_normalize, s4TailToHead_normalize]
  first
  | decide
  | simp only [validatePlacement, runBatch, runOp, HostForest.detach_eq_ref]; decide

theorem witness_tailToHead_validated :
    (validatePlacement s4 s4TailToHead (planPlacement s4 s4TailToHead)).isSome = true := by
  rw [witness_tailToHead_plan]
  simp only [s4_normalize, s4TailToHead_normalize]
  first
  | decide
  | simp only [validatePlacement, runBatch, runOp, HostForest.detach_eq_ref]; decide

theorem witness_tailToHead_reference_is_one :
    (Complete.emitReference s4.forest s4.forest s4 s4TailToHead).toOption =
      some [.place n4 (some n0) 0] := by
  unfold Complete.emitReference
  have hi : removeAbsent s4.forest s4TailToHead.forest ++
      createFresh s4.forest s4TailToHead.forest ++ Complete.setKept s4.forest s4.forest s4.forest s4TailToHead.forest = [] := by
    simp only [s4_normalize, s4TailToHead_normalize]
    decide
  rw [hi]
  dsimp only [runBatch, bind, Except.bind]
  rw [tail_reference_normalize]
  rfl

-- 4. Root permutation productive witness (1 op vs 3 ops).
theorem witness_rootHeadToTail_plan :
    planPlacement r4 r4HeadToTail = [.place n1 none 3] := by
  simp only [r4HeadToTail_normalize]
  first
  | decide
  | simp only [validatePlacement, runBatch, runOp, HostForest.detach_eq_ref]; decide

theorem witness_rootHeadToTail_validated :
    (validatePlacement r4 r4HeadToTail (planPlacement r4 r4HeadToTail)).isSome = true := by
  rw [witness_rootHeadToTail_plan]
  simp only [r4HeadToTail_normalize]
  first
  | decide
  | simp only [validatePlacement, runBatch, runOp, HostForest.detach_eq_ref]; decide

theorem witness_rootHeadToTail_reference_nonminimal :
    (Renderer.emitReference r4 r4HeadToTail).toOption =
      some [.place n2 none 0, .place n3 none 1, .place n4 none 2] := by
  unfold Renderer.emitReference
  have hi : removeAbsent r4.forest r4HeadToTail.forest ++
      createFresh r4.forest r4HeadToTail.forest ++ setKept r4.forest r4HeadToTail.forest = [] := by
    simp only [r4HeadToTail_normalize]
    decide
  rw [hi]
  dsimp only [runBatch, bind, Except.bind]
  rw [root_head_reference_normalize]
  rfl

-- 5. Cross-parent reparenting productive witness.
theorem witness_reparent_plan :
    planPlacement reparentBefore reparentAfter = [.place k0 (some c1) 0] := by
  simp only [reparentBefore_normalize, reparentAfter_normalize]
  first
  | decide
  | simp only [validatePlacement, runBatch, runOp, HostForest.detach_eq_ref]; decide

theorem witness_reparent_validated :
    (validatePlacement reparentBefore reparentAfter
      (planPlacement reparentBefore reparentAfter)).isSome = true := by
  rw [witness_reparent_plan]
  simp only [reparentBefore_normalize, reparentAfter_normalize]
  first
  | decide
  | simp only [validatePlacement, runBatch, runOp, HostForest.detach_eq_ref]; decide

-- 6. Malformed/adversarial planner rejection & exact reference fallback witnesses.
private def mutantNonPlace (_ _ : HState) : List Host.Op := [.remove n1]
private def mutantSetText (_ _ : HState) : List Host.Op := [.setText n1 "injected"]
private def mutantBadIndex (_ _ : HState) : List Host.Op := [.place n1 (some n0) 99]
private def mutantTruncated (_ _ : HState) : List Host.Op := []
private def mutantCycle (_ _ : HState) : List Host.Op := [.place n0 (some n1) 0]

theorem witness_reject_nonPlace :
    validatePlacement s4 s4HeadToTail (mutantNonPlace s4 s4HeadToTail) = none := by
  simp only [s4_normalize, s4HeadToTail_normalize]
  first
  | decide
  | simp only [validatePlacement, runBatch, runOp, HostForest.detach_eq_ref]; decide

theorem witness_reject_setText :
    validatePlacement s4 s4HeadToTail (mutantSetText s4 s4HeadToTail) = none := by
  simp only [s4_normalize, s4HeadToTail_normalize]
  first
  | decide
  | simp only [validatePlacement, runBatch, runOp, HostForest.detach_eq_ref]; decide

theorem witness_reject_badIndex :
    validatePlacement s4 s4HeadToTail (mutantBadIndex s4 s4HeadToTail) = none := by
  simp only [s4_normalize, s4HeadToTail_normalize]
  dsimp only [mutantBadIndex]
  first
  | decide
  | simp only [validatePlacement, runBatch, runOp, HostForest.detach_eq_ref]; decide

theorem witness_reject_truncated :
    validatePlacement s4 s4HeadToTail (mutantTruncated s4 s4HeadToTail) = none := by
  simp only [s4_normalize, s4HeadToTail_normalize]
  first
  | decide
  | simp only [validatePlacement, runBatch, runOp, HostForest.detach_eq_ref]; decide

theorem witness_reject_cycle :
    validatePlacement s4 s4HeadToTail (mutantCycle s4 s4HeadToTail) = none := by
  simp only [s4_normalize, s4HeadToTail_normalize]
  dsimp only [mutantCycle]
  first
  | decide
  | simp only [validatePlacement, runBatch, runOp, HostForest.detach_eq_ref]; decide

theorem witness_fallback_nonPlace_eq_reference :
    placeWithFallbackWith mutantNonPlace s4 s4HeadToTail =
      placeReference s4 s4HeadToTail :=
  placeWithFallbackWith_reject_eq_reference mutantNonPlace s4 s4HeadToTail
    witness_reject_nonPlace

theorem witness_fallback_badIndex_eq_reference :
    placeWithFallbackWith mutantBadIndex s4 s4HeadToTail =
      placeReference s4 s4HeadToTail :=
  placeWithFallbackWith_reject_eq_reference mutantBadIndex s4 s4HeadToTail
    witness_reject_badIndex

#print axioms no_bad_batch_admitted
#print axioms placeWithFallbackWith_adversarial_safe
#print axioms emitPresented_refines_reference
#print axioms s4_normalize
#print axioms s4HeadToTail_normalize
#print axioms s4TailToHead_normalize
#print axioms r4HeadToTail_normalize
#print axioms reparentBefore_normalize
#print axioms reparentAfter_normalize
#print axioms r4_normalize
#print axioms head_fast_normalize
#print axioms head_reference_normalize
#print axioms tail_reference_normalize
#print axioms root_head_reference_normalize
#print axioms witness_noop_plan
#print axioms witness_noop_validated
#print axioms witness_noop_complete_emit
#print axioms witness_headToTail_plan
#print axioms witness_headToTail_validated
#print axioms witness_headToTail_renderer_emit
#print axioms witness_headToTail_complete_emit
#print axioms witness_headToTail_reference_nonminimal
#print axioms witness_tailToHead_plan
#print axioms witness_tailToHead_validated
#print axioms witness_tailToHead_reference_is_one
#print axioms witness_rootHeadToTail_plan
#print axioms witness_rootHeadToTail_validated
#print axioms witness_rootHeadToTail_reference_nonminimal
#print axioms witness_reparent_plan
#print axioms witness_reparent_validated
#print axioms witness_reject_nonPlace
#print axioms witness_reject_setText
#print axioms witness_reject_badIndex
#print axioms witness_reject_truncated
#print axioms witness_reject_cycle
#print axioms witness_fallback_nonPlace_eq_reference
#print axioms witness_fallback_badIndex_eq_reference

end Witnesses

end Lakeport.Host.Renderer.FastPlacementProof
