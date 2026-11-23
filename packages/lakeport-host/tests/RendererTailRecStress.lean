import LakeportHost.Renderer.CompleteDiff

open Lakeport Lakeport.Host Lakeport.Host.Renderer ViewApi

/-!
# Tail-Recursive Renderer Stress & Regression Harness

Durable native + Wasm (`-sSTACK_SIZE=1048576`) stress and parity harness for the
repaired `BaseIndex.lean` paths (`updatePropsIndexed`, `trimCheckedIndexed`,
`allAbsentIndexed`, `concatSiblings`, `ofLeafList`) wired into `Complete.emit`.

All tree constructors use `O(1)` C-stack traversals (`Array.foldr`, `ofLeafList`,
tail-recursive `List.foldl`) so test-input construction cannot mask or trigger
stack overflow at `n = 10000..50000` or `depth = 5000`.

Modes:
- `0` (`compare <samples>`): Reference-checked control & comparable timings (`n = 100, 500, 1000`)
  plus direct `*_eq_ref` runtime parity checks on flat, deep, and 3-level branching trees.
- `1` (`flat <n>`): Full flat-tree stress covering all 4 original Gate 4 workloads
  (`noop`, `text-edit-1`, `text-edit-10pct`, `head-to-tail`) plus `text-edit-100pct`,
  `del+prepend-10pct`, and `root-rem-cre-upd-10pct`.
- `2` (`deep <depth>`): Deep chain stress (`noop`, `edit-1`, `edit-gt4`, `drop-tail-deep`).
- `3` (`branch <groups>`): 3-level branching tree (`groups × 10 × 10` leaves: `noop`,
  `edit-gt4`, `mixed-rem-cre-upd`).
- `4` (`adversarial <0>`): Malformed, guard-refusal, and 4-way input physical-policy parity suite.
- `5` (`flat-baseindex <n>`): Pure `BaseIndex`-repaired flat stress (`noop`, `text-edit-10pct`,
  `text-edit-100pct`, `root-rem-cre-upd-10pct`, and direct helper stress) isolating out-of-ownership
  `Operations.lean` recursion boundaries at `n = 10000, 25000, 50000`.
-/

namespace RendererTailRecStress

private def epoch : Lakeport.Epoch := ⟨1, 0, 0⟩

private def mkNodeId (serial : Nat) : NodeId :=
  (Host.nextNodeId { epoch := epoch, nextId := serial, capacity := serial + 1 }).getD
    ((Host.nextNodeId { epoch := epoch, nextId := 0, capacity := 1 }).get (by decide))

private def containerProps (enabled : Bool := true) : Host.Props :=
  .element { enabled := enabled }

private def itemProps (k : Nat) : Host.Props :=
  .text s!"item-{k}"

private def editedTextProps (k : Nat) : Host.Props :=
  .text s!"edited-{k}"

private def inputProps (val : String) (enabled : Bool := true) : Host.Props :=
  .element { content := .input { value := val, field := (), placeholder := "p" }, enabled := enabled }

private def check (name : String) (ok : Bool) : IO Unit := do
  unless ok do throw (IO.userError s!"FAIL: {name}")

private def stateEq (a b : HState) : Bool :=
  a.epoch == b.epoch && a.nextId == b.nextId && a.capacity == b.capacity &&
  forestEq a.forest b.forest

private def exceptOpsEq (a b : Except HostErr (List Op)) : Bool :=
  match a, b with
  | .ok o1, .ok o2 => o1 == o2
  | .error e1, .error e2 => e1 == e2
  | _, _ => false

private def exceptStateEq (a b : Except HostErr HState) : Bool :=
  match a, b with
  | .ok s1, .ok s2 => stateEq s1 s2
  | .error e1, .error e2 => e1 == e2
  | _, _ => false

/-- `O(1)` C-stack leaf-sibling builder from an `Array`. -/
private def mkLeafForestArr (arr : Array (NodeId × Host.Props)) : HostForest :=
  arr.foldr (fun label acc => .node label .nil acc) .nil

private def mkContainerStateArr (parent : NodeId) (items : Array (NodeId × Host.Props))
    (nextId cap : Nat) : HState :=
  ⟨epoch, nextId, cap, .node (parent, containerProps) (mkLeafForestArr items) .nil⟩

private def mkRootsStateArr (roots : Array (NodeId × Host.Props)) (nextId cap : Nat) : HState :=
  ⟨epoch, nextId, cap, mkLeafForestArr roots⟩

private def mkTextItems (n : Nat) (offset : Nat := 1) : Array (NodeId × Host.Props) :=
  (Array.range n).map fun i => (mkNodeId (i + offset), itemProps (i + offset))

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

/-- `O(1)` C-stack deep chain builder of depth `depth` (container nodes `0..depth-1`, leaf `depth`). -/
private def mkDeepChainForest (depth : Nat) (leafText : String)
    (disableFirst : Nat := 0) : HostForest :=
  let rec go (d : Nat) (acc : HostForest) : HostForest :=
    match d with
    | 0 => acc
    | k + 1 =>
      let enabled : Bool := if k < disableFirst then false else true
      go k (.node (mkNodeId k, containerProps enabled) acc .nil)
  go depth (.node (mkNodeId depth, .text leafText) .nil .nil)

private def mkDeepChainState (depth : Nat) (leafText : String)
    (disableFirst : Nat := 0) (nextIdOverride : Option Nat := none) : HState :=
  let nextId := nextIdOverride.getD (depth + 2)
  ⟨epoch, nextId, nextId + 64, mkDeepChainForest depth leafText disableFirst⟩

/-- `O(1)` C-stack container-only prefix `0..keepCount-1` (preserves `.element` kind on every kept node). -/
private def mkDeepContainerPrefixState (keepCount : Nat) (nextId : Nat) : HState :=
  let rec go (d : Nat) (acc : HostForest) : HostForest :=
    match d with
    | 0 => acc
    | k + 1 => go k (.node (mkNodeId k, containerProps true) acc .nil)
  ⟨epoch, nextId, nextId + 64, go keepCount .nil⟩

/-- `O(1)` C-stack 3-level branching forest: `groups` × `subgroups` × `leavesPerSub`. -/
private def mkBranch3Forest (groups subgroups leavesPerSub : Nat)
    (editEvery : Nat := 0) (dropSubIdx : Option Nat := none) (extraRootFresh : Nat := 0) :
    HostForest × Nat :=
  let leafStride := subgroups * leavesPerSub
  let subBase := groups
  let leafBase := groups + groups * subgroups
  let totalBase := leafBase + groups * leafStride
  let groupForest : HostForest := Id.run do
    let mut gAcc : HostForest := .nil
    for gi in [0:groups] do
      let g := groups - 1 - gi
      let gid := mkNodeId g
      let mut sAcc : HostForest := .nil
      for si in [0:subgroups] do
        let s := subgroups - 1 - si
        if dropSubIdx != some s then
          let sid := mkNodeId (subBase + g * subgroups + s)
          let mut lAcc : HostForest := .nil
          for li in [0:leavesPerSub] do
            let l := leavesPerSub - 1 - li
            let flatIdx := g * leafStride + s * leavesPerSub + l
            let lid := mkNodeId (leafBase + flatIdx)
            let pr :=
              if editEvery != 0 && flatIdx % editEvery == 0 then editedTextProps flatIdx
              else itemProps flatIdx
            lAcc := .node (lid, pr) .nil lAcc
          sAcc := .node (sid, containerProps) lAcc sAcc
      gAcc := .node (gid, containerProps) sAcc gAcc
    if extraRootFresh > 0 then
      let freshArr := mkTextItems extraRootFresh totalBase
      return concatSiblings gAcc (mkLeafForestArr freshArr)
    else
      return gAcc
  (groupForest, totalBase + extraRootFresh)

private def priorEmitWithPlaceFast (semantic physical : HostForest) (old new : HState) :
    Except HostErr (List Op) := do
  let init := Complete.initialReference semantic physical old.forest new.forest
  let base ← runBatch old init
  let (_, placeOps) ← placeFast base new
  pure (init ++ placeOps)

private def timeNs (act : Unit → α) : IO (Nat × α) := do
  let t0 ← IO.monoNanosNow
  let r := act ()
  let t1 ← IO.monoNanosNow
  return (t1 - t0, r)

private def medianNs (arr : Array Nat) : Nat :=
  if arr.isEmpty then 0
  else
    let s := arr.qsort (· < ·)
    s[s.size / 2]!

/-! ### Mode 0: Reference-Checked Control & Comparable Timings -/

private def checkDirectHelperParity (label : String) (oldF newF : HostForest)
    (freshLeaves : List (NodeId × Host.Props)) : IO Unit := do
  let newIdx := indexForest newF
  check s!"{label}: updatePropsIndexed == ref"
    (forestEq (updatePropsIndexed newIdx oldF) (updatePropsIndexedRef newIdx oldF))
  let (tf, tok) := trimCheckedIndexed newIdx oldF
  let (rf, rok) := trimCheckedIndexedRef newIdx oldF
  check s!"{label}: trimCheckedIndexed.1 == ref.1" (forestEq tf rf)
  check s!"{label}: trimCheckedIndexed.2 == ref.2" (tok == rok)
  check s!"{label}: allAbsentIndexed == ref"
    (allAbsentIndexed newIdx oldF == allAbsentIndexedRef newIdx oldF)
  let lf := ofLeafList freshLeaves
  check s!"{label}: concatSiblings == ref"
    (forestEq (concatSiblings oldF lf) (concatSiblingsRef oldF lf))

@[noinline]
private def evalEmitOpsCount (old new : HState) : Nat :=
  match Complete.emit old.forest old.forest old new with
  | .ok ops => ops.length + 1
  | .error _ => 0

@[noinline]
private def evalPriorOpsCount (old new : HState) : Nat :=
  match priorEmitWithPlaceFast old.forest old.forest old new with
  | .ok ops => ops.length + 1
  | .error _ => 0

private def formatUsSamples (arr : Array Nat) : String :=
  String.intercalate "," (arr.toList.map fun ns => toString (ns / 1000))

private def runCompareOne (label : String) (warmup samples : Nat)
    (old new : HState) (checkEmitRef : Bool) : IO Unit := do
  let opt0 := Complete.emit old.forest old.forest old new
  let prior0 := priorEmitWithPlaceFast old.forest old.forest old new
  check s!"{label}: emit == priorEmitWithPlaceFast" (exceptOpsEq opt0 prior0)
  if checkEmitRef then
    let ref0 := Complete.emitReference old.forest old.forest old new
    match opt0, ref0 with
    | .ok optOps, .ok refOps =>
      let .ok sOpt := runBatch old optOps | throw (IO.userError s!"{label}: runBatch opt failed")
      let .ok sRef := runBatch old refOps | throw (IO.userError s!"{label}: runBatch ref failed")
      check s!"{label}: logical state parity" (stateEq sOpt sRef)
      check s!"{label}: physicalWrites parity"
        (optOps.flatMap physicalWrites == refOps.flatMap physicalWrites)
      check s!"{label}: physicalInitializations parity"
        (optOps.flatMap physicalInitializations == refOps.flatMap physicalInitializations)
    | .error e1, .error e2 =>
      check s!"{label}: matching error" (e1 == e2)
    | _, _ =>
      throw (IO.userError s!"{label}: ok/error mismatch vs emitReference")
  let pairRef ← IO.mkRef (old, new)
  let accRef ← IO.mkRef (0 : Nat)
  for _ in [0:warmup] do
    let (o, n) ← pairRef.get
    accRef.modify (· + evalPriorOpsCount o n + evalEmitOpsCount o n)
  let mut priorTimes : Array Nat := #[]
  let mut optTimes : Array Nat := #[]
  for _ in [0:samples] do
    let (o, n) ← pairRef.get
    let t0 ← IO.monoNanosNow
    let cP := evalPriorOpsCount o n
    let t1 ← IO.monoNanosNow
    let cO := evalEmitOpsCount o n
    let t2 ← IO.monoNanosNow
    accRef.modify (· + cP + cO)
    priorTimes := priorTimes.push (t1 - t0)
    optTimes := optTimes.push (t2 - t1)
  let checksum ← accRef.get
  let pMedUs := medianNs priorTimes / 1000
  let oMedUs := medianNs optTimes / 1000
  let opsCount := match opt0 with | .ok ops => ops.length | .error _ => 0
  IO.println s!"COMPARE|{label}|ops={opsCount}|prior_med_us={pMedUs}|opt_med_us={oMedUs}|samples={samples}|checksum={checksum}|prior_us=[{formatUsSamples priorTimes}]|opt_us=[{formatUsSamples optTimes}]"

private def runMode0Compare (samples : Nat) : IO Unit := do
  -- Direct helper parity against recursive specs on bounded flat, deep, and branching trees
  let p0 := mkNodeId 0
  let items500 := mkTextItems 500 1
  let flatOld := mkContainerStateArr p0 items500 501 2000
  let flatNewArr := (items500.extract 0 450).mapIdx fun i (id, p) =>
    if i % 10 == 0 then (id, editedTextProps (i + 1)) else (id, p)
  let flatNew := mkContainerStateArr p0 flatNewArr 501 2000
  checkDirectHelperParity "helper-flat-500" flatOld.forest flatNew.forest
    ((mkTextItems 25 600).toList)
  checkDirectHelperParity "helper-deep-200" (mkDeepChainForest 200 "a") (mkDeepChainForest 200 "b" 10)
    [(mkNodeId 400, .text "f400")]
  let (brOldF, _) := mkBranch3Forest 4 4 4 0 none 0
  let (brNewF, _) := mkBranch3Forest 4 4 4 2 (some 2) 0
  checkDirectHelperParity "helper-branch-4x4x4" brOldF brNewF [(mkNodeId 900, .text "f900")]
  let disjointIdx := indexForest (.node (mkNodeId 99999, .text "disjoint") .nil .nil)
  let deep200F := mkDeepChainForest 200 "a"
  check "helper-deep-200-disjoint: allAbsentIndexed == ref"
    (allAbsentIndexed disjointIdx deep200F == allAbsentIndexedRef disjointIdx deep200F)
  check "helper-deep-200-disjoint: allAbsentIndexed == true"
    (allAbsentIndexed disjointIdx deep200F == true)
  check "helper-branch-4x4x4-disjoint: allAbsentIndexed == ref"
    (allAbsentIndexed disjointIdx brOldF == allAbsentIndexedRef disjointIdx brOldF)
  check "helper-branch-4x4x4-disjoint: allAbsentIndexed == true"
    (allAbsentIndexed disjointIdx brOldF == true)
  -- Comparable timings across n = 100, 500, 1000
  for n in [100, 500, 1000] do
    let items := mkTextItems n 1
    let old := mkContainerStateArr p0 items (n + 1) (n * 2 + 1000)
    let newE1 := mkContainerStateArr p0
      (items.set! (n / 2) (mkNodeId (n / 2 + 1), editedTextProps (n / 2 + 1))) (n + 1) (n * 2 + 1000)
    let newE10 := mkContainerStateArr p0
      (items.mapIdx fun i (id, p) => if i % 10 == 0 then (id, editedTextProps (i + 1)) else (id, p))
      (n + 1) (n * 2 + 1000)
    let newE100 := mkContainerStateArr p0
      (items.mapIdx fun i (id, _) => (id, editedTextProps (i + 1)))
      (n + 1) (n * 2 + 1000)
    let h2t := mkContainerStateArr p0 (rotateHeadToTail items) (n + 1) (n * 2 + 1000)
    let k := n / 10
    let delPre := mkContainerStateArr p0
      (mkTextItems k (n + 1) ++ items.extract k n) (n + 1 + k) (n * 2 + 1000)
    let chkRef : Bool := decide (n ≤ 100)
    runCompareOne s!"n={n}:noop" 1 samples old old chkRef
    runCompareOne s!"n={n}:text-edit-1" 1 samples old newE1 chkRef
    runCompareOne s!"n={n}:text-edit-10pct" 1 samples old newE10 chkRef
    runCompareOne s!"n={n}:text-edit-100pct" 1 samples old newE100 chkRef
    runCompareOne s!"n={n}:head-to-tail" 1 samples old h2t chkRef
    runCompareOne s!"n={n}:del+prepend-10pct" 1 samples old delPre chkRef
    if n ≤ 500 then
      let rev := mkContainerStateArr p0 items.reverse (n + 1) (n * 2 + 1000)
      let rnd := mkContainerStateArr p0 (lcgPerm items 42) (n + 1) (n * 2 + 1000)
      runCompareOne s!"n={n}:reverse" 1 samples old rev chkRef
      runCompareOne s!"n={n}:random-42" 1 samples old rnd chkRef
  IO.println "MODE0_COMPARE_OK"

/-! ### Mode 1: Full Flat-Tree Stress (Original 4 Workloads + Expanded BaseIndex Workloads) -/

private def runFlatCase (n : Nat) (lbl : String) (old tgt : HState)
    (expectedOps : Option Nat := none) : IO Unit := do
  let (tNs, res) ← timeNs fun () => Complete.emit old.forest old.forest old tgt
  match res with
  | .ok ops =>
    if let some exp := expectedOps then
      check s!"flat n={n} {lbl}: ops.length ({ops.length}) == {exp}" (ops.length == exp)
    IO.println s!"STRESS_FLAT|n={n}|{lbl}|ok|ops={ops.length}|us={tNs / 1000}"
  | .error e =>
    throw (IO.userError s!"STRESS_FLAT_ERR n={n} {lbl}: {repr e}")

private def buildRootRemCreUpd (n : Nat) : HState × HState × Nat :=
  let k := n / 10
  let oldRoots := mkTextItems n 0
  let old := mkRootsStateArr oldRoots n (n * 2 + 1000)
  let keptEdited := (oldRoots.extract k n).mapIdx fun i (id, p) =>
    if i % 10 == 0 then (id, editedTextProps (k + i)) else (id, p)
  let fresh := mkTextItems k n
  let new := mkRootsStateArr (keptEdited ++ fresh) (n + k) (n * 2 + 1000)
  let edits := ((n - k) + 9) / 10
  (old, new, k + k + edits)

private def runMode1FlatStress (n : Nat) : IO Unit := do
  let p0 := mkNodeId 0
  let items := mkTextItems n 1
  let old := mkContainerStateArr p0 items (n + 1) (n * 2 + 1000)
  let newE1 := mkContainerStateArr p0
    (items.set! (n / 2) (mkNodeId (n / 2 + 1), editedTextProps (n / 2 + 1))) (n + 1) (n * 2 + 1000)
  let newE10 := mkContainerStateArr p0
    (items.mapIdx fun i (id, p) => if i % 10 == 0 then (id, editedTextProps (i + 1)) else (id, p))
    (n + 1) (n * 2 + 1000)
  let newE100 := mkContainerStateArr p0
    (items.mapIdx fun i (id, _) => (id, editedTextProps (i + 1)))
    (n + 1) (n * 2 + 1000)
  let h2t := mkContainerStateArr p0 (rotateHeadToTail items) (n + 1) (n * 2 + 1000)
  let k := n / 10
  let delPre := mkContainerStateArr p0
    (mkTextItems k (n + 1) ++ items.extract k n) (n + 1 + k) (n * 2 + 1000)
  runFlatCase n "noop" old old (some 0)
  runFlatCase n "text-edit-1" old newE1 (some 1)
  runFlatCase n "text-edit-10pct" old newE10 (some ((n + 9) / 10))
  runFlatCase n "text-edit-100pct" old newE100 (some n)
  runFlatCase n "head-to-tail" old h2t none
  runFlatCase n "del+prepend-10pct" old delPre none
  let (rOld, rNew, rExpOps) := buildRootRemCreUpd n
  runFlatCase n "root-rem-cre-upd-10pct" rOld rNew (some rExpOps)
  IO.println s!"MODE1_FLAT_OK|n={n}"

/-! ### Mode 2: Deep Chain Stress (`depth = 50..5000+`) -/

private def runMode2DeepStress (depth : Nat) : IO Unit := do
  let old := mkDeepChainState depth "leaf-old" 0
  let newEdit1 := mkDeepChainState depth "leaf-new" 0
  let editCnt := if depth ≥ 10 then 10 else depth
  let newEditGt4 := mkDeepChainState depth "leaf-new" editCnt
  let keepDepth := if depth > 1 then depth / 2 else 0
  let newDropTail := mkDeepContainerPrefixState keepDepth (depth + 2)
  let expectedDropOps := 1
  for (lbl, tgt, expOps) in
      [("noop", old, some 0), ("edit-1", newEdit1, some 1), ("edit-gt4", newEditGt4, some (editCnt + 1)), ("drop-tail-deep", newDropTail, some expectedDropOps)] do
    let (tNs, res) ← timeNs fun () => Complete.emit old.forest old.forest old tgt
    match res with
    | .ok ops =>
      if let some exp := expOps then
        check s!"deep depth={depth} {lbl}: ops.length == {exp}" (ops.length == exp)
      IO.println s!"STRESS_DEEP|depth={depth}|{lbl}|ok|ops={ops.length}|us={tNs / 1000}"
    | .error e =>
      throw (IO.userError s!"STRESS_DEEP_ERR depth={depth} {lbl}: {repr e}")
  IO.println s!"MODE2_DEEP_OK|depth={depth}"

/-! ### Mode 3: Nontrivial 3-Level Branching Tree Stress -/

private def runMode3BranchStress (groups : Nat) : IO Unit := do
  let g := if groups == 0 then 10 else groups
  let (oldF, oldNext) := mkBranch3Forest g 10 10 0 none 0
  let cap := oldNext * 2 + 1000
  let old : HState := ⟨epoch, oldNext, cap, oldF⟩
  let (editF, _) := mkBranch3Forest g 10 10 10 none 0
  let newEdit : HState := ⟨epoch, oldNext, cap, editF⟩
  let (mixF, mixNext) := mkBranch3Forest g 10 10 10 (some 5) (g * 2)
  let newMix : HState := ⟨epoch, mixNext, cap, mixF⟩
  for (lbl, tgt) in [("noop", old), ("edit-gt4", newEdit), ("mixed-rem-cre-upd", newMix)] do
    let (tNs, res) ← timeNs fun () => Complete.emit old.forest old.forest old tgt
    match res with
    | .ok ops =>
      IO.println s!"STRESS_BRANCH|groups={g}|{lbl}|ok|ops={ops.length}|us={tNs / 1000}"
    | .error e =>
      throw (IO.userError s!"STRESS_BRANCH_ERR groups={g} {lbl}: {repr e}")
  IO.println s!"MODE3_BRANCH_OK|groups={g}"

/-! ### Mode 4: Adversarial, Malformed & Physical-Policy Runtime Suite -/

private def checkFullParity (label : String) (semantic physical : HostForest)
    (old new : HState) : IO Unit := do
  let refInit := Complete.initialReference semantic physical old.forest new.forest
  let fastInit := Complete.initialFast semantic physical old.forest new.forest
  check s!"{label}: initialFast == initialReference" (fastInit == refInit)
  let core := Complete.emitFastCore semantic physical old new
  check s!"{label}: emitFastCore.1 == initialReference" (core.1 == refInit)
  check s!"{label}: emitFastCore.2 == runBatch" (exceptStateEq core.2 (runBatch old refInit))
  let optRes := Complete.emit semantic physical old new
  let priorRes := priorEmitWithPlaceFast semantic physical old new
  check s!"{label}: emit == priorEmitWithPlaceFast" (exceptOpsEq optRes priorRes)
  let refRes := Complete.emitReference semantic physical old new
  match optRes, refRes with
  | .ok optOps, .ok refOps =>
    let .ok sOpt := runBatch old optOps | throw (IO.userError s!"{label}: runBatch opt failed")
    let .ok sRef := runBatch old refOps | throw (IO.userError s!"{label}: runBatch ref failed")
    check s!"{label}: state parity" (stateEq sOpt sRef)
    check s!"{label}: physicalWrites parity"
      (optOps.flatMap physicalWrites == refOps.flatMap physicalWrites)
    check s!"{label}: physicalInitializations parity"
      (optOps.flatMap physicalInitializations == refOps.flatMap physicalInitializations)
  | .error e1, .error e2 =>
    check s!"{label}: matching error" (e1 == e2)
  | _, _ =>
    throw (IO.userError s!"{label}: ok/error mismatch")

private def runMode4Adversarial : IO Unit := do
  let n0 := mkNodeId 0
  let n1 := mkNodeId 1
  let n2 := mkNodeId 2
  let n3 := mkNodeId 3
  let n4 := mkNodeId 4
  let n5 := mkNodeId 5
  let n6 := mkNodeId 6
  let n7 := mkNodeId 7
  let n8 := mkNodeId 8
  -- 1. Duplicate IDs in old/new/physical
  let dupF : HostForest := .node (n0, .text "first") .nil (.node (n0, .text "second") .nil .nil)
  let dupSt : HState := ⟨epoch, 2, 16, dupF⟩
  checkFullParity "adv-dup-self" dupF dupF dupSt dupSt
  let dupInF : HostForest := .node (n1, inputProps "a") .nil (.node (n1, inputProps "b") .nil .nil)
  let dupInPhys : HostForest := .node (n1, inputProps "pa") .nil (.node (n1, inputProps "pb") .nil .nil)
  let dupInSt : HState := ⟨epoch, 3, 16, dupInF⟩
  checkFullParity "adv-dup-input-phys" dupInF dupInPhys dupInSt dupInSt
  -- 2. Invalid nextId > capacity & illegal text child
  let baseOld := mkContainerStateArr n0
    #[(n1, .text "a1"), (n2, .text "a2"), (n3, .text "a3"),
      (n4, .text "a4"), (n5, .text "a5"), (n6, inputProps "v6")] 7 32
  let badCap : HState := { baseOld with nextId := 40, capacity := 32 }
  let edited6 := mkContainerStateArr n0
    #[(n1, .text "b1"), (n2, .text "b2"), (n3, .text "b3"),
      (n4, .text "b4"), (n5, .text "b5"), (n6, inputProps "v6b")] 7 32
  checkFullParity "adv-nextId-gt-cap" badCap.forest badCap.forest badCap edited6
  let badText : HState := ⟨epoch, 3, 16, .node (n0, .text "bad") (.node (n1, .text "kid") .nil .nil) .nil⟩
  let badTextNew : HState := ⟨epoch, 3, 16, .node (n0, .text "bad2") (.node (n1, .text "kid") .nil .nil) .nil⟩
  checkFullParity "adv-illegal-text-child" badText.forest badText.forest badText badTextNew
  -- 3. Broken KeptClosed (>4 setters)
  let brokenClosed := mkRootsStateArr
    #[(n1, .text "b1"), (n2, .text "b2"), (n3, .text "b3"),
      (n4, .text "b4"), (n5, .text "b5"), (n6, inputProps "v6b")] 7 32
  checkFullParity "adv-gt4-broken-keptClosed" baseOld.forest baseOld.forest baseOld brokenClosed
  -- 4. Kind/mountKey mismatch (>4 setters)
  let kindBad := mkContainerStateArr n0
    #[(n1, .text "b1"), (n2, .text "b2"), (n3, .text "b3"),
      (n4, .text "b4"), (n5, .text "b5"), (n6, containerProps)] 7 32
  checkFullParity "adv-gt4-kind-mismatch" baseOld.forest baseOld.forest baseOld kindBad
  -- 5. Allocation exhaustion with combined rem + fresh + >4 setters
  let tightOld : HState := { baseOld with capacity := 7 }
  let tightNew := mkContainerStateArr n0
    #[(n1, .text "b1"), (n2, .text "b2"), (n3, .text "b3"),
      (n4, .text "b4"), (n5, .text "b5"), (n7, .text "f7"), (n8, inputProps "f8")] 9 9
  checkFullParity "adv-gt4-alloc-exhausted" tightOld.forest tightOld.forest tightOld tightNew
  -- 6. 4-way semantic/physical/old/new input divergence (>4 setters + rem + fresh)
  let sem4 := (mkContainerStateArr n0
    #[(n1, .text "a1"), (n2, .text "a2"), (n3, .text "a3"),
      (n4, inputProps "v4"), (n5, inputProps "old-sem5"), (n6, .text "drop6")] 7 32).forest
  let phys4 := (mkContainerStateArr n0
    #[(n1, .text "a1"), (n2, .text "a2"), (n3, .text "a3"),
      (n4, inputProps "user-typed-4"), (n5, inputProps "v5"), (n6, .text "drop6")] 7 32).forest
  let old4 := mkContainerStateArr n0
    #[(n1, .text "a1"), (n2, .text "a2"), (n3, .text "a3"),
      (n4, inputProps "v4"), (n5, inputProps "v5"), (n6, .text "drop6")] 7 32
  let new4 := mkContainerStateArr n0
    #[(n1, .text "b1"), (n2, .text "b2"), (n3, .text "b3"),
      (n4, inputProps "v4"), (n5, inputProps "v5"), (n7, inputProps "fresh7")] 8 32
  checkFullParity "adv-gt4-4way-physical-policy" sem4 phys4 old4 new4
  IO.println "MODE4_ADVERSARIAL_OK"

/-! ### Mode 5: Pure BaseIndex-Repaired Flat Stress (Isolates Out-of-Ownership `Operations.c`) -/

private def runMode5BaseIndexFlat (n : Nat) : IO Unit := do
  let p0 := mkNodeId 0
  let items := mkTextItems n 1
  let old := mkContainerStateArr p0 items (n + 1) (n * 2 + 1000)
  let newE10 := mkContainerStateArr p0
    (items.mapIdx fun i (id, p) => if i % 10 == 0 then (id, editedTextProps (i + 1)) else (id, p))
    (n + 1) (n * 2 + 1000)
  let newE100 := mkContainerStateArr p0
    (items.mapIdx fun i (id, _) => (id, editedTextProps (i + 1)))
    (n + 1) (n * 2 + 1000)
  runFlatCase n "bi-noop" old old (some 0)
  runFlatCase n "bi-text-edit-10pct" old newE10 (some ((n + 9) / 10))
  runFlatCase n "bi-text-edit-100pct" old newE100 (some n)
  let (rOld, rNew, rExpOps) := buildRootRemCreUpd n
  runFlatCase n "bi-root-rem-cre-upd-10pct" rOld rNew (some rExpOps)
  -- Direct BaseIndex helper stress at scale n (O(1) C stack)
  let idxNew := indexForest newE100.forest
  let idxRNew := indexForest rNew.forest
  let absTarget := mkLeafForestArr (mkTextItems (n / 10) (n * 3))
  let leafInput := (mkTextItems (n / 10) (n * 2)).toList
  let (tUpd, updF) ← timeNs fun () => updatePropsIndexed idxNew old.forest
  let (tTrim, (trimF, trimOk)) ← timeNs fun () => trimCheckedIndexed idxRNew rOld.forest
  let (tAbs, absOk) ← timeNs fun () => allAbsentIndexed idxRNew absTarget
  let (tLeaf, leafF) ← timeNs fun () => ofLeafList leafInput
  let (tCat, catF) ← timeNs fun () => concatSiblings trimF leafF
  check s!"bi-helpers n={n}: trimOk" trimOk
  check s!"bi-helpers n={n}: absOk" absOk
  check s!"bi-helpers n={n}: updated non-nil" (!isNilForest updF)
  check s!"bi-helpers n={n}: concat non-nil" (!isNilForest catF)
  IO.println s!"STRESS_BASEINDEX|n={n}|upd_us={tUpd / 1000}|trim_us={tTrim / 1000}|abs_us={tAbs / 1000}|leaf_us={tLeaf / 1000}|cat_us={tCat / 1000}"
  IO.println s!"MODE5_BASEINDEX_OK|n={n}"

/-- Direct tail removal, with full remaining/singleton comparison and teardown.
    Run in addition to all seven full-flat rows, never as their substitute. -/
private def runMode6DetachTail (n : Nat) : IO Unit := do
  let items := mkTextItems n
  let forest := mkLeafForestArr items
  if n == 0 then
    check "detach-empty" ((forest.detach (mkNodeId 1)).isNone)
  else
    match forest.detach (mkNodeId n) with
    | none => check "detach-tail-found" false
    | some (remaining, single) =>
        check "detach-tail-remaining"
          (forestEq remaining (mkLeafForestArr (items.extract 0 (n - 1))))
        check "detach-tail-single"
          (forestEq single (.node (mkNodeId n, itemProps n) .nil .nil))
  IO.println s!"DETACH_TAIL_COMPLETE n={n}"

@[export bench_run_mode]
def runMode (mode : UInt32) (arg : UInt32) : IO UInt32 := do
  if mode == 0 then
    runMode0Compare (if arg == 0 then 5 else arg.toNat)
    return 0
  else if mode == 1 then
    runMode1FlatStress arg.toNat
    return 0
  else if mode == 2 then
    runMode2DeepStress arg.toNat
    return 0
  else if mode == 3 then
    runMode3BranchStress arg.toNat
    return 0
  else if mode == 4 then
    runMode4Adversarial
    return 0
  else if mode == 5 then
    runMode5BaseIndexFlat arg.toNat
    return 0
  else if mode == 6 then
    runMode6DetachTail arg.toNat
    return 0
  else
    throw (IO.userError s!"unknown mode: {mode}")

end RendererTailRecStress

def main (args : List String) : IO Unit := do
  match args with
  | ["compare", s] =>
    let _ ← RendererTailRecStress.runMode 0 (s.toNat?.getD 5).toUInt32
    pure ()
  | ["flat", n] =>
    let _ ← RendererTailRecStress.runMode 1 (n.toNat?.getD 10000).toUInt32
    pure ()
  | ["deep", d] =>
    let _ ← RendererTailRecStress.runMode 2 (d.toNat?.getD 5000).toUInt32
    pure ()
  | ["branch", g] =>
    let _ ← RendererTailRecStress.runMode 3 (g.toNat?.getD 50).toUInt32
    pure ()
  | ["adversarial"] =>
    let _ ← RendererTailRecStress.runMode 4 0
    pure ()
  | ["detach", n] =>
    let _ ← RendererTailRecStress.runMode 6 (n.toNat?.getD 10000).toUInt32
    pure ()
  | ["flat-baseindex", n] =>
    let _ ← RendererTailRecStress.runMode 5 (n.toNat?.getD 25000).toUInt32
    pure ()
  | _ =>
    let _ ← RendererTailRecStress.runMode 4 0
    let _ ← RendererTailRecStress.runMode 0 5
    pure ()
