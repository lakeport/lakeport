import Std.Data.TreeMap
import LakeportHost.Renderer.Diff.Setters

namespace Lakeport.Host.Renderer
open HostForest

/-- Linear structural skeleton equality over `HostForest`, comparing node IDs and
    tree shape without comparing `Props`. -/
def skeletonEq : HostForest → HostForest → Bool
  | .nil, .nil => true
  | .node (id1, _) kids1 rest1, .node (id2, _) kids2 rest2 =>
      (id1 == id2) && skeletonEq kids1 kids2 && skeletonEq rest1 rest2
  | _, _ => false

theorem skeletonEq_refl (f : HostForest) : skeletonEq f f = true := by
  induction f with
  | nil => rfl
  | node a kids rest hk hr =>
    cases a with
    | mk id props =>
      simp [skeletonEq, hk, hr]

theorem skeletonEq_rootIds (a b : HostForest) (h : skeletonEq a b = true) :
    a.rootIds = b.rootIds := by
  induction a generalizing b with
  | nil =>
    cases b with
    | nil => rfl
    | node _ _ _ => simp [skeletonEq] at h
  | node p kids rest _ hr =>
    cases b with
    | nil => simp [skeletonEq] at h
    | node q bkids brest =>
      cases p with
      | mk id1 props1 =>
        cases q with
        | mk id2 props2 =>
          simp only [skeletonEq, Bool.and_eq_true, beq_iff_eq] at h
          rcases h with ⟨⟨hid, _⟩, hrest⟩
          subst hid
          simp [HostForest.rootIds, hr brest hrest]

theorem skeletonEq_kidsOf (a b : HostForest) (h : skeletonEq a b = true) (q : NodeId) :
    a.kidsOf q = b.kidsOf q := by
  induction a generalizing b with
  | nil =>
    cases b with
    | nil => rfl
    | node _ _ _ => simp [skeletonEq] at h
  | node p kids rest hk hr =>
    cases b with
    | nil => simp [skeletonEq] at h
    | node r bkids brest =>
      cases p with
      | mk id1 props1 =>
        cases r with
        | mk id2 props2 =>
          simp only [skeletonEq, Bool.and_eq_true, beq_iff_eq] at h
          rcases h with ⟨⟨hid, hkids⟩, hrest⟩
          subst hid
          by_cases hq : id1 = q
          · simp [HostForest.kidsOf, hq, skeletonEq_rootIds kids bkids hkids]
          · simp [HostForest.kidsOf, hq, hk bkids hkids, hr brest hrest]

theorem skeletonEq_eq_forest (a b : HostForest)
    (ha : a.ids.Nodup) (hb : b.ids.Nodup)
    (hs : skeletonEq a b = true)
    (hp : ∀ id, a.propsOf id = b.propsOf id) : a = b :=
  HostForest.ext_of_observations a b ha hb
    (skeletonEq_rootIds a b hs)
    (skeletonEq_kidsOf a b hs)
    hp

/-- Executable predicate identifying `Host.Op.place` operations. -/
def isPlaceBool : Host.Op → Bool
  | .place _ _ _ => true
  | _ => false

theorem isPlaceBool_eq_true_iff (op : Host.Op) :
    isPlaceBool op = true ↔ IsPlace op := by
  cases op <;> simp [isPlaceBool, IsPlace]

theorem all_isPlaceBool_iff (ops : List Host.Op) :
    ops.all isPlaceBool = true ↔ ∀ op ∈ ops, IsPlace op := by
  rw [List.all_eq_true]
  constructor
  · intro h op hop
    exact (isPlaceBool_eq_true_iff op).mp (h op hop)
  · intro h op hop
    exact (isPlaceBool_eq_true_iff op).mpr (h op hop)

/-- Any successfully executed batch consisting solely of `Host.Op.place`
    operations preserves validity, allocation metadata, live node set, and
    every node's props. -/
theorem runBatch_places_frame (s done : HState) (ops : List Host.Op)
    (hv : HValid s)
    (hplaces : ∀ op ∈ ops, IsPlace op)
    (hrun : runBatch s ops = .ok done) :
    HValid done ∧ done.epoch = s.epoch ∧ done.nextId = s.nextId ∧
    done.capacity = s.capacity ∧
    (∀ id, done.forest.contains id = s.forest.contains id) ∧
    (∀ id, done.forest.propsOf id = s.forest.propsOf id) := by
  induction ops generalizing s with
  | nil =>
    simp [runBatch] at hrun
    subst done
    exact ⟨hv, rfl, rfl, rfl, fun _ => rfl, fun _ => rfl⟩
  | cons op rest ih =>
    have hop : IsPlace op := hplaces op (by simp)
    have hrest : ∀ x ∈ rest, IsPlace x := fun x hx => hplaces x (by simp [hx])
    cases op with
    | place id parent index =>
      cases hstep : runOp s (.place id parent index) with
      | error e =>
        simp [runBatch, hstep, bind, Except.bind] at hrun
      | ok mid =>
        simp [runBatch, hstep, bind, Except.bind] at hrun
        have hvmid : HValid mid := runOp_valid s mid (.place id parent index) hv hstep
        obtain ⟨he, hn, hc, hcont⟩ :=
          runOp_place_state_frame s mid id parent index hstep
        have hprops := runOp_place_propsOf s mid id parent index hv hstep
        obtain ⟨hvd, hed, hnd, hcd, hcontd, hpropsd⟩ := ih mid hvmid hrest hrun
        exact ⟨hvd, hed.trans he, hnd.trans hn, hcd.trans hc,
          fun q => (hcontd q).trans (hcont q),
          fun q => (hpropsd q).trans (hprops q)⟩
    | create _ _ => cases hop
    | remove _ => cases hop
    | setText _ _ => cases hop
    | setElement _ _ _ => cases hop

/-- Small executable validator for candidate placement batches.
    Admits a batch only if every op is `Host.Op.place`, pure `runBatch`
    succeeds from `base`, and the resulting forest matches `target.forest`'s
    exact structural skeleton. -/
def validatePlacement (base target : HState) (ops : List Host.Op) : Option HState :=
  if ops.all isPlaceBool then
    match runBatch base ops with
    | .ok done => if skeletonEq done.forest target.forest then some done else none
    | .error _ => none
  else
    none

theorem validatePlacement_sound (base target done : HState) (ops : List Host.Op)
    (h : validatePlacement base target ops = some done) :
    (∀ op ∈ ops, IsPlace op) ∧ runBatch base ops = .ok done ∧
    skeletonEq done.forest target.forest = true := by
  unfold validatePlacement at h
  cases hall : ops.all isPlaceBool with
  | false => simp [hall] at h
  | true =>
    simp only [hall, ↓reduceIte] at h
    cases hrun : runBatch base ops with
    | error e => simp [hrun] at h
    | ok res =>
      simp only [hrun] at h
      cases hskel : skeletonEq res.forest target.forest with
      | false => simp [hskel] at h
      | true =>
        simp only [hskel, ↓reduceIte, Option.some.injEq] at h
        subst res
        exact ⟨(all_isPlaceBool_iff ops).mp hall, rfl, hskel⟩

/-- Under valid base/target states with matching allocation frame and per-node
    props (satisfied by `PlacementInvariant base target`), any batch admitted
    by `validatePlacement` transitions `base` to the exact `target` state. -/
theorem validatePlacement_eq_target (base target done : HState) (ops : List Host.Op)
    (hBase : HValid base) (hTarget : HValid target)
    (hepoch : base.epoch = target.epoch)
    (hnext : base.nextId = target.nextId)
    (hcap : base.capacity = target.capacity)
    (hprops : ∀ id, base.forest.propsOf id = target.forest.propsOf id)
    (h : validatePlacement base target ops = some done) :
    done = target := by
  obtain ⟨hplaces, hrun, hskel⟩ := validatePlacement_sound base target done ops h
  obtain ⟨hvDone, heDone, hnDone, hcDone, _, hpDone⟩ :=
    runBatch_places_frame base done ops hBase hplaces hrun
  have hforest : done.forest = target.forest :=
    skeletonEq_eq_forest done.forest target.forest hvDone.2.1 hTarget.2.1 hskel
      (fun id => (hpDone id).trans (hprops id))
  cases done with
  | mk ep ni cap f =>
    cases target with
    | mk tep tni tcap tf =>
      simp only at heDone hnDone hcDone hepoch hnext hcap hforest
      cases heDone.trans hepoch
      cases hnDone.trans hnext
      cases hcDone.trans hcap
      cases hforest
      rfl

theorem validatePlacement_rejects_nonPlace (base target : HState)
    (ops : List Host.Op) (op : Host.Op) (hmem : op ∈ ops) (hnot : ¬ IsPlace op) :
    validatePlacement base target ops = none := by
  unfold validatePlacement
  cases hall : ops.all isPlaceBool with
  | false => simp
  | true =>
    exfalso
    exact hnot ((all_isPlaceBool_iff ops).mp hall op hmem)

theorem validatePlacement_rejects_runErr (base target : HState)
    (ops : List Host.Op) (err : Host.HostErr)
    (herr : runBatch base ops = .error err) :
    validatePlacement base target ops = none := by
  unfold validatePlacement
  cases hall : ops.all isPlaceBool <;> simp [herr]

theorem validatePlacement_rejects_wrongSkeleton (base target done : HState)
    (ops : List Host.Op)
    (hrun : runBatch base ops = .ok done)
    (hne : skeletonEq done.forest target.forest = false) :
    validatePlacement base target ops = none := by
  unfold validatePlacement
  cases hall : ops.all isPlaceBool <;> simp [hrun, hne]

/-! ### Untrusted Pure Lean Indexed + LIS Placement Planner

The planner below proposes a candidate placement batch using a single-pass
`Std.TreeMap` index, prefix/suffix trimming, patience-sorting LIS, and a
Fenwick tree for exact post-detach move indices. It is intentionally untrusted:
all runtime admission passes through `validatePlacement`, falling back to the
proved reference placement path on any rejection. -/

namespace FastPlanner

private def parentKey : Option NodeId → Nat
  | none => 0
  | some id => id.serial + 1

private def indexSiblings (pKey : Nat) (f : HostForest) (acc : Array NodeId)
    (kidsMap : Std.TreeMap Nat (Array NodeId))
    (parentOf : Std.TreeMap Nat Nat) :
    Std.TreeMap Nat (Array NodeId) × Std.TreeMap Nat Nat :=
  match f with
  | .nil =>
      let kidsMap := if acc.isEmpty then kidsMap else kidsMap.insert pKey acc
      (kidsMap, parentOf)
  | .node (id, _) kids rest =>
      let acc := acc.push id
      let parentOf := parentOf.insert id.serial pKey
      let (kidsMap, parentOf) := indexSiblings (id.serial + 1) kids #[] kidsMap parentOf
      indexSiblings pKey rest acc kidsMap parentOf

private def collectRootIdsArr (f : HostForest) (acc : Array NodeId) : Array NodeId :=
  match f with
  | .nil => acc
  | .node (id, _) _ rest => collectRootIdsArr rest (acc.push id)

private def arrayEq (a b : Array NodeId) : Bool :=
  if a.size != b.size then false
  else
    let rec go (rem i : Nat) : Bool :=
      match rem with
      | 0 => true
      | rem + 1 =>
          match a[i]?, b[i]? with
          | some x, some y => if x == y then go rem (i + 1) else false
          | _, _ => false
    go a.size 0

private def commonPrefixLen (a b : Array NodeId) : Nat :=
  let limit := min a.size b.size
  let rec go (rem i : Nat) : Nat :=
    match rem with
    | 0 => i
    | rem + 1 =>
        match a[i]?, b[i]? with
        | some x, some y => if x == y then go rem (i + 1) else i
        | _, _ => i
  go limit 0

private def commonSuffixLen (a b : Array NodeId) (prefixLen : Nat) : Nat :=
  let remA := a.size - prefixLen
  let remB := b.size - prefixLen
  let limit := min remA remB
  let rec go (rem s : Nat) : Nat :=
    match rem with
    | 0 => s
    | rem + 1 =>
        match a[a.size - 1 - s]?, b[b.size - 1 - s]? with
        | some x, some y => if x == y then go rem (s + 1) else s
        | _, _ => s
  go limit 0

private def lowerBound (tails : Array Nat) (v : Nat) : Nat :=
  let rec go (fuel : Nat) (lo hi : Nat) : Nat :=
    match fuel with
    | 0 => lo
    | fuel + 1 =>
        if lo < hi then
          let mid := (lo + hi) / 2
          match tails[mid]? with
          | some tv =>
              if tv < v then go fuel (mid + 1) hi
              else go fuel lo mid
          | none => lo
        else lo
  go 64 0 tails.size

private def bitAdd (bit : Array Nat) (idx : Nat) : Array Nat :=
  let rec go (fuel : Nat) (b : Array Nat) (i : Nat) : Array Nat :=
    match fuel with
    | 0 => b
    | fuel + 1 =>
        if h : i < b.size then
          if i == 0 then b
          else
            let b' := b.set i (b[i] + 1)
            let lowbit := i - (i &&& (i - 1))
            go fuel b' (i + lowbit)
        else b
  go 64 bit idx

private def bitPrefixSum (bit : Array Nat) (k : Nat) : Nat :=
  let rec go (fuel : Nat) (i : Nat) (acc : Nat) : Nat :=
    match fuel with
    | 0 => acc
    | fuel + 1 =>
        if i == 0 then acc
        else
          let acc' := match bit[i]? with
            | some v => acc + v
            | none => acc
          go fuel (i &&& (i - 1)) acc'
  go 64 k 0

private def markLis (prevIdx : Array (Option Nat)) (start : Option Nat)
    (inLis : Array Bool) : Array Bool :=
  let rec go (fuel : Nat) (cur : Option Nat) (marks : Array Bool) : Array Bool :=
    match fuel, cur with
    | 0, _ => marks
    | _, none => marks
    | fuel + 1, some idx =>
        let marks' := marks.setIfInBounds idx true
        let next := prevIdx[idx]?.join
        go fuel next marks'
  go prevIdx.size start inLis

private def filterCurr (rawCurr : Array NodeId) (parentOf : Std.TreeMap Nat Nat)
    (pKey : Nat) : Array NodeId :=
  let rec go (rem i : Nat) (out : Array NodeId) : Array NodeId :=
    match rem with
    | 0 => out
    | rem + 1 =>
        let out' := match rawCurr[i]? with
          | some id => if parentOf.getD id.serial pKey == pKey then out.push id else out
          | none => out
        go rem (i + 1) out'
  go rawCurr.size 0 (Array.mkEmpty rawCurr.size)

private def emitFreshSlice (parent : Option NodeId) (pKey pref : Nat)
    (targetKids : Array NodeId) (rem j : Nat)
    (pOf : Std.TreeMap Nat Nat) (outOps : Array Host.Op) :
    Std.TreeMap Nat Nat × Array Host.Op :=
  match rem with
  | 0 => (pOf, outOps)
  | rem + 1 =>
      match targetKids[pref + j]? with
      | some id =>
          emitFreshSlice parent pKey pref targetKids rem (j - 1)
            (pOf.insert id.serial pKey) (outOps.push (.place id parent pref))
      | none =>
          emitFreshSlice parent pKey pref targetKids rem (j - 1) pOf outOps

private def buildOldPosMap (curr : Array NodeId) (pref : Nat) :
    Nat → Nat → Std.TreeMap Nat Nat → Std.TreeMap Nat Nat
  | 0, _, m => m
  | rem + 1, i, m =>
      let m' := match curr[pref + i]? with
        | some id => m.insert id.serial i
        | none => m
      buildOldPosMap curr pref rem (i + 1) m'

private def buildLisState (targetKids : Array NodeId) (pref : Nat)
    (oldPosMap : Std.TreeMap Nat Nat) :
    Nat → Nat → Array (Option Nat) → Array Nat → Array Nat → Array (Option Nat) →
    Array (Option Nat) × Array Nat × Array (Option Nat)
  | 0, _, targetOldPos, _, tailsIdx, prevIdx => (targetOldPos, tailsIdx, prevIdx)
  | rem + 1, j, targetOldPos, tailsVal, tailsIdx, prevIdx =>
      let oldP := match targetKids[pref + j]? with
        | some id => oldPosMap[id.serial]?
        | none => none
      let targetOldPos := targetOldPos.push oldP
      match oldP with
      | none =>
          buildLisState targetKids pref oldPosMap rem (j + 1)
            targetOldPos tailsVal tailsIdx prevIdx
      | some v =>
          let pos := lowerBound tailsVal v
          let prevIdx := if pos > 0 then prevIdx.setIfInBounds j (tailsIdx[pos - 1]?) else prevIdx
          let (tailsVal, tailsIdx) :=
            if pos < tailsVal.size then
              (tailsVal.setIfInBounds pos v, tailsIdx.setIfInBounds pos j)
            else
              (tailsVal.push v, tailsIdx.push j)
          buildLisState targetKids pref oldPosMap rem (j + 1)
            targetOldPos tailsVal tailsIdx prevIdx

private def emitLisMoves (parent : Option NodeId) (pKey pref : Nat)
    (targetKids : Array NodeId) (targetOldPos : Array (Option Nat))
    (inLis : Array Bool) :
    Nat → Nat → Array Nat → Nat → Std.TreeMap Nat Nat → Array Host.Op →
    Std.TreeMap Nat Nat × Array Host.Op
  | 0, _, _, _, pOf, outOps => (pOf, outOps)
  | rem + 1, j, removedBit, nextLisOldPos, pOf, outOps =>
      if inLis.getD j false then
        let nextLisOldPos' := match targetOldPos[j]?.join with
          | some oldP => oldP
          | none => nextLisOldPos
        emitLisMoves parent pKey pref targetKids targetOldPos inLis
          rem (j - 1) removedBit nextLisOldPos' pOf outOps
      else
        match targetKids[pref + j]? with
        | some id =>
            let removedBit' := match targetOldPos[j]?.join with
              | some oldP => bitAdd removedBit (oldP + 1)
              | none => removedBit
            let aliveBefore := nextLisOldPos - bitPrefixSum removedBit' nextLisOldPos
            emitLisMoves parent pKey pref targetKids targetOldPos inLis
              rem (j - 1) removedBit' nextLisOldPos
              (pOf.insert id.serial pKey)
              (outOps.push (.place id parent (pref + aliveBefore)))
        | none =>
            emitLisMoves parent pKey pref targetKids targetOldPos inLis
              rem (j - 1) removedBit nextLisOldPos pOf outOps

private def planSiblings (parent : Option NodeId) (targetKids : Array NodeId)
    (kidsMap : Std.TreeMap Nat (Array NodeId))
    (parentOf : Std.TreeMap Nat Nat)
    (ops : Array Host.Op) : Std.TreeMap Nat Nat × Array Host.Op :=
  if targetKids.isEmpty then
    (parentOf, ops)
  else
    let pKey := parentKey parent
    let rawCurr := kidsMap.getD pKey #[]
    let curr := filterCurr rawCurr parentOf pKey
    if arrayEq curr targetKids then
      (parentOf, ops)
    else
      let pref := commonPrefixLen curr targetKids
      let suff := commonSuffixLen curr targetKids pref
      let currMidLen := curr.size - pref - suff
      let targetMidLen := targetKids.size - pref - suff
      if targetMidLen == 0 then
        (parentOf, ops)
      else if currMidLen == 0 then
        emitFreshSlice parent pKey pref targetKids targetMidLen (targetMidLen - 1) parentOf ops
      else
        let oldPosMap := buildOldPosMap curr pref currMidLen 0 {}
        let (targetOldPos, tailsIdx, prevIdx) :=
          buildLisState targetKids pref oldPosMap targetMidLen 0
            (Array.mkEmpty targetMidLen) #[] #[] (Array.replicate targetMidLen none)
        let lastLis := if tailsIdx.isEmpty then none else tailsIdx[tailsIdx.size - 1]?
        let inLis := markLis prevIdx lastLis (Array.replicate targetMidLen false)
        let removedBit := Array.replicate (currMidLen + 1) 0
        emitLisMoves parent pKey pref targetKids targetOldPos inLis
          targetMidLen (targetMidLen - 1) removedBit currMidLen parentOf ops

private def planChildren (target : HostForest)
    (kidsMap : Std.TreeMap Nat (Array NodeId))
    (parentOf : Std.TreeMap Nat Nat)
    (ops : Array Host.Op) : Std.TreeMap Nat Nat × Array Host.Op :=
  match target with
  | .nil => (parentOf, ops)
  | .node (id, _) kids rest =>
      let targetKids := collectRootIdsArr kids #[]
      let (parentOf, ops) := planSiblings (some id) targetKids kidsMap parentOf ops
      let (parentOf, ops) := planChildren kids kidsMap parentOf ops
      planChildren rest kidsMap parentOf ops

end FastPlanner

/-- Untrusted pure Lean indexed + LIS placement planner.
    Generates a candidate list of `Host.Op.place` operations to transform
    `base.forest` into `target.forest`. -/
def planPlacement (base target : HState) : List Host.Op :=
  let (kidsMap, parentOf) := FastPlanner.indexSiblings 0 base.forest #[] {} {}
  let (parentOf, ops) := FastPlanner.planChildren target.forest kidsMap parentOf #[]
  let targetRoots := FastPlanner.collectRootIdsArr target.forest #[]
  let (_, ops) := FastPlanner.planSiblings none targetRoots kidsMap parentOf ops
  ops.toList

end Lakeport.Host.Renderer
