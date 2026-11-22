import LakeportMemo.Rebase
namespace Lakeport.Memo
open Signals

theorem runBody_success_frame
    (enter enter' : {c : DataCode} → List RawHandle → TypedHandle c →
      (b : Nat) → Res (Val ds c) b)
    (childFrame : ∀ c S (h : TypedHandle c) b v D F rem bound,
      enter S h b = .done (.ok v) D F rem bound → FrameOn g g' R F →
      enter' S h b = .done (.ok v) D F rem bound) :
    ∀ b S α (p : ReadM ds α) v D F rem bound,
      runBody enter S p b = .done (.ok v) D F rem bound →
      FrameOn g g' R F → runBody enter' S p b = .done (.ok v) D F rem bound := by
  intro b
  induction b using Nat.strongRecOn with
  | ind b ih =>
    intro S α p v D F rem bound done frame
    cases p with
    | pure value => simpa only [runBody] using done
    | @read c h next =>
      cases b with
      | zero => simp [runBody] at done
      | succ b =>
        cases hc : enter S h b with
        | outOfFuel => simp [runBody,hc] at done
        | done out rd rf rr rb =>
          cases out with
          | fault err => simp [runBody,hc] at done
          | ok value =>
            cases ht : runBody enter S (next value) rr with
            | outOfFuel => simp [runBody,hc,ht] at done
            | done out td tf tr tb =>
              simp only [runBody,hc,ht,Res.done.injEq] at done
              rcases done with ⟨rfl,rfl,rfl,rfl⟩
              have cf := childFrame c S h b value rd rf rr rb hc
                (fun x hx => frame x (List.mem_append_left _ hx))
              have tail := ih rr (by omega) S α (next value) v td tf tr tb ht
                (fun x hx => frame x (List.mem_append_right _ hx))
              simp [runBody,cf,tail]

theorem runNode_success_frame
    (enter enter' : {c : DataCode} → List RawHandle → TypedHandle c →
      (b : Nat) → Res (Val ds c) b)
    (childFrame : ∀ c S (h : TypedHandle c) b v D F rem bound,
      enter S h b = .done (.ok v) D F rem bound → FrameOn g g' R F →
      enter' S h b = .done (.ok v) D F rem bound)
    (done : runNode R enter S h data b = .done (.ok v) D F rem bound)
    (frame : FrameOn g g' R F) :
    runNode R enter' S h data b = .done (.ok v) D F rem bound := by
  cases b with
  | zero => simp [runNode] at done
  | succ b =>
    cases ha : activate R h data with
    | error err => simp [runNode,ha] at done
    | ok p =>
      cases hb : runBody enter (h.val::S) p b with
      | outOfFuel => simp [runNode,ha,hb] at done
      | done out D' F' rem' bound' =>
        simp only [runNode,ha,hb,Res.done.injEq] at done
        rcases done with ⟨rfl,rfl,rfl,rfl⟩
        have transferred := runBody_success_frame enter enter' childFrame b
          (h.val::S) _ p v D' F' rem' bound' hb frame
        simp [runNode,ha,transferred]

theorem valAt_success_frame (g g' : Graph ds) (R : CheckedRegistry ds ep) :
    ∀ d S c (h : TypedHandle c) b v D F rem bound,
      valAt g R d S h b = .done (.ok v) D F rem bound →
      FrameOn g g' R F → valAt g' R d S h b = .done (.ok v) D F rem bound := by
  intro d
  induction d using Nat.strongRecOn with
  | ind d ih =>
    intro S c h b v D F rem bound done frame
    unfold valAt at done
    split at done
    · simp at done
    · rename_i fresh
      split at done
      · simp at done
      · rename_i good
        split at done
        · simp at done
        · simp at done
        · rename_i term found
          split at done
          · rename_i wt
            cases done
            have root := frame h.val (by simp)
            unfold valAt
            simp [fresh,← root.2 c,good,← root.1,found,wt]
          · simp at done
        · rename_i data found
          split at done
          · simp at done
          · rename_i depth
            split at done
            · simp at done
            · rename_i out direct foot remaining bounded run
              cases done
              have root := frame h.val (by simp)
              have transferred := runNode_success_frame
                (fun S' h' b' => valAt g R depth S' h' b')
                (fun S' h' b' => valAt g' R depth S' h' b')
                (fun c S h b v D F rem bound done frame =>
                  ih depth (by omega) S c h b v D F rem bound done frame)
                run (fun x hx => frame x (List.mem_cons_of_mem _ hx))
              unfold valAt
              simp [fresh,← root.2 c,good,← root.1,found,transferred]

end Lakeport.Memo
