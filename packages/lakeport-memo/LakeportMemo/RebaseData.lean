import LakeportMemo.Rebase
namespace Lakeport.Memo
open Signals
deriving instance DecidableEq for Entry

def cellEq (x y : Cell ds) : Bool := decide (x=y)
theorem cellEq_sound (same : cellEq x y = true) : x=y := by simpa [cellEq] using same
theorem cellEq_refl (x : Cell ds) : cellEq x x = true := by simp [cellEq]

def keeps (g g' : Graph ds) (e : Entry ds c) : Prop :=
  agreeOn g g' (e.handle.val :: e.footprint)
instance (g g' : Graph ds) (e : Entry ds c) : Decidable (keeps g g' e) :=
  inferInstanceAs (Decidable (agreeOn _ _ _))

def rawRebase (g g' : Graph ds) (C : Cache ds) : Cache ds :=
  C.filter (fun e => decide (keeps g g' e.2))

end Lakeport.Memo
