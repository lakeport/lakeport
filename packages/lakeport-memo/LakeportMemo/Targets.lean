import LakeportMemo.Refinement

namespace Lakeport.Memo
open Signals
abbrev Target := (c : DataCode) × TypedHandle c

/-- Ordered demands; no extra body-read charge is introduced by this API. -/
def targets (g : Graph ds) (R : CheckedRegistry ds ep) (d : Nat) (S : List RawHandle) :
    List Target → (b : Nat) → Cache ds → Run ds (List Observation) b
  | [], b, C => ⟨.done (.ok []) [] [] b (Nat.le_refl _), C, 0, 0, 0⟩
  | ⟨_, h⟩ :: rest, b, C =>
    let head := value g R d S h b C
    match head.result with
    | .outOfFuel => ⟨.outOfFuel, head.cache, 0, head.bodies, head.hits⟩
    | .done (.fault err) _ F rem bound =>
      ⟨.done (.fault err) [] F rem bound, head.cache, 0, head.bodies, head.hits⟩
    | .done (.ok v) _ F rem bound =>
      let tail := targets g R d S rest rem head.cache
      match tail.result with
      | .outOfFuel => ⟨.outOfFuel, tail.cache, 0, head.bodies+tail.bodies, head.hits+tail.hits⟩
      | .done out _ F' rem' bound' =>
        let out' := match out with
          | .fault err => .fault err
          | .ok vs => .ok (observe h v :: vs)
        ⟨.done out' [] (F++F') rem' (by omega), tail.cache, 0,
          head.bodies+tail.bodies, head.hits+tail.hits⟩

def referenceTargets (g : Graph ds) (R : CheckedRegistry ds ep) (d : Nat)
    (S : List RawHandle) : List Target → (b : Nat) → Res (List Observation) b
  | [], b => .done (.ok []) [] [] b (Nat.le_refl _)
  | ⟨_, h⟩ :: rest, b =>
    match valAt g R d S h b with
    | .outOfFuel => .outOfFuel
    | .done (.fault err) _ F rem bound => .done (.fault err) [] F rem bound
    | .done (.ok v) _ F rem bound =>
      match referenceTargets g R d S rest rem with
      | .outOfFuel => .outOfFuel
      | .done out _ F' rem' bound' =>
        let out' := match out with
          | .fault err => .fault err
          | .ok vs => .ok (observe h v :: vs)
        .done out' [] (F++F') rem' (by omega)

theorem targets_correct (valid : CacheValid g R C) :
    (targets g R d S ts b C).result = referenceTargets g R d S ts b ∧
    CacheValid g R (targets g R d S ts b C).cache := by
  induction ts generalizing b C with
  | nil => exact ⟨rfl, valid⟩
  | cons target rest ih =>
    rcases target with ⟨c, h⟩
    have hc := value_correct g R d S c h b C valid
    cases hv : value g R d S h b C with
    | mk result cache need bodies hits =>
      simp only [hv] at hc
      rcases hc with ⟨headEq, headValid, _⟩
      cases hr : result with
      | outOfFuel =>
        constructor
        · simp [targets, referenceTargets, hv, hr, ← headEq]
        · simpa [targets, hv, hr] using headValid
      | done out D F rem bound =>
        cases out with
        | fault err =>
          constructor
          · simp [targets, referenceTargets, hv, hr, ← headEq]
          · simpa [targets, hv, hr] using headValid
        | ok v =>
          have tc := ih (b := rem) (C := cache) headValid
          cases ht : targets g R d S rest rem cache with
          | mk tr cache' need' bodies' hits' =>
            simp only [ht] at tc
            cases htr : tr with
            | outOfFuel =>
              constructor
              · simp [targets, referenceTargets, hv, hr, ht, htr, ← headEq, ← tc.1]
              · simpa [targets, hv, hr, ht, htr] using tc.2
            | done out' D' F' rem' bound' =>
              constructor
              · simp [targets, referenceTargets, hv, hr, ht, htr, ← headEq, ← tc.1]
              · simpa [targets, hv, hr, ht, htr] using tc.2

end Lakeport.Memo
