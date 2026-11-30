# Tactic recipes and proof troubleshooting (`tactic-recipes`)

Working Lean 4.35 proof patterns for common application state-machine laws (invariants, idempotence, bounds, list-length preservation) and concrete fixes for the six tactic/kernel failure classes seen most often in app proofs.

## Common state-machine law recipes

Checked by: `docs/cookbook/fixtures/src/TacticRecipes.lean`

### 1. Reducer preserves an invariant

```lean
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
```

### 2. Filter is idempotent

```lean
def filterDone {α : Type} (pred : α → Bool) (xs : List α) : List α :=
  xs.filter pred

theorem filterDone_idempotent {α : Type} (pred : α → Bool) (xs : List α) :
    filterDone pred (filterDone pred xs) = filterDone pred xs := by
  unfold filterDone
  induction xs with
  | nil => rfl
  | cons x xs ih =>
    cases hp : pred x <;> simp [List.filter, hp, ih]
```

### 3. Counter is bounded

```lean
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
```

### 4. List update keeps length

```lean
structure Entry where
  id : Nat
  active : Bool
  deriving DecidableEq, Repr, Inhabited

def toggleEntry (xs : List Entry) (targetId : Nat) : List Entry :=
  xs.map fun e => if e.id == targetId then { e with active := !e.active } else e

theorem toggleEntry_length (xs : List Entry) (targetId : Nat) :
    (toggleEntry xs targetId).length = xs.length := by
  simp [toggleEntry]
```

## Fixing the 6 common failure classes

Checked by: `docs/cookbook/fixtures/src/TacticRecipes.lean`

### 1. `Tactic 'split' failed: Could not split an 'if' or 'match' expression in the goal`

`split` only sees `if`/`match` at the syntactic surface of the goal. Unfold the function first (`unfold myFn` or `dsimp [myFn]`), or case-split explicitly with `cases h : expr` (remembering `split <;> simp_all` when hypotheses depend on the branch):

```lean
def labelOf (b : Bool) : String := if b then "on" else "off"

theorem labelOf_nonempty (b : Bool) : (labelOf b).isEmpty = false := by
  unfold labelOf
  cases b <;> decide
```

### 2. `Tactic 'rewrite' failed: Did not find an occurrence of the pattern` (or motive not type correct)

`rw` matches syntactically (no beta/let reduction) and fails when rewriting a term that appears in a dependent type. Run `dsimp only` / `unfold` first, use `generalize`, or use `simp only [lemma]`:

```lean
theorem rw_after_dsimp (n : Nat) : (fun x => x + 0) n = n := by
  dsimp only
  rw [Nat.add_zero]
```

### 3. `` `simp` made no progress ``

`simp` does not unfold user `def`s by default. Pass the definition name (`simp only [doubleNat]`) or explicit lemmas (`List.length_map`, `List.length_append`), or switch to `dsimp` / `rfl` / `omega`:

```lean
def doubleNat (n : Nat) : Nat := n + n

theorem doubleNat_ge (n : Nat) : n ≤ doubleNat n := by
  simp only [doubleNat]
  omega
```

### 4. `omega could not prove the goal` (non-linear terms or opaque calls)

`omega` solves linear integer/natural arithmetic only. It treats `a * b` (both variables), `x / d`, and custom functions as opaque atoms. Factor out non-linear steps with `Nat.mul_le_mul_right`, `Nat.div_le_div_right`, `Nat.div_add_mod`, `Nat.add_mul`, or `generalize`:

```lean
theorem mul_bound_example (a b c : Nat) (h : a ≤ b) : a * c ≤ b * c :=
  Nat.mul_le_mul_right c h

theorem div_bound_example (x d : Nat) : x / d ≤ (x + 10) / d :=
  Nat.div_le_div_right (by omega)
```

### 5. `(deterministic) timeout at 'isDefEq', maximum number of heartbeats (200000) has been reached`

Avoid `decide` or unfiltered `simp` on large structures or symbolic expressions. Split proofs into small helper lemmas, prefer `simp only [...]`, and if a legitimate large reduction needs more budget, scope `set_option maxHeartbeats` to a single declaration:

```lean
set_option maxHeartbeats 400000 in
theorem local_heartbeat_budget (n : Nat) : n + 0 = n := by
  simp only [Nat.add_zero]
```

### 6. `fail to show termination for ...`

When Lean cannot infer structural recursion (for example dividing by 2 or walking a computed list), either add `termination_by` + `decreasing_by omega`, rewrite as structural recursion on `List`/`Nat`, or pass an explicit `fuel : Nat` parameter:

```lean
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
```

## See also

- `lakeport docs proofs-opt-in` (ship without proofs, add laws later)
- `lakeport docs lean-string`
