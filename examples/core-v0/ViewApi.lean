import Lakeport.Core.Syntax
namespace ViewApi
namespace Counter
structure State where
  count : Nat
  bounded : count ≤ 10
  deriving Repr
inductive Event where | increment deriving Repr
inductive Error where | cap deriving Repr, DecidableEq
def initial : State := ⟨0, by decide⟩
def prepare (s : State) : Event → Except Error State
  | .increment => if h : s.count + 1 ≤ 10 then .ok ⟨s.count + 1, h⟩ else .error .cap
def view (s : State) : View Event Empty :=
  <Group>{[<Text value={toString s.count}/>,
    .element { content := .button, label := "Increment", enabled := s.count < 10, bindings := .ofList [⟨.click, .increment⟩] } [(.position 0, .text "Increment")]]}</Group>
theorem preserved (s : State) (e : Event) (next : State)
    (_ : prepare s e = .ok next) : next.count ≤ 10 := next.bounded
example : (prepare initial .increment).toOption.map State.count = some 1 := rfl
example : prepare ⟨10, by decide⟩ .increment = .error .cap := rfl
end Counter

namespace Form
structure Name where
  value : String
  nonempty : value ≠ ""
  deriving Repr
structure State where
  draft : String
  submitted : Option Name
  deriving Repr
inductive Field where | name deriving Repr
inductive Event where | edit (value : String) | submit deriving Repr
inductive Error where | required deriving Repr, DecidableEq
def validate (draft : String) : Except Error Name :=
  if h : draft = "" then .error .required else .ok ⟨draft, h⟩
def prepare (s : State) : Event → Except Error State
  | .edit v => .ok {s with draft := v}
  | .submit => match validate s.draft with
    | .error e => .error e
    | .ok name => .ok {s with submitted := some name}
def commit (old : State) (result : Except Error State) : State :=
  match result with | .ok next => next | .error _ => old
def route : Field → String → Event | .name, value => .edit value
def view (s : State) : View Event Field :=
  <Group>{[.element { content := .input { value := s.draft, field := .name, error := if s.draft = "" then some "Required" else none }, label := "Name" } [],
    .element { content := .button, label := "Submit", enabled := true, bindings := .ofList [⟨.click, .submit⟩] } [(.position 0, .text "Submit")]]}</Group>
theorem denial_preserves (s : State) (e : Error) : commit s (.error e) = s := rfl
theorem submitted_valid (n : Name) : n.value ≠ "" := n.nonempty
def blank : State := ⟨"", none⟩
def edited : State := commit blank (prepare blank (route .name "Ada"))
example : prepare blank .submit = .error .required := rfl
example : (commit edited (prepare edited .submit)).submitted.map Name.value = some "Ada" := rfl
end Form

namespace KeyedList
structure Row where
  key : Nat
  label : String
  deriving Repr
structure State where
  rows : List Row
  unique : (rows.map Row.key).Nodup
  owner : Nat
  lifetime : Nat
  deriving Repr
inductive Event where | remove (key : Nat) | reverse | append (key : Nat) (label : String)
  deriving Repr
inductive Error where | duplicate deriving Repr, DecidableEq
def checked (old : State) (rows : List Row) : Except Error State :=
  if h : (rows.map Row.key).Nodup then .ok {old with rows := rows, unique := h}
  else .error .duplicate
def prepare (s : State) : Event → Except Error State
  | .remove key => checked s (s.rows.filter (fun row => row.key != key))
  | .reverse => checked s s.rows.reverse
  | .append key label => checked s (s.rows ++ [⟨key, label⟩])
def identity (s : State) (row : Row) : Identity := ⟨s.owner, s.lifetime, row.key⟩
def rowView (row : Row) : View Event Empty :=
  <Group>{[<Text value={row.label}/>, .element { content := .button, label := "Remove", enabled := true, bindings := .ofList [⟨.click, .remove row.key⟩] } [(.position 0, .text "Remove")]]}</Group>
def children (s : State) := s.rows.map (fun row => (ChildAddress.keyed (identity s row), rowView row))
theorem unique_children (s : State) : ((children s).map Prod.fst).Nodup := by
  have h := s.unique
  rw [List.nodup_iff_pairwise_ne] at h ⊢
  simp only [children, List.map_map, List.pairwise_map] at *
  apply List.Pairwise.imp _ h
  intro a b hn he
  exact hn (congrArg Identity.key (ChildAddress.keyed.inj he))
def view (s : State) : View Event Empty :=
  <Keyed children={children s} unique={unique_children s}/>
theorem identity_stable (s t : State) (r : Row)
    (ho : s.owner = t.owner) (hl : s.lifetime = t.lifetime) : identity s r = identity t r := by
  simp [identity, ho, hl]
def initial : State := ⟨[⟨1, "One"⟩, ⟨2, "Two"⟩], by decide, 7, 0⟩
example : (prepare initial .reverse).toOption.map (fun s => s.rows.map Row.key) = some [2, 1] := rfl
example : (prepare initial (.remove 1)).toOption.map (fun s => s.rows.map Row.key) = some [2] := rfl
example : prepare initial (.append 1 "Duplicate") = .error .duplicate := rfl
example : (prepare initial (.append 3 "Three")).toOption.map (fun s => s.rows.map Row.key) = some [1, 2, 3] := rfl
end KeyedList

/-- A single typed tree composes the three samples through explicit event/field injection. -/
inductive AppEvent where
  | counter : Counter.Event → AppEvent
  | form : Form.Event → AppEvent
  | rows : KeyedList.Event → AppEvent
  deriving Repr
inductive AppField where | form : Form.Field → AppField deriving Repr
def app : View AppEvent AppField :=
  <Group>{[(Counter.view Counter.initial).map .counter Empty.elim,
    (Form.view Form.blank).map .form .form,
    (KeyedList.view KeyedList.initial).map .rows Empty.elim]}</Group>
end ViewApi
namespace ViewApi
#eval (Counter.prepare Counter.initial .increment).toOption.map Counter.State.count
#eval (Form.prepare Form.blank .submit).isOk
#eval (Form.commit Form.edited (Form.prepare Form.edited .submit)).submitted.map Form.Name.value
#eval (KeyedList.prepare KeyedList.initial .reverse).toOption.map (fun s => s.rows.map KeyedList.Row.key)
#eval (KeyedList.prepare KeyedList.initial (.append 1 "Duplicate")).isOk
end ViewApi
namespace ViewApi
def checkedApp : CheckedView AppEvent AppField := ⟨app, by simp [app, View.valid, ElementProps.map, ElementContent.map, View.group, ElementProps.valid, ElementContent.allowsChildren, View.map, Counter.view, Counter.initial, Form.view, Form.blank, KeyedList.view, keyed, KeyedList.children, KeyedList.initial, KeyedList.identity, KeyedList.rowView]⟩
end ViewApi
