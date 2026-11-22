import LakeportMemo.Certificate

namespace Lakeport.Memo
open Signals

def SuccessDisjoint (S : List RawHandle) : Judg ds → Prop
  | .val _ (.ok _) F => Disjoint F S
  | .node h _ (.ok _) _ F => Disjoint F (h.val :: S)
  | .body _ (.ok _) _ F => Disjoint F S
  | _ => True

/-- Success cannot have demanded any member of its active stack. -/
theorem success_disjoint (ev : Ev g R S j) : SuccessDisjoint S j := by
  induction ev with
  | val_cycle => trivial
  | val_resolution => trivial
  | val_missing => trivial
  | val_unavailable => trivial
  | val_illTyped => trivial
  | node_reject => trivial
  | val_source h t fresh good found wt =>
    intro x hx
    simp only [List.mem_singleton] at hx
    subst x
    exact fresh
  | val_node h data out D F fresh good found run ih =>
    cases out with
    | fault => trivial
    | ok v =>
      intro x hx member
      rcases List.mem_cons.mp hx with rfl | hx
      · exact fresh member
      · exact ih x hx (by simp [member])
  | node_run h data p out D F active run ih => cases out <;> exact ih
  | body_pure => intro x hx; simp at hx
  | body_read_ok h next v out D F F' read tail ihr iht =>
    cases out with
    | fault => trivial
    | ok out =>
      intro x hx
      rcases List.mem_append.mp hx with hx | hx
      · exact ihr x hx
      · exact iht x hx
  | body_read_fault => trivial

theorem body_success_disjoint (ev : RunBody g R S p (.ok v) D F) : Disjoint F S :=
  success_disjoint ev

end Lakeport.Memo
