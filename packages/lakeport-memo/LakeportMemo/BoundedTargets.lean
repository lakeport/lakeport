import LakeportMemo.BoundedInvariant
import LakeportMemo.BoundedTargetData
namespace Lakeport.Memo.Bounded
open Signals
/-- Ordered demands; no extra body-read charge is introduced by this API. -/

theorem ptargets_correct (insert : Packed ds → Cache ds → Cache ds)
 (conservative : ∀ e C x, x∈insert e C → x=e ∨ x∈C) (valid : CacheValid g R C) :
    (ptargets insert g R d S ts b C).result = referenceTargets g R d S ts b ∧
    CacheValid g R (ptargets insert g R d S ts b C).cache := by
  induction ts generalizing b C with
  | nil => exact ⟨rfl, valid⟩
  | cons target rest ih =>
    rcases target with ⟨c, h⟩
    have hc := pvalue_correct insert conservative g R d S c h b C valid
    cases hv : pvalue insert g R d S h b C with
    | mk result cache need bodies hits =>
      simp only [hv] at hc
      rcases hc with ⟨headEq, headValid, _⟩
      cases hr : result with
      | outOfFuel =>
        constructor
        · simp [ptargets, referenceTargets, hv, hr, ← headEq]
        · simpa [ptargets, hv, hr] using headValid
      | done out D F rem bound =>
        cases out with
        | fault err =>
          constructor
          · simp [ptargets, referenceTargets, hv, hr, ← headEq]
          · simpa [ptargets, hv, hr] using headValid
        | ok v =>
          have tc := ih (b := rem) (C := cache) headValid
          cases ht : ptargets insert g R d S rest rem cache with
          | mk tr cache' need' bodies' hits' =>
            simp only [ht] at tc
            cases htr : tr with
            | outOfFuel =>
              constructor
              · simp [ptargets, referenceTargets, hv, hr, ht, htr, ← headEq, ← tc.1]
              · simpa [ptargets, hv, hr, ht, htr] using tc.2
            | done out' D' F' rem' bound' =>
              constructor
              · cases out' <;> simp [ptargets, referenceTargets, hv, hr, ht, htr, ← headEq, ← tc.1]
              · simpa [ptargets, hv, hr, ht, htr] using tc.2


theorem ptargets_preserves (P : Cache ds → Prop) (insert : Packed ds → Cache ds → Cache ds)
 (insertion : ∀ e C, P C → P (insert e C)) (old : P C) :
 P (ptargets insert g R d S ts b C).cache := by
 induction ts generalizing b C with
 | nil => exact old
 | cons target rest ih =>
   rcases target with ⟨c,h⟩
   have head := pvalue_preserves P insert insertion g R d S c h b C old
   cases hv : pvalue insert g R d S h b C with
   | mk result cache need bodies hits =>
     simp only [hv] at head
     cases hr : result with
     | outOfFuel => simpa [ptargets,hv,hr] using head
     | done out D F rem bound =>
       cases out with
       | fault err => simpa [ptargets,hv,hr] using head
       | ok v =>
         have tail := ih (b:=rem) (C:=cache) head
         cases ht : ptargets insert g R d S rest rem cache with
         | mk tr cache' need' bodies' hits' =>
           simp only [ht] at tail
           cases htr : tr <;> simpa [ptargets,hv,hr,ht,htr] using tail


theorem btargets_correct (valid : CacheValid g R C) :
 (btargets L g R d S ts b C).result=referenceTargets g R d S ts b ∧
 CacheValid g R (btargets L g R d S ts b C).cache :=
 ptargets_correct (admit L) (fun _ _ _ member=>admit_member member) valid

theorem btargets_within (old : Within L C) : Within L (btargets L g R d S ts b C).cache :=
 ptargets_preserves (Within L) (admit L) (fun _ _ old=>admit_within old) old

theorem btargets_unique (old : KeysUnique C) : KeysUnique (btargets L g R d S ts b C).cache :=
 ptargets_preserves KeysUnique (admit L) (fun _ _ old=>admit_unique old) old

theorem rebase_bvalue_exact (valid : CacheValid g R C) :
 (bvalue L g' R d S h b (rawRebase g g' C)).result=valAt g' R d S h b :=
 (bvalue_correct (rebase_valid valid)).1

theorem rebase_btargets_exact (valid : CacheValid g R C) :
 (btargets L g' R d S ts b (rawRebase g g' C)).result=referenceTargets g' R d S ts b :=
 (btargets_correct (rebase_valid valid)).1

end Lakeport.Memo.Bounded
