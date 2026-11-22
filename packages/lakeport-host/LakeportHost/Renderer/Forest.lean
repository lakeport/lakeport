import LakeportHost.Reference

namespace Lakeport.Host.Renderer

/-- First child and next sibling are both strict subterms. -/
inductive Forest (α : Type) where
  | nil
  | node (label : α) (children siblings : Forest α)
  deriving Repr

namespace Forest

def map (f : α → β) : Forest α → Forest β
  | .nil => .nil
  | .node a kids sibs => .node (f a) (map f kids) (map f sibs)

def labels : Forest α → List α
  | .nil => []
  | .node a kids sibs => a :: (labels kids ++ labels sibs)

def siblings : Forest α → List α
  | .nil => []
  | .node a _ rest => a :: siblings rest

def findSibling? (p : α → Bool) : Forest α → Option (α × Forest α)
  | .nil => none
  | .node a kids rest => if p a then some (a, kids) else findSibling? p rest

theorem findSibling?_sound (p : α → Bool) (f : Forest α) (a : α) (kids : Forest α)
    (h : f.findSibling? p = some (a, kids)) :
    a ∈ f.labels ∧ p a = true ∧ ∀ x ∈ kids.labels, x ∈ f.labels := by
  induction f with
  | nil => simp [findSibling?] at h
  | node b bk bs _ ih =>
    simp only [findSibling?] at h
    split at h
    · rename_i hp
      cases h
      simp only [labels, List.mem_cons]
      exact ⟨Or.inl trivial, hp, by
        intro x hx
        exact Or.inr (List.mem_append.mpr (Or.inl hx))⟩
    · rcases ih h with ⟨ha, hp, hk⟩
      simp only [labels, List.mem_cons]
      exact ⟨Or.inr (List.mem_append.mpr (Or.inr ha)), hp, by
        intro x hx
        exact Or.inr (List.mem_append.mpr (Or.inr (hk x hx)))⟩

@[simp] theorem map_eq_nil (f : α → β) (t : Forest α) :
    map f t = .nil ↔ t = .nil := by
  cases t <;> simp [map]

@[simp] theorem siblings_map (f : α → β) (t : Forest α) :
    siblings (map f t) = (siblings t).map f := by
  induction t with
  | nil => rfl
  | node a k s _ hs => simp [siblings, map, hs]

@[simp] theorem map_nil (f : α → β) : map f .nil = .nil := rfl
@[simp] theorem map_node (f : α → β) (a : α) (k s : Forest α) :
    map f (.node a k s) = .node (f a) (map f k) (map f s) := rfl
@[simp] theorem map_id (f : Forest α) : map id f = f := by
  induction f with
  | nil => rfl
  | node a k s hk hs => simp [map, hk, hs]

@[simp] theorem map_comp (f : α → β) (g : β → γ) (t : Forest α) :
    map g (map f t) = map (g ∘ f) t := by
  induction t with
  | nil => rfl
  | node a k s hk hs => simp [map, hk, hs, Function.comp_def]

@[simp] theorem labels_map (f : α → β) (t : Forest α) :
    labels (map f t) = (labels t).map f := by
  induction t with
  | nil => rfl
  | node a k s hk hs => simp [labels, map, hk, hs, List.map_append]

end Forest
end Lakeport.Host.Renderer
