import Lakeport.App.TxnM
namespace Lakeport.App
open Signals ViewApi

/-- Static preparation failures; no messages or retained callbacks. -/
inductive ViewError where
  | invalidView | schema | resource
  deriving Repr, DecidableEq
inductive RouteError where
  | wrongCode | unknownCode | noncanonical | stale
  deriving Repr, DecidableEq

/-- Static companion to Schema. Typed routes, fields and render trees are transient. -/
structure ViewPlan (s : Schema) where
  Field : Type
  eventCode : DataCode
  eventRepr : UserTypeRepr s.declarations s.Event eventCode
  fieldCode : DataCode
  fieldRepr : UserTypeRepr s.declarations Field fieldCode
  inputCode : DataCode
  readInputs : Canonical s → ReadM s.declarations (Val s.declarations inputCode)
  render : Val s.declarations inputCode → Except ViewError (View s.Event Field)
  eventCurrent : Canonical s → s.Event → Bool
  fieldCurrent : Canonical s → Field → Bool

namespace ViewMapping

theorem map_comp (tree : View E F) (e : E → E') (f : F → F') (e' : E' → E'') (f' : F' → F'') :
    (tree.map e f).map e' f' = tree.map (e' ∘ e) (f' ∘ f) := View.map_comp tree e f e' f'

/-- Erasure retains every non-route property, key, order and tree constructor. -/
def eraseRoutes (tree : View E F) : View Unit Unit := tree.map (fun _ => ()) (fun _ => ())
theorem map_structure_props (tree : View E F) (e : E → E') (f : F → F') :
    eraseRoutes (tree.map e f) = eraseRoutes tree :=
  map_comp tree e f (fun _ => ()) (fun _ => ())
theorem map_root_keys (tree : View E F) (e : E → E') (f : F → F') :
    rootKeys (tree.map e f) = rootKeys tree := map_keys tree e f

theorem map_valid (tree : View E F) (e : E → E') (f : F → F') :
    (tree.map e f).valid = tree.valid := View.map_valid tree e f
end ViewMapping

/-- Typed decoding with exact canonical image and current-epoch admission. -/
def admitRoute (repr : UserTypeRepr ds α code) (current : α → Bool)
    (incomingCode : DataCode) (term : Term) : Except RouteError α :=
  if incomingCode ≠ code then .error .wrongCode
  else if refsKnown ds code then
    match repr.ofTerm term with
    | none => .error .noncanonical
    | some value => if repr.toTerm value = term then
        if current value then .ok value else .error .stale
      else .error .noncanonical
  else .error .unknownCode

theorem admitRoute_sound (repr : UserTypeRepr ds α code) (current : α → Bool)
    (incomingCode : DataCode) (term : Term) (value : α)
    (done : admitRoute repr current incomingCode term = .ok value) :
    incomingCode = code ∧ refsKnown ds code = true ∧ repr.ofTerm term = some value ∧
      repr.toTerm value = term ∧ current value = true ∧ WT ds code term := by
  unfold admitRoute at done
  split at done
  · contradiction
  · rename_i codeEq
    split at done
    · rename_i known
      split at done
      · contradiction
      · rename_i decoded found
        split at done
        · rename_i canonical
          split at done
          · rename_i live
            cases done
            exact ⟨by simpa using codeEq, known, found, canonical, live, canonical ▸ repr.wellTyped value⟩
          · contradiction
        · contradiction
    · contradiction

theorem admitRoute_roundtrip (repr : UserTypeRepr ds α code) (current : α → Bool)
    (known : refsKnown ds code = true) (value : α) (live : current value = true) :
    admitRoute repr current code (repr.toTerm value) = .ok value := by
  simp [admitRoute, known, repr.roundtrip, live]

def decodeEvent (plan : ViewPlan s) (state : Canonical s) :=
  admitRoute plan.eventRepr (plan.eventCurrent state)
def decodeField (plan : ViewPlan s) (state : Canonical s) :=
  admitRoute plan.fieldRepr (plan.fieldCurrent state)
theorem encoded_route (repr : UserTypeRepr ds α code) (current : α → Bool)
    (known : refsKnown ds code = true) (value : α) (live : current value = true) :
    admitRoute repr current code (repr.toTerm value) = .ok value ∧
      repr.ofTerm (repr.toTerm value) = some value ∧ WT ds code (repr.toTerm value) :=
  ⟨admitRoute_roundtrip repr current known value live, repr.roundtrip value, repr.wellTyped value⟩

def routeValid (repr : UserTypeRepr ds α code) (current : α → Bool) (term : Term) : Bool :=
  match admitRoute repr current code term with
  | .error _ => false
  | .ok _ => true

theorem routeValid_sound (repr : UserTypeRepr ds α code) (current : α → Bool) (term : Term)
    (checked : routeValid repr current term = true) :
    ∃ value, repr.ofTerm term = some value ∧ repr.toTerm value = term ∧
      current value = true ∧ WT ds code term := by
  unfold routeValid at checked
  cases admitted : admitRoute repr current code term with
  | error error => simp [admitted] at checked
  | ok value =>
    have sound := admitRoute_sound repr current code term value admitted
    exact ⟨value, sound.2.2⟩

def elementRouteTerms (props : ElementProps Term Term) : List (Sum Term Term) :=
  props.bindings.values.map (fun b => .inl b.handler) ++
    match props.content with
    | .input input => [.inr input.field]
    | _ => []

/-- First-order traversal of all encoded route payloads, in tree order. -/
def routeTerms : View Term Term → List (Sum Term Term)
  | .text _ => []
  | .element props children => elementRouteTerms props ++ children.flatMap (fun pair => routeTerms pair.2)
termination_by tree => sizeOf tree
decreasing_by
  have h := List.sizeOf_lt_of_mem (by assumption : pair ∈ children)
  have hp : sizeOf pair.2 < sizeOf pair := by cases pair; simp; omega
  simp_all
  omega

def payloadCheck (plan : ViewPlan s) (state : Canonical s) (tree : View Term Term) : Bool :=
  (routeTerms tree).all (fun route => match route with
    | .inl term => routeValid plan.eventRepr (plan.eventCurrent state) term
    | .inr term => routeValid plan.fieldRepr (plan.fieldCurrent state) term)

theorem payload_event_sound (plan : ViewPlan s) (state : Canonical s) (tree : View Term Term)
    (checked : payloadCheck plan state tree = true) (term : Term) (member : .inl term ∈ routeTerms tree) :
    ∃ event, plan.eventRepr.ofTerm term = some event ∧ plan.eventRepr.toTerm event = term ∧
      plan.eventCurrent state event = true ∧ WT s.declarations plan.eventCode term :=
  routeValid_sound _ _ _ (List.all_eq_true.mp checked (.inl term) member)

theorem payload_field_sound (plan : ViewPlan s) (state : Canonical s) (tree : View Term Term)
    (checked : payloadCheck plan state tree = true) (term : Term) (member : .inr term ∈ routeTerms tree) :
    ∃ field, plan.fieldRepr.ofTerm term = some field ∧ plan.fieldRepr.toTerm field = term ∧
      plan.fieldCurrent state field = true ∧ WT s.declarations plan.fieldCode term :=
  routeValid_sound _ _ _ (List.all_eq_true.mp checked (.inr term) member)

/-- Retained non-proof fields are closed Terms, first-order View, and Nat budget. -/
structure PreparedView (plan : ViewPlan s) (state : Canonical s) (budget : Nat) where
  input : Val s.declarations plan.inputCode
  view : CheckedView Term Term
  remaining : Nat
  bound : remaining ≤ budget
  routes : payloadCheck plan state view.tree = true

def planCodesKnown (plan : ViewPlan s) : Bool :=
  refsKnown s.declarations plan.inputCode && refsKnown s.declarations plan.eventCode &&
    refsKnown s.declarations plan.fieldCode

def viewErrorCategory : ViewError → AbortCategory
  | .invalidView => .invalidView
  | .schema => .schema
  | .resource => .resource

/-- One candidate read budget, unchanged fixed depth, no fallback tree. Fault
    provenance is captured internally from this canonical attempt's issued list. -/
def prepareView (plan : ViewPlan s) (state : Canonical s) (depth budget step : Nat) :
    Except TxnFault (PreparedView plan state budget) :=
  match checkProjection s state with
  | .error _ => .error ⟨.schema, step, none, []⟩
  | .ok _ =>
    if planCodesKnown plan then
      match runBody (fun stack h fuel => valAt (graphOf s state) s.registry depth stack h fuel)
          [] (plan.readInputs state) budget with
      | .outOfFuel => .error ⟨.fuel, step, none, []⟩
      | .done (.fault error) _ _ _ _ =>
          .error ⟨.semantic, step, some (faultHandle error), state.table.authority.issued⟩
      | .done (.ok input) _ _ remaining bound =>
        match plan.render input with
        | .error error => .error ⟨viewErrorCategory error, step, none, []⟩
        | .ok typedTree =>
          let tree := typedTree.map plan.eventRepr.toTerm plan.fieldRepr.toTerm
          match checkView tree with
          | none => .error ⟨.invalidView, step, none, []⟩
          | some checked => if routes : payloadCheck plan state checked.tree = true then
              .ok ⟨input, checked, remaining, bound, routes⟩
            else .error ⟨.schema, step, none, []⟩
    else .error ⟨.schema, step, none, []⟩

/-- Generic guarantee: evaluated final inputs and exact mapped rendered tree.
    Concrete equality with an application's intended legacy view is a separate
    consumer theorem, not a law assumed by ViewPlan. -/
theorem prepareView_sound (plan : ViewPlan s) (state : Canonical s) (depth budget step : Nat)
    (result : PreparedView plan state budget) (done : prepareView plan state depth budget step = .ok result) :
    ∃ direct footprint typedTree,
      RunBody (graphOf s state) s.registry [] (plan.readInputs state) (.ok result.input) direct footprint ∧
      plan.render result.input = .ok typedTree ∧
      result.view.tree = typedTree.map plan.eventRepr.toTerm plan.fieldRepr.toTerm := by
  unfold prepareView at done
  split at done
  · contradiction
  · split at done
    · split at done
      · contradiction
      · contradiction
      · rename_i input direct footprint remaining bound evaluated
        split at done
        · contradiction
        · rename_i typedTree rendered
          try dsimp only at done
          split at done
          · contradiction
          · rename_i checked validated
            split at done
            · cases done
              exact ⟨direct, footprint, typedTree,
                staged_read_sound s state depth budget (plan.readInputs state) (.ok input) direct footprint remaining bound evaluated,
                rendered, checked_tree_exact _ _ validated⟩
            · contradiction
    · contradiction
theorem prepareView_schema (plan : ViewPlan s) (state : Canonical s) (depth budget step : Nat)
    (result : PreparedView plan state budget) (done : prepareView plan state depth budget step = .ok result) :
    SchemaWF s state := by
  unfold prepareView at done
  split at done
  · contradiction
  · rename_i checked _
    exact checked_schemaWF s state checked
end Lakeport.App

