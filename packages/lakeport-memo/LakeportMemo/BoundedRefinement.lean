import LakeportMemo.BoundedEvaluator
import LakeportMemo.BoundedPolicy
namespace Lakeport.Memo.Bounded
open Signals

theorem insertion_valid {insert : Packed ds → Cache ds → Cache ds} {e : Packed ds}
 (conservative : ∀ e C x, x∈insert e C → x=e ∨ x∈C)
 (valid : CacheValid g R C) (entry : EntryValid g R e.2) : CacheValid g R (insert e C) := by
 intro x member
 rcases conservative e C x member with rfl | member
 · exact entry
 · exact valid x member

theorem pvalue_correct (insert : Packed ds → Cache ds → Cache ds)
    (conservative : ∀ e C x, x∈insert e C → x=e ∨ x∈C) (g : Graph ds) (R : CheckedRegistry ds ep) :
    ∀ d S c (h : TypedHandle c) b C, CacheValid g R C →
      ValueCorrect g R d S h b (pvalue insert g R d S h b C) := by
  intro d
  induction d using Nat.strongRecOn with
  | ind d ih =>
    have missCorrect : ∀ S c (h : TypedHandle c) b C, CacheValid g R C →
        ValueCorrect g R d S h b (pvalue.miss insert g R d S h b C) := by
      intro S c h b C valid
      unfold pvalue.miss
      split
      · rename_i seen
        refine ⟨by simp [valAt, seen], valid, ?_⟩
        intro v D F rem bound done; simp at done
      · rename_i fresh
        cases hg : resolve g.authority h.val c with
        | error err =>
          refine ⟨by simp [valAt, fresh, hg], valid, ?_⟩
          intro v D F rem bound done; simp [hg] at done
        | ok resolved =>
          cases resolved
          cases hf : g.lookup h.val with
          | none =>
            refine ⟨by simp [valAt, fresh, hg, hf], valid, ?_⟩
            intro v D F rem bound done; simp [hg, hf] at done
          | some cell =>
            cases cell with
            | source term =>
              cases term with
              | none =>
                refine ⟨by simp [valAt, fresh, hg, hf], valid, ?_⟩
                intro v D F rem bound done; simp [hg, hf] at done
              | some t =>
                by_cases wt : WT ds c t
                · refine ⟨by simp [valAt, fresh, hg, hf, wt], by simpa [hg, hf, wt] using valid, ?_⟩
                  intro v D F rem bound done
                  simp only [hg, hf, dite_eq_left wt, Res.done.injEq, Outcome.ok.injEq] at done
                  rcases done with ⟨rfl, rfl, rfl, rfl⟩
                  simpa [wt] using (source_cert (R := R) hg hf wt)
                · refine ⟨by simp [valAt, fresh, hg, hf, wt], by simpa [hg, hf, wt] using valid, ?_⟩
                  intro v D F rem bound done; simp [hg, hf, wt] at done
            | node data =>
              cases d with
              | zero =>
                refine ⟨by simp [valAt, fresh, hg, hf], valid, ?_⟩
                intro v D F rem bound done; simp [hg, hf] at done
              | succ d =>
                have nc := node_correct hg hf
                  (fun S' h' b' C' => pvalue insert g R d S' h' b' C')
                  (fun c S h b C valid => ih d (by omega) S c h b C valid)
                  (S := S) (b := b) valid
                cases hn : node R (fun S' h' b' C' => pvalue insert g R d S' h' b' C')
                    S h data b C with
                | mk result cache need bodies hits =>
                  simp only [hn] at nc
                  rcases nc with ⟨nodeEq, nodeValid, nodeCert⟩
                  cases hr : result with
                  | outOfFuel =>
                    refine ⟨?_, ?_, ?_⟩
                    · rw [valAt]; simp [fresh, hg, hf, hn, hr, ← nodeEq]
                    · simpa [hg, hf, hn, hr] using nodeValid
                    · intro v D F rem bound done; simp [hg, hf, hn, hr] at done
                  | done out D F rem bound =>
                    cases out with
                    | fault err =>
                      refine ⟨?_, ?_, ?_⟩
                      · rw [valAt]; simp [fresh, hg, hf, hn, hr, ← nodeEq]
                      · simpa [hg, hf, hn, hr] using nodeValid
                      · intro v D' F' rem' bound' done; simp [hg, hf, hn, hr] at done
                    | ok v =>
                      have cert := nodeCert v D F rem bound hr
                      refine ⟨?_, ?_, ?_⟩
                      · rw [valAt]; simp [fresh, hg, hf, hn, hr, ← nodeEq]
                      · simpa [hg, hf, hn, hr] using insertion_valid conservative nodeValid ⟨⟨data, hf⟩, cert⟩
                      · intro v' D' F' rem' bound' done
                        simp only [hg, hf, hn, hr, Res.done.injEq, Outcome.ok.injEq] at done
                        rcases done with ⟨rfl, rfl, rfl, rfl⟩
                        simpa only [hg, hf, hn, hr] using cert
    intro S c h b C valid
    unfold pvalue
    cases found : lookup h C with
    | none => simpa [found] using missCorrect S c h b C valid
    | some e =>
      by_cases guard : eligible e S d b = true
      · simp only [found, guard, Bool.true_eq, ite_true]
        have cert := (lookup_valid valid found).2
        have handleEq := lookup_handle found
        refine ⟨?_, valid, ?_⟩
        · apply erase_injective
          exact (hit_equation valid found guard).symm
        · intro v D F rem bound done
          simp only [Res.done.injEq, Outcome.ok.injEq] at done
          rcases done with ⟨rfl, rfl, rfl, rfl⟩
          have costBound := ((eligible_iff e).mp guard).2.2
          have costEq : b - (b - e.cost) = e.cost := by omega
          simpa only [costEq, handleEq] using cert
      · simpa [found, guard] using missCorrect S c h b C valid

end Lakeport.Memo.Bounded
