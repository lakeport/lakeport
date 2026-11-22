/-! Stable first-match UInt32 index and its exact lookup/refinement laws.
Extracted unchanged from the retired LPST codec; no style shadow or wire format. -/
namespace LakeportStyle.KeyIndex

variable {α : Type}

/-- Key order used by the stable merge sort. -/
def keyLe (a b : UInt32 × α) : Bool := decide (a.1 ≤ b.1)

/-- Keep the first element of every run of equal keys (input sorted by key). -/
def dedupGo : Option UInt32 → List (UInt32 × α) → List (UInt32 × α)
  | _, [] => []
  | p, x :: rest => if p = some x.1 then dedupGo p rest else x :: dedupGo (some x.1) rest

/-- Tail-recursive `dedupGo` into an array accumulator (no stack growth on large shadows). -/
def dedupInto : Option UInt32 → List (UInt32 × α) → Array (UInt32 × α) → Array (UInt32 × α)
  | _, [], acc => acc
  | p, x :: rest, acc => if p = some x.1 then dedupInto p rest acc else dedupInto (some x.1) rest (acc.push x)

/-- Key-sorted, first-occurrence-deduplicated array of `xs` (stable merge sort + run dedup). -/
def build (xs : List (UInt32 × α)) : Array (UInt32 × α) :=
  dedupInto none (xs.mergeSort keyLe) #[]

/-- Binary search for `k` in `a[lo:hi]`; total (no `a[i]!`), terminates on `hi - lo`. -/
def findAux (a : Array (UInt32 × α)) (k : UInt32) (lo hi : Nat) : Option α :=
  if lo < hi then
    let mid := (lo + hi) / 2
    match a[mid]? with
    | none => none
    | some (k', v) =>
      if k < k' then findAux a k lo mid
      else if k' < k then findAux a k (mid + 1) hi
      else some v
  else none
termination_by hi - lo
decreasing_by all_goals omega

/-- Value stored under `k`, if any. -/
def find (a : Array (UInt32 × α)) (k : UInt32) : Option α := findAux a k 0 a.size

/-! ## Proofs -/

theorem keyLe_trans (a b c : UInt32 × α) (h₁ : keyLe a b) (h₂ : keyLe b c) : keyLe a c := by
  simp only [keyLe, decide_eq_true_eq, UInt32.le_iff_toNat_le] at *; omega

theorem keyLe_total (a b : UInt32 × α) : (keyLe a b || keyLe b a) = true := by
  simp only [keyLe, Bool.or_eq_true, decide_eq_true_eq, UInt32.le_iff_toNat_le]; omega

theorem lookup_eq_filter (l : List (UInt32 × α)) (k : UInt32) :
    l.lookup k = ((l.filter fun p => k == p.1).head?).map Prod.snd := by
  induction l with
  | nil => rfl
  | cons hd rest ih =>
    obtain ⟨k', v⟩ := hd
    simp only [List.lookup_cons, List.filter_cons]
    cases h : k == k' <;> simp [ih]

/-- Stability: merge sort by key keeps the relative order of equal-key entries. -/
theorem filter_mergeSort (l : List (UInt32 × α)) (k : UInt32) :
    (l.mergeSort keyLe).filter (fun p => k == p.1) = l.filter (fun p => k == p.1) := by
  have hpw : (l.filter fun p => k == p.1).Pairwise (fun a b => keyLe a b = true) := by
    induction l with
    | nil => simp
    | cons x rest ih =>
      rw [List.filter_cons]
      split
      · rename_i hx
        refine List.pairwise_cons.mpr ⟨fun y hy => ?_, ih⟩
        have hy := (List.mem_filter.mp hy).2
        simp only [beq_iff_eq] at hx hy
        simp [keyLe, ← hx, ← hy]
      · exact ih
  have hsub : List.Sublist (l.filter (fun p => k == p.1)) (l.mergeSort keyLe) :=
    List.sublist_mergeSort keyLe_trans keyLe_total hpw List.filter_sublist
  have hsub2 := hsub.filter (fun p => k == p.1)
  rw [List.filter_filter] at hsub2
  simp only [Bool.and_self] at hsub2
  have hlen := ((List.mergeSort_perm l keyLe).filter (fun p => k == p.1)).length_eq
  exact (hsub2.eq_of_length hlen.symm).symm

theorem lookup_mergeSort (l : List (UInt32 × α)) (k : UInt32) :
    (l.mergeSort keyLe).lookup k = l.lookup k := by
  rw [lookup_eq_filter, lookup_eq_filter, filter_mergeSort]

theorem lookup_none_of_lt (l : List (UInt32 × α)) (k : UInt32) (h : ∀ p ∈ l, k < p.1) :
    l.lookup k = none := by
  rw [List.lookup_eq_none_iff]
  intro p hp
  have := h p hp
  simp only [bne_iff_ne, ne_eq]
  intro e; subst e; exact UInt32.lt_irrefl _ this

/-- Deduplication keeps first-occurrence lookups on a key-sorted list. -/
theorem lookup_dedupGo (s : List (UInt32 × α)) (p : Option UInt32) (k : UInt32)
    (sorted : s.Pairwise fun a b => keyLe a b = true)
    (lower : ∀ q, p = some q → ∀ x ∈ s, q ≤ x.1) :
    (dedupGo p s).lookup k = if p = some k then none else s.lookup k := by
  induction s generalizing p with
  | nil => simp [dedupGo]
  | cons x rest ih =>
    obtain ⟨k', v⟩ := x
    rw [List.pairwise_cons] at sorted
    have restLower : ∀ y ∈ rest, k' ≤ y.1 := fun y hy => by
      simpa [keyLe] using sorted.1 y hy
    simp only [dedupGo]
    by_cases hp : p = some k'
    · simp only [hp, ite_true]
      rw [ih (some k') sorted.2 (fun q hq y hy => by cases hq; exact restLower y hy)]
      by_cases hk : k' = k
      · subst hk; simp
      · have : (some k' = some k) = False := by simp [hk]
        have hb : (k == k') = false := by simpa using Ne.symm hk
        simp [List.lookup_cons, this, hb]
    · simp only [hp, ite_false, List.lookup_cons]
      by_cases hk : k = k'
      · subst hk
        have : ¬ p = some k := hp
        simp [this]
      · have hbeq : (k == k') = false := by simpa using hk
        simp only [hbeq]
        rw [ih (some k') sorted.2 (fun q hq y hy => by cases hq; exact restLower y hy)]
        have : ¬ (some k' = some k) := by simp [Ne.symm hk]
        simp only [this, ite_false]
        split
        · rename_i hpk
          subst hpk
          have hlt : k < k' := by
            have := lower k rfl (k', v) (by simp)
            simp only [UInt32.le_iff_toNat_le] at this
            have : k.toNat ≠ k'.toNat := fun e => hk (UInt32.toNat_inj.mp e)
            rw [UInt32.lt_iff_toNat_lt]; omega
          exact lookup_none_of_lt rest k (fun y hy => by
            have := restLower y hy
            simp only [UInt32.le_iff_toNat_le] at this
            rw [UInt32.lt_iff_toNat_lt] at hlt ⊢; omega)
        · rfl

/-- Output keys are strictly increasing and above the previous key. -/
theorem dedupGo_sorted (s : List (UInt32 × α)) (p : Option UInt32)
    (sorted : s.Pairwise fun a b => keyLe a b = true)
    (lower : ∀ q, p = some q → ∀ x ∈ s, q ≤ x.1) :
    (dedupGo p s).Pairwise (fun a b => a.1 < b.1) ∧
      ∀ q, p = some q → ∀ x ∈ dedupGo p s, q < x.1 := by
  induction s generalizing p with
  | nil => simp [dedupGo]
  | cons x rest ih =>
    rw [List.pairwise_cons] at sorted
    have restLower : ∀ y ∈ rest, x.1 ≤ y.1 := fun y hy => by
      simpa [keyLe] using sorted.1 y hy
    have ihx := ih (some x.1) sorted.2 (fun q hq y hy => by cases hq; exact restLower y hy)
    simp only [dedupGo]
    by_cases hp : p = some x.1
    · simp only [hp, ite_true]
      refine ⟨ihx.1, fun q hq y hy => ?_⟩
      exact ihx.2 q hq y hy
    · simp only [hp, ite_false, List.pairwise_cons, List.mem_cons]
      refine ⟨⟨fun y hy => ihx.2 x.1 rfl y hy, ihx.1⟩, ?_⟩
      intro q hq y hy
      have hle := lower q hq x (by simp)
      have hne : q ≠ x.1 := fun e => hp (by rw [hq, e])
      have hlt : q < x.1 := by
        simp only [UInt32.le_iff_toNat_le] at hle
        have : q.toNat ≠ x.1.toNat := fun e => hne (UInt32.toNat_inj.mp e)
        rw [UInt32.lt_iff_toNat_lt]; omega
      rcases hy with rfl | hy
      · exact hlt
      · have := ihx.2 x.1 rfl y hy
        rw [UInt32.lt_iff_toNat_lt] at hlt this ⊢; omega

/-- Strictly sorted by key, in array-index form. -/
def Sorted (a : Array (UInt32 × α)) : Prop :=
  ∀ (i j : Nat) (x y : UInt32 × α), i < j → a[i]? = some x → a[j]? = some y → x.1 < y.1

theorem findAux_sound (a : Array (UInt32 × α)) (k : UInt32) (lo hi : Nat) (v : α)
    (h : findAux a k lo hi = some v) : ∃ i : Nat, a[i]? = some (k, v) := by
  induction lo, hi using findAux.induct a k with
  | case1 lo hi hlt mid hmid =>
    have hm : a[(lo + hi) / 2]? = none := hmid
    rw [findAux] at h; simp only [hlt, ite_true] at h; rw [hm] at h; cases h
  | case2 lo hi hlt mid k' w hmid hk ih =>
    have hm : a[(lo + hi) / 2]? = some (k', w) := hmid
    rw [findAux] at h; simp only [hlt, ite_true] at h; rw [hm] at h
    simp only [hk, ite_true] at h; exact ih h
  | case3 lo hi hlt mid k' w hmid hk hk' ih =>
    have hm : a[(lo + hi) / 2]? = some (k', w) := hmid
    rw [findAux] at h; simp only [hlt, ite_true] at h; rw [hm] at h
    simp only [hk, hk', ite_true, ite_false] at h; exact ih h
  | case4 lo hi hlt mid k' w hmid hk hk' =>
    have hm : a[(lo + hi) / 2]? = some (k', w) := hmid
    rw [findAux] at h; simp only [hlt, ite_true] at h; rw [hm] at h
    simp only [hk, hk', ite_false, Option.some.injEq] at h
    subst h
    have : k' = k := by
      rw [UInt32.lt_iff_toNat_lt] at hk hk'
      exact UInt32.toNat_inj.mp (by omega)
    subst this
    exact ⟨mid, hmid⟩
  | case5 lo hi hlt =>
    rw [findAux] at h; simp [hlt] at h

theorem findAux_complete (a : Array (UInt32 × α)) (k : UInt32) (lo hi : Nat) (v : α)
    (sorted : Sorted a) (i : Nat) (hlo : lo ≤ i) (hhi : i < hi) (hsz : hi ≤ a.size)
    (hi' : a[i]? = some (k, v)) : findAux a k lo hi = some v := by
  induction lo, hi using findAux.induct a k with
  | case1 lo hi hlt mid hmid =>
    exfalso
    have : mid < a.size := by omega
    simp at hmid; omega
  | case2 lo hi hlt mid k' w hmid hk ih =>
    have hm : a[(lo + hi) / 2]? = some (k', w) := hmid
    rw [findAux]; simp only [hlt, ite_true]; rw [hm]; simp only [hk, ite_true]
    apply ih hlo _ (by omega)
    rcases Nat.lt_trichotomy i mid with h | h | h
    · exact h
    · subst h; rw [hmid] at hi'; cases hi'; exact absurd hk (UInt32.lt_irrefl _)
    · have := sorted mid i _ _ h hmid hi'
      simp only at this
      rw [UInt32.lt_iff_toNat_lt] at hk this; omega
  | case3 lo hi hlt mid k' w hmid hk hk' ih =>
    have hm : a[(lo + hi) / 2]? = some (k', w) := hmid
    rw [findAux]; simp only [hlt, ite_true]; rw [hm]; simp only [hk, hk', ite_false]
    apply ih _ hhi hsz
    rcases Nat.lt_trichotomy i mid with h | h | h
    · have := sorted i mid _ _ h hi' hmid
      simp only at this
      rw [UInt32.lt_iff_toNat_lt] at hk' this; omega
    · subst h; rw [hmid] at hi'; cases hi'; exact absurd hk' (UInt32.lt_irrefl _)
    · omega
  | case4 lo hi hlt mid k' w hmid hk hk' =>
    have hm : a[(lo + hi) / 2]? = some (k', w) := hmid
    rw [findAux]; simp only [hlt, ite_true]; rw [hm]; simp only [hk, hk', ite_false]
    have hkk : k' = k := by
      rw [UInt32.lt_iff_toNat_lt] at hk hk'
      exact UInt32.toNat_inj.mp (by omega)
    subst hkk
    rcases Nat.lt_trichotomy i mid with h | h | h
    · have := sorted i mid _ _ h hi' hmid
      exact absurd this (UInt32.lt_irrefl _)
    · subst h; rw [hmid] at hi'; cases hi'; rfl
    · have := sorted mid i _ _ h hmid hi'
      exact absurd this (UInt32.lt_irrefl _)
  | case5 lo hi hlt => omega

theorem find_eq_lookup (a : Array (UInt32 × α)) (k : UInt32) (sorted : Sorted a) :
    find a k = a.toList.lookup k := by
  cases hl : a.toList.lookup k with
  | some v =>
    obtain ⟨l₁, l₂, heq, _⟩ := List.lookup_eq_some_iff.mp hl
    have hmem : (k, v) ∈ a.toList := by rw [heq]; simp
    obtain ⟨i, hi⟩ := List.mem_iff_getElem?.mp hmem
    rw [Array.getElem?_toList] at hi
    have hisz : i < a.size := by
      rcases Nat.lt_or_ge i a.size with h | h
      · exact h
      · rw [Array.getElem?_eq_none_iff.mpr h] at hi; cases hi
    exact findAux_complete a k 0 a.size v sorted i (Nat.zero_le _) hisz (Nat.le_refl _) hi
  | none =>
    cases hf : find a k with
    | none => rfl
    | some w =>
      exfalso
      obtain ⟨i, hi⟩ := findAux_sound a k 0 a.size w hf
      rw [← Array.getElem?_toList] at hi
      have hmem := List.mem_of_getElem? hi
      have := List.lookup_eq_none_iff.mp hl _ hmem
      simp at this

theorem sorted_toArray (l : List (UInt32 × α)) (h : l.Pairwise fun a b => a.1 < b.1) :
    Sorted l.toArray := by
  intro i j x y hij hx hy
  rw [List.getElem?_toArray] at hx hy
  rw [List.pairwise_iff_getElem] at h
  obtain ⟨hi, hx⟩ := List.getElem?_eq_some_iff.mp hx
  obtain ⟨hj, hy⟩ := List.getElem?_eq_some_iff.mp hy
  have := h i j hi hj hij
  rw [hx, hy] at this; exact this

theorem dedupInto_toList (p : Option UInt32) (s : List (UInt32 × α)) (acc : Array (UInt32 × α)) :
    (dedupInto p s acc).toList = acc.toList ++ dedupGo p s := by
  induction s generalizing p acc with
  | nil => simp [dedupInto, dedupGo]
  | cons x rest ih =>
    simp only [dedupInto, dedupGo]
    split <;> simp [ih]

theorem build_eq (xs : List (UInt32 × α)) : build xs = (dedupGo none (xs.mergeSort keyLe)).toArray := by
  apply Array.toList_inj.mp
  simp [build, dedupInto_toList]

theorem build_sorted (xs : List (UInt32 × α)) : Sorted (build xs) := by
  rw [build_eq]
  exact sorted_toArray _ (dedupGo_sorted _ none (List.pairwise_mergeSort keyLe_trans keyLe_total xs)
    (by simp)).1

/-- The headline index law: `find (build xs) = xs.lookup`, first occurrence wins. -/
theorem find_build (xs : List (UInt32 × α)) (k : UInt32) : find (build xs) k = xs.lookup k := by
  rw [find_eq_lookup _ _ (build_sorted xs), build_eq, List.toList_toArray,
    lookup_dedupGo _ none k (List.pairwise_mergeSort keyLe_trans keyLe_total xs) (by simp)]
  simp [lookup_mergeSort]

/-- Tail-recursive strict `UInt32` key increase scan. -/
def strictlyIncFrom (prev : UInt32) : List (UInt32 × α) → Bool
  | [] => true
  | x :: rest => if prev < x.1 then strictlyIncFrom x.1 rest else false

/-- `O(N)` check whether `xs` is already strictly sorted by `UInt32` key (no duplicates). -/
def isStrictlyIncreasing : List (UInt32 × α) → Bool
  | [] => true
  | x :: rest => strictlyIncFrom x.1 rest

theorem strictlyIncFrom_pairwise (prev : UInt32) (xs : List (UInt32 × α))
    (h : strictlyIncFrom prev xs = true) :
    (∀ y ∈ xs, prev < y.1) ∧ xs.Pairwise (fun a b => a.1 < b.1) := by
  induction xs generalizing prev with
  | nil => simp
  | cons x rest ih =>
    unfold strictlyIncFrom at h
    by_cases hlt : prev < x.1
    · simp only [hlt, ↓reduceIte] at h
      obtain ⟨hall, hpw⟩ := ih x.1 h
      refine ⟨?_, List.pairwise_cons.mpr ⟨hall, hpw⟩⟩
      intro y hy
      rcases List.mem_cons.mp hy with rfl | hy
      · exact hlt
      · have hy' := hall y hy
        rw [UInt32.lt_iff_toNat_lt] at hlt hy' ⊢; omega
    · simp [hlt] at h

theorem dedupGo_of_strictly_sorted (s : List (UInt32 × α)) (p : Option UInt32)
    (sorted : s.Pairwise fun a b => a.1 < b.1)
    (lower : ∀ q, p = some q → ∀ x ∈ s, q < x.1) :
    dedupGo p s = s := by
  induction s generalizing p with
  | nil => rfl
  | cons x rest ih =>
    rw [List.pairwise_cons] at sorted
    have hp : p ≠ some x.1 := by
      intro heq
      have hlt := lower x.1 heq x List.mem_cons_self
      exact UInt32.lt_irrefl _ hlt
    simp only [dedupGo, hp, ↓reduceIte]
    congr 1
    exact ih (some x.1) sorted.2 (fun q hq y hy => by cases hq; exact sorted.1 y hy)

/-- Fast `KeyIndex` builder: `O(N)` `toArray` when keys are already strictly increasing (e.g.
    preorder `NodeId` allocations), falling back to `O(N log N)` `build` otherwise. -/
def buildFast (xs : List (UInt32 × α)) : Array (UInt32 × α) :=
  if isStrictlyIncreasing xs then
    xs.toArray
  else
    build xs

theorem buildFast_eq_build (xs : List (UInt32 × α)) : buildFast xs = build xs := by
  unfold buildFast
  by_cases hinc : isStrictlyIncreasing xs = true
  · simp only [hinc, ↓reduceIte]
    have hpwLt : xs.Pairwise (fun a b => a.1 < b.1) := by
      cases xs with
      | nil => simp
      | cons x rest =>
        obtain ⟨hall, hrest⟩ := strictlyIncFrom_pairwise x.1 rest hinc
        exact List.pairwise_cons.mpr ⟨hall, hrest⟩
    have hpwLe : xs.Pairwise (fun a b => keyLe a b = true) := by
      refine hpwLt.imp ?_
      intro a b hlt
      simp only [keyLe, decide_eq_true_eq, UInt32.le_iff_toNat_le]
      rw [UInt32.lt_iff_toNat_lt] at hlt
      omega
    rw [build_eq, List.mergeSort_of_pairwise hpwLe,
      dedupGo_of_strictly_sorted xs none hpwLt (by simp)]
  · simp [hinc]

theorem contains_eq_lookup_isSome (live : List UInt32) (i : UInt32) :
    live.contains i = ((live.map fun j => (j, ())).lookup i).isSome := by
  apply Bool.eq_iff_iff.mpr
  simp [List.lookup_isSome_iff]

end LakeportStyle.KeyIndex
