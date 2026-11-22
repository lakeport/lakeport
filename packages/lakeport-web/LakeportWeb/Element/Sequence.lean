import LakeportSignals.Data

namespace Lakeport.Web.ElementWire.Sequence
open Lakeport.Signals

/-- Registry reservation: structural sequence type 1; tags empty/leaf/branch = 0/1/2. -/
def putSeq (put : α → Term) (xs : List α) : Term :=
  if h : xs.length ≤ 1 then
    match xs with
    | [] => .ctor 1 0 .unit
    | a :: _ => .ctor 1 1 (put a)
  else .ctor 1 2 (.pair (putSeq put (xs.take (xs.length / 2)))
    (putSeq put (xs.drop (xs.length / 2))))
termination_by xs.length
decreasing_by all_goals simp_all; omega

def getSeq (get : Term → Option α) : Term → Option (List α)
  | .ctor 1 0 .unit => some []
  | .ctor 1 1 t => (get t).map (fun a => [a])
  | .ctor 1 2 (.pair l r) => do
    let a ← getSeq get l
    let b ← getSeq get r
    pure (a ++ b)
  | _ => none

theorem getSeq_putSeq (put : α → Term) (get : Term → Option α)
    (inverse : ∀ a, get (put a) = some a) (xs : List α) :
    getSeq get (putSeq put xs) = some xs := by
  rw [putSeq]
  split
  · cases xs with
    | nil => rfl
    | cons a xs =>
      have : xs = [] := by cases xs <;> simp_all
      subst xs
      simp [getSeq, inverse]
  · simp only [getSeq]
    rw [getSeq_putSeq put get inverse (xs.take _), getSeq_putSeq put get inverse (xs.drop _)]
    simp
termination_by xs.length
decreasing_by all_goals simp_all; omega

/-- Sequence decoding distributes over its complete ordered leaf list. -/
theorem getSeq_putSeq_mapM (get : Term → Option α) (xs : List Term) :
    getSeq get (putSeq id xs) = xs.mapM get := by
  rw [putSeq]
  split
  · cases xs with
    | nil => rfl
    | cons a xs =>
      have : xs = [] := by cases xs <;> simp_all
      subst xs
      simp [getSeq, List.mapM_cons]
      cases get a <;> rfl
  · simp only [getSeq]
    rw [getSeq_putSeq_mapM get (xs.take _), getSeq_putSeq_mapM get (xs.drop _)]
    rw [← List.mapM_append]
    simp
termination_by xs.length
decreasing_by all_goals simp_all; omega

/-- Exact list equality establishes both order and multiplicity preservation. -/
theorem order_preserved (put : α → Term) (get : Term → Option α)
    (inverse : ∀ a, get (put a) = some a) (xs ys : List α)
    (h : getSeq get (putSeq put xs) = some ys) : ys = xs := by
  rw [getSeq_putSeq put get inverse] at h
  exact (Option.some.inj h).symm

theorem length_preserved (put : α → Term) (get : Term → Option α)
    (inverse : ∀ a, get (put a) = some a) (xs : List α) :
    (getSeq get (putSeq put xs)).map List.length = some xs.length := by
  rw [getSeq_putSeq put get inverse]; rfl

def codeDepth : DataCode → Nat
  | .prod a b | .sum a b => 1 + max (codeDepth a) (codeDepth b)
  | .list a | .option a | .handle a => 1 + codeDepth a
  | _ => 1

/-- Depth convention identical to DataCodec.termDepth, without a codec import. -/
def termDepth : Term → Nat
  | .pair a b | .cons a b => 1 + max (termDepth a) (termDepth b)
  | .left a | .right a | .some a | .ctor _ _ a => 1 + termDepth a
  | .handle h => 1 + codeDepth h.outputCode
  | _ => 1

/-- Integer ceiling logarithm, specified independently by midpoint sizes below. -/
def ceilLog2 (n : Nat) : Nat :=
  if n ≤ 1 then 0 else 1 + max (ceilLog2 (n / 2)) (ceilLog2 (n - n / 2))
termination_by n
decreasing_by all_goals omega

/-- Characterizes the ceiling logarithm by powers of two (also at zero). -/
theorem ceilLog2_le_iff (n k : Nat) : ceilLog2 n ≤ k ↔ n ≤ 2^k := by
  rw [ceilLog2]
  split
  · constructor <;> intro h
    · have := (Nat.one_le_two_pow : 1 ≤ 2^k); omega
    · omega
  · cases k with
    | zero => simp_all
    | succ k =>
      rw [Nat.pow_succ]
      have hl := ceilLog2_le_iff (n / 2) k
      have hr := ceilLog2_le_iff (n - n / 2) k
      constructor
      · intro h
        have : ceilLog2 (n / 2) ≤ k := by omega
        have : n / 2 ≤ 2^k := hl.mp this
        have : ceilLog2 (n - n / 2) ≤ k := by omega
        have := hr.mp this
        omega
      · intro h
        have : n / 2 ≤ 2^k := by omega
        have := hl.mpr this
        have : n - n / 2 ≤ 2^k := by omega
        have := hr.mpr this
        omega
termination_by n
decreasing_by all_goals omega

/-- Two levels per branch (ctor and pair), one leaf wrapper; empty depth is two. -/
theorem seq_depth_bound (put : α → Term) (xs : List α) (d : Nat)
    (elements : ∀ a ∈ xs, termDepth (put a) ≤ d) :
    termDepth (putSeq put xs) ≤ d + 2 * ceilLog2 xs.length + 2 := by
  rw [putSeq]
  split
  · rename_i h
    have hc : ceilLog2 xs.length = 0 := by rw [ceilLog2]; simp [h]
    cases xs with
    | nil => simp [termDepth]
    | cons a as =>
      have ha := elements a (by simp)
      simp only [termDepth]
      simp only [List.length_cons] at hc
      omega
  · rename_i h
    have hl := seq_depth_bound put (xs.take (xs.length / 2)) d
      (fun a ha => elements a (List.mem_of_mem_take ha))
    have hr := seq_depth_bound put (xs.drop (xs.length / 2)) d
      (fun a ha => elements a (List.mem_of_mem_drop ha))
    simp only [List.length_take, List.length_drop] at hl hr
    have hm : min (xs.length / 2) xs.length = xs.length / 2 := by omega
    rw [hm] at hl
    rw [ceilLog2]
    simp only [ite_eq_right h, termDepth]
    omega
termination_by xs.length
decreasing_by all_goals simp_all; omega

/-- Canonical parsing can reject alternate trees by exact re-encoding. -/
def parseSeq [DecidableEq α] (put : α → Term) (get : Term → Option α)
    (t : Term) : Option (List α) := do
  let xs ← getSeq get t
  if putSeq put xs = t then some xs else none

theorem parseSeq_putSeq [DecidableEq α] (put : α → Term) (get : Term → Option α)
    (inverse : ∀ a, get (put a) = some a) (xs : List α) :
    parseSeq put get (putSeq put xs) = some xs := by
  simp [parseSeq, getSeq_putSeq put get inverse]

theorem parseSeq_exact [DecidableEq α] (put : α → Term) (get : Term → Option α)
    (t : Term) (xs : List α) (h : parseSeq put get t = some xs) : putSeq put xs = t := by
  unfold parseSeq at h
  cases hg : getSeq get t with
  | none => simp [hg] at h
  | some ys =>
    simp only [hg] at h
    change (if putSeq put ys = t then some ys else none) = some xs at h
    split at h
    · rename_i he
      have : ys = xs := Option.some.inj h
      subst ys
      exact he
    · contradiction

theorem canonical_unique [DecidableEq α] (put : α → Term) (get : Term → Option α)
    (s t : Term) (xs : List α) (hs : parseSeq put get s = some xs)
    (ht : parseSeq put get t = some xs) : s = t := by
  exact (parseSeq_exact put get s xs hs).symm.trans (parseSeq_exact put get t xs ht)

def maxElementDepth (put : α → Term) : List α → Nat
  | [] => 0
  | a :: xs => max (termDepth (put a)) (maxElementDepth put xs)

theorem elementDepth_le_max (put : α → Term) (xs : List α) :
    ∀ a ∈ xs, termDepth (put a) ≤ maxElementDepth put xs := by
  induction xs with
  | nil => simp
  | cons b xs ih =>
    intro a ha
    simp only [List.mem_cons] at ha
    rcases ha with rfl | ha
    · exact Nat.le_max_left _ _
    · exact Nat.le_trans (ih a ha) (Nat.le_max_right _ _)

theorem ceilLog2_max_one (n : Nat) : ceilLog2 (max 1 n) = ceilLog2 n := by
  apply Nat.le_antisymm
  · apply (ceilLog2_le_iff _ _).mpr
    have := (ceilLog2_le_iff n (ceilLog2 n)).mp (Nat.le_refl _)
    have : 1 ≤ 2 ^ ceilLog2 n := Nat.one_le_two_pow
    omega
  · apply (ceilLog2_le_iff _ _).mpr
    have := (ceilLog2_le_iff (max 1 n) (ceilLog2 (max 1 n))).mp (Nat.le_refl _)
    omega

/-- Width contributes at most twice the ceiling logarithm, with constant two. -/
theorem seq_depth_bound_max (put : α → Term) (xs : List α) :
    termDepth (putSeq put xs) ≤
      maxElementDepth put xs + 2 * ceilLog2 (max 1 xs.length) + 2 := by
  rw [ceilLog2_max_one]
  exact seq_depth_bound put xs _ (elementDepth_le_max put xs)

end Lakeport.Web.ElementWire.Sequence
