import ViewApi
import Lakeport.Core.Transition
namespace AppSlice
open ViewApi
abbrev Epoch := Lakeport.Epoch
abbrev Ticket := Lakeport.Ticket
/-- Only domain authority; views and adapter substates are reconstructed projections. -/
structure State where
  counter : Counter.State
  form : Form.State
  rows : List KeyedList.Row
  unique : (rows.map KeyedList.Row.key).Nodup
  nextKey : Nat
  allocated : rows.all (fun row => row.key < nextKey) = true
  epoch : Epoch
  serial : Nat
  pending : Bool
  answer : Option Nat
  deriving Repr

def initial : State := ⟨Counter.initial, Form.blank, KeyedList.initial.rows,
  KeyedList.initial.unique, 3, by decide, ⟨7, 0, 0⟩, 0, false, none⟩
/-- Explicit adapter: ownership comes from the app epoch, never a second stored owner. -/
def listState (s : State) : KeyedList.State :=
  ⟨s.rows, s.unique, s.epoch.owner, s.epoch.lifetime⟩
def current (s : State) : Ticket := ⟨s.epoch, s.serial⟩
inductive Action where
  | counter : Counter.Event → Action
  | form : Form.Event → Action
  | rows : KeyedList.Event → Action
  | request
  | reply (ticket : Ticket) (value : Nat)
  | reload (schema : Nat)
  deriving Repr
structure Event where
  epoch : Epoch
  action : Action
  deriving Repr
structure Field where
  epoch : Epoch
  field : Form.Field
  deriving Repr
inductive Error where
  | staleEpoch | staleReply | unsupportedSchema | keyReuse | viewInvalid
  | counter : Counter.Error → Error
  | form : Form.Error → Error
  | rows : KeyedList.Error → Error
  deriving Repr, DecidableEq
inductive Command where
  | fetch (ticket : Ticket) (query : String)
  deriving Repr, DecidableEq
abbrev Prepared := Lakeport.Prepared State Command

def prepareRows (s : State) (e : KeyedList.Event) : Except Error Prepared :=
    let nextKey := match e with | .append _ _ => s.nextKey + 1 | _ => s.nextKey
    let admitted := match e with | .append key _ => key == s.nextKey | _ => true
    if admitted then
      match KeyedList.prepare (listState s) e with
      | .error err => .error (.rows err)
      | .ok next =>
        if ha : next.rows.all (fun row => row.key < nextKey) = true then
          .ok ⟨{s with rows := next.rows, unique := next.unique, nextKey := nextKey, allocated := ha}, []⟩
        else .error .keyReuse
    else .error .keyReuse

def prepareAction (s : State) : Action → Except Error Prepared
  | .counter e => match Counter.prepare s.counter e with
    | .error err => .error (.counter err)
    | .ok next => .ok ⟨{s with counter := next}, []⟩
  | .form e => match Form.prepare s.form e with
    | .error err => .error (.form err)
    | .ok next => .ok ⟨{s with form := next}, []⟩
  | .rows e => prepareRows s e
  | .request =>
    let next := {s with serial := s.serial + 1, pending := true, answer := none}
    .ok ⟨next, [.fetch (current next) s.form.draft]⟩
  | .reply ticket value =>
    if ticket = current s ∧ s.pending = true then
      .ok ⟨{s with pending := false, answer := some value}, []⟩
    else .error .staleReply
  | .reload schema =>
    if schema = 1 then
      .ok ⟨{s with epoch := ⟨s.epoch.owner, s.epoch.lifetime, s.epoch.reload + 1⟩, pending := false}, []⟩
    else .error .unsupportedSchema

def prepare (s : State) (e : Event) : Except Error Prepared :=
  if e.epoch = s.epoch then prepareAction s e.action else .error .staleEpoch
abbrev Output := Lakeport.Output State Command Error
def commit (s : State) (result : Except Error Prepared) : Output := Lakeport.commit s result
def step (s : State) (e : Event) : Output := commit s (prepare s e)
def send (s : State) (action : Action) : Output := step s ⟨s.epoch, action⟩
def route (field : Field) (value : String) : Event :=
  ⟨field.epoch, .form (Form.route field.field value)⟩

theorem initial_keys : (initial.rows.map KeyedList.Row.key).Nodup := initial.unique
theorem initial_bound : initial.counter.count ≤ 10 := initial.counter.bounded
theorem preserved_keys (s : State) (e : Event) :
    ((step s e).state.rows.map KeyedList.Row.key).Nodup := (step s e).state.unique
theorem preserved_bound (s : State) (e : Event) :
    (step s e).state.counter.count ≤ 10 := (step s e).state.counter.bounded
theorem rejection_atomic (s : State) (e : Event) (err : Error)
    (h : prepare s e = .error err) : step s e = ⟨s, [], some err⟩ := by
  simp [step, h, commit]
theorem stale_epoch (s : State) (e : Event) (h : e.epoch ≠ s.epoch) :
    step s e = ⟨s, [], some .staleEpoch⟩ := by
  simp [step, prepare, h, commit]
theorem stale_ticket (s : State) (ticket : Ticket) (value : Nat)
    (h : ticket ≠ current s) :
    send s (.reply ticket value) = ⟨s, [], some .staleReply⟩ := by
  simp only [send, step, prepare]
  change commit s (if ticket = current s ∧ s.pending = true then
    .ok ⟨{s with pending := false, answer := some value}, []⟩
    else .error .staleReply) = _
  rw [ite_eq_right (by intro ht; exact h ht.1)]
  rfl
theorem adapter_keys (s : State) : (listState s).rows = s.rows := rfl
theorem adapter_owner (s : State) : (listState s).owner = s.epoch.owner := rfl
theorem adapter_counter (s : State) :
    prepareAction s (.counter .increment) =
      (match Counter.prepare s.counter .increment with
       | .error e => .error (.counter e)
       | .ok next => .ok ⟨{s with counter := next}, []⟩) := rfl
theorem identity_stable (s t : State) (r : KeyedList.Row)
    (ho : s.epoch.owner = t.epoch.owner) (hl : s.epoch.lifetime = t.epoch.lifetime) :
    KeyedList.identity (listState s) r = KeyedList.identity (listState t) r :=
  KeyedList.identity_stable _ _ _ ho hl

/-- Public plain-data snapshot. Proofs are rebuilt by validation, not deserialized. -/
structure Snapshot where
  schema : Nat
  count : Nat
  draft : String
  submitted : Option String
  rows : List KeyedList.Row
  nextKey : Nat
  deriving Repr
inductive MigrationError where
  | schema | count | keys | name | allocator | viewInvalid
  deriving Repr, DecidableEq
def restoreName : Option String → Except MigrationError (Option Form.Name)
  | none => .ok none
  | some value => match Form.validate value with
    | .error _ => .error .name
    | .ok n => .ok (some n)
def migrate (old : Snapshot) (epoch : Epoch) : Except MigrationError State := do
  if old.schema ≠ 1 then throw .schema
  if h : old.count ≤ 10 then
    if hu : (old.rows.map KeyedList.Row.key).Nodup then
      if ha : old.rows.all (fun row => row.key < old.nextKey) = true then
        let name ← restoreName old.submitted
        return ⟨⟨old.count, h⟩, ⟨old.draft, name⟩, old.rows, hu,
          old.nextKey, ha, epoch, 0, false, none⟩
      else throw .allocator
    else throw .keys
  else throw .count

def snapshot (s : State) : Snapshot :=
  ⟨1, s.counter.count, s.form.draft, s.form.submitted.map Form.Name.value, s.rows, s.nextKey⟩
/-- View events carry the exact current epoch; projections do not own mutable state. -/
def view (s : State) : View Event Field :=
  <Group>{[
    (Counter.view s.counter).map (fun e => ⟨s.epoch, .counter e⟩) Empty.elim,
    (Form.view s.form).map (fun e => ⟨s.epoch, .form e⟩) (fun f => ⟨s.epoch, f⟩),
    (KeyedList.view (listState s)).map (fun e => ⟨s.epoch, .rows e⟩) Empty.elim,
    .element { content := .button, label := "Search", enabled := true, bindings := .ofList [⟨.click, ⟨s.epoch, .request⟩⟩] } [(.position 0, .text "Search")],
    <Text value={if s.pending then "Pending" else toString s.answer}/>]}</Group>
/-- Validator is mandatory at the provisional renderer boundary. No fallback tree. -/
def checkedView (s : State) : Option (CheckedView Event Field) :=
  checkView (view s)

/-- Host-facing publication gate: projection validation failure rolls back the full state
and suppresses every command. `step` alone is the internal transition model. -/
def hostStep (s : State) (e : Event) : Output :=
  Lakeport.publishChecked view .viewInvalid s (prepare s e)
theorem host_rejection_atomic (s : State) (e : Event) (err : Error)
    (h : prepare s e = .error err) : hostStep s e = ⟨s, [], some err⟩ := by
  simp [hostStep, h, Lakeport.publishChecked]
theorem accepted_view_valid (s : State) (e : Event)
    (h : (hostStep s e).rejected = none) : (view (hostStep s e).state).valid = true :=
  Lakeport.publish_accepted_valid view Error.viewInvalid s (prepare s e) h
theorem host_all_rejections_atomic (s : State) (e : Event)
    (h : (hostStep s e).rejected ≠ none) :
    (hostStep s e).state = s ∧ (hostStep s e).commands = [] :=
  Lakeport.publish_rejected_atomic view Error.viewInvalid s (prepare s e) h
theorem host_accepted_exact_tree (s : State) (e : Event)
    (h : (hostStep s e).rejected = none) :
    ∃ c : CheckedView Event Field,
      checkView (view (hostStep s e).state) = some c ∧
      c.tree = view (hostStep s e).state :=
  Lakeport.publish_accepted_exact_tree view Error.viewInvalid s (prepare s e) h

structure RestoreOutput where
  state : State
  rejected : Option MigrationError
  deriving Repr
/-- Snapshot activation always starts a fresh reload epoch. No old pending ticket survives. -/
def restore (s : State) (old : Snapshot) : RestoreOutput :=
  match migrate old ⟨s.epoch.owner, s.epoch.lifetime, s.epoch.reload + 1⟩ with
  | .error err => ⟨s, some err⟩
  | .ok next => if (view next).valid then ⟨next, none⟩ else ⟨s, some .viewInvalid⟩
theorem restore_rejected (s : State) (old : Snapshot) (err : MigrationError)
    (h : migrate old ⟨s.epoch.owner, s.epoch.lifetime, s.epoch.reload + 1⟩ = .error err) :
    restore s old = ⟨s, some err⟩ := by simp [restore, h]

/-- A decoded transport record, not a byte codec. Exact tag/arity and natural parsing. -/
structure Wire where
  epoch : Epoch
  tag : String
  args : List String
  deriving Repr
inductive DecodeError where | tagOrArity | natural deriving Repr, DecidableEq
def natArg (s : String) : Except DecodeError Nat :=
  match s.toNat? with | some n => .ok n | none => .error .natural
def decode (w : Wire) : Except DecodeError Event := do
  let action ← match w.tag, w.args with
    | "counter.increment", [] => pure (.counter .increment)
    | "form.edit", [value] => pure (.form (.edit value))
    | "form.submit", [] => pure (.form .submit)
    | "rows.reverse", [] => pure (.rows .reverse)
    | "rows.remove", [key] => pure (.rows (.remove (← natArg key)))
    | "rows.append", [key, label] => pure (.rows (.append (← natArg key) label))
    | "resource.request", [] => pure .request
    | "resource.reply", [owner, lifetime, reload, request, value] =>
      pure (.reply ⟨⟨← natArg owner, ← natArg lifetime, ← natArg reload⟩, ← natArg request⟩ (← natArg value))
    | "lifecycle.reload", [schema] => pure (.reload (← natArg schema))
    | _, _ => throw .tagOrArity
  pure ⟨w.epoch, action⟩
inductive ReceiveError where
  | decode : DecodeError → ReceiveError
  | transition : Error → ReceiveError
  deriving Repr, DecidableEq
structure Boundary where
  state : State
  commands : List Command
  error : Option ReceiveError
  deriving Repr
def receive (s : State) (wire : Wire) : Boundary :=
  match decode wire with
  | .error err => ⟨s, [], some (.decode err)⟩
  | .ok e => let out := hostStep s e
             ⟨out.state, out.commands, out.rejected.map ReceiveError.transition⟩
theorem decode_atomic (s : State) (wire : Wire) (err : DecodeError)
    (h : decode wire = .error err) : receive s wire = ⟨s, [], some (.decode err)⟩ := by
  simp [receive, h]
end AppSlice
namespace AppSlice
open ViewApi
theorem view_keys (s : State) :
    (rootKeys ((KeyedList.view (listState s)).map
      (fun e => (⟨s.epoch, .rows e⟩ : Event)) (Empty.elim : Empty → Field))).Nodup := by
  rw [map_keys]
  exact KeyedList.unique_children (listState s)
/-- Migration success can only return an inhabited valid-state type. -/
theorem migration_keys (old : Snapshot) (epoch : Epoch) (next : State)
    (_ : migrate old epoch = .ok next) : (next.rows.map KeyedList.Row.key).Nodup := next.unique
theorem migration_bound (old : Snapshot) (epoch : Epoch) (next : State)
    (_ : migrate old epoch = .ok next) : next.counter.count ≤ 10 := next.counter.bounded

def edited : State := (step initial (route ⟨initial.epoch, .name⟩ "Ada")).state
def submitted : State := (send edited (.form .submit)).state
def incremented : State := (send submitted (.counter .increment)).state
def waiting : State := (send incremented .request).state
def waitingAgain : State := (send waiting .request).state
def reloaded : State := (send waiting (.reload 1)).state
def reversed : State := (send incremented (.rows .reverse)).state
example : submitted.form.submitted.map Form.Name.value = some "Ada" := rfl
example : incremented.counter.count = 1 := rfl
example : (send initial (.form .submit)).rejected = some (.form .required) := rfl
example : (send incremented .request).commands = [.fetch (current waiting) "Ada"] := rfl
example : (send waiting (.reply (current waiting) 42)).state.answer = some 42 := rfl
example : (send waitingAgain (.reply (current waiting) 42)).rejected = some .staleReply := rfl
example : (send reloaded (.reply (current waiting) 42)).rejected = some .staleReply := rfl
example : (step reloaded ⟨waiting.epoch, .counter .increment⟩).rejected = some .staleEpoch := rfl
example : (send waiting (.reload 2)).rejected = some .unsupportedSchema := rfl
example : reversed.rows.map KeyedList.Row.key = [2, 1] := rfl
example : KeyedList.identity (listState incremented) ⟨1, "One"⟩ =
    KeyedList.identity (listState reversed) ⟨1, "One"⟩ := rfl
example : (send incremented (.rows (.append 1 "Duplicate"))).rejected = some .keyReuse := rfl
example : (send incremented (.rows (.append 3 "Three"))).state.rows.map KeyedList.Row.key = [1, 2, 3] := rfl
example : (send incremented (.rows (.remove 1))).state.rows.map KeyedList.Row.key = [2] := rfl
example : (migrate (snapshot incremented) reloaded.epoch).toOption.map (fun s => s.counter.count) = some 1 := rfl
example : (migrate ⟨1, 11, "", none, [], 3⟩ initial.epoch).isOk = false := rfl
example : (migrate ⟨1, 1, "", some "", [], 3⟩ initial.epoch).isOk = false := rfl
example : (migrate ⟨1, 1, "", none, [⟨1, "a"⟩, ⟨1, "b"⟩], 3⟩ initial.epoch).isOk = false := rfl
#eval (receive initial ⟨initial.epoch, "form.edit", ["Ada"]⟩).state.form.draft
#eval (receive initial ⟨initial.epoch, "rows.remove", ["oops"]⟩).error
#eval (receive initial ⟨initial.epoch, "form.submit", ["extra"]⟩).error
#eval (receive initial ⟨initial.epoch, "form.edit", ["Ada"]⟩).state.form.draft
#eval incremented.counter.count
#eval (send waiting .request).commands
#eval (send reloaded (.reply (current waiting) 42)).rejected
#eval reversed.rows.map KeyedList.Row.key
#eval (checkedView reversed).isSome
end AppSlice
namespace AppSlice
open ViewApi
theorem allocated_row (s : State) (r : KeyedList.Row) (h : r ∈ s.rows) : r.key < s.nextKey := by
  have ha := List.all_eq_true.mp s.allocated r h
  simpa using ha

def cap : State := {incremented with counter := ⟨10, by decide⟩}
def deleted : State := (send incremented (.rows (.remove 1))).state
def added : State := (send deleted (.rows (.append 3 "New"))).state
example : send cap (.counter .increment) = ⟨cap, [], some (.counter .cap)⟩ := rfl
example : send initial (.form .submit) = ⟨initial, [], some (.form .required)⟩ := rfl
example : send added (.rows (.append 1 "Reused")) = ⟨added, [], some .keyReuse⟩ := rfl
example : added.rows.map KeyedList.Row.key = [2, 3] := rfl
example : added.nextKey = 4 := rfl
example : (migrate (snapshot added) reloaded.epoch).toOption.map State.nextKey = some 4 := rfl
example : (migrate ⟨1, 1, "", none, [⟨3, "invalid frontier"⟩], 3⟩ initial.epoch).isOk = false := rfl
#eval (hostStep cap ⟨cap.epoch, .counter .increment⟩).rejected
#eval (hostStep added ⟨added.epoch, .rows (.append 1 "Reused")⟩).commands
#eval (restore added (snapshot added)).state.nextKey
#eval (restore added (snapshot added)).state.epoch.reload
#eval (hostStep waiting ⟨waiting.epoch, .reply (current waiting) 42⟩).state.answer
end AppSlice
