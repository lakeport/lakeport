import Std.Data.TreeMap
import LakeportHost.Renderer.Diff.Setters

namespace Lakeport.Host.Renderer
open HostForest

/-! ### Once-Built `HostForest` Indexing & Linear Initial-Phase Helpers

Provides single-pass `Std.TreeMap Nat Host.Props` indexing over `HostForest` with
kernel-proved unconditional exact first-lookup semantics (`indexForest_getElem?`,
`indexForest_contains`, including malformed forests with duplicate IDs), linear
label extraction (`labelsFast`), structural equality (`forestEq`), `O(1)`-size
duplicate detection (`nodup_of_indexForestCount_size_eq`), and `O(N log N)`
indexed removal/trim/create/prop-update helpers that preserve exact reference
semantics. -/

abbrev PropsIndex := Std.TreeMap Nat Host.Props

theorem nodeId_eq_of_serial_eq {a b : NodeId} (h : a.serial = b.serial) : a = b := by
  cases a
  cases b
  simp_all

theorem nodeId_beq_eq_serial_beq (a b : NodeId) : (a == b) = (a.serial == b.serial) := by
  by_cases h : a = b
  · subst h; simp
  · have hs : a.serial ≠ b.serial := fun heq => h (nodeId_eq_of_serial_eq heq)
    simp [beq_eq_false_iff_ne.mpr h, beq_eq_false_iff_ne.mpr hs]

/-! #### Linear label extraction (tail-recursive on siblings) -/

def labelsRev : Forest α → List α → List α
  | .nil, rev => rev
  | .node a kids rest, rev => labelsRev rest (labelsRev kids (a :: rev))

theorem labelsRev_eq (f : Forest α) (rev : List α) :
    labelsRev f rev = (Forest.labels f).reverse ++ rev := by
  induction f generalizing rev with
  | nil => rfl
  | node a kids rest hk hr =>
    simp [labelsRev, Forest.labels, hk, hr, List.reverse_append, List.append_assoc]

def labelsFast (f : Forest α) : List α :=
  (labelsRev f []).reverse

theorem labelsFast_eq (f : Forest α) : labelsFast f = Forest.labels f := by
  simp [labelsFast, labelsRev_eq]

/-! #### Short-circuiting structural forest equality -/

def forestEq : HostForest → HostForest → Bool
  | .nil, .nil => true
  | .node a ka ra, .node b kb rb => a == b && forestEq ka kb && forestEq ra rb
  | _, _ => false

theorem forestEq_refl (f : HostForest) : forestEq f f = true := by
  induction f with
  | nil => rfl
  | node a k r hk hr => simp [forestEq, hk, hr]

theorem forestEq_eq_true_iff (a b : HostForest) : forestEq a b = true ↔ a = b := by
  induction a generalizing b with
  | nil =>
    cases b with
    | nil => simp [forestEq]
    | node _ _ _ => simp [forestEq]
  | node x kx rx hkx hrx =>
    cases b with
    | nil => simp [forestEq]
    | node y ky ry =>
      simp only [forestEq, Bool.and_eq_true, beq_iff_eq, Forest.node.injEq, hkx, hrx, and_assoc]

/-! #### Unconditional first-lookup `PropsIndex` construction -/

def insertLabelsFirst (m : PropsIndex) : List (NodeId × Host.Props) → PropsIndex
  | [] => m
  | (id, props) :: rest => insertLabelsFirst (m.insertIfNew id.serial props) rest

theorem insertLabelsFirst_append (m : PropsIndex) (xs ys : List (NodeId × Host.Props)) :
    insertLabelsFirst m (xs ++ ys) = insertLabelsFirst (insertLabelsFirst m xs) ys := by
  induction xs generalizing m with
  | nil => rfl
  | cons a rest ih =>
    rcases a with ⟨id, props⟩
    exact ih (m.insertIfNew id.serial props)

def indexForestAcc : HostForest → PropsIndex → PropsIndex
  | .nil, m => m
  | .node (id, props) kids rest, m =>
      let m1 := m.insertIfNew id.serial props
      let m2 := indexForestAcc kids m1
      indexForestAcc rest m2

def indexForest (f : HostForest) : PropsIndex :=
  indexForestAcc f ∅

theorem indexForestAcc_eq_insertLabelsFirst (f : HostForest) (m : PropsIndex) :
    indexForestAcc f m = insertLabelsFirst m (Forest.labels f) := by
  induction f generalizing m with
  | nil => rfl
  | node a kids rest hk hr =>
    rcases a with ⟨id, props⟩
    simp only [indexForestAcc, Forest.labels, insertLabelsFirst]
    rw [hk, hr, ← insertLabelsFirst_append]

theorem indexForest_eq_insertLabelsFirst (f : HostForest) :
    indexForest f = insertLabelsFirst ∅ (Forest.labels f) :=
  indexForestAcc_eq_insertLabelsFirst f ∅

theorem getElem?_insertLabelsFirst (m : PropsIndex) (xs : List (NodeId × Host.Props)) (id : NodeId) :
    (insertLabelsFirst m xs)[id.serial]? =
      match m[id.serial]? with
      | some p => some p
      | none => (xs.find? (fun a => a.1 == id)).map Prod.snd := by
  induction xs generalizing m with
  | nil =>
    cases h : m[id.serial]? <;> simp [insertLabelsFirst, h]
  | cons a rest ih =>
    rcases a with ⟨k, v⟩
    simp only [insertLabelsFirst]
    rw [ih (m.insertIfNew k.serial v)]
    have hIns : (m.insertIfNew k.serial v)[id.serial]? =
        if compare k.serial id.serial = .eq ∧ ¬ k.serial ∈ m then some v else m[id.serial]? :=
      Std.TreeMap.getElem?_insertIfNew
    cases hm : m[id.serial]? with
    | some p =>
      have hMem : id.serial ∈ m := Std.TreeMap.mem_iff_isSome_getElem?.mpr (by simp [hm])
      have hCond : ¬ (compare k.serial id.serial = .eq ∧ ¬ k.serial ∈ m) := by
        intro ⟨hcmp, hnot⟩
        have hEq : k.serial = id.serial := (Nat.compare_eq_eq.mp hcmp)
        rw [hEq] at hnot
        exact hnot hMem
      rw [hIns, ite_eq_right hCond, hm]
    | none =>
      have hNotMem : ¬ id.serial ∈ m := by
        intro hmem
        have hs := Std.TreeMap.mem_iff_isSome_getElem?.mp hmem
        simp [hm] at hs
      by_cases hk : k = id
      · subst hk
        have hCond : compare k.serial k.serial = .eq ∧ ¬ k.serial ∈ m :=
          ⟨Nat.compare_eq_eq.mpr rfl, hNotMem⟩
        rw [hIns, ite_eq_left hCond]
        simp [List.find?]
      · have hNeqSerial : k.serial ≠ id.serial := fun hs => hk (nodeId_eq_of_serial_eq hs)
        have hCond : ¬ (compare k.serial id.serial = .eq ∧ ¬ k.serial ∈ m) := by
          intro ⟨hcmp, _⟩
          exact hNeqSerial (Nat.compare_eq_eq.mp hcmp)
        have hBeqFalse : (k == id) = false := by
          cases hb : (k == id) with
          | false => rfl
          | true => exact False.elim (hk (beq_iff_eq.mp hb))
        rw [hIns, ite_eq_right hCond, hm]
        simp [List.find?, hBeqFalse]

/-- Unconditional first-lookup equivalence: indexed lookup matches `HostForest.propsOf`
    on every forest, including malformed forests with duplicate IDs. -/
theorem indexForest_getElem? (f : HostForest) (id : NodeId) :
    (indexForest f)[id.serial]? = f.propsOf id := by
  rw [indexForest_eq_insertLabelsFirst, getElem?_insertLabelsFirst]
  have hempty : (∅ : PropsIndex)[id.serial]? = none := by simp
  rw [hempty]
  rfl

theorem find_isSome_eq_map_contains (xs : List (NodeId × Host.Props)) (id : NodeId) :
    ((xs.find? (fun a => a.1 == id)).map Prod.snd).isSome = (xs.map Prod.fst).contains id := by
  induction xs with
  | nil => rfl
  | cons a rest ih =>
    by_cases h : a.1 = id
    · subst h
      simp [List.find?]
    · have hbf : (a.1 == id) = false := by
        cases hb : (a.1 == id) with
        | false => rfl
        | true => exact False.elim (h (beq_iff_eq.mp hb))
      have hbf2 : (id == a.1) = false := by
        cases hb : (id == a.1) with
        | false => rfl
        | true => exact False.elim (h (beq_iff_eq.mp hb).symm)
      simp [List.find?, hbf, hbf2, ih]

theorem propsOf_isSome_eq_contains (f : HostForest) (id : NodeId) :
    (f.propsOf id).isSome = f.contains id :=
  find_isSome_eq_map_contains (Forest.labels f) id

/-- Unconditional membership equivalence: indexed `contains` matches `HostForest.contains`
    on every forest, including malformed forests with duplicate IDs. -/
theorem indexForest_contains (f : HostForest) (id : NodeId) :
    (indexForest f).contains id.serial = f.contains id := by
  rw [Std.TreeMap.contains_eq_isSome_getElem?, indexForest_getElem?, propsOf_isSome_eq_contains]

/-! #### Single-pass index + count (`O(1)` duplicate detection) and cached labels -/

structure IndexedForest where
  idx : PropsIndex
  count : Nat

def indexForestCountAcc : HostForest → PropsIndex → Nat → IndexedForest
  | .nil, m, c => ⟨m, c⟩
  | .node (id, props) kids rest, m, c =>
      let m1 := m.insertIfNew id.serial props
      let r1 := indexForestCountAcc kids m1 (c + 1)
      indexForestCountAcc rest r1.idx r1.count

def indexForestCount (f : HostForest) : IndexedForest :=
  indexForestCountAcc f ∅ 0

theorem indexForestCountAcc_spec (f : HostForest) (m : PropsIndex) (c : Nat) :
    (indexForestCountAcc f m c).idx = indexForestAcc f m ∧
    (indexForestCountAcc f m c).count = c + (Forest.labels f).length := by
  induction f generalizing m c with
  | nil => simp [indexForestCountAcc, indexForestAcc, Forest.labels]
  | node a kids rest hk hr =>
    rcases a with ⟨id, props⟩
    simp only [indexForestCountAcc, indexForestAcc, Forest.labels, List.length_cons, List.length_append]
    obtain ⟨hki, hkc⟩ := hk (m.insertIfNew id.serial props) (c + 1)
    obtain ⟨hri, hrc⟩ := hr (indexForestCountAcc kids (m.insertIfNew id.serial props) (c + 1)).idx
      (indexForestCountAcc kids (m.insertIfNew id.serial props) (c + 1)).count
    refine ⟨?_, ?_⟩
    · rw [hri, hki]
    · rw [hrc, hkc]; omega

theorem indexForestCount_idx (f : HostForest) :
    (indexForestCount f).idx = indexForest f :=
  (indexForestCountAcc_spec f ∅ 0).1

theorem indexForestCount_count (f : HostForest) :
    (indexForestCount f).count = (Forest.labels f).length := by
  unfold indexForestCount
  simpa using (indexForestCountAcc_spec f ∅ 0).2

theorem size_insertLabelsFirst_le (m : PropsIndex) (xs : List (NodeId × Host.Props)) :
    (insertLabelsFirst m xs).size ≤ m.size + xs.length := by
  induction xs generalizing m with
  | nil => simp [insertLabelsFirst]
  | cons a rest ih =>
    rcases a with ⟨id, props⟩
    have h1 := ih (m.insertIfNew id.serial props)
    have h2 : (m.insertIfNew id.serial props).size ≤ m.size + 1 := by
      rw [Std.TreeMap.size_insertIfNew]
      split <;> omega
    simp only [insertLabelsFirst, List.length_cons]
    omega

theorem nodup_of_size_insertLabelsFirst_eq (m : PropsIndex) (xs : List (NodeId × Host.Props))
    (h : (insertLabelsFirst m xs).size = m.size + xs.length) :
    (xs.map Prod.fst).Nodup ∧ ∀ a ∈ xs, a.1.serial ∉ m := by
  induction xs generalizing m with
  | nil => simp
  | cons a rest ih =>
    rcases a with ⟨id, props⟩
    have hle := size_insertLabelsFirst_le (m.insertIfNew id.serial props) rest
    have hstep : (m.insertIfNew id.serial props).size =
        if id.serial ∈ m then m.size else m.size + 1 :=
      Std.TreeMap.size_insertIfNew
    simp only [insertLabelsFirst, List.length_cons] at h
    have hnotm : id.serial ∉ m := by
      intro hmem
      rw [ite_eq_left hmem] at hstep
      omega
    have hsz1 : (m.insertIfNew id.serial props).size = m.size + 1 := by
      rw [ite_eq_right hnotm] at hstep
      exact hstep
    have hrest : (insertLabelsFirst (m.insertIfNew id.serial props) rest).size =
        (m.insertIfNew id.serial props).size + rest.length := by omega
    obtain ⟨hnodupRest, hdisjRest⟩ := ih (m.insertIfNew id.serial props) hrest
    refine ⟨List.nodup_cons.mpr ⟨?_, hnodupRest⟩, ?_⟩
    · intro hmem
      obtain ⟨b, hb, hbeq⟩ := List.mem_map.mp hmem
      have hbn := hdisjRest b hb
      apply hbn
      rw [hbeq]
      exact Std.TreeMap.mem_insertIfNew_self
    · intro b hb
      rcases List.mem_cons.mp hb with rfl | hbRest
      · exact hnotm
      · have hbn := hdisjRest b hbRest
        intro hbm
        exact hbn (Std.TreeMap.mem_insertIfNew.mpr (Or.inr hbm))

theorem nodup_of_indexForestCount_size_eq (f : HostForest)
    (h : (indexForestCount f).idx.size = (indexForestCount f).count) :
    f.ids.Nodup := by
  rw [indexForestCount_idx, indexForest_eq_insertLabelsFirst, indexForestCount_count] at h
  have hEmpty : (∅ : PropsIndex).size = 0 := by simp
  have h' : (insertLabelsFirst ∅ (Forest.labels f)).size = (∅ : PropsIndex).size + (Forest.labels f).length := by
    omega
  exact (nodup_of_size_insertLabelsFirst_eq ∅ (Forest.labels f) h').1

structure IndexedLabels where
  idx : PropsIndex
  count : Nat
  labelsRev : List (NodeId × Host.Props)

def indexAndLabelsAcc : HostForest → PropsIndex → Nat → List (NodeId × Host.Props) → IndexedLabels
  | .nil, m, c, rev => ⟨m, c, rev⟩
  | .node a kids rest, m, c, rev =>
      let m1 := m.insertIfNew a.1.serial a.2
      let r1 := indexAndLabelsAcc kids m1 (c + 1) (a :: rev)
      indexAndLabelsAcc rest r1.idx r1.count r1.labelsRev

def indexAndLabels (f : HostForest) : IndexedLabels :=
  indexAndLabelsAcc f ∅ 0 []

theorem indexAndLabelsAcc_spec (f : HostForest) (m : PropsIndex) (c : Nat)
    (rev : List (NodeId × Host.Props)) :
    (indexAndLabelsAcc f m c rev).idx = indexForestAcc f m ∧
    (indexAndLabelsAcc f m c rev).count = c + (Forest.labels f).length ∧
    (indexAndLabelsAcc f m c rev).labelsRev = (Forest.labels f).reverse ++ rev := by
  induction f generalizing m c rev with
  | nil => simp [indexAndLabelsAcc, indexForestAcc, Forest.labels]
  | node a kids rest hk hr =>
    rcases a with ⟨id, props⟩
    simp only [indexAndLabelsAcc, indexForestAcc, Forest.labels, List.length_cons,
      List.length_append, List.reverse_cons, List.reverse_append]
    obtain ⟨hki, hkc, hkr⟩ := hk (m.insertIfNew id.serial props) (c + 1) ((id, props) :: rev)
    obtain ⟨hri, hrc, hrr⟩ := hr
      (indexAndLabelsAcc kids (m.insertIfNew id.serial props) (c + 1) ((id, props) :: rev)).idx
      (indexAndLabelsAcc kids (m.insertIfNew id.serial props) (c + 1) ((id, props) :: rev)).count
      (indexAndLabelsAcc kids (m.insertIfNew id.serial props) (c + 1) ((id, props) :: rev)).labelsRev
    refine ⟨?_, ?_, ?_⟩
    · rw [hri, hki]
    · rw [hrc, hkc]; omega
    · rw [hrr, hkr]; simp [List.append_assoc]

theorem indexAndLabels_idx (f : HostForest) :
    (indexAndLabels f).idx = indexForest f :=
  (indexAndLabelsAcc_spec f ∅ 0 []).1

theorem indexAndLabels_count (f : HostForest) :
    (indexAndLabels f).count = (Forest.labels f).length := by
  unfold indexAndLabels
  simpa using (indexAndLabelsAcc_spec f ∅ 0 []).2.1

theorem indexAndLabels_labels (f : HostForest) :
    (indexAndLabels f).labelsRev.reverse = Forest.labels f := by
  unfold indexAndLabels
  have h := (indexAndLabelsAcc_spec f ∅ 0 []).2.2
  simp [h]

theorem nodup_of_indexAndLabels_size_eq (f : HostForest)
    (h : (indexAndLabels f).idx.size = (indexAndLabels f).count) :
    f.ids.Nodup := by
  rw [indexAndLabels_idx, indexForest_eq_insertLabelsFirst, indexAndLabels_count] at h
  have hEmpty : (∅ : PropsIndex).size = 0 := by simp
  have h' : (insertLabelsFirst ∅ (Forest.labels f)).size = (∅ : PropsIndex).size + (Forest.labels f).length := by
    omega
  exact (nodup_of_size_insertLabelsFirst_eq ∅ (Forest.labels f) h').1

/-! #### Linear `HValid` check (combined with `O(1)` duplicate check) -/

def isNilForest : HostForest → Bool
  | .nil => true
  | .node _ _ _ => false

theorem isNilForest_eq_true_iff (f : HostForest) : isNilForest f = true ↔ f = .nil := by
  cases f <;> simp [isNilForest]

def checkSerialsAndLegal (nextId : Nat) : HostForest → Bool
  | .nil => true
  | .node (id, props) kids rest =>
      decide (id.serial < nextId) &&
      (props.allowsChildren || isNilForest kids) &&
      checkSerialsAndLegal nextId kids &&
      checkSerialsAndLegal nextId rest

theorem checkSerialsAndLegal_sound (nextId : Nat) (f : HostForest)
    (h : checkSerialsAndLegal nextId f = true) :
    (∀ id ∈ f.ids, id.serial < nextId) ∧ HostForest.childrenLegal f := by
  induction f with
  | nil => simp [HostForest.ids, Forest.labels, HostForest.childrenLegal]
  | node a kids rest hk hr =>
    rcases a with ⟨id, props⟩
    simp only [checkSerialsAndLegal, Bool.and_eq_true, Bool.or_eq_true, decide_eq_true_eq] at h
    rcases h with ⟨⟨⟨hser, hleg⟩, hkids⟩, hrest⟩
    obtain ⟨hks, hkl⟩ := hk hkids
    obtain ⟨hrs, hrl⟩ := hr hrest
    constructor
    · intro q hq
      simp only [HostForest.ids, Forest.labels, List.map_cons, List.map_append,
        List.mem_cons, List.mem_append] at hq
      rcases hq with rfl | hqk | hqr
      · exact hser
      · exact hks q hqk
      · exact hrs q hqr
    · refine ⟨?_, hkl, hrl⟩
      intro hnot
      rcases hleg with hall | hnil
      · exact False.elim (hnot hall)
      · exact (isNilForest_eq_true_iff kids).mp hnil

theorem hvalid_of_checks (s : HState)
    (hcap : s.nextId ≤ s.capacity)
    (hnodup : s.forest.ids.Nodup)
    (hcheck : checkSerialsAndLegal s.nextId s.forest = true) :
    HValid s := by
  obtain ⟨hser, hleg⟩ := checkSerialsAndLegal_sound s.nextId s.forest hcheck
  exact ⟨hcap, hnodup, hser, hleg⟩

/-! #### Indexed `removeAbsent`, `trim`, `KeptClosed`, `createFresh`, `freshLabels` -/

def removeAbsentRev (newIdx : PropsIndex) : HostForest → List Host.Op → List Host.Op
  | .nil, rev => rev
  | .node (id, _) kids rest, rev =>
      let rev1 :=
        if newIdx.contains id.serial then
          removeAbsentRev newIdx kids rev
        else
          .remove id :: rev
      removeAbsentRev newIdx rest rev1

theorem removeAbsentRev_eq (newIdx : PropsIndex) (old new : HostForest) (rev : List Host.Op)
    (hIdx : ∀ id, newIdx.contains id.serial = new.contains id) :
    removeAbsentRev newIdx old rev = (removeAbsent old new).reverse ++ rev := by
  induction old generalizing rev with
  | nil => rfl
  | node a kids rest hk hr =>
    rcases a with ⟨id, props⟩
    simp only [removeAbsentRev, removeAbsent, hIdx id]
    cases hc : new.contains id with
    | true =>
      simp only [↓reduceIte]
      rw [hr, hk]
      simp [List.reverse_append, List.append_assoc]
    | false =>
      simp only [Bool.false_eq_true, ↓reduceIte]
      rw [hr]
      simp [List.append_assoc]

theorem removeAbsent_eq_nil_of_subset (old new : HostForest)
    (h : ∀ id ∈ old.ids, new.contains id = true) :
    removeAbsent old new = [] := by
  induction old with
  | nil => rfl
  | node a kids rest hk hr =>
    have ha : new.contains a.1 = true := h a.1 (by simp [HostForest.ids, Forest.labels])
    have hkids : ∀ id ∈ HostForest.ids kids, new.contains id = true := fun id hid =>
      h id (by simp only [HostForest.ids, Forest.labels, List.map_cons, List.map_append,
        List.mem_cons, List.mem_append] at hid ⊢; exact Or.inr (Or.inl hid))
    have hrest : ∀ id ∈ HostForest.ids rest, new.contains id = true := fun id hid =>
      h id (by simp only [HostForest.ids, Forest.labels, List.map_cons, List.map_append,
        List.mem_cons, List.mem_append] at hid ⊢; exact Or.inr (Or.inr hid))
    simp [removeAbsent, ha, hk hkids, hr hrest]

theorem removeAbsent_self (f : HostForest) : removeAbsent f f = [] :=
  removeAbsent_eq_nil_of_subset f f (fun id hid => by simpa [HostForest.contains] using hid)

theorem trim_and_keptClosed_of_removeAbsent_nil (old new : HostForest)
    (h : removeAbsent old new = []) :
    trim old new = old ∧ HostForest.KeptClosed old new := by
  induction old with
  | nil => exact ⟨rfl, trivial⟩
  | node a kids rest hk hr =>
    simp only [removeAbsent, List.append_eq_nil_iff] at h
    cases hc : new.contains a.1 with
    | false => simp [hc] at h
    | true =>
      simp only [hc, ↓reduceIte] at h
      obtain ⟨htk, hck⟩ := hk h.1
      obtain ⟨htr, hcr⟩ := hr h.2
      exact ⟨by simp [trim, hc, htk, htr], ⟨fun hf => by simp [hc] at hf, hck, hcr⟩⟩

/-- Erased structural weight used exclusively in `termination_by` measures
    (never computed at runtime; `WellFounded.fix` erases proofs and measures). -/
private def forestWeight : HostForest → Nat
  | .nil => 1
  | .node _ kids rest => forestWeight kids + forestWeight rest + 4

private def forestListWeight : List HostForest → Nat
  | [] => 0
  | f :: rest => forestWeight f + forestListWeight rest

/-- Reference recursive specification for `allAbsentIndexed`. -/
def allAbsentIndexedRef (newIdx : PropsIndex) : HostForest → Bool
  | .nil => true
  | .node (id, _) kids rest =>
      !(newIdx.contains id.serial) && allAbsentIndexedRef newIdx kids && allAbsentIndexedRef newIdx rest

private def allAbsentLoop (newIdx : PropsIndex) (cur : HostForest) (work : List HostForest) : Bool :=
  match cur with
  | .nil =>
      match work with
      | [] => true
      | next :: rest => allAbsentLoop newIdx next rest
  | .node (id, _) kids rest =>
      if newIdx.contains id.serial then
        false
      else
        match _ : kids with
        | .nil => allAbsentLoop newIdx rest work
        | .node _ _ _ => allAbsentLoop newIdx kids (rest :: work)
termination_by forestWeight cur + forestListWeight work
decreasing_by
  all_goals (simp [*, forestWeight, forestListWeight]; try omega)

private def allAbsentWorkRef (newIdx : PropsIndex) : List HostForest → Bool
  | [] => true
  | f :: rest => allAbsentIndexedRef newIdx f && allAbsentWorkRef newIdx rest

private theorem allAbsentLoop_eq (newIdx : PropsIndex) (cur : HostForest) (work : List HostForest) :
    allAbsentLoop newIdx cur work =
      (allAbsentIndexedRef newIdx cur && allAbsentWorkRef newIdx work) := by
  cases cur with
  | nil =>
    cases work with
    | nil =>
      rewrite [allAbsentLoop]
      rfl
    | cons next rest =>
      rw [allAbsentLoop]
      exact allAbsentLoop_eq newIdx next rest
  | node a kids rest =>
    rcases a with ⟨id, props⟩
    cases hc : newIdx.contains id.serial with
    | true =>
      rw [allAbsentLoop.eq_def]
      simp [hc, allAbsentIndexedRef]
    | false =>
      cases kids with
      | nil =>
        rw [allAbsentLoop.eq_def]
        simp only [hc, Bool.false_eq_true, ↓reduceIte]
        rw [allAbsentLoop_eq newIdx rest work]
        change (allAbsentIndexedRef newIdx rest && allAbsentWorkRef newIdx work) =
          ((!(newIdx.contains id.serial) && true && allAbsentIndexedRef newIdx rest) &&
            allAbsentWorkRef newIdx work)
        simp [hc]
      | node ka kk kr =>
        rw [allAbsentLoop.eq_def]
        simp only [hc, Bool.false_eq_true, ↓reduceIte]
        rw [allAbsentLoop_eq newIdx (.node ka kk kr) (rest :: work)]
        change (allAbsentIndexedRef newIdx (.node ka kk kr) &&
            (allAbsentIndexedRef newIdx rest && allAbsentWorkRef newIdx work)) =
          ((!(newIdx.contains id.serial) && allAbsentIndexedRef newIdx (.node ka kk kr) &&
            allAbsentIndexedRef newIdx rest) && allAbsentWorkRef newIdx work)
        simp [hc, Bool.and_assoc]
termination_by forestWeight cur + forestListWeight work
decreasing_by
  all_goals (simp [*, forestWeight, forestListWeight]; try omega)

/-- Tail-recursive, explicit-workstack `allAbsentIndexed` (`O(1)` C stack in both dimensions). -/
def allAbsentIndexed (newIdx : PropsIndex) (f : HostForest) : Bool :=
  allAbsentLoop newIdx f []

theorem allAbsentIndexed_eq_ref (newIdx : PropsIndex) (f : HostForest) :
    allAbsentIndexed newIdx f = allAbsentIndexedRef newIdx f := by
  unfold allAbsentIndexed
  rw [allAbsentLoop_eq]
  simp [allAbsentWorkRef]

theorem allAbsentIndexed_sound (newIdx : PropsIndex) (f new : HostForest)
    (hIdx : ∀ id, newIdx.contains id.serial = new.contains id)
    (h : allAbsentIndexed newIdx f = true) :
    ∀ id ∈ f.ids, new.contains id = false := by
  rw [allAbsentIndexed_eq_ref] at h
  induction f with
  | nil => intro id hid; simp [HostForest.ids, Forest.labels] at hid
  | node a kids rest hk hr =>
    rcases a with ⟨id, props⟩
    simp only [allAbsentIndexedRef, Bool.and_eq_true, Bool.not_eq_true', hIdx id] at h
    rcases h with ⟨⟨ha, hkids⟩, hrest⟩
    intro q hq
    simp only [HostForest.ids, Forest.labels, List.map_cons, List.map_append,
      List.mem_cons, List.mem_append] at hq
    rcases hq with rfl | hqk | hqr
    · exact ha
    · exact hk hkids q hqk
    · exact hr hrest q hqr

theorem keptClosed_of_all_absent (f new : HostForest)
    (h : ∀ id ∈ f.ids, new.contains id = false) :
    HostForest.KeptClosed f new := by
  induction f with
  | nil => trivial
  | node a kids rest hk hr =>
    have hkids : ∀ id ∈ HostForest.ids kids, new.contains id = false := fun id hid =>
      h id (by simp only [HostForest.ids, Forest.labels, List.map_cons, List.map_append,
        List.mem_cons, List.mem_append] at hid ⊢; exact Or.inr (Or.inl hid))
    have hrest : ∀ id ∈ HostForest.ids rest, new.contains id = false := fun id hid =>
      h id (by simp only [HostForest.ids, Forest.labels, List.map_cons, List.map_append,
        List.mem_cons, List.mem_append] at hid ⊢; exact Or.inr (Or.inr hid))
    exact ⟨fun _ => hkids, hk hkids, hr hrest⟩

/-- Reference recursive specification for `trimCheckedIndexed`. -/
def trimCheckedIndexedRef (newIdx : PropsIndex) : HostForest → HostForest × Bool
  | .nil => (.nil, true)
  | .node a kids rest =>
      let rRest := trimCheckedIndexedRef newIdx rest
      if newIdx.contains a.1.serial then
        let rKids := trimCheckedIndexedRef newIdx kids
        (.node a rKids.1 rRest.1, rKids.2 && rRest.2)
      else
        (rRest.1, allAbsentIndexedRef newIdx kids && rRest.2)

private inductive TrimFrame where
  | enterKids (label : NodeId × Host.Props) (rest : HostForest)
  | doneKids (label : NodeId × Host.Props) (tKids : HostForest) (cKids : Bool)
  | dropFalse

private def trimFrameWeight : TrimFrame → Nat
  | .enterKids _ rest => forestWeight rest + 2
  | .doneKids _ _ _ => 1
  | .dropFalse => 1

private def trimStackWeight : List TrimFrame → Nat
  | [] => 0
  | fr :: rest => trimFrameWeight fr + trimStackWeight rest

private def trimMeasure (descending : Bool) (cur : HostForest) (stack : List TrimFrame) : Nat :=
  match descending with
  | true => forestWeight cur + trimStackWeight stack
  | false => trimStackWeight stack

private def trimCheckedLoop (newIdx : PropsIndex) (descending : Bool)
    (cur : HostForest) (curOk : Bool) (stack : List TrimFrame) : HostForest × Bool :=
  match descending with
  | true =>
      match cur with
      | .nil => trimCheckedLoop newIdx false .nil true stack
      | .node a kids rest =>
          if newIdx.contains a.1.serial then
            match _ : kids with
            | .nil => trimCheckedLoop newIdx true rest true (.doneKids a .nil true :: stack)
            | .node _ _ _ => trimCheckedLoop newIdx true kids true (.enterKids a rest :: stack)
          else
            if allAbsentIndexed newIdx kids then
              trimCheckedLoop newIdx true rest true stack
            else
              trimCheckedLoop newIdx true rest true (.dropFalse :: stack)
  | false =>
      match stack with
      | [] => (cur, curOk)
      | .enterKids a rest :: frames =>
          match _ : rest with
          | .nil => trimCheckedLoop newIdx false (.node a cur .nil) curOk frames
          | .node _ _ _ => trimCheckedLoop newIdx true rest true (.doneKids a cur curOk :: frames)
      | .doneKids a tKids cKids :: frames =>
          trimCheckedLoop newIdx false (.node a tKids cur) (cKids && curOk) frames
      | .dropFalse :: frames =>
          trimCheckedLoop newIdx false cur false frames
termination_by trimMeasure descending cur stack
decreasing_by
  all_goals (simp [*, trimMeasure, trimStackWeight, trimFrameWeight, forestWeight]; try omega)

private def applyTrimStack (newIdx : PropsIndex) :
    List TrimFrame → HostForest → Bool → HostForest × Bool
  | [], resF, resOk => (resF, resOk)
  | .enterKids a rest :: frames, tKids, cKids =>
      let rRest := trimCheckedIndexedRef newIdx rest
      applyTrimStack newIdx frames (.node a tKids rRest.1) (cKids && rRest.2)
  | .doneKids a tKids cKids :: frames, tRest, cRest =>
      applyTrimStack newIdx frames (.node a tKids tRest) (cKids && cRest)
  | .dropFalse :: frames, tRest, _ =>
      applyTrimStack newIdx frames tRest false

private theorem trimCheckedLoop_eq (newIdx : PropsIndex) (descending : Bool)
    (cur : HostForest) (curOk : Bool) (stack : List TrimFrame) :
    trimCheckedLoop newIdx descending cur curOk stack =
      match descending with
      | true =>
          let res := trimCheckedIndexedRef newIdx cur
          applyTrimStack newIdx stack res.1 res.2
      | false =>
          applyTrimStack newIdx stack cur curOk := by
  cases descending with
  | true =>
    cases cur with
    | nil =>
      rw [trimCheckedLoop]
      exact trimCheckedLoop_eq newIdx false .nil true stack
    | node a kids rest =>
      cases hc : newIdx.contains a.1.serial with
      | true =>
        cases kids with
        | nil =>
          rw [trimCheckedLoop]
          simp only [hc, ↓reduceIte]
          rw [trimCheckedLoop_eq newIdx true rest true (.doneKids a .nil true :: stack)]
          have hRef : trimCheckedIndexedRef newIdx (.node a .nil rest) =
              (.node a .nil (trimCheckedIndexedRef newIdx rest).1,
               (trimCheckedIndexedRef newIdx rest).2) := by
            change (if newIdx.contains a.1.serial then
                (.node a .nil (trimCheckedIndexedRef newIdx rest).1,
                 true && (trimCheckedIndexedRef newIdx rest).2)
              else ((trimCheckedIndexedRef newIdx rest).1,
                allAbsentIndexedRef newIdx .nil && (trimCheckedIndexedRef newIdx rest).2)) = _
            simp [hc]
          rewrite [hRef]
          rfl
        | node ka kk kr =>
          rw [trimCheckedLoop]
          simp only [hc, ↓reduceIte]
          rw [trimCheckedLoop_eq newIdx true (.node ka kk kr) true (.enterKids a rest :: stack)]
          have hRef : trimCheckedIndexedRef newIdx (.node a (.node ka kk kr) rest) =
              (.node a (trimCheckedIndexedRef newIdx (.node ka kk kr)).1 (trimCheckedIndexedRef newIdx rest).1,
               (trimCheckedIndexedRef newIdx (.node ka kk kr)).2 && (trimCheckedIndexedRef newIdx rest).2) := by
            change (if newIdx.contains a.1.serial then
                (.node a (trimCheckedIndexedRef newIdx (.node ka kk kr)).1 (trimCheckedIndexedRef newIdx rest).1,
                 (trimCheckedIndexedRef newIdx (.node ka kk kr)).2 && (trimCheckedIndexedRef newIdx rest).2)
              else ((trimCheckedIndexedRef newIdx rest).1,
                allAbsentIndexedRef newIdx (.node ka kk kr) && (trimCheckedIndexedRef newIdx rest).2)) = _
            simp [hc]
          rewrite [hRef]
          rfl
      | false =>
        cases ha : allAbsentIndexed newIdx kids with
        | true =>
          have haRef : allAbsentIndexedRef newIdx kids = true := by
            rw [← allAbsentIndexed_eq_ref]; exact ha
          rw [trimCheckedLoop.eq_def]
          simp only [hc, ha, Bool.false_eq_true, ↓reduceIte]
          rw [trimCheckedLoop_eq newIdx true rest true stack]
          have hRef : trimCheckedIndexedRef newIdx (.node a kids rest) =
              ((trimCheckedIndexedRef newIdx rest).1, (trimCheckedIndexedRef newIdx rest).2) := by
            change (if newIdx.contains a.1.serial then
                (.node a (trimCheckedIndexedRef newIdx kids).1 (trimCheckedIndexedRef newIdx rest).1,
                 (trimCheckedIndexedRef newIdx kids).2 && (trimCheckedIndexedRef newIdx rest).2)
              else ((trimCheckedIndexedRef newIdx rest).1,
                allAbsentIndexedRef newIdx kids && (trimCheckedIndexedRef newIdx rest).2)) = _
            simp [hc, haRef]
          rewrite [hRef]
          rfl
        | false =>
          have haRef : allAbsentIndexedRef newIdx kids = false := by
            rw [← allAbsentIndexed_eq_ref]; exact ha
          rw [trimCheckedLoop.eq_def]
          simp only [hc, ha, Bool.false_eq_true, ↓reduceIte]
          rw [trimCheckedLoop_eq newIdx true rest true (.dropFalse :: stack)]
          have hRef : trimCheckedIndexedRef newIdx (.node a kids rest) =
              ((trimCheckedIndexedRef newIdx rest).1, false) := by
            change (if newIdx.contains a.1.serial then
                (.node a (trimCheckedIndexedRef newIdx kids).1 (trimCheckedIndexedRef newIdx rest).1,
                 (trimCheckedIndexedRef newIdx kids).2 && (trimCheckedIndexedRef newIdx rest).2)
              else ((trimCheckedIndexedRef newIdx rest).1,
                allAbsentIndexedRef newIdx kids && (trimCheckedIndexedRef newIdx rest).2)) = _
            simp [hc, haRef]
          rewrite [hRef]
          rfl
  | false =>
    cases stack with
    | nil =>
      rewrite [trimCheckedLoop]
      rfl
    | cons fr frames =>
      cases fr with
      | enterKids a rest =>
        cases rest with
        | nil =>
          rw [trimCheckedLoop]
          dsimp only
          rw [trimCheckedLoop_eq newIdx false (.node a cur .nil) curOk frames]
          change applyTrimStack newIdx frames (.node a cur .nil) curOk =
            applyTrimStack newIdx frames (.node a cur .nil) (curOk && true)
          rw [Bool.and_true]
        | node ra rk rr =>
          rw [trimCheckedLoop]
          exact trimCheckedLoop_eq newIdx true (.node ra rk rr) true (.doneKids a cur curOk :: frames)
      | doneKids a tKids cKids =>
        rw [trimCheckedLoop]
        exact trimCheckedLoop_eq newIdx false (.node a tKids cur) (cKids && curOk) frames
      | dropFalse =>
        rw [trimCheckedLoop]
        exact trimCheckedLoop_eq newIdx false cur false frames
termination_by trimMeasure descending cur stack
decreasing_by
  all_goals (simp [*, trimMeasure, trimStackWeight, trimFrameWeight, forestWeight]; try omega)

/-- Tail-recursive, explicit-workstack `trimCheckedIndexed` (`O(1)` C stack in both dimensions). -/
def trimCheckedIndexed (newIdx : PropsIndex) (f : HostForest) : HostForest × Bool :=
  trimCheckedLoop newIdx true f true []

theorem trimCheckedIndexed_eq_ref (newIdx : PropsIndex) (f : HostForest) :
    trimCheckedIndexed newIdx f = trimCheckedIndexedRef newIdx f :=
  trimCheckedLoop_eq newIdx true f true []

theorem trimCheckedIndexed_fst (newIdx : PropsIndex) (old new : HostForest)
    (hIdx : ∀ id, newIdx.contains id.serial = new.contains id) :
    (trimCheckedIndexed newIdx old).1 = trim old new := by
  rw [trimCheckedIndexed_eq_ref]
  induction old with
  | nil => rfl
  | node a kids rest hk hr =>
    simp only [trimCheckedIndexedRef, trim, hIdx a.1]
    cases hc : new.contains a.1 with
    | true => simp [hk, hr]
    | false => simp [hr]

theorem trimCheckedIndexed_snd (newIdx : PropsIndex) (old new : HostForest)
    (hIdx : ∀ id, newIdx.contains id.serial = new.contains id)
    (h : (trimCheckedIndexed newIdx old).2 = true) :
    HostForest.KeptClosed old new := by
  rw [trimCheckedIndexed_eq_ref] at h
  induction old with
  | nil => trivial
  | node a kids rest hk hr =>
    simp only [trimCheckedIndexedRef, hIdx a.1] at h
    cases hc : new.contains a.1 with
    | true =>
      simp only [hc, ↓reduceIte, Bool.and_eq_true] at h
      exact ⟨fun hf => by simp [hc] at hf, hk h.1, hr h.2⟩
    | false =>
      simp only [hc, Bool.false_eq_true, ↓reduceIte, Bool.and_eq_true] at h
      have hall := allAbsentIndexed_sound newIdx kids new hIdx (by rw [allAbsentIndexed_eq_ref]; exact h.1)
      exact ⟨fun _ => hall, keptClosed_of_all_absent kids new hall, hr h.2⟩

theorem trim_eq_self_of_subset (old new : HostForest)
    (h : ∀ id ∈ old.ids, new.contains id = true) :
    trim old new = old := by
  induction old with
  | nil => rfl
  | node a kids rest hk hr =>
    have ha : new.contains a.1 = true := h a.1 (by simp [HostForest.ids, Forest.labels])
    have hkids : ∀ id ∈ HostForest.ids kids, new.contains id = true := fun id hid =>
      h id (by simp only [HostForest.ids, Forest.labels, List.map_cons, List.map_append,
        List.mem_cons, List.mem_append] at hid ⊢; exact Or.inr (Or.inl hid))
    have hrest : ∀ id ∈ HostForest.ids rest, new.contains id = true := fun id hid =>
      h id (by simp only [HostForest.ids, Forest.labels, List.map_cons, List.map_append,
        List.mem_cons, List.mem_append] at hid ⊢; exact Or.inr (Or.inr hid))
    simp [trim, ha, hk hkids, hr hrest]

theorem trim_self (f : HostForest) : trim f f = f :=
  trim_eq_self_of_subset f f (fun id hid => by simpa [HostForest.contains] using hid)

theorem keptClosed_of_subset (old new : HostForest)
    (h : ∀ id ∈ old.ids, new.contains id = true) :
    HostForest.KeptClosed old new := by
  induction old with
  | nil => trivial
  | node a kids rest hk hr =>
    have ha : new.contains a.1 = true := h a.1 (by simp [HostForest.ids, Forest.labels])
    have hkids : ∀ id ∈ HostForest.ids kids, new.contains id = true := fun id hid =>
      h id (by simp only [HostForest.ids, Forest.labels, List.map_cons, List.map_append,
        List.mem_cons, List.mem_append] at hid ⊢; exact Or.inr (Or.inl hid))
    have hrest : ∀ id ∈ HostForest.ids rest, new.contains id = true := fun id hid =>
      h id (by simp only [HostForest.ids, Forest.labels, List.map_cons, List.map_append,
        List.mem_cons, List.mem_append] at hid ⊢; exact Or.inr (Or.inr hid))
    exact ⟨fun hf => by simp [ha] at hf, hk hkids, hr hrest⟩

theorem keptClosed_self (f : HostForest) : HostForest.KeptClosed f f :=
  keptClosed_of_subset f f (fun id hid => by simpa [HostForest.contains] using hid)

def createFreshRev (oldIdx : PropsIndex) : List (NodeId × Host.Props) → List Host.Op → List Host.Op
  | [], rev => rev
  | (id, props) :: rest, rev =>
      if oldIdx.contains id.serial then
        createFreshRev oldIdx rest rev
      else
        createFreshRev oldIdx rest (.create id props :: rev)

theorem createFreshRev_eq (oldIdx : PropsIndex) (old : HostForest)
    (hIdx : ∀ id, oldIdx.contains id.serial = old.contains id)
    (xs : List (NodeId × Host.Props)) (rev : List Host.Op) :
    createFreshRev oldIdx xs rev =
      ((xs.filter (fun a => !(old.contains a.1))).map (fun a => .create a.1 a.2)).reverse ++ rev := by
  induction xs generalizing rev with
  | nil => rfl
  | cons a rest ih =>
    rcases a with ⟨id, props⟩
    simp only [createFreshRev, hIdx id]
    cases hc : old.contains id with
    | true => simp [hc, ih]
    | false =>
      simp only [hc, Bool.false_eq_true, ↓reduceIte, List.filter_cons, Bool.not_false,
        List.map_cons, List.reverse_cons]
      rw [ih]
      simp [List.append_assoc]

def freshLabelsRev (oldIdx : PropsIndex) :
    List (NodeId × Host.Props) → List (NodeId × Host.Props) → List (NodeId × Host.Props)
  | [], rev => rev
  | a :: rest, rev =>
      if oldIdx.contains a.1.serial then
        freshLabelsRev oldIdx rest rev
      else
        freshLabelsRev oldIdx rest (a :: rev)

theorem freshLabelsRev_eq (oldIdx : PropsIndex) (old : HostForest)
    (hIdx : ∀ id, oldIdx.contains id.serial = old.contains id)
    (xs rev : List (NodeId × Host.Props)) :
    freshLabelsRev oldIdx xs rev =
      (xs.filter (fun a => !(old.contains a.1))).reverse ++ rev := by
  induction xs generalizing rev with
  | nil => rfl
  | cons a rest ih =>
    simp only [freshLabelsRev, hIdx a.1]
    cases hc : old.contains a.1 with
    | true => simp [hc, ih]
    | false =>
      simp only [hc, Bool.false_eq_true, ↓reduceIte, List.filter_cons, Bool.not_false,
        List.reverse_cons]
      rw [ih]
      simp [List.append_assoc]

theorem freshLabels_self (f : HostForest) : freshLabels f f = [] := by
  unfold freshLabels
  apply List.filter_eq_nil_iff.mpr
  intro a ha
  have hm : a.1 ∈ f.ids := List.mem_map.mpr ⟨a, ha, rfl⟩
  have hc : f.contains a.1 = true := by simpa [HostForest.contains] using hm
  simp [hc]

theorem createFresh_self (f : HostForest) : createFresh f f = [] := by
  have hf := freshLabels_self f
  unfold freshLabels at hf
  simp [createFresh, hf]

/-! #### Linear fresh-serial check and `O(|f| + |fresh|)` `appendLabels` -/

def checkSerialRange : List (NodeId × Host.Props) → Nat → Bool
  | [], _ => true
  | (id, _) :: rest, expected =>
      id.serial == expected && checkSerialRange rest (expected + 1)

theorem checkSerialRange_sound (xs : List (NodeId × Host.Props)) (start : Nat)
    (h : checkSerialRange xs start = true) :
    xs.map (fun a => a.1.serial) = List.range' start xs.length := by
  induction xs generalizing start with
  | nil => rfl
  | cons a rest ih =>
    rcases a with ⟨id, props⟩
    simp only [checkSerialRange, Bool.and_eq_true, beq_iff_eq] at h
    rcases h with ⟨hfirst, hrest⟩
    simp [List.range', hfirst, ih (start + 1) hrest]

private def ofLeafListRevAux : List (NodeId × Host.Props) → HostForest → HostForest
  | [], acc => acc
  | a :: rest, acc => ofLeafListRevAux rest (.node a .nil acc)

/-- Tail-recursive `ofLeafList` (`O(1)` C stack, `O(|xs|)` time). -/
def ofLeafList : List (NodeId × Host.Props) → HostForest
  | [] => .nil
  | a :: rest => ofLeafListRevAux (a :: rest).reverse .nil

private theorem ofLeafListRevAux_append (xs ys : List (NodeId × Host.Props)) (acc : HostForest) :
    ofLeafListRevAux (xs ++ ys) acc = ofLeafListRevAux ys (ofLeafListRevAux xs acc) := by
  induction xs generalizing acc with
  | nil => rfl
  | cons a rest ih => exact ih (.node a .nil acc)

theorem ofLeafList_nil : ofLeafList [] = .nil := rfl

theorem ofLeafList_cons (a : NodeId × Host.Props) (rest : List (NodeId × Host.Props)) :
    ofLeafList (a :: rest) = .node a .nil (ofLeafList rest) := by
  cases rest with
  | nil => rfl
  | cons b tail =>
    change ofLeafListRevAux (a :: b :: tail).reverse .nil =
      .node a .nil (ofLeafListRevAux (b :: tail).reverse .nil)
    rewrite [List.reverse_cons, ofLeafListRevAux_append]
    rfl

/-- Reference recursive specification for `concatSiblings`. -/
def concatSiblingsRef : HostForest → HostForest → HostForest
  | .nil, tail => tail
  | .node a kids rest, tail => .node a kids (concatSiblingsRef rest tail)

private def collectSiblingsRev :
    HostForest → List ((NodeId × Host.Props) × HostForest) → List ((NodeId × Host.Props) × HostForest)
  | .nil, rev => rev
  | .node a kids rest, rev => collectSiblingsRev rest ((a, kids) :: rev)

private def rebuildSiblings :
    List ((NodeId × Host.Props) × HostForest) → HostForest → HostForest
  | [], acc => acc
  | (a, kids) :: rest, acc => rebuildSiblings rest (.node a kids acc)

/-- Tail-recursive `concatSiblings` (`O(1)` C stack, `O(top-level siblings)` time). -/
def concatSiblings : HostForest → HostForest → HostForest
  | .nil, tail => tail
  | .node a kids rest, tail => rebuildSiblings (collectSiblingsRev rest [(a, kids)]) tail

private theorem rebuildSiblings_collectSiblingsRev (f : HostForest)
    (rev : List ((NodeId × Host.Props) × HostForest)) (tail : HostForest) :
    rebuildSiblings (collectSiblingsRev f rev) tail =
      rebuildSiblings rev (concatSiblingsRef f tail) := by
  induction f generalizing rev with
  | nil => rfl
  | node a kids rest _ hr => exact hr ((a, kids) :: rev)

theorem concatSiblings_eq_ref (f tail : HostForest) :
    concatSiblings f tail = concatSiblingsRef f tail := by
  cases f with
  | nil => rfl
  | node a kids rest => exact rebuildSiblings_collectSiblingsRev rest [(a, kids)] tail

theorem concatSiblings_nil (f : HostForest) : concatSiblings f .nil = f := by
  rw [concatSiblings_eq_ref]
  induction f with
  | nil => rfl
  | node a kids rest _ hr => simp [concatSiblingsRef, hr]

theorem concatSiblings_cons (f tail : HostForest) (a : NodeId × Host.Props) :
    concatSiblings f (.node a .nil tail) = concatSiblings (f.append a) tail := by
  rw [concatSiblings_eq_ref, concatSiblings_eq_ref]
  induction f with
  | nil => rfl
  | node b kids rest _ hr => simp [concatSiblingsRef, HostForest.append, hr]

theorem concatSiblings_ofLeafList (f : HostForest) (xs : List (NodeId × Host.Props)) :
    concatSiblings f (ofLeafList xs) = appendLabels f xs := by
  induction xs generalizing f with
  | nil =>
    rw [ofLeafList_nil]
    exact concatSiblings_nil f
  | cons a rest ih =>
    rw [ofLeafList_cons]
    simp only [appendLabels, List.foldl_cons]
    rw [concatSiblings_cons]
    exact ih (f.append a)

/-! #### Single-pass indexed prop updates (`O(N log N)` replacing quadratic `runBatch` setters) -/

/-- Reference recursive specification for `updatePropsIndexed`. -/
def updatePropsIndexedRef (newIdx : PropsIndex) : HostForest → HostForest
  | .nil => .nil
  | .node (id, props) kids rest =>
      let nextProps := (newIdx[id.serial]?).getD props
      .node (id, nextProps) (updatePropsIndexedRef newIdx kids) (updatePropsIndexedRef newIdx rest)

private inductive UpdateFrame where
  | enterKids (label : NodeId × Host.Props) (rest : HostForest)
  | doneKids (label : NodeId × Host.Props) (kidsDone : HostForest)

private def updateFrameWeight : UpdateFrame → Nat
  | .enterKids _ rest => forestWeight rest + 2
  | .doneKids _ _ => 1

private def updateStackWeight : List UpdateFrame → Nat
  | [] => 0
  | fr :: rest => updateFrameWeight fr + updateStackWeight rest

private def updateMeasure (descending : Bool) (cur : HostForest) (stack : List UpdateFrame) : Nat :=
  match descending with
  | true => forestWeight cur + updateStackWeight stack
  | false => updateStackWeight stack

private def updatePropsLoop (newIdx : PropsIndex) (descending : Bool)
    (cur : HostForest) (stack : List UpdateFrame) : HostForest :=
  match descending with
  | true =>
      match cur with
      | .nil => updatePropsLoop newIdx false .nil stack
      | .node (id, props) kids rest =>
          let nextProps := (newIdx[id.serial]?).getD props
          match _ : kids with
          | .nil =>
              updatePropsLoop newIdx true rest (.doneKids (id, nextProps) .nil :: stack)
          | .node _ _ _ =>
              updatePropsLoop newIdx true kids (.enterKids (id, nextProps) rest :: stack)
  | false =>
      match stack with
      | [] => cur
      | .enterKids lbl rest :: frames =>
          match _ : rest with
          | .nil =>
              updatePropsLoop newIdx false (.node lbl cur .nil) frames
          | .node _ _ _ =>
              updatePropsLoop newIdx true rest (.doneKids lbl cur :: frames)
      | .doneKids lbl kidsDone :: frames =>
          updatePropsLoop newIdx false (.node lbl kidsDone cur) frames
termination_by updateMeasure descending cur stack
decreasing_by
  all_goals (simp [*, updateMeasure, updateStackWeight, updateFrameWeight, forestWeight]; try omega)

private def applyUpdateStack (newIdx : PropsIndex) : List UpdateFrame → HostForest → HostForest
  | [], res => res
  | .enterKids lbl rest :: frames, kidsDone =>
      applyUpdateStack newIdx frames (.node lbl kidsDone (updatePropsIndexedRef newIdx rest))
  | .doneKids lbl kidsDone :: frames, restDone =>
      applyUpdateStack newIdx frames (.node lbl kidsDone restDone)

private theorem updatePropsLoop_eq (newIdx : PropsIndex) (descending : Bool)
    (cur : HostForest) (stack : List UpdateFrame) :
    updatePropsLoop newIdx descending cur stack =
      applyUpdateStack newIdx stack
        (match descending with
         | true => updatePropsIndexedRef newIdx cur
         | false => cur) := by
  cases descending with
  | true =>
    cases cur with
    | nil =>
      rw [updatePropsLoop]
      exact updatePropsLoop_eq newIdx false .nil stack
    | node a kids rest =>
      rcases a with ⟨id, props⟩
      cases kids with
      | nil =>
        rw [updatePropsLoop]
        exact updatePropsLoop_eq newIdx true rest
          (.doneKids (id, (newIdx[id.serial]?).getD props) .nil :: stack)
      | node ka kk kr =>
        rw [updatePropsLoop]
        exact updatePropsLoop_eq newIdx true (.node ka kk kr)
          (.enterKids (id, (newIdx[id.serial]?).getD props) rest :: stack)
  | false =>
    cases stack with
    | nil =>
      rewrite [updatePropsLoop]
      rfl
    | cons fr frames =>
      cases fr with
      | enterKids lbl rest =>
        cases rest with
        | nil =>
          rw [updatePropsLoop]
          exact updatePropsLoop_eq newIdx false (.node lbl cur .nil) frames
        | node ra rk rr =>
          rw [updatePropsLoop]
          exact updatePropsLoop_eq newIdx true (.node ra rk rr)
            (.doneKids lbl cur :: frames)
      | doneKids lbl kidsDone =>
        rw [updatePropsLoop]
        exact updatePropsLoop_eq newIdx false (.node lbl kidsDone cur) frames
termination_by updateMeasure descending cur stack
decreasing_by
  all_goals (simp [*, updateMeasure, updateStackWeight, updateFrameWeight, forestWeight]; try omega)

/-- Tail-recursive, explicit-workstack `updatePropsIndexed` (`O(1)` C stack in both dimensions,
    preserving exact `O(N log N)` `TreeMap` indexing and unconditional semantics). -/
def updatePropsIndexed (newIdx : PropsIndex) (f : HostForest) : HostForest :=
  updatePropsLoop newIdx true f []

theorem updatePropsIndexed_eq_ref (newIdx : PropsIndex) (f : HostForest) :
    updatePropsIndexed newIdx f = updatePropsIndexedRef newIdx f :=
  updatePropsLoop_eq newIdx true f []

theorem updatePropsIndexed_nil (newIdx : PropsIndex) :
    updatePropsIndexed newIdx .nil = .nil := by
  rewrite [updatePropsIndexed_eq_ref]
  rfl

theorem updatePropsIndexed_node (newIdx : PropsIndex) (id : NodeId) (props : Host.Props)
    (kids rest : HostForest) :
    updatePropsIndexed newIdx (.node (id, props) kids rest) =
      .node (id, (newIdx[id.serial]?).getD props)
        (updatePropsIndexed newIdx kids) (updatePropsIndexed newIdx rest) := by
  simp only [updatePropsIndexed_eq_ref, updatePropsIndexedRef]

theorem labels_updatePropsIndexed (newIdx : PropsIndex) (f : HostForest) :
    Forest.labels (updatePropsIndexed newIdx f) =
      (Forest.labels f).map (fun a => (a.1, (newIdx[a.1.serial]?).getD a.2)) := by
  rw [updatePropsIndexed_eq_ref]
  induction f with
  | nil => rfl
  | node a kids rest hk hr =>
    rcases a with ⟨id, props⟩
    simp [updatePropsIndexedRef, Forest.labels, hk, hr, List.map_append]

theorem ids_updatePropsIndexed (newIdx : PropsIndex) (f : HostForest) :
    (updatePropsIndexed newIdx f).ids = f.ids := by
  simp [HostForest.ids, labels_updatePropsIndexed, List.map_map, Function.comp_def]

theorem rootIds_updatePropsIndexed (newIdx : PropsIndex) (f : HostForest) :
    (updatePropsIndexed newIdx f).rootIds = f.rootIds := by
  rw [updatePropsIndexed_eq_ref]
  induction f with
  | nil => rfl
  | node a kids rest _ hr =>
    rcases a with ⟨id, props⟩
    simp [updatePropsIndexedRef, HostForest.rootIds, hr]

theorem kidsOf_updatePropsIndexed (newIdx : PropsIndex) (f : HostForest) (q : NodeId) :
    (updatePropsIndexed newIdx f).kidsOf q = f.kidsOf q := by
  induction f with
  | nil =>
    rw [updatePropsIndexed_nil]
  | node a kids rest hk hr =>
    rcases a with ⟨id, props⟩
    rw [updatePropsIndexed_node]
    simp only [HostForest.kidsOf]
    split
    · simp [rootIds_updatePropsIndexed]
    · simp [hk, hr]

private theorem find_map_props (newIdx : PropsIndex) (xs : List (NodeId × Host.Props)) (id : NodeId) :
    ((xs.map (fun a => (a.1, (newIdx[a.1.serial]?).getD a.2))).find? (fun a => a.1 == id)).map Prod.snd =
      ((xs.find? (fun a => a.1 == id)).map Prod.snd).map (fun p => (newIdx[id.serial]?).getD p) := by
  induction xs with
  | nil => rfl
  | cons a rest ih =>
    rcases a with ⟨k, p⟩
    by_cases h : k = id
    · subst h
      simp [List.find?]
    · have hbf : (k == id) = false := by
        cases hb : (k == id) with
        | false => rfl
        | true => exact False.elim (h (beq_iff_eq.mp hb))
      simpa [List.find?, hbf] using ih

theorem propsOf_updatePropsIndexed (newIdx : PropsIndex) (f : HostForest) (id : NodeId) :
    (updatePropsIndexed newIdx f).propsOf id =
      (f.propsOf id).map (fun p => (newIdx[id.serial]?).getD p) := by
  simp only [HostForest.propsOf, labels_updatePropsIndexed]
  exact find_map_props newIdx (Forest.labels f) id

theorem updatePropsIndexed_concatSiblings (newIdx : PropsIndex) (a b : HostForest) :
    updatePropsIndexed newIdx (concatSiblings a b) =
      concatSiblings (updatePropsIndexed newIdx a) (updatePropsIndexed newIdx b) := by
  simp only [updatePropsIndexed_eq_ref, concatSiblings_eq_ref]
  induction a with
  | nil => rfl
  | node x kids rest _ hr =>
    rcases x with ⟨id, props⟩
    simp [concatSiblingsRef, updatePropsIndexedRef, hr]

theorem updatePropsIndexed_ofLeafList_eq_self (newIdx : PropsIndex)
    (xs : List (NodeId × Host.Props))
    (h : ∀ a ∈ xs, newIdx[a.1.serial]? = some a.2) :
    updatePropsIndexed newIdx (ofLeafList xs) = ofLeafList xs := by
  induction xs with
  | nil =>
    rw [ofLeafList_nil, updatePropsIndexed_nil]
  | cons a rest ih =>
    rcases a with ⟨id, props⟩
    have ha := h (id, props) (by simp)
    have hr := ih (fun b hb => h b (by simp [hb]))
    rewrite [ofLeafList_cons, updatePropsIndexed_node, updatePropsIndexed_nil, ha, hr]
    rfl

/-! #### Linear kept-kind compatibility check -/

def checkKeptKinds (oldIdx : PropsIndex) : List (NodeId × Host.Props) → Bool
  | [] => true
  | (id, props) :: rest =>
      match oldIdx[id.serial]? with
      | none => checkKeptKinds oldIdx rest
      | some prior => (propsKind prior == propsKind props) && checkKeptKinds oldIdx rest

theorem checkKeptKinds_sound (oldIdx : PropsIndex) (old : HostForest)
    (hIdx : ∀ id, oldIdx[id.serial]? = old.propsOf id)
    (xs : List (NodeId × Host.Props))
    (h : checkKeptKinds oldIdx xs = true) :
    ∀ a ∈ xs, ∀ prior, old.propsOf a.1 = some prior → propsKind prior = propsKind a.2 := by
  induction xs with
  | nil => intro a ha; simp at ha
  | cons b rest ih =>
    rcases b with ⟨id, props⟩
    simp only [checkKeptKinds, hIdx id] at h
    cases hp : old.propsOf id with
    | none =>
      simp only [hp] at h
      intro a ha prior hap
      rcases List.mem_cons.mp ha with rfl | haRest
      · simp [hp] at hap
      · exact ih h a haRest prior hap
    | some p0 =>
      simp only [hp, Bool.and_eq_true, beq_iff_eq] at h
      rcases h with ⟨hkind, hrest⟩
      intro a ha prior hap
      rcases List.mem_cons.mp ha with rfl | haRest
      · rw [hp] at hap
        cases hap
        exact hkind
      · exact ih hrest a haRest prior hap

end Lakeport.Host.Renderer
