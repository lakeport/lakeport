import LakeportMemo.Targets

namespace Lakeport.Memo
open Signals

deriving instance DecidableEq for Except
deriving instance DecidableEq for NodeInstance
deriving instance DecidableEq for Cell

/-- The output-code check is last, after all authority admission checks. -/
theorem resolve_via_own (a : Authority) (h : RawHandle) (c : DataCode) :
    resolve a h c = match resolve a h h.outputCode with
      | .error err => .error err
      | .ok _ => if h.outputCode = c then .ok () else .error .outputCode := by
  by_cases hg : h.graphEpoch = a.graphEpoch <;>
    by_cases hm : h.moduleEpoch = a.moduleEpoch <;>
    by_cases hn : h.namespaceId = a.namespaceId <;>
    by_cases hi : h ∈ a.issued <;>
    by_cases hd : h ∈ a.disposed <;>
    simp [resolve, hg, hm, hn, hi, hd] <;> split <;> rfl

theorem resolve_eq_all_of_eq_own (a a' : Authority) (h : RawHandle)
    (same : resolve a h h.outputCode = resolve a' h h.outputCode) :
    ∀ c, resolve a h c = resolve a' h c := by
  intro c
  rw [resolve_via_own a h c, resolve_via_own a' h c, same]

def agreeAt (g g' : Graph ds) (h : RawHandle) : Prop :=
  g.lookup h = g'.lookup h ∧
  resolve g.authority h h.outputCode = resolve g'.authority h h.outputCode

instance (g g' : Graph ds) (h : RawHandle) : Decidable (agreeAt g g' h) :=
  inferInstanceAs (Decidable (_ ∧ _))

def agreeOn (g g' : Graph ds) (F : List RawHandle) : Prop :=
  ∀ h ∈ F, agreeAt g g' h

instance (g g' : Graph ds) (F : List RawHandle) : Decidable (agreeOn g g' F) :=
  inferInstanceAs (Decidable (∀ h ∈ F, agreeAt g g' h))

theorem agreeOn_sound (same : agreeOn g g' F) : FrameOn g g' R F := by
  intro h member
  exact ⟨(same h member).1, resolve_eq_all_of_eq_own _ _ h (same h member).2⟩

theorem agreeOn_refl (g : Graph ds) (F : List RawHandle) : agreeOn g g F := by
  intro h _; exact ⟨rfl,rfl⟩

end Lakeport.Memo
