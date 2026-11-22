import LakeportMemo.BoundedRefinement
namespace Lakeport.Memo.Bounded
open Signals

theorem body_preserves (P : Cache ds → Prop)
 (enter : {c : DataCode} → List RawHandle → TypedHandle c → (b : Nat) → Cache ds → Run ds (Val ds c) b)
 (preserves : ∀ c S (h : TypedHandle c) b C, P C → P (enter S h b C).cache) :
 ∀ b S α (p : ReadM ds α) C, P C → P (body enter S p b C).cache := by
 intro b
 induction b using Nat.strongRecOn with
 | ind b ih =>
   intro S α p C old
   cases p with
   | pure v => simpa [body] using old
   | @read c h next =>
     cases b with
     | zero => simpa [body] using old
     | succ b =>
       have child := preserves c S h b C old
       cases he : enter S h b C with
       | mk result cache need bodies hits =>
         simp only [he] at child
         cases hr : result with
         | outOfFuel => simpa [body,he,hr] using child
         | done out D F rem bound =>
           cases out with
           | fault err => simpa [body,he,hr] using child
           | ok v =>
             have tail := ih rem (by omega) S α (next v) cache child
             cases ht : body enter S (next v) rem cache with
             | mk result cache' need' bodies' hits' =>
               simp only [ht] at tail
               cases htr : result <;> simpa [body,he,hr,ht,htr] using tail

theorem node_preserves (P : Cache ds → Prop)
 (enter : {c : DataCode} → List RawHandle → TypedHandle c → (b : Nat) → Cache ds → Run ds (Val ds c) b)
 (preserves : ∀ c S (h : TypedHandle c) b C, P C → P (enter S h b C).cache)
 (old : P C) : P (node R enter S h data b C).cache := by
 cases b with
 | zero => exact old
 | succ b =>
   cases ha : activate R h data with
   | error err => simpa [node,ha] using old
   | ok p =>
     have result := body_preserves P enter preserves b (h.val::S) _ p C old
     cases hb : body enter (h.val::S) p b C with
     | mk r cache need bodies hits =>
       simp only [hb] at result
       cases hr : r <;> simpa [node,ha,hb,hr] using result

theorem pvalue_preserves (P : Cache ds → Prop) (insert : Packed ds → Cache ds → Cache ds)
 (insertion : ∀ e C, P C → P (insert e C)) (g : Graph ds) (R : CheckedRegistry ds ep) :
 ∀ d S c (h : TypedHandle c) b C, P C → P (pvalue insert g R d S h b C).cache := by
 intro d
 induction d using Nat.strongRecOn with
 | ind d ih =>
   have miss : ∀ S c (h : TypedHandle c) b C, P C → P (pvalue.miss insert g R d S h b C).cache := by
     intro S c h b C old
     unfold pvalue.miss
     split
     · exact old
     · split
       · exact old
       · split
         · exact old
         · exact old
         · split <;> exact old
         · rename_i data found
           split
           · exact old
           · rename_i depth
             have kept := node_preserves P
               (fun S h b C=>pvalue insert g R depth S h b C)
               (fun c S h b C old=>ih depth (by omega) S c h b C old)
               (R:=R) (S:=S) (h:=h) (data:=data) (b:=b) old
             cases hn : node R (fun S h b C=>pvalue insert g R depth S h b C) S h data b C with
             | mk result cache need bodies hits =>
               simp only [hn] at kept
               cases hr : result with
               | outOfFuel => simpa [hn,hr] using kept
               | done out D F rem bound =>
                 cases out with
                 | fault err => simpa [hn,hr] using kept
                 | ok v => simpa [hn,hr] using insertion ⟨c,⟨h,v,h.val::F,b-rem,need+1⟩⟩ cache kept
   intro S c h b C old
   unfold pvalue
   cases found : lookup h C with
   | none => simpa [found] using miss S c h b C old
   | some e =>
     by_cases guard : eligible e S d b=true
     · simpa [found,guard] using old
     · simpa [found,guard] using miss S c h b C old


theorem bvalue_correct (valid : CacheValid g R C) :
 ValueCorrect g R d S h b (bvalue L g R d S h b C) :=
 pvalue_correct (admit L) (fun e C x member=>admit_member member) g R d S _ h b C valid

theorem bvalue_within (old : Within L C) : Within L (bvalue L g R d S h b C).cache :=
 pvalue_preserves (Within L) (admit L) (fun e C old=>admit_within old) g R d S _ h b C old

theorem bvalue_unique (old : KeysUnique C) : KeysUnique (bvalue L g R d S h b C).cache :=
 pvalue_preserves KeysUnique (admit L) (fun e C old=>admit_unique old) g R d S _ h b C old

end Lakeport.Memo.Bounded
