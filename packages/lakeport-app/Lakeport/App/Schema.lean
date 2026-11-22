import Lakeport.App.Declaration
import LakeportSignals.Fuel
import Lakeport.Core.Transition
namespace Lakeport.App
open Signals
structure SourceSpec (ds : DataDecls) (Domain : Type) where
  code : DataCode
  get : Domain → Option (Val ds code)
/-- Static app code. Only Domain and IdentityTable are retained canonical authority. -/
structure Schema where
  Domain : Type
  Event : Type
  Command : Type
  Error : Type
  declarations : DataDecls
  domainCode : DataCode
  domainRepr : UserTypeRepr declarations Domain domainCode
  moduleEpoch : ModuleEpoch
  registry : CheckedRegistry declarations moduleEpoch.value
  sources : Nat → Option (SourceSpec declarations Domain)
  commandCode : DataCode
  commandRepr : UserTypeRepr declarations Command commandCode
  errorCode : Error → DomainDiagnostic
  reconcile : Domain → IdentityTable declarations → Domain → Except Nat (IdentityTable declarations)
  reactions : Nat → Option ReactionSig := fun _ => none
  maxSubscriptions : Nat := 0
  tableValid : Domain → IdentityTable declarations → Bool
  prepare : Domain → Event → Except Error (Lakeport.Prepared Domain Command)
def Canon (s : Schema) (term : Term) : Prop := ∃ d, s.domainRepr.toTerm d = term

def canonCheck (s : Schema) (term : Term) : Bool :=
  match s.domainRepr.ofTerm term with
  | none => false
  | some d => s.domainRepr.toTerm d == term

theorem canonCheck_iff (s : Schema) (term : Term) : canonCheck s term = true ↔ Canon s term := by
  constructor
  · intro h
    unfold canonCheck at h
    cases hd : s.domainRepr.ofTerm term with
    | none => simp [hd] at h
    | some d => exact ⟨d, by simpa [hd] using h⟩
  · rintro ⟨d, rfl⟩
    simp [canonCheck, s.domainRepr.roundtrip]

def domainOf (s : Schema) (term : Term) (valid : Canon s term) : s.Domain :=
  match hd : s.domainRepr.ofTerm term with
  | some d => d
  | none => False.elim (by
      obtain ⟨d, rfl⟩ := valid
      simp [s.domainRepr.roundtrip] at hd)

theorem encode_domainOf (s : Schema) (term : Term) (valid : Canon s term) :
    s.domainRepr.toTerm (domainOf s term valid) = term := by
  obtain ⟨d, rfl⟩ := valid
  unfold domainOf
  split
  · rename_i result hd
    have eq := (s.domainRepr.roundtrip d).symm.trans hd
    cases eq
    rfl
  · rename_i hd
    simp [s.domainRepr.roundtrip d] at hd

theorem canon_typed (s : Schema) (term : Term) (valid : Canon s term) :
    WT s.declarations s.domainCode term := by
  obtain ⟨d, rfl⟩ := valid
  exact s.domainRepr.wellTyped d

structure Canonical (s : Schema) where
  domain : Term
  valid : Canon s domain
  table : IdentityTable s.declarations

def Canonical.decoded (state : Canonical s) : s.Domain := domainOf s state.domain state.valid

def encoded (s : Schema) (d : s.Domain) (table : IdentityTable s.declarations) : Canonical s :=
  ⟨s.domainRepr.toTerm d, ⟨d, rfl⟩, table⟩
@[simp] theorem decoded_encoded (s : Schema) (d : s.Domain) (table : IdentityTable s.declarations) :
    (encoded s d table).decoded = d := by
  unfold Canonical.decoded encoded domainOf
  split
  · rename_i result hd
    exact Option.some.inj ((s.domainRepr.roundtrip d).symm.trans hd) |>.symm
  · rename_i hd
    simp [s.domainRepr.roundtrip d] at hd

def projection (s : Schema) (d : s.Domain) (p : Nat) (code : DataCode) : Option Term :=
  match s.sources p with
  | none => none
  | some spec => if spec.code = code then (spec.get d).map Subtype.val else none

def cellOf (s : Schema) (d : s.Domain) (b : Binding s.declarations) : Cell s.declarations :=
  match b.recipe with
  | .source p => .source (projection s d p b.handle.outputCode)
  | .node n => .node n

def graphOf (s : Schema) (state : Canonical s) : Graph s.declarations :=
  ⟨state.table.authority, state.table.bindings.map (fun b => (b.handle, cellOf s state.decoded b))⟩
/-- Coherence compares actual available source cells to canonical projections. -/
def Coherent (s : Schema) (state : Canonical s) : Prop :=
  ∀ b ∈ state.table.bindings, ∀ p, b.recipe = .source p →
    (b.handle, Cell.source (projection s state.decoded p b.handle.outputCode)) ∈ (graphOf s state).cells

theorem graphOf_coherent (s : Schema) (state : Canonical s) : Coherent s state := by
  intro b member p eq
  have hm := List.mem_map_of_mem (f := fun b => (b.handle, cellOf s state.decoded b)) member
  simpa [graphOf, cellOf, eq] using hm

/-- The concrete instance must prove this, independently of reconstruction coherence. -/
def SchemaWF (s : Schema) (state : Canonical s) : Prop :=
  s.tableValid state.decoded state.table = true ∧
  (graphOf s state).WF ∧ ActivatedGraph (graphOf s state) s.registry
end Lakeport.App
