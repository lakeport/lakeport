import LakeportHost.Renderer.Target

namespace Lakeport.Host.Renderer

/-- Recursive reference host state. The frontier belongs to the epoch, including
    across removal and remount; it never follows the number of live nodes. -/
structure HState where
  epoch : Lakeport.Epoch
  nextId : Nat
  capacity : Nat
  forest : HostForest
  deriving Repr

def HState.allocationStub (s : HState) : Host.HostTree :=
  { epoch := s.epoch, nextId := s.nextId, capacity := s.capacity }

def HState.nextNodeId (s : HState) : Option NodeId :=
  Host.nextNodeId s.allocationStub

namespace HostForest

def rootIds : HostForest → List NodeId
  | .nil => []
  | .node (id, _) _ rest => id :: rootIds rest

def ids (f : HostForest) : List NodeId := (Forest.labels f).map Prod.fst

theorem rootIds_mem_ids (f : HostForest) (id : NodeId)
    (h : id ∈ rootIds f) : id ∈ ids f := by
  induction f with
  | nil => simp [rootIds] at h
  | node a kids rest _ hr =>
    rcases List.mem_cons.mp h with hhead | hrest
    · have ht : id ∈ a.1 :: (ids kids ++ ids rest) := by simp [hhead]
      simpa [ids, Forest.labels, List.map_append] using ht
    · have ht : id ∈ a.1 :: (ids kids ++ ids rest) := by
        simp [hr hrest]
      simpa [ids, Forest.labels, List.map_append] using ht

def contains (f : HostForest) (id : NodeId) : Bool :=
  (ids f).contains id

def propsOf (f : HostForest) (id : NodeId) : Option Host.Props :=
  (Forest.labels f).find? (fun a => a.1 == id) |>.map Prod.snd

private theorem findProps_of_mem_nodup (xs : List (NodeId × Host.Props))
    (id : NodeId) (p : Host.Props)
    (hnodup : (xs.map Prod.fst).Nodup) (hmem : (id, p) ∈ xs) :
    ((xs.find? (fun a => a.1 == id)).map Prod.snd) = some p := by
  induction xs with
  | nil => simp at hmem
  | cons a rest ih =>
    rcases List.nodup_cons.mp hnodup with ⟨hnot, htail⟩
    rcases List.mem_cons.mp hmem with hhead | hrest
    · subst a
      simp [List.find?]
    · have hneq : a.1 ≠ id := by
        intro heq
        apply hnot
        rw [heq]
        exact List.mem_map.mpr ⟨(id, p), hrest, rfl⟩
      have hfalse : (a.1 == id) = false := by simpa using hneq
      simpa [List.find?, hfalse] using ih htail hrest

theorem propsOf_of_mem (f : HostForest) (id : NodeId) (p : Host.Props)
    (hnodup : (ids f).Nodup) (hmem : (id, p) ∈ Forest.labels f) :
    propsOf f id = some p := by
  exact findProps_of_mem_nodup (Forest.labels f) id p hnodup hmem

theorem mem_of_propsOf_eq_some (f : HostForest) (id : NodeId)
    (p : Host.Props) (h : f.propsOf id = some p) :
    (id, p) ∈ Forest.labels f := by
  cases hf : (Forest.labels f).find? (fun a => a.1 == id) with
  | none => simp [propsOf, hf] at h
  | some a =>
    have hm := List.mem_of_find?_eq_some hf
    have hid : a.1 = id := by simpa using List.find?_some hf
    have hp : a.2 = p := by simpa [propsOf, hf] using h
    have heq : (id, p) = a := by cases a; simp_all
    simpa [heq] using hm

theorem contains_false_of_propsOf_none (f : HostForest) (id : NodeId)
    (hnodup : f.ids.Nodup) (h : f.propsOf id = none) :
    f.contains id = false := by
  cases hc : f.contains id with
  | false => rfl
  | true =>
    have hm : id ∈ f.ids := by simpa [contains] using hc
    obtain ⟨a, ha, haid⟩ := List.mem_map.mp hm
    have ha' : (id, a.2) ∈ Forest.labels f := by
      cases a with
      | mk aid ap =>
        dsimp at haid
        subst aid
        exact ha
    have hfound := propsOf_of_mem f id a.2 hnodup ha'
    simp [h] at hfound

theorem propsOf_none_of_contains_false (f : HostForest) (id : NodeId)
    (h : f.contains id = false) : f.propsOf id = none := by
  cases hp : f.propsOf id with
  | none => rfl
  | some props =>
    have hm := mem_of_propsOf_eq_some f id props hp
    have hid : id ∈ f.ids := List.mem_map.mpr ⟨(id, props), hm, rfl⟩
    have hc : f.contains id = true := by simpa [contains] using hid
    simp [h] at hc

def kidsOf : HostForest → NodeId → Option (List NodeId)
  | .nil, _ => none
  | .node (here, _) kids rest, id =>
      if here == id then some (rootIds kids)
      else (kidsOf kids id).orElse fun _ => kidsOf rest id

theorem kidsOf_absent (f : HostForest) (id : NodeId)
    (hnot : id ∉ f.ids) : f.kidsOf id = none := by
  induction f with
  | nil => rfl
  | node a kids rest hk hr =>
    have hroot : a.1 ≠ id := by
      intro heq
      apply hnot
      have ht : id ∈ a.1 :: (ids kids ++ ids rest) := by simp [heq]
      simpa [ids, Forest.labels, List.map_append] using ht
    have hkids : id ∉ ids kids := by
      intro hm
      apply hnot
      have ht : id ∈ a.1 :: (ids kids ++ ids rest) := by simp [hm]
      simpa [ids, Forest.labels, List.map_append] using ht
    have hrest : id ∉ ids rest := by
      intro hm
      apply hnot
      have ht : id ∈ a.1 :: (ids kids ++ ids rest) := by simp [hm]
      simpa [ids, Forest.labels, List.map_append] using ht
    simp [kidsOf, hroot, hk hkids, hr hrest]

theorem kidsOf_child_mem_ids (f : HostForest) (parent child : NodeId)
    (xs : List NodeId) (h : f.kidsOf parent = some xs)
    (hm : child ∈ xs) : child ∈ f.ids := by
  induction f generalizing xs with
  | nil => simp [kidsOf] at h
  | node a kids rest hk hr =>
    by_cases hp : a.1 = parent
    · simp [kidsOf, hp] at h
      subst xs
      have hkid := rootIds_mem_ids kids child hm
      have ht : child ∈ a.1 :: (ids kids ++ ids rest) := by simp [hkid]
      simpa [ids, Forest.labels, List.map_append] using ht
    · cases hc : kidsOf kids parent with
      | some ys =>
        simp [kidsOf, hp, hc] at h
        subst xs
        have hkid := hk ys hc hm
        have ht : child ∈ a.1 :: (ids kids ++ ids rest) := by simp [hkid]
        simpa [ids, Forest.labels, List.map_append] using ht

      | none =>
        have hrest : kidsOf rest parent = some xs := by
          simpa [kidsOf, hp, hc] using h
        have hkid := hr xs hrest hm
        have ht : child ∈ a.1 :: (ids kids ++ ids rest) := by simp [hkid]
        simpa [ids, Forest.labels, List.map_append] using ht

theorem kidsOf_erase_absent (f : HostForest) (parent id : NodeId)
    (hnot : id ∉ f.ids) :
    (f.kidsOf parent).map (fun xs => xs.erase id) = f.kidsOf parent := by
  cases hc : f.kidsOf parent with
  | none => rfl
  | some xs =>
    have hnone : id ∉ xs := by
      intro hm
      exact hnot (kidsOf_child_mem_ids f parent id xs hc hm)
    simp [List.erase_of_not_mem hnone]
def childrenLegal : HostForest → Prop
  | .nil => True
  | .node (_, props) kids rest =>
      (props.allowsChildren ≠ true → kids = .nil) ∧ childrenLegal kids ∧ childrenLegal rest

instance childrenLegalDecidable : (f : HostForest) → Decidable (childrenLegal f)
  | .nil => isTrue True.intro
  | .node a kids rest =>
    letI : Decidable (childrenLegal kids) := childrenLegalDecidable kids
    letI : Decidable (childrenLegal rest) := childrenLegalDecidable rest
    letI : Decidable (kids = .nil) := match kids with
      | .nil => isTrue rfl
      | .node _ _ _ => isFalse (by intro h; cases h)
    inferInstanceAs (Decidable ((a.2.allowsChildren ≠ true → kids = .nil) ∧
      childrenLegal kids ∧ childrenLegal rest))


def valid (s : HState) : Prop :=
  s.nextId ≤ s.capacity ∧
  (ids s.forest).Nodup ∧
  (∀ id ∈ ids s.forest, id.serial < s.nextId) ∧
  childrenLegal s.forest

end HostForest

abbrev HValid (s : HState) : Prop := HostForest.valid s

namespace HostForest

/-- Append a singleton at the root of this sibling forest. -/
def append (f : HostForest) (label : NodeId × Host.Props)
    (kids : HostForest := .nil) : HostForest :=
  match f with
  | .nil => .node label kids .nil
  | .node a c rest => .node a c (append rest label kids)

theorem ids_append_leaf (f : HostForest) (id : NodeId) (props : Host.Props) :
    ids (append f (id, props)) = ids f ++ [id] := by
  induction f with
  | nil => simp [append, ids, Forest.labels]
  | node a kids rest _ hr =>
    simp only [ids] at hr
    simp [append, ids, Forest.labels, List.map_append, hr, List.append_assoc]

theorem labels_append_leaf (f : HostForest) (a : NodeId × Host.Props) :
    Forest.labels (append f a) = Forest.labels f ++ [a] := by
  induction f with
  | nil => simp [append, Forest.labels]
  | node b kids rest _ hr =>
    simp [append, Forest.labels, hr, List.append_assoc]

theorem childrenLegal_append_leaf (f : HostForest) (id : NodeId)
    (props : Host.Props) (h : childrenLegal f) :
    childrenLegal (append f (id, props)) := by
  induction f with
  | nil => simp [append, childrenLegal]
  | node a kids rest _ hr =>
    rcases h with ⟨hleaf, hkids, hrest⟩
    exact ⟨hleaf, hkids, hr hrest⟩

/-- Remove the entire subtree and its one incoming edge. -/
def prune (f : HostForest) (id : NodeId) : HostForest :=
  match f with
  | .nil => .nil
  | .node a kids rest =>
      if a.1 == id then prune rest id
      else .node a (prune kids id) (prune rest id)

theorem prune_absent_id_noop (f : HostForest) (id : NodeId)
    (hnot : id ∉ ids f) : prune f id = f := by
  induction f with
  | nil => rfl
  | node a kids rest hk hr =>
    have hroot : a.1 ≠ id := by
      intro heq
      apply hnot
      have hm : id ∈ a.1 :: (ids kids ++ ids rest) := by simp [heq]
      simpa [ids, Forest.labels, List.map_append] using hm
    have hkids : id ∉ ids kids := by
      intro hm
      apply hnot
      have ht : id ∈ a.1 :: (ids kids ++ ids rest) := by simp [hm]
      simpa [ids, Forest.labels, List.map_append] using ht
    have hrest : id ∉ ids rest := by
      intro hm
      apply hnot
      have ht : id ∈ a.1 :: (ids kids ++ ids rest) := by simp [hm]
      simpa [ids, Forest.labels, List.map_append] using ht
    simp [prune, hroot, hk hkids, hr hrest]

theorem prune_child_frame (a : NodeId × Host.Props) (kids rest : HostForest)
    (id : NodeId) (hroot : a.1 ≠ id) (hrest : id ∉ ids rest) :
    prune (.node a kids rest) id = .node a (prune kids id) rest := by
  simp [prune, hroot, prune_absent_id_noop rest id hrest]

theorem prune_sibling_frame (a : NodeId × Host.Props) (kids rest : HostForest)
    (id : NodeId) (hroot : a.1 ≠ id) (hkids : id ∉ ids kids) :
    prune (.node a kids rest) id = .node a kids (prune rest id) := by
  simp [prune, hroot, prune_absent_id_noop kids id hkids]

theorem mem_ids_prune (f : HostForest) (removed found : NodeId)
    (h : found ∈ ids (prune f removed)) : found ∈ ids f := by
  induction f with
  | nil => simp [prune, ids, Forest.labels] at h
  | node a kids rest hk hr =>
    simp only [prune] at h
    split at h
    · have ht : found ∈ a.1 :: (ids kids ++ ids rest) :=
        List.mem_cons.mpr (Or.inr (List.mem_append.mpr (Or.inr (hr h))))
      simpa [ids, Forest.labels, List.map_append] using ht
    · simp only [ids, Forest.labels, List.map_cons, List.map_append] at h ⊢
      rcases List.mem_cons.mp h with heq | htail
      · exact List.mem_cons.mpr (Or.inl heq)
      · rcases List.mem_append.mp htail with hkids | hrest
        · exact List.mem_cons.mpr (Or.inr (List.mem_append.mpr (Or.inl (hk hkids))))
        · exact List.mem_cons.mpr (Or.inr (List.mem_append.mpr (Or.inr (hr hrest))))

theorem ids_prune_sublist (f : HostForest) (removed : NodeId) :
    (ids (prune f removed)).Sublist (ids f) := by
  induction f with
  | nil => exact List.Sublist.refl []
  | node a kids rest hk hr =>
    simp only [prune]
    split
    · have htail : (ids (prune rest removed)).Sublist
          (a.1 :: (ids kids ++ ids rest)) :=
        (hr.trans (List.sublist_append_right (ids kids) (ids rest))).trans
          (List.Sublist.cons a.1 (List.Sublist.refl _))
      simpa [ids, Forest.labels, List.map_append] using htail
    · have hboth := List.Sublist.cons_cons a.1 (List.Sublist.append hk hr)
      simpa [ids, Forest.labels, List.map_append] using hboth

theorem nodup_ids_prune (f : HostForest) (id : NodeId)
    (h : (ids f).Nodup) : (ids (prune f id)).Nodup :=
  (ids_prune_sublist f id).nodup h

theorem childrenLegal_prune (f : HostForest) (id : NodeId)
    (h : childrenLegal f) : childrenLegal (prune f id) := by
  induction f with
  | nil => trivial
  | node a kids rest hk hr =>
    rcases h with ⟨hleaf, hkids, hrest⟩
    simp only [prune]
    split
    · exact hr hrest
    · refine ⟨?_, hk hkids, hr hrest⟩
      intro hnot
      have hnil := hleaf hnot
      simp [hnil, prune]

/-- Detach one node while retaining its descendants. On a valid forest there
    is exactly one match, so the first branch selected is unambiguous. -/
def detachRef (f : HostForest) (id : NodeId) : Option (HostForest × HostForest) :=
  match f with
  | .nil => none
  | .node a kids rest =>
      if a.1 == id then some (rest, .node a kids .nil)
      else
        match detachRef kids id with
        | some (newKids, cut) => some (.node a newKids rest, cut)
        | none =>
          match detachRef rest id with
          | some (newRest, cut) => some (.node a kids newRest, cut)
          | none => none

private inductive DetachFrame where
  | down (a : NodeId × Host.Props) (originalKids rest : HostForest)
  | side (a : NodeId × Host.Props) (originalKids : HostForest)

private def detachWeight : HostForest → Nat
  | .nil => 0
  | .node _ kids rest => 3 + detachWeight kids + detachWeight rest

private def detachPending : List DetachFrame → Nat
  | [] => 0
  | .down _ _ rest :: frames => detachWeight rest + 2 + detachPending frames
  | .side _ _ :: frames => 1 + detachPending frames

private def detachRebuild (remaining cut : HostForest)
    (frames : List DetachFrame) : HostForest × HostForest :=
  match frames with
  | [] => (remaining, cut)
  | .down a _ rest :: frames =>
      detachRebuild (.node a remaining rest) cut frames
  | .side a kids :: frames =>
      detachRebuild (.node a kids remaining) cut frames

private def detachSearch (cursor : HostForest) (id : NodeId)
    (frames : List DetachFrame) : Option (HostForest × HostForest) :=
  match cursor with
  | .node a kids rest =>
      if a.1 == id then some (detachRebuild rest (.node a kids .nil) frames)
      else detachSearch kids id (.down a kids rest :: frames)
  | .nil =>
      match frames with
      | [] => none
      | .down a kids rest :: frames =>
          detachSearch rest id (.side a kids :: frames)
      | .side _ _ :: frames => detachSearch .nil id frames
termination_by detachWeight cursor + detachPending frames
decreasing_by all_goals (simp_all [detachWeight, detachPending] <;> omega)

/-- Structural, proof-only continuation; failure in children resumes siblings. -/
private def detachContinue (id : NodeId) (frames : List DetachFrame)
    (result : Option (HostForest × HostForest)) : Option (HostForest × HostForest) :=
  match frames with
  | [] => result
  | .down a kids rest :: frames =>
      detachContinue id frames (match result with
        | some (remaining, cut) => some (.node a remaining rest, cut)
        | none => (detachRef rest id).map fun (remaining, cut) =>
            (.node a kids remaining, cut))
  | .side a kids :: frames =>
      detachContinue id frames (result.map fun (remaining, cut) =>
        (.node a kids remaining, cut))

private theorem detachRebuild_eq (remaining cut : HostForest)
    (frames : List DetachFrame) (id : NodeId) :
    some (detachRebuild remaining cut frames) =
      detachContinue id frames (some (remaining, cut)) := by
  induction frames generalizing remaining with
  | nil => rfl
  | cons frame frames ih =>
      cases frame <;> simp only [detachRebuild, detachContinue] <;> apply ih

private theorem detachSearch_eq (cursor : HostForest) (id : NodeId)
    (frames : List DetachFrame) :
    detachSearch cursor id frames = detachContinue id frames (detachRef cursor id) := by
  cases cursor with
  | node a kids rest =>
      by_cases hit : (a.1 == id) = true
      · simp only [detachSearch, detachRef, hit, ↓reduceIte]
        exact detachRebuild_eq rest (.node a kids .nil) frames id
      · have ih := detachSearch_eq kids id (.down a kids rest :: frames)
        rw [detachSearch, ite_eq_right hit, ih]
        cases h : detachRef kids id with
        | none =>
            cases hr : detachRef rest id <;> simp [detachContinue, detachRef, hit, h, hr]
        | some pair => cases pair; simp [detachContinue, detachRef, hit, h]
  | nil =>
      cases frames with
      | nil => simp [detachSearch, detachContinue, detachRef]
      | cons frame frames =>
          cases frame with
          | down a kids rest =>
              simpa [detachSearch, detachContinue, detachRef] using
                detachSearch_eq rest id (.side a kids :: frames)
          | side a kids =>
              simpa [detachSearch, detachContinue, detachRef] using
                detachSearch_eq .nil id frames
termination_by detachWeight cursor + detachPending frames
decreasing_by all_goals (simp_all [detachWeight, detachPending] <;> omega)

/-- Root, children, siblings: unconditional first-match DFS, including duplicates. -/
def detach (f : HostForest) (id : NodeId) : Option (HostForest × HostForest) :=
  detachSearch f id []

theorem detach_eq_ref (f : HostForest) (id : NodeId) :
    detach f id = detachRef f id := by
  simpa [detach, detachContinue] using detachSearch_eq f id []

-- Explicit equations for structural proof consumers; no global simp attributes.
theorem detach_nil (id : NodeId) : detach .nil id = none := by
  rw [detach_eq_ref]; rfl

theorem detach_node (a : NodeId × Host.Props) (kids rest : HostForest) (id : NodeId) :
    detach (.node a kids rest) id =
      if a.1 == id then some (rest, .node a kids .nil)
      else match detach kids id with
        | some (newKids, cut) => some (.node a newKids rest, cut)
        | none => match detach rest id with
          | some (newRest, cut) => some (.node a kids newRest, cut)
          | none => none := by
  simp only [detach_eq_ref, detachRef]

theorem detach_target_mem (f remaining single : HostForest) (id : NodeId)
    (h : detach f id = some (remaining, single)) : id ∈ f.ids := by
  induction f generalizing remaining single with
  | nil => simp [detach_nil] at h
  | node a kids rest hk hr =>
    by_cases hid : a.1 = id
    · simp [HostForest.ids, Forest.labels, hid]
    · cases hc : detach kids id with
      | some pair =>
        obtain ⟨newKids, cut⟩ := pair
        have hm := hk newKids cut hc
        have ht : id ∈ a.1 :: (ids kids ++ ids rest) := by simp [hm]
        simpa [HostForest.ids, Forest.labels, List.map_append] using ht
      | none =>
        cases hs : detach rest id with
        | none => simp [detach_node, hid, hc, hs] at h
        | some pair =>
          obtain ⟨newRest, cut⟩ := pair
          have hm := hr newRest cut hs
          have ht : id ∈ a.1 :: (ids kids ++ ids rest) := by simp [hm]
          simpa [HostForest.ids, Forest.labels, List.map_append] using ht

theorem detach_some_of_mem_ids (f : HostForest) (id : NodeId)
    (hmem : id ∈ f.ids) :
    ∃ remaining single, detach f id = some (remaining, single) := by
  induction f with
  | nil => simp [ids, Forest.labels] at hmem
  | node a kids rest hk hr =>
    by_cases hid : a.1 = id
    · exact ⟨rest, .node a kids .nil, by simp [detach_node, hid]⟩
    · have hm : id ∈ a.1 :: (ids kids ++ ids rest) := by
        simpa [ids, Forest.labels, List.map_append] using hmem
      rcases List.mem_cons.mp hm with hhead | htail
      · exact False.elim (hid hhead.symm)
      · rcases List.mem_append.mp htail with hkids | hrest
        · obtain ⟨newKids, cut, hc⟩ := hk hkids
          exact ⟨.node a newKids rest, cut, by simp [detach_node, hid, hc]⟩
        · cases hc : detach kids id with
          | some pair =>
            obtain ⟨newKids, cut⟩ := pair
            exact ⟨.node a newKids rest, cut, by simp [detach_node, hid, hc]⟩
          | none =>
            obtain ⟨newRest, cut, hs⟩ := hr hrest
            exact ⟨.node a kids newRest, cut, by simp [detach_node, hid, hc, hs]⟩

theorem rootIds_detach_erase (f remaining single : HostForest) (id : NodeId)
    (hnodup : f.ids.Nodup)
    (h : detach f id = some (remaining, single)) :
    rootIds remaining = (rootIds f).erase id := by
  induction f generalizing remaining single with
  | nil => simp [detach_nil] at h
  | node a kids rest hk hr =>
    have hn : (a.1 :: (ids kids ++ ids rest)).Nodup := by
      simpa [ids, Forest.labels, List.map_append] using hnodup
    obtain ⟨hhead, htail⟩ := List.nodup_cons.mp hn
    obtain ⟨hkn, hrn, hdisj⟩ := List.nodup_append.mp htail
    by_cases hid : a.1 = id
    · simp [detach_node, hid] at h
      rcases h with ⟨rfl, rfl⟩
      simp [rootIds, hid]
    · cases hc : detach kids id with
      | some pair =>
        obtain ⟨newKids, cut⟩ := pair
        simp [detach_node, hid, hc] at h
        rcases h with ⟨rfl, rfl⟩
        have hkid := detach_target_mem kids newKids cut id hc
        have hrestNot : id ∉ ids rest := by
          intro hm
          exact (hdisj id hkid id hm) rfl
        have hrootRestNot : id ∉ rootIds rest := by
          intro hm
          exact hrestNot (rootIds_mem_ids rest id hm)
        have hrootNot : id ∉ rootIds (.node a kids rest) := by
          simp only [rootIds, List.mem_cons, not_or]
          exact ⟨Ne.symm hid, hrootRestNot⟩
        rw [List.erase_of_not_mem hrootNot]
        rfl
      | none =>
        cases hs : detach rest id with
        | none => simp [detach_node, hid, hc, hs] at h
        | some pair =>
          obtain ⟨newRest, cut⟩ := pair
          simp [detach_node, hid, hc, hs] at h
          rcases h with ⟨rfl, rfl⟩
          have hne : ¬(a.1 == id) := by simpa using hid
          simpa [rootIds, List.erase_cons_tail hne] using
            congrArg (fun xs => a.1 :: xs) (hr newRest cut hrn hs)

private theorem map_orElse_erase (x y : Option (List NodeId)) (id : NodeId) :
    ((x.orElse fun _ => y).map (fun xs => xs.erase id)) =
      (x.map (fun xs => xs.erase id)).orElse (fun _ =>
        y.map (fun xs => xs.erase id)) := by
  cases x <;> rfl

private theorem map_or_erase (x y : Option (List NodeId)) (id : NodeId) :
    (x.or y).map (fun xs => xs.erase id) =
      (x.map (fun xs => xs.erase id)).or
        (y.map (fun xs => xs.erase id)) := by
  cases x <;> rfl

theorem kidsOf_detach_outside (f remaining single : HostForest)
    (id parent : NodeId) (hnodup : f.ids.Nodup)
    (hdet : detach f id = some (remaining, single))
    (houtside : parent ∉ single.ids) :
    remaining.kidsOf parent =
      (f.kidsOf parent).map (fun xs => xs.erase id) := by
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
      have hpnot : a.1 ≠ parent := by
        intro heq
        apply houtside
        have ht : parent ∈ a.1 :: (ids kids ++ ids (.nil : HostForest)) := by
          simp [heq]
        simpa [ids, Forest.labels, List.map_append] using ht
      have hpkids : parent ∉ ids kids := by
        intro hm
        apply houtside
        have ht : parent ∈ a.1 :: (ids kids ++ ids (.nil : HostForest)) := by
          simp [hm]
        simpa [ids, Forest.labels, List.map_append] using ht
      have hrestNot : id ∉ ids rest := by
        intro hm
        exact hhead (List.mem_append.mpr (Or.inr (hid ▸ hm)))
      have hkidsNone := kidsOf_absent kids parent hpkids
      have herase := kidsOf_erase_absent rest parent id hrestNot
      simpa [kidsOf, hpnot, hkidsNone] using herase.symm
    · cases hc : detach kids id with
      | some pair =>
        obtain ⟨newKids, cut⟩ := pair
        simp [detach_node, hid, hc] at hdet
        rcases hdet with ⟨rfl, rfl⟩
        have hkid := detach_target_mem kids newKids cut id hc
        have hrestNot : id ∉ ids rest := by
          intro hm
          exact (hdisj id hkid id hm) rfl
        have hkidFrame := hk newKids cut hkn hc houtside
        have hrestFrame := kidsOf_erase_absent rest parent id hrestNot
        by_cases hp : a.1 = parent
        · have hroot := rootIds_detach_erase kids newKids cut id hkn hc
          simpa [kidsOf, hp] using hroot
        · simp [kidsOf, hp]
          rw [hkidFrame, map_or_erase, hrestFrame]
      | none =>
        cases hs : detach rest id with
        | none => simp [detach_node, hid, hc, hs] at hdet
        | some pair =>
          obtain ⟨newRest, cut⟩ := pair
          simp [detach_node, hid, hc, hs] at hdet
          rcases hdet with ⟨rfl, rfl⟩
          have hrestMem := detach_target_mem rest newRest cut id hs
          have hkidsNot : id ∉ ids kids := by
            intro hm
            exact (hdisj id hm id hrestMem) rfl
          have hkidsFrame := kidsOf_erase_absent kids parent id hkidsNot
          have hrestFrame := hr newRest cut hrn hs houtside
          by_cases hp : a.1 = parent
          · have hrootNot : id ∉ rootIds kids := by
              intro hm
              exact hkidsNot (rootIds_mem_ids kids id hm)
            simp [kidsOf, hp, List.erase_of_not_mem hrootNot]
          · simp [kidsOf, hp]
            rw [hrestFrame, map_or_erase, hkidsFrame]

theorem childrenLegal_detach (f remaining single : HostForest)
    (id : NodeId) (hf : childrenLegal f)
    (h : detach f id = some (remaining, single)) :
    childrenLegal remaining ∧ childrenLegal single := by
  induction f generalizing remaining single with
  | nil => simp [detach_nil] at h
  | node a kids rest hk hr =>
    rcases hf with ⟨hleaf, hkids, hrest⟩
    by_cases hid : a.1 = id
    · simp [detach_node, hid] at h
      rcases h with ⟨rfl, rfl⟩
      exact ⟨hrest, ⟨hleaf, hkids, trivial⟩⟩
    · cases hc : detach kids id with
      | some pair =>
        obtain ⟨newKids, cut⟩ := pair
        simp [detach_node, hid, hc] at h
        rcases h with ⟨rfl, rfl⟩
        have ⟨hklegal, hcut⟩ := hk newKids cut hkids hc
        have hleafNew : a.2.allowsChildren ≠ true → newKids = .nil := by
          intro hnot
          have hnil := hleaf hnot
          simp [hnil, detach_nil] at hc
        exact ⟨⟨hleafNew, hklegal, hrest⟩, hcut⟩
      | none =>
        cases hs : detach rest id with
        | none => simp [detach_node, hid, hc, hs] at h
        | some pair =>
          obtain ⟨newRest, cut⟩ := pair
          simp [detach_node, hid, hc, hs] at h
          rcases h with ⟨rfl, rfl⟩
          have ⟨hrlegal, hcut⟩ := hr newRest cut hrest hs
          exact ⟨⟨hleaf, hkids, hrlegal⟩, hcut⟩

theorem ids_detach_perm (f remaining single : HostForest) (id : NodeId)
    (h : detach f id = some (remaining, single)) :
    List.Perm (ids f) (ids remaining ++ ids single) := by
  induction f generalizing remaining single with
  | nil => simp [detach_nil] at h
  | node a kids rest hk hr =>
    by_cases hid : a.1 = id
    · simp [detach_node, hid] at h
      rcases h with ⟨rfl, rfl⟩
      simpa [ids, Forest.labels, List.map_append] using
        (List.perm_append_comm (l₁ := a.1 :: ids kids) (l₂ := ids rest))
    · cases hc : detach kids id with
      | some pair =>
        obtain ⟨newKids, cut⟩ := pair
        simp [detach_node, hid, hc] at h
        rcases h with ⟨rfl, rfl⟩
        have hkids := hk newKids cut hc
        have hstep : List.Perm (ids kids ++ ids rest)
            ((ids newKids ++ ids cut) ++ ids rest) := hkids.append_right _
        have hswap : List.Perm ((ids newKids ++ ids cut) ++ ids rest)
            ((ids newKids ++ ids rest) ++ ids cut) := by
          simpa only [List.append_assoc] using
            (List.perm_append_comm (l₁ := ids cut) (l₂ := ids rest)).append_left
              (ids newKids)
        simpa [ids, Forest.labels, List.map_append, List.append_assoc] using
          (hstep.trans hswap).cons a.1
      | none =>
        cases hs : detach rest id with
        | none => simp [detach_node, hid, hc, hs] at h
        | some pair =>
          obtain ⟨newRest, cut⟩ := pair
          simp [detach_node, hid, hc, hs] at h
          rcases h with ⟨rfl, rfl⟩
          simpa [ids, Forest.labels, List.map_append, List.append_assoc] using
            (hr newRest cut hs).append_left (a.1 :: ids kids)

theorem labels_detach_perm (f remaining single : HostForest) (id : NodeId)
    (h : detach f id = some (remaining, single)) :
    List.Perm (Forest.labels f)
      (Forest.labels remaining ++ Forest.labels single) := by
  induction f generalizing remaining single with
  | nil => simp [detach_nil] at h
  | node a kids rest hk hr =>
    by_cases hid : a.1 = id
    · simp [detach_node, hid] at h
      rcases h with ⟨rfl, rfl⟩
      simpa [Forest.labels, List.append_assoc] using
        (List.perm_append_comm (l₁ := a :: Forest.labels kids)
          (l₂ := Forest.labels rest))
    · cases hc : detach kids id with
      | some pair =>
        obtain ⟨newKids, cut⟩ := pair
        simp [detach_node, hid, hc] at h
        rcases h with ⟨rfl, rfl⟩
        have hstep : List.Perm (Forest.labels kids ++ Forest.labels rest)
            ((Forest.labels newKids ++ Forest.labels cut) ++
              Forest.labels rest) := (hk newKids cut hc).append_right _
        have hswap : List.Perm
            ((Forest.labels newKids ++ Forest.labels cut) ++ Forest.labels rest)
            ((Forest.labels newKids ++ Forest.labels rest) ++ Forest.labels cut) := by
          simpa only [List.append_assoc] using
            (List.perm_append_comm (l₁ := Forest.labels cut)
              (l₂ := Forest.labels rest)).append_left (Forest.labels newKids)
        simpa [Forest.labels, List.append_assoc] using
          (hstep.trans hswap).cons a
      | none =>
        cases hs : detach rest id with
        | none => simp [detach_node, hid, hc, hs] at h
        | some pair =>
          obtain ⟨newRest, cut⟩ := pair
          simp [detach_node, hid, hc, hs] at h
          rcases h with ⟨rfl, rfl⟩
          simpa [Forest.labels, List.append_assoc] using
            (hr newRest cut hs).append_left (a :: Forest.labels kids)

theorem propsOf_detach_outside (f remaining single : HostForest)
    (id q : NodeId) (props : Host.Props)
    (hnodup : f.ids.Nodup)
    (hdet : detach f id = some (remaining, single))
    (houtside : q ∉ single.ids)
    (hprops : f.propsOf q = some props) :
    remaining.propsOf q = some props := by
  have hmem := mem_of_propsOf_eq_some f q props hprops
  have hperm := labels_detach_perm f remaining single id hdet
  have hsplit := List.mem_append.mp (hperm.mem_iff.mp hmem)
  have hremMem : (q, props) ∈ Forest.labels remaining := by
    rcases hsplit with hrem | hsingle
    · exact hrem
    · exfalso
      apply houtside
      exact List.mem_map.mpr ⟨(q, props), hsingle, rfl⟩
  have hboth := (ids_detach_perm f remaining single id hdet).nodup hnodup
  have hremNodup := (List.nodup_append.mp hboth).1
  exact propsOf_of_mem remaining q props hremNodup hremMem

theorem detach_singleton (f remaining single : HostForest) (id : NodeId)
    (h : detach f id = some (remaining, single)) :
    ∃ a kids, single = .node a kids .nil := by
  induction f generalizing remaining single with
  | nil => simp [detach_nil] at h
  | node a kids rest hk hr =>
    by_cases hid : a.1 = id
    · simp [detach_node, hid] at h
      rcases h with ⟨rfl, rfl⟩
      exact ⟨a, kids, rfl⟩
    · cases hc : detach kids id with
      | some pair =>
        obtain ⟨newKids, cut⟩ := pair
        simp [detach_node, hid, hc] at h
        rcases h with ⟨rfl, rfl⟩
        exact hk newKids cut hc
      | none =>
        cases hs : detach rest id with
        | none => simp [detach_node, hid, hc, hs] at h
        | some pair =>
          obtain ⟨newRest, cut⟩ := pair
          simp [detach_node, hid, hc, hs] at h
          rcases h with ⟨rfl, rfl⟩
          exact hr newRest cut hs

theorem detach_single_root (f remaining single : HostForest) (id : NodeId)
    (h : detach f id = some (remaining, single)) :
    ∃ props kids, single = .node (id, props) kids .nil := by
  induction f generalizing remaining single with
  | nil => simp [detach_nil] at h
  | node a kids rest hk hr =>
    by_cases hid : a.1 = id
    · simp [detach_node, hid] at h
      rcases h with ⟨rfl, rfl⟩
      cases a with
      | mk aid props =>
        dsimp at hid
        subst aid
        exact ⟨props, kids, rfl⟩
    · cases hc : detach kids id with
      | some pair =>
        obtain ⟨newKids, cut⟩ := pair
        simp [detach_node, hid, hc] at h
        rcases h with ⟨rfl, rfl⟩
        exact hk newKids cut hc
      | none =>
        cases hs : detach rest id with
        | none => simp [detach_node, hid, hc, hs] at h
        | some pair =>
          obtain ⟨newRest, cut⟩ := pair
          simp [detach_node, hid, hc, hs] at h
          rcases h with ⟨rfl, rfl⟩
          exact hr newRest cut hs

/-- Insert a singleton at a post-detach sibling index. -/
def insertSiblingRef (f single : HostForest) (index : Nat) : Option HostForest :=
  match index, f, single with
  | 0, _, .node a kids .nil => some (.node a kids f)
  | _ + 1, .node a kids rest, _ =>
      (insertSiblingRef rest single (index - 1)).map (.node a kids ·)
  | _, _, _ => none

/-- Reattach a reversed sibling prefix without growing the control stack. -/
private def rebuildSiblingPrefix (revPrefix out : HostForest) : HostForest :=
  match revPrefix with
  | .nil => out
  | .node a kids rest => rebuildSiblingPrefix rest (.node a kids out)

private def insertSiblingLoop (f single : HostForest) (index : Nat)
    (revPrefix : HostForest) : Option HostForest :=
  match index, f, single with
  | 0, _, .node a kids .nil => some (rebuildSiblingPrefix revPrefix (.node a kids f))
  | n + 1, .node a kids rest, _ =>
      insertSiblingLoop rest single n (.node a kids revPrefix)
  | _, _, _ => none

private theorem insertSiblingLoop_eq (f single : HostForest) (index : Nat)
    (revPrefix : HostForest) :
    insertSiblingLoop f single index revPrefix =
      (insertSiblingRef f single index).map (rebuildSiblingPrefix revPrefix) := by
  induction index generalizing f revPrefix with
  | zero =>
    cases single with
    | nil => simp [insertSiblingLoop, insertSiblingRef]
    | node a kids rest => cases rest <;> simp [insertSiblingLoop, insertSiblingRef]
  | succ n ih =>
    cases f with
    | nil => simp [insertSiblingLoop, insertSiblingRef]
    | node a kids rest =>
      rw [insertSiblingLoop, ih]
      simp [insertSiblingRef, Option.map_map, Function.comp_def, rebuildSiblingPrefix]

/-- Insert a singleton at a post-detach sibling index. -/
def insertSibling (f single : HostForest) (index : Nat) : Option HostForest :=
  insertSiblingLoop f single index .nil

theorem insertSibling_eq_ref (f single : HostForest) (index : Nat) :
    insertSibling f single index = insertSiblingRef f single index := by
  simp [insertSibling, insertSiblingLoop_eq, rebuildSiblingPrefix]

theorem insertSibling_some_of_le (f kids : HostForest)
    (a : NodeId × Host.Props) (index : Nat)
    (hle : index ≤ f.rootIds.length) :
    ∃ out, insertSibling f (.node a kids .nil) index = some out := by
  simp only [insertSibling_eq_ref] at *
  induction index generalizing f with
  | zero => exact ⟨.node a kids f, by simp [insertSiblingRef]⟩
  | succ n ih =>
    cases f with
    | nil => simp [rootIds] at hle
    | node b own rest =>
      have htail : n ≤ (rootIds rest).length := by
        simpa [rootIds] using hle
      obtain ⟨later, hlater⟩ := ih rest htail
      exact ⟨.node b own later, by simp [insertSiblingRef, hlater]⟩

/-- The insertion index is measured in the sibling list after detachment. -/
theorem rootIds_insertSibling (f kids out : HostForest) (id : NodeId)
    (props : Host.Props) (index : Nat)
    (h : insertSibling f (.node (id, props) kids .nil) index = some out) :
    rootIds out = (rootIds f).take index ++ id :: (rootIds f).drop index := by
  simp only [insertSibling_eq_ref] at *
  induction index generalizing f out with
  | zero =>
    simp [insertSiblingRef] at h
    cases h
    simp [rootIds]
  | succ n ih =>
    cases f with
    | nil => simp [insertSiblingRef] at h
    | node a c rest =>
      simp only [insertSiblingRef] at h
      cases hi : insertSiblingRef rest (.node (id, props) kids .nil) n with
      | none => simp [hi] at h
      | some later =>
        simp [hi] at h
        cases h
        simpa [rootIds, List.take_succ_cons, List.drop_succ_cons] using
          congrArg (fun xs => a.1 :: xs) (ih rest later hi)

theorem kidsOf_insertSibling_outside (f kids out : HostForest)
    (id q : NodeId) (props : Host.Props) (index : Nat)
    (houtside : q ∉ ids (.node (id, props) kids .nil))
    (h : insertSibling f (.node (id, props) kids .nil) index = some out) :
    out.kidsOf q = f.kidsOf q := by
  simp only [insertSibling_eq_ref] at *
  have hneq : id ≠ q := by
    intro heq
    apply houtside
    have ht : q ∈ id :: (ids kids ++ ids (.nil : HostForest)) := by simp [heq]
    simpa [ids, Forest.labels, List.map_append] using ht
  have hkidsNot : q ∉ ids kids := by
    intro hm
    apply houtside
    have ht : q ∈ id :: (ids kids ++ ids (.nil : HostForest)) := by simp [hm]
    simpa [ids, Forest.labels, List.map_append] using ht
  have hkidsNone := kidsOf_absent kids q hkidsNot
  induction index generalizing f out with
  | zero =>
    simp [insertSiblingRef] at h
    cases h
    simp [kidsOf, hneq, hkidsNone]
  | succ n ih =>
    cases f with
    | nil => simp [insertSiblingRef] at h
    | node a own rest =>
      cases hi : insertSiblingRef rest (.node (id, props) kids .nil) n with
      | none => simp [insertSiblingRef, hi] at h
      | some later =>
        simp [insertSiblingRef, hi] at h
        cases h
        by_cases hq : a.1 = q
        · simp [kidsOf, hq]
        · simp [kidsOf, hq, ih rest later hi]

theorem childrenLegal_insertSibling (f kids out : HostForest)
    (a : NodeId × Host.Props) (index : Nat)
    (hf : childrenLegal f)
    (hs : childrenLegal (.node a kids .nil))
    (h : insertSibling f (.node a kids .nil) index = some out) :
    childrenLegal out := by
  simp only [insertSibling_eq_ref] at *
  induction index generalizing f out with
  | zero =>
    simp [insertSiblingRef] at h
    cases h
    rcases hs with ⟨hleaf, hkids, _⟩
    exact ⟨hleaf, hkids, hf⟩
  | succ n ih =>
    cases f with
    | nil => simp [insertSiblingRef] at h
    | node b bk rest =>
      rcases hf with ⟨hleaf, hbk, hrest⟩
      cases hi : insertSiblingRef rest (.node a kids .nil) n with
      | none => simp [insertSiblingRef, hi] at h
      | some later =>
        simp [insertSiblingRef, hi] at h
        cases h
        exact ⟨hleaf, hbk, ih rest later hrest hi⟩

theorem ids_insertSibling_perm (f kids out : HostForest)
    (a : NodeId × Host.Props) (index : Nat)
    (h : insertSibling f (.node a kids .nil) index = some out) :
    List.Perm (ids out) (ids f ++ ids (.node a kids .nil)) := by
  simp only [insertSibling_eq_ref] at *
  induction index generalizing f out with
  | zero =>
    simp [insertSiblingRef] at h
    cases h
    simpa [ids, Forest.labels, List.map_append] using
      (List.perm_append_comm (l₁ := a.1 :: ids kids) (l₂ := ids f))
  | succ n ih =>
    cases f with
    | nil => simp [insertSiblingRef] at h
    | node b bk rest =>
      cases hi : insertSiblingRef rest (.node a kids .nil) n with
      | none => simp [insertSiblingRef, hi] at h
      | some later =>
        simp [insertSiblingRef, hi] at h
        cases h
        simpa [ids, Forest.labels, List.map_append, List.append_assoc] using
          (ih rest later hi).append_left (b.1 :: ids bk)

theorem labels_insertSibling_perm (f kids out : HostForest)
    (a : NodeId × Host.Props) (index : Nat)
    (h : insertSibling f (.node a kids .nil) index = some out) :
    List.Perm (Forest.labels out)
      (Forest.labels f ++ Forest.labels (.node a kids .nil)) := by
  simp only [insertSibling_eq_ref] at *
  induction index generalizing f out with
  | zero =>
    simp [insertSiblingRef] at h
    cases h
    simpa [Forest.labels] using
      (List.perm_append_comm (l₁ := a :: Forest.labels kids)
        (l₂ := Forest.labels f))
  | succ n ih =>
    cases f with
    | nil => simp [insertSiblingRef] at h
    | node b bk rest =>
      cases hi : insertSiblingRef rest (.node a kids .nil) n with
      | none => simp [insertSiblingRef, hi] at h
      | some later =>
        simp [insertSiblingRef, hi] at h
        cases h
        simpa [Forest.labels, List.append_assoc] using
          (ih rest later hi).append_left (b :: Forest.labels bk)

def insertBelow (f : HostForest) (parent : NodeId) (single : HostForest)
    (index : Nat) : Option HostForest :=
  match f with
  | .nil => none
  | .node a kids rest =>
      if a.1 == parent then
        (insertSibling kids single index).map (fun newKids => .node a newKids rest)
      else
        match insertBelow kids parent single index with
        | some newKids => some (.node a newKids rest)
        | none => (insertBelow rest parent single index).map (.node a kids ·)

theorem insertBelow_target_mem (f out single : HostForest)
    (parent : NodeId) (index : Nat)
    (h : insertBelow f parent single index = some out) : parent ∈ f.ids := by
  induction f generalizing out with
  | nil => simp [insertBelow] at h
  | node a kids rest hk hr =>
    by_cases hp : a.1 = parent
    · have ht : parent ∈ a.1 :: (ids kids ++ ids rest) := by simp [hp]
      simpa [ids, Forest.labels, List.map_append] using ht
    · cases hc : insertBelow kids parent single index with
      | some newKids =>
        have hm := hk newKids hc
        have ht : parent ∈ a.1 :: (ids kids ++ ids rest) := by simp [hm]
        simpa [ids, Forest.labels, List.map_append] using ht
      | none =>
        cases hs : insertBelow rest parent single index with
        | none => simp [insertBelow, hp, hc, hs] at h
        | some newRest =>
          have hm := hr newRest hs
          have ht : parent ∈ a.1 :: (ids kids ++ ids rest) := by simp [hm]
          simpa [ids, Forest.labels, List.map_append] using ht

theorem insertBelow_some_of_kidsOf (f kids : HostForest)
    (a : NodeId × Host.Props) (parent : NodeId) (index : Nat)
    (xs : List NodeId) (hchildren : f.kidsOf parent = some xs)
    (hle : index ≤ xs.length) :
    ∃ out, insertBelow f parent (.node a kids .nil) index = some out := by
  induction f generalizing xs with
  | nil => simp [kidsOf] at hchildren
  | node b own rest hk hr =>
    by_cases hp : b.1 = parent
    · simp [kidsOf, hp] at hchildren
      subst xs
      obtain ⟨newOwn, hi⟩ := insertSibling_some_of_le own kids a index hle
      exact ⟨.node b newOwn rest, by simp [insertBelow, hp, hi]⟩
    · cases hc : kidsOf own parent with
      | some ownList =>
        simp [kidsOf, hp, hc] at hchildren
        subst xs
        obtain ⟨newOwn, hi⟩ := hk ownList hc hle
        exact ⟨.node b newOwn rest, by simp [insertBelow, hp, hi]⟩
      | none =>
        have hrest : kidsOf rest parent = some xs := by
          simpa [kidsOf, hp, hc] using hchildren
        obtain ⟨newRest, hi⟩ := hr xs hrest hle
        cases hk' : insertBelow own parent (.node a kids .nil) index with
        | some newOwn =>
          exact ⟨.node b newOwn rest, by simp [insertBelow, hp, hk']⟩
        | none =>
          exact ⟨.node b own newRest, by simp [insertBelow, hp, hk', hi]⟩

theorem rootIds_insertBelow (f out single : HostForest) (parent : NodeId)
    (index : Nat) (h : insertBelow f parent single index = some out) :
    rootIds out = rootIds f := by
  induction f generalizing out with
  | nil => simp [insertBelow] at h
  | node a kids rest hk hr =>
    by_cases hp : a.1 = parent
    · cases hi : insertSibling kids single index with
      | none => simp [insertBelow, hp, hi] at h
      | some newKids =>
        simp [insertBelow, hp, hi] at h
        cases h
        rfl
    · cases hk' : insertBelow kids parent single index with
      | some newKids =>
        simp [insertBelow, hp, hk'] at h
        cases h
        rfl
      | none =>
        cases hr' : insertBelow rest parent single index with
        | none => simp [insertBelow, hp, hk', hr'] at h
        | some newRest =>
          simp [insertBelow, hp, hk', hr'] at h
          cases h
          simpa [rootIds] using congrArg (fun xs => a.1 :: xs)
            (hr newRest hr')

theorem kidsOf_insertBelow_target (f out kids : HostForest)
    (parent id : NodeId) (props : Host.Props) (index : Nat)
    (hnodup : f.ids.Nodup)
    (h : insertBelow f parent (.node (id, props) kids .nil) index = some out) :
    ∃ prior, f.kidsOf parent = some prior ∧
      out.kidsOf parent = some
        (prior.take index ++ id :: prior.drop index) := by
  induction f generalizing out with
  | nil => simp [insertBelow] at h
  | node a own rest hk hr =>
    have hn : (a.1 :: (ids own ++ ids rest)).Nodup := by
      simpa [ids, Forest.labels, List.map_append] using hnodup
    obtain ⟨hhead, htail⟩ := List.nodup_cons.mp hn
    obtain ⟨hown, hrest, hdisj⟩ := List.nodup_append.mp htail
    by_cases hp : a.1 = parent
    · cases hi : insertSibling own (.node (id, props) kids .nil) index with
      | none => simp [insertBelow, hp, hi] at h
      | some newOwn =>
        simp [insertBelow, hp, hi] at h
        cases h
        refine ⟨rootIds own, ?_, ?_⟩
        · simp [kidsOf, hp]
        · simp [kidsOf, hp,
            rootIds_insertSibling own kids newOwn id props index hi]
    · cases hc : insertBelow own parent (.node (id, props) kids .nil) index with
      | some newOwn =>
        simp [insertBelow, hp, hc] at h
        cases h
        obtain ⟨prior, hprior, hnew⟩ := hk newOwn hown hc
        refine ⟨prior, ?_, ?_⟩
        · simp [kidsOf, hp, hprior]
        · simp [kidsOf, hp, hnew]
      | none =>
        cases hs : insertBelow rest parent (.node (id, props) kids .nil) index with
        | none => simp [insertBelow, hp, hc, hs] at h
        | some newRest =>
          simp [insertBelow, hp, hc, hs] at h
          cases h
          have hparentRest := insertBelow_target_mem rest newRest
            (.node (id, props) kids .nil) parent index hs
          have hparentOwn : parent ∉ ids own := by
            intro hm
            exact (hdisj parent hm parent hparentRest) rfl
          have habs := kidsOf_absent own parent hparentOwn
          obtain ⟨prior, hprior, hnew⟩ := hr newRest hrest hs
          refine ⟨prior, ?_, ?_⟩
          · simp [kidsOf, hp, habs, hprior]
          · simp [kidsOf, hp, habs, hnew]

theorem kidsOf_insertBelow_outside (f out kids : HostForest)
    (parent id q : NodeId) (props : Host.Props) (index : Nat)
    (hneq : q ≠ parent)
    (houtside : q ∉ ids (.node (id, props) kids .nil))
    (h : insertBelow f parent (.node (id, props) kids .nil) index = some out) :
    out.kidsOf q = f.kidsOf q := by
  induction f generalizing out with
  | nil => simp [insertBelow] at h
  | node a own rest hk hr =>
    by_cases hp : a.1 = parent
    · cases hi : insertSibling own (.node (id, props) kids .nil) index with
      | none => simp [insertBelow, hp, hi] at h
      | some newOwn =>
        simp [insertBelow, hp, hi] at h
        cases h
        have hroot : a.1 ≠ q := by
          intro heq
          exact hneq (heq.symm.trans hp)
        have hframe := kidsOf_insertSibling_outside own kids newOwn id q
          props index houtside hi
        simp [kidsOf, hroot, hframe]
    · cases hc : insertBelow own parent (.node (id, props) kids .nil) index with
      | some newOwn =>
        simp [insertBelow, hp, hc] at h
        cases h
        by_cases hroot : a.1 = q
        · have hids := rootIds_insertBelow own newOwn
            (.node (id, props) kids .nil) parent index hc
          simp [kidsOf, hroot, hids]
        · have hframe := hk newOwn hc
          simp [kidsOf, hroot, hframe]
      | none =>
        cases hs : insertBelow rest parent (.node (id, props) kids .nil) index with
        | none => simp [insertBelow, hp, hc, hs] at h
        | some newRest =>
          simp [insertBelow, hp, hc, hs] at h
          cases h
          by_cases hroot : a.1 = q
          · simp [kidsOf, hroot]
          · have hframe := hr newRest hs
            simp [kidsOf, hroot, hframe]

theorem childrenLegal_insertBelow (f out kids : HostForest)
    (a : NodeId × Host.Props) (parent : NodeId) (index : Nat)
    (hf : childrenLegal f) (hs : childrenLegal (.node a kids .nil))
    (hparent : ∀ b ∈ Forest.labels f, b.1 = parent → b.2.allowsChildren = true)
    (h : insertBelow f parent (.node a kids .nil) index = some out) :
    childrenLegal out := by
  induction f generalizing out with
  | nil => simp [insertBelow] at h
  | node b bk rest hk hr =>
    rcases hf with ⟨hleaf, hbk, hrest⟩
    have hpk : ∀ c ∈ Forest.labels bk, c.1 = parent → c.2.allowsChildren = true := by
      intro c hc heq
      exact hparent c (by simp [Forest.labels, hc]) heq
    have hpr : ∀ c ∈ Forest.labels rest, c.1 = parent → c.2.allowsChildren = true := by
      intro c hc heq
      exact hparent c (by simp [Forest.labels, hc]) heq
    by_cases hb : b.1 = parent
    · have hgroup : b.2.allowsChildren = true := hparent b (by simp [Forest.labels]) hb
      cases hi : insertSibling bk (.node a kids .nil) index with
      | none => simp [insertBelow, hb, hi] at h
      | some newKids =>
        simp [insertBelow, hb, hi] at h
        cases h
        exact ⟨(by simp [hgroup]),
          childrenLegal_insertSibling bk kids newKids a index hbk hs hi, hrest⟩
    · cases hc : insertBelow bk parent (.node a kids .nil) index with
      | some newKids =>
        simp [insertBelow, hb, hc] at h
        cases h
        have hleafNew : b.2.allowsChildren ≠ true → newKids = .nil := by
          intro hnot
          have hnil := hleaf hnot
          simp [hnil, insertBelow] at hc
        exact ⟨hleafNew, hk newKids hbk hpk hc, hrest⟩
      | none =>
        cases hr' : insertBelow rest parent (.node a kids .nil) index with
        | none => simp [insertBelow, hb, hc, hr'] at h
        | some newRest =>
          simp [insertBelow, hb, hc, hr'] at h
          cases h
          exact ⟨hleaf, hbk, hr newRest hrest hpr hr'⟩

theorem ids_insertBelow_perm (f out kids : HostForest)
    (a : NodeId × Host.Props) (parent : NodeId) (index : Nat)
    (h : insertBelow f parent (.node a kids .nil) index = some out) :
    List.Perm (ids out) (ids f ++ ids (.node a kids .nil)) := by
  induction f generalizing out with
  | nil => simp [insertBelow] at h
  | node b bk rest hk hr =>
    by_cases hb : b.1 = parent
    · cases hi : insertSibling bk (.node a kids .nil) index with
      | none => simp [insertBelow, hb, hi] at h
      | some newKids =>
        simp [insertBelow, hb, hi] at h
        cases h
        have hkids := ids_insertSibling_perm bk kids newKids a index hi
        have hstep := (hkids.append_right (ids rest)).cons b.1
        have hswap : List.Perm ((ids bk ++ ids (.node a kids .nil)) ++ ids rest)
            ((ids bk ++ ids rest) ++ ids (.node a kids .nil)) := by
          simpa only [List.append_assoc] using
            (List.perm_append_comm
              (l₁ := ids (.node a kids .nil)) (l₂ := ids rest)).append_left (ids bk)
        simpa [ids, Forest.labels, List.map_append, List.append_assoc] using
          hstep.trans (hswap.cons b.1)
    · cases hc : insertBelow bk parent (.node a kids .nil) index with
      | some newKids =>
        simp [insertBelow, hb, hc] at h
        cases h
        have hkids := (hk newKids hc).append_right (ids rest)
        have hswap : List.Perm ((ids bk ++ ids (.node a kids .nil)) ++ ids rest)
            ((ids bk ++ ids rest) ++ ids (.node a kids .nil)) := by
          simpa only [List.append_assoc] using
            (List.perm_append_comm
              (l₁ := ids (.node a kids .nil)) (l₂ := ids rest)).append_left (ids bk)
        simpa [ids, Forest.labels, List.map_append, List.append_assoc] using
          (hkids.trans hswap).cons b.1
      | none =>
        cases hr' : insertBelow rest parent (.node a kids .nil) index with
        | none => simp [insertBelow, hb, hc, hr'] at h
        | some newRest =>
          simp [insertBelow, hb, hc, hr'] at h
          cases h
          simpa [ids, Forest.labels, List.map_append, List.append_assoc] using
            (hr newRest hr').append_left (b.1 :: ids bk)

theorem labels_insertBelow_perm (f out kids : HostForest)
    (a : NodeId × Host.Props) (parent : NodeId) (index : Nat)
    (h : insertBelow f parent (.node a kids .nil) index = some out) :
    List.Perm (Forest.labels out)
      (Forest.labels f ++ Forest.labels (.node a kids .nil)) := by
  induction f generalizing out with
  | nil => simp [insertBelow] at h
  | node b bk rest hk hr =>
    by_cases hb : b.1 = parent
    · cases hi : insertSibling bk (.node a kids .nil) index with
      | none => simp [insertBelow, hb, hi] at h
      | some newKids =>
        simp [insertBelow, hb, hi] at h
        cases h
        have hkids := labels_insertSibling_perm bk kids newKids a index hi
        have hstep := (hkids.append_right (Forest.labels rest)).cons b
        have hswap : List.Perm
            ((Forest.labels bk ++ Forest.labels (.node a kids .nil)) ++
              Forest.labels rest)
            ((Forest.labels bk ++ Forest.labels rest) ++
              Forest.labels (.node a kids .nil)) := by
          simpa only [List.append_assoc] using
            (List.perm_append_comm
              (l₁ := Forest.labels (.node a kids .nil))
              (l₂ := Forest.labels rest)).append_left (Forest.labels bk)
        simpa [Forest.labels, List.append_assoc] using
          hstep.trans (hswap.cons b)
    · cases hc : insertBelow bk parent (.node a kids .nil) index with
      | some newKids =>
        simp [insertBelow, hb, hc] at h
        cases h
        have hkids := (hk newKids hc).append_right (Forest.labels rest)
        have hswap : List.Perm
            ((Forest.labels bk ++ Forest.labels (.node a kids .nil)) ++
              Forest.labels rest)
            ((Forest.labels bk ++ Forest.labels rest) ++
              Forest.labels (.node a kids .nil)) := by
          simpa only [List.append_assoc] using
            (List.perm_append_comm
              (l₁ := Forest.labels (.node a kids .nil))
              (l₂ := Forest.labels rest)).append_left (Forest.labels bk)
        simpa [Forest.labels, List.append_assoc] using
          (hkids.trans hswap).cons b
      | none =>
        cases hr' : insertBelow rest parent (.node a kids .nil) index with
        | none => simp [insertBelow, hb, hc, hr'] at h
        | some newRest =>
          simp [insertBelow, hb, hc, hr'] at h
          cases h
          simpa [Forest.labels, List.append_assoc] using
            (hr newRest hr').append_left (b :: Forest.labels bk)

def changeProps (f : HostForest) (id : NodeId) (p : Host.Props) : HostForest :=
  match f with
  | .nil => .nil
  | .node a kids rest =>
      .node (if a.1 == id then (a.1, p) else a)
        (changeProps kids id p) (changeProps rest id p)

theorem labels_changeProps (f : HostForest) (id : NodeId) (p : Host.Props) :
    Forest.labels (changeProps f id p) =
      (Forest.labels f).map (fun a => if a.1 == id then (a.1, p) else a) := by
  induction f with
  | nil => rfl
  | node a kids rest hk hr =>
    simp [changeProps, Forest.labels, List.map_append, hk, hr]

theorem childrenLegal_changeProps (f : HostForest) (id : NodeId)
    (p : Host.Props) (hlegal : childrenLegal f)
    (hgroup : ∀ a ∈ Forest.labels f, a.1 = id →
      (a.2.allowsChildren = true ↔ p.allowsChildren = true)) :
    childrenLegal (changeProps f id p) := by
  induction f with
  | nil => trivial
  | node a kids rest hk hr =>
    rcases hlegal with ⟨hleaf, hkids, hrest⟩
    have hkg : ∀ b ∈ Forest.labels kids, b.1 = id →
        (b.2.allowsChildren = true ↔ p.allowsChildren = true) := by
      intro b hb heq
      exact hgroup b (by simp [Forest.labels, hb]) heq
    have hrg : ∀ b ∈ Forest.labels rest, b.1 = id →
        (b.2.allowsChildren = true ↔ p.allowsChildren = true) := by
      intro b hb heq
      exact hgroup b (by simp [Forest.labels, hb]) heq
    by_cases hid : a.1 = id
    · simp [changeProps, hid, childrenLegal]
      exact ⟨(by
        intro hp
        have hold : a.2.allowsChildren ≠ true := by
          intro hg
          have ht := (hgroup a (by simp [Forest.labels]) hid).mp hg
          simp [hp] at ht
        simp [hleaf hold, changeProps]), hk hkids hkg, hr hrest hrg⟩
    · simp [changeProps, hid, childrenLegal]
      exact ⟨(by
        intro hp
        simp [hleaf (by simpa using hp), changeProps]), hk hkids hkg, hr hrest hrg⟩

theorem rootIds_changeProps (f : HostForest) (id : NodeId) (p : Host.Props) :
    rootIds (changeProps f id p) = rootIds f := by
  induction f with
  | nil => rfl
  | node a kids rest hk hr =>
    simp only [changeProps, rootIds]
    split <;> simp [hr]

theorem ids_changeProps (f : HostForest) (id : NodeId) (p : Host.Props) :
    ids (changeProps f id p) = ids f := by
  induction f with
  | nil => rfl
  | node a kids rest hk hr =>
    simp only [ids] at hk hr
    simp only [changeProps, ids, Forest.labels, List.map_cons, List.map_append]
    split <;> simp [hk, hr]

theorem propsOf_changeProps_target (f : HostForest) (id : NodeId)
    (old p : Host.Props) (hnodup : f.ids.Nodup)
    (hfound : f.propsOf id = some old) :
    (changeProps f id p).propsOf id = some p := by
  have hm := mem_of_propsOf_eq_some f id old hfound
  have ht : (id, p) ∈ Forest.labels (changeProps f id p) := by
    rw [labels_changeProps]
    have heq : (id == id) = true := by simp
    exact List.mem_map.mpr ⟨(id, old), hm, by simp ⟩
  apply propsOf_of_mem
  · simpa [ids_changeProps] using hnodup
  · exact ht

theorem propsOf_changeProps_other (f : HostForest) (id other : NodeId)
    (p q : Host.Props) (hnodup : f.ids.Nodup)
    (hneq : other ≠ id) (hfound : f.propsOf other = some q) :
    (changeProps f id p).propsOf other = some q := by
  have hm := mem_of_propsOf_eq_some f other q hfound
  have ht : (other, q) ∈ Forest.labels (changeProps f id p) := by
    rw [labels_changeProps]
    have heq : (other == id) = false := by simpa using hneq
    exact List.mem_map.mpr ⟨(other, q), hm, by simp [heq]⟩
  apply propsOf_of_mem
  · simpa [ids_changeProps] using hnodup
  · exact ht

theorem propsOf_changeProps_other_all (f : HostForest) (id other : NodeId)
    (p : Host.Props) (hnodup : f.ids.Nodup) (hneq : other ≠ id) :
    (changeProps f id p).propsOf other = f.propsOf other := by
  cases h : f.propsOf other with
  | some q => exact propsOf_changeProps_other f id other p q hnodup hneq h
  | none =>
    cases hc : (changeProps f id p).propsOf other with
    | none => rfl
    | some q =>
      have hmem := mem_of_propsOf_eq_some (changeProps f id p) other q hc
      have hid : other ∈ f.ids := by
        have hh : other ∈ (changeProps f id p).ids := by
          exact List.mem_map.mpr ⟨(other, q), hmem, rfl⟩
        simpa [ids_changeProps] using hh
      obtain ⟨a, ha, haid⟩ := List.mem_map.mp hid
      have ha' : (other, a.2) ∈ Forest.labels f := by
        cases a with
        | mk aid ap =>
          dsimp at haid
          subst aid
          exact ha
      have hfound := propsOf_of_mem f other a.2 hnodup ha'
      simp [h] at hfound

theorem kidsOf_changeProps (f : HostForest) (id target : NodeId)
    (p : Host.Props) :
    kidsOf (changeProps f id p) target = kidsOf f target := by
  induction f with
  | nil => rfl
  | node a kids rest hk hr =>
    simp only [changeProps, kidsOf]
    split <;> simp [rootIds_changeProps, hk, hr]

end HostForest

def optionOrError (o : Option α) (err : Host.HostErr) : Except Host.HostErr α :=
  match o with
  | none => .error err
  | some value => .ok value

/-- Operation semantics over the actual recursive forest. An error does not
    publish the intermediate state; runBatch is likewise pure and atomic. -/
def runOp (s : HState) : Host.Op → Except Host.HostErr HState
  | .create id props => do
      if s.forest.contains id then throw .duplicateId
      let expected ← optionOrError s.nextNodeId .allocationExhausted
      if id != expected then throw .nonFreshId
      let advanced := s.nextId + 1
      let extended := s.forest.append (id, props)
      return {s with nextId := advanced, forest := extended}
  | .remove id => do
      if !(s.forest.contains id) then throw .missingTarget
      pure {s with forest := s.forest.prune id}
  | .place id parent index => do
      let (remaining, single) ← optionOrError (s.forest.detach id) .missingTarget
      let placed ← match parent with
        | none => optionOrError (remaining.insertSibling single index) .invalidPlacement
        | some p => do
          if single.contains p then throw .cycle
          let parentProps ← optionOrError (remaining.propsOf p) .missingParent
          if !parentProps.allowsChildren then throw .wrongKind
          optionOrError (remaining.insertBelow p single index) .invalidPlacement
      pure {s with forest := placed}
  | .setText id value => do
      let old ← optionOrError (s.forest.propsOf id) .missingTarget
      match old with
      | .text _ => pure {s with forest := s.forest.changeProps id (.text value)}
      | _ => throw .wrongKind
  | .setElement id props policy => do
      let old ← optionOrError (s.forest.propsOf id) .missingTarget
      match old with
      | .element prior =>
          if prior.content.mountKey != props.content.mountKey || !Host.validValueWrite props policy then throw .wrongKind
          if !props.valid then throw .wrongKind
          if !decide (HostForest.childrenLegal (s.forest.changeProps id (.element props))) then throw .wrongKind
          pure {s with forest := s.forest.changeProps id (.element props)}
      | _ => throw .wrongKind
def runBatch (s : HState) : List Host.Op → Except Host.HostErr HState
  | [] => .ok s
  | op :: ops => do runBatch (← runOp s op) ops

@[simp] theorem runBatch_nil (s : HState) : runBatch s [] = .ok s := rfl

theorem runBatch_append (s : HState) (xs ys : List Host.Op) :
    runBatch s (xs ++ ys) = (runBatch s xs).bind (fun mid => runBatch mid ys) := by
  induction xs generalizing s with
  | nil => simp [runBatch, Except.bind]
  | cons x xs ih =>
    simp only [List.cons_append, runBatch]
    cases h : runOp s x with
    | error e => simp [bind, Except.bind]
    | ok next => simpa [h, bind, Except.bind] using ih next

theorem runOp_setText_eq (s next : HState) (id : NodeId) (value : String)
    (h : runOp s (.setText id value) = .ok next) :
    next = {s with forest := s.forest.changeProps id (.text value)} := by
  cases hp : s.forest.propsOf id with
  | none => simp [runOp, optionOrError, hp, bind, Except.bind] at h
  | some old =>
    cases old with
    | text prior =>
      simp [runOp, optionOrError, hp, bind, Except.bind, pure, Pure.pure] at h
      cases h
      rfl
    | element _ => simp [runOp, optionOrError, hp, bind, Except.bind] at h

theorem runOp_setText_frame (s next : HState) (id : NodeId) (value : String)
    (h : runOp s (.setText id value) = .ok next) :
    next.epoch = s.epoch ∧ next.nextId = s.nextId ∧
    next.capacity = s.capacity ∧ next.forest.ids = s.forest.ids ∧
    next.forest.rootIds = s.forest.rootIds ∧
    (∀ other, next.forest.kidsOf other = s.forest.kidsOf other) := by
  rw [runOp_setText_eq s next id value h]
  simp [HostForest.ids_changeProps, HostForest.rootIds_changeProps,
    HostForest.kidsOf_changeProps]

theorem runOp_remove_eq (s next : HState) (id : NodeId)
    (h : runOp s (.remove id) = .ok next) :
    next = {s with forest := s.forest.prune id} := by
  cases hc : s.forest.contains id with
  | false => simp [runOp, hc, throw, Functor.map, Except.map] at h
  | true =>
    simp [runOp, hc] at h
    cases h
    rfl

theorem runOp_remove_valid (s next : HState) (id : NodeId)
    (hv : HValid s) (h : runOp s (.remove id) = .ok next) :
    HValid next := by
  rw [runOp_remove_eq s next id h]
  rcases hv with ⟨hcap, hnodup, hserial, hlegal⟩
  exact ⟨hcap, HostForest.nodup_ids_prune s.forest id hnodup,
    (fun found hf => hserial found (HostForest.mem_ids_prune s.forest id found hf)),
    HostForest.childrenLegal_prune s.forest id hlegal⟩

theorem create_result_valid (s : HState) (id : NodeId) (props : Host.Props)
    (hv : HValid s) (hroom : s.nextId < s.capacity)
    (hserial : id.serial = s.nextId) :
    HValid ({ s with nextId := s.nextId + 1, forest := s.forest.append (id, props) }) := by
  rcases hv with ⟨_, hnodup, hbound, hlegal⟩
  dsimp only [HValid, HostForest.valid] at ⊢
  have hfresh : id ∉ s.forest.ids := by
    intro hmem
    have hlt := hbound id hmem
    omega
  refine ⟨by omega, ?_, ?_, HostForest.childrenLegal_append_leaf s.forest id props hlegal⟩
  · rw [HostForest.ids_append_leaf]
    apply List.nodup_append.mpr
    refine ⟨hnodup, by simp, ?_⟩
    intro a ha b hb
    simp only [List.mem_singleton] at hb
    subst b
    intro heq
    subst a
    exact hfresh ha
  · intro found hmem
    rw [HostForest.ids_append_leaf] at hmem
    rcases List.mem_append.mp hmem with hold | hnew
    · have hlt := hbound found hold
      omega
    · simp only [List.mem_singleton] at hnew
      subst found
      omega

theorem nextNodeId_some (s : HState) (id : NodeId)
    (h : s.nextNodeId = some id) :
    s.nextId < s.capacity ∧ id.serial = s.nextId := by
  unfold HState.nextNodeId HState.allocationStub Host.nextNodeId at h
  split at h
  · next hroom =>
    cases h
    exact ⟨hroom, rfl⟩
  · simp at h

theorem runOp_create_serial (s : HState) (id : NodeId)
    (props : Host.Props) (hv : HValid s)
    (hroom : s.nextId < s.capacity) (hserial : id.serial = s.nextId) :
    runOp s (.create id props) =
      .ok ({s with nextId := s.nextId + 1, forest := s.forest.append (id, props)}) := by
  have hnot : s.forest.contains id = false := by
    have hmem : id ∉ s.forest.ids := by
      intro hm
      have hb := hv.2.2.1 id hm
      omega
    simpa [HostForest.contains] using hmem
  cases hn : s.nextNodeId with
  | none =>
    simp [HState.nextNodeId, Host.nextNodeId,
      HState.allocationStub, hroom] at hn
  | some expected =>
    have he := (nextNodeId_some s expected hn).2
    have hid : id = expected := by
      cases id
      cases expected
      simp_all
    rw [hid] at hnot
    simp [runOp, hnot, hn, hid, optionOrError, bind, Except.bind]
    rfl

def appendLabels (f : HostForest) (labels : List (NodeId × Host.Props)) : HostForest :=
  labels.foldl (fun result a => result.append a) f

theorem labels_appendLabels (f : HostForest)
    (labels : List (NodeId × Host.Props)) :
    Forest.labels (appendLabels f labels) = Forest.labels f ++ labels := by
  induction labels generalizing f with
  | nil => simp [appendLabels]
  | cons a rest ih =>
    change Forest.labels (appendLabels (f.append a) rest) =
      Forest.labels f ++ a :: rest
    rw [ih, HostForest.labels_append_leaf]
    simp [List.append_assoc]

theorem runBatch_create_serials (s : HState)
    (labels : List (NodeId × Host.Props))
    (hv : HValid s) (hcapacity : s.nextId + labels.length ≤ s.capacity)
    (hserials : labels.map (fun a => a.1.serial) =
      List.range' s.nextId labels.length) :
    runBatch s (labels.map (fun a => Host.Op.create a.1 a.2)) =
      .ok ({s with nextId := s.nextId + labels.length, forest := appendLabels s.forest labels}) := by
  induction labels generalizing s with
  | nil => simp [appendLabels]
  | cons a rest ih =>
    have hfirst : a.1.serial = s.nextId := by
      have ht := congrArg (fun xs : List Nat => xs.head?) hserials
      simpa [List.range'] using ht
    have hroom : s.nextId < s.capacity := by
      simp only [List.length_cons] at hcapacity
      omega
    let mid : HState := {s with nextId := s.nextId + 1, forest := s.forest.append a}
    have hop : runOp s (.create a.1 a.2) = .ok mid :=
      runOp_create_serial s a.1 a.2 hv hroom hfirst
    have hvMid : HValid mid := create_result_valid s a.1 a.2 hv hroom hfirst
    have hrestSerials : rest.map (fun x => x.1.serial) =
        List.range' mid.nextId rest.length := by
      have ht := congrArg List.tail hserials
      simpa [mid, List.range'] using ht
    have hrestCap : mid.nextId + rest.length ≤ mid.capacity := by
      dsimp [mid]
      simp only [List.length_cons] at hcapacity
      omega
    have htail := ih mid hvMid hrestCap hrestSerials
    simp only [List.map_cons, runBatch]
    rw [hop]
    have hn : s.nextId + 1 + rest.length = s.nextId + (rest.length + 1) := by omega
    simpa [mid, appendLabels, hn, bind, Except.bind] using htail

theorem runOp_create_valid (s next : HState) (id : NodeId)
    (props : Host.Props) (hv : HValid s)
    (h : runOp s (.create id props) = .ok next) :
    HValid next := by
  cases hd : s.forest.contains id with
  | true => simp [runOp, hd, throw, throwThe, bind, Except.bind] at h
  | false =>
    cases he : s.nextNodeId with
    | none => simp [runOp, hd, he, optionOrError, bind, Except.bind] at h
    | some expected =>
      by_cases hsame : id = expected
      · subst id
        have ⟨hroom, hserial⟩ := nextNodeId_some s expected he
        simp [runOp, hd, he, optionOrError, bind, Except.bind] at h
        cases h
        exact create_result_valid s expected props hv hroom hserial
      · simp [runOp, hd, he, optionOrError, hsame, bind, Except.bind] at h

theorem changeProps_valid (s : HState) (id : NodeId)
    (before after : Host.Props) (hv : HValid s)
    (hfound : s.forest.propsOf id = some before)
    (hgroup : before.allowsChildren = true ↔ after.allowsChildren = true) :
    HValid ({s with forest := s.forest.changeProps id after}) := by
  rcases hv with ⟨hcap, hnodup, hbound, hlegal⟩
  have hall : ∀ a ∈ Forest.labels s.forest, a.1 = id →
      (a.2.allowsChildren = true ↔ after.allowsChildren = true) := by
    intro a ha hid
    have hpair : (id, a.2) = a := by cases a; simp_all
    have hmem : (id, a.2) ∈ Forest.labels s.forest := by simpa [hpair] using ha
    have heq := HostForest.propsOf_of_mem s.forest id a.2 hnodup hmem
    rw [hfound] at heq
    have hprops : a.2 = before := Option.some.inj heq.symm
    simpa [hprops] using hgroup
  dsimp only [HValid, HostForest.valid]
  refine ⟨hcap, ?_, ?_, HostForest.childrenLegal_changeProps s.forest id after hlegal hall⟩
  · simpa [HostForest.ids_changeProps] using hnodup
  · intro found hf
    rw [HostForest.ids_changeProps] at hf
    exact hbound found hf

theorem runOp_setText_valid (s next : HState) (id : NodeId)
    (value : String) (hv : HValid s)
    (h : runOp s (.setText id value) = .ok next) : HValid next := by
  have hprior : ∃ prior, s.forest.propsOf id = some (.text prior) := by
    cases hp : s.forest.propsOf id with
    | none => simp [runOp, optionOrError, hp, bind, Except.bind] at h
    | some old =>
      cases old with
      | text prior => exact ⟨prior, rfl⟩
      | element _ => simp [runOp, optionOrError, hp, bind, Except.bind] at h
  obtain ⟨prior, hp⟩ := hprior
  rw [runOp_setText_eq s next id value h]
  exact changeProps_valid s id (.text prior) (.text value) hv hp (by simp [Host.Props.allowsChildren])

theorem place_result_valid (s : HState) (id : NodeId)
    (remaining single placed : HostForest) (hv : HValid s)
    (hdet : s.forest.detach id = some (remaining, single))
    (hplaced : List.Perm (remaining.ids ++ single.ids) placed.ids)
    (hlegal : HostForest.childrenLegal placed) :
    HValid ({s with forest := placed}) := by
  rcases hv with ⟨hcap, hnodup, hbound, _⟩
  have hperm : List.Perm s.forest.ids placed.ids :=
    (HostForest.ids_detach_perm s.forest remaining single id hdet).trans hplaced
  dsimp only [HValid, HostForest.valid]
  refine ⟨hcap, hperm.nodup hnodup, ?_, hlegal⟩
  intro found hf
  exact hbound found (hperm.mem_iff.mpr hf)

theorem place_root_valid (s : HState) (id : NodeId) (index : Nat)
    (remaining single placed : HostForest) (hv : HValid s)
    (hdet : s.forest.detach id = some (remaining, single))
    (hinsert : remaining.insertSibling single index = some placed) :
    HValid ({s with forest := placed}) := by
  obtain ⟨a, kids, hsingle⟩ :=
    HostForest.detach_singleton s.forest remaining single id hdet
  subst single
  have ⟨hrem, hcut⟩ :=
    HostForest.childrenLegal_detach s.forest remaining (.node a kids .nil) id hv.2.2.2 hdet
  exact place_result_valid s id remaining (.node a kids .nil) placed hv hdet
    (HostForest.ids_insertSibling_perm remaining kids placed a index hinsert).symm
    (HostForest.childrenLegal_insertSibling remaining kids placed a index hrem hcut hinsert)

theorem place_below_valid (s : HState) (id parent : NodeId) (index : Nat)
    (remaining single placed : HostForest) (hv : HValid s)
    (hdet : s.forest.detach id = some (remaining, single))
    (hparent : ∃ props, remaining.propsOf parent = some props ∧ props.allowsChildren = true)
    (hinsert : remaining.insertBelow parent single index = some placed) :
    HValid ({s with forest := placed}) := by
  obtain ⟨a, kids, hsingle⟩ :=
    HostForest.detach_singleton s.forest remaining single id hdet
  subst single
  have ⟨hrem, hcut⟩ :=
    HostForest.childrenLegal_detach s.forest remaining (.node a kids .nil) id hv.2.2.2 hdet
  have hnodup : remaining.ids.Nodup := by
    have hboth := (HostForest.ids_detach_perm s.forest remaining (.node a kids .nil) id hdet).nodup hv.2.1
    exact (List.nodup_append.mp hboth).1
  obtain ⟨parentProps, hparent, hallow⟩ := hparent
  have hgroups : ∀ b ∈ Forest.labels remaining, b.1 = parent → b.2.allowsChildren = true := by
    intro b hb heq
    have hpair : (parent, b.2) = b := by cases b; simp_all
    have hmem : (parent, b.2) ∈ Forest.labels remaining := by simpa [hpair] using hb
    have hfound := HostForest.propsOf_of_mem remaining parent b.2 hnodup hmem
    rw [hparent] at hfound
    have heq := Option.some.inj hfound.symm
    simpa [heq] using hallow
  exact place_result_valid s id remaining (.node a kids .nil) placed hv hdet
    (HostForest.ids_insertBelow_perm remaining placed kids a parent index hinsert).symm
    (HostForest.childrenLegal_insertBelow remaining placed kids a parent index
      hrem hcut hgroups hinsert)

theorem runOp_place_valid (s next : HState) (id : NodeId)
    (parent : Option NodeId) (index : Nat) (hv : HValid s)
    (h : runOp s (.place id parent index) = .ok next) : HValid next := by
  cases hd : s.forest.detach id with
  | none => simp [runOp, hd, optionOrError, bind, Except.bind] at h
  | some pair =>
    obtain ⟨remaining, single⟩ := pair
    cases parent with
    | none =>
      cases hi : remaining.insertSibling single index with
      | none => simp [runOp, hd, hi, optionOrError, bind, Except.bind] at h
      | some placed =>
        simp [runOp, hd, hi, optionOrError, bind, Except.bind] at h
        cases h
        exact place_root_valid s id index remaining single placed hv hd hi
    | some p =>
      by_cases hc : single.contains p = true
      · simp [runOp, hd, hc, optionOrError, bind, Except.bind] at h
      · cases hp : remaining.propsOf p with
        | none => simp [runOp, hd, hc, hp, optionOrError, bind, Except.bind] at h
        | some props =>
          by_cases hg : props.allowsChildren = true
          ·
            cases hi : remaining.insertBelow p single index with
            | none =>
              simp [runOp, hd, hc, hp, hg, hi, optionOrError, bind, Except.bind] at h
            | some placed =>
              simp [runOp, hd, hc, hp, hg, hi, optionOrError, bind, Except.bind] at h
              cases h
              exact place_below_valid s id p index remaining single placed hv hd ⟨props, hp, hg⟩ hi
          · simp [runOp, hd, hc, hp, hg, optionOrError, bind, Except.bind] at h

theorem runOp_place_below_rootIds (s next : HState) (id parent : NodeId)
    (index : Nat) (hv : HValid s)
    (h : runOp s (.place id (some parent) index) = .ok next) :
    next.forest.rootIds = s.forest.rootIds.erase id := by
  cases hd : s.forest.detach id with
  | none => simp [runOp, hd, optionOrError, bind, Except.bind] at h
  | some pair =>
    obtain ⟨remaining, single⟩ := pair
    by_cases hc : single.contains parent = true
    · simp [runOp, hd, hc, optionOrError, bind, Except.bind] at h
    · cases hp : remaining.propsOf parent with
      | none => simp [runOp, hd, hc, hp, optionOrError, bind, Except.bind] at h
      | some props =>
        by_cases hg : props.allowsChildren = true
        ·
          cases hi : remaining.insertBelow parent single index with
          | none =>
            simp [runOp, hd, hc, hp, hg, hi, optionOrError, bind, Except.bind] at h
          | some placed =>
            simp [runOp, hd, hc, hp, hg, hi, optionOrError, bind, Except.bind] at h
            cases h
            exact (HostForest.rootIds_insertBelow remaining placed single parent
              index hi).trans
              (HostForest.rootIds_detach_erase s.forest remaining single id
                hv.2.1 hd)
        · simp [runOp, hd, hc, hp, hg, optionOrError, bind, Except.bind] at h

theorem runOp_place_root_rootIds (s next : HState) (id : NodeId)
    (index : Nat) (hv : HValid s)
    (h : runOp s (.place id none index) = .ok next) :
    next.forest.rootIds =
      (s.forest.rootIds.erase id).take index ++
        id :: (s.forest.rootIds.erase id).drop index := by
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
      have hrem := HostForest.rootIds_detach_erase s.forest remaining
        (.node (id, props) kids .nil) id hv.2.1 hd
      rw [HostForest.rootIds_insertSibling remaining kids placed id props index hi,
        hrem]

theorem runOp_place_below_targetKids (s next : HState)
    (id parent : NodeId) (index : Nat) (hv : HValid s)
    (h : runOp s (.place id (some parent) index) = .ok next) :
    ∃ remaining single prior,
      s.forest.detach id = some (remaining, single) ∧
      remaining.kidsOf parent = some prior ∧
      (s.forest.kidsOf parent).map (fun xs => xs.erase id) = some prior ∧
      next.forest.kidsOf parent = some
        (prior.take index ++ id :: prior.drop index) ∧
      (∀ q, q ≠ parent → q ∉ single.ids →
        next.forest.kidsOf q =
          (s.forest.kidsOf q).map (fun xs => xs.erase id)) := by
  cases hd : s.forest.detach id with
  | none => simp [runOp, hd, optionOrError, bind, Except.bind] at h
  | some pair =>
    obtain ⟨remaining, single⟩ := pair
    obtain ⟨props, kids, hsingle⟩ :=
      HostForest.detach_single_root s.forest remaining single id hd
    subst single
    by_cases hc : (HostForest.contains (.node (id, props) kids .nil) parent) = true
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
            have hnodupBoth :=
              (HostForest.ids_detach_perm s.forest remaining
                (.node (id, props) kids .nil) id hd).nodup hv.2.1
            have hnodupRem := (List.nodup_append.mp hnodupBoth).1
            obtain ⟨prior, hprior, hnew⟩ :=
              HostForest.kidsOf_insertBelow_target remaining placed kids
                parent id props index hnodupRem hi
            have hcf : HostForest.contains (.node (id, props) kids .nil) parent = false := by
              cases hbool : HostForest.contains (.node (id, props) kids .nil) parent <;>
                simp_all
            have hsingleNot : parent ∉ HostForest.ids (.node (id, props) kids .nil) := by
              simpa [HostForest.contains] using hcf
            have hdetKids := HostForest.kidsOf_detach_outside s.forest remaining
              (.node (id, props) kids .nil) id parent hv.2.1 hd hsingleNot
            exact ⟨remaining, .node (id, props) kids .nil, prior,
              by simp only, hprior, hdetKids.symm.trans hprior, hnew,
              by
                intro q hneq houtside
                exact (HostForest.kidsOf_insertBelow_outside remaining placed kids
                  parent id q props index hneq houtside hi).trans
                  (HostForest.kidsOf_detach_outside s.forest remaining
                    (.node (id, props) kids .nil) id q hv.2.1 hd houtside)⟩
        · simp [runOp, hd, hc, hp, hg, optionOrError, bind, Except.bind] at h

theorem runOp_place_below_kids_eq (s next : HState)
    (id parent : NodeId) (index : Nat) (before : List NodeId)
    (hv : HValid s)
    (hbefore : s.forest.kidsOf parent = some before)
    (h : runOp s (.place id (some parent) index) = .ok next) :
    next.forest.kidsOf parent = some
      ((before.erase id).take index ++ id :: (before.erase id).drop index) := by
  obtain ⟨_, _, prior, _, _, hprior, hnext, _⟩ :=
    runOp_place_below_targetKids s next id parent index hv h
  rw [hbefore] at hprior
  have heq : prior = before.erase id := by
    simpa using Option.some.inj hprior.symm
  simpa [heq] using hnext

theorem runOp_place_root_otherKids (s next : HState) (id : NodeId)
    (index : Nat) (hv : HValid s)
    (h : runOp s (.place id none index) = .ok next) :
    ∃ remaining single, s.forest.detach id = some (remaining, single) ∧
      (∀ q, q ∉ single.ids →
        next.forest.kidsOf q =
          (s.forest.kidsOf q).map (fun xs => xs.erase id)) := by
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
      refine ⟨remaining, .node (id, props) kids .nil, by simp only, ?_⟩
      intro q houtside
      exact (HostForest.kidsOf_insertSibling_outside remaining kids placed
        id q props index houtside hi).trans
        (HostForest.kidsOf_detach_outside s.forest remaining
          (.node (id, props) kids .nil) id q hv.2.1 hd houtside)

theorem runOp_place_labels_perm (s next : HState) (id : NodeId)
    (parent : Option NodeId) (index : Nat)
    (h : runOp s (.place id parent index) = .ok next) :
    List.Perm s.forest.labels next.forest.labels := by
  cases hd : s.forest.detach id with
  | none => simp [runOp, hd, optionOrError, bind, Except.bind] at h
  | some pair =>
    obtain ⟨remaining, single⟩ := pair
    obtain ⟨props, kids, hsingle⟩ :=
      HostForest.detach_single_root s.forest remaining single id hd
    subst single
    have hdet := HostForest.labels_detach_perm s.forest remaining
      (.node (id, props) kids .nil) id hd
    cases parent with
    | none =>
      cases hi : remaining.insertSibling (.node (id, props) kids .nil) index with
      | none => simp [runOp, hd, hi, optionOrError, bind, Except.bind] at h
      | some placed =>
        simp [runOp, hd, hi, optionOrError, bind, Except.bind] at h
        cases h
        exact hdet.trans
          (HostForest.labels_insertSibling_perm remaining kids placed
            (id, props) index hi).symm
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
              exact hdet.trans
                (HostForest.labels_insertBelow_perm remaining placed kids
                  (id, props) p index hi).symm
          · simp [runOp, hd, hc, hp, hg, optionOrError, bind, Except.bind] at h

theorem runOp_place_propsOf (s next : HState) (id : NodeId)
    (parent : Option NodeId) (index : Nat) (hv : HValid s)
    (h : runOp s (.place id parent index) = .ok next)
    (q : NodeId) : next.forest.propsOf q = s.forest.propsOf q := by
  have hperm := runOp_place_labels_perm s next id parent index h
  have hvnext := runOp_place_valid s next id parent index hv h
  cases hp : s.forest.propsOf q with
  | some props =>
    have hm := HostForest.mem_of_propsOf_eq_some s.forest q props hp
    exact HostForest.propsOf_of_mem next.forest q props hvnext.2.1
      (hperm.mem_iff.mp hm)
  | none =>
    cases hn : next.forest.propsOf q with
    | none => rfl
    | some props =>
      have hm := HostForest.mem_of_propsOf_eq_some next.forest q props hn
      have hprior := HostForest.propsOf_of_mem s.forest q props hv.2.1
        (hperm.mem_iff.mpr hm)
      simp [hp] at hprior

theorem runOp_place_state_frame (s next : HState) (id : NodeId)
    (parent : Option NodeId) (index : Nat)
    (h : runOp s (.place id parent index) = .ok next) :
    next.epoch = s.epoch ∧ next.nextId = s.nextId ∧
    next.capacity = s.capacity ∧
    (∀ q, next.forest.contains q = s.forest.contains q) := by
  have hshape : ∃ placed, next = {s with forest := placed} := by
    cases hd : s.forest.detach id with
    | none => simp [runOp, hd, optionOrError, bind, Except.bind] at h
    | some pair =>
      obtain ⟨remaining, single⟩ := pair
      cases parent with
      | none =>
        cases hi : remaining.insertSibling single index with
        | none => simp [runOp, hd, hi, optionOrError, bind, Except.bind] at h
        | some placed =>
          simp [runOp, hd, hi, optionOrError, bind, Except.bind] at h
          cases h
          exact ⟨placed, rfl⟩
      | some p =>
        by_cases hc : single.contains p = true
        · simp [runOp, hd, hc, optionOrError, bind, Except.bind] at h
        · cases hp : remaining.propsOf p with
          | none => simp [runOp, hd, hc, hp, optionOrError, bind, Except.bind] at h
          | some parentProps =>
            by_cases hg : parentProps.allowsChildren = true
            ·
              cases hi : remaining.insertBelow p single index with
              | none =>
                simp [runOp, hd, hc, hp, hg, hi, optionOrError, bind, Except.bind] at h
              | some placed =>
                simp [runOp, hd, hc, hp, hg, hi, optionOrError, bind, Except.bind] at h
                cases h
                exact ⟨placed, rfl⟩
            · simp [runOp, hd, hc, hp, hg, optionOrError, bind, Except.bind] at h
  have hpermIds : List.Perm s.forest.ids next.forest.ids := by
    simpa [HostForest.ids] using
      (runOp_place_labels_perm s next id parent index h).map Prod.fst
  obtain ⟨placed, hnext⟩ := hshape
  subst next
  refine ⟨rfl, rfl, rfl, ?_⟩
  intro q
  simp [HostForest.contains, hpermIds.mem_iff]

theorem runOp_place_root_success (s : HState) (id : NodeId)
    (index : Nat) (hv : HValid s)
    (hmem : id ∈ s.forest.ids)
    (hle : index ≤ (s.forest.rootIds.erase id).length) :
    ∃ next, runOp s (.place id none index) = .ok next := by
  obtain ⟨remaining, single, hdet⟩ :=
    HostForest.detach_some_of_mem_ids s.forest id hmem
  obtain ⟨props, kids, hsingle⟩ :=
    HostForest.detach_single_root s.forest remaining single id hdet
  subst single
  have hroots := HostForest.rootIds_detach_erase s.forest remaining
    (.node (id, props) kids .nil) id hv.2.1 hdet
  have hle' : index ≤ remaining.rootIds.length := by
    simpa [hroots] using hle
  obtain ⟨placed, hi⟩ := HostForest.insertSibling_some_of_le
    remaining kids (id, props) index hle'
  exact ⟨{s with forest := placed}, by
    simp [runOp, hdet, hi, optionOrError, bind, Except.bind,
      Except.pure, pure, Pure.pure]⟩

theorem runOp_place_below_success (s : HState) (id parent : NodeId)
    (index : Nat) (remaining single : HostForest)
    (before : List NodeId) (hv : HValid s)
    (hdet : s.forest.detach id = some (remaining, single))
    (houtside : parent ∉ single.ids)
    (hgroup : ∃ p, s.forest.propsOf parent = some p ∧ p.allowsChildren = true)
    (hbefore : s.forest.kidsOf parent = some before)
    (hle : index ≤ (before.erase id).length) :
    ∃ next, runOp s (.place id (some parent) index) = .ok next := by
  obtain ⟨parentProps, hgroup, hcap⟩ := hgroup
  obtain ⟨props, kids, hsingle⟩ :=
    HostForest.detach_single_root s.forest remaining single id hdet
  subst single
  have hcycle : HostForest.contains (.node (id, props) kids .nil) parent = false := by
    simpa [HostForest.contains] using houtside
  have hremGroup := HostForest.propsOf_detach_outside s.forest remaining
    (.node (id, props) kids .nil) id parent parentProps hv.2.1 hdet
      houtside hgroup
  have hremKids := HostForest.kidsOf_detach_outside s.forest remaining
    (.node (id, props) kids .nil) id parent hv.2.1 hdet houtside
  rw [hbefore] at hremKids
  have hremKids' : remaining.kidsOf parent = some (before.erase id) := by
    simpa using hremKids
  obtain ⟨placed, hi⟩ := HostForest.insertBelow_some_of_kidsOf
    remaining kids (id, props) parent index (before.erase id) hremKids' hle
  exact ⟨{s with forest := placed}, by
    simp [runOp, hdet, hcycle, hremGroup, hi, hcap, optionOrError,
      bind, Except.bind, Except.pure, pure, Pure.pure]⟩

theorem runOp_setElement_valid (s next : HState) (id : NodeId)
    (props : ViewApi.ElementProps Unit Unit) (policy : ViewApi.ValueWrite) (hv : HValid s)
    (h : runOp s (.setElement id props policy) = .ok next) : HValid next := by
  cases hp : s.forest.propsOf id with
  | none => simp [runOp, optionOrError, hp, bind, Except.bind] at h
  | some old =>
    cases old <;> simp only [runOp, optionOrError, hp, bind, Except.bind] at h
    all_goals try contradiction
    split at h
    · cases h
    · split at h
      · cases h
      · split at h
        · cases h
        · rename_i hvalid hlegal
          simp only [Except.pure, pure, Pure.pure, Except.ok.injEq] at h
          subst next
          refine ⟨hv.1, ?_, ?_, ?_⟩
          · simpa only [HostForest.ids_changeProps] using hv.2.1
          · simpa only [HostForest.ids_changeProps] using hv.2.2.1
          · simpa using hlegal

theorem runOp_valid (s next : HState) (op : Host.Op)
    (hv : HValid s) (h : runOp s op = .ok next) : HValid next := by
  cases op with
  | setElement id props policy => exact runOp_setElement_valid s next id props policy hv h
  | create id props => exact runOp_create_valid s next id props hv h
  | remove id => exact runOp_remove_valid s next id hv h
  | place id parent index => exact runOp_place_valid s next id parent index hv h
  | setText id value => exact runOp_setText_valid s next id value hv h
theorem runBatch_valid (s next : HState) (ops : List Host.Op)
    (hv : HValid s) (h : runBatch s ops = .ok next) : HValid next := by
  induction ops generalizing s next with
  | nil =>
    simp [runBatch] at h
    cases h
    exact hv
  | cons op rest ih =>
    cases ho : runOp s op with
    | error e => simp [runBatch, ho, bind, Except.bind] at h
    | ok mid =>
      simp [runBatch, ho, bind, Except.bind] at h
      exact ih mid next (runOp_valid s mid op hv ho) h

end Lakeport.Host.Renderer
