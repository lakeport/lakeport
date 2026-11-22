import Lakeport.App.Schema
namespace Lakeport.App
open Signals

def entryWF (a : Authority) (entry : RawHandle × Cell ds) : Prop :=
  entry.1 ∈ a.issued ∧ entry.1.graphEpoch = a.graphEpoch ∧
  entry.1.moduleEpoch = a.moduleEpoch ∧ entry.1.namespaceId = a.namespaceId ∧
  match entry.2 with
  | .source none => True
  | .source (some t) => WT ds entry.1.outputCode t
  | .node _ => True
instance (a : Authority) (entry : RawHandle × Cell ds) : Decidable (entryWF a entry) := by
  unfold entryWF
  cases entry with | mk h cell => cases cell with
    | source value => cases value <;> dsimp <;> infer_instance
    | node n => dsimp; infer_instance
instance (a : Authority) : Decidable a.Valid := by
  unfold Authority.Valid
  infer_instance

def structural (g : Graph ds) : Prop :=
  g.keys.Nodup ∧ g.authority.Valid ∧ ∀ entry ∈ g.cells, entryWF g.authority entry
instance (g : Graph ds) : Decidable (structural g) := by
  unfold structural
  infer_instance

theorem structural_iff (g : Graph ds) : structural g ↔ g.WF := by
  constructor
  · rintro ⟨keys, valid, entries⟩
    refine ⟨keys, valid, ?_⟩
    intro h cell member
    exact entries (h, cell) member
  · rintro ⟨keys, valid, entries⟩
    refine ⟨keys, valid, ?_⟩
    rintro ⟨h, cell⟩ member
    exact entries h cell member

def entryActivated (R : CheckedRegistry ds ep) (entry : RawHandle × Cell ds) : Bool :=
  match entry.2 with
  | .source _ => true
  | .node n => match activate R (⟨entry.1, rfl⟩ : TypedHandle entry.1.outputCode) n with
    | .error _ => false
    | .ok _ => true

def activationCheck (g : Graph ds) (R : CheckedRegistry ds ep) : Bool :=
  g.authority.moduleEpoch == ep && g.cells.all (entryActivated R)

private theorem lookup_member (g : Graph ds) (h : RawHandle) (cell : Cell ds)
    (found : g.lookup h = some cell) : (h, cell) ∈ g.cells := by
  unfold Graph.lookup at found
  cases hf : g.cells.find? (fun entry => entry.1 == h) with
  | none => simp [hf] at found
  | some entry =>
    have hm := List.mem_of_find?_eq_some hf
    have hk : entry.1 = h := by simpa using List.find?_some hf
    have hc : entry.2 = cell := by simpa [hf] using found
    cases entry
    simp_all

theorem source_cell_coherent (s : Schema) (state : Canonical s) (h : RawHandle) (term : Term)
    (found : (graphOf s state).lookup h = some (.source (some term))) :
    ∃ b ∈ state.table.bindings, ∃ p, b.handle = h ∧ b.recipe = .source p ∧
      projection s state.decoded p h.outputCode = some term := by
  have member := lookup_member (graphOf s state) h (.source (some term)) found
  obtain ⟨b, member, pairEq⟩ := List.mem_map.mp member
  have handleEq := congrArg Prod.fst pairEq
  change b.handle = h at handleEq
  have cellEq := congrArg Prod.snd pairEq
  cases recipe : b.recipe with
  | node node => simp [cellOf, recipe] at cellEq
  | source p =>
    refine ⟨b, member, p, handleEq, recipe, ?_⟩
    simpa only [cellOf, recipe, Cell.source.injEq, handleEq] using cellEq

theorem activationCheck_sound (g : Graph ds) (R : CheckedRegistry ds ep)
    (checked : activationCheck g R = true) : ActivatedGraph g R := by
  simp only [activationCheck, Bool.and_eq_true, beq_iff_eq, List.all_eq_true] at checked
  refine ⟨checked.1, ?_⟩
  intro c h node found
  have hm := lookup_member g h.val (.node node) found
  have hc := checked.2 (h.val, .node node) hm
  simp only [entryActivated] at hc
  cases ha : activate R (⟨h.val, rfl⟩ : TypedHandle h.val.outputCode) node with
  | error e => simp [ha] at hc
  | ok body =>
    have hw := h.property
    rcases h with ⟨raw, hw⟩
    dsimp at *
    subst c
    exact ⟨body, activate_sound R _ node body ha⟩

def sourceKnown (s : Schema) (b : Binding s.declarations) : Bool :=
  match b.recipe with
  | .node _ => true
  | .source p => match s.sources p with
    | none => false
    | some spec => spec.code == b.handle.outputCode

def projectionsKnown (s : Schema) (state : Canonical s) : Bool :=
  state.table.bindings.all (sourceKnown s)

def TableWF (table : IdentityTable ds) : Prop :=
  (table.bindings.map Binding.handle).Nodup ∧ table.authority.Valid ∧
  ∀ b ∈ table.bindings, b.handle ∈ table.authority.issued ∧
    b.handle.graphEpoch = table.authority.graphEpoch ∧
    b.handle.moduleEpoch = table.authority.moduleEpoch ∧
    b.handle.namespaceId = table.authority.namespaceId
instance (table : IdentityTable ds) : Decidable (TableWF table) := by
  unfold TableWF
  infer_instance

theorem projection_typed (s : Schema) (d : s.Domain) (p : Nat) (code : DataCode) (term : Term)
    (found : projection s d p code = some term) : WT s.declarations code term := by
  unfold projection at found
  cases hs : s.sources p with
  | none => simp [hs] at found
  | some spec =>
    simp only [hs] at found
    split at found
    · rename_i hc
      cases hv : spec.get d with
      | none => simp [hv] at found
      | some value =>
        have eq : value.val = term := by simpa [hv] using found
        rw [← eq, ← hc]
        exact value.property
    · contradiction

theorem graphOf_wf (s : Schema) (state : Canonical s) (valid : TableWF state.table) :
    (graphOf s state).WF := by
  refine ⟨?_, valid.2.1, ?_⟩
  · simpa only [graphOf, Graph.keys, List.map_map, Function.comp_def] using valid.1
  · intro h cell member
    obtain ⟨b, bindingMember, eq⟩ := List.mem_map.mp member
    cases eq
    obtain ⟨issued, ge, me, ns⟩ := valid.2.2 b bindingMember
    refine ⟨issued, ge, me, ns, ?_⟩
    cases hr : b.recipe with
    | node n => simp [cellOf, hr]
    | source p =>
      simp only [cellOf, hr]
      cases hp : projection s state.decoded p b.handle.outputCode with
      | none => trivial
      | some term => exact projection_typed s _ _ _ _ hp

inductive SchemaError where
  | structure | activation | projection | owner | canonical
  deriving Repr, DecidableEq
structure CheckedProjection (s : Schema) (state : Canonical s) : Type where
  owners : s.tableValid state.decoded state.table = true
  known : projectionsKnown s state = true
  structural : (graphOf s state).WF
  activated : ActivatedGraph (graphOf s state) s.registry

def checkProjection (s : Schema) (state : Canonical s) :
    Except SchemaError (CheckedProjection s state) :=
  if ho : s.tableValid state.decoded state.table = true then
   if hk : projectionsKnown s state = true then
    if hs : structural (graphOf s state) then
     if ha : activationCheck (graphOf s state) s.registry = true then
       .ok ⟨ho, hk, (structural_iff _).mp hs, activationCheck_sound _ _ ha⟩
     else .error .activation
    else .error .structure
   else .error .projection
  else .error .owner

theorem checked_schemaWF (s : Schema) (state : Canonical s)
    (checked : CheckedProjection s state) : SchemaWF s state :=
  ⟨checked.owners, checked.structural, checked.activated⟩

/-- Imported retained data passes canonical-image, owner, projection, structure,
    and activation checks before admission. No decoded Domain sidecar is retained. -/
def admitCanonical (s : Schema) (term : Term) (table : IdentityTable s.declarations) :
    Except SchemaError (Canonical s) :=
  if hc : canonCheck s term = true then
    let state : Canonical s := ⟨term, (canonCheck_iff s term).mp hc, table⟩
    match checkProjection s state with
    | .error error => .error error
    | .ok _ => .ok state
  else .error .canonical

theorem admitted_preserves (s : Schema) (term : Term) (table : IdentityTable s.declarations)
    (state : Canonical s) (done : admitCanonical s term table = .ok state) :
    state.domain = term ∧ state.table = table ∧ SchemaWF s state := by
  unfold admitCanonical at done
  split at done
  · dsimp only at done
    split at done
    · contradiction
    · rename_i checked _
      cases done
      exact ⟨rfl, rfl, checked_schemaWF _ _ checked⟩
  · contradiction
end Lakeport.App
