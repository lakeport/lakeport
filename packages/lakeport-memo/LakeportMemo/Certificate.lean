import LakeportSignals.Fuel

namespace Lakeport.Memo
open Signals

/-- Concrete executable observation: only the budget bound proof is erased. -/
inductive Erased (α : Type) where
  | done (outcome : Outcome α) (direct : List DirectObs)
      (footprint : List RawHandle) (remaining : Nat)
  | outOfFuel

def erase (r : Res α b) : Erased α :=
  match r with
  | .done o d f n _ => .done o d f n
  | .outOfFuel => .outOfFuel

theorem erase_injective (x y : Res α b) (h : erase x = erase y) : x = y := by
  cases x <;> cases y <;> simp_all [erase]

def Disjoint (F S : List RawHandle) : Prop := ∀ h ∈ F, h ∉ S

/-- Sufficient-resource certificate, independent of any memo evaluator. -/
def Cert (g : Graph ds) (R : CheckedRegistry ds ep) (h : TypedHandle c)
    (v : Val ds c) (F : List RawHandle) (cost need : Nat) : Prop :=
  ∀ S depth budget, Disjoint F S → need ≤ depth → cost ≤ budget →
    erase (valAt g R depth S h budget) =
      .done (.ok v) [] F (budget - cost)

/-- Closed first-order payload. No retained ReadM or continuation. -/
structure Entry (ds : DataDecls) (c : DataCode) where
  handle : TypedHandle c
  value : Val ds c
  footprint : List RawHandle
  cost : Nat
  need : Nat

abbrev Cache (ds : DataDecls) := List ((c : DataCode) × Entry ds c)

def EntryValid (g : Graph ds) (R : CheckedRegistry ds ep)
    (e : Entry ds c) : Prop :=
  (∃ data, g.lookup e.handle.val = some (.node data)) ∧
  Cert g R e.handle e.value e.footprint e.cost e.need

def CacheValid (g : Graph ds) (R : CheckedRegistry ds ep) (C : Cache ds) : Prop :=
  ∀ e ∈ C, EntryValid g R e.2

theorem empty_valid (g : Graph ds) (R : CheckedRegistry ds ep) :
    CacheValid g R [] := by simp [CacheValid]

theorem insert_valid {e : Entry ds c} (valid : CacheValid g R C) (ev : EntryValid g R e) :
    CacheValid g R (⟨c, e⟩ :: C) := by
  intro x hx
  rcases List.mem_cons.mp hx with h | h
  · subst x; exact ev
  · exact valid x h

theorem removal_valid (valid : CacheValid g R C)
    (sub : ∀ e ∈ C', e ∈ C) : CacheValid g R C' := by
  intro e he
  exact valid e (sub e he)

/-- Full typed key matching. The dependent equality transport is checked. -/
def lookup (h : TypedHandle c) : Cache ds → Option (Entry ds c)
  | [] => none
  | ⟨c', e⟩ :: tail =>
    if eqCode : c' = c then
      let e' : Entry ds c := eqCode ▸ e
      if e'.handle = h then some e' else lookup h tail
    else lookup h tail

theorem lookup_valid (valid : CacheValid g R C)
    (found : lookup h C = some e) : EntryValid g R e := by
  induction C with
  | nil => simp [lookup] at found
  | cons head tail ih =>
    rcases head with ⟨code, item⟩
    simp only [lookup] at found
    split at found
    · rename_i eqCode
      subst code
      split at found
      · cases found
        exact valid ⟨_, item⟩ (by simp)
      · exact ih (fun x hx => valid x (by simp [hx])) found
    · exact ih (fun x hx => valid x (by simp [hx])) found

theorem lookup_handle (found : lookup h C = some e) : e.handle = h := by
  induction C with
  | nil => simp [lookup] at found
  | cons head tail ih =>
    rcases head with ⟨code, item⟩
    simp only [lookup] at found
    split at found
    · rename_i eqCode
      subst code
      split at found
      · rename_i matched
        cases found
        exact matched
      · exact ih found
    · exact ih found

/-- Guard rejection is a cache miss, never an invented semantic result. -/
def eligible (e : Entry ds c) (S : List RawHandle) (depth budget : Nat) : Bool :=
  e.footprint.all (fun h => h ∉ S) && decide (e.need ≤ depth) && decide (e.cost ≤ budget)

theorem eligible_iff (e : Entry ds c) : eligible e S d b = true ↔
    Disjoint e.footprint S ∧ e.need ≤ d ∧ e.cost ≤ b := by
  simp [eligible, Disjoint, List.all_eq_true, and_assoc]

theorem hit_equation (valid : CacheValid g R C)
    (found : lookup h C = some e) (guard : eligible e S d b = true) :
    erase (valAt g R d S h b) =
      .done (.ok e.value) [] e.footprint (b - e.cost) := by
  obtain ⟨disjoint, depth, budget⟩ := (eligible_iff e).mp guard
  rw [← lookup_handle found]
  exact (lookup_valid valid found).2 S d b disjoint depth budget

/-- Erased equality still supplies the original semantic soundness theorem. -/
theorem certified_sound (cert : Cert g R h v F cost need)
    (disjoint : Disjoint F S) (depth : need ≤ d) (budget : cost ≤ b) :
    ValOf g R S h (.ok v) F := by
  have eqn := cert S d b disjoint depth budget
  cases result : valAt g R d S h b with
  | outOfFuel => simp [result, erase] at eqn
  | done outcome direct foot rem bound =>
    simp only [result, erase, Erased.done.injEq] at eqn
    rcases eqn with ⟨rfl, rfl, rfl, _⟩
    exact (valAt_sound g R d S _ h b (.ok v) [] _ rem bound result).2

end Lakeport.Memo
