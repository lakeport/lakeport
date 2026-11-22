import LakeportHost.Renderer.Diff.FastPlacement

namespace Lakeport.Host.Renderer
open HostForest

def PlacementInvariant (s target : HState) : Prop :=
  HValid s ∧ s.epoch = target.epoch ∧ s.nextId = target.nextId ∧
  s.capacity = target.capacity ∧
  (∀ id, s.forest.contains id = target.forest.contains id) ∧
  (∀ id, s.forest.propsOf id = target.forest.propsOf id) ∧
  (∀ parent child, DirectEdge s.forest parent child →
    DirectEdge target.forest parent child)

theorem compatible_base_invariant (old new after : HState)
    (hc : Compatible old new)
    (hrun : runBatch old
      (removeAbsent old.forest new.forest ++
        createFresh old.forest new.forest ++ setKept old.forest new.forest) =
      .ok after) : PlacementInvariant after new := by
  obtain ⟨result, hresult, hlabels, hepoch, hnext, hcap, hcontains,
    _, _⟩ := compatible_base_setters_success old new hc
  rw [hrun] at hresult
  cases hresult
  have hvafter : HValid after := runBatch_valid old after _ hc.1 hrun
  exact ⟨hvafter, hepoch, hnext, hcap, hcontains,
    propsOf_eq_of_target_labels after new hc.2.1 hcontains hlabels,
    compatible_base_setters_edges old new after hc hrun⟩

theorem place_root_preserves_invariant (s next target : HState)
    (id : NodeId) (index : Nat)
    (hinv : PlacementInvariant s target)
    (h : runOp s (.place id none index) = .ok next) :
    PlacementInvariant next target := by
  rcases hinv with ⟨hv, hepoch, hnext, hcap, hcontains, hprops, hedges⟩
  obtain ⟨he, hn, hc, hids⟩ :=
    runOp_place_state_frame s next id none index h
  refine ⟨runOp_valid s next (.place id none index) hv h,
    he.trans hepoch, hn.trans hnext, hc.trans hcap, ?_, ?_,
    place_root_preserves_target_edges s next target.forest id index hv hedges h⟩
  · intro q
    exact (hids q).trans (hcontains q)
  · intro q
    exact (runOp_place_propsOf s next id none index hv h q).trans (hprops q)

theorem place_below_preserves_invariant (s next target : HState)
    (id parent : NodeId) (index : Nat)
    (hinv : PlacementInvariant s target)
    (htarget : DirectEdge target.forest parent id)
    (h : runOp s (.place id (some parent) index) = .ok next) :
    PlacementInvariant next target := by
  rcases hinv with ⟨hv, hepoch, hnext, hcap, hcontains, hprops, hedges⟩
  obtain ⟨he, hn, hc, hids⟩ :=
    runOp_place_state_frame s next id (some parent) index h
  refine ⟨runOp_valid s next (.place id (some parent) index) hv h,
    he.trans hepoch, hn.trans hnext, hc.trans hcap, ?_, ?_,
    place_below_preserves_target_edges s next target.forest id parent index
      hv hedges htarget h⟩
  · intro q
    exact (hids q).trans (hcontains q)
  · intro q
    exact (runOp_place_propsOf s next id (some parent) index hv h q).trans
      (hprops q)

theorem place_root_preserves_exact_other_kids (s next target : HState)
    (id q : NodeId) (index : Nat)
    (hinv : PlacementInvariant s target)
    (htargetValid : HValid target)
    (hroot : id ∈ target.forest.rootIds)
    (hexact : s.forest.kidsOf q = target.forest.kidsOf q)
    (h : runOp s (.place id none index) = .ok next) :
    next.forest.kidsOf q = target.forest.kidsOf q := by
  obtain ⟨rem, single, hd, hinside⟩ :=
    HostForest.runOp_place_inside s next id none index hinv.1 h
  by_cases hq : q ∈ single.ids
  · exact (hinside q hq).trans hexact
  · obtain ⟨rem', single', hd', houtside⟩ :=
      runOp_place_root_otherKids s next id index hinv.1 h
    rw [hd] at hd'
    cases hd'
    have hf := houtside q hq
    rw [hf, hexact]
    cases ht : target.forest.kidsOf q with
    | none => rfl
    | some xs =>
      have hnot := HostForest.root_not_in_kids target.forest q id xs
        htargetValid.2.1 hroot ht
      simp [ht, List.erase_of_not_mem hnot]

theorem place_below_preserves_exact_other_kids (s next target : HState)
    (id parent q : NodeId) (index : Nat)
    (hinv : PlacementInvariant s target)
    (htargetValid : HValid target)
    (hedge : DirectEdge target.forest parent id)
    (hneq : q ≠ parent)
    (hexact : s.forest.kidsOf q = target.forest.kidsOf q)
    (h : runOp s (.place id (some parent) index) = .ok next) :
    next.forest.kidsOf q = target.forest.kidsOf q := by
  obtain ⟨rem, single, hd, hinside⟩ :=
    HostForest.runOp_place_inside s next id (some parent) index hinv.1 h
  by_cases hq : q ∈ single.ids
  · exact (hinside q hq).trans hexact
  · obtain ⟨rem', single', prior, hd', _, _, _, houtside⟩ :=
      runOp_place_below_targetKids s next id parent index hinv.1 h
    rw [hd] at hd'
    cases hd'
    have hf := houtside q hneq hq
    rw [hf, hexact]
    cases ht : target.forest.kidsOf q with
    | none => rfl
    | some xs =>
      have hnot := HostForest.other_parent_not_in_kids target.forest
        parent q id xs htargetValid.2.1 hedge hneq ht
      simp [ht, List.erase_of_not_mem hnot]

def HostForest.siblingsAt (f : HostForest) (parent : Option NodeId) : List NodeId :=
  match parent with
  | none => f.rootIds
  | some id => (f.kidsOf id).getD []

theorem HostForest.siblingsAt_nodup (f : HostForest) (parent : Option NodeId)
    (hnodup : f.ids.Nodup) : (f.siblingsAt parent).Nodup := by
  cases parent with
  | none => exact HostForest.rootIds_nodup f hnodup
  | some p =>
    cases h : f.kidsOf p with
    | none => simp [siblingsAt, h]
    | some xs =>
      simpa [siblingsAt, h] using HostForest.kidsOf_nodup f p hnodup xs h

theorem erase_preserves_prefix (xs pre : List NodeId) (id : NodeId)
    (hprefix : xs.take pre.length = pre) (hnot : id ∉ pre) :
    (xs.erase id).take pre.length = pre := by
  have hsplit : xs = pre ++ xs.drop pre.length := by
    calc
      xs = xs.take pre.length ++ xs.drop pre.length :=
        (List.take_append_drop pre.length xs).symm
      _ = pre ++ xs.drop pre.length := by rw [hprefix]
  rw [hsplit, List.erase_append_right _ hnot]
  simp

theorem insert_extends_prefix (xs pre : List NodeId) (id : NodeId)
    (hprefix : xs.take pre.length = pre)
    (_hle : pre.length ≤ xs.length) :
    ((xs.take pre.length ++ id :: xs.drop pre.length).take
      (pre.length + 1)) = pre ++ [id] := by
  rw [hprefix]
  simp [List.take_append, List.take_of_length_le]

theorem list_eq_of_prefix_subset_nodup (xs target : List NodeId)
    (hnodup : xs.Nodup) (hsub : xs ⊆ target)
    (hprefix : xs.take target.length = target) : xs = target := by
  have hle := hnodup.length_le_of_subset hsub
  calc
    xs = xs.take target.length := (List.take_of_length_le hle).symm
    _ = target := hprefix

theorem place_target_success (s target : HState) (parent : Option NodeId)
    (id : NodeId) (pre : List NodeId)
    (hinv : PlacementInvariant s target) (htargetValid : HValid target)
    (hmem : id ∈ target.forest.siblingsAt parent)
    (hprefix : (s.forest.siblingsAt parent).take pre.length = pre)
    (hnot : id ∉ pre) :
    ∃ next, runOp s (.place id parent pre.length) = .ok next ∧
      PlacementInvariant next target ∧
      (next.forest.siblingsAt parent).take (pre.length + 1) = pre ++ [id] := by
  have hv := hinv.1
  have hcontains := hinv.2.2.2.2.1
  have hprops := hinv.2.2.2.2.2.1
  have hedges := hinv.2.2.2.2.2.2
  cases parent with
  | none =>
    have htargetMem : id ∈ target.forest.ids :=
      HostForest.rootIds_mem_ids target.forest id (by simpa [HostForest.siblingsAt] using hmem)
    have hsMem : id ∈ s.forest.ids := by
      have ht : target.forest.contains id = true := by
        simpa [HostForest.contains] using htargetMem
      have hs : s.forest.contains id = true := by rw [hcontains]; exact ht
      simpa [HostForest.contains] using hs
    have hp : s.forest.rootIds.take pre.length = pre := by
      simpa [HostForest.siblingsAt] using hprefix
    have he := erase_preserves_prefix s.forest.rootIds pre id hp hnot
    have hle : pre.length ≤ (s.forest.rootIds.erase id).length := by
      have hl := congrArg List.length he
      simp only [List.length_take] at hl
      omega
    obtain ⟨next, hrun⟩ := runOp_place_root_success s id pre.length hv hsMem hle
    have hnext := runOp_place_root_rootIds s next id pre.length hv hrun
    have hprefixNext :
        (next.forest.siblingsAt none).take (pre.length + 1) = pre ++ [id] := by
      simpa [HostForest.siblingsAt, hnext] using
        insert_extends_prefix (s.forest.rootIds.erase id) pre id he hle
    exact ⟨next, hrun,
      place_root_preserves_invariant s next target id pre.length hinv hrun,
      hprefixNext⟩
  | some p =>
    cases htKids : target.forest.kidsOf p with
    | none => simp [HostForest.siblingsAt, htKids] at hmem
    | some targetKids =>
      have hm : id ∈ targetKids := by
        simpa [HostForest.siblingsAt, htKids] using hmem
      have hedge := HostForest.directEdge_of_kidsOf_mem target.forest p id
        targetKids htKids hm
      have htargetParent : p ∈ target.forest.ids :=
        HostForest.directEdge_parent_mem target.forest p id hedge
      have htargetChild : id ∈ target.forest.ids :=
        HostForest.directEdge_child_mem target.forest p id hedge
      have hsParent : p ∈ s.forest.ids := by
        have ht : target.forest.contains p = true := by
          simpa [HostForest.contains] using htargetParent
        have hs : s.forest.contains p = true := by rw [hcontains]; exact ht
        simpa [HostForest.contains] using hs
      have hsChild : id ∈ s.forest.ids := by
        have ht : target.forest.contains id = true := by
          simpa [HostForest.contains] using htargetChild
        have hs : s.forest.contains id = true := by rw [hcontains]; exact ht
        simpa [HostForest.contains] using hs
      obtain ⟨before, hbefore⟩ := HostForest.kidsOf_some_of_mem_ids s.forest p hsParent
      have hp : before.take pre.length = pre := by
        simpa [HostForest.siblingsAt, hbefore] using hprefix
      have he := erase_preserves_prefix before pre id hp hnot
      have hle : pre.length ≤ (before.erase id).length := by
        have hl := congrArg List.length he
        simp only [List.length_take] at hl
        omega
      obtain ⟨remaining, single, hdet⟩ :=
        HostForest.detach_some_of_mem_ids s.forest id hsChild
      have houtside := HostForest.detach_parent_outside_of_target_edges
        s.forest target.forest remaining single id p htargetValid.2.1
        hedges hedge hdet
      obtain ⟨parentProps, hgroupTarget, hcap⟩ := HostForest.propsOf_capable_of_directEdge
        target.forest p id htargetValid.2.2.2 htargetValid.2.1 hedge
      have hgroup : s.forest.propsOf p = some parentProps := by
        rw [hprops]
        exact hgroupTarget
      obtain ⟨next, hrun⟩ := runOp_place_below_success s id p pre.length
        remaining single before hv hdet houtside ⟨parentProps, hgroup, hcap⟩ hbefore hle
      have hnext := runOp_place_below_kids_eq s next id p pre.length before
        hv hbefore hrun
      have hprefixNext :
          (next.forest.siblingsAt (some p)).take (pre.length + 1) =
            pre ++ [id] := by
        simpa [HostForest.siblingsAt, hnext] using
          insert_extends_prefix (before.erase id) pre id he hle
      exact ⟨next, hrun,
        place_below_preserves_invariant s next target id p pre.length
          hinv hedge hrun, hprefixNext⟩

/-- Fix a sibling list from left to right. A move uses the index after detach,
    precisely as Host.Op.place specifies. Simulation here is used only to
    compute later move positions; it does not certify a failed diff. -/
def fixList (s : HState) (parent : Option NodeId) :
    Nat → List NodeId → Except Host.HostErr (HState × List Host.Op)
  | _, [] => .ok (s, [])
  | index, id :: ids => do
      let current := s.forest.siblingsAt parent
      if current[index]? == some id then
        let (done, tail) ← fixList s parent (index + 1) ids
        pure (done, tail)
      else
        let op := Host.Op.place id parent index
        let moved ← runOp s op
        let (done, tail) ← fixList moved parent (index + 1) ids
        pure (done, op :: tail)

theorem fixList_success (target s : HState) (parent : Option NodeId)
    (done todo : List NodeId)
    (htargetValid : HValid target) (hinv : PlacementInvariant s target)
    (htarget : target.forest.siblingsAt parent = done ++ todo)
    (hnodup : (target.forest.siblingsAt parent).Nodup)
    (hprefix : (s.forest.siblingsAt parent).take done.length = done) :
    ∃ next ops, fixList s parent done.length todo = .ok (next, ops) ∧
      PlacementInvariant next target ∧
      (next.forest.siblingsAt parent).take (done ++ todo).length =
        done ++ todo := by
  induction todo generalizing s done with
  | nil =>
    exact ⟨s, [], rfl, hinv, by simpa using hprefix⟩
  | cons id rest ih =>
    have hnot : id ∉ done := by
      have hn : (done ++ id :: rest).Nodup := by simpa [htarget] using hnodup
      intro hm
      exact (List.nodup_append.mp hn).2.2 id hm id (by simp) rfl
    have hmem : id ∈ target.forest.siblingsAt parent := by
      rw [htarget]
      simp
    have htargetTail : target.forest.siblingsAt parent =
        (done ++ [id]) ++ rest := by
      simpa [List.append_assoc] using htarget
    by_cases heq : (s.forest.siblingsAt parent)[done.length]? = some id
    · obtain ⟨hlt, helem⟩ := List.getElem?_eq_some_iff.mp heq
      have hpref : (s.forest.siblingsAt parent).take (done ++ [id]).length =
          done ++ [id] := by
        simpa [List.take_succ_eq_append_getElem hlt, hprefix, helem]
      obtain ⟨next, ops, hfix, hInv, hfinal⟩ :=
        ih s (done ++ [id]) hinv htargetTail hpref
      refine ⟨next, ops, ?_, hInv, ?_⟩
      · simpa [fixList, heq, List.length_append] using hfix
      · simpa [List.append_assoc] using hfinal

    · obtain ⟨moved, hmove, hmInv, hpref⟩ :=
        place_target_success s target parent id done hinv htargetValid
          hmem hprefix hnot
      have hpref' : (moved.forest.siblingsAt parent).take
          (done ++ [id]).length = done ++ [id] := by
        simpa using hpref
      obtain ⟨next, ops, hfix, hInv, hfinal⟩ :=
        ih moved (done ++ [id]) hmInv htargetTail hpref'
      refine ⟨next, .place id parent done.length :: ops, ?_, hInv, ?_⟩
      · have hfix' : fixList moved parent (done.length + 1) rest =
            .ok (next, ops) := by simpa using hfix
        simp [fixList, heq, hmove, hfix',
          bind, Except.bind, Except.pure, pure, Pure.pure]
      · simpa [List.append_assoc] using hfinal

theorem fixList_exact_children (target s : HState) (parent : NodeId)
    (targetKids : List NodeId)
    (htargetValid : HValid target) (hinv : PlacementInvariant s target)
    (htarget : target.forest.kidsOf parent = some targetKids) :
    ∃ next ops, fixList s (some parent) 0 targetKids = .ok (next, ops) ∧
      PlacementInvariant next target ∧
      next.forest.kidsOf parent = some targetKids := by
  have htargetSib : target.forest.siblingsAt (some parent) = targetKids := by
    simp [HostForest.siblingsAt, htarget]
  have hnodup := HostForest.siblingsAt_nodup target.forest (some parent)
    htargetValid.2.1
  obtain ⟨next, ops, hrun, hinvNext, hprefix⟩ :=
    fixList_success target s (some parent) [] targetKids htargetValid hinv
      (by simpa using htargetSib) hnodup (by simp)
  have htargetParent := HostForest.kidsOf_parent_mem_ids target.forest parent
    targetKids htarget
  have hnextParent : parent ∈ next.forest.ids := by
    have ht : target.forest.contains parent = true := by
      simpa [HostForest.contains] using htargetParent
    have hs : next.forest.contains parent = true := by
      rw [hinvNext.2.2.2.2.1]
      exact ht
    simpa [HostForest.contains] using hs
  obtain ⟨actual, hactual⟩ := HostForest.kidsOf_some_of_mem_ids
    next.forest parent hnextParent
  have hsub : actual ⊆ targetKids :=
    HostForest.kidsOf_subset_of_edges next.forest target.forest parent
      actual targetKids htargetValid.2.1 hinvNext.2.2.2.2.2.2
      hactual htarget
  have hactualNodup := HostForest.kidsOf_nodup next.forest parent
    hinvNext.1.2.1 actual hactual
  have hprefixActual : actual.take targetKids.length = targetKids := by
    simpa [HostForest.siblingsAt, hactual] using hprefix
  have heq := list_eq_of_prefix_subset_nodup actual targetKids
    hactualNodup hsub hprefixActual
  exact ⟨next, ops, by simpa using hrun, hinvNext, by simpa [heq] using hactual⟩

theorem fixList_preserves_exact_other_kids
    (target s next : HState) (parent : Option NodeId)
    (q : NodeId) (index : Nat) (todo : List NodeId) (ops : List Host.Op)
    (htargetValid : HValid target) (hinv : PlacementInvariant s target)
    (hsub : todo ⊆ target.forest.siblingsAt parent)
    (hneq : parent ≠ some q)
    (hexact : s.forest.kidsOf q = target.forest.kidsOf q)
    (hrun : fixList s parent index todo = .ok (next, ops)) :
    next.forest.kidsOf q = target.forest.kidsOf q := by
  induction todo generalizing s next index ops with
  | nil =>
    simp [fixList] at hrun
    exact hrun.1 ▸ hexact
  | cons id rest ih =>
    have hmem : id ∈ target.forest.siblingsAt parent :=
      hsub (List.mem_cons_self ..)
    have hsubRest : rest ⊆ target.forest.siblingsAt parent := by
      intro x hx
      exact hsub (List.mem_cons_of_mem id hx)
    by_cases heq : (s.forest.siblingsAt parent)[index]? = some id
    · simp [fixList, heq] at hrun
      cases ht : fixList s parent (index + 1) rest with
      | error e => simp [ht] at hrun
      | ok pair =>
        obtain ⟨after, tail⟩ := pair
        simp [ht] at hrun
        rcases hrun with ⟨rfl, rfl⟩
        exact ih s after (index + 1) tail hinv hsubRest hexact ht
    · simp [fixList, heq] at hrun
      cases hm : runOp s (.place id parent index) with
      | error e => simp [hm, bind, Except.bind] at hrun
      | ok moved =>
        cases ht : fixList moved parent (index + 1) rest with
        | error e =>
          simp [hm, ht, bind, Except.bind, Functor.map, Except.map] at hrun
        | ok pair =>
          obtain ⟨after, tail⟩ := pair
          simp [hm, ht, bind, Except.bind, Functor.map, Except.map] at hrun
          rcases hrun with ⟨rfl, rfl⟩
          cases parent with
          | none =>
            have hroot : id ∈ target.forest.rootIds := by
              simpa [HostForest.siblingsAt] using hmem
            have hInvMoved := place_root_preserves_invariant s moved target id
              index hinv hm
            have hfixed := place_root_preserves_exact_other_kids
              s moved target id q index hinv htargetValid hroot hexact hm
            exact ih moved after (index + 1) tail hInvMoved hsubRest
              hfixed ht
          | some p =>
            cases hk : target.forest.kidsOf p with
            | none => simp [HostForest.siblingsAt, hk] at hmem
            | some xs =>
              have hkid : id ∈ xs := by
                simpa [HostForest.siblingsAt, hk] using hmem
              have hedge := HostForest.directEdge_of_kidsOf_mem
                target.forest p id xs hk hkid
              have hpneq : q ≠ p := by
                intro heq'
                exact hneq (by simp [heq'])
              have hInvMoved := place_below_preserves_invariant s moved
                target id p index hinv hedge hm
              have hfixed := place_below_preserves_exact_other_kids
                s moved target id p q index hinv htargetValid hedge hpneq
                  hexact hm
              exact ih moved after (index + 1) tail hInvMoved hsubRest
                hfixed ht

/-- Visit parent child lists in target preorder, then root siblings last. -/
def fixChildren (s : HState) (target : HostForest) :
    Except Host.HostErr (HState × List Host.Op) := do
  match target with
  | .nil => pure (s, [])
  | .node (id, _) kids rest =>
      let (afterOwn, ownOps) ← fixList s (some id) 0 (HostForest.rootIds kids)
      let (afterKids, kidOps) ← fixChildren afterOwn kids
      let (afterRest, restOps) ← fixChildren afterKids rest
      pure (afterRest, ownOps ++ kidOps ++ restOps)

theorem fixChildren_success_acc (target s : HState)
    (sub : HostForest) (done : List NodeId)
    (htargetValid : HValid target) (hinv : PlacementInvariant s target)
    (hsubNodup : sub.ids.Nodup)
    (hlookup : ∀ q ∈ sub.ids,
      target.forest.kidsOf q = sub.kidsOf q)
    (hfixed : ∀ q ∈ done,
      s.forest.kidsOf q = target.forest.kidsOf q)
    (hdisj : ∀ q ∈ done, q ∉ sub.ids) :
    ∃ next ops, fixChildren s sub = .ok (next, ops) ∧
      PlacementInvariant next target ∧
      ∀ q ∈ done ++ sub.ids,
        next.forest.kidsOf q = target.forest.kidsOf q := by
  induction sub generalizing s done with
  | nil =>
    refine ⟨s, [], rfl, hinv, ?_⟩
    simpa [HostForest.ids, Forest.labels] using hfixed
  | node a kids rest hk hr =>
    have hn : (a.1 :: (HostForest.ids kids ++ HostForest.ids rest)).Nodup := by
      simpa [HostForest.ids, Forest.labels, List.map_append] using hsubNodup
    obtain ⟨hhead, htail⟩ := List.nodup_cons.mp hn
    obtain ⟨hkn, hrn, hkrDisj⟩ := List.nodup_append.mp htail
    have hrootMem : a.1 ∈ HostForest.ids (.node a kids rest) := by
      simp [HostForest.ids, Forest.labels, List.map_append]
    have htargetKids : target.forest.kidsOf a.1 =
        some (HostForest.rootIds kids) := by
      simpa [HostForest.kidsOf] using hlookup a.1 hrootMem
    obtain ⟨afterOwn, ownOps, hown, hInvOwn, hownExact⟩ :=
      fixList_exact_children target s a.1 (HostForest.rootIds kids)
        htargetValid hinv htargetKids
    have hdoneOwn : ∀ q ∈ done,
        afterOwn.forest.kidsOf q = target.forest.kidsOf q := by
      intro q hq
      have hneq : some a.1 ≠ some q := by
        intro heq
        have haq : q = a.1 := (Option.some.inj heq).symm
        have hnot := hdisj q hq
        exact hnot (haq ▸ hrootMem)
      exact fixList_preserves_exact_other_kids target s afterOwn
        (some a.1) q 0 (HostForest.rootIds kids) ownOps htargetValid
        hinv (by simp [HostForest.siblingsAt, htargetKids]) hneq
        (hfixed q hq) hown
    have hlookupKids : ∀ q ∈ HostForest.ids kids,
        target.forest.kidsOf q = HostForest.kidsOf kids q := by
      intro q hq
      have hmem : q ∈ HostForest.ids (.node a kids rest) := by
        have ht : q ∈ a.1 :: (HostForest.ids kids ++ HostForest.ids rest) :=
          List.mem_cons.mpr (Or.inr (List.mem_append.mpr (Or.inl hq)))
        simpa [HostForest.ids, Forest.labels, List.map_append] using ht
      exact (hlookup q hmem).trans
        (HostForest.kidsOf_node_kids_eq a kids rest q hsubNodup hq)
    have hfixedKids : ∀ q ∈ done ++ [a.1],
        afterOwn.forest.kidsOf q = target.forest.kidsOf q := by
      intro q hq
      rcases List.mem_append.mp hq with hd | ha
      · exact hdoneOwn q hd
      · have heq : q = a.1 := by simpa using ha
        subst q
        rw [htargetKids]
        exact hownExact
    have hdisjKids : ∀ q ∈ done ++ [a.1], q ∉ HostForest.ids kids := by
      intro q hq hkid
      rcases List.mem_append.mp hq with hd | ha
      · exact hdisj q hd (by
          have ht : q ∈ a.1 :: (HostForest.ids kids ++ HostForest.ids rest) :=
            List.mem_cons.mpr (Or.inr (List.mem_append.mpr (Or.inl hkid)))
          simpa [HostForest.ids, Forest.labels, List.map_append] using ht)
      · have heq : q = a.1 := by simpa using ha
        exact hhead (List.mem_append.mpr (Or.inl (heq ▸ hkid)))
    obtain ⟨afterKids, kidOps, hkRun, hInvKids, hkFixed⟩ :=
      hk afterOwn (done ++ [a.1]) hInvOwn hkn hlookupKids
        hfixedKids hdisjKids
    have hlookupRest : ∀ q ∈ HostForest.ids rest,
        target.forest.kidsOf q = HostForest.kidsOf rest q := by
      intro q hq
      have hmem : q ∈ HostForest.ids (.node a kids rest) := by
        have ht : q ∈ a.1 :: (HostForest.ids kids ++ HostForest.ids rest) :=
          List.mem_cons.mpr (Or.inr (List.mem_append.mpr (Or.inr hq)))
        simpa [HostForest.ids, Forest.labels, List.map_append] using ht
      exact (hlookup q hmem).trans
        (HostForest.kidsOf_node_rest_eq a kids rest q hsubNodup hq)
    have hdisjRest : ∀ q ∈ (done ++ [a.1]) ++ HostForest.ids kids,
        q ∉ HostForest.ids rest := by
      intro q hq hrest
      rcases List.mem_append.mp hq with hda | hkid
      · rcases List.mem_append.mp hda with hd | ha
        · exact hdisj q hd (by
            have ht : q ∈ a.1 :: (HostForest.ids kids ++ HostForest.ids rest) :=
              List.mem_cons.mpr (Or.inr (List.mem_append.mpr (Or.inr hrest)))
            simpa [HostForest.ids, Forest.labels, List.map_append] using ht)
        · have heq : q = a.1 := by simpa using ha
          exact hhead (List.mem_append.mpr (Or.inr (heq ▸ hrest)))
      · exact hkrDisj q hkid q hrest rfl
    obtain ⟨afterRest, restOps, hrRun, hInvRest, hrFixed⟩ :=
      hr afterKids ((done ++ [a.1]) ++ HostForest.ids kids)
        hInvKids hrn hlookupRest hkFixed hdisjRest
    refine ⟨afterRest, ownOps ++ kidOps ++ restOps, ?_, hInvRest, ?_⟩
    · simp [fixChildren, hown, hkRun, hrRun, bind, Except.bind,
        Except.pure, pure, Pure.pure, List.append_assoc]
    · intro q hq
      apply hrFixed q
      simpa [HostForest.ids, Forest.labels, List.map_append,
        List.append_assoc] using hq

theorem fixChildren_success (target s : HState)
    (htargetValid : HValid target) (hinv : PlacementInvariant s target) :
    ∃ next ops, fixChildren s target.forest = .ok (next, ops) ∧
      PlacementInvariant next target ∧
      ∀ q, next.forest.kidsOf q = target.forest.kidsOf q := by
  obtain ⟨next, ops, hrun, hInv, hfixed⟩ :=
    fixChildren_success_acc target s target.forest [] htargetValid hinv
      htargetValid.2.1 (by intro q _; rfl)
      (by intro q hq; cases hq) (by intro q hq; cases hq)
  refine ⟨next, ops, hrun, hInv, ?_⟩
  intro q
  by_cases hm : q ∈ target.forest.ids
  · exact hfixed q (by simpa using hm)
  · have htNone := HostForest.kidsOf_absent target.forest q hm
    have hsNot : q ∉ next.forest.ids := by
      intro hsMem
      have hs : next.forest.contains q = true := by
        simpa [HostForest.contains] using hsMem
      rw [hInv.2.2.2.2.1] at hs
      have ht : target.forest.contains q = false := by
        simpa [HostForest.contains] using hm
      simp [ht] at hs
    rw [HostForest.kidsOf_absent next.forest q hsNot, htNone]

theorem roots_subset_of_same_kids (s target : HState)
    (hv : HValid s) (htargetValid : HValid target)
    (hcontains : ∀ id, s.forest.contains id = target.forest.contains id)
    (hkids : ∀ id, s.forest.kidsOf id = target.forest.kidsOf id) :
    s.forest.rootIds ⊆ target.forest.rootIds := by
  intro id hroot
  by_cases htargetRoot : id ∈ target.forest.rootIds
  · exact htargetRoot
  · have hsMem := HostForest.rootIds_mem_ids s.forest id hroot
    have htMem : id ∈ target.forest.ids := by
      have hs : s.forest.contains id = true := by
        simpa [HostForest.contains] using hsMem
      rw [hcontains] at hs
      simpa [HostForest.contains] using hs
    obtain ⟨p, hedge⟩ := HostForest.nonroot_has_edge target.forest id
      htMem htargetRoot
    obtain ⟨xs, hlook, hchild⟩ := HostForest.kidsOf_of_directEdge
      target.forest p id htargetValid.2.1 hedge
    have hsLook : s.forest.kidsOf p = some xs := by rw [hkids]; exact hlook
    have hsEdge := HostForest.directEdge_of_kidsOf_mem s.forest p id xs
      hsLook hchild
    have hp := HostForest.parentOf_directEdge s.forest p id hv.2.1 hsEdge
    have hr := HostForest.parentOf_root s.forest id hv.2.1 hroot
    rw [hr] at hp
    cases hp

theorem finishPlacement (target s : HState)
    (htargetValid : HValid target) (hinv : PlacementInvariant s target)
    (hkids : ∀ q, s.forest.kidsOf q = target.forest.kidsOf q) :
    ∃ ops, fixList s none 0 target.forest.rootIds = .ok (target, ops) := by
  have hrootNodup := HostForest.siblingsAt_nodup target.forest none
    htargetValid.2.1
  obtain ⟨next, ops, hrun, hInvNext, hprefix⟩ :=
    fixList_success target s none [] target.forest.rootIds htargetValid
      hinv (by simp [HostForest.siblingsAt]) hrootNodup (by simp)
  have hkidsNext : ∀ q, next.forest.kidsOf q = target.forest.kidsOf q := by
    intro q
    exact fixList_preserves_exact_other_kids target s next none q 0
      target.forest.rootIds ops htargetValid hinv
      (by intro x hx; simpa [HostForest.siblingsAt] using hx)
      (by simp) (hkids q) hrun
  have hrootSub := roots_subset_of_same_kids next target hInvNext.1
    htargetValid hInvNext.2.2.2.2.1 hkidsNext
  have hrootEq : next.forest.rootIds = target.forest.rootIds :=
    list_eq_of_prefix_subset_nodup next.forest.rootIds target.forest.rootIds
      (HostForest.rootIds_nodup next.forest hInvNext.1.2.1)
      hrootSub (by simpa [HostForest.siblingsAt] using hprefix)
  have hforest : next.forest = target.forest :=
    HostForest.ext_of_observations next.forest target.forest
      hInvNext.1.2.1 htargetValid.2.1 hrootEq hkidsNext
      hInvNext.2.2.2.2.2.1
  have hstate : next = target := by
    cases next with
    | mk ep ni cap f =>
      cases target with
      | mk tep tni tcap tf =>
        simp only at hInvNext hforest
        cases hInvNext.2.1
        cases hInvNext.2.2.1
        cases hInvNext.2.2.2.1
        cases hforest
        rfl
  exact ⟨ops, by simpa [hstate] using hrun⟩

/-- Reference left-to-right placement path (retained as proved fallback and oracle). -/
def placeReference (base target : HState) : Except Host.HostErr (HState × List Host.Op) := do
  let (afterChildren, childOps) ← fixChildren base target.forest
  let (done, rootOps) ← fixList afterChildren none 0 target.forest.rootIds
  pure (done, childOps ++ rootOps)

/-- Validated placement wrapper parameterized over any candidate planner.
    Only batches admitted by `validatePlacement` are issued; any rejected batch
    falls back to the proved Lean reference `placeReference`. -/
def placeWithFallbackWith (planner : HState → HState → List Host.Op)
    (base target : HState) : Except Host.HostErr (HState × List Host.Op) :=
  let cand := planner base target
  match validatePlacement base target cand with
  | some done => .ok (done, cand)
  | none => placeReference base target

/-- Active placement path using the indexed/LIS planner gated by `validatePlacement`. -/
def placeFast (base target : HState) : Except Host.HostErr (HState × List Host.Op) :=
  placeWithFallbackWith planPlacement base target

/-- Reference diff emitter using left-to-right placement (oracle/fallback reference). -/
def emitReference (old new : HState) : Except Host.HostErr (List Host.Op) := do
  let initial := removeAbsent old.forest new.forest ++
    createFresh old.forest new.forest ++ setKept old.forest new.forest
  let afterBase ← runBatch old initial
  let (_, placeOps) ← placeReference afterBase new
  pure (initial ++ placeOps)

def emit (old new : HState) : Except Host.HostErr (List Host.Op) := do
  let initial := removeAbsent old.forest new.forest ++
    createFresh old.forest new.forest ++ setKept old.forest new.forest
  let afterBase ← runBatch old initial
  let (_, placeOps) ← placeFast afterBase new
  pure (initial ++ placeOps)

/-- The list planner records the exact operations it successfully simulated. -/
theorem fixList_trace (s done : HState) (parent : Option NodeId)
    (index : Nat) (ids : List NodeId) (ops : List Host.Op)
    (h : fixList s parent index ids = .ok (done, ops)) :
    runBatch s ops = .ok done := by
  induction ids generalizing s index ops done with
  | nil =>
    simp only [fixList, Except.ok.injEq, Prod.mk.injEq] at h
    rcases h with ⟨rfl, rfl⟩
    rfl
  | cons id rest ih =>
    by_cases heq : (s.forest.siblingsAt parent)[index]? = some id
    · simp [fixList, heq] at h
      cases ht : fixList s parent (index + 1) rest with
      | error e => simp [ht] at h
      | ok value =>
        obtain ⟨next, tail⟩ := value
        simp [ht] at h
        rcases h with ⟨rfl, rfl⟩
        exact ih s next (index + 1) tail ht
    · simp [fixList, heq] at h
      cases hm : runOp s (.place id parent index) with
      | error e => simp [hm, bind, Except.bind] at h
      | ok moved =>
        cases ht : fixList moved parent (index + 1) rest with
        | error e => simp [hm, ht, bind, Except.bind, Functor.map, Except.map] at h
        | ok value =>
          obtain ⟨next, tail⟩ := value
          simp [hm, ht, bind, Except.bind, Functor.map, Except.map] at h
          rcases h with ⟨rfl, rfl⟩
          simpa [runBatch, hm, bind, Except.bind] using
            ih moved next (index + 1) tail ht

theorem fixList_only_places (s done : HState) (parent : Option NodeId)
    (index : Nat) (ids : List NodeId) (ops : List Host.Op)
    (h : fixList s parent index ids = .ok (done, ops)) :
    ∀ op ∈ ops, IsPlace op := by
  induction ids generalizing s index done ops with
  | nil =>
    simp [fixList] at h
    rcases h with ⟨_, rfl⟩
    simp
  | cons id rest ih =>
    by_cases heq : (s.forest.siblingsAt parent)[index]? = some id
    · simp [fixList, heq] at h
      cases ht : fixList s parent (index + 1) rest with
      | error e => simp [ht] at h
      | ok pair =>
        obtain ⟨next, tail⟩ := pair
        simp [ht] at h
        rcases h with ⟨rfl, rfl⟩
        exact ih s next (index + 1) tail ht
    · simp [fixList, heq] at h
      cases hm : runOp s (.place id parent index) with
      | error e => simp [hm, bind, Except.bind] at h
      | ok moved =>
        cases ht : fixList moved parent (index + 1) rest with
        | error e => simp [hm, ht, bind, Except.bind, Functor.map, Except.map] at h
        | ok pair =>
          obtain ⟨next, tail⟩ := pair
          simp [hm, ht, bind, Except.bind, Functor.map, Except.map] at h
          rcases h with ⟨rfl, rfl⟩
          intro op hop
          rcases List.mem_cons.mp hop with rfl | htail
          · trivial
          · exact ih moved next (index + 1) tail ht op htail

theorem fixList_exact_from (s : HState) (parent : Option NodeId)
    (index : Nat) (ids : List NodeId)
    (h : (s.forest.siblingsAt parent).drop index = ids) :
    fixList s parent index ids = .ok (s, []) := by
  induction ids generalizing index with
  | nil => rfl
  | cons id rest ih =>
    have hhead : (s.forest.siblingsAt parent)[index]? = some id := by
      have hh := congrArg (fun xs : List NodeId => xs[0]?) h
      simpa [List.getElem?_drop] using hh
    have htail : (s.forest.siblingsAt parent).drop (index + 1) = rest := by
      have hh := congrArg List.tail h
      simpa [List.tail_drop] using hh
    simpa [fixList, hhead] using ih (index + 1) htail

theorem fixChildren_trace (s done : HState) (target : HostForest)
    (ops : List Host.Op)
    (h : fixChildren s target = .ok (done, ops)) :
    runBatch s ops = .ok done := by
  induction target generalizing s done ops with
  | nil =>
    simp [fixChildren] at h
    rcases h with ⟨rfl, rfl⟩
    rfl
  | node a kids rest hk hr =>
    cases ho : fixList s (some a.1) 0 (HostForest.rootIds kids) with
    | error e => simp [fixChildren, ho, bind, Except.bind] at h
    | ok own =>
      obtain ⟨afterOwn, ownOps⟩ := own
      cases hc : fixChildren afterOwn kids with
      | error e => simp [fixChildren, ho, hc, bind, Except.bind] at h
      | ok child =>
        obtain ⟨afterKids, kidOps⟩ := child
        cases hr' : fixChildren afterKids rest with
        | error e => simp [fixChildren, ho, hc, hr', bind, Except.bind] at h
        | ok tail =>
          obtain ⟨afterRest, restOps⟩ := tail
          simp [fixChildren, ho, hc, hr', bind, Except.bind] at h
          rcases h with ⟨rfl, rfl⟩
          rw [runBatch_append]
          simp [runBatch_append,
            fixList_trace s afterOwn (some a.1) 0 _ ownOps ho,
            hk afterOwn afterKids kidOps hc,
            hr afterKids done restOps hr', Except.bind]

theorem fixChildren_only_places (s done : HState) (target : HostForest)
    (ops : List Host.Op)
    (h : fixChildren s target = .ok (done, ops)) :
    ∀ op ∈ ops, IsPlace op := by
  induction target generalizing s done ops with
  | nil =>
    simp [fixChildren] at h
    rcases h with ⟨_, rfl⟩
    simp
  | node a kids rest hk hr =>
    cases ho : fixList s (some a.1) 0 (HostForest.rootIds kids) with
    | error e => simp [fixChildren, ho, bind, Except.bind] at h
    | ok own =>
      obtain ⟨afterOwn, ownOps⟩ := own
      cases hc : fixChildren afterOwn kids with
      | error e => simp [fixChildren, ho, hc, bind, Except.bind] at h
      | ok child =>
        obtain ⟨afterKids, kidOps⟩ := child
        cases hr' : fixChildren afterKids rest with
        | error e => simp [fixChildren, ho, hc, hr', bind, Except.bind] at h
        | ok tail =>
          obtain ⟨afterRest, restOps⟩ := tail
          simp [fixChildren, ho, hc, hr', bind, Except.bind] at h
          rcases h with ⟨rfl, rfl⟩
          intro op hop
          rcases List.mem_append.mp hop with hown | htail
          · exact fixList_only_places s afterOwn (some a.1) 0 _ ownOps ho op hown
          · rcases List.mem_append.mp htail with hkids | hrest
            · exact hk afterOwn afterKids kidOps hc op hkids
            · exact hr afterKids done restOps hr' op hrest

theorem placeReference_trace (base target done : HState) (ops : List Host.Op)
    (h : placeReference base target = .ok (done, ops)) :
    runBatch base ops = .ok done := by
  unfold placeReference at h
  cases hc : fixChildren base target.forest with
  | error e => simp [hc, bind, Except.bind] at h
  | ok child =>
    obtain ⟨afterChildren, childOps⟩ := child
    cases hr : fixList afterChildren none 0 target.forest.rootIds with
    | error e => simp [hc, hr, bind, Except.bind] at h
    | ok root =>
      obtain ⟨res, rootOps⟩ := root
      simp [hc, hr, bind, Except.bind, pure, Pure.pure] at h
      rcases h with ⟨rfl, rfl⟩
      have hh := fixChildren_trace base afterChildren target.forest childOps hc
      have hrr := fixList_trace afterChildren done none 0 target.forest.rootIds rootOps hr
      rw [runBatch_append, hh]
      simpa [Except.bind] using hrr

theorem placeReference_only_places (base target done : HState) (ops : List Host.Op)
    (h : placeReference base target = .ok (done, ops)) :
    ∀ op ∈ ops, IsPlace op := by
  unfold placeReference at h
  cases hc : fixChildren base target.forest with
  | error e => simp [hc, bind, Except.bind] at h
  | ok child =>
    obtain ⟨afterChildren, childOps⟩ := child
    cases hr : fixList afterChildren none 0 target.forest.rootIds with
    | error e => simp [hc, hr, bind, Except.bind] at h
    | ok root =>
      obtain ⟨res, rootOps⟩ := root
      simp [hc, hr, bind, Except.bind, pure, Pure.pure] at h
      rcases h with ⟨rfl, rfl⟩
      intro op hop
      rcases List.mem_append.mp hop with hchild | hroot
      · exact fixChildren_only_places base afterChildren target.forest childOps hc op hchild
      · exact fixList_only_places afterChildren done none 0 target.forest.rootIds rootOps hr op hroot

theorem placeReference_success (base target : HState)
    (htargetValid : HValid target) (hinv : PlacementInvariant base target) :
    ∃ ops, placeReference base target = .ok (target, ops) := by
  obtain ⟨children, childOps, hchildren, hinvChildren, hkids⟩ :=
    fixChildren_success target base htargetValid hinv
  obtain ⟨rootOps, hroot⟩ :=
    finishPlacement target children htargetValid hinvChildren hkids
  refine ⟨childOps ++ rootOps, ?_⟩
  unfold placeReference
  simp [hchildren, hroot, bind, Except.bind, Except.pure, pure, Pure.pure]

theorem placeWithFallbackWith_trace (planner : HState → HState → List Host.Op)
    (base target done : HState) (ops : List Host.Op)
    (h : placeWithFallbackWith planner base target = .ok (done, ops)) :
    runBatch base ops = .ok done := by
  unfold placeWithFallbackWith at h
  dsimp at h
  cases hv : validatePlacement base target (planner base target) with
  | some res =>
    simp [hv] at h
    rcases h with ⟨rfl, rfl⟩
    exact (validatePlacement_sound base target res (planner base target) hv).2.1
  | none =>
    simp [hv] at h
    exact placeReference_trace base target done ops h

theorem placeWithFallbackWith_only_places (planner : HState → HState → List Host.Op)
    (base target done : HState) (ops : List Host.Op)
    (h : placeWithFallbackWith planner base target = .ok (done, ops)) :
    ∀ op ∈ ops, IsPlace op := by
  unfold placeWithFallbackWith at h
  dsimp at h
  cases hv : validatePlacement base target (planner base target) with
  | some res =>
    simp [hv] at h
    rcases h with ⟨rfl, rfl⟩
    exact (validatePlacement_sound base target res (planner base target) hv).1
  | none =>
    simp [hv] at h
    exact placeReference_only_places base target done ops h

theorem placeWithFallbackWith_reject_eq_reference
    (planner : HState → HState → List Host.Op) (base target : HState)
    (hrej : validatePlacement base target (planner base target) = none) :
    placeWithFallbackWith planner base target = placeReference base target := by
  unfold placeWithFallbackWith
  simp [hrej]

/-- For ANY untrusted candidate planner (including adversarial planners),
    `placeWithFallbackWith` always succeeds from a valid `PlacementInvariant`
    base state and reaches the exact `target` state using only `IsPlace` ops. -/
theorem placeWithFallbackWith_success (planner : HState → HState → List Host.Op)
    (base target : HState)
    (htargetValid : HValid target) (hinv : PlacementInvariant base target) :
    ∃ ops, placeWithFallbackWith planner base target = .ok (target, ops) ∧
      runBatch base ops = .ok target ∧ (∀ op ∈ ops, IsPlace op) := by
  cases hv : validatePlacement base target (planner base target) with
  | some res =>
    have hsound := validatePlacement_sound base target res (planner base target) hv
    have heq : res = target :=
      validatePlacement_eq_target base target res (planner base target)
        hinv.1 htargetValid hinv.2.1 hinv.2.2.1 hinv.2.2.2.1 hinv.2.2.2.2.2.1 hv
    subst res
    refine ⟨planner base target, ?_, hsound.2.1, hsound.1⟩
    unfold placeWithFallbackWith
    simp [hv]
  | none =>
    obtain ⟨ops, href⟩ := placeReference_success base target htargetValid hinv
    refine ⟨ops, ?_, placeReference_trace base target target ops href,
      placeReference_only_places base target target ops href⟩
    rw [placeWithFallbackWith_reject_eq_reference planner base target hv]
    exact href

theorem placeFast_trace (base target done : HState) (ops : List Host.Op)
    (h : placeFast base target = .ok (done, ops)) :
    runBatch base ops = .ok done :=
  placeWithFallbackWith_trace planPlacement base target done ops h

theorem placeFast_only_places (base target done : HState) (ops : List Host.Op)
    (h : placeFast base target = .ok (done, ops)) :
    ∀ op ∈ ops, IsPlace op :=
  placeWithFallbackWith_only_places planPlacement base target done ops h

theorem placeFast_success (base target : HState)
    (htargetValid : HValid target) (hinv : PlacementInvariant base target) :
    ∃ ops, placeFast base target = .ok (target, ops) ∧
      runBatch base ops = .ok target ∧ (∀ op ∈ ops, IsPlace op) :=
  placeWithFallbackWith_success planPlacement base target htargetValid hinv

theorem compatible_emitReference_correct (old new : HState)
    (hc : Compatible old new) :
    ∃ ops, emitReference old new = .ok ops ∧ runBatch old ops = .ok new := by
  let initial := removeAbsent old.forest new.forest ++
    createFresh old.forest new.forest ++ setKept old.forest new.forest
  obtain ⟨base, hbase, _, _, _, _, _, _, _⟩ :=
    compatible_base_setters_success old new hc
  have hinv : PlacementInvariant base new :=
    compatible_base_invariant old new base hc hbase
  obtain ⟨placeOps, hplace⟩ := placeReference_success base new hc.2.1 hinv
  refine ⟨initial ++ placeOps, ?_, ?_⟩
  · unfold emitReference
    dsimp
    rw [hbase]
    simp [hplace, bind, Except.bind, Except.pure, pure, Pure.pure, initial]
  · have hpBatch := placeReference_trace base new new placeOps hplace
    rw [runBatch_append, hbase]
    simpa [Except.bind] using hpBatch

theorem emit_trace (old new : HState) (ops : List Host.Op)
    (h : emit old new = .ok ops) :
    ∃ done, runBatch old ops = .ok done := by
  let initial := removeAbsent old.forest new.forest ++
    createFresh old.forest new.forest ++ setKept old.forest new.forest
  cases hb : runBatch old initial with
  | error e =>
    dsimp [initial] at hb
    unfold emit at h
    dsimp at h
    rw [hb] at h
    simp [bind, Except.bind] at h
  | ok base =>
    dsimp [initial] at hb
    unfold emit at h
    dsimp at h
    rw [hb] at h
    cases hp : placeFast base new with
    | error e => simp [hp, bind, Except.bind] at h
    | ok pair =>
      obtain ⟨done, placeOps⟩ := pair
      simp [hp, bind, Except.bind, Except.pure, pure, Pure.pure] at h
      subst ops
      refine ⟨done, ?_⟩
      have hplace := placeFast_trace base new done placeOps hp
      have hbatch : runBatch old (initial ++ placeOps) = .ok done := by
        rw [runBatch_append, hb]
        simpa [Except.bind] using hplace
      simpa [initial, List.append_assoc] using hbatch

theorem compatible_emit_correct (old new : HState)
    (hc : Compatible old new) :
    ∃ ops, emit old new = .ok ops ∧ runBatch old ops = .ok new := by
  let initial := removeAbsent old.forest new.forest ++
    createFresh old.forest new.forest ++ setKept old.forest new.forest
  obtain ⟨base, hbase, _, _, _, _, _, _, _⟩ :=
    compatible_base_setters_success old new hc
  have hinv : PlacementInvariant base new :=
    compatible_base_invariant old new base hc hbase
  obtain ⟨placeOps, hplace, hpBatch, _⟩ := placeFast_success base new hc.2.1 hinv
  refine ⟨initial ++ placeOps, ?_, ?_⟩
  · unfold emit
    dsimp
    rw [hbase]
    simp [hplace, bind, Except.bind, Except.pure, pure, Pure.pure, initial]
  · rw [runBatch_append, hbase]
    simpa [Except.bind] using hpBatch

theorem emit_refines_reference (old new : HState) (hc : Compatible old new) :
    ∃ optOps refOps,
      emit old new = .ok optOps ∧
      emitReference old new = .ok refOps ∧
      runBatch old optOps = .ok new ∧
      runBatch old refOps = .ok new := by
  obtain ⟨optOps, hopt, hoptRun⟩ := compatible_emit_correct old new hc
  obtain ⟨refOps, href, hrefRun⟩ := compatible_emitReference_correct old new hc
  exact ⟨optOps, refOps, hopt, href, hoptRun, hrefRun⟩

theorem emit_success_valid (old new : HState) (ops : List Host.Op)
    (hv : HValid old) (h : emit old new = .ok ops) :
    ∃ done, runBatch old ops = .ok done ∧ HValid done := by
  obtain ⟨done, hbatch⟩ := emit_trace old new ops h
  exact ⟨done, hbatch, runBatch_valid old done ops hv hbatch⟩

@[simp] theorem propsDiff_refl (id : NodeId) (p : Host.Props) :
    propsDiff id p p = [] := by
  cases p <;> simp [propsDiff]

end Lakeport.Host.Renderer

