import LakeportHost.Renderer.Diff.FastPlacementProof
import LakeportHost.Renderer.Correctness

open Lakeport Lakeport.Host Lakeport.Host.Renderer Lakeport.Host.Renderer.FastPlacementProof ViewApi

/-! ### Axiom Audit of Actual Executed Definitions and Proofs -/

#print axioms Lakeport.Host.Renderer.skeletonEq_refl
#print axioms Lakeport.Host.Renderer.skeletonEq_rootIds
#print axioms Lakeport.Host.Renderer.skeletonEq_kidsOf
#print axioms Lakeport.Host.Renderer.skeletonEq_eq_forest
#print axioms Lakeport.Host.Renderer.runBatch_places_frame
#print axioms Lakeport.Host.Renderer.validatePlacement_sound
#print axioms Lakeport.Host.Renderer.validatePlacement_eq_target
#print axioms Lakeport.Host.Renderer.validatePlacement_rejects_nonPlace
#print axioms Lakeport.Host.Renderer.validatePlacement_rejects_runErr
#print axioms Lakeport.Host.Renderer.validatePlacement_rejects_wrongSkeleton
#print axioms Lakeport.Host.Renderer.placeReference_trace
#print axioms Lakeport.Host.Renderer.placeReference_only_places
#print axioms Lakeport.Host.Renderer.placeReference_success
#print axioms Lakeport.Host.Renderer.placeWithFallbackWith_trace
#print axioms Lakeport.Host.Renderer.placeWithFallbackWith_only_places
#print axioms Lakeport.Host.Renderer.placeWithFallbackWith_reject_eq_reference
#print axioms Lakeport.Host.Renderer.placeWithFallbackWith_success
#print axioms Lakeport.Host.Renderer.placeFast_trace
#print axioms Lakeport.Host.Renderer.placeFast_only_places
#print axioms Lakeport.Host.Renderer.placeFast_success
#print axioms Lakeport.Host.Renderer.emit_trace
#print axioms Lakeport.Host.Renderer.compatible_emit_correct
#print axioms Lakeport.Host.Renderer.emit_refines_reference
#print axioms Lakeport.Host.Renderer.emit_success_valid
#print axioms Lakeport.Host.Renderer.Complete.emit_trace
#print axioms Lakeport.Host.Renderer.Complete.compatible_emit_correct
#print axioms Lakeport.Host.Renderer.Complete.compatible_emit_actual_correct
#print axioms Lakeport.Host.Renderer.Complete.emit_success_valid
#print axioms Lakeport.Host.Renderer.Complete.emit_writes
#print axioms Lakeport.Host.Renderer.Complete.emit_initializations
#print axioms Lakeport.Host.Renderer.Complete.emit_refines_reference
#print axioms Lakeport.Host.Renderer.Complete.no_initialization_kept
#print axioms Lakeport.Host.Renderer.FastPlacementProof.no_bad_batch_admitted
#print axioms Lakeport.Host.Renderer.FastPlacementProof.placeWithFallbackWith_adversarial_safe
#print axioms Lakeport.Host.Renderer.FastPlacementProof.emitPresented_refines_reference
#print axioms Lakeport.Host.Renderer.FastPlacementProof.witness_noop_plan
#print axioms Lakeport.Host.Renderer.FastPlacementProof.witness_headToTail_plan
#print axioms Lakeport.Host.Renderer.FastPlacementProof.witness_headToTail_complete_emit
#print axioms Lakeport.Host.Renderer.FastPlacementProof.witness_headToTail_reference_nonminimal
#print axioms Lakeport.Host.Renderer.FastPlacementProof.witness_tailToHead_plan
#print axioms Lakeport.Host.Renderer.FastPlacementProof.witness_tailToHead_reference_is_one
#print axioms Lakeport.Host.Renderer.FastPlacementProof.witness_rootHeadToTail_plan
#print axioms Lakeport.Host.Renderer.FastPlacementProof.witness_reparent_plan
#print axioms Lakeport.Host.Renderer.FastPlacementProof.witness_reject_nonPlace
#print axioms Lakeport.Host.Renderer.FastPlacementProof.witness_reject_badIndex
#print axioms Lakeport.Host.Renderer.FastPlacementProof.witness_reject_truncated
#print axioms Lakeport.Host.Renderer.FastPlacementProof.witness_reject_cycle
#print axioms Lakeport.Host.Renderer.FastPlacementProof.witness_fallback_nonPlace_eq_reference

namespace FastPlacementRegression

private def epoch : Lakeport.Epoch := ⟨1, 0, 0⟩

private def mkNodeId (serial : Nat) : NodeId :=
  (Host.nextNodeId { epoch := epoch, nextId := serial, capacity := serial + 1 }).getD
    ((Host.nextNodeId { epoch := epoch, nextId := 0, capacity := 1 }).get (by decide))

private def containerProps : Host.Props := .element {}
private def itemProps (i : Nat) : Host.Props := .text s!"item-{i}"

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

private def mkItems (n : Nat) (offset : Nat := 1) : Array (NodeId × Host.Props) :=
  (Array.range n).map fun i => (mkNodeId (i + offset), itemProps (i + offset))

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

private def rotateHeadToTail (arr : Array α) : Array α :=
  if h : 1 < arr.size then
    (arr.extract 1 arr.size).push (arr[0]'(Nat.lt_trans Nat.zero_lt_one h))
  else arr

private def rotateTailToHead (arr : Array α) : Array α :=
  if h : 1 < arr.size then
    #[arr[arr.size - 1]'(Nat.sub_lt (Nat.lt_trans Nat.zero_lt_one h) Nat.zero_lt_one)] ++
      arr.extract 0 (arr.size - 1)
  else arr

private def swapMid (arr : Array α) : Array α :=
  if h : 2 ≤ arr.size then
    let i := arr.size / 2 - 1
    let j := i + 1
    if h1 : i < arr.size then
      if h2 : j < arr.size then
        let tmp := arr[i]
        let a1 := arr.set i arr[j]
        if h2' : j < a1.size then a1.set j tmp else a1
      else arr
    else arr
  else arr

private def allPerms : List α → List (List α)
  | [] => [[]]
  | x :: xs =>
      (allPerms xs).flatMap fun p =>
        let rec insertEverywhere (pre post : List α) : List (List α) :=
          match post with
          | [] => [pre ++ [x]]
          | y :: ys => (pre ++ x :: y :: ys) :: insertEverywhere (pre ++ [y]) ys
        insertEverywhere [] p

private def check (name : String) (ok : Bool) : IO Unit := do
  unless ok do throw (IO.userError s!"FAIL: {name}")

private def stateEq (a b : HState) : Bool :=
  a.epoch == b.epoch && a.nextId == b.nextId && a.capacity == b.capacity &&
  skeletonEq a.forest b.forest && a.forest.labels == b.forest.labels

private def checkEquiv (name : String) (old new : HState) (expectAdmitted : Bool := true) : IO (Nat × Nat) := do
  let .ok optOps := Complete.emit old.forest old.forest old new |
    throw (IO.userError s!"{name}: Complete.emit failed")
  let .ok refOps := Complete.emitReference old.forest old.forest old new |
    throw (IO.userError s!"{name}: Complete.emitReference failed")
  let .ok optState := runBatch old optOps |
    throw (IO.userError s!"{name}: runBatch optOps failed")
  let .ok refState := runBatch old refOps |
    throw (IO.userError s!"{name}: runBatch refOps failed")
  check s!"{name}: optState == new" (stateEq optState new)
  check s!"{name}: optState == refState" (stateEq optState refState)
  check s!"{name}: physicalWrites equal"
    (optOps.flatMap physicalWrites == refOps.flatMap physicalWrites)
  check s!"{name}: physicalInitializations equal"
    (optOps.flatMap physicalInitializations == refOps.flatMap physicalInitializations)
  let .ok rOptOps := Renderer.emit old new |
    throw (IO.userError s!"{name}: Renderer.emit failed")
  let .ok rOptState := runBatch old rOptOps |
    throw (IO.userError s!"{name}: runBatch Renderer.emit failed")
  check s!"{name}: Renderer.emit state == new" (stateEq rOptState new)
  if expectAdmitted then
    let initial := removeAbsent old.forest new.forest ++
      createFresh old.forest new.forest ++
      Complete.setKept old.forest old.forest old.forest new.forest
    let .ok base := runBatch old initial |
      throw (IO.userError s!"{name}: base failed")
    let cand := planPlacement base new
    check s!"{name}: fast planner admitted (no fallback)"
      ((validatePlacement base new cand).isSome)
  return (optOps.length, refOps.length)

private def runRegressionTests : IO Unit := do
  let p0 := mkNodeId 0
  -- 1. Empty & singleton
  let empty0 : HState := ⟨epoch, 0, 16, .nil⟩
  let _ ← checkEquiv "empty noop" empty0 empty0
  let single0 := mkContainerState p0 [] 1 16
  let _ ← checkEquiv "empty container noop" single0 single0
  let oneChild := mkContainerState p0 [(mkNodeId 1, itemProps 1)] 2 16
  let singleAfterRemove := mkContainerState p0 [] 2 16
  let _ ← checkEquiv "singleton child noop" oneChild oneChild
  let _ ← checkEquiv "insert into empty container" single0 oneChild
  let _ ← checkEquiv "remove only child" oneChild singleAfterRemove

  -- 2. Exhaustive 4! = 24 and 5! = 120 permutations under a container and at root
  for n in [4, 5] do
    let items := (mkItems n 1).toList
    let oldC := mkContainerState p0 items (n + 1) 64
    let oldR := mkRootsState items (n + 1) 64
    for perm in allPerms items do
      let newC := mkContainerState p0 perm (n + 1) 64
      let (optLen, refLen) ← checkEquiv s!"container perm n={n}" oldC newC
      check s!"container perm opt<=ref n={n}" (optLen ≤ refLen)
      let newR := mkRootsState perm (n + 1) 64
      let (optR, refR) ← checkEquiv s!"root perm n={n}" oldR newR
      check s!"root perm opt<=ref n={n}" (optR ≤ refR)
  IO.println "PASS exhaustive 4! and 5! container + root permutations (288 cases, 0 fallbacks)"

  -- 3. Head-to-tail vs tail-to-head counterexample checks
  for n in [2, 4, 16, 100] do
    let items := mkItems n 1
    let old := mkContainerState p0 items.toList (n + 1) (n + 64)
    let h2t := mkContainerState p0 (rotateHeadToTail items).toList (n + 1) (n + 64)
    let (hOpt, hRef) ← checkEquiv s!"head-to-tail n={n}" old h2t
    check s!"head-to-tail n={n} opt==1" (hOpt == 1)
    check s!"head-to-tail n={n} ref==n-1" (hRef == n - 1)
    let t2h := mkContainerState p0 (rotateTailToHead items).toList (n + 1) (n + 64)
    let (tOpt, tRef) ← checkEquiv s!"tail-to-head n={n}" old t2h
    check s!"tail-to-head n={n} opt==1" (tOpt == 1)
    check s!"tail-to-head n={n} ref==1" (tRef == 1)
  IO.println "PASS head-to-tail (opt=1 vs ref=n-1) and tail-to-head (opt=1, ref=1)"

  -- 4. Insert / delete / splice / reverse / random across multiple seeds
  for n in [10, 50, 120] do
    let items := mkItems n 1
    let old := mkContainerState p0 items.toList (n + 1) (n * 2 + 64)
    let _ ← checkEquiv s!"reverse n={n}" old (mkContainerState p0 items.reverse.toList (n + 1) (n * 2 + 64))
    for seed in [1, 7, 42, 1337, 99999] do
      let perm := lcgPerm items seed.toUInt64
      let _ ← checkEquiv s!"random n={n} seed={seed}" old (mkContainerState p0 perm.toList (n + 1) (n * 2 + 64))
    let k := n / 5
    let kept := items.extract k (n - k)
    let freshA := mkItems k (n + 1)
    let freshB := mkItems k (n + 1 + k)
    let spliced := freshA ++ kept.reverse ++ freshB
    let _ ← checkEquiv s!"del+reverse+insert n={n}" old
      (mkContainerState p0 spliced.toList (n + 1 + 2 * k) (n * 2 + 64))
  IO.println "PASS reverse, multi-seed random, and insert/delete/splice"

  -- 5. Nested multi-container trees + cross-parent reparenting + root↔child moves
  let c0 := mkNodeId 0
  let c1 := mkNodeId 1
  let c2 := mkNodeId 2
  let g0 := mkItems 6 3
  let g1 := mkItems 6 9
  let g2 := mkItems 6 15
  let nestedOld := mkNestedState [(c0, g0.toList), (c1, g1.toList), (c2, g2.toList)] 21 64
  let nestedNew := mkNestedState
    [(c2, (rotateHeadToTail g2).toList),
     (c0, (g0.extract 0 3 ++ g1.extract 0 2 ++ g0.extract 3 6).toList),
     (c1, (g1.extract 2 6).reverse.toList)] 21 64
  -- Direct placement test (reparenting across containers + container root reorder)
  let repCand := planPlacement nestedOld nestedNew
  match validatePlacement nestedOld nestedNew repCand with
  | none => throw (IO.userError "nested reparenting was not admitted")
  | some done => check "nested reparenting exact state" (stateEq done nestedNew)
  -- Move child to root and root to child
  let rChild := mkNodeId 21
  let rcOld : HState := ⟨epoch, 22, 64,
    .node (c0, containerProps) (.node (rChild, itemProps 21) .nil .nil)
      (.node (c1, containerProps) .nil .nil)⟩
  let rcNew : HState := ⟨epoch, 22, 64,
    .node (rChild, itemProps 21) .nil
      (.node (c0, containerProps) (.node (c1, containerProps) .nil .nil) .nil)⟩
  let rcCand := planPlacement rcOld rcNew
  match validatePlacement rcOld rcNew rcCand with
  | none => throw (IO.userError "root<->child reparenting was not admitted")
  | some done => check "root<->child reparenting exact state" (stateEq done rcNew)
  IO.println "PASS nested multi-container and cross-parent/root<->child reparenting"

  -- 6. Deliberate malformed planner mutants rejected & fallback preserves exact reference
  let mItems := mkItems 8 1
  let mOld := mkContainerState p0 mItems.toList 9 64
  let mNew := mkContainerState p0 (rotateHeadToTail mItems).toList 9 64
  let validPlan := planPlacement mOld mNew
  let staleId := mkNodeId 50
  let mutants : List (String × (HState → HState → List Host.Op)) := [
    ("inject remove", fun _ _ => [.remove (mkNodeId 1)]),
    ("inject create", fun _ _ => [.create (mkNodeId 9) (.text "bad")]),
    ("inject setText", fun _ _ => [.setText (mkNodeId 1) "mutated"]),
    ("inject setElement", fun _ _ => [.setElement p0 {} .preserve]),
    ("out-of-bounds index", fun _ _ => [.place (mkNodeId 1) (some p0) 999]),
    ("wrong sibling index", fun _ _ => [.place (mkNodeId 1) (some p0) 2]),
    ("truncated empty batch", fun _ _ => []),
    ("duplicate wrong move", fun _ _ => validPlan ++ [.place (mkNodeId 3) (some p0) 0]),
    ("cycle self-parent", fun _ _ => [.place p0 (some (mkNodeId 1)) 0]),
    ("stale missing id", fun _ _ => [.place staleId (some p0) 0]),
    ("wrong-kind text parent", fun _ _ => [.place (mkNodeId 2) (some (mkNodeId 1)) 0])
  ]
  let .ok (refDone, refPlaceOps) := placeReference mOld mNew |
    throw (IO.userError "mutant reference failed")
  for (mName, mutant) in mutants do
    let badCand := mutant mOld mNew
    check s!"mutant '{mName}' rejected by validatePlacement"
      ((validatePlacement mOld mNew badCand).isNone)
    let .ok (fbDone, fbOps) := placeWithFallbackWith mutant mOld mNew |
      throw (IO.userError s!"mutant '{mName}' fallback failed")
    check s!"mutant '{mName}' fallback state == target" (stateEq fbDone mNew)
    check s!"mutant '{mName}' fallback state == ref" (stateEq fbDone refDone)
    check s!"mutant '{mName}' fallback ops == ref" (fbOps == refPlaceOps)
  IO.println s!"PASS all {mutants.length} malformed planner mutants rejected with exact reference fallback"

  -- 7. Duplicate/invalid target IDs rejected without corrupting prior state
  let dupTarget : HState := ⟨epoch, 9, 64,
    .node (p0, containerProps)
      (.node (mkNodeId 1, itemProps 1) .nil (.node (mkNodeId 1, itemProps 1) .nil .nil)) .nil⟩
  check "duplicate target IDs rejected by validatePlacement"
    ((validatePlacement mOld dupTarget (planPlacement mOld dupTarget)).isNone)
  -- Atomicity on invalid op batch preserves prior state cleanly (returns error)
  check "invalid batch returns error atomically"
    ((runBatch mOld [.place (mkNodeId 1) (some p0) 0, .place staleId (some p0) 0]).toOption.isNone)
  IO.println "PASS invalid/duplicate target rejection and atomic error behavior"

private def timeNs (act : Unit → α) : IO (Nat × α) := do
  let t0 ← IO.monoNanosNow
  let r := act ()
  let t1 ← IO.monoNanosNow
  return (t1 - t0, r)

private def sortNat (arr : Array Nat) : Array Nat :=
  arr.qsort (· < ·)

private def percentile (sorted : Array Nat) (num den : Nat) : Nat :=
  if sorted.isEmpty then 0
  else
    let idx := min (sorted.size - 1) ((sorted.size - 1) * num / den)
    sorted.getD idx 0

private def formatSamples (xs : Array Nat) : String :=
  String.intercalate "," (xs.toList.map fun ns => toString (ns / 1000))

private def benchPair (label : String) (old new : HState) (iters : Nat) : IO Unit := do
  let initial := removeAbsent old.forest new.forest ++
    createFresh old.forest new.forest ++
    Complete.setKept old.forest old.forest old.forest new.forest
  let .ok base := runBatch old initial |
    throw (IO.userError s!"bench {label}: base failed")
  -- Verify equivalence + zero fallbacks before timing (also serves as 1 warmup pass)
  let cand := planPlacement base new
  let admitted := (validatePlacement base new cand).isSome
  let .ok (optDone, optPlaceOps) := placeFast base new |
    throw (IO.userError s!"bench {label}: placeFast failed")
  let .ok (refDone, refPlaceOps) := placeReference base new |
    throw (IO.userError s!"bench {label}: placeReference failed")
  unless stateEq optDone refDone do
    throw (IO.userError s!"bench {label}: state mismatch!")
  let _ ← timeNs fun () => Complete.emit old.forest old.forest old new
  let _ ← timeNs fun () => Complete.emitReference old.forest old.forest old new
  let mut optPlaceTimes : Array Nat := Array.mkEmpty iters
  let mut refPlaceTimes : Array Nat := Array.mkEmpty iters
  let mut optEmitTimes : Array Nat := Array.mkEmpty iters
  let mut refEmitTimes : Array Nat := Array.mkEmpty iters
  for _ in [0:iters] do
    let (tOptP, _) ← timeNs fun () => placeFast base new
    let (tRefP, _) ← timeNs fun () => placeReference base new
    optPlaceTimes := optPlaceTimes.push tOptP
    refPlaceTimes := refPlaceTimes.push tRefP
    let (tOptE, _) ← timeNs fun () => Complete.emit old.forest old.forest old new
    let (tRefE, _) ← timeNs fun () => Complete.emitReference old.forest old.forest old new
    optEmitTimes := optEmitTimes.push tOptE
    refEmitTimes := refEmitTimes.push tRefE
  let sOptP := sortNat optPlaceTimes
  let sRefP := sortNat refPlaceTimes
  let sOptE := sortNat optEmitTimes
  let sRefE := sortNat refEmitTimes
  let fmtStats (s : Array Nat) : String :=
    let lo := s.getD 0 0 / 1000
    let p50 := percentile s 1 2 / 1000
    let hi := s.getD (s.size - 1) 0 / 1000
    if s.size ≥ 20 then
      let p95 := percentile s 95 100 / 1000
      s!"min={lo},p50={p50},p95={p95},max={hi}"
    else
      s!"min={lo},p50={p50},p95=n/a(n={s.size}),max={hi}"
  IO.println s!"BENCH {label} | n_samples={iters} | admitted={admitted} | ops opt={optPlaceOps.length} ref={refPlaceOps.length} | place_us opt({fmtStats sOptP}) ref({fmtStats sRefP}) | emit_us opt({fmtStats sOptE}) ref({fmtStats sRefE})"
  IO.println s!"  RAW_PLACE_OPT_US=[{formatSamples optPlaceTimes}] RAW_PLACE_REF_US=[{formatSamples refPlaceTimes}]"
  IO.println s!"  RAW_EMIT_OPT_US=[{formatSamples optEmitTimes}] RAW_EMIT_REF_US=[{formatSamples refEmitTimes}]"

private def mkNestedWorkloads (n groups : Nat) : HState × HState := Id.run do
  let perGroup := n / groups
  let mut oldG : List (NodeId × List (NodeId × Host.Props)) := []
  let mut newG : List (NodeId × List (NodeId × Host.Props)) := []
  let mut nextSerial := groups
  for g in [0:groups] do
    let pid := mkNodeId g
    let kids := mkItems perGroup nextSerial
    nextSerial := nextSerial + perGroup
    oldG := oldG ++ [(pid, kids.toList)]
    newG := newG ++ [(pid, (rotateHeadToTail kids).toList)]
  let cap := nextSerial + 64
  return (mkNestedState oldG nextSerial cap, mkNestedState newG nextSerial cap)

private def runBenchmarks : IO Unit := do
  let p0 := mkNodeId 0
  for n in [100, 500, 2000] do
    let iters := if n ≤ 100 then 25 else if n ≤ 500 then 20 else 10
    let items := mkItems n 1
    let old := mkContainerState p0 items.toList (n + 1) (n * 2 + 1000)
    benchPair s!"n={n} noop" old old iters
    benchPair s!"n={n} head-to-tail" old
      (mkContainerState p0 (rotateHeadToTail items).toList (n + 1) (n * 2 + 1000)) iters
    benchPair s!"n={n} tail-to-head" old
      (mkContainerState p0 (rotateTailToHead items).toList (n + 1) (n * 2 + 1000)) iters
    benchPair s!"n={n} swap-mid" old
      (mkContainerState p0 (swapMid items).toList (n + 1) (n * 2 + 1000)) iters
    let k := n / 10
    let kept := items.extract k n
    let fresh := mkItems k (n + 1)
    benchPair s!"n={n} del+prepend({k})" old
      (mkContainerState p0 (fresh ++ kept).toList (n + 1 + k) (n * 2 + 1000)) iters
    let (nOld, nNew) := mkNestedWorkloads n 20
    benchPair s!"n={n} nested(20x{n/20})_h2t" nOld nNew iters
    benchPair s!"n={n} reverse" old
      (mkContainerState p0 items.reverse.toList (n + 1) (n * 2 + 1000)) iters
    for seed in [42, 1337, 2025] do
      benchPair s!"n={n} random(seed={seed})" old
        (mkContainerState p0 (lcgPerm items seed.toUInt64).toList (n + 1) (n * 2 + 1000)) iters

def main (args : List String) : IO Unit := do
  runRegressionTests
  if args.contains "--bench" then
    runBenchmarks

end FastPlacementRegression

def main := FastPlacementRegression.main
