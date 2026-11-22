import LakeportHost.Renderer.Target

namespace Lakeport.Host.Renderer

/-- The frontier belongs to the epoch and is never reset by reconciliation. -/
structure Allocation where
  epoch : Lakeport.Epoch
  nextId : Nat
  capacity : Nat
  deriving Repr, DecidableEq

def Allocation.hostTree (a : Allocation) : HostTree :=
  { epoch := a.epoch, nextId := a.nextId, capacity := a.capacity }

def Allocation.nextNodeId (a : Allocation) : Option NodeId :=
  Host.nextNodeId a.hostTree

def Allocation.mint (a : Allocation) : Except HostErr (NodeId × Allocation) :=
  match a.nextNodeId with
  | none => .error .allocationExhausted
  | some id => .ok (id, {a with nextId := a.nextId + 1})

@[simp] theorem Allocation.mint_epoch (a a' : Allocation) (id : NodeId)
    (h : a.mint = .ok (id, a')) : a'.epoch = a.epoch := by
  unfold Allocation.mint at h
  split at h <;> cases h <;> rfl

@[simp] theorem Allocation.mint_capacity (a a' : Allocation) (id : NodeId)
    (h : a.mint = .ok (id, a')) : a'.capacity = a.capacity := by
  unfold Allocation.mint at h
  split at h <;> cases h <;> rfl

theorem Allocation.mint_next (a a' : Allocation) (id : NodeId)
    (h : a.mint = .ok (id, a')) : a'.nextId = a.nextId + 1 ∧ id.serial = a.nextId := by
  simp only [Allocation.mint, Allocation.nextNodeId, Host.nextNodeId,
    Allocation.hostTree] at h
  split at h
  · rename_i hcap
    simp at h
  · rename_i hcap
    rcases h with ⟨rfl, rfl⟩
    by_cases hc : a.nextId < a.capacity
    · simp [hc] at hcap
      cases hcap
      simp
    · simp [hc] at hcap

theorem Allocation.mint_bounded (a a' : Allocation) (id : NodeId)
    (h : a.mint = .ok (id, a')) : a'.nextId ≤ a'.capacity := by
  have hn := Allocation.mint_next a a' id h
  have hc := Allocation.mint_capacity a a' id h
  unfold Allocation.mint Allocation.nextNodeId Host.nextNodeId Allocation.hostTree at h
  by_cases hb : a.nextId < a.capacity
  · simp [hb] at h
    omega
  · simp [hb] at h

/-- A match is restricted to one old sibling segment and the same host kind. -/
def findMatch? (old : Mounted E F) (seg : Segment) (node : TargetNode E F) :
    Option ((NodeId × Segment × TargetNode E F) × Mounted E F) :=
  old.findSibling? (fun a => a.2.1 == seg && a.2.2.kind == node.kind)

def chooseNode (alloc : Allocation) (old : Mounted E F) (seg : Segment)
    (node : TargetNode E F) : Except HostErr (NodeId × Mounted E F × Allocation) :=
  match findMatch? old seg node with
  | some (a, kids) => .ok (a.1, kids, alloc)
  | none => match alloc.mint with
    | .error e => .error e
    | .ok (id, next) => .ok (id, .nil, next)

def reconcile (alloc : Allocation) (old : Mounted E F) :
    Target E F → Except HostErr (Mounted E F × Allocation)
  | .nil => .ok (.nil, alloc)
  | .node (seg, node) kids sibs =>
    match chooseNode alloc old seg node with
    | .error e => .error e
    | .ok (id, oldKids, afterId) =>
      match reconcile afterId oldKids kids with
      | .error e => .error e
      | .ok (newKids, afterKids) =>
        match reconcile afterKids old sibs with
        | .error e => .error e
        | .ok (newSibs, afterSibs) =>
          .ok (.node (id, seg, node) newKids newSibs, afterSibs)

def siblingSegments (f : Forest (NodeId × Segment × TargetNode E F)) : List Segment :=
  (f.siblings).map (fun a => a.2.1)

def targetSiblingSegments (f : Target E F) : List Segment :=
  (f.siblings).map Prod.fst

/-- Address lookup follows one sibling segment at each level. -/
def lookupMounted : Mounted E F → Address → Option (NodeId × TargetNode E F)
  | _, [] => none
  | m, seg :: rest =>
    match m.findSibling? (fun a => a.2.1 == seg) with
    | none => none
    | some (a, kids) =>
      match rest with
      | [] => some (a.1, a.2.2)
      | _ :: _ => lookupMounted kids rest

def lookupTarget : Target E F → Address → Option (TargetNode E F)
  | _, [] => none
  | t, seg :: rest =>
    match t.findSibling? (fun a => a.1 == seg) with
    | none => none
    | some (a, kids) =>
      match rest with
      | [] => some a.2
      | _ :: _ => lookupTarget kids rest

/-- Preorder address/handle enumeration; a child extends the path, a sibling does not. -/
def mountedAddresses (base : Address) : Mounted E F → List (Address × NodeId)
  | .nil => []
  | .node (id, seg, _) kids sibs =>
      (base ++ [seg], id) ::
        (mountedAddresses (base ++ [seg]) kids ++ mountedAddresses base sibs)

theorem mountedAddresses_ids (base : Address) (m : Mounted E F) :
    (mountedAddresses base m).map Prod.snd = m.labels.map (fun x => x.1) := by
  induction m generalizing base with
  | nil => rfl
  | node label kids sibs ihKids ihSibs =>
    obtain ⟨id, seg, node⟩ := label
    simp [mountedAddresses, Forest.labels, ihKids, ihSibs, List.map_append]

theorem mountedAddresses_findSibling (base : Address) (old : Mounted E F)
    (p : (NodeId × Segment × TargetNode E F) → Bool)
    (label : NodeId × Segment × TargetNode E F) (kids : Mounted E F)
    (h : old.findSibling? p = some (label, kids)) :
    (base ++ [label.2.1], label.1) ∈ mountedAddresses base old ∧
      ∀ x ∈ mountedAddresses (base ++ [label.2.1]) kids,
        x ∈ mountedAddresses base old := by
  induction old with
  | nil => simp [Forest.findSibling?] at h
  | node head hk rest _ ih =>
    simp only [Forest.findSibling?] at h
    split at h
    · cases h
      constructor
      · simp [mountedAddresses]
      · intro x hx
        simp only [mountedAddresses, List.mem_cons, List.mem_append]
        exact Or.inr (Or.inl hx)
    · rcases ih h with ⟨hhead, hkids⟩
      constructor
      · simp only [mountedAddresses, List.mem_cons, List.mem_append]
        exact Or.inr (Or.inr hhead)
      · intro x hx
        simp only [mountedAddresses, List.mem_cons, List.mem_append]
        exact Or.inr (Or.inr (hkids x hx))

theorem mountedAddresses_rootSegment (base : Address) (m : Mounted E F)
    (pair : Address × NodeId) (h : pair ∈ mountedAddresses base m) :
    ∃ seg tail, pair.1 = base ++ seg :: tail ∧ seg ∈ siblingSegments m := by
  induction m generalizing base with
  | nil => simp [mountedAddresses] at h
  | node label kids sibs ihKids ihSibs =>
    obtain ⟨id, seg, node⟩ := label
    simp only [mountedAddresses, List.mem_cons, List.mem_append] at h
    rcases h with hh | hk | hs
    · cases hh
      exact ⟨seg, [], rfl, by simp [siblingSegments, Forest.siblings]⟩
    · rcases ihKids (base ++ [seg]) hk with ⟨childSeg, tail, hpath, _⟩
      refine ⟨seg, childSeg :: tail, ?_, ?_⟩
      · simpa [List.append_assoc] using hpath
      · simp [siblingSegments, Forest.siblings]
    · rcases ihSibs base hs with ⟨otherSeg, tail, hpath, hmem⟩
      exact ⟨otherSeg, tail, hpath, by
        change otherSeg ∈ seg :: siblingSegments sibs
        exact List.mem_cons_of_mem _ hmem⟩

def legalMountedChildren : Mounted E F → Prop
  | .nil => True
  | .node (_, _, n) kids sibs =>
      (n.props.allowsChildren ≠ true → kids = .nil) ∧ legalMountedChildren kids ∧ legalMountedChildren sibs

def legalTargetChildren : Target E F → Prop
  | .nil => True
  | .node (_, n) kids sibs =>
      (n.props.allowsChildren ≠ true → kids = .nil) ∧ legalTargetChildren kids ∧ legalTargetChildren sibs

def uniqueMountedSegments : Mounted E F → Prop
  | .nil => True
  | .node a kids sibs =>
      (siblingSegments (.node a kids sibs)).Nodup ∧
      uniqueMountedSegments kids ∧ uniqueMountedSegments sibs

theorem mountedAddresses_nodup (base : Address) (m : Mounted E F)
    (hu : uniqueMountedSegments m) :
    ((mountedAddresses base m).map Prod.fst).Nodup := by
  induction m generalizing base with
  | nil => simp [mountedAddresses]
  | node label kids sibs ihKids ihSibs =>
    obtain ⟨id, seg, node⟩ := label
    rcases hu with ⟨hSegments, hKids, hSibs⟩
    have hseg : seg ∉ siblingSegments sibs := by
      change (seg :: siblingSegments sibs).Nodup at hSegments
      exact (List.nodup_cons.mp hSegments).1
    have hk := ihKids (base ++ [seg]) hKids
    have hs := ihSibs base hSibs
    simp only [mountedAddresses, List.map_cons, List.map_append,
      List.nodup_cons, List.nodup_append]
    refine ⟨?_, hk, hs, ?_⟩
    · intro hmem
      rcases List.mem_append.mp hmem with hmem | hmem
      · rcases List.mem_map.mp hmem with ⟨pair, hp, heq⟩
        rcases mountedAddresses_rootSegment (base ++ [seg]) kids pair hp with
          ⟨childSeg, tail, hpath, _⟩
        have hEq : base ++ [seg] = (base ++ [seg]) ++ childSeg :: tail :=
          heq.symm.trans hpath
        have hEq2 : (base ++ [seg]) ++ ([] : Address) =
            (base ++ [seg]) ++ childSeg :: tail := by
              simpa only [List.append_nil] using hEq
        have hBad := List.append_cancel_left hEq2
        cases hBad
      · rcases List.mem_map.mp hmem with ⟨pair, hp, heq⟩
        rcases mountedAddresses_rootSegment base sibs pair hp with
          ⟨otherSeg, tail, hpath, hOther⟩
        have hEq : base ++ [seg] = base ++ otherSeg :: tail := heq.symm.trans hpath
        have hEq' := List.append_cancel_left hEq
        have hSame : seg = otherSeg := (List.cons.inj hEq').1
        exact hseg (hSame ▸ hOther)
    · intro kidPath hKid sibPath hSib hEq
      rcases List.mem_map.mp hKid with ⟨kidPair, hkPair, hkEq⟩
      rcases List.mem_map.mp hSib with ⟨sibPair, hsPair, hsEq⟩
      rcases mountedAddresses_rootSegment (base ++ [seg]) kids kidPair hkPair with
        ⟨childSeg, childTail, hKidPath, _⟩
      rcases mountedAddresses_rootSegment base sibs sibPair hsPair with
        ⟨otherSeg, sibTail, hSibPath, hOther⟩
      have hPaths : (base ++ [seg]) ++ childSeg :: childTail =
          base ++ otherSeg :: sibTail := by
        calc
          _ = kidPair.1 := hKidPath.symm
          _ = kidPath := hkEq
          _ = sibPath := hEq
          _ = sibPair.1 := hsEq.symm
          _ = base ++ otherSeg :: sibTail := hSibPath
      rw [List.append_assoc] at hPaths
      have hEq' := List.append_cancel_left hPaths
      have hSame : seg = otherSeg := (List.cons.inj hEq').1
      exact hseg (hSame ▸ hOther)

private theorem nodup_map_injective_on (l : List α) (f : α → β)
    (h : (l.map f).Nodup) (x y : α) (hx : x ∈ l) (hy : y ∈ l)
    (heq : f x = f y) : x = y := by
  induction l with
  | nil => simp at hx
  | cons head tail ih =>
    simp only [List.map_cons, List.nodup_cons] at h
    simp only [List.mem_cons] at hx hy
    rcases hx with rfl | hx <;> rcases hy with rfl | hy
    · rfl
    · exfalso
      exact h.1 (List.mem_map.mpr ⟨y, hy, heq.symm⟩)
    · exfalso
      exact h.1 (List.mem_map.mpr ⟨x, hx, heq⟩)
    · exact ih h.2 hx hy

def uniqueTargetSegments : Target E F → Prop
  | .nil => True
  | .node a kids sibs =>
      (targetSiblingSegments (.node a kids sibs)).Nodup ∧
      uniqueTargetSegments kids ∧ uniqueTargetSegments sibs

def ValidMounted (a : Allocation) (m : Mounted E F) : Prop :=
  a.nextId ≤ a.capacity ∧
  ((m.labels).map (fun x => x.1)).Nodup ∧
  (∀ x ∈ m.labels, x.1.serial < a.nextId) ∧
  legalMountedChildren m ∧ uniqueMountedSegments m

def ValidTarget (t : Target E F) : Prop :=
  legalTargetChildren t ∧ uniqueTargetSegments t

def singletonSegments (ts : List (Target E F)) : List Segment :=
  ts.map rootSegment

theorem fromSingletons_segments (ts : List (Target E F))
    (hSingle : ∀ t ∈ ts, ∃ seg node kids, t = .node (seg, node) kids .nil) :
    targetSiblingSegments (fromSingletons ts) = singletonSegments ts := by
  induction ts with
  | nil => rfl
  | cons t rest ih =>
    obtain ⟨seg, node, kids, ht⟩ := hSingle t (by simp)
    have hRest : ∀ x ∈ rest, ∃ seg node kids, x = .node (seg, node) kids .nil := by
      intro x hx
      exact hSingle x (by simp [hx])
    change targetSiblingSegments (withSiblings t (fromSingletons rest)) =
      rootSegment t :: singletonSegments rest
    rw [ht]
    change seg :: targetSiblingSegments (fromSingletons rest) =
      seg :: singletonSegments rest
    rw [ih hRest]

theorem fromSingletons_valid (ts : List (Target E F))
    (hSingle : ∀ t ∈ ts, ∃ seg node kids, t = .node (seg, node) kids .nil)
    (hValid : ∀ t ∈ ts, ValidTarget t)
    (hSegments : (singletonSegments ts).Nodup) :
    ValidTarget (fromSingletons ts) := by
  induction ts with
  | nil => simp [ValidTarget, fromSingletons, legalTargetChildren, uniqueTargetSegments]
  | cons t rest ih =>
    obtain ⟨seg, node, kids, ht⟩ := hSingle t (by simp)
    have htValid := hValid t (by simp)
    rw [ht] at htValid
    rcases htValid with ⟨hLegal, hUnique⟩
    have hRestSingle : ∀ x ∈ rest, ∃ seg node kids, x = .node (seg, node) kids .nil := by
      intro x hx
      exact hSingle x (by simp [hx])
    have hRestValid : ∀ x ∈ rest, ValidTarget x := by
      intro x hx
      exact hValid x (by simp [hx])
    have hCons : (seg :: singletonSegments rest).Nodup := by
      simpa [singletonSegments, ht, rootSegment] using hSegments
    have hTailNodup : (singletonSegments rest).Nodup :=
      (List.nodup_cons.mp hCons).2
    have hTail := ih hRestSingle hRestValid hTailNodup
    have hNoHead : seg ∉ singletonSegments rest := by
      exact (List.nodup_cons.mp hCons).1
    have hTailSegments := fromSingletons_segments rest hRestSingle
    simp only [fromSingletons, List.foldr_cons, withSiblings, ht]
    constructor
    · rcases hLegal with ⟨hLeaf, hKidsLegal, _⟩
      exact ⟨hLeaf, hKidsLegal, hTail.1⟩
    · rcases hUnique with ⟨_, hKidsUnique, _⟩
      constructor
      · change (seg :: targetSiblingSegments (fromSingletons rest)).Nodup
        rw [hTailSegments]
        exact List.nodup_cons.mpr ⟨hNoHead, hTailNodup⟩
      · exact ⟨hKidsUnique, hTail.2⟩

theorem lower_valid (view : ViewApi.View E F) :
    ∀ seg, view.valid = true → ValidTarget (lower view seg) := by
  induction view using (measure (fun x : ViewApi.View E F => sizeOf x)).wf.induction with
  | h v ih =>
    intro seg hv
    cases v with
    | text s =>
      simp [ValidTarget, lower, legalTargetChildren, uniqueTargetSegments,
        targetSiblingSegments, Forest.siblings, TargetNode.kind]
    | element p cs =>
      have hvParts := hv
      simp only [ViewApi.View.valid, Bool.and_eq_true] at hvParts
      have hguard : p.content.allowsChildren = true ∨ cs = [] := by
        have hg := hvParts.1.1.2
        simpa using hg
      let ts : List (Target E F) := cs.attach.map fun pair =>
        lower pair.val.2 pair.val.1
      have hKeyNodup : (cs.map Prod.fst).Nodup := of_decide_eq_true hvParts.1.2
      have hAll : ∀ pair ∈ cs.attach, pair.val.2.valid = true := List.all_eq_true.mp hvParts.2
      have hSingle : ∀ t ∈ ts, ∃ seg node kids,
          t = .node (seg, node) kids .nil := by
        intro t ht
        rcases List.mem_map.mp ht with ⟨pair, hp, rfl⟩
        rcases lower_singleton pair.val.2 pair.val.1 with ⟨node, kids, h⟩
        exact ⟨pair.val.1, node, kids, h⟩
      have hValid : ∀ t ∈ ts, ValidTarget t := by
        intro t ht
        rcases List.mem_map.mp ht with ⟨pair, hp, rfl⟩
        have hSize : sizeOf pair.val.2 < sizeOf (ViewApi.View.element p cs) := by
          have h := List.sizeOf_lt_of_mem pair.property
          have hp : sizeOf pair.val.2 < sizeOf pair.val := by
            cases pair.val
            simp
            omega
          simp_all
          omega
        exact ih pair.val.2
          (by change sizeOf pair.val.2 < sizeOf (ViewApi.View.element p cs); exact hSize)
          pair.val.1 (hAll pair hp)
      have hSegments : (singletonSegments ts).Nodup := by
        have heq : cs.attach.map (fun x => x.val.1) = cs.map Prod.fst := by
          calc
            _ = (cs.attach.map Subtype.val).map Prod.fst := by simp [List.map_map, Function.comp_def]
            _ = _ := by rw [List.attach_map_subtype_val]
        simpa [ts, singletonSegments, List.map_map, Function.comp_def,
          rootSegment_lower, heq] using hKeyNodup
      have hKids := fromSingletons_valid ts hSingle hValid hSegments
      have hleaf : (TargetNode.props (TargetNode.element p)).allowsChildren ≠ true → fromSingletons ts = .nil := by
        intro hn
        rcases hguard with hg | rfl
        · exact False.elim (hn (by
            cases hc : p.content <;> simpa [hc, TargetNode.props, Host.Props.allowsChildren,
              ViewApi.ElementProps.map, ViewApi.ElementContent.map,
              ViewApi.ElementContent.allowsChildren] using hg))
        · rfl
      simpa [ValidTarget, lower, legalTargetChildren, uniqueTargetSegments,
        targetSiblingSegments, Forest.siblings, TargetNode.props, Host.Props.allowsChildren, ts] using And.intro (And.intro hleaf hKids.1) hKids.2

theorem lowerChecked_valid (view : ViewApi.CheckedView E F) :
    ValidTarget (lowerChecked view) :=
  lower_valid view.tree (.position 0) view.valid

theorem lookupTarget_lower_element {E F : Type} (props : ViewApi.ElementProps E F)
    (cs : List (ViewApi.ChildAddress × ViewApi.View E F)) (seg : Segment) :
    lookupTarget (lower (.element props cs) seg) [seg] = some (.element props) := by
  simp [lower, lookupTarget, Forest.findSibling?]

@[simp] theorem targetSiblingSegments_mountedTarget (m : Mounted E F) :
    targetSiblingSegments (mountedTarget m) = siblingSegments m := by
  simp [targetSiblingSegments, siblingSegments, mountedTarget, Forest.siblings_map,
    List.map_map, Function.comp_def]

theorem legalMountedChildren_iff (m : Mounted E F) :
    legalMountedChildren m ↔ legalTargetChildren (mountedTarget m) := by
  induction m with
  | nil => simp [legalMountedChildren, legalTargetChildren, mountedTarget, Forest.map]
  | node a kids sibs hk hs =>
    obtain ⟨id, seg, node⟩ := a
    simp only [legalMountedChildren, legalTargetChildren, mountedTarget, Forest.map,
      hk, hs, Forest.map_eq_nil]

theorem uniqueMountedSegments_iff (m : Mounted E F) :
    uniqueMountedSegments m ↔ uniqueTargetSegments (mountedTarget m) := by
  induction m with
  | nil => simp [uniqueMountedSegments, uniqueTargetSegments, mountedTarget, Forest.map]
  | node a kids sibs hk hs =>
    obtain ⟨id, seg, node⟩ := a
    have heq := targetSiblingSegments_mountedTarget
      (Forest.node (id, seg, node) kids sibs)
    simp only [mountedTarget, Forest.map] at heq
    simp only [uniqueMountedSegments, uniqueTargetSegments, mountedTarget, Forest.map]
    rw [heq]
    simp [hk, hs, mountedTarget]

theorem target_validity_transfers (m : Mounted E F) (h : ValidTarget (mountedTarget m)) :
    legalMountedChildren m ∧ uniqueMountedSegments m := by
  exact ⟨(legalMountedChildren_iff m).2 h.1,
    (uniqueMountedSegments_iff m).2 h.2⟩

theorem chooseNode_allocation (a : Allocation) (old : Mounted E F)
    (seg : Segment) (node : TargetNode E F) (id : NodeId)
    (oldKids : Mounted E F) (a' : Allocation)
    (h : chooseNode a old seg node = .ok (id, oldKids, a')) :
    a'.epoch = a.epoch ∧ a'.capacity = a.capacity ∧ a.nextId ≤ a'.nextId := by
  unfold chooseNode at h
  cases hf : findMatch? old seg node with
  | some p =>
    obtain ⟨label, kids⟩ := p
    simp [hf] at h
    rcases h with ⟨rfl, rfl, rfl⟩
    exact ⟨rfl, rfl, Nat.le_refl _⟩
  | none =>
    cases hm : a.mint with
    | error e => simp [hf, hm] at h
    | ok p =>
      obtain ⟨fresh, next⟩ := p
      simp [hf, hm] at h
      rcases h with ⟨rfl, rfl, rfl⟩
      have hn := Allocation.mint_next a next fresh hm
      exact ⟨Allocation.mint_epoch a next fresh hm,
        Allocation.mint_capacity a next fresh hm, Nat.le_of_lt (by omega)⟩

theorem chooseNode_bounded (a : Allocation) (old : Mounted E F)
    (seg : Segment) (node : TargetNode E F) (id : NodeId)
    (oldKids : Mounted E F) (a' : Allocation)
    (hbound : a.nextId ≤ a.capacity)
    (h : chooseNode a old seg node = .ok (id, oldKids, a')) :
    a'.nextId ≤ a'.capacity := by
  unfold chooseNode at h
  cases hf : findMatch? old seg node with
  | some p =>
    obtain ⟨label, kids⟩ := p
    simp [hf] at h
    rcases h with ⟨rfl, rfl, rfl⟩
    exact hbound
  | none =>
    cases hm : a.mint with
    | error e => simp [hf, hm] at h
    | ok p =>
      obtain ⟨fresh, advanced⟩ := p
      simp [hf, hm] at h
      rcases h with ⟨rfl, rfl, rfl⟩
      exact Allocation.mint_bounded a advanced fresh hm

theorem chooseNode_reuses (a : Allocation) (old : Mounted E F)
    (seg : Segment) (node : TargetNode E F)
    (label : NodeId × Segment × TargetNode E F) (oldKids : Mounted E F)
    (h : findMatch? old seg node = some (label, oldKids)) :
    chooseNode a old seg node = .ok (label.1, oldKids, a) := by
  simp [chooseNode, h]

theorem chooseNode_fresh (a : Allocation) (old : Mounted E F)
    (seg : Segment) (node : TargetNode E F) (id : NodeId)
    (oldKids : Mounted E F) (a' : Allocation)
    (hmiss : findMatch? old seg node = none)
    (h : chooseNode a old seg node = .ok (id, oldKids, a')) :
    id.serial = a.nextId ∧ oldKids = .nil ∧ a'.nextId = a.nextId + 1 := by
  simp only [chooseNode, hmiss] at h
  cases hm : a.mint with
  | error e => simp [hm] at h
  | ok p =>
    obtain ⟨fresh, advanced⟩ := p
    simp [hm] at h
    rcases h with ⟨rfl, rfl, rfl⟩
    have hn := Allocation.mint_next a advanced fresh hm
    exact ⟨hn.2, rfl, hn.1⟩

/-- The chosen children are a subtree of the old search forest, or empty. -/
theorem chooseNode_children_subset (a : Allocation) (old : Mounted E F)
    (seg : Segment) (node : TargetNode E F) (id : NodeId)
    (oldKids : Mounted E F) (a' : Allocation)
    (h : chooseNode a old seg node = .ok (id, oldKids, a')) :
    ∀ x ∈ oldKids.labels, x ∈ old.labels := by
  unfold chooseNode at h
  cases hf : findMatch? old seg node with
  | some pair =>
    obtain ⟨label, kids⟩ := pair
    simp [hf] at h
    rcases h with ⟨rfl, rfl, rfl⟩
    exact (Forest.findSibling?_sound _ _ _ _ hf).2.2
  | none =>
    cases hm : a.mint with
    | error e => simp [hf, hm] at h
    | ok pair =>
      obtain ⟨fresh, next⟩ := pair
      simp [hf, hm] at h
      rcases h with ⟨rfl, rfl, rfl⟩
      simp [Forest.labels]

/-- Every chosen handle either belonged to the old forest or was just minted. -/
theorem chooseNode_id_source (a : Allocation) (old : Mounted E F)
    (seg : Segment) (node : TargetNode E F) (id : NodeId)
    (oldKids : Mounted E F) (a' : Allocation)
    (h : chooseNode a old seg node = .ok (id, oldKids, a')) :
    id ∈ old.labels.map (fun x => x.1) ∨
      (id.serial = a.nextId ∧ a'.nextId = a.nextId + 1) := by
  unfold chooseNode at h
  cases hf : findMatch? old seg node with
  | some pair =>
    obtain ⟨label, kids⟩ := pair
    simp [hf] at h
    rcases h with ⟨rfl, rfl, rfl⟩
    left
    exact List.mem_map.mpr ⟨label, (Forest.findSibling?_sound _ _ _ _ hf).1, rfl⟩
  | none =>
    cases hm : a.mint with
    | error e => simp [hf, hm] at h
    | ok pair =>
      obtain ⟨fresh, next⟩ := pair
      simp [hf, hm] at h
      rcases h with ⟨rfl, rfl, rfl⟩
      right
      have hn := Allocation.mint_next a next fresh hm
      exact ⟨hn.2, hn.1⟩

/-- Matching retains an old handle at the same sibling address; minting advances
    the frontier and starts with no old children. -/
theorem chooseNode_address_source (base : Address) (a : Allocation)
    (old : Mounted E F) (seg : Segment) (node : TargetNode E F)
    (id : NodeId) (oldKids : Mounted E F) (a' : Allocation)
    (h : chooseNode a old seg node = .ok (id, oldKids, a')) :
    ((base ++ [seg], id) ∈ mountedAddresses base old ∧
      ∀ x ∈ mountedAddresses (base ++ [seg]) oldKids,
        x ∈ mountedAddresses base old) ∨
      (id.serial = a.nextId ∧ a'.nextId = a.nextId + 1 ∧ oldKids = .nil) := by
  unfold chooseNode at h
  cases hf : findMatch? old seg node with
  | some pair =>
    obtain ⟨label, kids⟩ := pair
    simp [hf] at h
    rcases h with ⟨rfl, rfl, rfl⟩
    have hfind : old.findSibling? (fun x => x.2.1 == seg && x.2.2.kind == node.kind) =
        some (label, kids) := hf
    have hp := (Forest.findSibling?_sound _ _ _ _ hfind).2.1
    have hseg : label.2.1 = seg := by
      simp only [Bool.and_eq_true, beq_iff_eq] at hp
      exact hp.1
    have haddr := mountedAddresses_findSibling base old _ label kids hfind
    rw [hseg] at haddr
    exact Or.inl haddr
  | none =>
    cases hm : a.mint with
    | error e => simp [hf, hm] at h
    | ok pair =>
      obtain ⟨fresh, next⟩ := pair
      simp [hf, hm] at h
      rcases h with ⟨rfl, rfl, rfl⟩
      have hn := Allocation.mint_next a next fresh hm
      exact Or.inr ⟨hn.2, hn.1, rfl⟩

theorem chooseNode_reuse_or_fresh (a : Allocation) (old : Mounted E F)
    (seg : Segment) (node : TargetNode E F) (id : NodeId)
    (oldKids : Mounted E F) (a' : Allocation)
    (h : chooseNode a old seg node = .ok (id, oldKids, a')) :
    (id ∈ old.labels.map (fun x => x.1) ∧ a' = a) ∨
      (id.serial = a.nextId ∧ a'.nextId = a.nextId + 1 ∧ oldKids = .nil) := by
  unfold chooseNode at h
  cases hf : findMatch? old seg node with
  | some pair =>
    obtain ⟨label, kids⟩ := pair
    simp [hf] at h
    rcases h with ⟨rfl, rfl, rfl⟩
    exact Or.inl ⟨List.mem_map.mpr
      ⟨label, (Forest.findSibling?_sound _ _ _ _ hf).1, rfl⟩, rfl⟩
  | none =>
    cases hm : a.mint with
    | error e => simp [hf, hm] at h
    | ok pair =>
      obtain ⟨fresh, next⟩ := pair
      simp [hf, hm] at h
      rcases h with ⟨rfl, rfl, rfl⟩
      have hn := Allocation.mint_next a next fresh hm
      exact Or.inr ⟨hn.2, hn.1, rfl⟩

theorem chooseNode_success (a : Allocation) (old : Mounted E F)
    (seg : Segment) (node : TargetNode E F) (hcap : a.nextId < a.capacity) :
    ∃ id oldKids a', chooseNode a old seg node = .ok (id, oldKids, a') ∧
      a'.nextId ≤ a.nextId + 1 := by
  cases hf : findMatch? old seg node with
  | some pair =>
    obtain ⟨label, kids⟩ := pair
    exact ⟨label.1, kids, a, by simp [chooseNode, hf], by omega⟩
  | none =>
    have hSome : a.nextNodeId ≠ none := by
      simp [Allocation.nextNodeId, Host.nextNodeId, Allocation.hostTree, hcap]
    cases hn : a.nextNodeId with
    | none => exact False.elim (hSome hn)
    | some id =>
      refine ⟨id, .nil, {a with nextId := a.nextId + 1}, ?_, by simp⟩
      simp [chooseNode, hf, Allocation.mint, hn]

theorem reconcile_allocation (a : Allocation) (old : Mounted E F)
    (target : Target E F) (m : Mounted E F) (a' : Allocation)
    (h : reconcile a old target = .ok (m, a')) :
    a'.epoch = a.epoch ∧ a'.capacity = a.capacity ∧ a.nextId ≤ a'.nextId := by
  induction target generalizing a old m a' with
  | nil =>
    simp [reconcile] at h
    rcases h with ⟨rfl, rfl⟩
    exact ⟨rfl, rfl, Nat.le_refl _⟩
  | node label kids sibs ihKids ihSibs =>
    obtain ⟨seg, node⟩ := label
    cases hc : chooseNode a old seg node with
    | error e => simp [reconcile, hc] at h
    | ok p =>
      obtain ⟨id, oldKids, afterId⟩ := p
      cases hk : reconcile afterId oldKids kids with
      | error e => simp [reconcile, hc, hk] at h
      | ok p =>
        obtain ⟨newKids, afterKids⟩ := p
        cases hs : reconcile afterKids old sibs with
        | error e => simp [reconcile, hc, hk, hs] at h
        | ok q =>
          obtain ⟨newSibs, afterSibs⟩ := q
          simp [reconcile, hc, hk, hs] at h
          rcases h with ⟨rfl, rfl⟩
          have h0 := chooseNode_allocation a old seg node id oldKids afterId hc
          have h1 := ihKids afterId oldKids newKids afterKids hk
          have h2 := ihSibs afterKids old newSibs afterSibs hs
          rcases h0 with ⟨he0, hc0, hn0⟩
          rcases h1 with ⟨he1, hc1, hn1⟩
          rcases h2 with ⟨he2, hc2, hn2⟩
          exact ⟨he2.trans (he1.trans he0), hc2.trans (hc1.trans hc0),
            Nat.le_trans hn0 (Nat.le_trans hn1 hn2)⟩

theorem reconcile_bounded (a : Allocation) (old : Mounted E F)
    (target : Target E F) (m : Mounted E F) (a' : Allocation)
    (hbound : a.nextId ≤ a.capacity)
    (h : reconcile a old target = .ok (m, a')) :
    a'.nextId ≤ a'.capacity := by
  induction target generalizing a old m a' with
  | nil =>
    simp [reconcile] at h
    rcases h with ⟨rfl, rfl⟩
    exact hbound
  | node label kids sibs ihKids ihSibs =>
    obtain ⟨seg, node⟩ := label
    cases hc : chooseNode a old seg node with
    | error e => simp [reconcile, hc] at h
    | ok p =>
      obtain ⟨id, oldKids, afterId⟩ := p
      cases hk : reconcile afterId oldKids kids with
      | error e => simp [reconcile, hc, hk] at h
      | ok p =>
        obtain ⟨newKids, afterKids⟩ := p
        cases hs : reconcile afterKids old sibs with
        | error e => simp [reconcile, hc, hk, hs] at h
        | ok q =>
          obtain ⟨newSibs, afterSibs⟩ := q
          simp [reconcile, hc, hk, hs] at h
          rcases h with ⟨rfl, rfl⟩
          exact ihSibs afterKids old newSibs afterSibs
            (ihKids afterId oldKids newKids afterKids
              (chooseNode_bounded a old seg node id oldKids afterId hbound hc) hk) hs

theorem reconcile_target_erasure (a : Allocation) (old : Mounted E F)
    (target : Target E F) (m : Mounted E F) (a' : Allocation)
    (h : reconcile a old target = .ok (m, a')) :
    mountedTarget m = target := by
  induction target generalizing a old m a' with
  | nil =>
    simp [reconcile] at h
    rcases h with ⟨rfl, rfl⟩
    rfl
  | node label kids sibs ihKids ihSibs =>
    obtain ⟨seg, node⟩ := label
    cases hc : chooseNode a old seg node with
    | error e => simp [reconcile, hc] at h
    | ok p =>
      obtain ⟨id, oldKids, afterId⟩ := p
      cases hk : reconcile afterId oldKids kids with
      | error e => simp [reconcile, hc, hk] at h
      | ok p =>
        obtain ⟨newKids, afterKids⟩ := p
        cases hs : reconcile afterKids old sibs with
        | error e => simp [reconcile, hc, hk, hs] at h
        | ok q =>
          obtain ⟨newSibs, afterSibs⟩ := q
          simp [reconcile, hc, hk, hs] at h
          rcases h with ⟨rfl, rfl⟩
          have hkids := ihKids _ _ _ _ hk
          have hsibs := ihSibs _ _ _ _ hs
          simp only [mountedTarget] at hkids hsibs
          simp only [mountedTarget, Forest.map, hkids, hsibs]

theorem reconcile_structural_validity (a : Allocation) (old : Mounted E F)
    (target : Target E F) (m : Mounted E F) (a' : Allocation)
    (ht : ValidTarget target)
    (h : reconcile a old target = .ok (m, a')) :
    legalMountedChildren m ∧ uniqueMountedSegments m := by
  have he := reconcile_target_erasure a old target m a' h
  exact target_validity_transfers m (he ▸ ht)

/-- A successful reconciliation never invents a handle outside the old forest
    or the allocation interval consumed by this call. -/
theorem reconcile_id_provenance (a : Allocation) (old : Mounted E F)
    (target : Target E F) (m : Mounted E F) (a' : Allocation)
    (h : reconcile a old target = .ok (m, a')) :
    ∀ x ∈ m.labels, x.1 ∈ old.labels.map (fun y => y.1) ∨
      (a.nextId ≤ x.1.serial ∧ x.1.serial < a'.nextId) := by
  induction target generalizing a old m a' with
  | nil =>
    simp [reconcile] at h
    rcases h with ⟨rfl, rfl⟩
    simp [Forest.labels]
  | node label kids sibs ihKids ihSibs =>
    obtain ⟨seg, node⟩ := label
    cases hc : chooseNode a old seg node with
    | error e => simp [reconcile, hc] at h
    | ok p =>
      obtain ⟨id, oldKids, afterId⟩ := p
      cases hk : reconcile afterId oldKids kids with
      | error e => simp [reconcile, hc, hk] at h
      | ok p =>
        obtain ⟨newKids, afterKids⟩ := p
        cases hs : reconcile afterKids old sibs with
        | error e => simp [reconcile, hc, hk, hs] at h
        | ok q =>
          obtain ⟨newSibs, afterSibs⟩ := q
          simp [reconcile, hc, hk, hs] at h
          rcases h with ⟨rfl, rfl⟩
          have h0 := chooseNode_allocation a old seg node id oldKids afterId hc
          have h1 := reconcile_allocation afterId oldKids kids newKids afterKids hk
          have h2 := reconcile_allocation afterKids old sibs newSibs afterSibs hs
          have hsub := chooseNode_children_subset a old seg node id oldKids afterId hc
          have hhead := chooseNode_id_source a old seg node id oldKids afterId hc
          intro x hx
          simp only [Forest.labels, List.mem_cons, List.mem_append] at hx
          rcases hx with hx | hx | hx
          · cases hx
            rcases hhead with hOld | ⟨hSerial, hNext⟩
            · exact Or.inl hOld
            · right
              change a.nextId ≤ id.serial ∧ id.serial < afterSibs.nextId
              omega
          · rcases ihKids afterId oldKids newKids afterKids hk x hx with hOld | hNew
            · left
              rcases List.mem_map.mp hOld with ⟨y, hy, hxy⟩
              exact List.mem_map.mpr ⟨y, hsub y hy, hxy⟩
            · right
              omega
          · rcases ihSibs afterKids old newSibs afterSibs hs x hx with hOld | hNew
            · exact Or.inl hOld
            · exact Or.inr (by omega)

theorem reconcile_ids_bounded (a : Allocation) (old : Mounted E F)
    (target : Target E F) (m : Mounted E F) (a' : Allocation)
    (hOld : ∀ x ∈ old.labels, x.1.serial < a.nextId)
    (h : reconcile a old target = .ok (m, a')) :
    ∀ x ∈ m.labels, x.1.serial < a'.nextId := by
  have ha := reconcile_allocation a old target m a' h
  intro x hx
  rcases reconcile_id_provenance a old target m a' h x hx with hReuse | hFresh
  · rcases List.mem_map.mp hReuse with ⟨y, hy, hxy⟩
    have hb := hOld y hy
    rw [hxy] at hb
    omega
  · exact hFresh.2

/-- Old handles retain their full segmented address. This is stronger than
    membership in the old ID set and is the basis for global reuse uniqueness. -/
theorem reconcile_address_provenance (base : Address) (a : Allocation)
    (old : Mounted E F) (target : Target E F) (m : Mounted E F) (a' : Allocation)
    (h : reconcile a old target = .ok (m, a')) :
    ∀ pair ∈ mountedAddresses base m,
      pair ∈ mountedAddresses base old ∨
        (a.nextId ≤ pair.2.serial ∧ pair.2.serial < a'.nextId) := by
  induction target generalizing base a old m a' with
  | nil =>
    simp [reconcile] at h
    rcases h with ⟨rfl, rfl⟩
    simp [mountedAddresses]
  | node label kids sibs ihKids ihSibs =>
    obtain ⟨seg, node⟩ := label
    cases hc : chooseNode a old seg node with
    | error e => simp [reconcile, hc] at h
    | ok result =>
      obtain ⟨id, oldKids, afterId⟩ := result
      cases hk : reconcile afterId oldKids kids with
      | error e => simp [reconcile, hc, hk] at h
      | ok result =>
        obtain ⟨newKids, afterKids⟩ := result
        cases hs : reconcile afterKids old sibs with
        | error e => simp [reconcile, hc, hk, hs] at h
        | ok result =>
          obtain ⟨newSibs, afterSibs⟩ := result
          simp [reconcile, hc, hk, hs] at h
          rcases h with ⟨rfl, rfl⟩
          have h0 := chooseNode_allocation a old seg node id oldKids afterId hc
          have h1 := reconcile_allocation afterId oldKids kids newKids afterKids hk
          have h2 := reconcile_allocation afterKids old sibs newSibs afterSibs hs
          have hsource := chooseNode_address_source base a old seg node id oldKids afterId hc
          intro pair hp
          simp only [mountedAddresses, List.mem_cons, List.mem_append] at hp
          rcases hp with hp | hp | hp
          · cases hp
            rcases hsource with ⟨hOld, _⟩ | ⟨hSerial, hNext, _⟩
            · exact Or.inl hOld
            · right
              change a.nextId ≤ id.serial ∧ id.serial < afterSibs.nextId
              omega
          · rcases ihKids (base ++ [seg]) afterId oldKids newKids afterKids hk pair hp with
              hOld | hFresh
            · rcases hsource with ⟨_, hsub⟩ | ⟨_, _, hnil⟩
              · exact Or.inl (hsub pair hOld)
              · subst oldKids
                simp [mountedAddresses] at hOld
            · exact Or.inr (by omega)
          · rcases ihSibs base afterKids old newSibs afterSibs hs pair hp with
              hOld | hFresh
            · exact Or.inl hOld
            · exact Or.inr (by omega)

def freshSerials (cutoff : Nat) (m : Mounted E F) : List Nat :=
  (m.labels.map (fun x => x.1.serial)).filter (fun serial => decide (cutoff ≤ serial))

theorem freshSerials_addresses (cutoff : Nat) (base : Address) (m : Mounted E F) :
    freshSerials cutoff m =
      ((mountedAddresses base m).filter (fun pair => decide (cutoff ≤ pair.2.serial))).map
        (fun pair => pair.2.serial) := by
  unfold freshSerials
  calc
    (m.labels.map (fun x => x.1.serial)).filter (fun serial => decide (cutoff ≤ serial)) =
        ((m.labels.map (fun x => x.1)).map NodeId.serial).filter
          (fun serial => decide (cutoff ≤ serial)) := by
            simp [List.map_map, Function.comp_def]
    _ = ((mountedAddresses base m).filter
        (fun pair => decide (cutoff ≤ pair.2.serial))).map
          (fun pair => pair.2.serial) := by
        rw [← mountedAddresses_ids base m]
        simp [List.map_map, List.filter_map, Function.comp_def]

private theorem ids_nodup_from_provenance (cutoff : Nat)
    (old result : List (Address × NodeId))
    (hAddress : (result.map Prod.fst).Nodup)
    (hOldIds : (old.map Prod.snd).Nodup)
    (hSource : ∀ x ∈ result, x ∈ old ∨ cutoff ≤ x.2.serial)
    (hFresh : ((result.filter (fun x => decide (cutoff ≤ x.2.serial))).map
      (fun x => x.2.serial)).Nodup) :
    (result.map Prod.snd).Nodup := by
  apply List.pairwise_map.mpr
  have hAddrPair : result.Pairwise (fun x y => x.1 ≠ y.1) :=
    List.pairwise_map.mp hAddress
  have hFreshPair : result.Pairwise (fun x y =>
      cutoff ≤ x.2.serial → cutoff ≤ y.2.serial → x.2.serial ≠ y.2.serial) := by
    have hf : (result.filter (fun x => decide (cutoff ≤ x.2.serial))).Pairwise
        (fun x y => x.2.serial ≠ y.2.serial) := List.pairwise_map.mp hFresh
    simpa only [decide_eq_true_eq] using (List.pairwise_filter.mp hf)
  have hall := List.Pairwise.and_mem.mp (hAddrPair.and hFreshPair)
  apply hall.imp
  intro x y hxy hid
  rcases hxy with ⟨hx, hy, haddrNe, hfreshNe⟩
  have hSerial : x.2.serial = y.2.serial := congrArg NodeId.serial hid
  by_cases hIsFresh : cutoff ≤ x.2.serial
  · have hYFresh : cutoff ≤ y.2.serial := by omega
    exact hfreshNe hIsFresh hYFresh hSerial
  · have hXOld : x ∈ old := by
      rcases hSource x hx with hOld | hNew
      · exact hOld
      · omega
    have hYOld : y ∈ old := by
      rcases hSource y hy with hOld | hNew
      · exact hOld
      · omega
    have hEqual := nodup_map_injective_on old Prod.snd hOldIds x y hXOld hYOld hid
    exact haddrNe (congrArg Prod.fst hEqual)

theorem freshSerials_node (cutoff : Nat) (id : NodeId) (seg : Segment)
    (node : TargetNode E F) (kids sibs : Mounted E F) :
    freshSerials cutoff (.node (id, seg, node) kids sibs) =
      (if cutoff ≤ id.serial then [id.serial] else []) ++
        freshSerials cutoff kids ++ freshSerials cutoff sibs := by
  by_cases hcut : cutoff ≤ id.serial <;>
    simp [freshSerials, Forest.labels, List.map_append, List.filter_append, hcut]

theorem serialRange_chain (i j k : Nat) (hij : i ≤ j) (hjk : j ≤ k) :
    List.range' i (j - i) ++ List.range' j (k - j) =
      List.range' i (k - i) := by
  have hj : i + (j - i) = j := by omega
  have hn : (j - i) + (k - j) = k - i := by omega
  simpa only [hj, hn] using
    (List.range'_append_1 (s := i) (m := j - i) (n := k - j))

/-- The serials new to a successful reconciliation form one complete ascending
    interval, even when old nodes are reordered or deleted. -/
theorem reconcile_fresh_serials (cutoff : Nat) (a : Allocation)
    (old : Mounted E F) (target : Target E F) (m : Mounted E F) (a' : Allocation)
    (hcut : cutoff ≤ a.nextId)
    (hOld : ∀ x ∈ old.labels, x.1.serial < cutoff)
    (h : reconcile a old target = .ok (m, a')) :
    freshSerials cutoff m = List.range' a.nextId (a'.nextId - a.nextId) := by
  induction target generalizing a old m a' with
  | nil =>
    simp [reconcile] at h
    rcases h with ⟨rfl, rfl⟩
    simp [freshSerials, Forest.labels]
  | node label kids sibs ihKids ihSibs =>
    obtain ⟨seg, node⟩ := label
    cases hc : chooseNode a old seg node with
    | error e => simp [reconcile, hc] at h
    | ok result =>
      obtain ⟨id, oldKids, afterId⟩ := result
      cases hk : reconcile afterId oldKids kids with
      | error e => simp [reconcile, hc, hk] at h
      | ok result =>
        obtain ⟨newKids, afterKids⟩ := result
        cases hs : reconcile afterKids old sibs with
        | error e => simp [reconcile, hc, hk, hs] at h
        | ok result =>
          obtain ⟨newSibs, afterSibs⟩ := result
          simp [reconcile, hc, hk, hs] at h
          rcases h with ⟨rfl, rfl⟩
          have h0 := chooseNode_allocation a old seg node id oldKids afterId hc
          have h1 := reconcile_allocation afterId oldKids kids newKids afterKids hk
          have h2 := reconcile_allocation afterKids old sibs newSibs afterSibs hs
          have hsub := chooseNode_children_subset a old seg node id oldKids afterId hc
          have hOldKids : ∀ x ∈ oldKids.labels, x.1.serial < cutoff := by
            intro x hx
            exact hOld x (hsub x hx)
          have hKids := ihKids afterId oldKids newKids afterKids
            (by omega) hOldKids hk
          have hSibs := ihSibs afterKids old newSibs afterSibs
            (by omega) hOld hs
          rw [freshSerials_node, hKids, hSibs]
          rcases chooseNode_reuse_or_fresh a old seg node id oldKids afterId hc with
            ⟨hReuse, heq⟩ | ⟨hSerial, hNext, _⟩
          · rcases List.mem_map.mp hReuse with ⟨x, hx, hxeq⟩
            have hlt := hOld x hx
            rw [hxeq] at hlt
            simp [Nat.not_le.mpr hlt, heq]
            exact serialRange_chain a.nextId afterKids.nextId afterSibs.nextId
              (by omega) (by omega)
          · have hhead : cutoff ≤ id.serial := by omega
            simp only [hSerial, hcut, ↓reduceIte, List.singleton_append, hNext]
            have hcount : afterSibs.nextId - a.nextId =
                (afterSibs.nextId - (a.nextId + 1)) + 1 := by omega
            calc
              a.nextId :: (List.range' (a.nextId + 1)
                  (afterKids.nextId - (a.nextId + 1)) ++
                List.range' afterKids.nextId (afterSibs.nextId - afterKids.nextId)) =
                  a.nextId :: List.range' (a.nextId + 1)
                    (afterSibs.nextId - (a.nextId + 1)) := by
                    exact congrArg (List.cons a.nextId)
                      (serialRange_chain (a.nextId + 1) afterKids.nextId afterSibs.nextId
                        (by omega) (by omega))
              _ = List.range' a.nextId (afterSibs.nextId - a.nextId) := by
                rw [hcount, List.range'_succ]

/-- Layer B compatibility bridge: all handles fresh relative to the original
    frontier are exactly the allocated serial range, in target preorder. -/
theorem reconcile_fresh_range (a : Allocation) (old : Mounted E F)
    (target : Target E F) (m : Mounted E F) (a' : Allocation)
    (hOld : ∀ x ∈ old.labels, x.1.serial < a.nextId)
    (h : reconcile a old target = .ok (m, a')) :
    freshSerials a.nextId m = List.range' a.nextId (a'.nextId - a.nextId) :=
  reconcile_fresh_serials a.nextId a old target m a' (Nat.le_refl _) hOld h

/-- The old IDs that the kind-path matching phase selects, in target preorder. -/
def matchedAddresses (old : Mounted E F) (base : Address) :
    Target E F → List (Address × NodeId)
  | .nil => []
  | .node (seg, node) kids sibs =>
      match findMatch? old seg node with
      | some (label, oldKids) =>
          (base ++ [seg], label.1) ::
            (matchedAddresses oldKids (base ++ [seg]) kids ++
              matchedAddresses old base sibs)
      | none => matchedAddresses old base sibs

def oldAddressEntries (cutoff : Nat) (base : Address) (m : Mounted E F) :
    List (Address × NodeId) :=
  (mountedAddresses base m).filter (fun pair => decide (pair.2.serial < cutoff))

theorem oldAddressEntries_node (cutoff : Nat) (base : Address) (id : NodeId)
    (seg : Segment) (node : TargetNode E F) (kids sibs : Mounted E F) :
    oldAddressEntries cutoff base (.node (id, seg, node) kids sibs) =
      (if id.serial < cutoff then [(base ++ [seg], id)] else []) ++
        oldAddressEntries cutoff (base ++ [seg]) kids ++
          oldAddressEntries cutoff base sibs := by
  by_cases h : id.serial < cutoff <;>
    simp [oldAddressEntries, mountedAddresses, List.filter_append, h]

theorem reconcile_oldAddressEntries_nil (cutoff : Nat) (base : Address)
    (a : Allocation) (target : Target E F) (m : Mounted E F) (a' : Allocation)
    (hcut : cutoff ≤ a.nextId)
    (h : reconcile a .nil target = .ok (m, a')) :
    oldAddressEntries cutoff base m = [] := by
  unfold oldAddressEntries
  apply List.filter_eq_nil_iff.mpr
  intro pair hp
  rcases reconcile_address_provenance base a .nil target m a' h pair hp with
    hOld | hFresh
  · simp [mountedAddresses] at hOld
  · simp [show ¬ pair.2.serial < cutoff by omega]

theorem reconcile_matched_addresses (cutoff : Nat) (base : Address)
    (a : Allocation) (old : Mounted E F) (target : Target E F)
    (m : Mounted E F) (a' : Allocation)
    (hcut : cutoff ≤ a.nextId)
    (hOld : ∀ x ∈ old.labels, x.1.serial < cutoff)
    (h : reconcile a old target = .ok (m, a')) :
    oldAddressEntries cutoff base m = matchedAddresses old base target := by
  induction target generalizing base a old m a' with
  | nil =>
    simp [reconcile] at h
    rcases h with ⟨rfl, rfl⟩
    simp [oldAddressEntries, mountedAddresses, matchedAddresses]
  | node label kids sibs ihKids ihSibs =>
    obtain ⟨seg, node⟩ := label
    cases hc : chooseNode a old seg node with
    | error e => simp [reconcile, hc] at h
    | ok result =>
      obtain ⟨id, oldKids, afterId⟩ := result
      cases hk : reconcile afterId oldKids kids with
      | error e => simp [reconcile, hc, hk] at h
      | ok result =>
        obtain ⟨newKids, afterKids⟩ := result
        cases hs : reconcile afterKids old sibs with
        | error e => simp [reconcile, hc, hk, hs] at h
        | ok result =>
          obtain ⟨newSibs, afterSibs⟩ := result
          simp [reconcile, hc, hk, hs] at h
          rcases h with ⟨rfl, rfl⟩
          have h0 := chooseNode_allocation a old seg node id oldKids afterId hc
          have h1 := reconcile_allocation afterId oldKids kids newKids afterKids hk
          have hsub := chooseNode_children_subset a old seg node id oldKids afterId hc
          have hOldKids : ∀ x ∈ oldKids.labels, x.1.serial < cutoff := by
            intro x hx
            exact hOld x (hsub x hx)
          have hSibs := ihSibs base afterKids old newSibs afterSibs
            (by omega) hOld hs
          rw [oldAddressEntries_node]
          cases hf : findMatch? old seg node with
          | some pair =>
            obtain ⟨oldLabel, foundKids⟩ := pair
            have hChoose := chooseNode_reuses a old seg node oldLabel foundKids hf
            rw [hChoose] at hc
            cases hc
            have hHeadMem := (Forest.findSibling?_sound _ _ _ _ hf).1
            have hHeadBound := hOld oldLabel hHeadMem
            have hKids := ihKids (base ++ [seg]) a oldKids newKids afterKids
              hcut (by
                intro x hx
                exact hOld x ((Forest.findSibling?_sound _ _ _ _ hf).2.2 x hx)) hk
            simp [matchedAddresses, hf, hHeadBound, hKids, hSibs]
          | none =>
            have hFresh := chooseNode_fresh a old seg node id oldKids afterId hf hc
            rcases hFresh with ⟨hSerial, hNil, hNext⟩
            subst oldKids
            have hEmpty := reconcile_oldAddressEntries_nil cutoff (base ++ [seg])
              afterId kids newKids afterKids (by omega) hk
            simp [matchedAddresses, hf, hSerial, show ¬a.nextId < cutoff by omega,
              hEmpty, hSibs]

/-- Whole-forest T3 identity: every ID below the original frontier appears
    exactly at the address selected by same-segment, same-kind matching along
    the complete ancestor path; all other result IDs are fresh. -/
theorem reconcile_reused_kind_paths (a : Allocation) (old : Mounted E F)
    (target : Target E F) (m : Mounted E F) (a' : Allocation)
    (hOld : ∀ x ∈ old.labels, x.1.serial < a.nextId)
    (h : reconcile a old target = .ok (m, a')) :
    oldAddressEntries a.nextId [] m = matchedAddresses old [] target :=
  reconcile_matched_addresses a.nextId [] a old target m a'
    (Nat.le_refl _) hOld h

theorem reconcile_ids_nodup (a : Allocation) (old : Mounted E F)
    (target : Target E F) (m : Mounted E F) (a' : Allocation)
    (hOldBound : ∀ x ∈ old.labels, x.1.serial < a.nextId)
    (hOldIds : (old.labels.map (fun x => x.1)).Nodup)
    (hTarget : ValidTarget target)
    (h : reconcile a old target = .ok (m, a')) :
    (m.labels.map (fun x => x.1)).Nodup := by
  have hShape := (reconcile_structural_validity a old target m a' hTarget h).2
  have hAddress := mountedAddresses_nodup [] m hShape
  have hOldAddresses : ((mountedAddresses [] old).map Prod.snd).Nodup := by
    rw [mountedAddresses_ids]
    exact hOldIds
  have hSource : ∀ x ∈ mountedAddresses [] m,
      x ∈ mountedAddresses [] old ∨ a.nextId ≤ x.2.serial := by
    intro x hx
    rcases reconcile_address_provenance [] a old target m a' h x hx with
      hReuse | hFresh
    · exact Or.inl hReuse
    · exact Or.inr hFresh.1
  have hFresh : (((mountedAddresses [] m).filter
      (fun x => decide (a.nextId ≤ x.2.serial))).map
        (fun x => x.2.serial)).Nodup := by
    rw [← freshSerials_addresses a.nextId [] m,
      reconcile_fresh_range a old target m a' hOldBound h]
    exact List.nodup_range'
  have hIds := ids_nodup_from_provenance a.nextId (mountedAddresses [] old)
    (mountedAddresses [] m) hAddress hOldAddresses hSource hFresh
  rw [mountedAddresses_ids] at hIds
  exact hIds

theorem reconcile_valid_mounted (a : Allocation) (old : Mounted E F)
    (target : Target E F) (m : Mounted E F) (a' : Allocation)
    (hOld : ValidMounted a old) (hTarget : ValidTarget target)
    (h : reconcile a old target = .ok (m, a')) : ValidMounted a' m := by
  rcases hOld with ⟨hCapacity, hIds, hBound, _, _⟩
  have hShape := reconcile_structural_validity a old target m a' hTarget h
  exact ⟨reconcile_bounded a old target m a' hCapacity h,
    reconcile_ids_nodup a old target m a' hBound hIds hTarget h,
    reconcile_ids_bounded a old target m a' hBound h,
    hShape.1, hShape.2⟩

/-- The exported result carries a kernel-checked validity proof constructed
    from reconciliation theorems, without a post-hoc validation branch. -/
structure CheckedMounted (E F : Type) where
  allocation : Allocation
  forest : Mounted E F
  valid : ValidMounted allocation forest

def reconcileChecked (old : CheckedMounted E F) (target : Target E F)
    (hTarget : ValidTarget target) : Except HostErr (CheckedMounted E F) :=
  match h : reconcile old.allocation old.forest target with
  | .error e => .error e
  | .ok (m, next) => .ok ⟨next, m,
      reconcile_valid_mounted old.allocation old.forest target m next old.valid hTarget h⟩

/-- The checked core authoring path supplies target validity itself. -/
def reconcileCheckedView (old : CheckedMounted E F)
    (view : ViewApi.CheckedView E F) : Except HostErr (CheckedMounted E F) :=
  reconcileChecked old (lowerChecked view) (lowerChecked_valid view)

@[simp] theorem reconcileChecked_isOk (old : CheckedMounted E F)
    (target : Target E F) (hTarget : ValidTarget target) :
    (reconcileChecked old target hTarget).isOk =
      (reconcile old.allocation old.forest target).isOk := by
  unfold reconcileChecked
  split <;> simp_all <;> rfl

/-- A budget of one ID per target node always suffices, regardless of the old
    forest or how many nodes are reused. The result consumes no more IDs than
    the target node count. -/
theorem reconcile_success_if_capacity (target : Target E F) :
    ∀ (a : Allocation) (old : Mounted E F),
      a.nextId + target.labels.length ≤ a.capacity →
      ∃ m a', reconcile a old target = .ok (m, a') ∧
        a'.nextId ≤ a.nextId + target.labels.length := by
  induction target with
  | nil =>
    intro a old _
    exact ⟨.nil, a, rfl, by simp [Forest.labels]⟩
  | node label kids sibs ihKids ihSibs =>
    intro a old hBudget
    obtain ⟨seg, node⟩ := label
    have hCount : a.nextId + 1 + kids.labels.length + sibs.labels.length ≤
        a.capacity := by
      simp [Forest.labels, List.length_append] at hBudget
      omega
    obtain ⟨id, oldKids, afterId, hc, hStep⟩ :=
      chooseNode_success a old seg node (by omega)
    have h0 := chooseNode_allocation a old seg node id oldKids afterId hc
    obtain ⟨newKids, afterKids, hk, hKidBound⟩ :=
      ihKids afterId oldKids (by omega)
    have h1 := reconcile_allocation afterId oldKids kids newKids afterKids hk
    obtain ⟨newSibs, afterSibs, hs, hSibBound⟩ :=
      ihSibs afterKids old (by omega)
    refine ⟨.node (id, seg, node) newKids newSibs, afterSibs, ?_, ?_⟩
    · simp [reconcile, hc, hk, hs]
    · simp only [Forest.labels, List.length_cons, List.length_append]
      omega

theorem Allocation.mint_error (a : Allocation) (e : HostErr)
    (h : a.mint = .error e) : e = .allocationExhausted := by
  unfold Allocation.mint at h
  split at h <;> cases h <;> rfl

theorem chooseNode_error (a : Allocation) (old : Mounted E F)
    (seg : Segment) (node : TargetNode E F) (e : HostErr)
    (h : chooseNode a old seg node = .error e) :
    e = .allocationExhausted := by
  unfold chooseNode at h
  cases hf : findMatch? old seg node with
  | some pair => simp [hf] at h
  | none =>
    cases hm : a.mint with
    | ok pair => simp [hf, hm] at h
    | error err =>
      simp [hf, hm] at h
      rcases h with rfl
      exact Allocation.mint_error a err hm

theorem reconcile_error_only_exhaustion (a : Allocation) (old : Mounted E F)
    (target : Target E F) (e : HostErr)
    (h : reconcile a old target = .error e) : e = .allocationExhausted := by
  induction target generalizing a old e with
  | nil => simp [reconcile] at h
  | node label kids sibs ihKids ihSibs =>
    obtain ⟨seg, node⟩ := label
    cases hc : chooseNode a old seg node with
    | error err =>
      simp [reconcile, hc] at h
      rcases h with rfl
      exact chooseNode_error a old seg node err hc
    | ok result =>
      obtain ⟨id, oldKids, afterId⟩ := result
      cases hk : reconcile afterId oldKids kids with
      | error err =>
        simp [reconcile, hc, hk] at h
        rcases h with rfl
        exact ihKids afterId oldKids err hk
      | ok result =>
        obtain ⟨newKids, afterKids⟩ := result
        cases hs : reconcile afterKids old sibs with
        | error err =>
          simp [reconcile, hc, hk, hs] at h
          rcases h with rfl
          exact ihSibs afterKids old err hs
        | ok result => simp [reconcile, hc, hk, hs] at h

/-- Initial mount allocates exactly once for each target node. -/
theorem reconcile_empty_exact_count (a : Allocation) (target : Target E F)
    (m : Mounted E F) (a' : Allocation)
    (h : reconcile a .nil target = .ok (m, a')) :
    a'.nextId = a.nextId + target.labels.length := by
  induction target generalizing a m a' with
  | nil =>
    simp [reconcile] at h
    rcases h with ⟨rfl, rfl⟩
    rfl
  | node label kids sibs ihKids ihSibs =>
    obtain ⟨seg, node⟩ := label
    cases hc : chooseNode a .nil seg node with
    | error e => simp [reconcile, hc] at h
    | ok result =>
      obtain ⟨id, oldKids, afterId⟩ := result
      have hf := chooseNode_fresh a .nil seg node id oldKids afterId (by rfl) hc
      rcases hf with ⟨_, hNil, hStep⟩
      subst oldKids
      cases hk : reconcile afterId .nil kids with
      | error e => simp [reconcile, hc, hk] at h
      | ok result =>
        obtain ⟨newKids, afterKids⟩ := result
        cases hs : reconcile afterKids .nil sibs with
        | error e => simp [reconcile, hc, hk, hs] at h
        | ok result =>
          obtain ⟨newSibs, afterSibs⟩ := result
          simp [reconcile, hc, hk, hs] at h
          rcases h with ⟨rfl, rfl⟩
          have hKids := ihKids afterId newKids afterKids hk
          have hSibs := ihSibs afterKids newSibs afterSibs hs
          simp only [Forest.labels, List.length_cons, List.length_append]
          omega

theorem reconcile_head_reuses (a : Allocation) (old : Mounted E F)
    (seg : Segment) (node : TargetNode E F) (kids sibs : Target E F)
    (label : NodeId × Segment × TargetNode E F) (oldKids : Mounted E F)
    (m : Mounted E F) (a' : Allocation)
    (hmatch : findMatch? old seg node = some (label, oldKids))
    (h : reconcile a old (.node (seg, node) kids sibs) = .ok (m, a')) :
    ∃ newKids newSibs, m = .node (label.1, seg, node) newKids newSibs := by
  have hc := chooseNode_reuses a old seg node label oldKids hmatch
  simp only [reconcile, hc] at h
  cases hk : reconcile a oldKids kids with
  | error e => simp [hk] at h
  | ok p =>
    obtain ⟨newKids, afterKids⟩ := p
    cases hs : reconcile afterKids old sibs with
    | error e => simp [hk, hs] at h
    | ok q =>
      obtain ⟨newSibs, afterSibs⟩ := q
      simp [hk, hs] at h
      exact ⟨newKids, newSibs, h.1.symm⟩

theorem reconcile_head_fresh (a : Allocation) (old : Mounted E F)
    (seg : Segment) (node : TargetNode E F) (kids sibs : Target E F)
    (m : Mounted E F) (a' : Allocation)
    (hmiss : findMatch? old seg node = none)
    (h : reconcile a old (.node (seg, node) kids sibs) = .ok (m, a')) :
    ∃ id newKids newSibs, m = .node (id, seg, node) newKids newSibs ∧
      id.serial = a.nextId := by
  cases hc : chooseNode a old seg node with
  | error e => simp [reconcile, hc] at h
  | ok p =>
    obtain ⟨id, oldKids, afterId⟩ := p
    have hf := chooseNode_fresh a old seg node id oldKids afterId hmiss hc
    simp only [reconcile, hc] at h
    cases hk : reconcile afterId oldKids kids with
    | error e => simp [hk] at h
    | ok p =>
      obtain ⟨newKids, afterKids⟩ := p
      cases hs : reconcile afterKids old sibs with
      | error e => simp [hk, hs] at h
      | ok q =>
        obtain ⟨newSibs, afterSibs⟩ := q
        simp [hk, hs] at h
        exact ⟨id, newKids, newSibs, h.1.symm, hf.1⟩

/-! ### Safe Post-Commit `NodeId` Recycling

The monotonic `Allocation` / `reconcile` path above is preserved untouched for
compatibility with existing diff proofs. For long-running sessions that perform
unbounded mount/unmount cycles without exhausting `capacity`, `RecycledAllocation`
tracks a `freeList` of unmounted `NodeId`s reclaimed strictly after commit once
they are no longer live in the mounted forest. -/

/-- Allocation frontier paired with a post-commit free-list of unmounted `NodeId`s. -/
structure RecycledAllocation where
  alloc : Allocation
  freeList : List NodeId := []
  deriving Repr, DecidableEq

def RecycledAllocation.init (epoch : Lakeport.Epoch) (capacity : Nat) : RecycledAllocation :=
  { alloc := ⟨epoch, 0, capacity⟩, freeList := [] }

def RecycledAllocation.available (r : RecycledAllocation) : Nat :=
  r.freeList.length + (r.alloc.capacity - r.alloc.nextId)

/-- Mint from the recycled free-list first; advance the monotonic frontier only
    when the free-list is empty. -/
def RecycledAllocation.mint (r : RecycledAllocation) :
    Except HostErr (NodeId × RecycledAllocation) :=
  match r.freeList with
  | id :: rest => .ok (id, { r with freeList := rest })
  | [] =>
    match r.alloc.mint with
    | .error e => .error e
    | .ok (id, nextAlloc) => .ok (id, { alloc := nextAlloc, freeList := [] })

def chooseNodeRecycled (r : RecycledAllocation) (old : Mounted E F) (seg : Segment)
    (node : TargetNode E F) : Except HostErr (NodeId × Mounted E F × RecycledAllocation) :=
  match findMatch? old seg node with
  | some (a, kids) => .ok (a.1, kids, r)
  | none =>
    match r.mint with
    | .error e => .error e
    | .ok (id, next) => .ok (id, .nil, next)

/-- Traversal phase: matches existing siblings or allocates from `freeList` / frontier
    without touching `old`'s unmounted IDs until the new forest is complete. -/
def reconcileRecycledPass (r : RecycledAllocation) (old : Mounted E F) :
    Target E F → Except HostErr (Mounted E F × RecycledAllocation)
  | .nil => .ok (.nil, r)
  | .node (seg, node) kids sibs =>
    match chooseNodeRecycled r old seg node with
    | .error e => .error e
    | .ok (id, oldKids, afterId) =>
      match reconcileRecycledPass afterId oldKids kids with
      | .error e => .error e
      | .ok (newKids, afterKids) =>
        match reconcileRecycledPass afterKids old sibs with
        | .error e => .error e
        | .ok (newSibs, afterSibs) =>
          .ok (.node (id, seg, node) newKids newSibs, afterSibs)

/-- IDs that were live in `old` and are no longer live in `new`. -/
def unmountedIds (old new : Mounted E F) : List NodeId :=
  (old.labels.map (fun x => x.1)).filter
    (fun id => !(new.labels.map (fun x => x.1)).contains id)

/-- Post-commit reclamation pushes unmounted IDs onto `freeList` once `new` is live. -/
def RecycledAllocation.reclaim (r : RecycledAllocation) (old new : Mounted E F) :
    RecycledAllocation :=
  { r with freeList := unmountedIds old new ++ r.freeList }

/-- Complete recycled reconciliation: traverse target and reclaim unmounted IDs on commit. -/
def reconcileRecycled (r : RecycledAllocation) (old : Mounted E F) (target : Target E F) :
    Except HostErr (Mounted E F × RecycledAllocation) :=
  match reconcileRecycledPass r old target with
  | .error e => .error e
  | .ok (new, afterPass) => .ok (new, afterPass.reclaim old new)

/-- Full invariant for recycled allocation: live IDs and `freeList` are disjoint,
    duplicate-free, strictly below `nextId`, and satisfy exact conservation
    `live + freeList = nextId ≤ capacity`. -/
def ValidRecycledMounted (r : RecycledAllocation) (m : Mounted E F) : Prop :=
  ValidMounted r.alloc m ∧
  r.freeList.Nodup ∧
  (∀ id ∈ r.freeList, id.serial < r.alloc.nextId) ∧
  (∀ id ∈ r.freeList, id ∉ m.labels.map (fun x => x.1)) ∧
  m.labels.length + r.freeList.length = r.alloc.nextId

theorem validRecycledMounted_init (epoch : Lakeport.Epoch) (capacity : Nat) :
    ValidRecycledMounted (RecycledAllocation.init epoch capacity) (.nil : Mounted E F) := by
  simp [ValidRecycledMounted, ValidMounted, RecycledAllocation.init,
    Forest.labels, legalMountedChildren, uniqueMountedSegments]

theorem RecycledAllocation.mint_spec (r r' : RecycledAllocation) (id : NodeId)
    (h : r.mint = .ok (id, r')) :
    r'.alloc.epoch = r.alloc.epoch ∧
    r'.alloc.capacity = r.alloc.capacity ∧
    ((r.freeList = id :: r'.freeList ∧ r'.alloc = r.alloc) ∨
      (r.freeList = [] ∧ r'.freeList = [] ∧
        r'.alloc.nextId = r.alloc.nextId + 1 ∧ id.serial = r.alloc.nextId)) := by
  unfold RecycledAllocation.mint at h
  cases hf : r.freeList with
  | cons head tail =>
    simp [hf] at h
    rcases h with ⟨rfl, rfl⟩
    exact ⟨rfl, rfl, Or.inl ⟨rfl, rfl⟩⟩
  | nil =>
    simp [hf] at h
    cases hm : r.alloc.mint with
    | error e => simp [hm] at h
    | ok p =>
      obtain ⟨fresh, nextAlloc⟩ := p
      simp [hm] at h
      rcases h with ⟨rfl, rfl⟩
      have he := Allocation.mint_epoch r.alloc nextAlloc fresh hm
      have hc := Allocation.mint_capacity r.alloc nextAlloc fresh hm
      have hn := Allocation.mint_next r.alloc nextAlloc fresh hm
      exact ⟨he, hc, Or.inr ⟨rfl, rfl, hn.1, hn.2⟩⟩

theorem RecycledAllocation.mint_bounded (r r' : RecycledAllocation) (id : NodeId)
    (hbound : r.alloc.nextId ≤ r.alloc.capacity)
    (h : r.mint = .ok (id, r')) : r'.alloc.nextId ≤ r'.alloc.capacity := by
  unfold RecycledAllocation.mint at h
  cases hf : r.freeList with
  | cons head tail =>
    simp [hf] at h
    rcases h with ⟨rfl, rfl⟩
    exact hbound
  | nil =>
    simp [hf] at h
    cases hm : r.alloc.mint with
    | error e => simp [hm] at h
    | ok p =>
      obtain ⟨fresh, nextAlloc⟩ := p
      simp [hm] at h
      rcases h with ⟨rfl, rfl⟩
      exact Allocation.mint_bounded r.alloc nextAlloc fresh hm

theorem RecycledAllocation.mint_error (r : RecycledAllocation) (e : HostErr)
    (h : r.mint = .error e) : e = .allocationExhausted := by
  unfold RecycledAllocation.mint at h
  cases hf : r.freeList with
  | cons head tail => simp [hf] at h
  | nil =>
    simp [hf] at h
    cases hm : r.alloc.mint with
    | ok p => simp [hm] at h
    | error err =>
      simp [hm] at h
      subst h
      exact Allocation.mint_error r.alloc err hm

theorem RecycledAllocation.mint_success (r : RecycledAllocation) (havail : 0 < r.available) :
    ∃ id r', r.mint = .ok (id, r') ∧ r'.available + 1 = r.available := by
  unfold RecycledAllocation.available at havail
  cases hf : r.freeList with
  | cons head tail =>
    refine ⟨head, { r with freeList := tail }, by simp [RecycledAllocation.mint, hf], ?_⟩
    simp [RecycledAllocation.available, hf]
    omega
  | nil =>
    simp [hf] at havail
    have hlt : r.alloc.nextId < r.alloc.capacity := by omega
    have hSome : r.alloc.nextNodeId ≠ none := by
      simp [Allocation.nextNodeId, Host.nextNodeId, Allocation.hostTree, hlt]
    cases hn : r.alloc.nextNodeId with
    | none => exact False.elim (hSome hn)
    | some id =>
      refine ⟨id, { alloc := { r.alloc with nextId := r.alloc.nextId + 1 }, freeList := [] },
        by simp [RecycledAllocation.mint, hf, Allocation.mint, hn], ?_⟩
      simp [RecycledAllocation.available, hf]
      omega

theorem chooseNodeRecycled_spec (r : RecycledAllocation) (old : Mounted E F)
    (seg : Segment) (node : TargetNode E F) (id : NodeId)
    (oldKids : Mounted E F) (r' : RecycledAllocation)
    (h : chooseNodeRecycled r old seg node = .ok (id, oldKids, r')) :
    r'.alloc.epoch = r.alloc.epoch ∧
    r'.alloc.capacity = r.alloc.capacity ∧
    r.alloc.nextId ≤ r'.alloc.nextId ∧
    (∃ popped, r.freeList = popped ++ r'.freeList ∧
      (r'.freeList ≠ [] → r'.alloc.nextId = r.alloc.nextId)) := by
  unfold chooseNodeRecycled at h
  cases hf : findMatch? old seg node with
  | some p =>
    obtain ⟨label, kids⟩ := p
    simp [hf] at h
    rcases h with ⟨rfl, rfl, rfl⟩
    exact ⟨rfl, rfl, Nat.le_refl _, [], rfl, fun _ => rfl⟩
  | none =>
    cases hm : r.mint with
    | error e => simp [hf, hm] at h
    | ok p =>
      obtain ⟨fresh, next⟩ := p
      simp [hf, hm] at h
      rcases h with ⟨rfl, rfl, rfl⟩
      rcases RecycledAllocation.mint_spec r next fresh hm with ⟨he, hc, hcase⟩
      rcases hcase with ⟨hfl, halloc⟩ | ⟨hfl, hfl', hnext, _⟩
      · exact ⟨he, hc, by rw [halloc]; exact Nat.le_refl _, [fresh], hfl, fun _ => by rw [halloc]⟩
      · exact ⟨he, hc, by omega, [], by simp [hfl, hfl'], fun hne => False.elim (hne hfl')⟩

theorem chooseNodeRecycled_bounded (r : RecycledAllocation) (old : Mounted E F)
    (seg : Segment) (node : TargetNode E F) (id : NodeId)
    (oldKids : Mounted E F) (r' : RecycledAllocation)
    (hbound : r.alloc.nextId ≤ r.alloc.capacity)
    (h : chooseNodeRecycled r old seg node = .ok (id, oldKids, r')) :
    r'.alloc.nextId ≤ r'.alloc.capacity := by
  unfold chooseNodeRecycled at h
  cases hf : findMatch? old seg node with
  | some p =>
    obtain ⟨label, kids⟩ := p
    simp [hf] at h
    rcases h with ⟨rfl, rfl, rfl⟩
    exact hbound
  | none =>
    cases hm : r.mint with
    | error e => simp [hf, hm] at h
    | ok p =>
      obtain ⟨fresh, next⟩ := p
      simp [hf, hm] at h
      rcases h with ⟨rfl, rfl, rfl⟩
      exact RecycledAllocation.mint_bounded r next fresh hbound hm

theorem chooseNodeRecycled_children_subset (r : RecycledAllocation) (old : Mounted E F)
    (seg : Segment) (node : TargetNode E F) (id : NodeId)
    (oldKids : Mounted E F) (r' : RecycledAllocation)
    (h : chooseNodeRecycled r old seg node = .ok (id, oldKids, r')) :
    ∀ x ∈ oldKids.labels, x ∈ old.labels := by
  unfold chooseNodeRecycled at h
  cases hf : findMatch? old seg node with
  | some pair =>
    obtain ⟨label, kids⟩ := pair
    simp [hf] at h
    rcases h with ⟨rfl, rfl, rfl⟩
    exact (Forest.findSibling?_sound _ _ _ _ hf).2.2
  | none =>
    cases hm : r.mint with
    | error e => simp [hf, hm] at h
    | ok pair =>
      obtain ⟨fresh, next⟩ := pair
      simp [hf, hm] at h
      rcases h with ⟨rfl, rfl, rfl⟩
      simp [Forest.labels]

theorem chooseNodeRecycled_address_source (base : Address) (r : RecycledAllocation)
    (old : Mounted E F) (seg : Segment) (node : TargetNode E F)
    (id : NodeId) (oldKids : Mounted E F) (r' : RecycledAllocation)
    (h : chooseNodeRecycled r old seg node = .ok (id, oldKids, r')) :
    ((base ++ [seg], id) ∈ mountedAddresses base old ∧
      (∀ x ∈ mountedAddresses (base ++ [seg]) oldKids, x ∈ mountedAddresses base old) ∧
      r' = r) ∨
    (oldKids = .nil ∧
      ((r.freeList = id :: r'.freeList ∧ r'.alloc = r.alloc) ∨
        (r.freeList = [] ∧ r'.freeList = [] ∧
          r'.alloc.nextId = r.alloc.nextId + 1 ∧ id.serial = r.alloc.nextId))) := by
  unfold chooseNodeRecycled at h
  cases hf : findMatch? old seg node with
  | some pair =>
    obtain ⟨label, kids⟩ := pair
    simp [hf] at h
    rcases h with ⟨rfl, rfl, rfl⟩
    have hfind : old.findSibling? (fun x => x.2.1 == seg && x.2.2.kind == node.kind) =
        some (label, kids) := hf
    have hp := (Forest.findSibling?_sound _ _ _ _ hfind).2.1
    have hseg : label.2.1 = seg := by
      simp only [Bool.and_eq_true, beq_iff_eq] at hp
      exact hp.1
    have haddr := mountedAddresses_findSibling base old _ label kids hfind
    rw [hseg] at haddr
    exact Or.inl ⟨haddr.1, haddr.2, rfl⟩
  | none =>
    cases hm : r.mint with
    | error e => simp [hf, hm] at h
    | ok pair =>
      obtain ⟨fresh, next⟩ := pair
      simp [hf, hm] at h
      rcases h with ⟨rfl, rfl, rfl⟩
      exact Or.inr ⟨rfl, (RecycledAllocation.mint_spec r next fresh hm).2.2⟩

theorem chooseNodeRecycled_success (r : RecycledAllocation) (old : Mounted E F)
    (seg : Segment) (node : TargetNode E F) (havail : 0 < r.available) :
    ∃ id oldKids r', chooseNodeRecycled r old seg node = .ok (id, oldKids, r') ∧
      r.available ≤ r'.available + 1 := by
  cases hf : findMatch? old seg node with
  | some pair =>
    obtain ⟨label, kids⟩ := pair
    exact ⟨label.1, kids, r, by simp [chooseNodeRecycled, hf], by omega⟩
  | none =>
    obtain ⟨id, r', hm, hdec⟩ := RecycledAllocation.mint_success r havail
    exact ⟨id, .nil, r', by simp [chooseNodeRecycled, hf, hm], by omega⟩

theorem reconcileRecycledPass_allocation (r : RecycledAllocation) (old : Mounted E F)
    (target : Target E F) (m : Mounted E F) (r' : RecycledAllocation)
    (h : reconcileRecycledPass r old target = .ok (m, r')) :
    r'.alloc.epoch = r.alloc.epoch ∧
    r'.alloc.capacity = r.alloc.capacity ∧
    r.alloc.nextId ≤ r'.alloc.nextId ∧
    (∃ popped, r.freeList = popped ++ r'.freeList ∧
      (r'.freeList ≠ [] → r'.alloc.nextId = r.alloc.nextId)) := by
  induction target generalizing r old m r' with
  | nil =>
    simp [reconcileRecycledPass] at h
    rcases h with ⟨rfl, rfl⟩
    exact ⟨rfl, rfl, Nat.le_refl _, [], rfl, fun _ => rfl⟩
  | node label kids sibs ihKids ihSibs =>
    obtain ⟨seg, node⟩ := label
    cases hc : chooseNodeRecycled r old seg node with
    | error e => simp [reconcileRecycledPass, hc] at h
    | ok p =>
      obtain ⟨id, oldKids, afterId⟩ := p
      cases hk : reconcileRecycledPass afterId oldKids kids with
      | error e => simp [reconcileRecycledPass, hc, hk] at h
      | ok p =>
        obtain ⟨newKids, afterKids⟩ := p
        cases hs : reconcileRecycledPass afterKids old sibs with
        | error e => simp [reconcileRecycledPass, hc, hk, hs] at h
        | ok q =>
          obtain ⟨newSibs, afterSibs⟩ := q
          simp [reconcileRecycledPass, hc, hk, hs] at h
          rcases h with ⟨rfl, rfl⟩
          obtain ⟨he0, hc0, hn0, p0, hfl0, hne0⟩ :=
            chooseNodeRecycled_spec r old seg node id oldKids afterId hc
          obtain ⟨he1, hc1, hn1, p1, hfl1, hne1⟩ :=
            ihKids afterId oldKids newKids afterKids hk
          obtain ⟨he2, hc2, hn2, p2, hfl2, hne2⟩ :=
            ihSibs afterKids old newSibs afterSibs hs
          refine ⟨he2.trans (he1.trans he0), hc2.trans (hc1.trans hc0),
            Nat.le_trans hn0 (Nat.le_trans hn1 hn2), p0 ++ p1 ++ p2, ?_, ?_⟩
          · simp [hfl0, hfl1, hfl2, List.append_assoc]
          · intro hne
            have hneKids : afterKids.freeList ≠ [] := by
              rw [hfl2]
              intro heq
              exact hne (List.append_eq_nil_iff.mp heq).2
            have hneId : afterId.freeList ≠ [] := by
              rw [hfl1]
              intro heq
              exact hneKids (List.append_eq_nil_iff.mp heq).2
            exact (hne2 hne).trans ((hne1 hneKids).trans (hne0 hneId))

theorem reconcileRecycledPass_bounded (r : RecycledAllocation) (old : Mounted E F)
    (target : Target E F) (m : Mounted E F) (r' : RecycledAllocation)
    (hbound : r.alloc.nextId ≤ r.alloc.capacity)
    (h : reconcileRecycledPass r old target = .ok (m, r')) :
    r'.alloc.nextId ≤ r'.alloc.capacity := by
  induction target generalizing r old m r' with
  | nil =>
    simp [reconcileRecycledPass] at h
    rcases h with ⟨rfl, rfl⟩
    exact hbound
  | node label kids sibs ihKids ihSibs =>
    obtain ⟨seg, node⟩ := label
    cases hc : chooseNodeRecycled r old seg node with
    | error e => simp [reconcileRecycledPass, hc] at h
    | ok p =>
      obtain ⟨id, oldKids, afterId⟩ := p
      cases hk : reconcileRecycledPass afterId oldKids kids with
      | error e => simp [reconcileRecycledPass, hc, hk] at h
      | ok p =>
        obtain ⟨newKids, afterKids⟩ := p
        cases hs : reconcileRecycledPass afterKids old sibs with
        | error e => simp [reconcileRecycledPass, hc, hk, hs] at h
        | ok q =>
          obtain ⟨newSibs, afterSibs⟩ := q
          simp [reconcileRecycledPass, hc, hk, hs] at h
          rcases h with ⟨rfl, rfl⟩
          exact ihSibs afterKids old newSibs afterSibs
            (ihKids afterId oldKids newKids afterKids
              (chooseNodeRecycled_bounded r old seg node id oldKids afterId hbound hc) hk) hs

theorem reconcileRecycledPass_target_erasure (r : RecycledAllocation) (old : Mounted E F)
    (target : Target E F) (m : Mounted E F) (r' : RecycledAllocation)
    (h : reconcileRecycledPass r old target = .ok (m, r')) :
    mountedTarget m = target := by
  induction target generalizing r old m r' with
  | nil =>
    simp [reconcileRecycledPass] at h
    rcases h with ⟨rfl, rfl⟩
    rfl
  | node label kids sibs ihKids ihSibs =>
    obtain ⟨seg, node⟩ := label
    cases hc : chooseNodeRecycled r old seg node with
    | error e => simp [reconcileRecycledPass, hc] at h
    | ok p =>
      obtain ⟨id, oldKids, afterId⟩ := p
      cases hk : reconcileRecycledPass afterId oldKids kids with
      | error e => simp [reconcileRecycledPass, hc, hk] at h
      | ok p =>
        obtain ⟨newKids, afterKids⟩ := p
        cases hs : reconcileRecycledPass afterKids old sibs with
        | error e => simp [reconcileRecycledPass, hc, hk, hs] at h
        | ok q =>
          obtain ⟨newSibs, afterSibs⟩ := q
          simp [reconcileRecycledPass, hc, hk, hs] at h
          rcases h with ⟨rfl, rfl⟩
          have hkids := ihKids _ _ _ _ hk
          have hsibs := ihSibs _ _ _ _ hs
          simp only [mountedTarget] at hkids hsibs
          simp only [mountedTarget, Forest.map, hkids, hsibs]

private theorem recycled_serials_chain (p1 p2 : List NodeId)
    (n0 n1 n2 : Nat) (h01 : n0 ≤ n1) (h12 : n1 ≤ n2)
    (hguard : p2 ≠ [] → n1 = n0) :
    (p1.map NodeId.serial ++ List.range' n0 (n1 - n0)) ++
      (p2.map NodeId.serial ++ List.range' n1 (n2 - n1)) =
      (p1 ++ p2).map NodeId.serial ++ List.range' n0 (n2 - n0) := by
  cases p2 with
  | nil =>
    simp only [List.map_nil, List.nil_append, List.append_nil, List.append_assoc]
    rw [serialRange_chain n0 n1 n2 h01 h12]
  | cons a rest =>
    have heq : n1 = n0 := hguard (by simp)
    subst heq
    simp [List.map_append, List.append_assoc]

theorem reconcileRecycledPass_address_provenance (base : Address)
    (r : RecycledAllocation) (old : Mounted E F) (target : Target E F)
    (m : Mounted E F) (r' : RecycledAllocation)
    (h : reconcileRecycledPass r old target = .ok (m, r')) :
    ∀ pair ∈ mountedAddresses base m,
      pair ∈ mountedAddresses base old ∨
        pair.2 ∈ r.freeList ∨
        (r.alloc.nextId ≤ pair.2.serial ∧ pair.2.serial < r'.alloc.nextId) := by
  induction target generalizing base r old m r' with
  | nil =>
    simp [reconcileRecycledPass] at h
    rcases h with ⟨rfl, rfl⟩
    simp [mountedAddresses]
  | node label kids sibs ihKids ihSibs =>
    obtain ⟨seg, node⟩ := label
    cases hc : chooseNodeRecycled r old seg node with
    | error e => simp [reconcileRecycledPass, hc] at h
    | ok p =>
      obtain ⟨id, oldKids, afterId⟩ := p
      cases hk : reconcileRecycledPass afterId oldKids kids with
      | error e => simp [reconcileRecycledPass, hc, hk] at h
      | ok p =>
        obtain ⟨newKids, afterKids⟩ := p
        cases hs : reconcileRecycledPass afterKids old sibs with
        | error e => simp [reconcileRecycledPass, hc, hk, hs] at h
        | ok q =>
          obtain ⟨newSibs, afterSibs⟩ := q
          simp [reconcileRecycledPass, hc, hk, hs] at h
          rcases h with ⟨rfl, rfl⟩
          obtain ⟨_, _, hn0, p0, hfl0, _⟩ :=
            chooseNodeRecycled_spec r old seg node id oldKids afterId hc
          obtain ⟨_, _, hn1, p1, hfl1, _⟩ :=
            reconcileRecycledPass_allocation afterId oldKids kids newKids afterKids hk
          obtain ⟨_, _, hn2, _, _, _⟩ :=
            reconcileRecycledPass_allocation afterKids old sibs newSibs afterSibs hs
          have hsource := chooseNodeRecycled_address_source base r old seg node id oldKids afterId hc
          intro pair hp
          simp only [mountedAddresses, List.mem_cons, List.mem_append] at hp
          rcases hp with hp | hp | hp
          · cases hp
            rcases hsource with ⟨hOld, _, _⟩ | ⟨_, hmint⟩
            · exact Or.inl hOld
            · rcases hmint with ⟨hfl, _⟩ | ⟨_, _, hnext, hser⟩
              · exact Or.inr (Or.inl (by simp [hfl]))
              · exact Or.inr (Or.inr ⟨by dsimp; omega, by dsimp; omega⟩)
          · rcases ihKids (base ++ [seg]) afterId oldKids newKids afterKids hk pair hp with
              hOld | hFree | hFresh
            · rcases hsource with ⟨_, hsub, _⟩ | ⟨hnil, _⟩
              · exact Or.inl (hsub pair hOld)
              · subst oldKids
                simp [mountedAddresses] at hOld
            · exact Or.inr (Or.inl (by rw [hfl0]; exact List.mem_append_right _ hFree))
            · exact Or.inr (Or.inr ⟨by omega, by omega⟩)
          · rcases ihSibs base afterKids old newSibs afterSibs hs pair hp with
              hOld | hFree | hFresh
            · exact Or.inl hOld
            · exact Or.inr (Or.inl (by
                rw [hfl0, hfl1]
                exact List.mem_append_right _ (List.mem_append_right _ hFree)))
            · exact Or.inr (Or.inr ⟨by omega, by omega⟩)

/-- Exact preorder serials of every newly allocated (non-old) node during a recycled pass. -/
theorem reconcileRecycledPass_fresh_serials (cutoff : Nat) (oldIds : List NodeId)
    (r : RecycledAllocation) (old : Mounted E F) (target : Target E F)
    (m : Mounted E F) (r' : RecycledAllocation) (popped : List NodeId)
    (hcut : cutoff ≤ r.alloc.nextId)
    (hOldSub : ∀ x ∈ old.labels, x.1 ∈ oldIds)
    (hOldBound : ∀ id ∈ oldIds, id.serial < cutoff)
    (hDisj : ∀ id ∈ r.freeList, id ∉ oldIds)
    (hfl : r.freeList = popped ++ r'.freeList)
    (h : reconcileRecycledPass r old target = .ok (m, r')) :
    ((m.labels.map (fun x => x.1)).filter (fun id => !oldIds.contains id)).map NodeId.serial =
      popped.map NodeId.serial ++ List.range' r.alloc.nextId (r'.alloc.nextId - r.alloc.nextId) := by
  induction target generalizing r old m r' popped with
  | nil =>
    simp [reconcileRecycledPass] at h
    rcases h with ⟨rfl, rfl⟩
    have hpop : popped = [] := by
      have hlen := congrArg List.length hfl
      simp only [List.length_append] at hlen
      exact List.eq_nil_of_length_eq_zero (by omega)
    subst hpop
    simp [Forest.labels]
  | node label kids sibs ihKids ihSibs =>
    obtain ⟨seg, node⟩ := label
    cases hc : chooseNodeRecycled r old seg node with
    | error e => simp [reconcileRecycledPass, hc] at h
    | ok p =>
      obtain ⟨id, oldKids, afterId⟩ := p
      cases hk : reconcileRecycledPass afterId oldKids kids with
      | error e => simp [reconcileRecycledPass, hc, hk] at h
      | ok p =>
        obtain ⟨newKids, afterKids⟩ := p
        cases hs : reconcileRecycledPass afterKids old sibs with
        | error e => simp [reconcileRecycledPass, hc, hk, hs] at h
        | ok q =>
          obtain ⟨newSibs, afterSibs⟩ := q
          simp [reconcileRecycledPass, hc, hk, hs] at h
          rcases h with ⟨rfl, rfl⟩
          obtain ⟨_, _, hn0, p0, hfl0, hne0⟩ :=
            chooseNodeRecycled_spec r old seg node id oldKids afterId hc
          obtain ⟨_, _, hn1, p1, hfl1, hne1⟩ :=
            reconcileRecycledPass_allocation afterId oldKids kids newKids afterKids hk
          obtain ⟨_, _, hn2, p2, hfl2, hne2⟩ :=
            reconcileRecycledPass_allocation afterKids old sibs newSibs afterSibs hs
          have hpopEq : popped = p0 ++ p1 ++ p2 := by
            have hboth : popped ++ afterSibs.freeList = (p0 ++ p1 ++ p2) ++ afterSibs.freeList := by
              rw [← hfl, hfl0, hfl1, hfl2]
              simp [List.append_assoc]
            exact List.append_cancel_right hboth
          have hDisjId : ∀ x ∈ afterId.freeList, x ∉ oldIds := fun x hx =>
            hDisj x (by rw [hfl0]; exact List.mem_append_right _ hx)
          have hDisjKids : ∀ x ∈ afterKids.freeList, x ∉ oldIds := fun x hx =>
            hDisjId x (by rw [hfl1]; exact List.mem_append_right _ hx)
          have hOldKidsSub : ∀ x ∈ oldKids.labels, x.1 ∈ oldIds := fun x hx =>
            hOldSub x (chooseNodeRecycled_children_subset r old seg node id oldKids afterId hc x hx)
          have hKids := ihKids afterId oldKids newKids afterKids p1
            (by omega) hOldKidsSub hDisjId hfl1 hk
          have hSibs := ihSibs afterKids old newSibs afterSibs p2
            (by omega) hOldSub hDisjKids hfl2 hs
          have hGuard12 : p2 ≠ [] → afterKids.alloc.nextId = afterId.alloc.nextId := by
            intro hp2
            apply hne1
            rw [hfl2]
            intro heq
            exact hp2 (List.append_eq_nil_iff.mp heq).1
          have hTail :
              (((newKids.labels.map (fun x => x.1)).filter (fun x => !oldIds.contains x)).map NodeId.serial) ++
              (((newSibs.labels.map (fun x => x.1)).filter (fun x => !oldIds.contains x)).map NodeId.serial) =
              (p1 ++ p2).map NodeId.serial ++
                List.range' afterId.alloc.nextId (afterSibs.alloc.nextId - afterId.alloc.nextId) := by
            rw [hKids, hSibs]
            exact recycled_serials_chain p1 p2 afterId.alloc.nextId afterKids.alloc.nextId
              afterSibs.alloc.nextId hn1 hn2 hGuard12
          simp only [Forest.labels, List.map_cons, List.map_append, List.filter_cons,
            List.filter_append]
          rcases chooseNodeRecycled_address_source [] r old seg node id oldKids afterId hc with
            ⟨hOldAddr, _, heqR⟩ | ⟨_, hmint⟩
          · have hidMem : id ∈ old.labels.map (fun x => x.1) := by
              rw [← mountedAddresses_ids [] old]
              exact List.mem_map.mpr ⟨([] ++ [seg], id), hOldAddr, rfl⟩
            obtain ⟨y, hy, hyeq⟩ := List.mem_map.mp hidMem
            have hidOld : id ∈ oldIds := hyeq ▸ hOldSub y hy
            have hcont : oldIds.contains id = true := by simpa using hidOld
            have hp0 : p0 = [] := by
              rw [heqR] at hfl0
              have hlen := congrArg List.length hfl0
              simp only [List.length_append] at hlen
              exact List.eq_nil_of_length_eq_zero (by omega)
            subst heqR
            subst hp0
            rw [hpopEq]
            simp only [hcont, Bool.not_true, Bool.false_eq_true, ↓reduceIte, List.nil_append]
            rw [List.map_append]
            simpa [List.map_append] using hTail
          · rcases hmint with ⟨hfreeCons, hallocEq⟩ | ⟨hfreeNil, hfreeNil', hnextSucc, hserEq⟩
            · have hidNotOld : id ∉ oldIds := hDisj id (by simp [hfreeCons])
              have hcont : oldIds.contains id = false := by
                cases hc' : oldIds.contains id with
                | false => rfl
                | true => exact False.elim (hidNotOld (by simpa using hc'))
              have hp0 : p0 = [id] := by
                have hboth : [id] ++ afterId.freeList = p0 ++ afterId.freeList := by
                  simpa [hfreeCons] using hfl0
                exact (List.append_cancel_right hboth).symm
              subst hp0
              rw [hpopEq, hcont]
              simp only [Bool.not_false, ↓reduceIte, List.map_cons, List.map_append, List.cons_append]
              rw [hTail, hallocEq]
              simp [List.append_assoc]
            · have hidNotOld : id ∉ oldIds := by
                intro hmem
                have hlt := hOldBound id hmem
                omega
              have hcont : oldIds.contains id = false := by
                cases hc' : oldIds.contains id with
                | false => rfl
                | true => exact False.elim (hidNotOld (by simpa using hc'))
              have hp0 : p0 = [] := by
                rw [hfreeNil, hfreeNil'] at hfl0
                exact (List.append_eq_nil_iff.mp hfl0.symm).1
              have hp1 : p1 = [] := by
                rw [hfreeNil'] at hfl1
                exact (List.append_eq_nil_iff.mp hfl1.symm).1
              have hp2 : p2 = [] := by
                rw [hfreeNil'] at hfl1
                have haKids : afterKids.freeList = [] := (List.append_eq_nil_iff.mp hfl1.symm).2
                rw [haKids] at hfl2
                exact (List.append_eq_nil_iff.mp hfl2.symm).1
              subst hp0; subst hp1; subst hp2
              rw [hpopEq, hcont]
              simp only [Bool.not_false, ↓reduceIte, List.map_cons, List.map_append]
              rw [hTail, hnextSucc, hserEq]
              simp only [List.append_nil, List.map_nil, List.nil_append]
              have hcount : afterSibs.alloc.nextId - r.alloc.nextId =
                  (afterSibs.alloc.nextId - (r.alloc.nextId + 1)) + 1 := by omega
              rw [hcount, List.range'_succ]

private theorem ids_nodup_from_recycled_provenance
    (oldIds : List NodeId)
    (old result : List (Address × NodeId))
    (hAddress : (result.map Prod.fst).Nodup)
    (hOldIds : (old.map Prod.snd).Nodup)
    (hSource : ∀ x ∈ result, x ∈ old ∨ x.2 ∉ oldIds)
    (hFresh : ((result.filter (fun x => !oldIds.contains x.2)).map
      (fun x => x.2.serial)).Nodup) :
    (result.map Prod.snd).Nodup := by
  apply List.pairwise_map.mpr
  have hAddrPair : result.Pairwise (fun x y => x.1 ≠ y.1) :=
    List.pairwise_map.mp hAddress
  have hFreshPair : result.Pairwise (fun x y =>
      x.2 ∉ oldIds → y.2 ∉ oldIds → x.2.serial ≠ y.2.serial) := by
    have hf : (result.filter (fun x => !oldIds.contains x.2)).Pairwise
        (fun x y => x.2.serial ≠ y.2.serial) := List.pairwise_map.mp hFresh
    have hpf := List.pairwise_filter.mp hf
    exact hpf.imp (by
      intro x y hxy hx hy
      have hxb : (!oldIds.contains x.2) = true := by
        cases hc : oldIds.contains x.2 with
        | false => rfl
        | true => exact False.elim (hx (by simpa using hc))
      have hyb : (!oldIds.contains y.2) = true := by
        cases hc : oldIds.contains y.2 with
        | false => rfl
        | true => exact False.elim (hy (by simpa using hc))
      exact hxy hxb hyb)
  have hall := List.Pairwise.and_mem.mp (hAddrPair.and hFreshPair)
  apply hall.imp
  intro x y hxy hid
  rcases hxy with ⟨hx, hy, haddrNe, hfreshNe⟩
  have hSerial : x.2.serial = y.2.serial := congrArg NodeId.serial hid
  by_cases hIsFresh : x.2 ∉ oldIds
  · have hYFresh : y.2 ∉ oldIds := hid ▸ hIsFresh
    exact hfreshNe hIsFresh hYFresh hSerial
  · have hXOld : x ∈ old := by
      rcases hSource x hx with hOld | hNew
      · exact hOld
      · exact False.elim (hNew (Classical.not_not.mp hIsFresh))
    have hYOld : y ∈ old := by
      rcases hSource y hy with hOld | hNew
      · exact hOld
      · exact False.elim (hNew (hid ▸ Classical.not_not.mp hIsFresh))
    have hEqual := nodup_map_injective_on old Prod.snd hOldIds x y hXOld hYOld hid
    exact haddrNe (congrArg Prod.fst hEqual)

private theorem nodup_map_serial_of_nodup (xs : List NodeId) (h : xs.Nodup) :
    (xs.map NodeId.serial).Nodup := by
  apply List.pairwise_map.mpr
  refine h.imp ?_
  intro a b hne hser
  apply hne
  cases a
  cases b
  cases hser
  rfl

private theorem filter_length_add_not (xs : List α) (p : α → Bool) :
    (xs.filter p).length + (xs.filter (fun x => !p x)).length = xs.length := by
  induction xs with
  | nil => rfl
  | cons a rest ih =>
    cases hp : p a <;> simp [hp] <;> omega

private theorem filter_contains_cons_of_mem (a : NodeId) (rest ys : List NodeId)
    (haNotRest : a ∉ rest) (hys : ys.Nodup) (haYs : a ∈ ys) :
    (ys.filter (fun id => (a :: rest).contains id)).length =
      (ys.filter (fun id => rest.contains id)).length + 1 := by
  induction ys with
  | nil => simp at haYs
  | cons b tail ih =>
    rcases List.nodup_cons.mp hys with ⟨hbNotTail, hTailNodup⟩
    rcases List.mem_cons.mp haYs with rfl | haTail
    · have hNotRest : rest.contains a = false := by
        cases hc : rest.contains a with
        | false => rfl
        | true => exact False.elim (haNotRest (by simpa using hc))
      have hTailEq : tail.filter (fun id => (a :: rest).contains id) =
          tail.filter (fun id => rest.contains id) := by
        apply List.filter_congr
        intro y hy
        have hne : y ≠ a := fun heq => hbNotTail (heq ▸ hy)
        simp [hne]
      have hHead : (a :: rest).contains a = true := by simp
      rw [List.filter_cons, hHead, List.filter_cons, hNotRest]
      simp only [↓reduceIte, Bool.false_eq_true, List.length_cons, hTailEq]
    · have hne : b ≠ a := fun heq => hbNotTail (heq ▸ haTail)
      have hbEq : (a :: rest).contains b = rest.contains b := by
        simp [hne]
      rw [List.filter_cons, hbEq, List.filter_cons]
      cases hc : rest.contains b
      · simp only [Bool.false_eq_true, ↓reduceIte]
        exact ih hTailNodup haTail
      · simp only [↓reduceIte, List.length_cons]
        rw [ih hTailNodup haTail]

private theorem filter_const_false (xs : List α) : xs.filter (fun _ => false) = [] := by
  induction xs with
  | nil => rfl
  | cons _ _ ih => simp [ih]

private theorem filter_const_true (xs : List α) : xs.filter (fun _ => true) = xs := by
  induction xs with
  | nil => rfl
  | cons _ _ ih => simp [ih]

private theorem nodup_filter_contains_length_comm (xs ys : List NodeId)
    (hxs : xs.Nodup) (hys : ys.Nodup) :
    (xs.filter (fun id => ys.contains id)).length =
      (ys.filter (fun id => xs.contains id)).length := by
  induction xs with
  | nil => simp [filter_const_false]
  | cons a rest ih =>
    rcases List.nodup_cons.mp hxs with ⟨haNotRest, hRestNodup⟩
    by_cases ha : a ∈ ys
    · have hcont : ys.contains a = true := by simpa using ha
      rw [List.filter_cons, hcont]
      simp only [↓reduceIte, List.length_cons]
      rw [ih hRestNodup, filter_contains_cons_of_mem a rest ys haNotRest hys ha]
    · have hcont : ys.contains a = false := by
        cases hc : ys.contains a with
        | false => rfl
        | true => exact False.elim (ha (by simpa using hc))
      have hYsEq : ys.filter (fun id => (a :: rest).contains id) =
          ys.filter (fun id => rest.contains id) := by
        apply List.filter_congr
        intro y hy
        have hne : y ≠ a := fun heq => ha (heq ▸ hy)
        simp [hne]
      rw [List.filter_cons, hcont, hYsEq]
      simp only [Bool.false_eq_true, ↓reduceIte]
      exact ih hRestNodup

/-- Complete recycled reconciliation preserves every validity invariant AND exact
    `NodeId` conservation (`live + freeList = nextId ≤ capacity`). -/
theorem reconcileRecycled_valid (r : RecycledAllocation) (old : Mounted E F)
    (target : Target E F) (m : Mounted E F) (r' : RecycledAllocation)
    (hOld : ValidRecycledMounted r old) (hTarget : ValidTarget target)
    (h : reconcileRecycled r old target = .ok (m, r')) :
    ValidRecycledMounted r' m := by
  unfold reconcileRecycled at h
  cases hp : reconcileRecycledPass r old target with
  | error e => simp [hp] at h
  | ok pair =>
    obtain ⟨newM, afterPass⟩ := pair
    simp [hp] at h
    rcases h with ⟨rfl, rfl⟩
    rcases hOld with ⟨⟨hCap, hOldIds, hOldBound, _, _⟩, hFreeNodup, hFreeBound, hDisj, hConserv⟩
    obtain ⟨_, _, hNextMono, popped, hfl, _⟩ :=
      reconcileRecycledPass_allocation r old target newM afterPass hp
    have hAfterCap := reconcileRecycledPass_bounded r old target newM afterPass hCap hp
    have hErase := reconcileRecycledPass_target_erasure r old target newM afterPass hp
    have hShape := target_validity_transfers newM (hErase ▸ hTarget)
    have hOldIdsSub : ∀ x ∈ old.labels, x.1 ∈ old.labels.map (fun y => y.1) :=
      fun x hx => List.mem_map.mpr ⟨x, hx, rfl⟩
    have hOldIdsBound : ∀ id ∈ old.labels.map (fun y => y.1), id.serial < r.alloc.nextId := by
      intro id hid
      rcases List.mem_map.mp hid with ⟨y, hy, rfl⟩
      exact hOldBound y hy
    have hFreshSerials := reconcileRecycledPass_fresh_serials r.alloc.nextId
      (old.labels.map (fun y => y.1)) r old target newM afterPass popped
      (Nat.le_refl _) hOldIdsSub hOldIdsBound hDisj hfl hp
    have hPopNodup : popped.Nodup := (List.nodup_append.mp (hfl ▸ hFreeNodup)).1
    have hAfterFreeNodup : afterPass.freeList.Nodup :=
      (List.nodup_append.mp (hfl ▸ hFreeNodup)).2.1
    have hPopAfterDisj : ∀ a ∈ popped, a ∉ afterPass.freeList :=
      fun a ha hb => (List.nodup_append.mp (hfl ▸ hFreeNodup)).2.2 a ha a hb rfl
    have hFreshNodup :
        (((mountedAddresses [] newM).filter
            (fun x => !(old.labels.map (fun y => y.1)).contains x.2)).map
          (fun x => x.2.serial)).Nodup := by
      have hEq :
          ((mountedAddresses [] newM).filter
              (fun x => !(old.labels.map (fun y => y.1)).contains x.2)).map
            (fun x => x.2.serial) =
          ((newM.labels.map (fun x => x.1)).filter
              (fun id => !(old.labels.map (fun y => y.1)).contains id)).map NodeId.serial := by
        rw [← mountedAddresses_ids [] newM]
        simp [List.map_map, List.filter_map, Function.comp_def]
      rw [hEq, hFreshSerials]
      apply List.nodup_append.mpr
      refine ⟨nodup_map_serial_of_nodup popped hPopNodup, List.nodup_range', ?_⟩
      intro s hs1 s2 hs2 heq
      subst heq
      rcases List.mem_map.mp hs1 with ⟨id, hid, rfl⟩
      have hlt : id.serial < r.alloc.nextId := hFreeBound id (by rw [hfl]; exact List.mem_append_left _ hid)
      rcases List.mem_range'.mp hs2 with ⟨i, _, hi⟩
      omega
    have hAddress := mountedAddresses_nodup [] newM hShape.2
    have hOldAddrIds : ((mountedAddresses [] old).map Prod.snd).Nodup := by
      rw [mountedAddresses_ids]
      exact hOldIds
    have hSource : ∀ x ∈ mountedAddresses [] newM,
        x ∈ mountedAddresses [] old ∨ x.2 ∉ old.labels.map (fun y => y.1) := by
      intro x hx
      rcases reconcileRecycledPass_address_provenance [] r old target newM afterPass hp x hx with
        hOld | hFree | hFresh
      · exact Or.inl hOld
      · exact Or.inr (hDisj x.2 hFree)
      · right
        intro hmem
        have hlt := hOldIdsBound x.2 hmem
        omega
    have hNewIdsNodup : (newM.labels.map (fun x => x.1)).Nodup := by
      rw [← mountedAddresses_ids [] newM]
      exact ids_nodup_from_recycled_provenance (old.labels.map (fun y => y.1))
        (mountedAddresses [] old) (mountedAddresses [] newM) hAddress hOldAddrIds hSource hFreshNodup
    have hNewBound : ∀ x ∈ newM.labels, x.1.serial < afterPass.alloc.nextId := by
      intro x hx
      have hmemAddr : x.1 ∈ (mountedAddresses [] newM).map Prod.snd := by
        rw [mountedAddresses_ids]
        exact List.mem_map.mpr ⟨x, hx, rfl⟩
      rcases List.mem_map.mp hmemAddr with ⟨pair, hpair, hpairId⟩
      rcases reconcileRecycledPass_address_provenance [] r old target newM afterPass hp pair hpair with
        hOld | hFree | hFresh
      · have hOldMem : pair.2 ∈ old.labels.map (fun y => y.1) := by
          rw [← mountedAddresses_ids [] old]
          exact List.mem_map.mpr ⟨pair, hOld, rfl⟩
        have hlt := hOldIdsBound pair.2 hOldMem
        rw [hpairId] at hlt
        omega
      · have hlt := hFreeBound pair.2 hFree
        rw [hpairId] at hlt
        omega
      · rw [hpairId] at hFresh
        exact hFresh.2
    have hAfterFreeDisjNew : ∀ id ∈ afterPass.freeList, id ∉ newM.labels.map (fun x => x.1) := by
      intro id hidFree hidNew
      have hmemAddr : id ∈ (mountedAddresses [] newM).map Prod.snd := by
        rw [mountedAddresses_ids]
        exact hidNew
      rcases List.mem_map.mp hmemAddr with ⟨pair, hpair, hpairId⟩
      have hNotOld : id ∉ old.labels.map (fun y => y.1) :=
        hDisj id (by rw [hfl]; exact List.mem_append_right _ hidFree)
      have hInFresh : id.serial ∈
          ((newM.labels.map (fun x => x.1)).filter
            (fun x => !(old.labels.map (fun y => y.1)).contains x)).map NodeId.serial := by
        apply List.mem_map.mpr
        refine ⟨id, List.mem_filter.mpr ⟨hidNew, ?_⟩, rfl⟩
        cases hc : (old.labels.map (fun y => y.1)).contains id with
        | false => rfl
        | true => exact False.elim (hNotOld (by simpa using hc))
      rw [hFreshSerials] at hInFresh
      rcases List.mem_append.mp hInFresh with hInPop | hInRange
      · rcases List.mem_map.mp hInPop with ⟨pid, hpid, hserEq⟩
        have hidEq : pid = id := by cases pid; cases id; cases hserEq; rfl
        exact hPopAfterDisj pid hpid (hidEq ▸ hidFree)
      · have hlt : id.serial < r.alloc.nextId :=
          hFreeBound id (by rw [hfl]; exact List.mem_append_right _ hidFree)
        rcases List.mem_range'.mp hInRange with ⟨i, _, hi⟩
        omega
    have hUnmountedNodup : (unmountedIds old newM).Nodup :=
      List.Pairwise.filter _ hOldIds
    have hReclaimNodup : (afterPass.reclaim old newM).freeList.Nodup := by
      simp only [RecycledAllocation.reclaim]
      apply List.nodup_append.mpr
      refine ⟨hUnmountedNodup, hAfterFreeNodup, ?_⟩
      intro a ha b hb heq
      subst heq
      have haOld : a ∈ old.labels.map (fun x => x.1) := (List.mem_filter.mp ha).1
      exact hDisj a (by rw [hfl]; exact List.mem_append_right _ hb) haOld
    have hReclaimBound : ∀ id ∈ (afterPass.reclaim old newM).freeList,
        id.serial < (afterPass.reclaim old newM).alloc.nextId := by
      intro id hid
      simp only [RecycledAllocation.reclaim, List.mem_append] at hid ⊢
      rcases hid with hUnm | hRem
      · have hOldMem : id ∈ old.labels.map (fun x => x.1) := (List.mem_filter.mp hUnm).1
        have hlt := hOldIdsBound id hOldMem
        omega
      · have hlt := hFreeBound id (by rw [hfl]; exact List.mem_append_right _ hRem)
        omega
    have hReclaimDisj : ∀ id ∈ (afterPass.reclaim old newM).freeList,
        id ∉ newM.labels.map (fun x => x.1) := by
      intro id hid
      simp only [RecycledAllocation.reclaim, List.mem_append] at hid
      rcases hid with hUnm | hRem
      · have hnot := (List.mem_filter.mp hUnm).2
        intro hmem
        have hcont : (newM.labels.map (fun x => x.1)).contains id = true := by simpa using hmem
        rw [hcont] at hnot
        cases hnot
      · exact hAfterFreeDisjNew id hRem
    have hReclaimConserv :
        newM.labels.length + (afterPass.reclaim old newM).freeList.length =
          (afterPass.reclaim old newM).alloc.nextId := by
      simp only [RecycledAllocation.reclaim, List.length_append]
      let oldIdsList := old.labels.map (fun x => x.1)
      let newIdsList := newM.labels.map (fun x => x.1)
      have hNewSplit := filter_length_add_not newIdsList (fun id => oldIdsList.contains id)
      have hOldSplit := filter_length_add_not oldIdsList (fun id => newIdsList.contains id)
      have hComm := nodup_filter_contains_length_comm oldIdsList newIdsList hOldIds hNewIdsNodup
      have hFreshLen : (newIdsList.filter (fun id => !oldIdsList.contains id)).length =
          popped.length + (afterPass.alloc.nextId - r.alloc.nextId) := by
        have hml := congrArg List.length hFreshSerials
        simpa [newIdsList, oldIdsList] using hml
      have hFlLen : r.freeList.length = popped.length + afterPass.freeList.length := by
        have hml := congrArg List.length hfl
        simpa using hml
      have hNewLen : newIdsList.length = newM.labels.length := List.length_map _
      have hOldLen : oldIdsList.length = old.labels.length := List.length_map _
      have hUnmLen : (unmountedIds old newM).length =
          (oldIdsList.filter (fun id => !newIdsList.contains id)).length := rfl
      omega
    exact ⟨⟨hAfterCap, hNewIdsNodup, hNewBound, hShape.1, hShape.2⟩,
      hReclaimNodup, hReclaimBound, hReclaimDisj, hReclaimConserv⟩

theorem reconcileRecycledPass_success_if_available (target : Target E F) :
    ∀ (r : RecycledAllocation) (old : Mounted E F),
      target.labels.length ≤ r.available →
      ∃ m r', reconcileRecycledPass r old target = .ok (m, r') ∧
        r.available ≤ r'.available + target.labels.length := by
  induction target with
  | nil =>
    intro r old _
    exact ⟨.nil, r, rfl, by simp [Forest.labels]⟩
  | node label kids sibs ihKids ihSibs =>
    intro r old hBudget
    obtain ⟨seg, node⟩ := label
    have hCount : 1 + kids.labels.length + sibs.labels.length ≤ r.available := by
      simp [Forest.labels, List.length_append] at hBudget
      omega
    obtain ⟨id, oldKids, afterId, hc, hStep⟩ :=
      chooseNodeRecycled_success r old seg node (by omega)
    obtain ⟨newKids, afterKids, hk, hKidBound⟩ :=
      ihKids afterId oldKids (by omega)
    obtain ⟨newSibs, afterSibs, hs, hSibBound⟩ :=
      ihSibs afterKids old (by omega)
    refine ⟨.node (id, seg, node) newKids newSibs, afterSibs, ?_, ?_⟩
    · simp [reconcileRecycledPass, hc, hk, hs]
    · simp only [Forest.labels, List.length_cons, List.length_append]
      omega

/-- Any single transition succeeds whenever live + target nodes fit in `capacity`,
    regardless of how many cumulative mounts have occurred previously. -/
theorem reconcileRecycled_success_if_budget (r : RecycledAllocation) (old : Mounted E F)
    (target : Target E F)
    (hOld : ValidRecycledMounted r old) (hTarget : ValidTarget target)
    (hBudget : old.labels.length + target.labels.length ≤ r.alloc.capacity) :
    ∃ m r', reconcileRecycled r old target = .ok (m, r') ∧ ValidRecycledMounted r' m := by
  have hAvail : target.labels.length ≤ r.available := by
    rcases hOld with ⟨⟨hCap, _, _, _, _⟩, _, _, _, hConserv⟩
    unfold RecycledAllocation.available
    omega
  obtain ⟨m, afterPass, hp, _⟩ := reconcileRecycledPass_success_if_available target r old hAvail
  refine ⟨m, afterPass.reclaim old m, by simp [reconcileRecycled, hp], ?_⟩
  exact reconcileRecycled_valid r old target m (afterPass.reclaim old m) hOld hTarget
    (by simp [reconcileRecycled, hp])

/-- Mounting `target` from `.nil` then unmounting back to `.nil` succeeds whenever
    `target.labels.length ≤ r.alloc.capacity`, reclaims all IDs, and never grows
    `nextId` beyond `max r.alloc.nextId target.labels.length`. -/
theorem reconcileRecycled_toggle_cycle (r : RecycledAllocation) (target : Target E F)
    (hEmpty : ValidRecycledMounted r (.nil : Mounted E F)) (hTarget : ValidTarget target)
    (hBudget : target.labels.length ≤ r.alloc.capacity) :
    ∃ m r1 r2,
      reconcileRecycled r (.nil : Mounted E F) target = .ok (m, r1) ∧
      reconcileRecycled r1 m (.nil : Target E F) = .ok (.nil, r2) ∧
      ValidRecycledMounted r2 (.nil : Mounted E F) ∧
      r2.alloc.capacity = r.alloc.capacity ∧
      r2.alloc.nextId ≤ max r.alloc.nextId target.labels.length ∧
      r2.freeList.length ≤ max r.alloc.nextId target.labels.length := by
  obtain ⟨m, r1, hMount, hValid1⟩ :=
    reconcileRecycled_success_if_budget r .nil target hEmpty hTarget
      (by simpa [Forest.labels] using hBudget)
  have hEmptyTarget : ValidTarget (.nil : Target E F) := by
    simp [ValidTarget, legalTargetChildren, uniqueTargetSegments]
  have hCap1 : r1.alloc.capacity = r.alloc.capacity := by
    unfold reconcileRecycled at hMount
    cases hp : reconcileRecycledPass r .nil target with
    | error e => simp [hp] at hMount
    | ok pair =>
      simp [hp] at hMount
      rcases hMount with ⟨rfl, rfl⟩
      exact (reconcileRecycledPass_allocation r .nil target pair.1 pair.2 hp).2.1
  have hUnmount : reconcileRecycled r1 m (.nil : Target E F) = .ok (.nil, r1.reclaim m .nil) := by
    simp [reconcileRecycled, reconcileRecycledPass]
  have hValid2 := reconcileRecycled_valid r1 m .nil .nil (r1.reclaim m .nil) hValid1 hEmptyTarget hUnmount
  have hNextBound : r1.alloc.nextId ≤ max r.alloc.nextId target.labels.length := by
    unfold reconcileRecycled at hMount
    cases hp : reconcileRecycledPass r .nil target with
    | error e => simp [hp] at hMount
    | ok pair =>
      obtain ⟨newM, afterPass⟩ := pair
      simp [hp] at hMount
      rcases hMount with ⟨rfl, rfl⟩
      obtain ⟨_, _, _, popped, hfl, hne⟩ :=
        reconcileRecycledPass_allocation r .nil target newM afterPass hp
      have hErase := reconcileRecycledPass_target_erasure r .nil target newM afterPass hp
      have hMLen : newM.labels.length = target.labels.length := by
        rw [← hErase]
        simp [mountedTarget, Forest.labels_map]
      have hFresh := reconcileRecycledPass_fresh_serials r.alloc.nextId [] r .nil target newM afterPass popped
        (Nat.le_refl _) (by simp [Forest.labels]) (by simp) (by simp) hfl hp
      have hFreshLen : newM.labels.length = popped.length + (afterPass.alloc.nextId - r.alloc.nextId) := by
        have hml := congrArg List.length hFresh
        simpa [filter_const_true] using hml
      have hEmptyConserv : r.freeList.length = r.alloc.nextId := by
        rcases hEmpty with ⟨_, _, _, _, hC⟩
        simpa [Forest.labels] using hC
      have hFlLen : r.freeList.length = popped.length + afterPass.freeList.length := by
        have hml := congrArg List.length hfl
        simpa using hml
      by_cases hRest : afterPass.freeList = []
      · simp [hRest] at hFlLen
        simp [RecycledAllocation.reclaim]
        omega
      · have hEqNext := hne hRest
        simp [RecycledAllocation.reclaim, hEqNext]
        omega
  have hConserv2 : (r1.reclaim m .nil).freeList.length = (r1.reclaim m .nil).alloc.nextId := by
    rcases hValid2 with ⟨_, _, _, _, hC⟩
    simpa [Forest.labels] using hC
  exact ⟨m, r1, r1.reclaim m .nil, hMount, hUnmount, hValid2, hCap1, hNextBound,
    by rw [hConserv2]; exact hNextBound⟩

/-- Run `n` consecutive mount/unmount toggle cycles of `target`. -/
def runRecycledToggleCycles (n : Nat) (r : RecycledAllocation) (target : Target E F) :
    Except HostErr RecycledAllocation :=
  match n with
  | 0 => .ok r
  | k + 1 =>
    match reconcileRecycled r (.nil : Mounted E F) target with
    | .error e => .error e
    | .ok (m, r1) =>
      match reconcileRecycled r1 m (.nil : Target E F) with
      | .error e => .error e
      | .ok (_, r2) => runRecycledToggleCycles k r2 target

/-- Unbounded mount/unmount toggle cycles (including `n > 2 * capacity`) ALWAYS succeed
    without `allocationExhausted`, with `nextId` and `freeList` bounded by `target.labels.length`. -/
theorem reconcileRecycled_unbounded_cycles (n : Nat) (epoch : Lakeport.Epoch)
    (capacity : Nat) (target : Target E F)
    (hTarget : ValidTarget target) (hBudget : target.labels.length ≤ capacity) :
    ∃ r', runRecycledToggleCycles n (RecycledAllocation.init epoch capacity) target = .ok r' ∧
      ValidRecycledMounted r' (.nil : Mounted E F) ∧
      r'.alloc.nextId ≤ target.labels.length ∧
      r'.freeList.length ≤ target.labels.length := by
  suffices hgen : ∀ (k : Nat) (r : RecycledAllocation),
      ValidRecycledMounted r (.nil : Mounted E F) →
      r.alloc.capacity = capacity →
      r.alloc.nextId ≤ target.labels.length →
      ∃ r', runRecycledToggleCycles k r target = .ok r' ∧
        ValidRecycledMounted r' (.nil : Mounted E F) ∧
        r'.alloc.nextId ≤ target.labels.length ∧
        r'.freeList.length ≤ target.labels.length by
    exact hgen n (RecycledAllocation.init epoch capacity)
      (validRecycledMounted_init epoch capacity) rfl (Nat.zero_le _)
  intro k
  induction k with
  | zero =>
    intro r hValid _ hNext
    have hFl : r.freeList.length = r.alloc.nextId := by
      rcases hValid with ⟨_, _, _, _, hC⟩
      simpa [Forest.labels] using hC
    exact ⟨r, rfl, hValid, hNext, by omega⟩
  | succ k ih =>
    intro r hValid hCap hNext
    obtain ⟨m, r1, r2, hMount, hUnmount, hValid2, hCap2, hNext2, _⟩ :=
      reconcileRecycled_toggle_cycle r target hValid hTarget (hCap ▸ hBudget)
    have hNext2' : r2.alloc.nextId ≤ target.labels.length := by omega
    obtain ⟨r', hRest, hValid', hNext', hFl'⟩ := ih r2 hValid2 (hCap2.trans hCap) hNext2'
    exact ⟨r', by simp [runRecycledToggleCycles, hMount, hUnmount, hRest], hValid', hNext', hFl'⟩

/-- Kernel-checked recycled mounted forest carrying its validity & conservation proof. -/
structure CheckedRecycledMounted (E F : Type) where
  allocation : RecycledAllocation
  forest : Mounted E F
  valid : ValidRecycledMounted allocation forest

def reconcileRecycledChecked (old : CheckedRecycledMounted E F) (target : Target E F)
    (hTarget : ValidTarget target) : Except HostErr (CheckedRecycledMounted E F) :=
  match h : reconcileRecycled old.allocation old.forest target with
  | .error e => .error e
  | .ok (m, next) => .ok ⟨next, m,
      reconcileRecycled_valid old.allocation old.forest target m next old.valid hTarget h⟩

def reconcileRecycledCheckedView (old : CheckedRecycledMounted E F)
    (view : ViewApi.CheckedView E F) : Except HostErr (CheckedRecycledMounted E F) :=
  reconcileRecycledChecked old (lowerChecked view) (lowerChecked_valid view)

end Lakeport.Host.Renderer
