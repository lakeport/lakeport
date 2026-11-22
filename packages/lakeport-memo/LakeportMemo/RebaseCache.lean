import LakeportMemo.RebaseData
import LakeportMemo.RebaseFrame
namespace Lakeport.Memo
open Signals

theorem cert_rebase (cert : Cert g R h v F cost need)
    (same : agreeOn g g' F) : Cert g' R h v F cost need := by
  intro S d b disjoint depth budget
  have run := cert_run cert disjoint depth budget
  exact congrArg erase (valAt_success_frame g g' R d S _ h b v [] F
    (b-cost) (Nat.sub_le _ _) run (agreeOn_sound same))

theorem entryValid_rebase (valid : EntryValid g R e) (keep : keeps g g' e) :
    EntryValid g' R e := by
  obtain ⟨⟨data,found⟩,cert⟩ := valid
  constructor
  · exact ⟨data, ((keep e.handle.val (by simp)).1.symm.trans found)⟩
  · exact cert_rebase cert (fun h hh => keep h (List.mem_cons_of_mem _ hh))

theorem rebase_member_iff : e ∈ rawRebase g g' C ↔ e ∈ C ∧ keeps g g' e.2 := by
  simp [rawRebase]

theorem rebase_sublist (g g' : Graph ds) (C : Cache ds) :
    (rawRebase g g' C).Sublist C := List.filter_sublist

theorem rebase_valid (valid : CacheValid g R C) :
    CacheValid g' R (rawRebase g g' C) := by
  intro e member
  obtain ⟨old,kept⟩ := rebase_member_iff.mp member
  exact entryValid_rebase (valid e old) kept

theorem rebase_identity (g : Graph ds) (C : Cache ds) : rawRebase g g C = C := by
  apply List.filter_eq_self.mpr
  intro e _
  exact decide_eq_true (agreeOn_refl g _)

/-- Trusted typed callers carry the invariant; this is not a decoder boundary. -/
def ValidCache (g : Graph ds) (R : CheckedRegistry ds ep) :=
  {C : Cache ds // CacheValid g R C}

def rebase (g' : Graph ds) (C : ValidCache g R) : ValidCache g' R :=
  ⟨rawRebase g g' C.val,rebase_valid C.property⟩

theorem rebase_value_exact (C : ValidCache g R) :
    (value g' R d S h b (rebase g' C).val).result = valAt g' R d S h b :=
  (value_correct g' R d S _ h b _ (rebase g' C).property).1

theorem rebase_targets_exact (C : ValidCache g R) :
    (targets g' R d S ts b (rebase g' C).val).result = referenceTargets g' R d S ts b :=
  (targets_correct (rebase g' C).property).1

end Lakeport.Memo
