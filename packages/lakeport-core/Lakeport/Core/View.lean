import Lakeport.Core.Element

namespace ViewApi

structure Identity where
  owner : Nat
  lifetime : Nat
  key : Nat
  deriving Repr, DecidableEq

inductive ChildAddress where
  | position (index : Nat)
  | keyed (identity : Identity)
  deriving Repr, DecidableEq

inductive View (Event Field : Type) where
  | text : String → View Event Field
  | element : ElementProps Event Field → List (ChildAddress × View Event Field) → View Event Field
  deriving Repr

structure KeyedChildren (Event Field : Type) where
  children : List (ChildAddress × View Event Field)
  unique : (children.map Prod.fst).Nodup

def keyed (cs : KeyedChildren E F) : View E F := .element {} cs.children

/-- Positional authoring preserves the historical DIV container. -/
def View.group (cs : List (View E F)) : View E F :=
  .element {} (cs.zipIdx.map fun (child, i) => (.position i, child))

def View.map (event : E → E') (field : F → F') : View E F → View E' F'
  | .text s => .text s
  | .element p cs => .element (p.map event field) (cs.map fun pair => (pair.1, View.map event field pair.2))
termination_by v => sizeOf v
decreasing_by
  · simp_all
    have h := List.sizeOf_lt_of_mem (by assumption : pair ∈ cs)
    have hp : sizeOf pair.2 < sizeOf pair := by cases pair; simp; omega
    omega

def rootKeys : View E F → List ChildAddress
  | .element _ cs => cs.map Prod.fst
  | _ => []

theorem keyed_unique (cs : KeyedChildren E F) : (rootKeys (keyed cs)).Nodup := by simpa [rootKeys, keyed] using cs.unique

theorem map_keys (v : View E F) (e : E → E') (f : F → F') :
    rootKeys (v.map e f) = rootKeys v := by
  cases v <;> simp [View.map, rootKeys, List.map_map, Function.comp_def]

/-- Recursive validation includes nested groups and keyed descendants. -/
def View.valid : View E F → Bool
  | .text _ => true
  | .element p cs => p.valid && (p.content.allowsChildren || cs.isEmpty) && decide (cs.map Prod.fst).Nodup && cs.attach.all (fun pair => pair.val.2.valid)
termination_by v => sizeOf v
decreasing_by
  · have h := List.sizeOf_lt_of_mem pair.property
    have hp : sizeOf pair.val.2 < sizeOf pair.val := by cases pair.val; simp; omega
    try have hp : sizeOf pair.2 < sizeOf pair := by cases pair; simp; omega
    simp_all
    omega

structure CheckedView (E F : Type) where
  tree : View E F
  valid : tree.valid = true

def checkView (v : View E F) : Option (CheckedView E F) :=
  if h : v.valid = true then some ⟨v, h⟩ else none

@[simp] theorem checked_tree_exact (v : View E F) (c : CheckedView E F)
    (h : checkView v = some c) : c.tree = v := by
  unfold checkView at h
  split at h <;> cases h <;> rfl

structure CheckedChildren (E F : Type) where
  children : List (ChildAddress × CheckedView E F)
  unique : (children.map Prod.fst).Nodup

def CheckedChildren.trees (cs : CheckedChildren E F) : List (ChildAddress × View E F) :=
  cs.children.map fun p => (p.1, p.2.tree)

@[simp] theorem CheckedChildren.keys (cs : CheckedChildren E F) :
    (cs.trees.map Prod.fst).Nodup := by
  simpa [CheckedChildren.trees, List.map_map, Function.comp_def] using cs.unique

def CheckedView.plainText (value : String) : CheckedView E F := ⟨.text value, by simp [View.valid]⟩
def CheckedView.leaf (p : ElementProps E F) (_h : p.content.allowsChildren = false) : CheckedView E F :=
  ⟨.element p [], by simp [View.valid, ElementProps.valid]⟩
def CheckedView.element (p : ElementProps E F) (h : p.content.allowsChildren = true)
    (cs : CheckedChildren E F) : CheckedView E F :=
  ⟨.element p cs.trees, by
    simp only [View.valid, ElementProps.valid, h, Bool.true_or, Bool.true_and,
      CheckedChildren.keys, decide_true, List.all_eq_true]
    intro pair _
    obtain ⟨q, _, heq⟩ := List.mem_map.mp pair.property
    exact heq ▸ q.2.valid⟩

theorem View.map_valid (v : View E F) (event : E → E') (field : F → F') :
    (v.map event field).valid = v.valid := by
  cases v with
  | text s => simp [View.map, View.valid]
  | element p cs =>
    have ih : ∀ pair ∈ cs, (pair.2.map event field).valid = pair.2.valid :=
      fun pair _ => View.map_valid pair.2 event field
    apply Bool.eq_iff_iff.mpr
    simp_all [View.map, View.valid, ElementProps.map, List.all_eq_true, List.map_map, Function.comp_def]
    intros
    constructor <;> intro h a b hab
    · simpa [ih a b hab] using h a (b.map event field) a b hab rfl rfl
    · intro x v hx hv
      subst b
      simpa [ih hab x v] using h hab x v
termination_by sizeOf v
 decreasing_by
  all_goals
    have h := List.sizeOf_lt_of_mem (by assumption)
    try have hp : sizeOf pair.2 < sizeOf pair := by cases pair; simp; omega
    simp_all
    omega

def CheckedView.map (event : E → E') (field : F → F') (v : CheckedView E F) : CheckedView E' F' :=
  ⟨v.tree.map event field, by rw [View.map_valid]; exact v.valid⟩
abbrev checkedMap := @CheckedView.map

@[simp] theorem CheckedView.plainText_tree (s : String) :
    (CheckedView.plainText s : CheckedView E F).tree = .text s := rfl
@[simp] theorem CheckedView.leaf_tree (p : ElementProps E F) (h : p.content.allowsChildren = false) :
    (CheckedView.leaf p h).tree = .element p [] := rfl
@[simp] theorem CheckedView.element_tree (p : ElementProps E F) (h : p.content.allowsChildren = true)
    (cs : CheckedChildren E F) :
    (CheckedView.element p h cs).tree = .element p (cs.children.map fun p => (p.1, p.2.tree)) := rfl
@[simp] theorem CheckedView.map_tree (e : E → E') (f : F → F') (v : CheckedView E F) :
    (v.map e f).tree = v.tree.map e f := rfl

theorem View.map_id (v : View E F) : v.map id id = v := by
  cases v with
  | text s => simp [View.map]
  | element p cs =>
    simp only [View.map, ElementProps.map_id, View.element.injEq, true_and]
    exact (List.map_congr_left (g := id) (fun c hc => by simp [View.map_id c.2])).trans (List.map_id cs)
termination_by sizeOf v
decreasing_by
  all_goals
    have h := List.sizeOf_lt_of_mem (by assumption)
    try have hp : sizeOf c.2 < sizeOf c := by cases c; simp; omega
    simp_all
    omega

theorem View.map_comp (v : View E F) (e : E → E') (f : F → F') (e' : E' → E'') (f' : F' → F'') :
    (v.map e f).map e' f' = v.map (e' ∘ e) (f' ∘ f) := by
  cases v with
  | text s => simp [View.map]
  | element p cs =>
    simp only [View.map, List.map_map, ElementProps.map_comp, View.element.injEq, true_and]
    exact List.map_congr_left (fun c hc => by simp [Function.comp_def, View.map_comp c.2 e f e' f'])
termination_by sizeOf v
decreasing_by
  all_goals
    have h := List.sizeOf_lt_of_mem (by assumption)
    try have hp : sizeOf c.2 < sizeOf c := by cases c; simp; omega
    simp_all
    omega

theorem CheckedView.ext_tree (a b : CheckedView E F) (h : a.tree = b.tree) : a = b := by
  cases a; cases b; cases h; rfl
@[simp] theorem CheckedView.map_id (v : CheckedView E F) : v.map id id = v := by
  apply CheckedView.ext_tree
  exact View.map_id v.tree
@[simp] theorem CheckedView.map_comp (v : CheckedView E F)
    (e : E → E') (f : F → F') (e' : E' → E'') (f' : F' → F'') :
    (v.map e f).map e' f' = v.map (e' ∘ e) (f' ∘ f) := by
  apply CheckedView.ext_tree
  exact View.map_comp v.tree e f e' f'

end ViewApi
