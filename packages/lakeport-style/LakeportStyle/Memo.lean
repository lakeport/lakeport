import LakeportStyle.StyledView
/-!
# `LakeportStyle.Memo` — Kernel-Proved Pure View & Keyed-List Memoization (Doc 148 §2.1)

Exploits Lean 4's pure functional semantics, `Prop` erasure (`0` runtime bytes for coherence proofs),
and Perceus reference-counting sharing:

1. **`MemoCell α β f`:** Caches `(input : α)` and `(output : β)` alongside an erased proof
   `coherent : output = f input`. On a cache hit (`c.input = x`), `MemoCell.refresh` returns `c`
   directly (`0` heap allocations, pointer-identical reuse) while `MemoCell.refresh_get` proves
   observational equivalence `(c.refresh x).get = f x`.
2. **`MemoKeyedList α E F keyOf renderOne`:** Memoizes dynamic keyed lists (such as chat timelines
   or task boards). Uses an `O(1)` lockstep cursor with key-lookup fallback so unchanged rows reuse
   their exact cached `KeyedView E F` subtrees without invoking `renderOne`, while `refresh_views`
   proves `(m.refresh xs).views = xs.map (fun x => keyed (keyOf x) (renderOne x))`.

Pure `Init` + `LakeportStyle.StyledView` only — no `IO`, no `unsafe`, `0 sorryAx`.
-/
namespace LakeportStyle

/-! ## 1. `MemoCell` — Single-Subtree Proved Memoizer -/

/-- A pure memoization cell whose cached `output` is kernel-proved equal to `f input`.
    The `coherent` witness lives in `Prop` and erases to `0` bytes at runtime. -/
structure MemoCell (α β : Type) (f : α → β) where
  input : α
  output : β
  coherent : output = f input

namespace MemoCell

/-- Initialize a `MemoCell` by evaluating `f x` once. -/
def init (f : α → β) (x : α) : MemoCell α β f :=
  ⟨x, f x, rfl⟩

/-- Read the memoized output (`O(1)` field projection). -/
@[inline] def get (c : MemoCell α β f) : β :=
  c.output

theorem get_eq (c : MemoCell α β f) : c.get = f c.input :=
  c.coherent

/-- Refresh `c` for input `x`: returns `c` unchanged (`0` allocations) when `c.input = x`,
    otherwise evaluates `f x` once. -/
def refresh [DecidableEq α] (c : MemoCell α β f) (x : α) : MemoCell α β f :=
  if _h : c.input = x then
    c
  else
    ⟨x, f x, rfl⟩

/-- Cache hit returns the exact prior `MemoCell` value (`0` heap allocations). -/
theorem refresh_hit [DecidableEq α] (c : MemoCell α β f) {x : α} (h : c.input = x) :
    c.refresh x = c := by
  simp [refresh, h]

/-- Cache miss recomputes `f x`. -/
theorem refresh_miss [DecidableEq α] (c : MemoCell α β f) {x : α} (h : c.input ≠ x) :
    c.refresh x = ⟨x, f x, rfl⟩ := by
  simp [refresh, h]

@[simp] theorem refresh_input [DecidableEq α] (c : MemoCell α β f) (x : α) :
    (c.refresh x).input = x := by
  unfold refresh
  split
  · assumption
  · rfl

@[simp] theorem refresh_get [DecidableEq α] (c : MemoCell α β f) (x : α) :
    (c.refresh x).get = f x := by
  unfold refresh
  split
  · rename_i h
    rw [← h]
    exact c.coherent
  · rfl

end MemoCell

@[default_instance] instance {α E F : Type} {f : α → StyledView E F} :
    ToChildren (MemoCell α (StyledView E F) f) E F :=
  ⟨fun c => [(none, c.output)]⟩

@[default_instance] instance {α E F : Type} {f : α → List (KeyedView E F)} :
    ToChildren (MemoCell α (List (KeyedView E F)) f) E F :=
  ⟨fun c => c.output.map fun k => (some k.key, k.view)⟩

/-! ## 2. `MemoKeyedList` — Lockstep + Key-Matched Dynamic Row Memoizer -/

/-- Keyed row memoizer for dynamic lists: reuses cached `KeyedView E F` entries whenever an item's
    `DecidableEq` value matches its prior cached entry, with `coherent` erased at compile time. -/
structure MemoKeyedList (α E F : Type) (keyOf : α → Nat) (renderOne : α → StyledView E F) where
  entries : List (α × KeyedView E F)
  coherent : entries.map Prod.snd = entries.map (fun p => keyed (keyOf p.1) (renderOne p.1))

namespace MemoKeyedList

private theorem map_eq_iff_forall {β γ : Type} (xs : List β) (f g : β → γ) :
    xs.map f = xs.map g ↔ ∀ x ∈ xs, f x = g x := by
  induction xs with
  | nil => simp
  | cons hd tl ih =>
    simp only [List.map_cons, List.cons.injEq, List.mem_cons, forall_eq_or_imp]
    rw [ih]

/-- Empty memoized keyed list. -/
def empty {α E F : Type} (keyOf : α → Nat) (renderOne : α → StyledView E F) :
    MemoKeyedList α E F keyOf renderOne :=
  ⟨[], rfl⟩

/-- Initialize a `MemoKeyedList` from `xs`. -/
def init {α E F : Type} (keyOf : α → Nat) (renderOne : α → StyledView E F) (xs : List α) :
    MemoKeyedList α E F keyOf renderOne :=
  ⟨xs.map (fun x => (x, keyed (keyOf x) (renderOne x))), by
    rw [List.map_map, List.map_map]
    rfl⟩

/-- Project the cached `KeyedView` list. -/
def views {α E F : Type} {keyOf : α → Nat} {renderOne : α → StyledView E F}
    (m : MemoKeyedList α E F keyOf renderOne) : List (KeyedView E F) :=
  m.entries.map Prod.snd

theorem views_eq {α E F : Type} {keyOf : α → Nat} {renderOne : α → StyledView E F}
    (m : MemoKeyedList α E F keyOf renderOne) :
    m.views = (m.entries.map Prod.fst).map (fun x => keyed (keyOf x) (renderOne x)) := by
  unfold views
  rw [m.coherent, List.map_map]
  rfl

theorem entry_coherent {α E F : Type} {keyOf : α → Nat} {renderOne : α → StyledView E F}
    (m : MemoKeyedList α E F keyOf renderOne) {p : α × KeyedView E F} (hp : p ∈ m.entries) :
    p.2 = keyed (keyOf p.1) (renderOne p.1) :=
  (map_eq_iff_forall m.entries Prod.snd (fun q => keyed (keyOf q.1) (renderOne q.1))).mp m.coherent p hp

/-- Fallback scan matching both `keyOf` and full item equality `oldX = x`. -/
def findByKeyEq {α E F : Type} [DecidableEq α] (keyOf : α → Nat) (targetKey : Nat) (x : α) :
    List (α × KeyedView E F) → Option (KeyedView E F)
  | [] => none
  | (oldX, kv) :: rest =>
    if keyOf oldX == targetKey then
      if oldX = x then some kv else findByKeyEq keyOf targetKey x rest
    else
      findByKeyEq keyOf targetKey x rest

theorem findByKeyEq_mem {α E F : Type} [DecidableEq α] (keyOf : α → Nat) (targetKey : Nat) (x : α)
    (entries : List (α × KeyedView E F)) {kv : KeyedView E F}
    (h : findByKeyEq keyOf targetKey x entries = some kv) :
    (x, kv) ∈ entries := by
  induction entries with
  | nil => simp [findByKeyEq] at h
  | cons hd rest ih =>
    obtain ⟨oldX, oldKv⟩ := hd
    unfold findByKeyEq at h
    by_cases hk : (keyOf oldX == targetKey) = true
    · simp only [hk, ↓reduceIte] at h
      by_cases hx : oldX = x
      · simp only [hx, ↓reduceIte, Option.some.injEq] at h
        subst hx h
        exact List.mem_cons_self
      · simp only [hx, ↓reduceIte] at h
        exact List.mem_cons_of_mem _ (ih h)
    · simp only [hk] at h
      exact List.mem_cons_of_mem _ (ih h)

/-- Single-item refresh step: checks lockstep `cursor` head in `O(1)`, falling back to `findByKeyEq`
    on reorder/insert, and advancing `cursor` to `tail` on in-place edits so subsequent items stay aligned. -/
def refreshStep {α E F : Type} [DecidableEq α] (keyOf : α → Nat) (renderOne : α → StyledView E F)
    (all cursor : List (α × KeyedView E F)) (x : α) :
    (α × KeyedView E F) × List (α × KeyedView E F) :=
  match cursor with
  | (oldX, kv) :: tail =>
    if oldX = x then
      ((x, kv), tail)
    else
      match findByKeyEq keyOf (keyOf x) x all with
      | some kv' => ((x, kv'), cursor)
      | none => ((x, keyed (keyOf x) (renderOne x)), tail)
  | [] =>
    match findByKeyEq keyOf (keyOf x) x all with
    | some kv' => ((x, kv'), [])
    | none => ((x, keyed (keyOf x) (renderOne x)), [])

theorem refreshStep_fst {α E F : Type} [DecidableEq α] (keyOf : α → Nat) (renderOne : α → StyledView E F)
    (all cursor : List (α × KeyedView E F)) (x : α) :
    (refreshStep keyOf renderOne all cursor x).1.1 = x := by
  unfold refreshStep
  cases cursor with
  | nil =>
    cases findByKeyEq keyOf (keyOf x) x all <;> rfl
  | cons hd tail =>
    obtain ⟨oldX, kv⟩ := hd
    dsimp only
    split
    · rfl
    · cases findByKeyEq keyOf (keyOf x) x all <;> rfl

theorem refreshStep_spec {α E F : Type} [DecidableEq α] (keyOf : α → Nat) (renderOne : α → StyledView E F)
    (all cursor : List (α × KeyedView E F)) (x : α)
    (hall : ∀ p ∈ all, p.2 = keyed (keyOf p.1) (renderOne p.1))
    (hsub : ∀ p ∈ cursor, p ∈ all) :
    (refreshStep keyOf renderOne all cursor x).1.2 = keyed (keyOf x) (renderOne x) ∧
      (∀ p ∈ (refreshStep keyOf renderOne all cursor x).2, p ∈ all) := by
  unfold refreshStep
  cases cursor with
  | nil =>
    cases hf : findByKeyEq keyOf (keyOf x) x all with
    | none => exact ⟨rfl, by simp⟩
    | some kv' =>
      have hm := findByKeyEq_mem keyOf (keyOf x) x all hf
      exact ⟨hall (x, kv') hm, by simp⟩
  | cons hd tail =>
    obtain ⟨oldX, kv⟩ := hd
    have htail : ∀ p ∈ tail, p ∈ all := fun p hp => hsub p (List.mem_cons_of_mem _ hp)
    dsimp only
    by_cases heq : oldX = x
    · simp only [heq, ↓reduceIte]
      subst heq
      have hhd : (oldX, kv) ∈ all := hsub (oldX, kv) List.mem_cons_self
      exact ⟨hall (oldX, kv) hhd, htail⟩
    · simp only [heq, ↓reduceIte]
      cases hf : findByKeyEq keyOf (keyOf x) x all with
      | none => exact ⟨rfl, htail⟩
      | some kv' =>
        have hm := findByKeyEq_mem keyOf (keyOf x) x all hf
        exact ⟨hall (x, kv') hm, hsub⟩

/-- Tail-recursive list refresh loop into an `Array`. -/
def refreshGo {α E F : Type} [DecidableEq α] (keyOf : α → Nat) (renderOne : α → StyledView E F)
    (all cursor : List (α × KeyedView E F)) :
    List α → Array (α × KeyedView E F) → Array (α × KeyedView E F)
  | [], acc => acc
  | x :: xs, acc =>
    let step := refreshStep keyOf renderOne all cursor x
    refreshGo keyOf renderOne all step.2 xs (acc.push step.1)

/-- Pure non-accumulating specification of `refreshGo`. -/
def refreshList {α E F : Type} [DecidableEq α] (keyOf : α → Nat) (renderOne : α → StyledView E F)
    (all cursor : List (α × KeyedView E F)) : List α → List (α × KeyedView E F)
  | [] => []
  | x :: xs =>
    let step := refreshStep keyOf renderOne all cursor x
    step.1 :: refreshList keyOf renderOne all step.2 xs

theorem refreshGo_toList {α E F : Type} [DecidableEq α] (keyOf : α → Nat) (renderOne : α → StyledView E F)
    (all cursor : List (α × KeyedView E F)) (xs : List α) (acc : Array (α × KeyedView E F)) :
    (refreshGo keyOf renderOne all cursor xs acc).toList =
      acc.toList ++ refreshList keyOf renderOne all cursor xs := by
  induction xs generalizing cursor acc with
  | nil => simp [refreshGo, refreshList]
  | cons x rest ih =>
    simp [refreshGo, refreshList, ih]

theorem refreshList_fst {α E F : Type} [DecidableEq α] (keyOf : α → Nat) (renderOne : α → StyledView E F)
    (all cursor : List (α × KeyedView E F)) (xs : List α) :
    (refreshList keyOf renderOne all cursor xs).map Prod.fst = xs := by
  induction xs generalizing cursor with
  | nil => rfl
  | cons x rest ih =>
    simp [refreshList, refreshStep_fst, ih]

theorem refreshList_coherent {α E F : Type} [DecidableEq α] (keyOf : α → Nat) (renderOne : α → StyledView E F)
    (all cursor : List (α × KeyedView E F)) (xs : List α)
    (hall : ∀ p ∈ all, p.2 = keyed (keyOf p.1) (renderOne p.1))
    (hsub : ∀ p ∈ cursor, p ∈ all) :
    (refreshList keyOf renderOne all cursor xs).map Prod.snd =
      (refreshList keyOf renderOne all cursor xs).map (fun p => keyed (keyOf p.1) (renderOne p.1)) := by
  induction xs generalizing cursor with
  | nil => rfl
  | cons x rest ih =>
    simp only [refreshList, List.map_cons, List.cons.injEq]
    have ⟨hkv, hcur⟩ := refreshStep_spec keyOf renderOne all cursor x hall hsub
    have hfst := refreshStep_fst keyOf renderOne all cursor x
    refine ⟨?_, ih _ hcur⟩
    rw [hfst]
    exact hkv

/-- Refresh a `MemoKeyedList` for `xs`, reusing unchanged `KeyedView` subtrees in `O(1)` lockstep. -/
def refresh {α E F : Type} [DecidableEq α] {keyOf : α → Nat} {renderOne : α → StyledView E F}
    (m : MemoKeyedList α E F keyOf renderOne) (xs : List α) :
    MemoKeyedList α E F keyOf renderOne :=
  let arr := refreshGo keyOf renderOne m.entries m.entries xs #[]
  ⟨arr.toList, by
    rw [refreshGo_toList]
    simp only [List.nil_append]
    exact refreshList_coherent keyOf renderOne m.entries m.entries xs
      (fun p hp => m.entry_coherent hp) (fun _ hp => hp)⟩

@[simp] theorem refresh_items {α E F : Type} [DecidableEq α] {keyOf : α → Nat}
    {renderOne : α → StyledView E F} (m : MemoKeyedList α E F keyOf renderOne) (xs : List α) :
    (m.refresh xs).entries.map Prod.fst = xs := by
  simp [refresh, refreshGo_toList, refreshList_fst]

@[simp] theorem refresh_views {α E F : Type} [DecidableEq α] {keyOf : α → Nat}
    {renderOne : α → StyledView E F} (m : MemoKeyedList α E F keyOf renderOne) (xs : List α) :
    (m.refresh xs).views = xs.map (fun x => keyed (keyOf x) (renderOne x)) := by
  rw [views_eq, refresh_items]

end MemoKeyedList

@[default_instance] instance {α E F : Type} {keyOf : α → Nat} {renderOne : α → StyledView E F} :
    ToChildren (MemoKeyedList α E F keyOf renderOne) E F :=
  ⟨fun m => m.views.map fun k => (some k.key, k.view)⟩

end LakeportStyle
