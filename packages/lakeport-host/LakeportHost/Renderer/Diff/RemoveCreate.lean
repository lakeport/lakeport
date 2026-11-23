import LakeportHost.Renderer.Diff.Forest

namespace Lakeport.Host.Renderer
open HostForest

/-- The Layer A reconciliation relation required by this diff. It refers only
    to structure, stable identity, kind, allocation, and the fresh frontier. -/
def Compatible (old new : HState) : Prop :=
  HostForest.valid old ∧ HostForest.valid new ∧
  old.epoch = new.epoch ∧ old.capacity = new.capacity ∧
  old.nextId ≤ new.nextId ∧
  (∀ id, old.forest.contains id = true → new.forest.contains id = true →
    old.forest.parentOf id = new.forest.parentOf id ∧
    old.forest.kindOf id = new.forest.kindOf id) ∧
  ((new.forest.ids.filter (fun id => !(old.forest.contains id))).map NodeId.serial) =
    List.range' old.nextId (new.nextId - old.nextId)

theorem compatible_keptClosed (old new : HState)
    (hc : Compatible old new) : HostForest.KeptClosed old.forest new.forest := by
  rcases hc with ⟨hvold, _, _, _, _, hcommon, _⟩
  apply HostForest.keptClosed_of_edges
  intro parent child hedge hchild
  have hmem := HostForest.directEdge_child_mem old.forest parent child hedge
  have hold : old.forest.contains child = true := by
    simpa [HostForest.contains] using hmem
  have hparentOld := HostForest.parentOf_directEdge old.forest parent child hvold.2.1 hedge
  have hparentNew := (hcommon child hold hchild).1
  rw [hparentOld] at hparentNew
  exact HostForest.parentOf_parent_contains new.forest child parent hparentNew.symm

theorem compatible_fresh_serials (old new : HState)
    (hc : Compatible old new) :
    ((new.forest.labels.filter (fun a => !(old.forest.contains a.1))).map
      (fun a => a.1.serial)) =
      List.range' old.nextId (new.nextId - old.nextId) := by
  have h := hc.2.2.2.2.2.2
  simpa [HostForest.ids, List.filter_map, List.map_map,
    Function.comp_def] using h

/-- Removing the highest absent node also removes its absent descendants. -/
def removeAbsent (old : HostForest) (new : HostForest) : List Host.Op :=
  match old with
  | .nil => []
  | .node (id, _) kids rest =>
      (if new.contains id then removeAbsent kids new else [.remove id]) ++
      removeAbsent rest new

theorem removeAbsent_only_absent (old new : HostForest) (op : Host.Op)
    (h : op ∈ removeAbsent old new) :
    ∃ id, op = .remove id ∧ new.contains id = false ∧ id ∈ old.ids := by
  induction old with
  | nil => simp [removeAbsent] at h
  | node a kids rest hk hr =>
    simp only [removeAbsent] at h
    rcases List.mem_append.mp h with hfirst | hrest
    · by_cases hkeep : new.contains a.1 = true
      · simp [hkeep] at hfirst
        obtain ⟨id, hop, habs, hmem⟩ := hk hfirst
        have hwhole : id ∈ a.1 :: (HostForest.ids kids ++ HostForest.ids rest) :=
          List.mem_cons.mpr (Or.inr (List.mem_append.mpr (Or.inl hmem)))
        exact ⟨id, hop, habs,
          by simpa [HostForest.ids, Forest.labels, List.map_append] using hwhole⟩
      · have habs : new.contains a.1 = false := by cases hx : new.contains a.1 <;> simp_all
        simp [habs] at hfirst
        subst op
        exact ⟨a.1, rfl, habs, by simp [HostForest.ids, Forest.labels]⟩
    · obtain ⟨id, hop, habs, hmem⟩ := hr hrest
      have hwhole : id ∈ a.1 :: (HostForest.ids kids ++ HostForest.ids rest) :=
        List.mem_cons.mpr (Or.inr (List.mem_append.mpr (Or.inr hmem)))
      exact ⟨id, hop, habs,
        by simpa [HostForest.ids, Forest.labels, List.map_append] using hwhole⟩

def removeAbsentIds (old new : HostForest) : List NodeId :=
  match old with
  | .nil => []
  | .node (id, _) kids rest =>
      (if new.contains id then removeAbsentIds kids new else [id]) ++
      removeAbsentIds rest new

def trim (old new : HostForest) : HostForest :=
  match old with
  | .nil => .nil
  | .node a kids rest =>
      if new.contains a.1 then .node a (trim kids new) (trim rest new)
      else trim rest new

theorem mem_rootIds_trim (old new : HostForest) (id : NodeId)
    (h : id ∈ (trim old new).rootIds) : id ∈ old.rootIds := by
  induction old with
  | nil => simp [trim, rootIds] at h
  | node a kids rest hk hr =>
    by_cases hc : new.contains a.1 = true
    · simp [trim, hc, rootIds] at h ⊢
      rcases h with hroot | hrest
      · exact Or.inl hroot
      · exact Or.inr (hr hrest)
    · have hf : new.contains a.1 = false := by
        cases hx : new.contains a.1 <;> simp_all
      simp [trim, hf] at h
      simp [rootIds, hr h]

theorem directEdge_trim_sub (old new : HostForest)
    (parent child : NodeId)
    (h : DirectEdge (trim old new) parent child) :
    DirectEdge old parent child := by
  induction old with
  | nil => simp [trim, DirectEdge] at h
  | node a kids rest hk hr =>
    by_cases hc : new.contains a.1 = true
    · simp [trim, hc, DirectEdge] at h
      rcases h with hhead | hkids | hrest
      · exact Or.inl ⟨hhead.1,
          mem_rootIds_trim kids new child hhead.2⟩
      · exact Or.inr (Or.inl (hk hkids))
      · exact Or.inr (Or.inr (hr hrest))
    · have hf : new.contains a.1 = false := by
        cases hx : new.contains a.1 <;> simp_all
      have hrest : DirectEdge rest parent child := by
        exact hr (by simpa [trim, hf] using h)
      exact Or.inr (Or.inr hrest)

theorem mem_labels_trim (old new : HostForest) (a : NodeId × Host.Props)
    (h : a ∈ Forest.labels (trim old new)) :
    a ∈ Forest.labels old := by
  induction old with
  | nil => simp [trim, Forest.labels] at h
  | node b kids rest hk hr =>
    by_cases hc : new.contains b.1 = true
    · simp [trim, hc, Forest.labels] at h ⊢
      rcases h with hhead | hk' | hr'
      · exact Or.inl hhead
      · exact Or.inr (Or.inl (hk hk'))
      · exact Or.inr (Or.inr (hr hr'))
    · have hf : new.contains b.1 = false := by cases hx : new.contains b.1 <;> simp_all
      simp [trim, hf] at h
      simp [Forest.labels, hr h]

theorem ids_trim_eq_filter (old new : HostForest)
    (hc : HostForest.KeptClosed old new) :
    (HostForest.ids (trim old new)) =
      old.ids.filter (fun id => new.contains id) := by
  induction old with
  | nil => rfl
  | node a kids rest hk hr =>
    rcases hc with ⟨hdesc, hkc, hrc⟩
    have hkids := hk hkc
    have hrest := hr hrc
    simp only [HostForest.ids] at hkids hrest
    by_cases hkeep : new.contains a.1 = true
    · simp [trim, hkeep, HostForest.ids, Forest.labels,
        List.map_append, List.filter_append, hkids, hrest]
    · have habs : new.contains a.1 = false := by cases hx : new.contains a.1 <;> simp_all
      have hempty : (HostForest.ids kids).filter (fun id => new.contains id) = [] := by
        apply List.filter_eq_nil_iff.mpr
        intro id hid
        simp [hdesc habs id hid]
      simp only [HostForest.ids] at hempty
      simp [trim, habs, HostForest.ids, Forest.labels,
        List.map_append, List.filter_append, hrest, hempty]

theorem compatible_trim_ids (old new : HState) (hc : Compatible old new) :
    HostForest.ids (trim old.forest new.forest) =
      old.forest.ids.filter (fun id => new.forest.contains id) :=
  ids_trim_eq_filter old.forest new.forest (compatible_keptClosed old new hc)

def foldPrune (f : HostForest) : List NodeId → HostForest
  | [] => f
  | id :: ids => foldPrune (f.prune id) ids

def pruneBatch (f : HostForest) : List NodeId → Option HostForest
  | [] => some f
  | id :: ids =>
      if f.contains id then pruneBatch (f.prune id) ids else none

theorem pruneBatch_append (f : HostForest) (xs ys : List NodeId) :
    pruneBatch f (xs ++ ys) = (pruneBatch f xs).bind (fun mid => pruneBatch mid ys) := by
  induction xs generalizing f with
  | nil => rfl
  | cons id ids ih =>
    simp only [List.cons_append, pruneBatch]
    cases h : f.contains id with
    | false => simp [h, Option.bind]
    | true => simpa [h, Option.bind] using ih (f.prune id)

theorem contains_child_frame (a : NodeId × Host.Props)
    (kids rest : HostForest) (id : NodeId)
    (hroot : a.1 ≠ id) (hrest : id ∉ rest.ids) :
    HostForest.contains (.node a kids rest) id = kids.contains id := by
  have hfalse : (id == a.1) = false := by
    by_cases h : id = a.1
    · exact False.elim (hroot h.symm)
    · simpa [h]
  have hrest' : id ∉ List.map Prod.fst (Forest.labels rest) := hrest
  simp only [HostForest.contains, HostForest.ids, Forest.labels,
    List.map_cons, List.map_append]
  simp [hfalse, List.mem_append, hrest']

theorem contains_sibling_frame (a : NodeId × Host.Props)
    (kids rest : HostForest) (id : NodeId)
    (hroot : a.1 ≠ id) (hkids : id ∉ kids.ids) :
    HostForest.contains (.node a kids rest) id = rest.contains id := by
  have hfalse : (id == a.1) = false := by
    by_cases h : id = a.1
    · exact False.elim (hroot h.symm)
    · simpa [h]
  have hkids' : id ∉ List.map Prod.fst (Forest.labels kids) := hkids
  simp only [HostForest.contains, HostForest.ids, Forest.labels,
    List.map_cons, List.map_append]
  simp [hfalse, List.mem_append, hkids']

theorem pruneBatch_child_frame (a : NodeId × Host.Props)
    (kids rest : HostForest) (xs : List NodeId)
    (hroot : ∀ id ∈ xs, a.1 ≠ id)
    (hrest : ∀ id ∈ xs, id ∉ rest.ids) :
    pruneBatch (.node a kids rest) xs =
      (pruneBatch kids xs).map (fun k => .node a k rest) := by
  induction xs generalizing kids with
  | nil => rfl
  | cons id ids ih =>
    have hr := hroot id (by simp)
    have hs := hrest id (by simp)
    have hrt : ∀ x ∈ ids, a.1 ≠ x := by
      intro x hx; exact hroot x (by simp [hx])
    have hst : ∀ x ∈ ids, x ∉ rest.ids := by
      intro x hx; exact hrest x (by simp [hx])
    simp only [pruneBatch]
    rw [contains_child_frame a kids rest id hr hs]
    cases hc : kids.contains id with
    | false => simp [hc]
    | true =>
      simp only [hc, ↓reduceIte]
      rw [HostForest.prune_child_frame a kids rest id hr hs]
      exact ih (kids.prune id) hrt hst

theorem pruneBatch_sibling_frame (a : NodeId × Host.Props)
    (kids rest : HostForest) (xs : List NodeId)
    (hroot : ∀ id ∈ xs, a.1 ≠ id)
    (hkids : ∀ id ∈ xs, id ∉ kids.ids) :
    pruneBatch (.node a kids rest) xs =
      (pruneBatch rest xs).map (fun r => .node a kids r) := by
  induction xs generalizing rest with
  | nil => rfl
  | cons id ids ih =>
    have hr := hroot id (by simp)
    have hs := hkids id (by simp)
    have hrt : ∀ x ∈ ids, a.1 ≠ x := by
      intro x hx; exact hroot x (by simp [hx])
    have hst : ∀ x ∈ ids, x ∉ kids.ids := by
      intro x hx; exact hkids x (by simp [hx])
    simp only [pruneBatch]
    rw [contains_sibling_frame a kids rest id hr hs]
    cases hc : rest.contains id with
    | false => simp [hc]
    | true =>
      simp only [hc, ↓reduceIte]
      rw [HostForest.prune_sibling_frame a kids rest id hr hs]
      exact ih (rest.prune id) hrt hst

theorem foldPrune_append (f : HostForest) (xs ys : List NodeId) :
    foldPrune f (xs ++ ys) = foldPrune (foldPrune f xs) ys := by
  induction xs generalizing f with
  | nil => rfl
  | cons x xs ih => simpa [foldPrune] using ih (f.prune x)

theorem ids_trim_sublist (old new : HostForest) :
    (HostForest.ids (trim old new)).Sublist old.ids := by
  induction old with
  | nil => exact List.Sublist.refl []
  | node a kids rest hk hr =>
    by_cases h : new.contains a.1 = true
    · have ht := List.Sublist.cons_cons a.1 (List.Sublist.append hk hr)
      simpa [trim, h, HostForest.ids, Forest.labels, List.map_append] using ht
    · have hf : new.contains a.1 = false := by cases hx : new.contains a.1 <;> simp_all
      have ht := (hr.trans
        (List.sublist_append_right (HostForest.ids kids) (HostForest.ids rest))).trans
          (List.Sublist.cons a.1 (List.Sublist.refl _))
      simpa [trim, hf, HostForest.ids, Forest.labels, List.map_append] using ht

theorem foldPrune_child_frame (a : NodeId × Host.Props)
    (kids rest : HostForest) (xs : List NodeId)
    (hroot : ∀ id ∈ xs, a.1 ≠ id)
    (hrest : ∀ id ∈ xs, id ∉ rest.ids) :
    foldPrune (.node a kids rest) xs = .node a (foldPrune kids xs) rest := by
  induction xs generalizing kids with
  | nil => rfl
  | cons id ids ih =>
    have hr := hroot id (by simp)
    have hs := hrest id (by simp)
    have hrt : ∀ x ∈ ids, a.1 ≠ x := by
      intro x hx; exact hroot x (by simp [hx])
    have hst : ∀ x ∈ ids, x ∉ rest.ids := by
      intro x hx; exact hrest x (by simp [hx])
    simp only [foldPrune]
    rw [HostForest.prune_child_frame a kids rest id hr hs]
    exact ih (kids.prune id) hrt hst

theorem foldPrune_sibling_frame (a : NodeId × Host.Props)
    (kids rest : HostForest) (xs : List NodeId)
    (hroot : ∀ id ∈ xs, a.1 ≠ id)
    (hkids : ∀ id ∈ xs, id ∉ kids.ids) :
    foldPrune (.node a kids rest) xs = .node a kids (foldPrune rest xs) := by
  induction xs generalizing rest with
  | nil => rfl
  | cons id ids ih =>
    have hr := hroot id (by simp)
    have hs := hkids id (by simp)
    have hrt : ∀ x ∈ ids, a.1 ≠ x := by
      intro x hx; exact hroot x (by simp [hx])
    have hst : ∀ x ∈ ids, x ∉ kids.ids := by
      intro x hx; exact hkids x (by simp [hx])
    simp only [foldPrune]
    rw [HostForest.prune_sibling_frame a kids rest id hr hs]
    exact ih (rest.prune id) hrt hst

theorem removeAbsent_eq_map (old new : HostForest) :
    removeAbsent old new = (removeAbsentIds old new).map Host.Op.remove := by
  induction old with
  | nil => rfl
  | node a kids rest hk hr =>
    by_cases h : new.contains a.1 = true
    · simp [removeAbsent, removeAbsentIds, h, hk, hr, List.map_append]
    · have hf : new.contains a.1 = false := by cases hx : new.contains a.1 <;> simp_all
      simp [removeAbsent, removeAbsentIds, hf, hr, List.map_append]

theorem removeAbsentIds_sublist (old new : HostForest) :
    (removeAbsentIds old new).Sublist old.ids := by
  induction old with
  | nil => exact List.Sublist.refl []
  | node a kids rest hk hr =>
    by_cases h : new.contains a.1 = true
    · have hsub := List.Sublist.append hk hr
      have hfull := List.Sublist.cons a.1 hsub
      simpa [removeAbsentIds, HostForest.ids, Forest.labels,
        List.map_append, h] using hfull
    · have hf : new.contains a.1 = false := by cases hx : new.contains a.1 <;> simp_all
      have htail := hr.trans
        (List.sublist_append_right (HostForest.ids kids) (HostForest.ids rest))
      have hfull := List.Sublist.cons_cons a.1 htail
      simpa [removeAbsentIds, HostForest.ids, Forest.labels,
        List.map_append, hf] using hfull

theorem removeAbsentIds_nodup (old new : HostForest)
    (h : old.ids.Nodup) : (removeAbsentIds old new).Nodup :=
  (removeAbsentIds_sublist old new).nodup h

theorem foldPrune_removeAbsentIds_eq_trim (old new : HostForest)
    (hnodup : old.ids.Nodup) :
    foldPrune old (removeAbsentIds old new) = trim old new := by
  induction old with
  | nil => rfl
  | node a kids rest hk hr =>
    have hn : (a.1 :: (HostForest.ids kids ++ HostForest.ids rest)).Nodup := by
      simpa [HostForest.ids, Forest.labels, List.map_append] using hnodup
    obtain ⟨hroot, hboth⟩ := List.nodup_cons.mp hn
    obtain ⟨hkn, hrn, hdisj⟩ := List.nodup_append.mp hboth
    have hrootKids : ∀ id ∈ removeAbsentIds kids new, a.1 ≠ id := by
      intro id hid
      have hm := (removeAbsentIds_sublist kids new).subset hid
      intro heq
      exact hroot (List.mem_append.mpr (Or.inl (heq ▸ hm)))
    have hrestKids : ∀ id ∈ removeAbsentIds kids new,
        id ∉ HostForest.ids rest := by
      intro id hid hmem
      have hm := (removeAbsentIds_sublist kids new).subset hid
      exact (hdisj id hm id hmem) rfl
    have hrootRest : ∀ id ∈ removeAbsentIds rest new, a.1 ≠ id := by
      intro id hid
      have hm := (removeAbsentIds_sublist rest new).subset hid
      intro heq
      exact hroot (List.mem_append.mpr (Or.inr (heq ▸ hm)))
    have hkidsRest : ∀ id ∈ removeAbsentIds rest new,
        id ∉ HostForest.ids (trim kids new) := by
      intro id hid hmem
      have hmrest := (removeAbsentIds_sublist rest new).subset hid
      have hmkids := (ids_trim_sublist kids new).subset hmem
      exact (hdisj id hmkids id hmrest) rfl
    by_cases hkeep : new.contains a.1 = true
    · simp only [removeAbsentIds, hkeep, ↓reduceIte, trim]
      rw [foldPrune_append]
      rw [foldPrune_child_frame a kids rest _ hrootKids hrestKids]
      rw [hk hkn]
      rw [foldPrune_sibling_frame a (trim kids new) rest _ hrootRest hkidsRest]
      rw [hr hrn]
    · have habs : new.contains a.1 = false := by cases hx : new.contains a.1 <;> simp_all
      simp only [removeAbsentIds, habs, ↓reduceIte, trim]
      have hrootRestNot : a.1 ∉ HostForest.ids rest := by
        intro hm; exact hroot (List.mem_append.mpr (Or.inr hm))
      simp [foldPrune, HostForest.prune, HostForest.prune_absent_id_noop rest a.1 hrootRestNot,
        hr hrn, trim, habs]

theorem pruneBatch_removeAbsentIds_eq_trim (old new : HostForest)
    (hnodup : old.ids.Nodup) :
    pruneBatch old (removeAbsentIds old new) = some (trim old new) := by
  induction old with
  | nil => rfl
  | node a kids rest hk hr =>
    have hn : (a.1 :: (HostForest.ids kids ++ HostForest.ids rest)).Nodup := by
      simpa [HostForest.ids, Forest.labels, List.map_append] using hnodup
    obtain ⟨hroot, hboth⟩ := List.nodup_cons.mp hn
    obtain ⟨hkn, hrn, hdisj⟩ := List.nodup_append.mp hboth
    have hrootKids : ∀ id ∈ removeAbsentIds kids new, a.1 ≠ id := by
      intro id hid
      have hm := (removeAbsentIds_sublist kids new).subset hid
      intro heq
      exact hroot (List.mem_append.mpr (Or.inl (heq ▸ hm)))
    have hrestKids : ∀ id ∈ removeAbsentIds kids new,
        id ∉ HostForest.ids rest := by
      intro id hid hmem
      have hm := (removeAbsentIds_sublist kids new).subset hid
      exact (hdisj id hm id hmem) rfl
    have hrootRest : ∀ id ∈ removeAbsentIds rest new, a.1 ≠ id := by
      intro id hid
      have hm := (removeAbsentIds_sublist rest new).subset hid
      intro heq
      exact hroot (List.mem_append.mpr (Or.inr (heq ▸ hm)))
    have hkidsRest : ∀ id ∈ removeAbsentIds rest new,
        id ∉ HostForest.ids (trim kids new) := by
      intro id hid hmem
      have hmrest := (removeAbsentIds_sublist rest new).subset hid
      have hmkids := (ids_trim_sublist kids new).subset hmem
      exact (hdisj id hmkids id hmrest) rfl
    by_cases hkeep : new.contains a.1 = true
    · simp only [removeAbsentIds, hkeep, ↓reduceIte, trim]
      rw [pruneBatch_append]
      rw [pruneBatch_child_frame a kids rest _ hrootKids hrestKids]
      rw [hk hkn]
      simp only [Option.map_some, Option.bind_some]
      rw [pruneBatch_sibling_frame a (trim kids new) rest _ hrootRest hkidsRest]
      rw [hr hrn]
      rfl
    · have habs : new.contains a.1 = false := by cases hx : new.contains a.1 <;> simp_all
      simp only [removeAbsentIds, habs, ↓reduceIte, trim]
      have hrootRestNot : a.1 ∉ HostForest.ids rest := by
        intro hm; exact hroot (List.mem_append.mpr (Or.inr hm))
      have hrootLive : HostForest.contains (.node a kids rest) a.1 = true := by
        simp [HostForest.contains, HostForest.ids, Forest.labels]
      simp [pruneBatch, HostForest.prune,
        hrootLive, HostForest.prune_absent_id_noop rest a.1 hrootRestNot, hr hrn]

theorem runBatch_remove_map (s : HState) (ids : List NodeId)
    (result : HostForest)
    (h : pruneBatch s.forest ids = some result) :
    runBatch s (ids.map Host.Op.remove) = .ok {s with forest := result} := by
  induction ids generalizing s result with
  | nil =>
    simp [pruneBatch] at h
    cases h
    rfl
  | cons id rest ih =>
    cases hc : s.forest.contains id with
    | false => simp [pruneBatch, hc] at h
    | true =>
      have ht : pruneBatch (s.forest.prune id) rest = some result := by
        simpa [pruneBatch, hc] using h
      simp only [List.map_cons, runBatch]
      have hop : runOp s (.remove id) = .ok {s with forest := s.forest.prune id} := by
        simp [runOp, hc]
        rfl
      rw [hop]
      simpa [bind, Except.bind] using ih {s with forest := s.forest.prune id} result ht

theorem removeAbsent_batch_success (old new : HState) (hv : HValid old) :
    runBatch old (removeAbsent old.forest new.forest) =
      .ok {old with forest := trim old.forest new.forest} := by
  rw [removeAbsent_eq_map]
  exact runBatch_remove_map old (removeAbsentIds old.forest new.forest)
    (trim old.forest new.forest)
    (pruneBatch_removeAbsentIds_eq_trim old.forest new.forest hv.2.1)

def createFresh (old new : HostForest) : List Host.Op :=
  (new.labels.filter (fun a => !(old.contains a.1))).map
    (fun a => .create a.1 a.2)

def freshLabels (old new : HostForest) : List (NodeId × Host.Props) :=
  new.labels.filter (fun a => !(old.contains a.1))

theorem directEdge_append_leaf_iff (f : HostForest)
    (a : NodeId × Host.Props) (parent child : NodeId) :
    DirectEdge (f.append a) parent child ↔ DirectEdge f parent child := by
  induction f with
  | nil => simp [HostForest.append, DirectEdge, HostForest.rootIds]
  | node b kids rest _ hr =>
    simp [HostForest.append, DirectEdge, hr]

theorem directEdge_appendLabels_iff (f : HostForest)
    (labels : List (NodeId × Host.Props)) (parent child : NodeId) :
    DirectEdge (appendLabels f labels) parent child ↔
      DirectEdge f parent child := by
  induction labels generalizing f with
  | nil => simp [appendLabels]
  | cons a rest ih =>
    change DirectEdge (appendLabels (f.append a) rest) parent child ↔
      DirectEdge f parent child
    exact (ih (f.append a)).trans (directEdge_append_leaf_iff f a parent child)

theorem directEdge_insertSibling_classify (f kids out : HostForest)
    (a : NodeId × Host.Props) (index : Nat) (parent child : NodeId)
    (hinsert : f.insertSibling (.node a kids .nil) index = some out)
    (hedge : DirectEdge out parent child) :
    DirectEdge f parent child ∨
      DirectEdge (.node a kids .nil) parent child := by
  simp only [HostForest.insertSibling_eq_ref] at *
  induction index generalizing f out with
  | zero =>
    simp [HostForest.insertSiblingRef] at hinsert
    cases hinsert
    rcases hedge with hhead | htail
    · exact Or.inr (Or.inl hhead)
    · rcases htail with hkids | hrest
      · exact Or.inr (Or.inr (Or.inl hkids))
      · exact Or.inl hrest
  | succ n ih =>
    cases f with
    | nil => simp [HostForest.insertSiblingRef] at hinsert
    | node b own rest =>
      cases hi : HostForest.insertSiblingRef rest (.node a kids .nil) n with
      | none => simp [HostForest.insertSiblingRef, hi] at hinsert
      | some later =>
        simp [HostForest.insertSiblingRef, hi] at hinsert
        cases hinsert
        rcases hedge with hhead | htail
        · exact Or.inl (Or.inl hhead)
        · rcases htail with hown | hrest
          · exact Or.inl (Or.inr (Or.inl hown))
          · rcases ih rest later hrest hi with hold | hsingle
            · exact Or.inl (Or.inr (Or.inr hold))
            · exact Or.inr hsingle

theorem rootIds_insertSibling_mem (f kids out : HostForest)
    (id child : NodeId) (props : Host.Props) (index : Nat)
    (hinsert : f.insertSibling (.node (id, props) kids .nil) index = some out)
    (hmem : child ∈ out.rootIds) :
    child = id ∨ child ∈ f.rootIds := by
  have hroots := HostForest.rootIds_insertSibling f kids out id props index hinsert
  rw [hroots] at hmem
  rcases List.mem_append.mp hmem with hbefore | hafter
  · exact Or.inr (List.mem_of_mem_take hbefore)
  · rcases List.mem_cons.mp hafter with heq | htail
    · exact Or.inl heq
    · exact Or.inr (List.mem_of_mem_drop htail)

theorem directEdge_insertBelow_classify (f kids out : HostForest)
    (parent id p c : NodeId) (props : Host.Props) (index : Nat)
    (hinsert : f.insertBelow parent (.node (id, props) kids .nil) index = some out)
    (hedge : DirectEdge out p c) :
    DirectEdge f p c ∨
      DirectEdge (.node (id, props) kids .nil) p c ∨
      (p = parent ∧ c = id) := by
  induction f generalizing out with
  | nil => simp [HostForest.insertBelow] at hinsert
  | node a own rest hk hr =>
    by_cases hp : a.1 = parent
    · cases hi : HostForest.insertSibling own (.node (id, props) kids .nil) index with
      | none => simp [HostForest.insertBelow, hp, hi] at hinsert
      | some newOwn =>
        simp [HostForest.insertBelow, hp, hi] at hinsert
        cases hinsert
        rcases hedge with hhead | htail
        · rcases rootIds_insertSibling_mem own kids newOwn id c props index hi
            hhead.2 with hnew | hold
          · exact Or.inr (Or.inr ⟨hhead.1.symm.trans hp, hnew⟩)
          · exact Or.inl (Or.inl ⟨hhead.1, hold⟩)
        · rcases htail with hown | hrest
          · rcases directEdge_insertSibling_classify own kids newOwn
              (id, props) index p c hi hown with hold | hsingle
            · exact Or.inl (Or.inr (Or.inl hold))
            · exact Or.inr (Or.inl hsingle)
          · exact Or.inl (Or.inr (Or.inr hrest))
    · cases hc : HostForest.insertBelow own parent
        (.node (id, props) kids .nil) index with
      | some newOwn =>
        simp [HostForest.insertBelow, hp, hc] at hinsert
        cases hinsert
        rcases hedge with hhead | htail
        · have hroots := HostForest.rootIds_insertBelow own newOwn
            (.node (id, props) kids .nil) parent index hc
          rw [hroots] at hhead
          exact Or.inl (Or.inl hhead)
        · rcases htail with hown | hrest
          · rcases hk newOwn hc hown with hold | hsingle | hnew
            · exact Or.inl (Or.inr (Or.inl hold))
            · exact Or.inr (Or.inl hsingle)
            · exact Or.inr (Or.inr hnew)
          · exact Or.inl (Or.inr (Or.inr hrest))
      | none =>
        cases hs : HostForest.insertBelow rest parent
          (.node (id, props) kids .nil) index with
        | none => simp [HostForest.insertBelow, hp, hc, hs] at hinsert
        | some newRest =>
          simp [HostForest.insertBelow, hp, hc, hs] at hinsert
          cases hinsert
          rcases hedge with hhead | htail
          · exact Or.inl (Or.inl hhead)
          · rcases htail with hown | hrest
            · exact Or.inl (Or.inr (Or.inl hown))
            · rcases hr newRest hs hrest with hold | hsingle | hnew
              · exact Or.inl (Or.inr (Or.inr hold))
              · exact Or.inr (Or.inl hsingle)
              · exact Or.inr (Or.inr hnew)

theorem place_root_preserves_target_edges (s next : HState)
    (target : HostForest) (id : NodeId) (index : Nat)
    (hv : HValid s)
    (hsub : ∀ p c, DirectEdge s.forest p c → DirectEdge target p c)
    (h : runOp s (.place id none index) = .ok next) :
    ∀ p c, DirectEdge next.forest p c → DirectEdge target p c := by
  cases hd : s.forest.detach id with
  | none => simp [runOp, hd, optionOrError, bind, Except.bind] at h
  | some pair =>
    obtain ⟨remaining, single⟩ := pair
    obtain ⟨props, kids, hsingle⟩ :=
      HostForest.detach_single_root s.forest remaining single id hd
    subst single
    cases hi : remaining.insertSibling (.node (id, props) kids .nil) index with
    | none => simp [runOp, hd, hi, optionOrError, bind, Except.bind] at h
    | some placed =>
      simp [runOp, hd, hi, optionOrError, bind, Except.bind] at h
      cases h
      intro p c hedge
      rcases directEdge_insertSibling_classify remaining kids placed
        (id, props) index p c hi hedge with hrem | hcut
      · exact hsub p c (directEdge_detach_remaining_sub s.forest remaining
          (.node (id, props) kids .nil) id p c hv.2.1 hd hrem)
      · exact hsub p c (directEdge_detach_single_sub s.forest remaining
          (.node (id, props) kids .nil) id p c hd hcut)

theorem place_below_preserves_target_edges (s next : HState)
    (target : HostForest) (id parent : NodeId) (index : Nat)
    (hv : HValid s)
    (hsub : ∀ p c, DirectEdge s.forest p c → DirectEdge target p c)
    (htarget : DirectEdge target parent id)
    (h : runOp s (.place id (some parent) index) = .ok next) :
    ∀ p c, DirectEdge next.forest p c → DirectEdge target p c := by
  cases hd : s.forest.detach id with
  | none => simp [runOp, hd, optionOrError, bind, Except.bind] at h
  | some pair =>
    obtain ⟨remaining, single⟩ := pair
    obtain ⟨props, kids, hsingle⟩ :=
      HostForest.detach_single_root s.forest remaining single id hd
    subst single
    by_cases hc : HostForest.contains (.node (id, props) kids .nil) parent = true
    · simp [runOp, hd, hc, optionOrError, bind, Except.bind] at h
    · cases hp : remaining.propsOf parent with
      | none => simp [runOp, hd, hc, hp, optionOrError, bind, Except.bind] at h
      | some parentProps =>
        by_cases hg : parentProps.allowsChildren = true
        ·
          cases hi : remaining.insertBelow parent (.node (id, props) kids .nil) index with
          | none =>
            simp [runOp, hd, hc, hp, hg, hi, optionOrError, bind, Except.bind] at h
          | some placed =>
            simp [runOp, hd, hc, hp, hg, hi, optionOrError, bind, Except.bind] at h
            cases h
            intro p c hedge
            rcases directEdge_insertBelow_classify remaining kids placed
              parent id p c props index hi hedge with hrem | hcut | hnew
            · exact hsub p c (directEdge_detach_remaining_sub s.forest remaining
                (.node (id, props) kids .nil) id p c hv.2.1 hd hrem)
            · exact hsub p c (directEdge_detach_single_sub s.forest remaining
                (.node (id, props) kids .nil) id p c hd hcut)
            · rcases hnew with ⟨rfl, rfl⟩
              exact htarget
        · simp [runOp, hd, hc, hp, hg, optionOrError, bind, Except.bind] at h

theorem compatible_remove_create_success (old new : HState)
    (hc : Compatible old new) :
    ∃ mid, runBatch old
      (removeAbsent old.forest new.forest ++ createFresh old.forest new.forest) =
      .ok mid ∧ mid.nextId = new.nextId ∧
      mid.forest = appendLabels (trim old.forest new.forest)
        (freshLabels old.forest new.forest) ∧
      mid.epoch = old.epoch ∧ mid.capacity = old.capacity := by
  let removed : HState := {old with forest := trim old.forest new.forest}
  have hremove : runBatch old (removeAbsent old.forest new.forest) = .ok removed :=
    removeAbsent_batch_success old new hc.1
  have hvRemoved : HValid removed :=
    runBatch_valid old removed (removeAbsent old.forest new.forest) hc.1 hremove
  let labels := freshLabels old.forest new.forest
  have hlen : labels.length = new.nextId - old.nextId := by
    have ht := congrArg List.length (compatible_fresh_serials old new hc)
    simpa [labels, freshLabels] using ht
  have hnext : old.nextId ≤ new.nextId := hc.2.2.2.2.1
  have hserials : labels.map (fun a => a.1.serial) =
      List.range' removed.nextId labels.length := by
    have ht := compatible_fresh_serials old new hc
    rw [← hlen] at ht
    simpa [labels, freshLabels, removed] using ht
  have hcap : removed.nextId + labels.length ≤ removed.capacity := by
    have hnewcap : new.nextId ≤ new.capacity := hc.2.1.1
    have heqcap : old.capacity = new.capacity := hc.2.2.2.1
    dsimp [removed]
    omega
  have hcreate := runBatch_create_serials removed labels hvRemoved hcap hserials
  have hcreate' : runBatch removed (createFresh old.forest new.forest) =
      .ok ({removed with nextId := removed.nextId + labels.length, forest := appendLabels removed.forest labels}) := by
    simpa [createFresh, freshLabels, labels] using hcreate
  refine ⟨{removed with nextId := removed.nextId + labels.length, forest := appendLabels removed.forest labels}, ?_, ?_, ?_, ?_, ?_⟩
  · rw [runBatch_append, hremove]
    simpa [bind, Except.bind] using hcreate'
  · dsimp [removed]
    omega
  · rfl
  · rfl
  · rfl


end Lakeport.Host.Renderer
