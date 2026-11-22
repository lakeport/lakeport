import LakeportHost.Renderer.Bridge
import LakeportHost.Renderer.Diff
import LakeportHost.Renderer.Text

namespace Lakeport.Host.Renderer

structure KindPathFact where
  address : Address
  id : NodeId
  parent : Option NodeId
  kind : Host.Kind
  deriving Repr, DecidableEq

def SameMountedShape (f : (NodeId × Segment × TargetNode E F) →
    (NodeId × Segment × TargetNode E F)) : Prop :=
  ∀ label, (f label).1 = label.1 ∧
    (f label).2.1 = label.2.1 ∧
    (f label).2.2.kind = label.2.2.kind

theorem observedNode_sameShape (records : List TextRecord) :
    SameMountedShape (observedNode (E := E) (F := F) records) := by
  intro label
  obtain ⟨id, seg, node⟩ := label
  cases node <;> simp [observedNode, TargetNode.mapInputValue, TargetNode.kind]
  rename_i p
  cases p.content <;> rfl

theorem effectiveNode_sameShape (records : List TextRecord) :
    SameMountedShape (effectiveNode (E := E) (F := F) records) := by
  intro label
  obtain ⟨id, seg, node⟩ := label
  cases node <;> simp [effectiveNode, TargetNode.mapInputValue, TargetNode.kind]
  rename_i p
  cases p.content <;> rfl

def mountedFacts (base : Address) (parent : Option NodeId) :
    Mounted E F → List KindPathFact
  | .nil => []
  | .node (id, seg, node) kids sibs =>
      ⟨base ++ [seg], id, parent, node.kind⟩ ::
        (mountedFacts (base ++ [seg]) (some id) kids ++
          mountedFacts base parent sibs)

theorem mountedFacts_map (f : (NodeId × Segment × TargetNode E F) →
    (NodeId × Segment × TargetNode E F)) (hShape : SameMountedShape f)
    (base : Address) (parent : Option NodeId) (m : Mounted E F) :
    mountedFacts base parent (m.map f) = mountedFacts base parent m := by
  induction m generalizing base parent with
  | nil => rfl
  | node label kids sibs ihKids ihSibs =>
    obtain ⟨id, seg, node⟩ := label
    have ⟨hId, hSeg, hKind⟩ := hShape (id, seg, node)
    simp only [Forest.map, mountedFacts]
    rw [hId, hSeg, hKind, ihKids, ihSibs]

theorem siblingSegments_map_sameShape (f : (NodeId × Segment × TargetNode E F) →
    (NodeId × Segment × TargetNode E F)) (hShape : SameMountedShape f)
    (m : Mounted E F) :
    siblingSegments (m.map f) = siblingSegments m := by
  simp only [siblingSegments, Forest.siblings_map, List.map_map]
  apply List.map_congr_left
  intro label _
  exact (hShape label).2.1

theorem legalMountedChildren_map_sameShape (f : (NodeId × Segment × TargetNode E F) →
    (NodeId × Segment × TargetNode E F)) (hShape : SameMountedShape f)
    (m : Mounted E F) (hLegal : legalMountedChildren m) :
    legalMountedChildren (m.map f) := by
  induction m with
  | nil => trivial
  | node label kids sibs ihKids ihSibs =>
    rcases hLegal with ⟨hLeaf, hKids, hSibs⟩
    change ((f label).2.2.props.allowsChildren ≠ true → kids.map f = .nil) ∧
      legalMountedChildren (kids.map f) ∧ legalMountedChildren (sibs.map f)
    refine ⟨?_, ihKids hKids, ihSibs hSibs⟩
    intro hNotGroup
    have hOldNot : label.2.2.props.allowsChildren ≠ true := by
      rw [← TargetNode.same_kind_allowsChildren _ _ (hShape label).2.2]
      exact hNotGroup
    simp [hLeaf hOldNot]

theorem uniqueMountedSegments_map_sameShape (f : (NodeId × Segment × TargetNode E F) →
    (NodeId × Segment × TargetNode E F)) (hShape : SameMountedShape f)
    (m : Mounted E F) (hUnique : uniqueMountedSegments m) :
    uniqueMountedSegments (m.map f) := by
  induction m with
  | nil => trivial
  | node label kids sibs ihKids ihSibs =>
    rcases hUnique with ⟨hHere, hKids, hSibs⟩
    change (siblingSegments ((Forest.node label kids sibs).map f)).Nodup ∧
      uniqueMountedSegments (kids.map f) ∧ uniqueMountedSegments (sibs.map f)
    rw [siblingSegments_map_sameShape f hShape]
    exact ⟨hHere, ihKids hKids, ihSibs hSibs⟩

theorem ValidMounted_map_sameShape (f : (NodeId × Segment × TargetNode E F) →
    (NodeId × Segment × TargetNode E F)) (hShape : SameMountedShape f)
    (a : Allocation) (m : Mounted E F) (hValid : ValidMounted a m) :
    ValidMounted a (m.map f) := by
  rcases hValid with ⟨hCapacity, hIds, hBounds, hLegal, hUnique⟩
  have hIdEq : ((m.map f).labels.map (fun x => x.1)) =
      m.labels.map (fun x => x.1) := by
    simp only [Forest.labels_map, List.map_map]
    apply List.map_congr_left
    intro label _
    exact (hShape label).1
  refine ⟨hCapacity, ?_, ?_,
    legalMountedChildren_map_sameShape f hShape m hLegal,
    uniqueMountedSegments_map_sameShape f hShape m hUnique⟩
  · rw [hIdEq]
    exact hIds
  · intro x hx
    have hIdMem : x.1 ∈ m.labels.map (fun y => y.1) := by
      rw [← hIdEq]
      exact List.mem_map.mpr ⟨x, hx, rfl⟩
    obtain ⟨oldLabel, hOldLabel, hEq⟩ := List.mem_map.mp hIdMem
    have hBound := hBounds oldLabel hOldLabel
    rw [hEq] at hBound
    exact hBound

def matchedFacts (base : Address) (parent : Option NodeId)
    (old : Mounted E F) : Target E F → List KindPathFact
  | .nil => []
  | .node (seg, node) kids sibs =>
      match findMatch? old seg node with
      | some (label, oldKids) =>
          ⟨base ++ [seg], label.1, parent, node.kind⟩ ::
            (matchedFacts (base ++ [seg]) (some label.1) oldKids kids ++
              matchedFacts base parent old sibs)
      | none => matchedFacts base parent old sibs

theorem mountedFacts_addresses (base : Address) (parent : Option NodeId)
    (m : Mounted E F) :
    (mountedFacts base parent m).map (fun f => (f.address, f.id)) =
      mountedAddresses base m := by
  induction m generalizing base parent with
  | nil => rfl
  | node label kids sibs ihKids ihSibs =>
    obtain ⟨id, seg, node⟩ := label
    simp [mountedFacts, mountedAddresses, List.map_append, ihKids, ihSibs]

theorem mountedFacts_ids (base : Address) (parent : Option NodeId)
    (m : Mounted E F) :
    (mountedFacts base parent m).map KindPathFact.id =
      m.labels.map (fun x => x.1) := by
  have h := congrArg (List.map Prod.snd) (mountedFacts_addresses base parent m)
  simpa [List.map_map, Function.comp_def, mountedAddresses_ids] using h

theorem mountedFacts_root_or_edge (base : Address) (parent : Option NodeId)
    (m : Mounted E F) (fact : KindPathFact)
    (h : fact ∈ mountedFacts base parent m) :
    (fact.parent = parent ∧ fact.id ∈ (eraseMounted m).rootIds) ∨
      ∃ p, fact.parent = some p ∧
        HostForest.DirectEdge (eraseMounted m) p fact.id := by
  induction m generalizing base parent with
  | nil => simp [mountedFacts] at h
  | node label kids sibs ihKids ihSibs =>
    obtain ⟨id, seg, node⟩ := label
    simp only [mountedFacts, List.mem_cons, List.mem_append] at h
    rcases h with hh | hk | hs
    · cases hh
      exact Or.inl ⟨rfl, by simp [eraseMounted, Forest.map, HostForest.rootIds]⟩
    · rcases ihKids (base ++ [seg]) (some id) hk with
        ⟨hParent, hRoot⟩ | ⟨p, hParent, hEdge⟩
      · right
        exact ⟨id, hParent, by
          change (id = id ∧ fact.id ∈ (eraseMounted kids).rootIds) ∨
            HostForest.DirectEdge (eraseMounted kids) id fact.id ∨
            HostForest.DirectEdge (eraseMounted sibs) id fact.id
          exact Or.inl ⟨rfl, hRoot⟩⟩
      · right
        exact ⟨p, hParent, by
          change (id = p ∧ fact.id ∈ (eraseMounted kids).rootIds) ∨
            HostForest.DirectEdge (eraseMounted kids) p fact.id ∨
            HostForest.DirectEdge (eraseMounted sibs) p fact.id
          exact Or.inr (Or.inl hEdge)⟩
    · rcases ihSibs base parent hs with
        ⟨hParent, hRoot⟩ | ⟨p, hParent, hEdge⟩
      · left
        exact ⟨hParent, by
          change fact.id ∈ id :: (eraseMounted sibs).rootIds
          exact List.mem_cons_of_mem _ hRoot⟩
      · right
        exact ⟨p, hParent, by
          change (id = p ∧ fact.id ∈ (eraseMounted kids).rootIds) ∨
            HostForest.DirectEdge (eraseMounted kids) p fact.id ∨
            HostForest.DirectEdge (eraseMounted sibs) p fact.id
          exact Or.inr (Or.inr hEdge)⟩

def hostPropsKind : Host.Props → Host.Kind
  | .text _ => .text
  | .element p => .element (Host.elementCategory p.content)

theorem hostPropsKind_target (node : TargetNode E F) :
    hostPropsKind node.props = node.kind := by
  cases node <;> try rfl
  rename_i p
  cases hc : p.content <;> simp [hostPropsKind, TargetNode.props, TargetNode.kind,
    ViewApi.ElementProps.map, ViewApi.ElementContent.map, hc, Host.elementCategory, ViewApi.ElementContent.mountKey]

theorem mountedFacts_props (base : Address) (parent : Option NodeId)
    (m : Mounted E F) (fact : KindPathFact)
    (h : fact ∈ mountedFacts base parent m) :
    ∃ props, (fact.id, props) ∈ (eraseMounted m).labels ∧
      hostPropsKind props = fact.kind := by
  induction m generalizing base parent with
  | nil => simp [mountedFacts] at h
  | node label kids sibs ihKids ihSibs =>
    obtain ⟨id, seg, node⟩ := label
    simp only [mountedFacts, List.mem_cons, List.mem_append] at h
    rcases h with hh | hk | hs
    · cases hh
      exact ⟨node.props, by simp [eraseMounted, Forest.map, Forest.labels],
        hostPropsKind_target node⟩
    · obtain ⟨props, hp, hKind⟩ := ihKids (base ++ [seg]) (some id) hk
      exact ⟨props, by
        change (fact.id, props) ∈ (id, node.props) ::
          ((eraseMounted kids).labels ++ (eraseMounted sibs).labels)
        exact List.mem_cons_of_mem _ (List.mem_append.mpr (Or.inl hp)), hKind⟩
    · obtain ⟨props, hp, hKind⟩ := ihSibs base parent hs
      exact ⟨props, by
        change (fact.id, props) ∈ (id, node.props) ::
          ((eraseMounted kids).labels ++ (eraseMounted sibs).labels)
        exact List.mem_cons_of_mem _ (List.mem_append.mpr (Or.inr hp)), hKind⟩

theorem mountedFact_host_observations (a : Allocation) (m : Mounted E F)
    (hValid : ValidMounted a m) (fact : KindPathFact)
    (hFact : fact ∈ mountedFacts [] none m) :
    (hostState a m).forest.parentOf fact.id = some fact.parent ∧
      (hostState a m).forest.kindOf fact.id = some fact.kind := by
  have hHostValid := hostState_valid a m hValid
  have hNodup := hHostValid.2.1
  constructor
  · rcases mountedFacts_root_or_edge [] none m fact hFact with
      ⟨hParent, hRoot⟩ | ⟨p, hParent, hEdge⟩
    · rw [hParent]
      exact HostForest.parentOf_root (eraseMounted m) fact.id hNodup hRoot
    · rw [hParent]
      exact HostForest.parentOf_directEdge (eraseMounted m) p fact.id hNodup hEdge
  · obtain ⟨props, hp, hKind⟩ := mountedFacts_props [] none m fact hFact
    have hProps := HostForest.propsOf_of_mem (eraseMounted m) fact.id props hNodup hp
    simp only [hostState, HostForest.kindOf, hProps, Option.map_some]
    exact congrArg some hKind

theorem hostState_map_ids_sameShape (f : (NodeId × Segment × TargetNode E F) →
    (NodeId × Segment × TargetNode E F)) (hShape : SameMountedShape f)
    (a : Allocation) (m : Mounted E F) :
    (hostState a (m.map f)).forest.ids = (hostState a m).forest.ids := by
  rw [hostState_ids, hostState_ids]
  simp only [Forest.labels_map, List.map_map]
  apply List.map_congr_left
  intro label _
  exact (hShape label).1

theorem hostState_map_contains_sameShape (f : (NodeId × Segment × TargetNode E F) →
    (NodeId × Segment × TargetNode E F)) (hShape : SameMountedShape f)
    (a : Allocation) (m : Mounted E F) (id : NodeId) :
    (hostState a (m.map f)).forest.contains id =
      (hostState a m).forest.contains id := by
  simp [HostForest.contains, hostState_map_ids_sameShape f hShape a m]

theorem hostState_map_observations_sameShape
    (f : (NodeId × Segment × TargetNode E F) →
      (NodeId × Segment × TargetNode E F)) (hShape : SameMountedShape f)
    (a : Allocation) (m : Mounted E F) (hValid : ValidMounted a m)
    (id : NodeId) (hContains : (hostState a m).forest.contains id = true) :
    (hostState a (m.map f)).forest.parentOf id =
        (hostState a m).forest.parentOf id ∧
      (hostState a (m.map f)).forest.kindOf id =
        (hostState a m).forest.kindOf id := by
  have hId : id ∈ (mountedFacts [] none m).map KindPathFact.id := by
    rw [mountedFacts_ids]
    simpa [HostForest.contains, hostState_ids] using hContains
  obtain ⟨fact, hFact, hFactId⟩ := List.mem_map.mp hId
  have hMappedFact : fact ∈ mountedFacts [] none (m.map f) := by
    rw [mountedFacts_map f hShape]
    exact hFact
  have hMappedValid := ValidMounted_map_sameShape f hShape a m hValid
  have hOriginalObs := mountedFact_host_observations a m hValid fact hFact
  have hMappedObs := mountedFact_host_observations a (m.map f) hMappedValid fact hMappedFact
  rw [hFactId] at hOriginalObs hMappedObs
  exact ⟨hMappedObs.1.trans hOriginalObs.1.symm,
    hMappedObs.2.trans hOriginalObs.2.symm⟩

theorem mountedFacts_findSibling (base : Address) (parent : Option NodeId)
    (old : Mounted E F) (p : (NodeId × Segment × TargetNode E F) → Bool)
    (label : NodeId × Segment × TargetNode E F) (kids : Mounted E F)
    (h : old.findSibling? p = some (label, kids)) :
    ⟨base ++ [label.2.1], label.1, parent, label.2.2.kind⟩ ∈
        mountedFacts base parent old ∧
      ∀ fact ∈ mountedFacts (base ++ [label.2.1]) (some label.1) kids,
        fact ∈ mountedFacts base parent old := by
  induction old with
  | nil => simp [Forest.findSibling?] at h
  | node head hk rest _ ih =>
    simp only [Forest.findSibling?] at h
    split at h
    · cases h
      constructor
      · simp [mountedFacts]
      · intro fact hf
        simp only [mountedFacts, List.mem_cons, List.mem_append]
        exact Or.inr (Or.inl hf)
    · rcases ih h with ⟨hHead, hKids⟩
      constructor
      · simp only [mountedFacts, List.mem_cons, List.mem_append]
        exact Or.inr (Or.inr hHead)
      · intro fact hf
        simp only [mountedFacts, List.mem_cons, List.mem_append]
        exact Or.inr (Or.inr (hKids fact hf))

theorem matchedFacts_subset_old (base : Address) (parent : Option NodeId)
    (old : Mounted E F) (target : Target E F) :
    ∀ fact ∈ matchedFacts base parent old target,
      fact ∈ mountedFacts base parent old := by
  induction target generalizing base parent old with
  | nil => simp [matchedFacts]
  | node label kids sibs ihKids ihSibs =>
    obtain ⟨seg, node⟩ := label
    cases hf : findMatch? old seg node with
    | none =>
      simp only [matchedFacts, hf]
      exact ihSibs base parent old
    | some pair =>
      obtain ⟨oldLabel, oldKids⟩ := pair
      have hFind : old.findSibling?
          (fun x => x.2.1 == seg && x.2.2.kind == node.kind) =
            some (oldLabel, oldKids) := hf
      have hPred := (Forest.findSibling?_sound _ _ _ _ hFind).2.1
      have hSeg : oldLabel.2.1 = seg := by
        simp only [Bool.and_eq_true, beq_iff_eq] at hPred
        exact hPred.1
      have hKind : oldLabel.2.2.kind = node.kind := by
        simp only [Bool.and_eq_true, beq_iff_eq] at hPred
        exact hPred.2
      have hFound := mountedFacts_findSibling base parent old _ oldLabel oldKids hFind
      rw [hSeg, hKind] at hFound
      intro fact hFact
      simp only [matchedFacts, hf, List.mem_cons, List.mem_append] at hFact
      rcases hFact with hHead | hKids | hSibs
      · cases hHead
        exact hFound.1
      · exact hFound.2 fact (ihKids (base ++ [seg]) (some oldLabel.1) oldKids fact hKids)
      · exact ihSibs base parent old fact hSibs

def keptFacts (cutoff : Nat) (base : Address) (parent : Option NodeId)
    (m : Mounted E F) : List KindPathFact :=
  (mountedFacts base parent m).filter (fun fact => decide (fact.id.serial < cutoff))

theorem keptFacts_node (cutoff : Nat) (base : Address) (parent : Option NodeId)
    (id : NodeId) (seg : Segment) (node : TargetNode E F)
    (kids sibs : Mounted E F) :
    keptFacts cutoff base parent (.node (id, seg, node) kids sibs) =
      (if id.serial < cutoff then [⟨base ++ [seg], id, parent, node.kind⟩] else []) ++
        keptFacts cutoff (base ++ [seg]) (some id) kids ++
          keptFacts cutoff base parent sibs := by
  by_cases h : id.serial < cutoff <;>
    simp [keptFacts, mountedFacts, List.filter_append, h]

theorem reconcile_keptFacts_nil (cutoff : Nat) (base : Address)
    (parent : Option NodeId) (a : Allocation) (target : Target E F)
    (m : Mounted E F) (a' : Allocation)
    (hcut : cutoff ≤ a.nextId)
    (h : reconcile a .nil target = .ok (m, a')) :
    keptFacts cutoff base parent m = [] := by
  unfold keptFacts
  apply List.filter_eq_nil_iff.mpr
  intro fact hf
  have hId : fact.id ∈ m.labels.map (fun x => x.1) := by
    rw [← mountedFacts_ids base parent m]
    exact List.mem_map.mpr ⟨fact, hf, rfl⟩
  obtain ⟨label, hLabel, hEq⟩ := List.mem_map.mp hId
  rcases reconcile_id_provenance a .nil target m a' h label hLabel with
    hOld | hFresh
  · simp [Forest.labels] at hOld
  · have hSerial : cutoff ≤ fact.id.serial := by
      rw [← hEq]
      omega
    simp [show ¬fact.id.serial < cutoff by omega]

theorem reconcile_keptFacts (cutoff : Nat) (base : Address)
    (parent : Option NodeId) (a : Allocation) (old : Mounted E F)
    (target : Target E F) (m : Mounted E F) (a' : Allocation)
    (hcut : cutoff ≤ a.nextId)
    (hOld : ∀ x ∈ old.labels, x.1.serial < cutoff)
    (h : reconcile a old target = .ok (m, a')) :
    keptFacts cutoff base parent m = matchedFacts base parent old target := by
  induction target generalizing base parent a old m a' with
  | nil =>
    simp [reconcile] at h
    rcases h with ⟨rfl, rfl⟩
    simp [keptFacts, mountedFacts, matchedFacts]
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
          have hSibs := ihSibs base parent afterKids old newSibs afterSibs
            (by omega) hOld hs
          rw [keptFacts_node]
          cases hf : findMatch? old seg node with
          | some pair =>
            obtain ⟨oldLabel, foundKids⟩ := pair
            have hChoose := chooseNode_reuses a old seg node oldLabel foundKids hf
            rw [hChoose] at hc
            cases hc
            have hHeadMem := (Forest.findSibling?_sound _ _ _ _ hf).1
            have hHeadBound := hOld oldLabel hHeadMem
            have hKids := ihKids (base ++ [seg]) (some oldLabel.1) a oldKids
              newKids afterKids hcut hOldKids hk
            simp [matchedFacts, hf, hHeadBound, hKids, hSibs]
          | none =>
            have hFresh := chooseNode_fresh a old seg node id oldKids afterId hf hc
            rcases hFresh with ⟨hSerial, hNil, hNext⟩
            subst oldKids
            have hEmpty := reconcile_keptFacts_nil cutoff (base ++ [seg])
              (some id) afterId kids newKids afterKids (by omega) hk
            simp [matchedFacts, hf, hSerial, show ¬a.nextId < cutoff by omega,
              hEmpty, hSibs]

theorem matchedFacts_addresses (base : Address) (parent : Option NodeId)
    (old : Mounted E F) (target : Target E F) :
    (matchedFacts base parent old target).map (fun f => (f.address, f.id)) =
      matchedAddresses old base target := by
  induction target generalizing base parent old with
  | nil => rfl
  | node label kids sibs ihKids ihSibs =>
    obtain ⟨seg, node⟩ := label
    cases hf : findMatch? old seg node with
    | none => simp [matchedFacts, matchedAddresses, hf, ihSibs]
    | some pair =>
      obtain ⟨oldLabel, oldKids⟩ := pair
      simp [matchedFacts, matchedAddresses, hf, ihKids, ihSibs,
        List.map_append]

/-- For a result handle, membership in the old forest is exactly the side of
    the old allocation frontier on which its serial lies. -/
theorem reconcile_old_contains_iff_serial_lt (a : Allocation) (old : Mounted E F)
    (target : Target E F) (m : Mounted E F) (a' : Allocation)
    (hOld : ValidMounted a old)
    (h : reconcile a old target = .ok (m, a'))
    (id : NodeId) (hNew : id ∈ (hostState a' m).forest.ids) :
    (hostState a old).forest.contains id = true ↔ id.serial < a.nextId := by
  rw [hostState_ids] at hNew
  obtain ⟨label, hLabel, hId⟩ := List.mem_map.mp hNew
  have hSource := reconcile_id_provenance a old target m a' h label hLabel
  constructor
  · intro hContains
    have hOldMember : id ∈ old.labels.map (fun x => x.1) := by
      simpa [HostForest.contains, hostState_ids] using hContains
    obtain ⟨oldLabel, hOldLabel, hOldId⟩ := List.mem_map.mp hOldMember
    have hBound := hOld.2.2.1 oldLabel hOldLabel
    rw [hOldId] at hBound
    exact hBound
  · intro hSerial
    rcases hSource with hReuse | hFresh
    · have hOldMember : id ∈ old.labels.map (fun x => x.1) := by
        simpa [hId] using hReuse
      simpa [HostForest.contains, hostState_ids] using hOldMember
    · have hEq : label.1 = id := hId
      rw [hEq] at hFresh
      omega

theorem reconcile_new_id_filter_eq_frontier (a : Allocation) (old : Mounted E F)
    (target : Target E F) (m : Mounted E F) (a' : Allocation)
    (hOld : ValidMounted a old)
    (h : reconcile a old target = .ok (m, a')) :
    ((hostState a' m).forest.ids.filter
      (fun id => !(hostState a old).forest.contains id)).map NodeId.serial =
      freshSerials a.nextId m := by
  rw [hostState_ids]
  have hFilter : (m.labels.map (fun x => x.1)).filter
      (fun id => !(hostState a old).forest.contains id) =
        (m.labels.map (fun x => x.1)).filter
          (fun id => decide (a.nextId ≤ id.serial)) := by
    apply List.filter_congr
    intro id hId
    have hNew : id ∈ (hostState a' m).forest.ids := by
      simpa [hostState_ids] using hId
    have hiff := reconcile_old_contains_iff_serial_lt a old target m a' hOld h id hNew
    by_cases hlt : id.serial < a.nextId
    · have hc := hiff.mpr hlt
      simp [hc, show ¬a.nextId ≤ id.serial by omega]
    · have hc : (hostState a old).forest.contains id = false := by
        cases hb : (hostState a old).forest.contains id <;> simp_all
      simp [hc, show a.nextId ≤ id.serial by omega]
  rw [hFilter]
  simp [freshSerials, List.filter_map, List.map_map, Function.comp_def]

theorem reconcile_new_id_range (a : Allocation) (old : Mounted E F)
    (target : Target E F) (m : Mounted E F) (a' : Allocation)
    (hOld : ValidMounted a old)
    (h : reconcile a old target = .ok (m, a')) :
    ((hostState a' m).forest.ids.filter
      (fun id => !(hostState a old).forest.contains id)).map NodeId.serial =
      List.range' a.nextId (a'.nextId - a.nextId) := by
  rw [reconcile_new_id_filter_eq_frontier a old target m a' hOld h]
  exact reconcile_fresh_range a old target m a' hOld.2.2.1 h

theorem reconcile_common_observations (a : Allocation) (old : Mounted E F)
    (target : Target E F) (m : Mounted E F) (a' : Allocation)
    (hOld : ValidMounted a old) (hTarget : ValidTarget target)
    (h : reconcile a old target = .ok (m, a')) :
    ∀ id, (hostState a old).forest.contains id = true →
      (hostState a' m).forest.contains id = true →
      (hostState a old).forest.parentOf id = (hostState a' m).forest.parentOf id ∧
      (hostState a old).forest.kindOf id = (hostState a' m).forest.kindOf id := by
  have hNewValid := reconcile_valid_mounted a old target m a' hOld hTarget h
  intro id hOldContains hNewContains
  have hNewId : id ∈ (hostState a' m).forest.ids := by
    simpa [HostForest.contains] using hNewContains
  have hSerial := (reconcile_old_contains_iff_serial_lt a old target m a' hOld h id hNewId).mp
    hOldContains
  have hFactId : id ∈ (mountedFacts [] none m).map KindPathFact.id := by
    rw [mountedFacts_ids]
    simpa [hostState_ids] using hNewId
  obtain ⟨fact, hNewFact, hId⟩ := List.mem_map.mp hFactId
  have hKept : fact ∈ keptFacts a.nextId [] none m := by
    simp [keptFacts, hNewFact, show fact.id.serial < a.nextId by
      rw [hId]
      exact hSerial]
  have hMatched : fact ∈ matchedFacts [] none old target := by
    rw [reconcile_keptFacts a.nextId [] none a old target m a'
      (Nat.le_refl _) hOld.2.2.1 h] at hKept
    exact hKept
  have hOldFact := matchedFacts_subset_old [] none old target fact hMatched
  have hOldObs := mountedFact_host_observations a old hOld fact hOldFact
  have hNewObs := mountedFact_host_observations a' m hNewValid fact hNewFact
  rw [hId] at hOldObs hNewObs
  exact ⟨hOldObs.1.trans hNewObs.1.symm,
    hOldObs.2.trans hNewObs.2.symm⟩

/-- The actual Layer A reconciliation result meets the exact Layer B premise.
    Matching is proved over the full kind path; no runtime admission test or
    extra compatibility hypothesis is used. -/
theorem reconcile_compatible (a : Allocation) (old : Mounted E F)
    (target : Target E F) (m : Mounted E F) (a' : Allocation)
    (hOld : ValidMounted a old) (hTarget : ValidTarget target)
    (h : reconcile a old target = .ok (m, a')) :
    Compatible (hostState a old) (hostState a' m) := by
  have hNew := reconcile_valid_mounted a old target m a' hOld hTarget h
  have hAllocation := reconcile_allocation a old target m a' h
  exact ⟨hostState_valid a old hOld, hostState_valid a' m hNew,
    hAllocation.1.symm, hAllocation.2.1.symm, hAllocation.2.2,
    reconcile_common_observations a old target m a' hOld hTarget h,
    reconcile_new_id_range a old target m a' hOld h⟩

/-- Text observations change input values only. The same reconciliation is
    admissible after physical old-value capture and effective new-value policy.
    Composition's zero-write rule remains a separate text obligation. -/
theorem reconcile_text_compatible (oldRecords newRecords : List TextRecord)
    (a : Allocation) (old : Mounted E F) (target : Target E F)
    (m : Mounted E F) (a' : Allocation)
    (hOld : ValidMounted a old) (hTarget : ValidTarget target)
    (h : reconcile a old target = .ok (m, a')) :
    Compatible (hostState a (observedOld oldRecords old))
      (hostState a' (effectiveNew newRecords m)) := by
  let oldTransform := observedNode (E := E) (F := F) oldRecords
  let newTransform := effectiveNode (E := E) (F := F) newRecords
  have hOldShape : SameMountedShape oldTransform := observedNode_sameShape oldRecords
  have hNewShape : SameMountedShape newTransform := effectiveNode_sameShape newRecords
  have hNewValid := reconcile_valid_mounted a old target m a' hOld hTarget h
  have hAlloc := reconcile_allocation a old target m a' h
  change Compatible (hostState a (old.map oldTransform))
    (hostState a' (m.map newTransform))
  refine ⟨hostState_valid a (old.map oldTransform)
      (ValidMounted_map_sameShape oldTransform hOldShape a old hOld),
    hostState_valid a' (m.map newTransform)
      (ValidMounted_map_sameShape newTransform hNewShape a' m hNewValid),
    hAlloc.1.symm, hAlloc.2.1.symm, hAlloc.2.2, ?_, ?_⟩
  · intro id hOldContains hNewContains
    have hOldRaw : (hostState a old).forest.contains id = true := by
      rwa [hostState_map_contains_sameShape oldTransform hOldShape a old id] at hOldContains
    have hNewRaw : (hostState a' m).forest.contains id = true := by
      rwa [hostState_map_contains_sameShape newTransform hNewShape a' m id] at hNewContains
    have hOldObs := hostState_map_observations_sameShape
      oldTransform hOldShape a old hOld id hOldRaw
    have hNewObs := hostState_map_observations_sameShape
      newTransform hNewShape a' m hNewValid id hNewRaw
    have hCommon := reconcile_common_observations a old target m a' hOld hTarget h
      id hOldRaw hNewRaw
    exact ⟨hOldObs.1.trans (hCommon.1.trans hNewObs.1.symm),
      hOldObs.2.trans (hCommon.2.trans hNewObs.2.symm)⟩
  · rw [hostState_map_ids_sameShape newTransform hNewShape a' m]
    have hFilter : ((hostState a' m).forest.ids.filter
        (fun id => !(hostState a (old.map oldTransform)).forest.contains id)) =
      ((hostState a' m).forest.ids.filter
        (fun id => !(hostState a old).forest.contains id)) := by
      apply List.filter_congr
      intro id _
      rw [hostState_map_contains_sameShape oldTransform hOldShape a old id]
    rw [hFilter]
    exact reconcile_new_id_range a old target m a' hOld h

end Lakeport.Host.Renderer
