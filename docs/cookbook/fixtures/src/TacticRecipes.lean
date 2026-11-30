/-! Cookbook fixture for `docs/cookbook/tactic-recipes.md`. -/
namespace Cookbook.TacticRecipes

/-! ## Recipe 1: Reducer preserves an invariant -/

structure QueueState where
  items : List String := []
  selectedIdx : Nat := 0
  deriving DecidableEq, Repr, Inhabited

def ValidSelection (s : QueueState) : Prop :=
  (s.items = [] ∧ s.selectedIdx = 0) ∨ s.selectedIdx < s.items.length

inductive QueueAction where
  | append (item : String)
  | select (idx : Nat)
  | clear

def reduceQueue (s : QueueState) : QueueAction → QueueState
  | .append item => { s with items := s.items ++ [item] }
  | .select idx =>
    if s.items.isEmpty then { s with selectedIdx := 0 }
    else { s with selectedIdx := min idx (s.items.length - 1) }
  | .clear => { items := [], selectedIdx := 0 }

theorem reduceQueue_preserves_valid (s : QueueState) (a : QueueAction)
    (hvalid : ValidSelection s) : ValidSelection (reduceQueue s a) := by
  cases a with
  | append item =>
    right
    unfold ValidSelection at hvalid
    cases hvalid with
    | inl hnil =>
      simp [reduceQueue, hnil.1, hnil.2]
    | inr hlt =>
      simp only [reduceQueue, List.length_append, List.length_cons, List.length_nil]
      omega
  | select idx =>
    unfold reduceQueue
    cases hxs : s.items with
    | nil =>
      left
      simp [hxs]
    | cons x xs =>
      right
      simp [hxs]
      omega
  | clear =>
    left
    exact ⟨rfl, rfl⟩

/-! ## Recipe 2: Filter is idempotent -/

def filterDone {α : Type} (pred : α → Bool) (xs : List α) : List α :=
  xs.filter pred

theorem filterDone_idempotent {α : Type} (pred : α → Bool) (xs : List α) :
    filterDone pred (filterDone pred xs) = filterDone pred xs := by
  unfold filterDone
  induction xs with
  | nil => rfl
  | cons x xs ih =>
    cases hp : pred x <;> simp [List.filter, hp, ih]

/-! ## Recipe 3: Counter is bounded -/

structure BoundedCounter where
  count : Nat := 0
  cap : Nat := 100
  deriving DecidableEq, Repr, Inhabited

def stepUp (c : BoundedCounter) : BoundedCounter :=
  if c.count < c.cap then { c with count := c.count + 1 } else { c with count := c.cap }

def stepDown (c : BoundedCounter) : BoundedCounter :=
  { c with count := c.count - 1 }

theorem stepUp_bounded (c : BoundedCounter) : (stepUp c).count ≤ c.cap := by
  unfold stepUp
  split <;> dsimp <;> omega

theorem stepDown_bounded (c : BoundedCounter) (h : c.count ≤ c.cap) :
    (stepDown c).count ≤ c.cap := by
  unfold stepDown
  dsimp
  omega

/-! ## Recipe 4: List update keeps length -/

structure Entry where
  id : Nat
  active : Bool
  deriving DecidableEq, Repr, Inhabited

def toggleEntry (xs : List Entry) (targetId : Nat) : List Entry :=
  xs.map fun e => if e.id == targetId then { e with active := !e.active } else e

theorem toggleEntry_length (xs : List Entry) (targetId : Nat) :
    (toggleEntry xs targetId).length = xs.length := by
  simp [toggleEntry]

/-! ## Failure-class fixes (compiled) -/

-- Failure 1: `split` fails because the `match`/`if` is behind a definition or in a hypothesis
def labelOf (b : Bool) : String := if b then "on" else "off"

theorem labelOf_nonempty (b : Bool) : (labelOf b).isEmpty = false := by
  unfold labelOf
  cases b <;> decide

-- Failure 2: `rewrite` motive / pattern not found → `dsimp` + `show` or `generalize`
theorem rw_after_dsimp (n : Nat) : (fun x => x + 0) n = n := by
  dsimp only
  rw [Nat.add_zero]

-- Failure 3: `simp` made no progress → pass the definition name explicitly
def doubleNat (n : Nat) : Nat := n + n

theorem doubleNat_ge (n : Nat) : n ≤ doubleNat n := by
  simp only [doubleNat]
  omega

-- Failure 4: `omega` with non-linear terms → `generalize` or `Nat.mul_le_mul`
theorem mul_bound_example (a b c : Nat) (h : a ≤ b) : a * c ≤ b * c :=
  Nat.mul_le_mul_right c h

theorem div_bound_example (x d : Nat) : x / d ≤ (x + 10) / d :=
  Nat.div_le_div_right (by omega)

-- Failure 5: heartbeat timeout → scope `maxHeartbeats` locally and keep `simp only` tight
set_option maxHeartbeats 400000 in
theorem local_heartbeat_budget (n : Nat) : n + 0 = n := by
  simp only [Nat.add_zero]

-- Failure 6: termination failure → explicit `termination_by` or fuel parameter
def countHalves (n : Nat) : Nat :=
  if n ≤ 1 then 0 else 1 + countHalves (n / 2)
termination_by n
decreasing_by omega

def takeFuel : Nat → List α → List α
  | 0, _ => []
  | _, [] => []
  | fuel + 1, x :: xs => x :: takeFuel fuel xs

#guard countHalves 16 == 4
#guard takeFuel 2 [1, 2, 3, 4] == [1, 2]

end Cookbook.TacticRecipes
