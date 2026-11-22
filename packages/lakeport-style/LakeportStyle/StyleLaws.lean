import LakeportStyle.Memo
/-!
# `LakeportStyle.StyleLaws` — Proof-Only Memoization Invariant Laws

Pure theorem leaf module (`0` runtime definitions, `[proof-only, 0 B C]`, `0 sorryAx`).
-/
namespace LakeportStyle

theorem MemoCell.init_input {α β : Type} (f : α → β) (x : α) :
    (MemoCell.init f x).input = x := rfl

theorem MemoCell.init_get {α β : Type} (f : α → β) (x : α) :
    (MemoCell.init f x).get = f x := rfl

theorem MemoCell.refresh_idempotent {α β : Type} [DecidableEq α] {f : α → β}
    (c : MemoCell α β f) (x : α) :
    (c.refresh x).refresh x = c.refresh x :=
  MemoCell.refresh_hit (c.refresh x) (MemoCell.refresh_input c x)

theorem MemoCell.refresh_overwrite_get {α β : Type} [DecidableEq α] {f : α → β}
    (c : MemoCell α β f) (x y : α) :
    ((c.refresh x).refresh y).get = f y := by
  simp

theorem MemoKeyedList.empty_views {α E F : Type} (keyOf : α → Nat)
    (renderOne : α → StyledView E F) :
    (MemoKeyedList.empty keyOf renderOne).views = [] := rfl

theorem MemoKeyedList.init_views {α E F : Type} (keyOf : α → Nat)
    (renderOne : α → StyledView E F) (xs : List α) :
    (MemoKeyedList.init keyOf renderOne xs).views =
      xs.map (fun x => keyed (keyOf x) (renderOne x)) := by
  simp [MemoKeyedList.init, MemoKeyedList.views, List.map_map]

theorem MemoKeyedList.refresh_views_length {α E F : Type} [DecidableEq α]
    {keyOf : α → Nat} {renderOne : α → StyledView E F}
    (m : MemoKeyedList α E F keyOf renderOne) (xs : List α) :
    (m.refresh xs).views.length = xs.length := by
  rw [MemoKeyedList.refresh_views, List.length_map]

theorem MemoKeyedList.refresh_twice_views {α E F : Type} [DecidableEq α]
    {keyOf : α → Nat} {renderOne : α → StyledView E F}
    (m : MemoKeyedList α E F keyOf renderOne) (xs ys : List α) :
    ((m.refresh xs).refresh ys).views = (m.refresh ys).views := by
  simp

end LakeportStyle
