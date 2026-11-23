import LakeportHost.Renderer.Observations

namespace Lakeport.Host.Renderer

namespace HostForest

def parentOf (f : HostForest) (id : NodeId) : Option (Option NodeId) :=
  go none f
where
  go (parent : Option NodeId) : HostForest → Option (Option NodeId)
    | .nil => none
    | .node (here, _) kids rest =>
        if here == id then some parent
        else (go (some here) kids).orElse fun _ => go parent rest

theorem parentOf_go_parent_or_mem (f : HostForest) (id p : NodeId)
    (parent : Option NodeId)
    (h : parentOf.go id parent f = some (some p)) :
    parent = some p ∨ p ∈ f.ids := by
  induction f generalizing parent with
  | nil => simp [parentOf.go] at h
  | node a kids rest hk hr =>
    by_cases heq : a.1 = id
    · simp [parentOf.go, heq] at h
      exact Or.inl h
    · cases hc : parentOf.go id (some a.1) kids with
      | some value =>
        simp [parentOf.go, heq, hc] at h
        subst value
        rcases hk (some a.1) hc with hroot | hkids
        · have hp : p = a.1 := by simpa using hroot.symm
          subst p
          exact Or.inr (by simp [HostForest.ids, Forest.labels])
        · exact Or.inr (by
            have ht : p ∈ a.1 :: (HostForest.ids kids ++ HostForest.ids rest) :=
              List.mem_cons.mpr (Or.inr (List.mem_append.mpr (Or.inl hkids)))
            simpa [HostForest.ids, Forest.labels, List.map_append] using ht)

      | none =>
        simp [parentOf.go, heq, hc] at h
        rcases hr parent h with hparent | hrest
        · exact Or.inl hparent
        · exact Or.inr (by
            have ht : p ∈ a.1 :: (HostForest.ids kids ++ HostForest.ids rest) :=
              List.mem_cons.mpr (Or.inr (List.mem_append.mpr (Or.inr hrest)))
            simpa [HostForest.ids, Forest.labels, List.map_append] using ht)

theorem parentOf_parent_contains (f : HostForest) (id parent : NodeId)
    (h : f.parentOf id = some (some parent)) :
    f.contains parent = true := by
  have hmem := (parentOf_go_parent_or_mem f id parent none h).resolve_left (by simp)
  simpa [HostForest.contains] using hmem

theorem mem_ids_of_mem_rootIds (f : HostForest) (id : NodeId)
    (h : id ∈ f.rootIds) : id ∈ f.ids := by
  induction f with
  | nil => simp [HostForest.rootIds] at h
  | node a kids rest _ hr =>
    rcases List.mem_cons.mp h with hroot | hrest
    · have ht : id ∈ a.1 :: (HostForest.ids kids ++ HostForest.ids rest) := by
        simp [hroot]
      simpa [HostForest.ids, Forest.labels, List.map_append] using ht
    · have ht : id ∈ a.1 :: (HostForest.ids kids ++ HostForest.ids rest) :=
        List.mem_cons.mpr (Or.inr
          (List.mem_append.mpr (Or.inr (hr hrest))))
      simpa [HostForest.ids, Forest.labels, List.map_append] using ht

theorem parentOf_go_absent (f : HostForest) (id : NodeId)
    (parent : Option NodeId) (hnot : id ∉ f.ids) :
    parentOf.go id parent f = none := by
  induction f generalizing parent with
  | nil => rfl
  | node a kids rest hk hr =>
    have hroot : a.1 ≠ id := by
      intro heq
      apply hnot
      have ht : id ∈ a.1 :: (HostForest.ids kids ++ HostForest.ids rest) := by simp [heq]
      simpa [HostForest.ids, Forest.labels, List.map_append] using ht
    have hkids : id ∉ HostForest.ids kids := by
      intro hm
      apply hnot
      have ht : id ∈ a.1 :: (HostForest.ids kids ++ HostForest.ids rest) := by simp [hm]
      simpa [HostForest.ids, Forest.labels, List.map_append] using ht
    have hrest : id ∉ HostForest.ids rest := by
      intro hm
      apply hnot
      have ht : id ∈ a.1 :: (HostForest.ids kids ++ HostForest.ids rest) := by simp [hm]
      simpa [HostForest.ids, Forest.labels, List.map_append] using ht
    simp [parentOf.go, hroot, hk (some a.1) hkids, hr parent hrest]

theorem parentOf_go_root (f : HostForest) (id : NodeId)
    (parent : Option NodeId) (hnodup : f.ids.Nodup)
    (hroot : id ∈ f.rootIds) :
    parentOf.go id parent f = some parent := by
  induction f generalizing parent with
  | nil => simp [HostForest.rootIds] at hroot
  | node a kids rest _ hr =>
    have hn : (a.1 :: (HostForest.ids kids ++ HostForest.ids rest)).Nodup := by
      simpa [HostForest.ids, Forest.labels, List.map_append] using hnodup
    obtain ⟨hhead, htail⟩ := List.nodup_cons.mp hn
    obtain ⟨_, hrestNodup, hdisj⟩ := List.nodup_append.mp htail
    rcases List.mem_cons.mp hroot with heq | hrest
    · have hid : a.1 = id := heq.symm
      simp [parentOf.go, hid]
    · have hrestMem := mem_ids_of_mem_rootIds rest id hrest
      have hneq : a.1 ≠ id := by
        intro heq
        exact hhead (List.mem_append.mpr (Or.inr (heq ▸ hrestMem)))
      have hkidsNot : id ∉ HostForest.ids kids := by
        intro hm
        exact (hdisj id hm id hrestMem) rfl
      simp [parentOf.go, hneq,
        parentOf_go_absent kids id (some a.1) hkidsNot,
        hr parent hrestNodup hrest]

def DirectEdge (f : HostForest) (parent child : NodeId) : Prop :=
  match f with
  | .nil => False
  | .node a kids rest =>
      (a.1 = parent ∧ child ∈ HostForest.rootIds kids) ∨
      DirectEdge kids parent child ∨ DirectEdge rest parent child

theorem parentOf_go_edge_or_initial (f : HostForest) (id p : NodeId)
    (initial : Option NodeId)
    (h : parentOf.go id initial f = some (some p)) :
    (initial = some p ∧ id ∈ f.rootIds) ∨ DirectEdge f p id := by
  induction f generalizing initial with
  | nil => simp [parentOf.go] at h
  | node a kids rest hk hr =>
    by_cases heq : a.1 = id
    · simp [parentOf.go, heq] at h
      exact Or.inl ⟨h, by simp [rootIds, heq]⟩
    · cases hc : parentOf.go id (some a.1) kids with
      | some value =>
        simp [parentOf.go, heq, hc] at h
        subst value
        rcases hk (some a.1) hc with hroot | hedge
        · have hp : a.1 = p := Option.some.inj hroot.1
          exact Or.inr (Or.inl ⟨hp, hroot.2⟩)
        · exact Or.inr (Or.inr (Or.inl hedge))
      | none =>
        simp [parentOf.go, heq, hc] at h
        rcases hr initial h with hroot | hedge
        · exact Or.inl ⟨hroot.1, by simp [rootIds, hroot.2]⟩
        · exact Or.inr (Or.inr (Or.inr hedge))

theorem directEdge_of_parentOf (f : HostForest) (id parent : NodeId)
    (h : f.parentOf id = some (some parent)) :
    DirectEdge f parent id := by
  rcases parentOf_go_edge_or_initial f id parent none h with hroot | hedge
  · simp at hroot
  · exact hedge
theorem directEdge_child_mem (f : HostForest) (parent child : NodeId)
    (h : DirectEdge f parent child) : child ∈ f.ids := by
  induction f with
  | nil => cases h
  | node a kids rest hk hr =>
    rcases h with hhead | hkids | hrest
    · have hm := mem_ids_of_mem_rootIds kids child hhead.2
      have ht : child ∈ a.1 :: (HostForest.ids kids ++ HostForest.ids rest) :=
        List.mem_cons.mpr (Or.inr (List.mem_append.mpr (Or.inl hm)))
      simpa [HostForest.ids, Forest.labels, List.map_append] using ht

    · have hm := hk hkids
      have ht : child ∈ a.1 :: (HostForest.ids kids ++ HostForest.ids rest) :=
        List.mem_cons.mpr (Or.inr (List.mem_append.mpr (Or.inl hm)))
      simpa [HostForest.ids, Forest.labels, List.map_append] using ht
    · have hm := hr hrest
      have ht : child ∈ a.1 :: (HostForest.ids kids ++ HostForest.ids rest) :=
        List.mem_cons.mpr (Or.inr (List.mem_append.mpr (Or.inr hm)))
      simpa [HostForest.ids, Forest.labels, List.map_append] using ht

theorem directEdge_parent_mem (f : HostForest) (parent child : NodeId)
    (h : DirectEdge f parent child) : parent ∈ f.ids := by
  induction f with
  | nil => cases h
  | node a kids rest hk hr =>
    rcases h with hhead | hkids | hrest
    · have ht : parent ∈ a.1 :: (ids kids ++ ids rest) := by
        simp [hhead.1]
      simpa [ids, Forest.labels, List.map_append] using ht
    · have hm := hk hkids
      have ht : parent ∈ a.1 :: (ids kids ++ ids rest) := by simp [hm]
      simpa [ids, Forest.labels, List.map_append] using ht
    · have hm := hr hrest
      have ht : parent ∈ a.1 :: (ids kids ++ ids rest) := by simp [hm]
      simpa [ids, Forest.labels, List.map_append] using ht

theorem directEdge_of_kidsOf_mem (f : HostForest)
    (parent child : NodeId) (xs : List NodeId)
    (hlookup : f.kidsOf parent = some xs) (hmem : child ∈ xs) :
    DirectEdge f parent child := by
  induction f generalizing xs with
  | nil => simp [kidsOf] at hlookup
  | node a kids rest hk hr =>
    by_cases hp : a.1 = parent
    · simp [kidsOf, hp] at hlookup
      subst xs
      exact Or.inl ⟨hp, hmem⟩
    · cases hc : kidsOf kids parent with
      | some ys =>
        simp [kidsOf, hp, hc] at hlookup
        subst xs
        exact Or.inr (Or.inl (hk ys hc hmem))
      | none =>
        have hrest : kidsOf rest parent = some xs := by
          simpa [kidsOf, hp, hc] using hlookup
        exact Or.inr (Or.inr (hr xs hrest hmem))

theorem kidsOf_of_directEdge (f : HostForest) (parent child : NodeId)
    (hnodup : f.ids.Nodup) (h : DirectEdge f parent child) :
    ∃ xs, f.kidsOf parent = some xs ∧ child ∈ xs := by
  induction f with
  | nil => cases h
  | node a kids rest hk hr =>
    have hn : (a.1 :: (ids kids ++ ids rest)).Nodup := by
      simpa [ids, Forest.labels, List.map_append] using hnodup
    obtain ⟨hheadNot, htail⟩ := List.nodup_cons.mp hn
    obtain ⟨hkn, hrn, hdisj⟩ := List.nodup_append.mp htail
    rcases h with hhead | hkids | hrest
    · exact ⟨rootIds kids, by simp [kidsOf, hhead.1], hhead.2⟩
    · have hparent := directEdge_parent_mem kids parent child hkids
      have hneq : a.1 ≠ parent := by
        intro heq
        exact hheadNot (List.mem_append.mpr (Or.inl (heq ▸ hparent)))
      obtain ⟨xs, hlookup, hm⟩ := hk hkn hkids
      exact ⟨xs, by simp [kidsOf, hneq, hlookup], hm⟩
    · have hparent := directEdge_parent_mem rest parent child hrest
      have hneq : a.1 ≠ parent := by
        intro heq
        exact hheadNot (List.mem_append.mpr (Or.inr (heq ▸ hparent)))
      have hkidNot : parent ∉ ids kids := by
        intro hm
        exact (hdisj parent hm parent hparent) rfl
      have hkidNone := kidsOf_absent kids parent hkidNot
      obtain ⟨xs, hlookup, hm⟩ := hr hrn hrest
      exact ⟨xs, by simp [kidsOf, hneq, hkidNone, hlookup], hm⟩

theorem propsOf_capable_of_directEdge (f : HostForest)
    (parent child : NodeId) (hlegal : childrenLegal f)
    (hnodup : f.ids.Nodup) (hedge : DirectEdge f parent child) :
    ∃ props, f.propsOf parent = some props ∧ props.allowsChildren = true := by
  induction f with
  | nil => cases hedge
  | node a kids rest hk hr =>
    rcases hlegal with ⟨hheadLegal, hkidsLegal, hrestLegal⟩
    have hn : (a.1 :: (ids kids ++ ids rest)).Nodup := by
      simpa [ids, Forest.labels, List.map_append] using hnodup
    obtain ⟨_, htail⟩ := List.nodup_cons.mp hn
    obtain ⟨hkn, hrn, _⟩ := List.nodup_append.mp htail
    rcases hedge with hhead | hkids | hrest
    · have hcap : a.2.allowsChildren = true := by
        by_cases hg : a.2.allowsChildren = true
        · exact hg
        · simp [hheadLegal hg, rootIds] at hhead
      refine ⟨a.2, propsOf_of_mem _ parent a.2 hnodup ?_, hcap⟩
      apply List.mem_cons.mpr
      exact Or.inl (Prod.ext hhead.1.symm rfl)
    · obtain ⟨p, hp, hc⟩ := hk hkidsLegal hkn hkids
      exact ⟨p, propsOf_of_mem _ parent p hnodup (by
        simp [Forest.labels, mem_of_propsOf_eq_some kids parent p hp]), hc⟩
    · obtain ⟨p, hp, hc⟩ := hr hrestLegal hrn hrest
      exact ⟨p, propsOf_of_mem _ parent p hnodup (by
        simp [Forest.labels, mem_of_propsOf_eq_some rest parent p hp]), hc⟩

theorem kidsOf_some_of_mem_ids (f : HostForest) (id : NodeId)
    (hmem : id ∈ f.ids) : ∃ xs, f.kidsOf id = some xs := by
  induction f with
  | nil => simp [ids, Forest.labels] at hmem
  | node a kids rest hk hr =>
    have hm : id = a.1 ∨ id ∈ ids kids ∨ id ∈ ids rest := by
      simpa [ids, Forest.labels, List.map_append] using hmem
    rcases hm with hhead | hkids | hrest
    · exact ⟨rootIds kids, by simp [kidsOf, hhead.symm]⟩
    · obtain ⟨xs, hxs⟩ := hk hkids
      by_cases heq : a.1 = id
      · exact ⟨rootIds kids, by simp [kidsOf, heq]⟩
      · exact ⟨xs, by simp [kidsOf, heq, hxs]⟩
    · by_cases heq : a.1 = id
      · exact ⟨rootIds kids, by simp [kidsOf, heq]⟩
      · cases hc : kidsOf kids id with
        | some xs => exact ⟨xs, by simp [kidsOf, heq, hc]⟩
        | none =>
          obtain ⟨xs, hxs⟩ := hr hrest
          exact ⟨xs, by simp [kidsOf, heq, hc, hxs]⟩

theorem kidsOf_parent_mem_ids (f : HostForest) (parent : NodeId)
    (xs : List NodeId) (h : f.kidsOf parent = some xs) : parent ∈ f.ids := by
  induction f generalizing xs with
  | nil => simp [kidsOf] at h
  | node a kids rest hk hr =>
    by_cases hp : a.1 = parent
    · simp [ids, Forest.labels, List.map_append, hp]
    · cases hc : kidsOf kids parent with
      | some ys =>
        have hm := hk ys hc
        simpa [ids, Forest.labels, List.map_append] using
          (Or.inr (Or.inl hm) : parent = a.1 ∨
            parent ∈ ids kids ∨ parent ∈ ids rest)
      | none =>
        have hrest : kidsOf rest parent = some xs := by
          simpa [kidsOf, hp, hc] using h
        have hm := hr xs hrest
        simpa [ids, Forest.labels, List.map_append] using
          (Or.inr (Or.inr hm) : parent = a.1 ∨
            parent ∈ ids kids ∨ parent ∈ ids rest)

theorem kidsOf_node_single_eq (a : NodeId × Host.Props)
    (kids rest : HostForest) (q : NodeId)
    (hmem : q ∈ ids (.node a kids .nil)) :
    kidsOf (.node a kids rest) q = kidsOf (.node a kids .nil) q := by
  by_cases hq : a.1 = q
  · simp [kidsOf, hq]
  · have hkid : q ∈ ids kids := by
      have hm : q = a.1 ∨ q ∈ ids kids := by
        simpa [ids, Forest.labels, List.map_append] using hmem
      rcases hm with hroot | hkid
      · exact False.elim (hq hroot.symm)
      · exact hkid
    obtain ⟨xs, hx⟩ := kidsOf_some_of_mem_ids kids q hkid
    simp [kidsOf, hq, hx]

theorem kidsOf_node_kids_eq (a : NodeId × Host.Props)
    (kids rest : HostForest) (q : NodeId)
    (hnodup : (ids (.node a kids rest)).Nodup)
    (hmem : q ∈ ids kids) :
    kidsOf (.node a kids rest) q = kidsOf kids q := by
  have hn : (a.1 :: (ids kids ++ ids rest)).Nodup := by
    simpa [ids, Forest.labels, List.map_append] using hnodup
  have hneq : a.1 ≠ q := by
    intro heq
    exact (List.nodup_cons.mp hn).1
      (List.mem_append.mpr (Or.inl (heq ▸ hmem)))
  obtain ⟨xs, hx⟩ := kidsOf_some_of_mem_ids kids q hmem
  simp [kidsOf, hneq, hx]

theorem kidsOf_node_rest_eq (a : NodeId × Host.Props)
    (kids rest : HostForest) (q : NodeId)
    (hnodup : (ids (.node a kids rest)).Nodup)
    (hmem : q ∈ ids rest) :
    kidsOf (.node a kids rest) q = kidsOf rest q := by
  have hn : (a.1 :: (ids kids ++ ids rest)).Nodup := by
    simpa [ids, Forest.labels, List.map_append] using hnodup
  obtain ⟨hhead, htail⟩ := List.nodup_cons.mp hn
  have hneq : a.1 ≠ q := by
    intro heq
    exact hhead (List.mem_append.mpr (Or.inr (heq ▸ hmem)))
  have hnot : q ∉ ids kids := by
    intro hkid
    exact (List.nodup_append.mp htail).2.2 q hkid q hmem rfl
  have hnone := kidsOf_absent kids q hnot
  simp [kidsOf, hneq, hnone]

theorem kidsOf_insertSibling_inside (f kids out : HostForest)
    (a : NodeId × Host.Props) (index : Nat) (q : NodeId)
    (hnot : q ∉ ids f)
    (hmem : q ∈ ids (.node a kids .nil))
    (h : insertSibling f (.node a kids .nil) index = some out) :
    kidsOf out q = kidsOf (.node a kids .nil) q := by
  simp only [insertSibling_eq_ref] at *
  induction index generalizing f out with
  | zero =>
    simp [insertSiblingRef] at h
    subst out
    exact kidsOf_node_single_eq a kids f q hmem
  | succ n ih =>
    cases f with
    | nil => simp [insertSiblingRef] at h
    | node b own rest =>
      have hm : q ∉ b.1 :: (ids own ++ ids rest) := by
        simpa [ids, Forest.labels, List.map_append] using hnot
      have hb : b.1 ≠ q := by
        intro heq
        exact hm (by simp [heq])
      have hown : q ∉ ids own := by
        intro hq
        exact hm (by simp [hq])
      have hrest : q ∉ ids rest := by
        intro hq
        exact hm (by simp [hq])
      have hownNone := kidsOf_absent own q hown
      cases hi : insertSiblingRef rest (.node a kids .nil) n with
      | none => simp [insertSiblingRef, hi] at h
      | some later =>
        simp [insertSiblingRef, hi] at h
        subst out
        simpa [kidsOf, hb, hownNone] using ih rest later hrest hi

theorem kidsOf_insertBelow_inside (f kids out : HostForest)
    (a : NodeId × Host.Props) (parent q : NodeId) (index : Nat)
    (hnot : q ∉ ids f)
    (hmem : q ∈ ids (.node a kids .nil))
    (h : insertBelow f parent (.node a kids .nil) index = some out) :
    kidsOf out q = kidsOf (.node a kids .nil) q := by
  induction f generalizing out with
  | nil => simp [insertBelow] at h
  | node b own rest hk hr =>
    have hm : q ∉ b.1 :: (ids own ++ ids rest) := by
      simpa [ids, Forest.labels, List.map_append] using hnot
    have hb : b.1 ≠ q := by
      intro heq
      exact hm (by simp [heq])
    have hown : q ∉ ids own := by
      intro hq
      exact hm (by simp [hq])
    have hrest : q ∉ ids rest := by
      intro hq
      exact hm (by simp [hq])
    have hownNone := kidsOf_absent own q hown
    have hrestNone := kidsOf_absent rest q hrest
    by_cases hp : b.1 = parent
    · cases hi : insertSibling own (.node a kids .nil) index with
      | none => simp [insertBelow, hp, hi] at h
      | some newOwn =>
        simp [insertBelow, hp, hi] at h
        subst out
        have hkid := kidsOf_insertSibling_inside own kids newOwn a index q
          hown hmem hi
        have hsingleSome := kidsOf_some_of_mem_ids (.node a kids .nil) q hmem
        obtain ⟨xs, hs⟩ := hsingleSome
        have hgoal : (newOwn.kidsOf q).or (kidsOf rest q) =
            kidsOf (.node a kids .nil) q := by rw [hkid, hs]; rfl
        simpa [kidsOf, hb] using hgoal
    · cases hi : insertBelow own parent (.node a kids .nil) index with
      | some newOwn =>
        simp [insertBelow, hp, hi] at h
        subst out
        have hkid := hk newOwn hown hi
        obtain ⟨xs, hs⟩ := kidsOf_some_of_mem_ids (.node a kids .nil) q hmem
        have hgoal : (newOwn.kidsOf q).or (kidsOf rest q) =
            kidsOf (.node a kids .nil) q := by rw [hkid, hs]; rfl
        simpa [kidsOf, hb] using hgoal
      | none =>
        cases hr' : insertBelow rest parent (.node a kids .nil) index with
        | none => simp [insertBelow, hp, hi, hr'] at h
        | some newRest =>
          simp [insertBelow, hp, hi, hr'] at h
          subst out
          have hrestEq := hr newRest hrest hr'
          simpa [kidsOf, hb, hownNone] using hrestEq

theorem kidsOf_detach_inside (f remaining single : HostForest)
    (id q : NodeId) (hnodup : (ids f).Nodup)
    (hdet : detach f id = some (remaining, single))
    (hmem : q ∈ ids single) :
    kidsOf f q = kidsOf single q := by
  induction f generalizing remaining single with
  | nil => simp [detach_nil] at hdet
  | node a kids rest hk hr =>
    have hn : (a.1 :: (ids kids ++ ids rest)).Nodup := by
      simpa [ids, Forest.labels, List.map_append] using hnodup
    obtain ⟨hhead, htail⟩ := List.nodup_cons.mp hn
    obtain ⟨hkn, hrn, hdisj⟩ := List.nodup_append.mp htail
    by_cases hid : a.1 = id
    · simp [detach_node, hid] at hdet
      rcases hdet with ⟨rfl, rfl⟩
      exact kidsOf_node_single_eq a kids rest q hmem
    · cases hc : detach kids id with
      | some pair =>
        obtain ⟨newKids, cut⟩ := pair
        simp [detach_node, hid, hc] at hdet
        rcases hdet with ⟨rfl, rfl⟩
        have hqKids : q ∈ ids kids :=
          (ids_detach_perm kids newKids cut id hc).mem_iff.mpr
            (List.mem_append.mpr (Or.inr hmem))
        have hneq : a.1 ≠ q := by
          intro heq
          exact hhead (List.mem_append.mpr (Or.inl (heq ▸ hqKids)))
        obtain ⟨xs, hxs⟩ := kidsOf_some_of_mem_ids cut q hmem
        have hkid : kidsOf kids q = some xs := (hk newKids cut hkn hc hmem).trans hxs
        simp [kidsOf, hneq, hkid, hxs]
      | none =>
        cases hs : detach rest id with
        | none => simp [detach_node, hid, hc, hs] at hdet
        | some pair =>
          obtain ⟨newRest, cut⟩ := pair
          simp [detach_node, hid, hc, hs] at hdet
          rcases hdet with ⟨rfl, rfl⟩
          have hqRest : q ∈ ids rest :=
            (ids_detach_perm rest newRest cut id hs).mem_iff.mpr
              (List.mem_append.mpr (Or.inr hmem))
          have hneq : a.1 ≠ q := by
            intro heq
            exact hhead (List.mem_append.mpr (Or.inr (heq ▸ hqRest)))
          have hqNotKids : q ∉ ids kids := by
            intro hqKid
            exact hdisj q hqKid q hqRest rfl
          have hkidsNone := kidsOf_absent kids q hqNotKids
          simpa [kidsOf, hneq, hkidsNone] using hr newRest cut hrn hs hmem

theorem detach_disjoint (f remaining single : HostForest) (id q : NodeId)
    (hnodup : f.ids.Nodup)
    (hdet : detach f id = some (remaining, single))
    (hmem : q ∈ single.ids) : q ∉ remaining.ids := by
  have hboth := (ids_detach_perm f remaining single id hdet).nodup hnodup
  have hdisj := (List.nodup_append.mp hboth).2.2
  intro hq
  exact hdisj q hq q hmem rfl

theorem runOp_place_inside (s next : HState) (id : NodeId)
    (parent : Option NodeId) (index : Nat) (hv : HValid s)
    (h : runOp s (.place id parent index) = .ok next) :
    ∃ remaining single,
      s.forest.detach id = some (remaining, single) ∧
      ∀ q ∈ single.ids, next.forest.kidsOf q = s.forest.kidsOf q := by
  cases hd : s.forest.detach id with
  | none => simp [runOp, hd, optionOrError, bind, Except.bind] at h
  | some pair =>
    obtain ⟨remaining, single⟩ := pair
    obtain ⟨props, kids, hsingle⟩ :=
      HostForest.detach_single_root s.forest remaining single id hd
    subst single
    cases parent with
    | none =>
      cases hi : remaining.insertSibling (.node (id, props) kids .nil) index with
      | none => simp [runOp, hd, hi, optionOrError, bind, Except.bind] at h
      | some placed =>
        simp [runOp, hd, hi, optionOrError, bind, Except.bind] at h
        cases h
        refine ⟨remaining, .node (id, props) kids .nil, by simp only [hd], ?_⟩
        intro q hq
        have hnot := detach_disjoint s.forest remaining
          (.node (id, props) kids .nil) id q hv.2.1 hd hq
        exact (kidsOf_insertSibling_inside remaining kids placed
          (id, props) index q hnot hq hi).trans
          (kidsOf_detach_inside s.forest remaining
            (.node (id, props) kids .nil) id q hv.2.1 hd hq).symm
    | some p =>
      by_cases hc : HostForest.contains (.node (id, props) kids .nil) p = true
      · simp [runOp, hd, hc, optionOrError, bind, Except.bind] at h
      · cases hp : remaining.propsOf p with
        | none => simp [runOp, hd, hc, hp, optionOrError, bind, Except.bind] at h
        | some parentProps =>
          by_cases hg : parentProps.allowsChildren = true
          ·
            cases hi : remaining.insertBelow p (.node (id, props) kids .nil) index with
            | none =>
              simp [runOp, hd, hc, hp, hg, hi, optionOrError, bind, Except.bind] at h
            | some placed =>
              simp [runOp, hd, hc, hp, hg, hi, optionOrError, bind, Except.bind] at h
              cases h
              refine ⟨remaining, .node (id, props) kids .nil,
                by simp only [hd], ?_⟩
              intro q hq
              have hnot := detach_disjoint s.forest remaining
                (.node (id, props) kids .nil) id q hv.2.1 hd hq
              exact (kidsOf_insertBelow_inside remaining kids placed
                (id, props) p q index hnot hq hi).trans
                (kidsOf_detach_inside s.forest remaining
                  (.node (id, props) kids .nil) id q hv.2.1 hd hq).symm
          · simp [runOp, hd, hc, hp, hg, optionOrError, bind, Except.bind] at h

theorem kidsOf_subset_of_edges (current target : HostForest)
    (parent : NodeId) (before targetKids : List NodeId)
    (hnodupTarget : target.ids.Nodup)
    (hedges : ∀ p c, DirectEdge current p c → DirectEdge target p c)
    (hbefore : current.kidsOf parent = some before)
    (htarget : target.kidsOf parent = some targetKids) :
    before ⊆ targetKids := by
  intro child hm
  have hc := directEdge_of_kidsOf_mem current parent child before hbefore hm
  obtain ⟨xs, hxs, hchild⟩ := kidsOf_of_directEdge target parent child
    hnodupTarget (hedges parent child hc)
  have heq : xs = targetKids := by rw [htarget] at hxs; exact Option.some.inj hxs.symm
  simpa [heq] using hchild

theorem rootIds_nodup (f : HostForest) (hnodup : f.ids.Nodup) :
    f.rootIds.Nodup := by
  induction f with
  | nil => simp [rootIds]
  | node a kids rest _ hr =>
    have hn : (a.1 :: (ids kids ++ ids rest)).Nodup := by
      simpa [ids, Forest.labels, List.map_append] using hnodup
    obtain ⟨hhead, htail⟩ := List.nodup_cons.mp hn
    have hrn := (List.nodup_append.mp htail).2.1
    apply List.nodup_cons.mpr
    constructor
    · intro hm
      exact hhead (List.mem_append.mpr (Or.inr (rootIds_mem_ids rest a.1 hm)))
    · exact hr hrn

theorem kidsOf_nodup (f : HostForest) (parent : NodeId)
    (hnodup : f.ids.Nodup) (xs : List NodeId)
    (h : f.kidsOf parent = some xs) : xs.Nodup := by
  induction f generalizing xs with
  | nil => simp [kidsOf] at h
  | node a kids rest hk hr =>
    have hn : (a.1 :: (ids kids ++ ids rest)).Nodup := by
      simpa [ids, Forest.labels, List.map_append] using hnodup
    obtain ⟨_, htail⟩ := List.nodup_cons.mp hn
    obtain ⟨hkn, hrn, _⟩ := List.nodup_append.mp htail
    by_cases hp : a.1 = parent
    · simp [kidsOf, hp] at h
      subst xs
      exact rootIds_nodup kids hkn
    · cases hc : kidsOf kids parent with
      | some ys =>
        simp [kidsOf, hp, hc] at h
        subst xs
        exact hk hkn ys hc
      | none =>
        have hrest : kidsOf rest parent = some xs := by
          simpa [kidsOf, hp, hc] using h
        exact hr hrn xs hrest

theorem idxOf_node_kids (a : NodeId × Host.Props)
    (kids rest : HostForest) (id : NodeId)
    (hnodup : (ids (.node a kids rest)).Nodup)
    (hm : id ∈ ids kids) :
    (ids (.node a kids rest)).idxOf id = (ids kids).idxOf id + 1 := by
  have hn : (a.1 :: (ids kids ++ ids rest)).Nodup := by
    simpa [ids, Forest.labels, List.map_append] using hnodup
  have hneq : a.1 ≠ id := by
    intro heq
    exact (List.nodup_cons.mp hn).1
      (List.mem_append.mpr (Or.inl (heq ▸ hm)))
  have hids : ids (.node a kids rest) = a.1 :: (ids kids ++ ids rest) := by
    simp [ids, Forest.labels, List.map_append]
  rw [hids]
  simp [List.idxOf_cons, List.idxOf_append, hneq, hm]

theorem idxOf_node_rest (a : NodeId × Host.Props)
    (kids rest : HostForest) (id : NodeId)
    (hnodup : (ids (.node a kids rest)).Nodup)
    (hm : id ∈ ids rest) :
    (ids (.node a kids rest)).idxOf id =
      (ids rest).idxOf id + (ids kids).length + 1 := by
  have hn : (a.1 :: (ids kids ++ ids rest)).Nodup := by
    simpa [ids, Forest.labels, List.map_append] using hnodup
  obtain ⟨hhead, htail⟩ := List.nodup_cons.mp hn
  obtain ⟨_, _, hdisj⟩ := List.nodup_append.mp htail
  have hneq : a.1 ≠ id := by
    intro heq
    exact hhead (List.mem_append.mpr (Or.inr (heq ▸ hm)))
  have hnot : id ∉ ids kids := by
    intro hkid
    exact (hdisj id hkid id hm) rfl
  have hids : ids (.node a kids rest) = a.1 :: (ids kids ++ ids rest) := by
    simp [ids, Forest.labels, List.map_append]
  rw [hids]
  simp [List.idxOf_cons, List.idxOf_append, hneq, hnot]

theorem idxOf_directEdge_lt (f : HostForest) (parent child : NodeId)
    (hnodup : f.ids.Nodup) (h : DirectEdge f parent child) :
    f.ids.idxOf parent < f.ids.idxOf child := by
  induction f with
  | nil => cases h
  | node a kids rest hk hr =>
    have hn : (a.1 :: (ids kids ++ ids rest)).Nodup := by
      simpa [ids, Forest.labels, List.map_append] using hnodup
    obtain ⟨_, htail⟩ := List.nodup_cons.mp hn
    obtain ⟨hkn, hrn, _⟩ := List.nodup_append.mp htail
    rcases h with hhead | hkids | hrest
    · have hchild := mem_ids_of_mem_rootIds kids child hhead.2
      have hc := idxOf_node_kids a kids rest child hnodup hchild
      have hroot : (ids (.node a kids rest)).idxOf a.1 = 0 := by
        simp [ids, Forest.labels, List.map_append]
      rw [← hhead.1, hroot, hc]
      omega
    · have hp := directEdge_parent_mem kids parent child hkids
      have hc := directEdge_child_mem kids parent child hkids
      have hpIdx := idxOf_node_kids a kids rest parent hnodup hp
      have hcIdx := idxOf_node_kids a kids rest child hnodup hc
      rw [hpIdx, hcIdx]
      exact Nat.add_lt_add_right (hk hkn hkids) 1
    · have hp := directEdge_parent_mem rest parent child hrest
      have hc := directEdge_child_mem rest parent child hrest
      have hpIdx := idxOf_node_rest a kids rest parent hnodup hp
      have hcIdx := idxOf_node_rest a kids rest child hnodup hc
      rw [hpIdx, hcIdx]
      have hlt := hr hrn hrest
      omega

def Ranked (rank : NodeId → Nat) (f : HostForest) : Prop :=
  ∀ parent child, DirectEdge f parent child → rank parent < rank child

theorem ranked_root_le (f : HostForest) (rank : NodeId → Nat)
    (hrank : Ranked rank f) (id : NodeId) (hmem : id ∈ f.ids) :
    ∃ root, root ∈ f.rootIds ∧ rank root ≤ rank id := by
  induction f with
  | nil => simp [HostForest.ids, Forest.labels] at hmem
  | node a kids rest hk hr =>
    have hm : id ∈ a.1 :: (ids kids ++ ids rest) := by
      simpa [ids, Forest.labels, List.map_append] using hmem
    rcases List.mem_cons.mp hm with hhead | htail
    · subst id
      exact ⟨a.1, by simp [rootIds], Nat.le_refl _⟩
    · rcases List.mem_append.mp htail with hkid | hrest
      · have hkr : Ranked rank kids := by
          intro p c hedge
          exact hrank p c (by simp [DirectEdge, hedge])
        obtain ⟨r, hroot, hle⟩ := hk hkr hkid
        have hedge : DirectEdge (.node a kids rest) a.1 r := by
          simp [DirectEdge, hroot]
        have hlt := hrank a.1 r hedge
        exact ⟨a.1, by simp [rootIds], by omega⟩
      · have hrr : Ranked rank rest := by
          intro p c hedge
          exact hrank p c (by simp [DirectEdge, hedge])
        obtain ⟨r, hroot, hle⟩ := hr hrr hrest
        exact ⟨r, by simp [rootIds, hroot], hle⟩

theorem ranked_detach_single (f remaining single : HostForest)
    (id : NodeId) (rank : NodeId → Nat)
    (hdet : f.detach id = some (remaining, single))
    (hrank : Ranked rank f) : Ranked rank single := by
  induction f generalizing remaining single with
  | nil => simp [HostForest.detach_nil] at hdet
  | node a kids rest hk hr =>
    by_cases hid : a.1 = id
    · simp [HostForest.detach_node, hid] at hdet
      rcases hdet with ⟨rfl, rfl⟩
      intro p c hedge
      rcases hedge with hhead | hkids
      · exact hrank p c (by simp [DirectEdge, hhead])
      · rcases hkids with hkid | hnil
        · exact hrank p c (by simp [DirectEdge, hkid])
        · cases hnil
    · cases hc : HostForest.detach kids id with
      | some pair =>
        obtain ⟨newKids, cut⟩ := pair
        simp [HostForest.detach_node, hid, hc] at hdet
        rcases hdet with ⟨rfl, rfl⟩
        have hkr : Ranked rank kids := by
          intro p c hedge
          exact hrank p c (by simp [DirectEdge, hedge])
        exact hk newKids cut hc hkr
      | none =>
        cases hs : HostForest.detach rest id with
        | none => simp [HostForest.detach_node, hid, hc, hs] at hdet
        | some pair =>
          obtain ⟨newRest, cut⟩ := pair
          simp [HostForest.detach_node, hid, hc, hs] at hdet
          rcases hdet with ⟨rfl, rfl⟩
          have hrr : Ranked rank rest := by
            intro p c hedge
            exact hrank p c (by simp [DirectEdge, hedge])
          exact hr newRest cut hs hrr

theorem directEdge_detach_single_sub (f remaining single : HostForest)
    (id parent child : NodeId)
    (hdet : f.detach id = some (remaining, single))
    (hedge : DirectEdge single parent child) :
    DirectEdge f parent child := by
  induction f generalizing remaining single with
  | nil => simp [HostForest.detach_nil] at hdet
  | node a kids rest hk hr =>
    by_cases hid : a.1 = id
    · simp [HostForest.detach_node, hid] at hdet
      rcases hdet with ⟨rfl, rfl⟩
      rcases hedge with hhead | htail
      · exact Or.inl hhead
      · rcases htail with hkids | hnil
        · exact Or.inr (Or.inl hkids)
        · cases hnil
    · cases hc : HostForest.detach kids id with
      | some pair =>
        obtain ⟨newKids, cut⟩ := pair
        simp [HostForest.detach_node, hid, hc] at hdet
        rcases hdet with ⟨rfl, rfl⟩
        exact Or.inr (Or.inl (hk newKids cut hc hedge))
      | none =>
        cases hs : HostForest.detach rest id with
        | none => simp [HostForest.detach_node, hid, hc, hs] at hdet
        | some pair =>
          obtain ⟨newRest, cut⟩ := pair
          simp [HostForest.detach_node, hid, hc, hs] at hdet
          rcases hdet with ⟨rfl, rfl⟩
          exact Or.inr (Or.inr (hr newRest cut hs hedge))

theorem directEdge_detach_remaining_sub (f remaining single : HostForest)
    (id parent child : NodeId)
    (hnodup : f.ids.Nodup)
    (hdet : f.detach id = some (remaining, single))
    (hedge : DirectEdge remaining parent child) :
    DirectEdge f parent child := by
  induction f generalizing remaining single with
  | nil => simp [HostForest.detach_nil] at hdet
  | node a kids rest hk hr =>
    have hn : (a.1 :: (ids kids ++ ids rest)).Nodup := by
      simpa [ids, Forest.labels, List.map_append] using hnodup
    obtain ⟨_, htail⟩ := List.nodup_cons.mp hn
    obtain ⟨hkn, hrn, _⟩ := List.nodup_append.mp htail
    by_cases hid : a.1 = id
    · simp [HostForest.detach_node, hid] at hdet
      rcases hdet with ⟨rfl, rfl⟩
      exact Or.inr (Or.inr hedge)
    · cases hc : HostForest.detach kids id with
      | some pair =>
        obtain ⟨newKids, cut⟩ := pair
        simp [HostForest.detach_node, hid, hc] at hdet
        rcases hdet with ⟨rfl, rfl⟩
        rcases hedge with hhead | hkids | hrest
        · have hroots := HostForest.rootIds_detach_erase kids newKids cut
            id hkn hc
          rw [hroots] at hhead
          exact Or.inl ⟨hhead.1, List.mem_of_mem_erase hhead.2⟩
        · exact Or.inr (Or.inl (hk newKids cut hkn hc hkids))
        · exact Or.inr (Or.inr hrest)
      | none =>
        cases hs : HostForest.detach rest id with
        | none => simp [HostForest.detach_node, hid, hc, hs] at hdet
        | some pair =>
          obtain ⟨newRest, cut⟩ := pair
          simp [HostForest.detach_node, hid, hc, hs] at hdet
          rcases hdet with ⟨rfl, rfl⟩
          rcases hedge with hhead | hkids | hrest
          · exact Or.inl hhead
          · exact Or.inr (Or.inl hkids)
          · exact Or.inr (Or.inr (hr newRest cut hrn hs hrest))

theorem detach_parent_outside_of_target_edges
    (current target remaining single : HostForest)
    (id parent : NodeId)
    (hnodupTarget : target.ids.Nodup)
    (hedges : ∀ p c, DirectEdge current p c → DirectEdge target p c)
    (htarget : DirectEdge target parent id)
    (hdet : current.detach id = some (remaining, single)) :
    parent ∉ single.ids := by
  intro hparent
  let rank : NodeId → Nat := fun x => target.ids.idxOf x
  have hcurrent : Ranked rank current := by
    intro p c hedge
    exact idxOf_directEdge_lt target p c hnodupTarget (hedges p c hedge)
  have hsingle := ranked_detach_single current remaining single id rank hdet hcurrent
  obtain ⟨root, hroot, hle⟩ :=
    ranked_root_le single rank hsingle parent hparent
  obtain ⟨props, kids, hcut⟩ :=
    HostForest.detach_single_root current remaining single id hdet
  have hrootId : root = id := by
    rw [hcut] at hroot
    simpa [HostForest.rootIds] using hroot
  have hlt := idxOf_directEdge_lt target parent id hnodupTarget htarget
  dsimp [rank] at hle
  rw [hrootId] at hle
  omega
theorem parentOf_go_directEdge (f : HostForest) (parent child : NodeId)
    (initial : Option NodeId) (hnodup : f.ids.Nodup)
    (hedge : DirectEdge f parent child) :
    parentOf.go child initial f = some (some parent) := by
  induction f generalizing initial with
  | nil => cases hedge
  | node a kids rest hk hr =>
    have hn : (a.1 :: (HostForest.ids kids ++ HostForest.ids rest)).Nodup := by
      simpa [HostForest.ids, Forest.labels, List.map_append] using hnodup
    obtain ⟨hrootNot, htail⟩ := List.nodup_cons.mp hn
    obtain ⟨hkn, hrn, hdisj⟩ := List.nodup_append.mp htail
    rcases hedge with hhead | hkids | hrest
    · have hchild := mem_ids_of_mem_rootIds kids child hhead.2
      have hneq : a.1 ≠ child := by
        intro heq
        exact hrootNot (List.mem_append.mpr (Or.inl (heq ▸ hchild)))
      have hgo := parentOf_go_root kids child (some a.1) hkn hhead.2
      have hparent : a.1 = parent := hhead.1
      subst parent
      simp [parentOf.go, hneq, hgo]
    · have hchild := directEdge_child_mem kids parent child hkids
      have hneq : a.1 ≠ child := by
        intro heq
        exact hrootNot (List.mem_append.mpr (Or.inl (heq ▸ hchild)))
      have hgo := hk (some a.1) hkn hkids
      simp [parentOf.go, hneq, hgo]
    · have hchild := directEdge_child_mem rest parent child hrest
      have hneq : a.1 ≠ child := by
        intro heq
        exact hrootNot (List.mem_append.mpr (Or.inr (heq ▸ hchild)))
      have hkidsNot : child ∉ HostForest.ids kids := by
        intro hm
        exact (hdisj child hm child hchild) rfl
      have hnone := parentOf_go_absent kids child (some a.1) hkidsNot
      have hgo := hr initial hrn hrest
      simp [parentOf.go, hneq, hnone, hgo]

theorem parentOf_directEdge (f : HostForest) (parent child : NodeId)
    (hnodup : f.ids.Nodup) (h : DirectEdge f parent child) :
    f.parentOf child = some (some parent) :=
  parentOf_go_directEdge f parent child none hnodup h

theorem parentOf_root (f : HostForest) (child : NodeId)
    (hnodup : f.ids.Nodup) (h : child ∈ f.rootIds) :
    f.parentOf child = some none :=
  parentOf_go_root f child none hnodup h

theorem root_not_in_kids (f : HostForest) (q id : NodeId)
    (xs : List NodeId) (hnodup : f.ids.Nodup)
    (hroot : id ∈ f.rootIds) (hk : f.kidsOf q = some xs) :
    id ∉ xs := by
  intro hm
  have hedge := directEdge_of_kidsOf_mem f q id xs hk hm
  have hparent := parentOf_directEdge f q id hnodup hedge
  have hnone := parentOf_root f id hnodup hroot
  rw [hnone] at hparent
  cases hparent

theorem other_parent_not_in_kids (f : HostForest) (p q id : NodeId)
    (xs : List NodeId) (hnodup : f.ids.Nodup)
    (hedge : DirectEdge f p id) (hneq : q ≠ p)
    (hk : f.kidsOf q = some xs) : id ∉ xs := by
  intro hm
  have hedge' := directEdge_of_kidsOf_mem f q id xs hk hm
  have hp := parentOf_directEdge f p id hnodup hedge
  have hq := parentOf_directEdge f q id hnodup hedge'
  rw [hp] at hq
  have heq : q = p := Option.some.inj (Option.some.inj hq.symm)
  exact hneq heq

theorem nonroot_has_edge (f : HostForest) (id : NodeId)
    (hmem : id ∈ f.ids) (hnot : id ∉ f.rootIds) :
    ∃ p, DirectEdge f p id := by
  induction f with
  | nil => simp [ids, Forest.labels] at hmem
  | node a kids rest hk hr =>
    have hm : id = a.1 ∨ id ∈ ids kids ∨ id ∈ ids rest := by
      simpa [ids, Forest.labels, List.map_append] using hmem
    have hne : id ≠ a.1 := by
      intro heq
      exact hnot (by simp [rootIds, heq])
    rcases hm with hroot | hkids | hrest
    · exact False.elim (hne hroot)
    · by_cases hkidRoot : id ∈ rootIds kids
      · exact ⟨a.1, by simp [DirectEdge, hkidRoot]⟩
      · obtain ⟨p, hp⟩ := hk hkids hkidRoot
        exact ⟨p, by simp [DirectEdge, hp]⟩
    · have hrestNot : id ∉ rootIds rest := by
        intro hrootRest
        exact hnot (by simp [rootIds, hrootRest])
      obtain ⟨p, hp⟩ := hr hrest hrestNot
      exact ⟨p, by simp [DirectEdge, hp]⟩

def KeptClosed (old new : HostForest) : Prop :=
  match old with
  | .nil => True
  | .node a kids rest =>
      (new.contains a.1 = false →
        ∀ id ∈ HostForest.ids kids, new.contains id = false) ∧
      KeptClosed kids new ∧ KeptClosed rest new

theorem root_kept_of_any_kept (f new : HostForest)
    (hclose : ∀ parent child, DirectEdge f parent child →
      new.contains child = true → new.contains parent = true)
    (id : NodeId) (hmem : id ∈ f.ids) (hkeep : new.contains id = true) :
    ∃ root, root ∈ f.rootIds ∧ new.contains root = true := by
  induction f with
  | nil => simp [HostForest.ids, Forest.labels] at hmem
  | node a kids rest hk hr =>
    have hkclose : ∀ parent child, DirectEdge kids parent child →
        new.contains child = true → new.contains parent = true := by
      intro parent child hedge hchild
      exact hclose parent child (by simp [DirectEdge, hedge]) hchild
    have hrclose : ∀ parent child, DirectEdge rest parent child →
        new.contains child = true → new.contains parent = true := by
      intro parent child hedge hchild
      exact hclose parent child (by simp [DirectEdge, hedge]) hchild
    have hm : id ∈ a.1 :: (HostForest.ids kids ++ HostForest.ids rest) := by
      simpa [HostForest.ids, Forest.labels, List.map_append] using hmem
    rcases List.mem_cons.mp hm with heq | htail
    · subst id
      exact ⟨a.1, by simp [HostForest.rootIds], hkeep⟩
    · rcases List.mem_append.mp htail with hkid | hrest
      · obtain ⟨childRoot, hroot, hrootKeep⟩ := hk hkclose hkid
        have hparent := hclose a.1 childRoot
          (by simp [DirectEdge, hroot]) hrootKeep
        exact ⟨a.1, by simp [HostForest.rootIds], hparent⟩
      · obtain ⟨root, hroot, hrootKeep⟩ := hr hrclose hrest
        exact ⟨root, by simp [HostForest.rootIds, hroot], hrootKeep⟩

theorem keptClosed_of_edges (f new : HostForest)
    (hclose : ∀ parent child, DirectEdge f parent child →
      new.contains child = true → new.contains parent = true) :
    KeptClosed f new := by
  induction f with
  | nil => trivial
  | node a kids rest hk hr =>
    have hkclose : ∀ parent child, DirectEdge kids parent child →
        new.contains child = true → new.contains parent = true := by
      intro parent child hedge hchild
      exact hclose parent child (by simp [DirectEdge, hedge]) hchild
    have hrclose : ∀ parent child, DirectEdge rest parent child →
        new.contains child = true → new.contains parent = true := by
      intro parent child hedge hchild
      exact hclose parent child (by simp [DirectEdge, hedge]) hchild
    refine ⟨?_, hk hkclose, hr hrclose⟩
    intro habs id hmem
    by_cases hkeep : new.contains id = true
    · obtain ⟨childRoot, hroot, hrootKeep⟩ :=
        root_kept_of_any_kept kids new hkclose id hmem hkeep
      have hp := hclose a.1 childRoot (by simp [DirectEdge, hroot]) hrootKeep
      simp [habs] at hp
    · cases h : new.contains id <;> simp_all

def kindOf (f : HostForest) (id : NodeId) : Option Host.Kind :=
  (f.propsOf id).map Host.Props.kind

/-- Forest observations are recursive; labels alone do not express placement. -/
def ObsEq (a b : HostForest) : Prop :=
  rootIds a = rootIds b ∧
  (∀ id, kidsOf a id = kidsOf b id) ∧
  (∀ id, propsOf a id = propsOf b id)

end HostForest


end Lakeport.Host.Renderer
