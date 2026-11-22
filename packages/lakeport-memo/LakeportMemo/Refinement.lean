import LakeportMemo.Evaluator
import LakeportMemo.Composition
import LakeportMemo.Footprint

namespace Lakeport.Memo
open Signals

def ValueCorrect (g : Graph ds) (R : CheckedRegistry ds ep) (d : Nat)
    (S : List RawHandle) (h : TypedHandle c) (b : Nat) (r : Run ds (Val ds c) b) : Prop :=
  r.result = valAt g R d S h b ∧ CacheValid g R r.cache ∧
  ∀ v D F rem bound, r.result = .done (.ok v) D F rem bound →
    Cert g R h v F (b-rem) r.need

def BodyCorrect (g : Graph ds) (R : CheckedRegistry ds ep) (d : Nat)
    (S : List RawHandle) (p : ReadM ds α) (b : Nat) (r : Run ds α b) : Prop :=
  r.result = runBody (fun S' h b' => valAt g R d S' h b') S p b ∧
  CacheValid g R r.cache ∧
  ∀ v D F rem bound, r.result = .done (.ok v) D F rem bound →
    BodyCert g R p v D F (b-rem) r.need

theorem body_correct
    (enter : {c : DataCode} → List RawHandle → TypedHandle c →
      (budget : Nat) → Cache ds → Run ds (Val ds c) budget)
    (enterCorrect : ∀ c S (h : TypedHandle c) b C, CacheValid g R C →
      ValueCorrect g R d S h b (enter S h b C)) :
    ∀ b S α (p : ReadM ds α) C, CacheValid g R C →
      BodyCorrect g R d S p b (body enter S p b C) := by
  intro b
  induction b using Nat.strongRecOn with
  | ind b ih =>
    intro S α p C valid
    cases p with
    | pure v =>
      refine ⟨by simp [body, runBody], by simpa [body] using valid, ?_⟩
      intro v' D F rem bound done
      simp only [body, Res.done.injEq, Outcome.ok.injEq] at done
      rcases done with ⟨rfl, rfl, rfl, rfl⟩
      simpa [body] using body_pure_cert g R v
    | @read c h next =>
      cases b with
      | zero =>
        refine ⟨by simp [body, runBody], by simpa [body] using valid, ?_⟩
        intro v D F rem bound done
        simp [body] at done
      | succ b =>
        have child := enterCorrect c S h b C valid
        cases he : enter S h b C with
        | mk result cache need bodies hits =>
          simp only [he] at child
          rcases child with ⟨childEq, childValid, childCert⟩
          cases hr : result with
          | outOfFuel =>
            refine ⟨?_, by simpa [body, he, hr] using childValid, ?_⟩
            · simp [body, he, hr, runBody, ← childEq]
            · intro v D F rem bound done; simp [body, he, hr] at done
          | done out D F rem bound =>
            cases out with
            | fault err =>
              refine ⟨?_, by simpa [body, he, hr] using childValid, ?_⟩
              · simp [body, he, hr, runBody, ← childEq]
              · intro v D' F' rem' bound' done; simp [body, he, hr] at done
            | ok v =>
              have tail := ih rem (by omega) S α (next v) cache childValid
              cases ht : body enter S (next v) rem cache with
              | mk tailResult tailCache tailNeed tailBodies tailHits =>
                simp only [ht] at tail
                rcases tail with ⟨tailEq, tailValid, tailCert⟩
                cases htr : tailResult with
                | outOfFuel =>
                  refine ⟨?_, by simpa [body, he, hr, ht, htr] using tailValid, ?_⟩
                  · simp [body, he, hr, ht, htr, runBody, ← childEq, ← tailEq]
                  · intro v' D' F' rem' bound' done
                    simp [body, he, hr, ht, htr] at done
                | done tailOut tailD tailF tailRem tailBound =>
                  refine ⟨?_, by simpa [body, he, hr, ht, htr] using tailValid, ?_⟩
                  · simp [body, he, hr, ht, htr, runBody, ← childEq, ← tailEq]
                  · intro v' D' F' rem' bound' done
                    simp only [body, he, hr, ht, htr, Res.done.injEq] at done
                    cases tailOut with
                    | fault err => simp at done
                    | ok out =>
                      rcases done with ⟨outEq, rfl, rfl, rfl⟩
                      cases outEq
                      have cc := childCert v D F rem bound hr
                      have tc := tailCert v' tailD tailF tailRem tailBound htr
                      have composed := body_read_cert cc tc
                      have costEq : 1 + (b-rem) + (rem-tailRem) = b+1-tailRem := by omega
                      simpa only [costEq, body, he, hr, ht, htr] using composed

theorem node_correct {h : TypedHandle c}
    (good : resolve g.authority h.val c = .ok ())
    (found : g.lookup h.val = some (.node data))
    (enter : {c : DataCode} → List RawHandle → TypedHandle c →
      (budget : Nat) → Cache ds → Run ds (Val ds c) budget)
    (enterCorrect : ∀ c S (h : TypedHandle c) b C, CacheValid g R C →
      ValueCorrect g R d S h b (enter S h b C)) (valid : CacheValid g R C) :
    let r := node R enter S h data b C
    r.result = runNode R (fun S' h b' => valAt g R d S' h b') S h data b ∧
    CacheValid g R r.cache ∧
    ∀ v D F rem bound, r.result = .done (.ok v) D F rem bound →
      Cert g R h v (h.val :: F) (b-rem) (r.need+1) := by
  cases b with
  | zero =>
    refine ⟨rfl, valid, ?_⟩
    intro v D F rem bound done; simp [node] at done
  | succ b =>
    cases ha : activate R h data with
    | error err =>
      refine ⟨by simp [node, runNode, ha], by simpa [node, ha] using valid, ?_⟩
      intro v D F rem bound done; simp [node, ha] at done
    | ok p =>
      have bc := body_correct enter enterCorrect b (h.val :: S) _ p C valid
      cases hb : body enter (h.val :: S) p b C with
      | mk result cache need bodies hits =>
        simp only [hb] at bc
        rcases bc with ⟨bodyEq, bodyValid, bodyCert⟩
        cases hr : result with
        | outOfFuel =>
          refine ⟨?_, by simpa [node, ha, hb, hr] using bodyValid, ?_⟩
          · simp [node, runNode, ha, hb, hr, ← bodyEq]
          · intro v D F rem bound done; simp [node, ha, hb, hr] at done
        | done out D F rem bound =>
          refine ⟨?_, by simpa [node, ha, hb, hr] using bodyValid, ?_⟩
          · simp [node, runNode, ha, hb, hr, ← bodyEq]
          · intro v D' F' rem' bound' done
            simp only [node, ha, hb, hr, Res.done.injEq] at done
            rcases done with ⟨rfl, rfl, rfl, rfl⟩
            have bodyRun : runBody (fun S' h b' => valAt g R d S' h b')
                (h.val :: S) p b = .done (.ok v) D F rem bound := bodyEq.symm.trans hr
            have semantic := runBody_sound g R _
              (fun c S h b out D F rem bound run =>
                (valAt_sound g R d S c h b out D F rem bound run).2)
              b (h.val :: S) _ p (.ok v) D F rem bound bodyRun
            have disjoint := body_success_disjoint semantic
            have absent : h.val ∉ F := by
              intro member; exact disjoint h.val member (by simp)
            have cert := node_cert good found ha (bodyCert v D F rem bound hr) absent
            have costEq : b-rem+1 = b+1-rem := by omega
            simpa only [node, ha, hb, hr, costEq] using cert

theorem value_correct (g : Graph ds) (R : CheckedRegistry ds ep) :
    ∀ d S c (h : TypedHandle c) b C, CacheValid g R C →
      ValueCorrect g R d S h b (value g R d S h b C) := by
  intro d
  induction d using Nat.strongRecOn with
  | ind d ih =>
    have missCorrect : ∀ S c (h : TypedHandle c) b C, CacheValid g R C →
        ValueCorrect g R d S h b (value.miss g R d S h b C) := by
      intro S c h b C valid
      unfold value.miss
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
                  (fun S' h' b' C' => value g R d S' h' b' C')
                  (fun c S h b C valid => ih d (by omega) S c h b C valid)
                  (S := S) (b := b) valid
                cases hn : node R (fun S' h' b' C' => value g R d S' h' b' C')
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
                      · simpa [hg, hf, hn, hr] using insert_valid nodeValid ⟨⟨data, hf⟩, cert⟩
                      · intro v' D' F' rem' bound' done
                        simp only [hg, hf, hn, hr, Res.done.injEq, Outcome.ok.injEq] at done
                        rcases done with ⟨rfl, rfl, rfl, rfl⟩
                        simpa only [hg, hf, hn, hr] using cert
    intro S c h b C valid
    unfold value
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

theorem value_erased (valid : CacheValid g R C) :
    erase (value g R d S h b C).result = erase (valAt g R d S h b) :=
  congrArg erase (value_correct g R d S _ h b C valid).1

theorem value_sound (valid : CacheValid g R C)
    (done : (value g R d S h b C).result = .done out D F rem bound) :
    D = [] ∧ ValOf g R S h out F :=
  valAt_sound g R d S _ h b out D F rem bound
    ((value_correct g R d S _ h b C valid).1.symm.trans done)

theorem removal_same_result (valid : CacheValid g R C)
    (sub : ∀ e ∈ C', e ∈ C) :
    (value g R d S h b C').result = (value g R d S h b C).result :=
  (value_correct g R d S _ h b C' (removal_valid valid sub)).1.trans
    (value_correct g R d S _ h b C valid).1.symm

end Lakeport.Memo
