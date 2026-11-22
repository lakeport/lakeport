import LakeportMemo.Certificate

namespace Lakeport.Memo
open Signals

def BodyCert (g : Graph ds) (R : CheckedRegistry ds ep) (p : ReadM ds α)
    (v : α) (D : List DirectObs) (F : List RawHandle) (cost need : Nat) : Prop :=
  ∀ S d b, Disjoint F S → need ≤ d → cost ≤ b →
    erase (runBody (fun S' h b' => valAt g R d S' h b') S p b) =
      .done (.ok v) D F (b - cost)

theorem cert_run (cert : Cert g R h v F cost need)
    (disjoint : Disjoint F S) (depth : need ≤ d) (budget : cost ≤ b) :
    valAt g R d S h b = .done (.ok v) [] F (b-cost) (Nat.sub_le _ _) := by
  apply erase_injective
  exact cert S d b disjoint depth budget

theorem bodyCert_run (cert : BodyCert g R p v D F cost need)
    (disjoint : Disjoint F S) (depth : need ≤ d) (budget : cost ≤ b) :
    runBody (fun S' h b' => valAt g R d S' h b') S p b =
      .done (.ok v) D F (b-cost) (Nat.sub_le _ _) := by
  apply erase_injective
  exact cert S d b disjoint depth budget

theorem body_pure_cert (g : Graph ds) (R : CheckedRegistry ds ep) (v : α) :
    BodyCert g R (.pure v) v [] [] 0 0 := by
  intro S d b _ _ _
  simp [runBody, erase]

theorem body_read_cert
    (child : Cert g R h v F cost need)
    (tail : BodyCert g R (next v) out D F' cost' need') :
    BodyCert g R (.read h next) out (.saw (observe h v) :: D)
      (F ++ F') (1 + cost + cost') (max need need') := by
  intro S d b disjoint depth budget
  have disj : Disjoint F S ∧ Disjoint F' S := by
    constructor
    · intro x hx; exact disjoint x (List.mem_append_left _ hx)
    · intro x hx; exact disjoint x (List.mem_append_right _ hx)
  obtain ⟨b', rfl⟩ : ∃ b', b = b'+1 := ⟨b-1, by omega⟩
  have childRun := cert_run child disj.1 (Nat.le_trans (Nat.le_max_left _ _) depth)
    (show cost ≤ b' by omega)
  have tailRun := bodyCert_run tail disj.2 (Nat.le_trans (Nat.le_max_right _ _) depth)
    (show cost' ≤ b' - cost by omega)
  simp only [runBody, childRun, tailRun, erase]
  congr 1 <;> omega

theorem node_cert {h : TypedHandle c} (good : resolve g.authority h.val c = .ok ())
    (found : g.lookup h.val = some (.node data))
    (active : activate R h data = .ok p)
    (body : BodyCert g R p v D F cost need)
    (rootAbsent : h.val ∉ F) :
    Cert g R h v (h.val :: F) (cost+1) (need+1) := by
  intro S d b disjoint depth budget
  have fresh : h.val ∉ S := disjoint h.val (by simp)
  have bodyDisj : Disjoint F (h.val :: S) := by
    intro x hx member
    rcases List.mem_cons.mp member with eq | member
    · subst x; exact rootAbsent hx
    · exact disjoint x (by simp [hx]) member
  obtain ⟨d', rfl⟩ : ∃ d', d = d'+1 := ⟨d-1, by omega⟩
  obtain ⟨b', rfl⟩ : ∃ b', b = b'+1 := ⟨b-1, by omega⟩
  have run := bodyCert_run body bodyDisj (show need ≤ d' by omega)
    (show cost ≤ b' by omega)
  unfold valAt
  simp only [ite_eq_right fresh, good, found, runNode, active, run, erase]
  congr 1 <;> omega

theorem source_cert {h : TypedHandle c}
    (good : resolve g.authority h.val c = .ok ())
    (found : g.lookup h.val = some (.source (some t))) (wt : WT ds c t) :
    Cert g R h ⟨t, wt⟩ [h.val] 0 0 := by
  intro S d b disjoint _ _
  have fresh : h.val ∉ S := disjoint h.val (by simp)
  simp [valAt, fresh, good, found, wt, erase]

end Lakeport.Memo
