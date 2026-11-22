import LakeportStyle.StyledView.Attrs

namespace LakeportStyle

/-! ## Key deduplication -/

def dedupKeys.go (seen : List ViewApi.Identity) : List (ViewApi.Identity × α) → List (ViewApi.Identity × α)
  | [] => []
  | (k, v) :: rest => if seen.contains k then go seen rest else (k, v) :: go (k :: seen) rest

/-- Keep the first child of every identity. -/
def dedupKeys (cs : List (ViewApi.Identity × α)) : List (ViewApi.Identity × α) := dedupKeys.go [] cs

theorem dedupKeys.go_mem (seen : List ViewApi.Identity) (cs : List (ViewApi.Identity × α))
    (x : ViewApi.Identity × α) (h : x ∈ dedupKeys.go seen cs) : x ∈ cs := by
  induction cs generalizing seen with
  | nil => simp [dedupKeys.go] at h
  | cons hd rest ih =>
    obtain ⟨k, v⟩ := hd
    simp only [dedupKeys.go] at h
    split at h
    · exact List.mem_cons_of_mem _ (ih seen h)
    · rcases List.mem_cons.mp h with rfl | h
      · exact List.mem_cons_self
      · exact List.mem_cons_of_mem _ (ih _ h)

theorem dedupKeys.go_keys (seen : List ViewApi.Identity) (cs : List (ViewApi.Identity × α)) :
    ((dedupKeys.go seen cs).map Prod.fst).Nodup ∧ ∀ k ∈ (dedupKeys.go seen cs).map Prod.fst, k ∉ seen := by
  induction cs generalizing seen with
  | nil => simp [dedupKeys.go]
  | cons hd rest ih =>
    obtain ⟨k, v⟩ := hd
    simp only [dedupKeys.go]
    split
    · exact ih seen
    · rename_i hk
      obtain ⟨nd, fresh⟩ := ih (k :: seen)
      refine ⟨?_, ?_⟩
      · simp only [List.map_cons, List.nodup_cons]
        refine ⟨?_, nd⟩
        intro hm
        exact fresh k hm List.mem_cons_self
      · intro k' hk'
        simp only [List.map_cons, List.mem_cons] at hk'
        rcases hk' with rfl | hk'
        · simpa using hk
        · intro hs
          exact fresh k' hk' (List.mem_cons_of_mem _ hs)

theorem dedupKeys_nodup (cs : List (ViewApi.Identity × α)) : ((dedupKeys cs).map Prod.fst).Nodup :=
  (dedupKeys.go_keys [] cs).1

theorem dedupKeys_mem (cs : List (ViewApi.Identity × α)) (x : ViewApi.Identity × α)
    (h : x ∈ dedupKeys cs) : x ∈ cs :=
  dedupKeys.go_mem [] cs x h

/-- Deduplication looks only at identities, so it commutes with mapping the values. -/
theorem dedupKeys.go_map (f : α → β) (seen : List ViewApi.Identity) (cs : List (ViewApi.Identity × α)) :
    dedupKeys.go seen (cs.map fun p => (p.1, f p.2)) = (dedupKeys.go seen cs).map fun p => (p.1, f p.2) := by
  induction cs generalizing seen with
  | nil => rfl
  | cons hd rest ih =>
    obtain ⟨k, v⟩ := hd
    simp only [List.map_cons, dedupKeys.go]
    split <;> simp [ih]

theorem dedupKeys_map (f : α → β) (cs : List (ViewApi.Identity × α)) :
    dedupKeys (cs.map fun p => (p.1, f p.2)) = (dedupKeys cs).map fun p => (p.1, f p.2) :=
  dedupKeys.go_map f [] cs

/-! ### Fast `O(M)` / `O(M log M)` tail-recursive key deduplication (`dedupKeysFast`)

1. **Zero-allocation `O(M)` fast-path (`isStrictlyIncreasing`):** Compares `Identity` tuples in
   slot-first lexicographic order `(lifetime, owner, key)`. Because `slotted` assigns strictly
   increasing `lifetime` across template slots (`0, 1, 2, …`), strictly increasing `key` within
   unkeyed slots, and monotonic keys on ordinary keyed lists, almost every JSX element hits this
   branch and returns `cs` directly (`0` allocations).
2. **`O(M log M)` tail-recursive fallback (`dedupKeysFallback`):** Stably merge-sorts `(id, idx)`
   pairs into a deduplicated array index (`IdIndex.build`) and filters `cs` in a single
   tail-recursive pass (`IdIndex.find ix k == some idx`), matching `dedupKeys` unconditionally
   (`dedupKeysFast_eq_dedupKeys`). -/

namespace IdIndex

/-- Strict lexicographic order on `(lifetime, owner, key)` matching `slotted` template order. -/
def idLt (a b : ViewApi.Identity) : Bool :=
  if a.lifetime < b.lifetime then true
  else if b.lifetime < a.lifetime then false
  else if a.owner < b.owner then true
  else if b.owner < a.owner then false
  else decide (a.key < b.key)

def idLe {β : Type} (a b : ViewApi.Identity × β) : Bool :=
  decide (a.1 = b.1) || idLt a.1 b.1

theorem idLt_iff (a b : ViewApi.Identity) :
    idLt a b = true ↔
      (a.lifetime < b.lifetime ∨
        (a.lifetime = b.lifetime ∧ (a.owner < b.owner ∨ (a.owner = b.owner ∧ a.key < b.key)))) := by
  unfold idLt
  by_cases h1 : a.lifetime < b.lifetime
  · simp [h1]
  · by_cases h2 : b.lifetime < a.lifetime
    · simp [h1, h2]; omega
    · have he1 : a.lifetime = b.lifetime := by omega
      by_cases h3 : a.owner < b.owner
      · simp [h3, he1]
      · by_cases h4 : b.owner < a.owner
        · simp [h1, h2, h3, h4]; omega
        · have he2 : a.owner = b.owner := by omega
          simp [he1, he2]

theorem idLt_irrefl (a : ViewApi.Identity) : idLt a a = false := by
  cases h : idLt a a
  · rfl
  · rw [idLt_iff] at h; omega

theorem idLt_ne {a b : ViewApi.Identity} (h : idLt a b = true) : a ≠ b := by
  intro heq; subst heq; rw [idLt_irrefl] at h; cases h

theorem idLt_trans {a b c : ViewApi.Identity} (h₁ : idLt a b = true) (h₂ : idLt b c = true) :
    idLt a c = true := by
  rw [idLt_iff] at h₁ h₂ ⊢
  omega

theorem idLt_eq_of_not_lt {a b : ViewApi.Identity} (h₁ : idLt a b = false) (h₂ : idLt b a = false) :
    a = b := by
  have n1 : ¬ (idLt a b = true) := by simp [h₁]
  have n2 : ¬ (idLt b a = true) := by simp [h₂]
  rw [idLt_iff] at n1 n2
  cases a with | mk ao al ak =>
  cases b with | mk bo bl bk =>
  dsimp only at n1 n2
  have hl : al = bl := by omega
  have ho : ao = bo := by omega
  have hk : ak = bk := by omega
  subst hl ho hk; rfl

theorem idLe_trans {β : Type} (a b c : ViewApi.Identity × β) (h₁ : idLe a b) (h₂ : idLe b c) :
    idLe a c := by
  simp only [idLe, Bool.or_eq_true, decide_eq_true_eq] at h₁ h₂ ⊢
  rcases h₁ with he1 | hlt1
  · rcases h₂ with he2 | hlt2
    · left; exact he1.trans he2
    · right; rw [he1]; exact hlt2
  · rcases h₂ with he2 | hlt2
    · right; rw [← he2]; exact hlt1
    · right; exact idLt_trans hlt1 hlt2

theorem idLe_total {β : Type} (a b : ViewApi.Identity × β) : (idLe a b || idLe b a) = true := by
  simp only [idLe, Bool.or_eq_true, decide_eq_true_eq]
  cases hab : idLt a.1 b.1
  · cases hba : idLt b.1 a.1
    · left; left; exact idLt_eq_of_not_lt hab hba
    · right; right; rfl
  · left; right; rfl

def dedupGo {β : Type} : Option ViewApi.Identity → List (ViewApi.Identity × β) → List (ViewApi.Identity × β)
  | _, [] => []
  | p, x :: rest => if p = some x.1 then dedupGo p rest else x :: dedupGo (some x.1) rest

def dedupInto {β : Type} : Option ViewApi.Identity → List (ViewApi.Identity × β) →
    Array (ViewApi.Identity × β) → Array (ViewApi.Identity × β)
  | _, [], acc => acc
  | p, x :: rest, acc =>
    if p = some x.1 then dedupInto p rest acc else dedupInto (some x.1) rest (acc.push x)

def build {β : Type} (xs : List (ViewApi.Identity × β)) : Array (ViewApi.Identity × β) :=
  dedupInto none (xs.mergeSort idLe) #[]

def findAux {β : Type} (a : Array (ViewApi.Identity × β)) (k : ViewApi.Identity) (lo hi : Nat) : Option β :=
  if lo < hi then
    let mid := (lo + hi) / 2
    match a[mid]? with
    | none => none
    | some (k', v) =>
      if idLt k k' then findAux a k lo mid
      else if idLt k' k then findAux a k (mid + 1) hi
      else some v
  else none
termination_by hi - lo
decreasing_by all_goals omega

def find {β : Type} (a : Array (ViewApi.Identity × β)) (k : ViewApi.Identity) : Option β :=
  findAux a k 0 a.size

theorem lookup_eq_filter {β : Type} (l : List (ViewApi.Identity × β)) (k : ViewApi.Identity) :
    l.lookup k = ((l.filter fun p => k == p.1).head?).map Prod.snd := by
  induction l with
  | nil => rfl
  | cons hd rest ih =>
    obtain ⟨k', v⟩ := hd
    simp only [List.lookup_cons, List.filter_cons]
    cases h : k == k' <;> simp [ih]

theorem filter_mergeSort {β : Type} (l : List (ViewApi.Identity × β)) (k : ViewApi.Identity) :
    (l.mergeSort idLe).filter (fun p => k == p.1) = l.filter (fun p => k == p.1) := by
  have hpw : (l.filter fun p => k == p.1).Pairwise (fun a b => idLe a b = true) := by
    induction l with
    | nil => simp
    | cons x rest ih =>
      rw [List.filter_cons]
      split
      · rename_i hx
        refine List.pairwise_cons.mpr ⟨fun y hy => ?_, ih⟩
        have hy := (List.mem_filter.mp hy).2
        simp only [beq_iff_eq] at hx hy
        simp [idLe, ← hx, ← hy]
      · exact ih
  have hsub : List.Sublist (l.filter (fun p => k == p.1)) (l.mergeSort idLe) :=
    List.sublist_mergeSort idLe_trans idLe_total hpw List.filter_sublist
  have hsub2 := hsub.filter (fun p => k == p.1)
  rw [List.filter_filter] at hsub2
  simp only [Bool.and_self] at hsub2
  have hlen := ((List.mergeSort_perm l idLe).filter (fun p => k == p.1)).length_eq
  exact (hsub2.eq_of_length hlen.symm).symm

theorem lookup_mergeSort {β : Type} (l : List (ViewApi.Identity × β)) (k : ViewApi.Identity) :
    (l.mergeSort idLe).lookup k = l.lookup k := by
  rw [lookup_eq_filter, lookup_eq_filter, filter_mergeSort]

theorem lookup_none_of_lt {β : Type} (l : List (ViewApi.Identity × β)) (k : ViewApi.Identity)
    (h : ∀ p ∈ l, idLt k p.1 = true) : l.lookup k = none := by
  rw [List.lookup_eq_none_iff]
  intro p hp
  have hlt := h p hp
  simp only [bne_iff_ne, ne_eq]
  intro e; subst e; exact absurd hlt (by simp [idLt_irrefl])

theorem lookup_dedupGo {β : Type} (s : List (ViewApi.Identity × β)) (p : Option ViewApi.Identity)
    (k : ViewApi.Identity) (sorted : s.Pairwise fun a b => idLe a b = true)
    (lower : ∀ q, p = some q → ∀ x ∈ s, idLe (q, x.2) x = true) :
    (dedupGo p s).lookup k = if p = some k then none else s.lookup k := by
  induction s generalizing p with
  | nil => simp [dedupGo]
  | cons x rest ih =>
    obtain ⟨k', v⟩ := x
    rw [List.pairwise_cons] at sorted
    have restLower : ∀ y ∈ rest, idLe (k', y.2) y = true := fun y hy => by
      have := sorted.1 y hy
      simpa [idLe] using this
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
          have hle := lower k rfl (k', v) (by simp)
          simp only [idLe, Bool.or_eq_true, decide_eq_true_eq] at hle
          have hlt : idLt k k' = true := by
            rcases hle with heq | hlt
            · exact absurd heq hk
            · exact hlt
          exact lookup_none_of_lt rest k (fun y hy => by
            have hry := restLower y hy
            simp only [idLe, Bool.or_eq_true, decide_eq_true_eq] at hry
            rcases hry with heq | hlt2
            · rw [← heq]; exact hlt
            · exact idLt_trans hlt hlt2)
        · rfl

theorem dedupGo_sorted {β : Type} (s : List (ViewApi.Identity × β)) (p : Option ViewApi.Identity)
    (sorted : s.Pairwise fun a b => idLe a b = true)
    (lower : ∀ q, p = some q → ∀ x ∈ s, idLe (q, x.2) x = true) :
    (dedupGo p s).Pairwise (fun a b => idLt a.1 b.1 = true) ∧
      ∀ q, p = some q → ∀ x ∈ dedupGo p s, idLt q x.1 = true := by
  induction s generalizing p with
  | nil => simp [dedupGo]
  | cons x rest ih =>
    rw [List.pairwise_cons] at sorted
    have restLower : ∀ y ∈ rest, idLe (x.1, y.2) y = true := fun y hy => by
      have := sorted.1 y hy
      simpa [idLe] using this
    have ihx := ih (some x.1) sorted.2 (fun q hq y hy => by cases hq; exact restLower y hy)
    simp only [dedupGo]
    by_cases hp : p = some x.1
    · simp only [hp, ite_true]
      exact ⟨ihx.1, fun q hq y hy => ihx.2 q hq y hy⟩
    · simp only [hp, ite_false, List.pairwise_cons, List.mem_cons]
      refine ⟨⟨fun y hy => ihx.2 x.1 rfl y hy, ihx.1⟩, ?_⟩
      intro q hq y hy
      have hle := lower q hq x (by simp)
      have hne : q ≠ x.1 := fun e => hp (by rw [hq, e])
      simp only [idLe, Bool.or_eq_true, decide_eq_true_eq] at hle
      have hlt : idLt q x.1 = true := by
        rcases hle with heq | hlt
        · exact absurd heq hne
        · exact hlt
      rcases hy with rfl | hy
      · exact hlt
      · exact idLt_trans hlt (ihx.2 x.1 rfl y hy)

def Sorted {β : Type} (a : Array (ViewApi.Identity × β)) : Prop :=
  ∀ (i j : Nat) (x y : ViewApi.Identity × β), i < j → a[i]? = some x → a[j]? = some y → idLt x.1 y.1 = true

theorem findAux_sound {β : Type} (a : Array (ViewApi.Identity × β)) (k : ViewApi.Identity)
    (lo hi : Nat) (v : β) (h : findAux a k lo hi = some v) : ∃ i : Nat, a[i]? = some (k, v) := by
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
    simp only [hk, hk', Bool.false_eq_true, ↓reduceIte] at h; exact ih h
  | case4 lo hi hlt mid k' w hmid hk hk' =>
    have hm : a[(lo + hi) / 2]? = some (k', w) := hmid
    rw [findAux] at h; simp only [hlt, ite_true] at h; rw [hm] at h
    simp only [hk, hk', Bool.false_eq_true, ↓reduceIte, Option.some.injEq] at h
    subst h
    have hk1 : idLt k k' = false := by simpa using hk
    have hk2 : idLt k' k = false := by simpa using hk'
    have heq := idLt_eq_of_not_lt hk2 hk1
    subst heq
    exact ⟨mid, hmid⟩
  | case5 lo hi hlt =>
    rw [findAux] at h; simp [hlt] at h

theorem findAux_complete {β : Type} (a : Array (ViewApi.Identity × β)) (k : ViewApi.Identity)
    (lo hi : Nat) (v : β) (sorted : Sorted a) (i : Nat) (hlo : lo ≤ i) (hhi : i < hi) (hsz : hi ≤ a.size)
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
    · subst h; rw [hmid] at hi'; cases hi'; rw [idLt_irrefl] at hk; cases hk
    · have hs := sorted mid i _ _ h hmid hi'
      have htrans := idLt_trans hs hk
      rw [idLt_irrefl] at htrans; cases htrans
  | case3 lo hi hlt mid k' w hmid hk hk' ih =>
    have hm : a[(lo + hi) / 2]? = some (k', w) := hmid
    rw [findAux]; simp only [hlt, ite_true]; rw [hm]; simp only [hk, hk', ite_true]
    apply ih _ hhi hsz
    rcases Nat.lt_trichotomy i mid with h | h | h
    · have hs := sorted i mid _ _ h hi' hmid
      have htrans := idLt_trans hs hk'
      rw [idLt_irrefl] at htrans; cases htrans
    · subst h; rw [hmid] at hi'; cases hi'; rw [idLt_irrefl] at hk'; cases hk'
    · omega
  | case4 lo hi hlt mid k' w hmid hk hk' =>
    have hm : a[(lo + hi) / 2]? = some (k', w) := hmid
    rw [findAux]; simp only [hlt, ite_true]; rw [hm]; simp only [hk, hk']
    have hk1 : idLt k k' = false := by simpa using hk
    have hk2 : idLt k' k = false := by simpa using hk'
    have hkk := idLt_eq_of_not_lt hk2 hk1
    subst hkk
    rcases Nat.lt_trichotomy i mid with h | h | h
    · have hs := sorted i mid _ _ h hi' hmid
      rw [idLt_irrefl] at hs; cases hs
    · subst h; rw [hmid] at hi'; cases hi'; rfl
    · have hs := sorted mid i _ _ h hmid hi'
      rw [idLt_irrefl] at hs; cases hs
  | case5 lo hi hlt => omega

theorem find_eq_lookup {β : Type} (a : Array (ViewApi.Identity × β)) (k : ViewApi.Identity)
    (sorted : Sorted a) : find a k = a.toList.lookup k := by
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
    | some w =>
      exfalso
      obtain ⟨i, hi⟩ := findAux_sound a k 0 a.size w hf
      rw [← Array.getElem?_toList] at hi
      have hmem := List.mem_of_getElem? hi
      have := List.lookup_eq_none_iff.mp hl _ hmem
      simp at this
    | none => rfl

theorem sorted_toArray {β : Type} (l : List (ViewApi.Identity × β))
    (h : l.Pairwise fun a b => idLt a.1 b.1 = true) : Sorted l.toArray := by
  intro i j x y hij hx hy
  rw [List.getElem?_toArray] at hx hy
  rw [List.pairwise_iff_getElem] at h
  obtain ⟨hi, hx⟩ := List.getElem?_eq_some_iff.mp hx
  obtain ⟨hj, hy⟩ := List.getElem?_eq_some_iff.mp hy
  have := h i j hi hj hij
  rw [hx, hy] at this; exact this

theorem dedupInto_toList {β : Type} (p : Option ViewApi.Identity) (s : List (ViewApi.Identity × β))
    (acc : Array (ViewApi.Identity × β)) :
    (dedupInto p s acc).toList = acc.toList ++ dedupGo p s := by
  induction s generalizing p acc with
  | nil => simp [dedupInto, dedupGo]
  | cons x rest ih =>
    simp only [dedupInto, dedupGo]
    split <;> simp [ih]

theorem build_eq {β : Type} (xs : List (ViewApi.Identity × β)) :
    build xs = (dedupGo none (xs.mergeSort idLe)).toArray := by
  apply Array.toList_inj.mp
  simp [build, dedupInto_toList]

theorem build_sorted {β : Type} (xs : List (ViewApi.Identity × β)) : Sorted (build xs) := by
  rw [build_eq]
  exact sorted_toArray _ (dedupGo_sorted _ none (List.pairwise_mergeSort idLe_trans idLe_total xs)
    (by simp)).1

theorem find_build {β : Type} (xs : List (ViewApi.Identity × β)) (k : ViewApi.Identity) :
    find (build xs) k = xs.lookup k := by
  rw [find_eq_lookup _ _ (build_sorted xs), build_eq, List.toList_toArray,
    lookup_dedupGo _ none k (List.pairwise_mergeSort idLe_trans idLe_total xs) (by simp)]
  simp [lookup_mergeSort]

/-- Tail-recursive strict-increase check starting from `prev`. -/
def strictlyIncFrom {α : Type} (prev : ViewApi.Identity) : List (ViewApi.Identity × α) → Bool
  | [] => true
  | x :: rest => if idLt prev x.1 then strictlyIncFrom x.1 rest else false

/-- Tail-recursive `O(M)` strict-monotonicity check across sibling identities. -/
def isStrictlyIncreasing {α : Type} : List (ViewApi.Identity × α) → Bool
  | [] => true
  | x :: rest => strictlyIncFrom x.1 rest

theorem strictlyIncFrom_spec {α : Type} (prev : ViewApi.Identity) (cs : List (ViewApi.Identity × α))
    (h : strictlyIncFrom prev cs = true) :
    (∀ p ∈ cs, idLt prev p.1 = true) ∧ cs.Pairwise (fun a b => idLt a.1 b.1 = true) := by
  induction cs generalizing prev with
  | nil => simp
  | cons x rest ih =>
    unfold strictlyIncFrom at h
    by_cases hlt : idLt prev x.1 = true
    · simp only [hlt, ↓reduceIte] at h
      obtain ⟨hall, hpw⟩ := ih x.1 h
      refine ⟨?_, List.pairwise_cons.mpr ⟨hall, hpw⟩⟩
      intro p hp
      rcases List.mem_cons.mp hp with rfl | hp
      · exact hlt
      · exact idLt_trans hlt (hall p hp)
    · simp [hlt] at h

theorem isStrictlyIncreasing_nodup {α : Type} (cs : List (ViewApi.Identity × α))
    (h : isStrictlyIncreasing cs = true) : (cs.map Prod.fst).Nodup := by
  have hpw : cs.Pairwise (fun a b => idLt a.1 b.1 = true) := by
    cases cs with
    | nil => simp
    | cons x rest =>
      have ⟨hall, hrest⟩ := strictlyIncFrom_spec x.1 rest h
      exact List.pairwise_cons.mpr ⟨hall, hrest⟩
  rw [List.Nodup, List.pairwise_map]
  exact hpw.imp (fun hlt => idLt_ne hlt)

def indexKeysInto {α : Type} : List (ViewApi.Identity × α) → Nat →
    Array (ViewApi.Identity × Nat) → Array (ViewApi.Identity × Nat)
  | [], _, acc => acc
  | (k, _) :: rest, i, acc => indexKeysInto rest (i + 1) (acc.push (k, i))

def indexKeys {α : Type} : List (ViewApi.Identity × α) → Nat → List (ViewApi.Identity × Nat)
  | [], _ => []
  | (k, _) :: rest, i => (k, i) :: indexKeys rest (i + 1)

theorem indexKeysInto_toList {α : Type} (cs : List (ViewApi.Identity × α)) (i : Nat)
    (acc : Array (ViewApi.Identity × Nat)) :
    (indexKeysInto cs i acc).toList = acc.toList ++ indexKeys cs i := by
  induction cs generalizing i acc with
  | nil => simp [indexKeysInto, indexKeys]
  | cons hd rest ih =>
    obtain ⟨k, v⟩ := hd
    simp [indexKeysInto, indexKeys, ih]

def filterFirstInto {α : Type} (ix : Array (ViewApi.Identity × Nat)) :
    List (ViewApi.Identity × α) → Nat → Array (ViewApi.Identity × α) → Array (ViewApi.Identity × α)
  | [], _, acc => acc
  | (k, v) :: rest, i, acc =>
    if find ix k == some i then
      filterFirstInto ix rest (i + 1) (acc.push (k, v))
    else
      filterFirstInto ix rest (i + 1) acc

def filterFirstSpec {α : Type} (pairs : List (ViewApi.Identity × Nat)) :
    List (ViewApi.Identity × α) → Nat → List (ViewApi.Identity × α)
  | [], _ => []
  | (k, v) :: rest, i =>
    if pairs.lookup k == some i then
      (k, v) :: filterFirstSpec pairs rest (i + 1)
    else
      filterFirstSpec pairs rest (i + 1)

theorem filterFirstInto_toList {α : Type} (pairs : List (ViewApi.Identity × Nat))
    (cs : List (ViewApi.Identity × α)) (i : Nat) (acc : Array (ViewApi.Identity × α)) :
    (filterFirstInto (build pairs) cs i acc).toList =
      acc.toList ++ filterFirstSpec pairs cs i := by
  induction cs generalizing i acc with
  | nil => simp [filterFirstInto, filterFirstSpec]
  | cons hd rest ih =>
    obtain ⟨k, v⟩ := hd
    simp only [filterFirstInto, filterFirstSpec, find_build]
    split <;> simp [ih]

private theorem mem_of_lookup_some {β : Type} {l : List (ViewApi.Identity × β)}
    {k : ViewApi.Identity} {v : β} (h : l.lookup k = some v) : (k, v) ∈ l := by
  obtain ⟨l₁, l₂, heq, _⟩ := List.lookup_eq_some_iff.mp h
  rw [heq]; simp

private theorem lookup_append_eq {β : Type} (l₁ l₂ : List (ViewApi.Identity × β)) (k : ViewApi.Identity) :
    (l₁ ++ l₂).lookup k = match l₁.lookup k with | some v => some v | none => l₂.lookup k := by
  induction l₁ with
  | nil => rfl
  | cons hd tl ih =>
    obtain ⟨k', v⟩ := hd
    simp only [List.cons_append, List.lookup_cons]
    cases k == k' <;> simp [ih]

theorem filterFirstSpec_eq_dedupGo {α : Type} (sfx : List (ViewApi.Identity × α))
    (pfx : List (ViewApi.Identity × Nat)) (seen : List ViewApi.Identity) (off : Nat)
    (hseen : ∀ k, seen.contains k = (pfx.lookup k).isSome)
    (hlt : ∀ p ∈ pfx, p.2 < off) :
    filterFirstSpec (pfx ++ indexKeys sfx off) sfx off = dedupKeys.go seen sfx := by
  induction sfx generalizing pfx seen off with
  | nil => rfl
  | cons hd rest ih =>
    obtain ⟨k, v⟩ := hd
    have happ : pfx ++ indexKeys ((k, v) :: rest) off = (pfx ++ [(k, off)]) ++ indexKeys rest (off + 1) := by
      simp [indexKeys]
    have hlt' : ∀ p ∈ pfx ++ [(k, off)], p.2 < off + 1 := by
      intro p hp
      rcases List.mem_append.mp hp with hp | hp
      · have := hlt p hp; omega
      · simp only [List.mem_singleton] at hp; subst hp; omega
    unfold filterFirstSpec dedupKeys.go
    rw [lookup_append_eq pfx (indexKeys ((k, v) :: rest) off) k]
    cases hpk : pfx.lookup k with
    | some j =>
      have hjlt : j < off := hlt (k, j) (mem_of_lookup_some hpk)
      have hne : (some j == some off) = false := by
        simp only [beq_eq_false_iff_ne, ne_eq, Option.some.injEq]; omega
      have hsc : seen.contains k = true := by rw [hseen k, hpk]; rfl
      simp only [hne, ↓reduceIte, hsc]
      rw [happ]
      apply ih (pfx ++ [(k, off)]) seen (off + 1) _ hlt'
      intro k'
      rw [hseen k', lookup_append_eq]
      cases hp2 : pfx.lookup k' with
      | some _ => rfl
      | none =>
        have hkne : (k' == k) = false := by
          simp only [beq_eq_false_iff_ne, ne_eq]
          intro heq; subst heq; rw [hpk] at hp2; cases hp2
        simp [List.lookup, hkne]
    | none =>
      have hl2 : (indexKeys ((k, v) :: rest) off).lookup k = some off := by
        simp [indexKeys]
      have hsc : seen.contains k = false := by rw [hseen k, hpk]; rfl
      simp only [hl2, beq_self_eq_true, ↓reduceIte, hsc, Bool.false_eq_true]
      congr 1
      rw [happ]
      apply ih (pfx ++ [(k, off)]) (k :: seen) (off + 1) _ hlt'
      intro k'
      rw [List.contains_cons, hseen k', lookup_append_eq]
      cases hp2 : pfx.lookup k' with
      | some _ => simp
      | none =>
        simp only [List.lookup_cons, List.lookup_nil]
        cases hkk : k' == k <;> simp

end IdIndex

theorem dedupKeys_go_of_nodup_disjoint {α : Type} (seen : List ViewApi.Identity)
    (cs : List (ViewApi.Identity × α)) (hnd : (cs.map Prod.fst).Nodup)
    (hdisj : ∀ k ∈ cs.map Prod.fst, k ∉ seen) :
    dedupKeys.go seen cs = cs := by
  induction cs generalizing seen with
  | nil => rfl
  | cons hd rest ih =>
    obtain ⟨k, v⟩ := hd
    simp only [List.map_cons, List.nodup_cons] at hnd
    have hk_not_seen : k ∉ seen := hdisj k List.mem_cons_self
    have hsc : seen.contains k = false := by
      cases hc : seen.contains k
      · rfl
      · exact absurd (List.mem_of_elem_eq_true hc) hk_not_seen
    simp only [dedupKeys.go, hsc, Bool.false_eq_true, ↓reduceIte]
    congr 1
    apply ih (k :: seen) hnd.2
    intro k' hk' hmem
    rcases List.mem_cons.mp hmem with rfl | hmem
    · exact hnd.1 hk'
    · exact hdisj k' (List.mem_cons_of_mem _ hk') hmem

/-- `O(M log M)` tail-recursive fallback for out-of-order sibling identities. -/
def dedupKeysFallback (cs : List (ViewApi.Identity × α)) : List (ViewApi.Identity × α) :=
  let pairs := (IdIndex.indexKeysInto cs 0 #[]).toList
  let ix := IdIndex.build pairs
  (IdIndex.filterFirstInto ix cs 0 #[]).toList

/-- Fast sibling-identity deduplicator: `O(M)` with `0` allocations on strictly increasing
    identities, `O(M log M)` tail-recursive binary-search fallback otherwise. -/
def dedupKeysFast (cs : List (ViewApi.Identity × α)) : List (ViewApi.Identity × α) :=
  if IdIndex.isStrictlyIncreasing cs then
    cs
  else
    dedupKeysFallback cs

/-- `dedupKeysFast` produces the exact same list as `dedupKeys` for all inputs. -/
theorem dedupKeysFast_eq_dedupKeys (cs : List (ViewApi.Identity × α)) :
    dedupKeysFast cs = dedupKeys cs := by
  unfold dedupKeysFast
  by_cases hinc : IdIndex.isStrictlyIncreasing cs = true
  · simp only [hinc, ↓reduceIte]
    symm
    exact dedupKeys_go_of_nodup_disjoint [] cs (IdIndex.isStrictlyIncreasing_nodup cs hinc) (by simp)
  · simp only [hinc, dedupKeysFallback, IdIndex.indexKeysInto_toList,
      List.nil_append, IdIndex.filterFirstInto_toList]
    have h := IdIndex.filterFirstSpec_eq_dedupGo cs [] [] 0 (by simp) (by simp)
    simpa [dedupKeys] using h

def checkedChildren (cs : List (ViewApi.Identity × StyledView E F)) : ViewApi.CheckedChildren E F :=
  ⟨(dedupKeysFast cs).map (fun p => (.keyed p.1, p.2)), by
    have h : ((dedupKeysFast cs).map Prod.fst).Nodup := by
      rw [dedupKeysFast_eq_dedupKeys]; exact dedupKeys_nodup cs
    simpa [List.Nodup, List.pairwise_map, Function.comp_def] using h⟩

theorem checkedChildren_trees (cs : List (ViewApi.Identity × StyledView E F)) :
    (checkedChildren cs).trees = (dedupKeys cs).map (fun p => (ViewApi.ChildAddress.keyed p.1, p.2.tree)) := by
  simp [checkedChildren, ViewApi.CheckedChildren.trees, dedupKeysFast_eq_dedupKeys, List.map_map, Function.comp_def]


end LakeportStyle
