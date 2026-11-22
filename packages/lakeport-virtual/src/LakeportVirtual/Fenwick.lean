/-!
# `LakeportVirtual.Fenwick` — $O(\log N)$ Prefix-Sum & Lower-Bound Height Index

Provides a pure, functional Fenwick tree (Binary Indexed Tree) over `Array Nat` for
variable-height virtualized lists:
* `FenwickTree.ofHeights`: $O(N)$ construction from measured/estimated item heights
* `FenwickTree.update`: $O(\log N)$ point update when an item's measured height changes
* `FenwickTree.prefixSum`: $O(\log N)$ cumulative offset of item `k` ($\sum_{i < k} h_i$)
* `FenwickTree.indexAtOffset`: $O(\log N)$ binary-lifted lower bound finding the first item
  whose bottom edge exceeds `scrollOffset`
* `FenwickTree.prepend`: rebuilds index with prepended items and returns exact `deltaHeight`
  for chat-feed scroll-position anchoring

Also includes pure reference specifications (`specPrefixSum`, `specTotal`) and kernel-checked
invariants (`size_eq`, `prefixSum_zero`, `rangeSum_conservation`, `prepend_delta`).
-/
namespace LakeportVirtual

/-- Pure Fenwick tree (1-indexed internal `tree` of length `n + 1`, plus canonical `heights`). -/
structure FenwickTree where
  heights : Array Nat
  tree    : Array Nat
  deriving Repr, DecidableEq, Inhabited

namespace FenwickTree

/-- Well-founded helper for lowest set bit of a positive `Nat`. -/
def lowbitGo (x bit : Nat) : Nat :=
  if hx : x = 0 then 0
  else if x % 2 = 1 then bit
  else lowbitGo (x / 2) (bit * 2)
termination_by x

/-- Lowest set bit of a positive `Nat`: `lowbit k = 2^{v_2(k)}` (and `0` when `k = 0`). -/
def lowbit (k : Nat) : Nat :=
  if k == 0 then 0 else lowbitGo k 1

/-- Empty Fenwick tree. -/
def empty : FenwickTree :=
  { heights := #[], tree := #[0] }

/-- Number of indexed items. -/
def size (ft : FenwickTree) : Nat :=
  ft.heights.size

private def ofHeightsGo (hs : Array Nat) (n : Nat) (i : Nat) (bit : Array Nat) : Nat → Array Nat
  | 0 => bit
  | fuel + 1 =>
    if i ≥ n then bit
    else
      let idx := i + 1
      let v := bit.getD idx 0 + hs.getD i 0
      let bit1 := bit.setIfInBounds idx v
      let parent := idx + lowbit idx
      let bit2 := if parent ≤ n then bit1.setIfInBounds parent (bit1.getD parent 0 + v) else bit1
      ofHeightsGo hs n (i + 1) bit2 fuel

/-- Build a Fenwick tree in $O(N)$ time from an array of item heights. -/
def ofHeights (hs : Array Nat) : FenwickTree :=
  let n := hs.size
  let bit := ofHeightsGo hs n 0 (Array.replicate (n + 1) 0) n
  { heights := hs, tree := bit }

/-- Build a uniform Fenwick tree of `n` items each of height `h`. -/
def ofUniform (n h : Nat) : FenwickTree :=
  ofHeights (Array.replicate n h)

/-! ### Arithmetic Properties of `lowbit` -/

private theorem lowbitGo_scale (x bit : Nat) :
    lowbitGo x bit = bit * lowbitGo x 1 := by
  induction x using Nat.strongRecOn generalizing bit with
  | ind x ih =>
    unfold lowbitGo
    by_cases hx : x = 0
    · simp [hx]
    · simp only [hx, ↓reduceDIte]
      by_cases hodd : x % 2 = 1
      · simp [hodd]
      · simp only [hodd, ↓reduceIte]
        have hlt : x / 2 < x := Nat.div_lt_self (Nat.pos_of_ne_zero hx) (by omega)
        rw [ih (x / 2) hlt (bit * 2), ih (x / 2) hlt (1 * 2)]
        simp [Nat.mul_assoc]

theorem lowbit_zero : lowbit 0 = 0 := rfl

theorem lowbit_odd {k : Nat} (hodd : k % 2 = 1) : lowbit k = 1 := by
  have hne : k ≠ 0 := by omega
  have hbeq : (k == 0) = false := by simp [hne]
  unfold lowbit
  rw [hbeq]
  simp only [Bool.false_eq_true, ↓reduceIte]
  unfold lowbitGo
  simp [hne, hodd]

theorem lowbit_even {k : Nat} (hk : 0 < k) (heven : k % 2 = 0) :
    lowbit k = 2 * lowbit (k / 2) := by
  have hne : k ≠ 0 := by omega
  have hne2 : k / 2 ≠ 0 := by omega
  have hbeq : (k == 0) = false := by simp [hne]
  have hbeq2 : (k / 2 == 0) = false := by simp [hne2]
  unfold lowbit
  rw [hbeq, hbeq2]
  simp only [Bool.false_eq_true, ↓reduceIte]
  conv => lhs; unfold lowbitGo
  have hnotodd : ¬ (k % 2 = 1) := by omega
  simp only [hne, ↓reduceDIte, hnotodd, ↓reduceIte, Nat.one_mul]
  rw [lowbitGo_scale (k / 2) 2]

theorem lowbit_pos_of_pos {k : Nat} (hk : 0 < k) : 0 < lowbit k := by
  induction k using Nat.strongRecOn with
  | ind k ih =>
    by_cases hodd : k % 2 = 1
    · rw [lowbit_odd hodd]; omega
    · have heven : k % 2 = 0 := by omega
      rw [lowbit_even hk heven]
      have hpos : 0 < k / 2 := by omega
      have hlt : k / 2 < k := Nat.div_lt_self hk (by omega)
      have := ih (k / 2) hlt hpos
      omega

theorem lowbit_le {k : Nat} : lowbit k ≤ k := by
  induction k using Nat.strongRecOn with
  | ind k ih =>
    by_cases hk : k = 0
    · subst hk; simp [lowbit_zero]
    · have hpos : 0 < k := Nat.pos_of_ne_zero hk
      by_cases hodd : k % 2 = 1
      · rw [lowbit_odd hodd]; omega
      · have heven : k % 2 = 0 := by omega
        rw [lowbit_even hpos heven]
        have hlt : k / 2 < k := Nat.div_lt_self hpos (by omega)
        have := ih (k / 2) hlt
        omega

theorem lowbit_dvd (k : Nat) : lowbit k ∣ k := by
  induction k using Nat.strongRecOn with
  | ind k ih =>
    by_cases hk : k = 0
    · subst hk; exact ⟨0, rfl⟩
    · have hpos : 0 < k := Nat.pos_of_ne_zero hk
      by_cases hodd : k % 2 = 1
      · rw [lowbit_odd hodd]; exact Nat.one_dvd k
      · have heven : k % 2 = 0 := by omega
        rw [lowbit_even hpos heven]
        have hlt : k / 2 < k := Nat.div_lt_self hpos (by omega)
        obtain ⟨q, hq⟩ := ih (k / 2) hlt
        have h2 : k = 2 * (k / 2) := by omega
        exact ⟨q, by
          calc k = 2 * (k / 2) := h2
            _ = 2 * (lowbit (k / 2) * q) := congrArg (2 * ·) hq
            _ = 2 * lowbit (k / 2) * q := (Nat.mul_assoc _ _ _).symm⟩

theorem lowbit_is_pow2 {k : Nat} (hk : 0 < k) : ∃ e : Nat, lowbit k = 2 ^ e := by
  induction k using Nat.strongRecOn with
  | ind k ih =>
    by_cases hodd : k % 2 = 1
    · exact ⟨0, by rw [lowbit_odd hodd]⟩
    · have heven : k % 2 = 0 := by omega
      rw [lowbit_even hk heven]
      have hpos : 0 < k / 2 := by omega
      have hlt : k / 2 < k := Nat.div_lt_self hk (by omega)
      obtain ⟨e, he⟩ := ih (k / 2) hlt hpos
      exact ⟨e + 1, by rw [he, Nat.pow_succ, Nat.mul_comm]⟩

theorem lowbit_mul_two {k : Nat} (hk : 0 < k) : lowbit (2 * k) = 2 * lowbit k := by
  rw [lowbit_even (by omega) (by omega)]
  simp

theorem lowbit_pow2_mul_odd (e q : Nat) : lowbit (2 ^ e * (2 * q + 1)) = 2 ^ e := by
  induction e with
  | zero =>
    simp only [Nat.pow_zero, Nat.one_mul]
    exact lowbit_odd (by omega)
  | succ e ih =>
    have heq : 2 ^ (e + 1) * (2 * q + 1) = 2 * (2 ^ e * (2 * q + 1)) := by
      rw [Nat.pow_succ]; ac_rfl
    have hpos : 0 < 2 ^ e * (2 * q + 1) := Nat.mul_pos (Nat.pow_pos (by omega)) (by omega)
    rw [heq, lowbit_mul_two hpos, ih, Nat.pow_succ, Nat.mul_comm]

theorem lowbit_pow2 (e : Nat) : lowbit (2 ^ e) = 2 ^ e := by
  simpa using lowbit_pow2_mul_odd e 0

theorem lowbit_div_odd {k : Nat} (hk : 0 < k) : (k / lowbit k) % 2 = 1 := by
  induction k using Nat.strongRecOn with
  | ind k ih =>
    by_cases hodd : k % 2 = 1
    · rw [lowbit_odd hodd]; simpa using hodd
    · have heven : k % 2 = 0 := by omega
      rw [lowbit_even hk heven]
      have hpos : 0 < k / 2 := by omega
      have hlt : k / 2 < k := Nat.div_lt_self hk (by omega)
      have hdiv : k / (2 * lowbit (k / 2)) = (k / 2) / lowbit (k / 2) := by
        rw [Nat.div_div_eq_div_mul]
      rw [hdiv]
      exact ih (k / 2) hlt hpos

theorem exists_odd_factor {k : Nat} (hk : 0 < k) :
    ∃ q : Nat, k = lowbit k * (2 * q + 1) := by
  have hdvd := lowbit_dvd k
  have hodd := lowbit_div_odd hk
  refine ⟨(k / lowbit k) / 2, ?_⟩
  have h1 : k = lowbit k * (k / lowbit k) := (Nat.mul_div_cancel' hdvd).symm
  have h2 : k / lowbit k = 2 * ((k / lowbit k) / 2) + 1 := by omega
  rw [← h2]; exact h1

theorem lowbit_add_pow2 {pos e : Nat} (hdvd : 2 * 2 ^ e ∣ pos) :
    lowbit (pos + 2 ^ e) = 2 ^ e := by
  obtain ⟨q, rfl⟩ := hdvd
  have hrew : 2 * 2 ^ e * q + 2 ^ e = 2 ^ e * (2 * q + 1) := by
    have : 2 * 2 ^ e * q = 2 ^ e * (2 * q) := by ac_rfl
    rw [this, Nat.mul_add, Nat.mul_one]
  rw [hrew]
  exact lowbit_pow2_mul_odd e q

theorem lowbit_sub_pow2 {j e r : Nat} (hpos : 0 < j) (hlb : lowbit j = 2 ^ e) (hr : r < e) :
    lowbit (j - 2 ^ r) = 2 ^ r := by
  obtain ⟨q, hq⟩ := exists_odd_factor hpos
  rw [hlb] at hq
  have hdvd : 2 ^ (r + 1) ∣ 2 ^ e := Nat.pow_dvd_pow 2 hr
  obtain ⟨m, hm⟩ := hdvd
  have hm_pos : 0 < m := by
    cases m with
    | zero =>
      have : 0 < 2 ^ e := Nat.pow_pos (by omega)
      omega
    | succ _ => omega
  have hrew : j - 2 ^ r = 2 ^ r * (2 * (m * (2 * q + 1) - 1) + 1) := by
    have hp : 2 ^ (r + 1) = 2 ^ r * 2 := by rw [Nat.pow_succ]
    have hmul : j = 2 ^ r * (2 * (m * (2 * q + 1))) := by
      rw [hq, hm, hp]; ac_rfl
    have hge1 : 1 ≤ m * (2 * q + 1) := Nat.mul_pos hm_pos (by omega)
    have hsub : 2 * (m * (2 * q + 1)) - 1 = 2 * (m * (2 * q + 1) - 1) + 1 := by omega
    have hdist : 2 ^ r * (2 * (m * (2 * q + 1))) - 2 ^ r = 2 ^ r * (2 * (m * (2 * q + 1)) - 1) := by
      rw [Nat.mul_sub_left_distrib, Nat.mul_one]
    rw [hmul, hdist, hsub]
  rw [hrew]
  exact lowbit_pow2_mul_odd r (m * (2 * q + 1) - 1)

private def prefixSumGo (tree : Array Nat) (idx acc : Nat) : Nat :=
  if h : idx = 0 then acc
  else
    let lb := lowbit idx
    have hlt : idx - lb < idx := by
      have hpos : 0 < lb := lowbit_pos_of_pos (Nat.pos_of_ne_zero h)
      omega
    prefixSumGo tree (idx - lb) (acc + tree.getD idx 0)
termination_by idx

/-- $O(\log N)$ prefix sum of the first `count` items: $\sum_{i=0}^{\min(\text{count}, N)-1} h_i$. -/
def prefixSum (ft : FenwickTree) (count : Nat) : Nat :=
  prefixSumGo ft.tree (min count ft.heights.size) 0

/-- Top pixel offset of item `idx` (equal to `prefixSum idx`). -/
def offsetOf (ft : FenwickTree) (idx : Nat) : Nat :=
  ft.prefixSum idx

/-- Total height of all items in $O(\log N)$. -/
def totalHeight (ft : FenwickTree) : Nat :=
  ft.prefixSum ft.heights.size

/-- Height of a single item (`0` if out of bounds). -/
def itemHeight (ft : FenwickTree) (idx : Nat) : Nat :=
  ft.heights.getD idx 0

private def updateAddGo (bit : Array Nat) (n i delta : Nat) : Array Nat :=
  if h : i = 0 ∨ i > n then bit
  else
    let bit' := bit.setIfInBounds i (bit.getD i 0 + delta)
    let lb := lowbit i
    have hlt : n + 1 - (i + lb) < n + 1 - i := by
      have hpos : 0 < lb := lowbit_pos_of_pos (by omega)
      omega
    updateAddGo bit' n (i + lb) delta
termination_by n + 1 - i

private def updateSubGo (bit : Array Nat) (n i delta : Nat) : Array Nat :=
  if h : i = 0 ∨ i > n then bit
  else
    let bit' := bit.setIfInBounds i (bit.getD i 0 - delta)
    let lb := lowbit i
    have hlt : n + 1 - (i + lb) < n + 1 - i := by
      have hpos : 0 < lb := lowbit_pos_of_pos (by omega)
      omega
    updateSubGo bit' n (i + lb) delta
termination_by n + 1 - i

/-- $O(\log N)$ point update of item `idx` to `newHeight`. Out-of-bounds indices are ignored. -/
def update (ft : FenwickTree) (idx : Nat) (newHeight : Nat) : FenwickTree :=
  let n := ft.heights.size
  if idx ≥ n then ft
  else
    let oldH := ft.heights.getD idx 0
    if oldH == newHeight then ft
    else
      let hs := ft.heights.setIfInBounds idx newHeight
      let bit :=
        if newHeight ≥ oldH then updateAddGo ft.tree n (idx + 1) (newHeight - oldH)
        else updateSubGo ft.tree n (idx + 1) (oldH - newHeight)
      { heights := hs, tree := bit }

private def highestPow2Go (n p : Nat) : Nat :=
  if h : p = 0 ∨ p * 2 > n then p
  else
    have hlt : n - p * 2 < n - p := by omega
    highestPow2Go n (p * 2)
termination_by n - p

/-- Largest power of two $\le n$ (or `0` when `n = 0`). -/
def highestPow2 (n : Nat) : Nat :=
  if n == 0 then 0 else highestPow2Go n 1

private def indexAtOffsetGo (tree : Array Nat) (n scrollOffset pos acc step : Nat) : Nat :=
  if h : step = 0 then min pos n
  else
    have hlt : step / 2 < step := Nat.div_lt_self (Nat.pos_of_ne_zero h) (by omega)
    let next := pos + step
    if next ≤ n then
      let cand := acc + tree.getD next 0
      if cand ≤ scrollOffset then
        indexAtOffsetGo tree n scrollOffset next cand (step / 2)
      else
        indexAtOffsetGo tree n scrollOffset pos acc (step / 2)
    else
      indexAtOffsetGo tree n scrollOffset pos acc (step / 2)
termination_by step

/-- $O(\log N)$ binary-lifted lower bound: returns the smallest `idx ∈ [0, size]` such that
    `prefixSum (idx + 1) > scrollOffset` (or `size` if `scrollOffset ≥ totalHeight`). -/
def indexAtOffset (ft : FenwickTree) (scrollOffset : Nat) : Nat :=
  let n := ft.heights.size
  if n == 0 then 0
  else indexAtOffsetGo ft.tree n scrollOffset 0 0 (highestPow2 n)

/-- Sum of heights in `[lo, hi)` computed safely from prefix sums. -/
def rangeSum (ft : FenwickTree) (lo hi : Nat) : Nat :=
  let hi' := min hi ft.heights.size
  let lo' := min lo hi'
  ft.prefixSum hi' - ft.prefixSum lo'

/-- Prepend `prependedHeights` to the front of the list (e.g., loading older chat messages).
    Returns `(updatedTree, prependedTotalPx)` so callers can anchor `scrollOffset += prependedTotalPx`. -/
def prepend (ft : FenwickTree) (prependedHeights : Array Nat) : FenwickTree × Nat :=
  let delta := prependedHeights.foldl (· + ·) 0
  let combined := prependedHeights ++ ft.heights
  (ofHeights combined, delta)

/-- Append `appendedHeights` to the end of the list (e.g., `onEndReached` pagination). -/
def append (ft : FenwickTree) (appendedHeights : Array Nat) : FenwickTree :=
  ofHeights (ft.heights ++ appendedHeights)

/-! ## Reference Specification & Equivalence Proofs -/

/-- Pure linear reference prefix sum over a list of heights. -/
def specPrefixSum (hs : List Nat) (k : Nat) : Nat :=
  (hs.take k).foldl (· + ·) 0

/-- Pure linear reference total height. -/
def specTotal (hs : List Nat) : Nat :=
  hs.foldl (· + ·) 0

/-- Pure linear reference range sum over `[lo, hi)`. -/
def specRangeSum (hs : List Nat) (lo hi : Nat) : Nat :=
  ((hs.drop lo).take (hi - lo)).foldl (· + ·) 0

theorem specPrefixSum_zero (hs : List Nat) : specPrefixSum hs 0 = 0 := rfl

private theorem foldl_add_shift (l : List Nat) (init : Nat) :
    l.foldl (· + ·) init = init + l.foldl (· + ·) 0 := by
  induction l generalizing init with
  | nil => simp
  | cons a t ih =>
    simp only [List.foldl_cons, Nat.zero_add]
    rw [ih (init + a), ih a]
    omega

theorem specPrefixSum_le_total (hs : List Nat) (k : Nat) :
    specPrefixSum hs k ≤ specTotal hs := by
  unfold specPrefixSum specTotal
  have h1 : hs.foldl (· + ·) 0 = (hs.take k ++ hs.drop k).foldl (· + ·) 0 := by
    rw [List.take_append_drop]
  rw [h1, List.foldl_append, foldl_add_shift (hs.drop k)]
  omega

theorem specPrefixSum_add_range (hs : List Nat) {a b : Nat} (hab : a ≤ b) :
    specPrefixSum hs a + specRangeSum hs a b = specPrefixSum hs b := by
  unfold specPrefixSum specRangeSum
  have htake : hs.take b = hs.take a ++ (hs.drop a).take (b - a) := by
    rw [← List.take_append_drop a (hs.take b)]
    congr 1
    · rw [List.take_take, Nat.min_eq_left hab]
    · rw [List.drop_take]
  rw [htake, List.foldl_append, foldl_add_shift ((hs.drop a).take (b - a)) (List.foldl (· + ·) 0 (hs.take a))]

theorem specRangeSum_add_range (hs : List Nat) {a b c : Nat} (hab : a ≤ b) (hbc : b ≤ c) :
    specRangeSum hs a b + specRangeSum hs b c = specRangeSum hs a c := by
  have h1 := specPrefixSum_add_range hs hab
  have h2 := specPrefixSum_add_range hs hbc
  have h3 := specPrefixSum_add_range hs (Nat.le_trans hab hbc)
  omega

theorem specRangeSum_self (hs : List Nat) (a : Nat) :
    specRangeSum hs a a = 0 := by
  simp [specRangeSum]

theorem specRangeSum_singleton (hs : Array Nat) {i : Nat} (hi : i < hs.size) :
    specRangeSum hs.toList i (i + 1) = hs.getD i 0 := by
  unfold specRangeSum
  have h1 : i + 1 - i = 1 := by omega
  rw [h1]
  have hlen : i < hs.toList.length := by simpa using hi
  have htake : (hs.toList.drop i).take 1 = [hs.toList[i]'hlen] := by
    rw [List.drop_eq_getElem_cons hlen]
    simp
  rw [htake]
  simp only [List.foldl_cons, List.foldl_nil, Nat.zero_add]
  simp [Array.getD, hi]

theorem specPrefixSum_min_length (hs : List Nat) (k : Nat) :
    specPrefixSum hs (min k hs.length) = specPrefixSum hs k := by
  unfold specPrefixSum
  by_cases h : k ≤ hs.length
  · rw [Nat.min_eq_left h]
  · rw [Nat.min_eq_right (by omega), List.take_of_length_le (Nat.le_refl _),
        List.take_of_length_le (by omega)]

theorem specPrefixSum_mono (hs : List Nat) {a b : Nat} (hab : a ≤ b) :
    specPrefixSum hs a ≤ specPrefixSum hs b := by
  have h := specPrefixSum_add_range hs hab
  omega

theorem specPrefixSum_prepend (pre post : List Nat) (k : Nat) :
    specPrefixSum (pre ++ post) (pre.length + k) = specTotal pre + specPrefixSum post k := by
  unfold specPrefixSum specTotal
  rw [List.take_append, List.take_of_length_le (Nat.le_add_right pre.length k),
      Nat.add_sub_cancel_left, List.foldl_append, foldl_add_shift]

theorem prepend_delta_eq_spec (ft : FenwickTree) (pre : Array Nat) :
    (ft.prepend pre).2 = specTotal pre.toList := by
  unfold prepend specTotal
  rw [← Array.foldl_toList]

theorem spacer_conservation_of_mono {top mid total : Nat}
    (h1 : top ≤ mid) (h2 : mid ≤ total) :
    top + (mid - top) + (total - mid) = total := by
  omega

/-! ### Fenwick Tree Representation Invariant & `prefixSum` Equivalence -/

/-- Canonical Fenwick representation invariant: `tree[idx]` stores the exact range sum
    over `[idx - lowbit idx, idx)` for every 1-indexed position `1 ≤ idx ≤ heights.size`. -/
def FenwickValid (ft : FenwickTree) : Prop :=
  ft.tree.size = ft.heights.size + 1 ∧
  ∀ idx : Nat, 1 ≤ idx → idx ≤ ft.heights.size →
    ft.tree.getD idx 0 = specRangeSum ft.heights.toList (idx - lowbit idx) idx

theorem empty_valid : FenwickValid empty := by
  refine ⟨rfl, ?_⟩
  intro idx h1 h2
  simp [empty] at h2
  omega

private theorem prefixSumGo_eq_spec (ft : FenwickTree) (hval : FenwickValid ft)
    (idx acc : Nat) (hle : idx ≤ ft.heights.size) :
    prefixSumGo ft.tree idx acc = acc + specPrefixSum ft.heights.toList idx := by
  induction idx using Nat.strongRecOn generalizing acc with
  | ind idx ih =>
    unfold prefixSumGo
    by_cases h0 : idx = 0
    · simp [h0, specPrefixSum_zero]
    · simp only [h0, ↓reduceDIte]
      have hpos : 0 < idx := Nat.pos_of_ne_zero h0
      have hlb_pos : 0 < lowbit idx := lowbit_pos_of_pos hpos
      have hlb_le : lowbit idx ≤ idx := lowbit_le
      have hlt : idx - lowbit idx < idx := by omega
      have hle' : idx - lowbit idx ≤ ft.heights.size := by omega
      rw [ih (idx - lowbit idx) hlt (acc + ft.tree.getD idx 0) hle']
      have hcell := hval.2 idx (by omega) hle
      rw [hcell]
      have hsplit := specPrefixSum_add_range ft.heights.toList (a := idx - lowbit idx) (b := idx) (by omega)
      omega

/-- Core equivalence theorem: for any valid Fenwick tree, `O(log N)` `prefixSum`
    equals the linear reference specification `specPrefixSum`. -/
theorem prefixSum_eq_spec (ft : FenwickTree) (hval : FenwickValid ft) (count : Nat) :
    ft.prefixSum count = specPrefixSum ft.heights.toList count := by
  unfold prefixSum
  rw [prefixSumGo_eq_spec ft hval (min count ft.heights.size) 0 (Nat.min_le_right _ _)]
  simp only [Nat.zero_add]
  have hlen : ft.heights.size = ft.heights.toList.length := rfl
  rw [hlen, specPrefixSum_min_length]

theorem totalHeight_eq_spec (ft : FenwickTree) (hval : FenwickValid ft) :
    ft.totalHeight = specTotal ft.heights.toList := by
  unfold totalHeight
  rw [prefixSum_eq_spec ft hval ft.heights.size]
  unfold specPrefixSum specTotal
  have hlen : ft.heights.size = ft.heights.toList.length := rfl
  rw [hlen, List.take_of_length_le (Nat.le_refl _)]

/-! ### `ofHeights` Validity Proof -/

private theorem getD_setIfInBounds {α : Type} (arr : Array α) (i j : Nat) (v d : α)
    (hi : i < arr.size) :
    (arr.setIfInBounds i v).getD j d = if j = i then v else arr.getD j d := by
  have hsz : (arr.setIfInBounds i v).size = arr.size := by simp
  by_cases hji : j = i
  · subst hji
    simp [Array.getD, hi, Array.setIfInBounds]
  · simp only [hji, ↓reduceIte]
    by_cases hj : j < arr.size
    · simp [Array.getD, hj, Array.setIfInBounds, hi, Ne.symm hji]
    · simp [Array.getD, hj, hsz]

private theorem two_pow_dvd_lowbit_iff {j e : Nat} (hpos : 0 < j) (hlb : lowbit j = 2 ^ e) (d : Nat) :
    2 ^ d ∣ j ↔ d ≤ e := by
  constructor
  · intro hdvd
    by_cases hle : d ≤ e
    · exact hle
    · exfalso
      have hlt : e < d := by omega
      obtain ⟨q, hq⟩ := exists_odd_factor hpos
      rw [hlb] at hq
      have hpow : 2 ^ (e + 1) ∣ 2 ^ d := Nat.pow_dvd_pow 2 hlt
      have hdvd1 : 2 ^ (e + 1) ∣ j := Nat.dvd_trans hpow hdvd
      rw [hq, Nat.pow_succ] at hdvd1
      obtain ⟨m, hm⟩ := hdvd1
      have hpos_e : 0 < 2 ^ e := Nat.pow_pos (by omega)
      have hmul : 2 ^ e * (2 * q + 1) = 2 ^ e * (2 * m) := by rw [hm]; ac_rfl
      have hcancel := Nat.eq_of_mul_eq_mul_left hpos_e hmul
      omega
  · intro hle
    exact Nat.dvd_trans (Nat.pow_dvd_pow 2 hle) (hlb ▸ lowbit_dvd j)

private theorem child_iff_sub_pow2 {j e c : Nat} (hj : 0 < j) (hlb : lowbit j = 2 ^ e)
    (hc_pos : 0 < c) (hc_lt : c < j) :
    c + lowbit c = j ↔ ∃ r, r < e ∧ c = j - 2 ^ r := by
  constructor
  · intro hsum
    obtain ⟨r, hr_eq⟩ := lowbit_is_pow2 hc_pos
    obtain ⟨q, hq⟩ := exists_odd_factor hc_pos
    rw [hr_eq] at hq hsum
    have hj_eq : j = 2 ^ (r + 1) * (q + 1) := by
      rw [← hsum, hq, Nat.pow_succ]
      have h1 : 2 ^ r * (2 * q + 1) + 2 ^ r = 2 ^ r * 2 * (q + 1) := by
        simp only [Nat.mul_add, Nat.mul_one, Nat.mul_assoc]
        omega
      exact h1
    have hdvd : 2 ^ (r + 1) ∣ j := ⟨q + 1, hj_eq⟩
    have hle : r + 1 ≤ e := (two_pow_dvd_lowbit_iff hj hlb (r + 1)).mp hdvd
    refine ⟨r, by omega, by omega⟩
  · rintro ⟨r, hr, rfl⟩
    have hlb_c : lowbit (j - 2 ^ r) = 2 ^ r := lowbit_sub_pow2 hj hlb hr
    have hle_pow : 2 ^ r ≤ 2 ^ e := Nat.pow_le_pow_right (by omega) (by omega)
    have hle_j : lowbit j ≤ j := lowbit_le
    rw [hlb] at hle_j
    rw [hlb_c]
    omega

/-- Sum of range sums contributed to node `j` by all Fenwick children `c ∈ [1, k]` with `c < j` and `c + lowbit c = j`. -/
private def childrenSum (hs : List Nat) (j : Nat) : Nat → Nat
  | 0 => 0
  | k + 1 =>
    childrenSum hs j k +
    if k + 1 < j ∧ k + 1 + lowbit (k + 1) = j then
      specRangeSum hs (k + 1 - lowbit (k + 1)) (k + 1)
    else 0

private theorem childrenSum_eq_range_aux (hs : List Nat) {j e : Nat} (hj : 0 < j)
    (hlb : lowbit j = 2 ^ e) :
    ∀ r ≤ e, childrenSum hs j (j - 2 ^ r) = specRangeSum hs (j - 2 ^ e) (j - 2 ^ r) := by
  have hle_j : 2 ^ e ≤ j := hlb ▸ lowbit_le
  have hgo : ∀ d ≤ e, childrenSum hs j (j - 2 ^ (e - d)) = specRangeSum hs (j - 2 ^ e) (j - 2 ^ (e - d)) := by
    intro d
    induction d with
    | zero =>
      intro _
      simp only [Nat.sub_zero, specRangeSum_self]
      suffices ∀ k ≤ j - 2 ^ e, childrenSum hs j k = 0 from this _ (Nat.le_refl _)
      intro k
      induction k with
      | zero => intro _; rfl
      | succ k ih =>
        intro hk
        unfold childrenSum
        rw [ih (by omega)]
        have hnot : ¬ (k + 1 < j ∧ k + 1 + lowbit (k + 1) = j) := by
          intro ⟨hlt, hsum⟩
          obtain ⟨r, hr, hceq⟩ := (child_iff_sub_pow2 hj hlb (by omega) hlt).mp hsum
          have hpow_lt : 2 ^ r < 2 ^ e := Nat.pow_lt_pow_right (by omega) hr
          omega
        simp [hnot]
    | succ d ih =>
      intro hd
      have hr : e - (d + 1) < e := by omega
      have hsucc : e - d = e - (d + 1) + 1 := by omega
      have hprev_eq := ih (by omega)
      have hno_between : ∀ k, j - 2 ^ (e - d) ≤ k → k < j - 2 ^ (e - (d + 1)) →
          childrenSum hs j k = childrenSum hs j (j - 2 ^ (e - d)) := by
        intro k hlo hhi
        induction k with
        | zero =>
          have : j - 2 ^ (e - d) = 0 := by omega
          rw [this]
        | succ k ihk =>
          by_cases hbase : k + 1 = j - 2 ^ (e - d)
          · rw [hbase]
          · conv => lhs; unfold childrenSum
            rw [ihk (by omega) (by omega)]
            have hnot : ¬ (k + 1 < j ∧ k + 1 + lowbit (k + 1) = j) := by
              intro ⟨hlt, hsum⟩
              obtain ⟨r', hr', hceq⟩ := (child_iff_sub_pow2 hj hlb (by omega) hlt).mp hsum
              have hpow_le : 2 ^ (e - (d + 1)) < 2 ^ r' := by
                have h1 : j - 2 ^ r' < j - 2 ^ (e - (d + 1)) := by omega
                have h2 : 2 ^ r' ≤ j := Nat.le_trans (Nat.pow_le_pow_right (by omega) (by omega)) hle_j
                omega
              have hpow_lt : 2 ^ r' < 2 ^ (e - d) := by
                have h1 : j - 2 ^ (e - d) < j - 2 ^ r' := by omega
                have h2 : 2 ^ (e - d) ≤ j := Nat.le_trans (Nat.pow_le_pow_right (by omega) (by omega)) hle_j
                omega
              have hr1 : e - (d + 1) < r' := by
                by_cases h : e - (d + 1) < r'
                · exact h
                · have : 2 ^ r' ≤ 2 ^ (e - (d + 1)) := Nat.pow_le_pow_right (by omega) (by omega)
                  omega
              have hr2 : r' < e - d := by
                by_cases h : r' < e - d
                · exact h
                · have : 2 ^ (e - d) ≤ 2 ^ r' := Nat.pow_le_pow_right (by omega) (by omega)
                  omega
              omega
            simp [hnot]
      have h2r_pos : 0 < 2 ^ (e - (d + 1)) := Nat.pow_pos (by omega)
      have h2r_le : 2 ^ (e - (d + 1)) ≤ 2 ^ e := Nat.pow_le_pow_right (by omega) (by omega)
      have h2ed_le_2e : 2 ^ (e - d) ≤ 2 ^ e := Nat.pow_le_pow_right (by omega) (by omega)
      have h2r1_eq : 2 ^ (e - d) = 2 * 2 ^ (e - (d + 1)) := by rw [hsucc, Nat.pow_succ, Nat.mul_comm]
      have h2r1_le : 2 ^ (e - d) ≤ j := Nat.le_trans h2ed_le_2e hle_j
      have hc_pos : 0 < j - 2 ^ (e - (d + 1)) := by omega
      have hsplit : j - 2 ^ (e - (d + 1)) = (j - 2 ^ (e - (d + 1)) - 1) + 1 := by omega
      have hmid : childrenSum hs j (j - 2 ^ (e - (d + 1)) - 1) = childrenSum hs j (j - 2 ^ (e - d)) :=
        hno_between (j - 2 ^ (e - (d + 1)) - 1) (by omega) (by omega)
      have hlb_c : lowbit (j - 2 ^ (e - (d + 1))) = 2 ^ (e - (d + 1)) := lowbit_sub_pow2 hj hlb hr
      have hcond : j - 2 ^ (e - (d + 1)) < j ∧ (j - 2 ^ (e - (d + 1))) + lowbit (j - 2 ^ (e - (d + 1))) = j := by
        rw [hlb_c]; omega
      have hsub_eq : j - 2 ^ (e - (d + 1)) - 2 ^ (e - (d + 1)) = j - 2 ^ (e - d) := by omega
      have hstep : childrenSum hs j (j - 2 ^ (e - (d + 1))) =
          childrenSum hs j (j - 2 ^ (e - (d + 1)) - 1) +
            specRangeSum hs (j - 2 ^ (e - (d + 1)) - lowbit (j - 2 ^ (e - (d + 1)))) (j - 2 ^ (e - (d + 1))) := by
        conv => lhs; rw [hsplit]; unfold childrenSum
        rw [← hsplit]
        simp only [hcond, and_self, ↓reduceIte]
      rw [hstep, hmid, hprev_eq, hlb_c, hsub_eq]
      exact specRangeSum_add_range hs (a := j - 2 ^ e) (b := j - 2 ^ (e - d)) (c := j - 2 ^ (e - (d + 1)))
        (by omega) (by omega)
  intro r hr
  have h := hgo (e - r) (by omega)
  have heq : e - (e - r) = r := by omega
  rwa [heq] at h

private theorem childrenSum_full (hs : List Nat) {j : Nat} (hj : 0 < j) :
    childrenSum hs j (j - 1) = specRangeSum hs (j - lowbit j) (j - 1) := by
  obtain ⟨e, he⟩ := lowbit_is_pow2 hj
  have h := childrenSum_eq_range_aux hs hj he 0 (Nat.zero_le e)
  simpa [he] using h

private theorem ofHeightsGo_spec (hs : Array Nat) (n i fuel : Nat) (bit : Array Nat)
    (hsize : bit.size = n + 1) (hn : n = hs.size) (hi : i + fuel = n)
    (hinv : ∀ j, 1 ≤ j → j ≤ n →
      bit.getD j 0 = if j ≤ i then specRangeSum hs.toList (j - lowbit j) j
                     else childrenSum hs.toList j i) :
    (ofHeightsGo hs n i bit fuel).size = n + 1 ∧
    ∀ j, 1 ≤ j → j ≤ n →
      (ofHeightsGo hs n i bit fuel).getD j 0 = specRangeSum hs.toList (j - lowbit j) j := by
  induction fuel generalizing i bit with
  | zero =>
    unfold ofHeightsGo
    refine ⟨hsize, ?_⟩
    intro j hj1 hj2
    have hle : j ≤ i := by omega
    simpa [hle] using hinv j hj1 hj2
  | succ fuel ih =>
    unfold ofHeightsGo
    have hnotge : ¬ (i ≥ n) := by omega
    simp only [hnotge, ↓reduceIte]
    let idx := i + 1
    have hidx_pos : 0 < idx := by omega
    have hidx_le : idx ≤ n := by omega
    have hidx_lt_sz : idx < bit.size := by omega
    have hbit_idx : bit.getD idx 0 = childrenSum hs.toList idx i := by
      have h := hinv idx (by omega) hidx_le
      have hnotle : ¬ (idx ≤ i) := by omega
      simpa [hnotle] using h
    have hv_eq : bit.getD idx 0 + hs.getD i 0 = specRangeSum hs.toList (idx - lowbit idx) idx := by
      rw [hbit_idx]
      have hfull := childrenSum_full hs.toList hidx_pos
      have hsub : idx - 1 = i := by omega
      rw [hsub] at hfull
      rw [hfull, ← specRangeSum_singleton hs (i := i) (by omega)]
      have hlb_le : lowbit idx ≤ idx := lowbit_le
      have hlb_pos : 0 < lowbit idx := lowbit_pos_of_pos hidx_pos
      exact specRangeSum_add_range hs.toList (a := idx - lowbit idx) (b := i) (c := idx) (by omega) (by omega)
    let v := bit.getD idx 0 + hs.getD i 0
    let bit1 := bit.setIfInBounds idx v
    have hbit1_sz : bit1.size = n + 1 := by simp [bit1, hsize]
    let parent := idx + lowbit idx
    have hparent_gt : idx < parent := by
      have := lowbit_pos_of_pos hidx_pos
      omega
    let bit2 := if parent ≤ n then bit1.setIfInBounds parent (bit1.getD parent 0 + v) else bit1
    have hbit2_sz : bit2.size = n + 1 := by
      dsimp only [bit2]
      split <;> simp [hbit1_sz]
    apply ih (i + 1) bit2 hbit2_sz (by omega)
    intro j hj1 hj2
    have hbit1_get : bit1.getD j 0 = if j = idx then v else bit.getD j 0 :=
      getD_setIfInBounds bit idx j v 0 hidx_lt_sz
    have hbit2_get : bit2.getD j 0 =
        if parent ≤ n ∧ j = parent then bit1.getD parent 0 + v else bit1.getD j 0 := by
      dsimp only [bit2]
      by_cases hp : parent ≤ n
      · simp only [hp, ↓reduceIte, true_and]
        exact getD_setIfInBounds bit1 parent j (bit1.getD parent 0 + v) 0 (by omega)
      · simp [hp]
    rw [hbit2_get]
    by_cases hj_le : j ≤ i + 1
    · simp only [hj_le, ↓reduceIte]
      have hne_p : j ≠ parent := by omega
      simp only [hne_p, and_false, ↓reduceIte, hbit1_get]
      by_cases hj_idx : j = idx
      · subst hj_idx
        simp only [↓reduceIte]
        exact hv_eq
      · simp only [hj_idx, ↓reduceIte]
        have hj_old : j ≤ i := by omega
        simpa [hj_old] using hinv j hj1 hj2
    · simp only [hj_le, ↓reduceIte]
      have hne_idx : j ≠ idx := by omega
      have hnot_old : ¬ (j ≤ i) := by omega
      have hj_old : bit.getD j 0 = childrenSum hs.toList j i := by
        simpa [hnot_old] using hinv j hj1 hj2
      unfold childrenSum
      by_cases hjp : j = parent
      · subst hjp
        have hp_le : parent ≤ n := hj2
        simp only [hp_le, and_self, ↓reduceIte, hbit1_get, hne_idx]
        have hcond : i + 1 < parent ∧ i + 1 + lowbit (i + 1) = parent := ⟨hparent_gt, rfl⟩
        simp only [hcond, and_self, ↓reduceIte, hj_old]
        exact congrArg (childrenSum hs.toList parent i + ·) hv_eq
      · simp only [hjp, and_false, ↓reduceIte, hbit1_get, hne_idx, hj_old]
        have hnotc : ¬ (i + 1 < j ∧ i + 1 + lowbit (i + 1) = j) := by
          intro ⟨_, heq⟩
          exact hjp heq.symm
        simp [hnotc]

theorem ofHeights_valid (hs : Array Nat) : FenwickValid (ofHeights hs) := by
  unfold FenwickValid ofHeights
  simp only
  apply ofHeightsGo_spec hs hs.size 0 hs.size (Array.replicate (hs.size + 1) 0)
    (by simp) rfl (by omega)
  intro j hj1 hj2
  have hnotle : ¬ (j ≤ 0) := by omega
  simp [hnotle, childrenSum, Array.getD]

theorem ofUniform_valid (n h : Nat) : FenwickValid (ofUniform n h) :=
  ofHeights_valid (Array.replicate n h)

theorem prepend_valid (ft : FenwickTree) (pre : Array Nat) :
    FenwickValid (ft.prepend pre).1 :=
  ofHeights_valid (pre ++ ft.heights)

theorem append_valid (ft : FenwickTree) (app : Array Nat) :
    FenwickValid (ft.append app) :=
  ofHeights_valid (ft.heights ++ app)

/-- `prefixSum` on a Fenwick tree constructed via `ofHeights` equals `specPrefixSum`. -/
theorem prefixSum_ofHeights_eq_spec (hs : Array Nat) (count : Nat) :
    (ofHeights hs).prefixSum count = specPrefixSum hs.toList count :=
  prefixSum_eq_spec (ofHeights hs) (ofHeights_valid hs) count

/-! ### `update` Validity Proof -/

private theorem lowbit_lt_of_in_range {k j : Nat} (hk : 0 < k) (hlo : j - lowbit j < k) (hhi : k < j) :
    lowbit k < lowbit j ∧ k + lowbit k ≤ j := by
  have hj : 0 < j := by omega
  obtain ⟨ej, hej⟩ := lowbit_is_pow2 hj
  obtain ⟨ek, hek⟩ := lowbit_is_pow2 hk
  have hlt_exp : ek < ej := by
    by_cases hlt : ek < ej
    · exact hlt
    · exfalso
      have hdvd_j : 2 ^ ej ∣ j := hej ▸ lowbit_dvd j
      have hdvd_k : 2 ^ ej ∣ k := Nat.dvd_trans (Nat.pow_dvd_pow 2 (by omega)) (hek ▸ lowbit_dvd k)
      obtain ⟨qj, hqj⟩ := hdvd_j
      obtain ⟨qk, hqk⟩ := hdvd_k
      rw [hej] at hlo
      have hq_lt : qk < qj := by
        by_cases h : qk < qj
        · exact h
        · have : 2 ^ ej * qj ≤ 2 ^ ej * qk := Nat.mul_le_mul_left _ (by omega)
          omega
      have hmul : 2 ^ ej * (qk + 1) ≤ 2 ^ ej * qj := Nat.mul_le_mul_left _ (by omega)
      rw [Nat.mul_add, Nat.mul_one] at hmul
      omega
  have hlb_lt : lowbit k < lowbit j := by
    rw [hek, hej]
    exact Nat.pow_lt_pow_right (by omega) hlt_exp
  have hdvd_step : 2 ^ ek ∣ j := Nat.dvd_trans (Nat.pow_dvd_pow 2 (by omega)) (hej ▸ lowbit_dvd j)
  have hdvd_k : 2 ^ ek ∣ k := hek ▸ lowbit_dvd k
  obtain ⟨qj, hqj⟩ := hdvd_step
  obtain ⟨qk, hqk⟩ := hdvd_k
  have hq_lt : qk < qj := by
    by_cases h : qk < qj
    · exact h
    · have : 2 ^ ek * qj ≤ 2 ^ ek * qk := Nat.mul_le_mul_left _ (by omega)
      omega
  have hmul : 2 ^ ek * (qk + 1) ≤ 2 ^ ek * qj := Nat.mul_le_mul_left _ (by omega)
  rw [Nat.mul_add, Nat.mul_one] at hmul
  rw [hek]
  exact ⟨by rw [← hek]; exact hlb_lt, by omega⟩

private theorem not_in_range_step {k j : Nat} (hk : 0 < k) (hj : 0 < j)
    (hout : ¬ (j - lowbit j < k ∧ k ≤ j)) :
    ¬ (j - lowbit j < k + lowbit k ∧ k + lowbit k ≤ j) := by
  intro ⟨hlo, hhi⟩
  by_cases hkj : k ≤ j
  · have hle_lo : k ≤ j - lowbit j := by omega
    obtain ⟨ej, hej⟩ := lowbit_is_pow2 hj
    obtain ⟨ek, hek⟩ := lowbit_is_pow2 hk
    have hdvd_lo : 2 ^ ej ∣ j - lowbit j := by
      obtain ⟨q, hq⟩ := lowbit_dvd j
      rw [hej] at hq ⊢
      refine ⟨q - 1, ?_⟩
      rw [hq, Nat.mul_sub_left_distrib, Nat.mul_one]
    by_cases hlt_exp : ek < ej
    · have hdvd_lo' : 2 ^ ek ∣ j - lowbit j :=
        Nat.dvd_trans (Nat.pow_dvd_pow 2 (by omega)) hdvd_lo
      have hdvd_k : 2 ^ ek ∣ k := hek ▸ lowbit_dvd k
      obtain ⟨qm, hqm⟩ := hdvd_lo'
      obtain ⟨qk, hqk⟩ := hdvd_k
      have hq_le : qk ≤ qm := by
        by_cases h : qk ≤ qm
        · exact h
        · have : 2 ^ ek * qm < 2 ^ ek * qk := Nat.mul_lt_mul_of_pos_left (by omega) (Nat.pow_pos (by omega))
          omega
      by_cases heq : qk = qm
      · have hk_eq : k = j - lowbit j := by rw [hqk, hqm, heq]
        have hdvd_k_ej : 2 ^ ej ∣ k := hk_eq ▸ hdvd_lo
        have := (two_pow_dvd_lowbit_iff hk hek ej).mp hdvd_k_ej
        omega
      · have hmul : 2 ^ ek * (qk + 1) ≤ 2 ^ ek * qm := Nat.mul_le_mul_left _ (by omega)
        rw [Nat.mul_add, Nat.mul_one, ← hqk, ← hqm] at hmul
        rw [hek] at hlo
        omega
    · have hge_exp : ej ≤ ek := by omega
      obtain ⟨qj, hqj⟩ := exists_odd_factor hj
      obtain ⟨qk, hqk⟩ := exists_odd_factor hk
      rw [hej] at hqj hlo
      rw [hek] at hqk hlo hhi
      have hj_lo : j - 2 ^ ej = 2 ^ (ej + 1) * qj := by
        rw [hqj, Nat.pow_succ]
        simp only [Nat.mul_add, Nat.mul_one, Nat.mul_assoc]
        omega
      have hk_step : k + 2 ^ ek = 2 ^ (ek + 1) * (qk + 1) := by
        rw [hqk, Nat.pow_succ]
        simp only [Nat.mul_add, Nat.mul_one, Nat.mul_assoc]
        omega
      have hdvd_step : 2 ^ (ej + 1) ∣ k + 2 ^ ek := by
        exact Nat.dvd_trans (Nat.pow_dvd_pow 2 (by omega)) ⟨qk + 1, hk_step⟩
      obtain ⟨t, ht⟩ := hdvd_step
      have hqt : qj < t := by
        by_cases h : qj < t
        · exact h
        · have : 2 ^ (ej + 1) * t ≤ 2 ^ (ej + 1) * qj := Nat.mul_le_mul_left _ (by omega)
          omega
      have hmul : 2 ^ (ej + 1) * (qj + 1) ≤ 2 ^ (ej + 1) * t := Nat.mul_le_mul_left _ (by omega)
      have hj_hi : 2 ^ (ej + 1) * (qj + 1) = j + 2 ^ ej := by
        rw [hqj, Nat.pow_succ]
        simp only [Nat.mul_add, Nat.mul_one, Nat.mul_assoc]
        omega
      have hpow_pos : 0 < 2 ^ ej := Nat.pow_pos (by omega)
      omega
  · omega

private theorem updateAddGo_spec (bit : Array Nat) (n i delta : Nat)
    (hsize : bit.size = n + 1) (hi : 0 < i) :
    (updateAddGo bit n i delta).size = n + 1 ∧
    ∀ j, 1 ≤ j → j ≤ n →
      (updateAddGo bit n i delta).getD j 0 =
        if j - lowbit j < i ∧ i ≤ j then bit.getD j 0 + delta else bit.getD j 0 := by
  induction hfuel : n + 1 - i using Nat.strongRecOn generalizing bit i with
  | ind d ih =>
    unfold updateAddGo
    by_cases hstop : i = 0 ∨ i > n
    · simp only [hstop, ↓reduceDIte]
      refine ⟨hsize, ?_⟩
      intro j hj1 hj2
      have hnot : ¬ (j - lowbit j < i ∧ i ≤ j) := by omega
      simp [hnot]
    · simp only [hstop, ↓reduceDIte]
      have hi_le : i ≤ n := by omega
      have hlb_pos : 0 < lowbit i := lowbit_pos_of_pos hi
      let bit1 := bit.setIfInBounds i (bit.getD i 0 + delta)
      have hbit1_sz : bit1.size = n + 1 := by simp [bit1, hsize]
      have hlt : n + 1 - (i + lowbit i) < d := by omega
      have ⟨hsz2, hget2⟩ := ih (n + 1 - (i + lowbit i)) hlt bit1 (i + lowbit i) hbit1_sz (by omega) rfl
      refine ⟨hsz2, ?_⟩
      intro j hj1 hj2
      rw [hget2 j hj1 hj2]
      have hbit1_j : bit1.getD j 0 = if j = i then bit.getD i 0 + delta else bit.getD j 0 :=
        getD_setIfInBounds bit i j (bit.getD i 0 + delta) 0 (by omega)
      by_cases hji : j = i
      · subst hji
        have hnot_next : ¬ (j - lowbit j < j + lowbit j ∧ j + lowbit j ≤ j) := by omega
        have hin_cur : j - lowbit j < j ∧ j ≤ j := by
          have := lowbit_pos_of_pos hi
          have := lowbit_le (k := j)
          omega
        simp [hnot_next, hin_cur, hbit1_j]
      · rw [hbit1_j]
        simp only [hji, ↓reduceIte]
        by_cases hin : j - lowbit j < i ∧ i ≤ j
        · have hlt_ij : i < j := by omega
          have ⟨_, hstep_le⟩ := lowbit_lt_of_in_range hi hin.1 hlt_ij
          have hin_next : j - lowbit j < i + lowbit i ∧ i + lowbit i ≤ j := ⟨by omega, hstep_le⟩
          simp [hin, hin_next]
        · have hnot_next := not_in_range_step hi (by omega) hin
          simp [hin, hnot_next]

private theorem updateSubGo_spec (bit : Array Nat) (n i delta : Nat)
    (hsize : bit.size = n + 1) (hi : 0 < i) :
    (updateSubGo bit n i delta).size = n + 1 ∧
    ∀ j, 1 ≤ j → j ≤ n →
      (updateSubGo bit n i delta).getD j 0 =
        if j - lowbit j < i ∧ i ≤ j then bit.getD j 0 - delta else bit.getD j 0 := by
  induction hfuel : n + 1 - i using Nat.strongRecOn generalizing bit i with
  | ind d ih =>
    unfold updateSubGo
    by_cases hstop : i = 0 ∨ i > n
    · simp only [hstop, ↓reduceDIte]
      refine ⟨hsize, ?_⟩
      intro j hj1 hj2
      have hnot : ¬ (j - lowbit j < i ∧ i ≤ j) := by omega
      simp [hnot]
    · simp only [hstop, ↓reduceDIte]
      have hi_le : i ≤ n := by omega
      have hlb_pos : 0 < lowbit i := lowbit_pos_of_pos hi
      let bit1 := bit.setIfInBounds i (bit.getD i 0 - delta)
      have hbit1_sz : bit1.size = n + 1 := by simp [bit1, hsize]
      have hlt : n + 1 - (i + lowbit i) < d := by omega
      have ⟨hsz2, hget2⟩ := ih (n + 1 - (i + lowbit i)) hlt bit1 (i + lowbit i) hbit1_sz (by omega) rfl
      refine ⟨hsz2, ?_⟩
      intro j hj1 hj2
      rw [hget2 j hj1 hj2]
      have hbit1_j : bit1.getD j 0 = if j = i then bit.getD i 0 - delta else bit.getD j 0 :=
        getD_setIfInBounds bit i j (bit.getD i 0 - delta) 0 (by omega)
      by_cases hji : j = i
      · subst hji
        have hnot_next : ¬ (j - lowbit j < j + lowbit j ∧ j + lowbit j ≤ j) := by omega
        have hin_cur : j - lowbit j < j ∧ j ≤ j := by
          have := lowbit_pos_of_pos hi
          have := lowbit_le (k := j)
          omega
        simp [hnot_next, hin_cur, hbit1_j]
      · rw [hbit1_j]
        simp only [hji, ↓reduceIte]
        by_cases hin : j - lowbit j < i ∧ i ≤ j
        · have hlt_ij : i < j := by omega
          have ⟨_, hstep_le⟩ := lowbit_lt_of_in_range hi hin.1 hlt_ij
          have hin_next : j - lowbit j < i + lowbit i ∧ i + lowbit i ≤ j := ⟨by omega, hstep_le⟩
          simp [hin, hin_next]
        · have hnot_next := not_in_range_step hi (by omega) hin
          simp [hin, hnot_next]

private theorem specRangeSum_set_eq {hs : Array Nat} {idx newH lo hi : Nat}
    (hidx : idx < hs.size) (hlo : lo ≤ hi) (hhi : hi ≤ hs.size) :
    (lo ≤ idx ∧ idx < hi →
      specRangeSum (hs.setIfInBounds idx newH).toList lo hi + hs.getD idx 0 =
        specRangeSum hs.toList lo hi + newH) ∧
    (¬ (lo ≤ idx ∧ idx < hi) →
      specRangeSum (hs.setIfInBounds idx newH).toList lo hi = specRangeSum hs.toList lo hi) := by
  have hlen : (hs.setIfInBounds idx newH).size = hs.size := by simp
  have hset_elem : ∀ k, k < hs.size →
      (hs.setIfInBounds idx newH).getD k 0 = if k = idx then newH else hs.getD k 0 := by
    intro k _
    exact getD_setIfInBounds hs idx k newH 0 hidx
  have hmain : ∀ d, lo + d ≤ hs.size →
      (lo ≤ idx ∧ idx < lo + d →
        specRangeSum (hs.setIfInBounds idx newH).toList lo (lo + d) + hs.getD idx 0 =
          specRangeSum hs.toList lo (lo + d) + newH) ∧
      (¬ (lo ≤ idx ∧ idx < lo + d) →
        specRangeSum (hs.setIfInBounds idx newH).toList lo (lo + d) =
          specRangeSum hs.toList lo (lo + d)) := by
    intro d
    induction d with
    | zero =>
      intro _
      constructor
      · intro h; omega
      · intro _; simp [specRangeSum_self]
    | succ d ih =>
      intro hbound
      have ⟨ih_in, ih_out⟩ := ih (by omega)
      have hstep1 := specRangeSum_add_range (hs.setIfInBounds idx newH).toList (a := lo) (b := lo + d) (c := lo + d + 1) (by omega) (by omega)
      have hstep2 := specRangeSum_add_range hs.toList (a := lo) (b := lo + d) (c := lo + d + 1) (by omega) (by omega)
      have hsing1 := specRangeSum_singleton (hs.setIfInBounds idx newH) (i := lo + d) (by omega)
      have hsing2 := specRangeSum_singleton hs (i := lo + d) (by omega)
      have helem := hset_elem (lo + d) (by omega)
      have hrew : lo + (d + 1) = lo + d + 1 := by omega
      rw [hrew]
      constructor
      · intro hin
        by_cases heq : lo + d = idx
        · subst heq
          have hout_prev : ¬ (lo ≤ lo + d ∧ lo + d < lo + d) := by omega
          have hprev := ih_out hout_prev
          simp only [↓reduceIte] at helem
          omega
        · have hin_prev : lo ≤ idx ∧ idx < lo + d := by omega
          have hprev := ih_in hin_prev
          simp only [heq, ↓reduceIte] at helem
          omega
      · intro hout
        have hout_prev : ¬ (lo ≤ idx ∧ idx < lo + d) := by omega
        have hne : lo + d ≠ idx := by omega
        have hprev := ih_out hout_prev
        simp only [hne, ↓reduceIte] at helem
        omega
  have h := hmain (hi - lo) (by omega)
  have hrew : lo + (hi - lo) = hi := by omega
  rwa [hrew] at h

theorem update_valid (ft : FenwickTree) (hval : FenwickValid ft) (idx newHeight : Nat) :
    FenwickValid (ft.update idx newHeight) := by
  unfold update
  dsimp only
  by_cases hge : idx ≥ ft.heights.size
  · simp [hge, hval]
  · simp only [hge, ↓reduceIte]
    by_cases hsame : (ft.heights.getD idx 0 == newHeight) = true
    · simp only [hsame, ↓reduceIte]; exact hval
    · simp only [hsame, Bool.false_eq_true, ↓reduceIte]
      have hidx_lt : idx < ft.heights.size := by omega
      let hs' := ft.heights.setIfInBounds idx newHeight
      have hhs'_sz : hs'.size = ft.heights.size := by simp [hs']
      by_cases hinc : newHeight ≥ ft.heights.getD idx 0
      · simp only [hinc, ↓reduceIte]
        have ⟨hsz, hget⟩ := updateAddGo_spec ft.tree ft.heights.size (idx + 1)
          (newHeight - ft.heights.getD idx 0) hval.1 (by omega)
        refine ⟨by rw [hhs'_sz, hsz], ?_⟩
        intro j hj1 hj2
        rw [hhs'_sz] at hj2
        rw [hget j hj1 hj2]
        have hold := hval.2 j hj1 hj2
        have hlb_le : lowbit j ≤ j := lowbit_le
        have ⟨hin_eq, hout_eq⟩ := specRangeSum_set_eq (hs := ft.heights) (idx := idx)
          (newH := newHeight) (lo := j - lowbit j) (hi := j) hidx_lt (by omega) hj2
        by_cases hin : j - lowbit j < idx + 1 ∧ idx + 1 ≤ j
        · simp only [hin, and_self, ↓reduceIte, hold]
          have h1 := hin_eq (by omega)
          omega
        · simp only [hin, ↓reduceIte, hold]
          have h2 := hout_eq (by omega)
          exact h2.symm
      · simp only [hinc, ↓reduceIte]
        have ⟨hsz, hget⟩ := updateSubGo_spec ft.tree ft.heights.size (idx + 1)
          (ft.heights.getD idx 0 - newHeight) hval.1 (by omega)
        refine ⟨by rw [hhs'_sz, hsz], ?_⟩
        intro j hj1 hj2
        rw [hhs'_sz] at hj2
        rw [hget j hj1 hj2]
        have hold := hval.2 j hj1 hj2
        have hlb_le : lowbit j ≤ j := lowbit_le
        have ⟨hin_eq, hout_eq⟩ := specRangeSum_set_eq (hs := ft.heights) (idx := idx)
          (newH := newHeight) (lo := j - lowbit j) (hi := j) hidx_lt (by omega) hj2
        by_cases hin : j - lowbit j < idx + 1 ∧ idx + 1 ≤ j
        · simp only [hin, and_self, ↓reduceIte, hold]
          have h1 := hin_eq (by omega)
          omega
        · simp only [hin, ↓reduceIte, hold]
          have h2 := hout_eq (by omega)
          exact h2.symm

/-! ### `indexAtOffset` Binary-Lifting Equivalence Proof -/

/-- Pure linear reference lower bound: smallest `k ∈ [0, hs.length]` such that
    `specPrefixSum hs (k + 1) > scrollOffset` (or `hs.length` if `scrollOffset ≥ specTotal hs`). -/
def specIndexAtOffset (hs : List Nat) (scrollOffset : Nat) : Nat :=
  let rec go (l : List Nat) (acc idx : Nat) : Nat :=
    match l with
    | [] => idx
    | h :: t =>
      if acc + h ≤ scrollOffset then go t (acc + h) (idx + 1) else idx
  go hs 0 0

private theorem specIndexAtOffset_go_spec (l : List Nat) (acc idx scrollOffset : Nat)
    (hacc : acc ≤ scrollOffset) :
    let res := specIndexAtOffset.go scrollOffset l acc idx
    idx ≤ res ∧ res ≤ idx + l.length ∧
    acc + specPrefixSum l (res - idx) ≤ scrollOffset ∧
    (res < idx + l.length → scrollOffset < acc + specPrefixSum l (res - idx + 1)) := by
  induction l generalizing acc idx with
  | nil =>
    simp [specIndexAtOffset.go, specPrefixSum, hacc]
  | cons h t ih =>
    unfold specIndexAtOffset.go
    by_cases hle : acc + h ≤ scrollOffset
    · simp only [hle, ↓reduceIte]
      have ⟨h1, h2, h3, h4⟩ := ih (acc + h) (idx + 1) hle
      have hsub : specIndexAtOffset.go scrollOffset t (acc + h) (idx + 1) - idx =
          (specIndexAtOffset.go scrollOffset t (acc + h) (idx + 1) - (idx + 1)) + 1 := by omega
      refine ⟨by omega, by simp; omega, ?_, ?_⟩
      · rw [hsub]
        simp only [specPrefixSum, List.take_succ_cons, List.foldl_cons, Nat.zero_add]
        rw [foldl_add_shift]
        simp only [specPrefixSum] at h3
        omega
      · intro hlt
        have hlt' : specIndexAtOffset.go scrollOffset t (acc + h) (idx + 1) < idx + 1 + t.length := by
          simp at hlt; omega
        have hstep := h4 hlt'
        rw [hsub]
        simp only [specPrefixSum, List.take_succ_cons, List.foldl_cons, Nat.zero_add]
        rw [foldl_add_shift]
        simp only [specPrefixSum] at hstep
        omega
    · simp only [hle, ↓reduceIte]
      refine ⟨Nat.le_refl _, by simp, by simpa [specPrefixSum] using hacc, ?_⟩
      intro _
      simp only [Nat.sub_self, Nat.zero_add, specPrefixSum, List.take_succ_cons, List.take_zero,
        List.foldl_cons, List.foldl_nil, Nat.zero_add]
      omega

theorem specIndexAtOffset_spec (hs : List Nat) (scrollOffset : Nat) :
    let k := specIndexAtOffset hs scrollOffset
    k ≤ hs.length ∧
    specPrefixSum hs k ≤ scrollOffset ∧
    (k < hs.length → scrollOffset < specPrefixSum hs (k + 1)) := by
  have ⟨_, h2, h3, h4⟩ := specIndexAtOffset_go_spec hs 0 0 scrollOffset (Nat.zero_le _)
  refine ⟨by simpa [specIndexAtOffset] using h2,
          by simpa [specIndexAtOffset] using h3,
          by simpa [specIndexAtOffset] using h4⟩

/-- Uniqueness of the lower bound characterized by `specPrefixSum`. -/
theorem lowerBound_unique (hs : List Nat) (scrollOffset k₁ k₂ : Nat)
    (h1_le : k₁ ≤ hs.length) (h1_sum : specPrefixSum hs k₁ ≤ scrollOffset)
    (h1_next : k₁ < hs.length → scrollOffset < specPrefixSum hs (k₁ + 1))
    (h2_le : k₂ ≤ hs.length) (h2_sum : specPrefixSum hs k₂ ≤ scrollOffset)
    (h2_next : k₂ < hs.length → scrollOffset < specPrefixSum hs (k₂ + 1)) :
    k₁ = k₂ := by
  rcases Nat.lt_trichotomy k₁ k₂ with hlt | heq | hgt
  · have hstep := h1_next (by omega)
    have hmono := specPrefixSum_mono hs (a := k₁ + 1) (b := k₂) (by omega)
    omega
  · exact heq
  · have hstep := h2_next (by omega)
    have hmono := specPrefixSum_mono hs (a := k₂ + 1) (b := k₁) (by omega)
    omega

private theorem highestPow2Go_spec (n p : Nat) (hp_pow : ∃ e, p = 2 ^ e) (hp_le : p ≤ n) :
    ∃ e, highestPow2Go n p = 2 ^ e ∧ 2 ^ e ≤ n ∧ n < 2 * 2 ^ e := by
  induction hfuel : n - p using Nat.strongRecOn generalizing p with
  | ind d ih =>
    unfold highestPow2Go
    obtain ⟨e, rfl⟩ := hp_pow
    have hpos : 0 < 2 ^ e := Nat.pow_pos (by omega)
    by_cases hstop : 2 ^ e = 0 ∨ 2 ^ e * 2 > n
    · simp only [hstop, ↓reduceDIte]
      exact ⟨e, rfl, hp_le, by omega⟩
    · simp only [hstop, ↓reduceDIte]
      have hpow' : ∃ e', 2 ^ e * 2 = 2 ^ e' := ⟨e + 1, (Nat.pow_succ 2 e).symm⟩
      exact ih (n - 2 ^ e * 2) (by omega) (2 ^ e * 2) hpow' (by omega) rfl

theorem highestPow2_spec {n : Nat} (hn : 0 < n) :
    ∃ e, highestPow2 n = 2 ^ e ∧ 2 ^ e ≤ n ∧ n < 2 * 2 ^ e := by
  unfold highestPow2
  have hne : (n == 0) = false := by simp [Nat.ne_of_gt hn]
  rw [hne]
  simp only [Bool.false_eq_true, ↓reduceIte]
  exact highestPow2Go_spec n 1 ⟨0, rfl⟩ (by omega)

private theorem indexAtOffsetGo_spec (ft : FenwickTree) (hval : FenwickValid ft)
    (scrollOffset : Nat) :
    ∀ (e pos acc : Nat),
      pos ≤ ft.heights.size →
      2 * 2 ^ e ∣ pos →
      acc = specPrefixSum ft.heights.toList pos →
      acc ≤ scrollOffset →
      (∀ j, pos + 2 * 2 ^ e ≤ j → j ≤ ft.heights.size → scrollOffset < specPrefixSum ft.heights.toList j) →
      let res := indexAtOffsetGo ft.tree ft.heights.size scrollOffset pos acc (2 ^ e)
      res ≤ ft.heights.size ∧
      specPrefixSum ft.heights.toList res ≤ scrollOffset ∧
      (res < ft.heights.size → scrollOffset < specPrefixSum ft.heights.toList (res + 1)) := by
  intro e
  induction e with
  | zero =>
    intro pos acc hpos hdvd hacc hle hub
    unfold indexAtOffsetGo
    have hne : (2 ^ 0 : Nat) ≠ 0 := by decide
    simp only [hne, ↓reduceDIte, Nat.pow_zero]
    have hdiv0 : (1 : Nat) / 2 = 0 := rfl
    have hlb : lowbit (pos + 1) = 1 := by
      have h := lowbit_add_pow2 (pos := pos) (e := 0) (by simpa using hdvd)
      simpa using h
    by_cases hnext_le : pos + 1 ≤ ft.heights.size
    · simp only [hnext_le, ↓reduceIte]
      have hcell := hval.2 (pos + 1) (by omega) hnext_le
      rw [hlb] at hcell
      have hcand : acc + ft.tree.getD (pos + 1) 0 = specPrefixSum ft.heights.toList (pos + 1) := by
        rw [hacc, hcell]
        have hsub : pos + 1 - 1 = pos := by omega
        rw [hsub]
        exact specPrefixSum_add_range ft.heights.toList (by omega)
      by_cases hcand_le : acc + ft.tree.getD (pos + 1) 0 ≤ scrollOffset
      · simp only [hcand_le, ↓reduceIte, hdiv0]
        unfold indexAtOffsetGo
        simp only [↓reduceDIte, Nat.min_eq_left hnext_le]
        refine ⟨hnext_le, by rw [← hcand]; exact hcand_le, ?_⟩
        intro hlt
        exact hub (pos + 1 + 1) (by simp) (by omega)
      · simp only [hcand_le, ↓reduceIte, hdiv0]
        unfold indexAtOffsetGo
        simp only [↓reduceDIte, Nat.min_eq_left hpos]
        refine ⟨hpos, by rw [← hacc]; exact hle, ?_⟩
        intro _
        rw [← hcand]; omega
    · simp only [hnext_le, ↓reduceIte, hdiv0]
      unfold indexAtOffsetGo
      simp only [↓reduceDIte, Nat.min_eq_left hpos]
      refine ⟨hpos, by rw [← hacc]; exact hle, ?_⟩
      intro hlt; omega
  | succ e ih =>
    intro pos acc hpos hdvd hacc hle hub
    unfold indexAtOffsetGo
    have hpow_pos : 0 < 2 ^ (e + 1) := Nat.pow_pos (by omega)
    have hne : 2 ^ (e + 1) ≠ 0 := Nat.ne_of_gt hpow_pos
    simp only [hne, ↓reduceDIte]
    have hhalf : 2 ^ (e + 1) / 2 = 2 ^ e := by rw [Nat.pow_succ, Nat.mul_div_cancel _ (by omega)]
    rw [hhalf]
    have hlb : lowbit (pos + 2 ^ (e + 1)) = 2 ^ (e + 1) := lowbit_add_pow2 hdvd
    have hdvd_half : 2 * 2 ^ e ∣ pos := by
      obtain ⟨q, rfl⟩ := hdvd
      refine ⟨2 * q, ?_⟩
      rw [Nat.pow_succ]; ac_rfl
    have h2e_eq : 2 * 2 ^ e = 2 ^ (e + 1) := by rw [Nat.pow_succ, Nat.mul_comm]
    by_cases hnext_le : pos + 2 ^ (e + 1) ≤ ft.heights.size
    · simp only [hnext_le, ↓reduceIte]
      have hcell := hval.2 (pos + 2 ^ (e + 1)) (by omega) hnext_le
      rw [hlb] at hcell
      have hcand : acc + ft.tree.getD (pos + 2 ^ (e + 1)) 0 =
          specPrefixSum ft.heights.toList (pos + 2 ^ (e + 1)) := by
        rw [hacc, hcell, Nat.add_sub_cancel]
        exact specPrefixSum_add_range ft.heights.toList (by omega)
      by_cases hcand_le : acc + ft.tree.getD (pos + 2 ^ (e + 1)) 0 ≤ scrollOffset
      · simp only [hcand_le, ↓reduceIte]
        apply ih (pos + 2 ^ (e + 1)) (acc + ft.tree.getD (pos + 2 ^ (e + 1)) 0)
          hnext_le
          (by
            obtain ⟨q, rfl⟩ := hdvd_half
            refine ⟨q + 1, ?_⟩
            rw [h2e_eq, Nat.mul_add, Nat.mul_one])
          hcand
          hcand_le
        intro j hj1 hj2
        apply hub j _ hj2
        rw [Nat.pow_succ] at hj1 ⊢
        omega
      · simp only [hcand_le, ↓reduceIte]
        apply ih pos acc hpos hdvd_half hacc hle
        intro j hj1 hj2
        have hmono := specPrefixSum_mono ft.heights.toList (a := pos + 2 ^ (e + 1)) (b := j) (by omega)
        omega
    · simp only [hnext_le, ↓reduceIte]
      apply ih pos acc hpos hdvd_half hacc hle
      intro j hj1 hj2
      omega

/-- Core equivalence theorem: for any valid Fenwick tree, $O(\log N)$ `indexAtOffset`
    satisfies the exact lower-bound specification against `specPrefixSum`. -/
theorem indexAtOffset_spec (ft : FenwickTree) (hval : FenwickValid ft) (scrollOffset : Nat) :
    let k := ft.indexAtOffset scrollOffset
    k ≤ ft.heights.size ∧
    specPrefixSum ft.heights.toList k ≤ scrollOffset ∧
    (k < ft.heights.size → scrollOffset < specPrefixSum ft.heights.toList (k + 1)) := by
  unfold indexAtOffset
  dsimp only
  by_cases hn : ft.heights.size = 0
  · simp [hn, specPrefixSum]
  · have hpos : 0 < ft.heights.size := Nat.pos_of_ne_zero hn
    have hbeq : (ft.heights.size == 0) = false := by simp [hn]
    rw [hbeq]
    simp only [Bool.false_eq_true, ↓reduceIte]
    obtain ⟨e, heq, _, hgt⟩ := highestPow2_spec hpos
    rw [heq]
    exact indexAtOffsetGo_spec ft hval scrollOffset e 0 0 (Nat.zero_le _)
      ⟨0, rfl⟩ rfl (Nat.zero_le _) (fun j hj1 hj2 => by omega)

/-- Exact functional equivalence between $O(\log N)$ `indexAtOffset` and linear `specIndexAtOffset`. -/
theorem indexAtOffset_eq_spec (ft : FenwickTree) (hval : FenwickValid ft) (scrollOffset : Nat) :
    ft.indexAtOffset scrollOffset = specIndexAtOffset ft.heights.toList scrollOffset := by
  have ⟨h1_le, h1_sum, h1_next⟩ := indexAtOffset_spec ft hval scrollOffset
  have ⟨h2_le, h2_sum, h2_next⟩ := specIndexAtOffset_spec ft.heights.toList scrollOffset
  exact lowerBound_unique ft.heights.toList scrollOffset _ _ h1_le h1_sum h1_next h2_le h2_sum h2_next

/-- `indexAtOffset` on a Fenwick tree constructed via `ofHeights` equals `specIndexAtOffset`. -/
theorem indexAtOffset_ofHeights_eq_spec (hs : Array Nat) (scrollOffset : Nat) :
    (ofHeights hs).indexAtOffset scrollOffset = specIndexAtOffset hs.toList scrollOffset :=
  indexAtOffset_eq_spec (ofHeights hs) (ofHeights_valid hs) scrollOffset

end FenwickTree
end LakeportVirtual
