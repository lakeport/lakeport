import AppProjectionProofs
import Lakeport.App.Reaction
namespace ReactiveApp.Fixtures
open Lakeport Lakeport.App Lakeport.Signals ViewApi
set_option maxRecDepth 10000
set_option maxHeartbeats 4000000

def initial : Canonical schema := canonical AppSlice.initial
def event (state : Canonical schema) (action : AppSlice.Action) : AppSlice.Event :=
  ⟨state.decoded.epoch, action⟩
def advance (state : Canonical schema) (action : AppSlice.Action) : Except TxnFault (Canonical schema) :=
  (stage schema state (event state action) 0).map Prepared.state

def reverseRemoveAppend : Except TxnFault (Canonical schema) := do
  let reversed ← advance initial (.rows .reverse)
  let removed ← advance reversed (.rows (.remove 1))
  advance removed (.rows (.append 3 "Three"))
def adaSubmit : Except TxnFault (Canonical schema) := do
  let edited ← advance initial (.form (.edit "Ada"))
  advance edited (.form .submit)
def requestTwice : Except TxnFault (Canonical schema) := do
  let first ← advance initial .request
  advance first .request

def countRead : ReadM [] Nat := .read countHandle (fun value => .pure (natValue value))
def stagedReadSelected : TxnM schema Unit :=
  .dispatch (.event ⟨AppSlice.initial.epoch, .counter .increment⟩)
    (.read countRead (fun n => if n = 1 then
      .dispatch (.event ⟨AppSlice.initial.epoch, .request⟩) (.pure ()) else .reject))
def nestedLateFailure : TxnM schema Unit :=
  (TxnM.dispatch (.event ⟨AppSlice.initial.epoch, .request⟩) (.pure ()) : TxnM schema Unit).bind
    (fun _ => (TxnM.dispatch (.event ⟨AppSlice.initial.epoch, .rows (.append 3 "Three")⟩) (.pure ()) : TxnM schema Unit).bind
      (fun _ => .reject))
def stagedInitial : Staged schema := ⟨initial, {}⟩

structure ViewSummary where
  count : String
  enabled : Bool
  draft : String
  error : Option String
  keys : List Identity
  resource : String
  deriving Repr, DecidableEq

def summarize (tree : View Term Term) : Option ViewSummary :=
  match tree with
  | .element _ [(_, .element _ [(_, .text count), (_, .element increment _)]),
      (_, .element _ [(_, .element input _), (_, .element _ _)]),
      (_, .element _ rows), (_, .element _ _), (_, .text resource)] =>
      match input.content with
      | .input field => some ⟨count, increment.enabled, field.value, field.error,
          rows.filterMap (fun p => match p.1 with | .keyed k => some k | .position _ => none), resource⟩
      | _ => none
  | _ => none

def summary (state : Canonical schema) : Option ViewSummary :=
  (prepareView viewPlan state 4 30 0).toOption.bind (fun prepared => summarize prepared.view.tree)
def summaryAfter (actions : List AppSlice.Action) : Option ViewSummary :=
  (actions.foldl (fun (state : Except TxnFault (Canonical schema)) action => state.bind (fun state => advance state action)) (.ok initial)).toOption.bind summary

def declaration (parameter : Nat) (owner : RawHandle := countHandle.val) : SubDecl :=
  ⟨⟨owner, 0⟩, countHandle.val, 0, .nat parameter⟩
/-- The schema's sole signature registry admits this named count observer.
    Its body is ordinary staged domain work; it releases no command. -/
def appReactions : ReactionRegistry schema where
  body := fun _ _ _ _ _ _ =>
    .dispatch (.event ⟨AppSlice.initial.epoch, .request⟩) (.pure ())

def subscriptionIds (program : TxnM schema Unit) : Option (Nat × List Nat) :=
  (prepareTxn schema 4 30 stagedInitial program).toOption.map
    (fun prepared => (prepared.state.subscriptions.next, prepared.state.subscriptions.records.map SubRecord.id))
def identical : TxnM schema Unit :=
  dispatchActions schema [.subscribe (declaration 0), .subscribe (declaration 0)]
def changed : TxnM schema Unit :=
  dispatchActions schema [.subscribe (declaration 0), .subscribe (declaration 1)]
def unsubResub : TxnM schema Unit :=
  dispatchActions schema [.subscribe (declaration 0), .unsubscribe (declaration 0).key, .subscribe (declaration 0)]

def identical_id : Bool := subscriptionIds identical == some (1,[0])
def changed_id : Bool := subscriptionIds changed == some (2,[1])
def unsub_resub_id : Bool := subscriptionIds unsubResub == some (2,[1])

theorem cap_error : AppSlice.prepare AppSlice.cap ⟨AppSlice.cap.epoch, .counter .increment⟩ =
    .error (.counter .cap) := by rfl
theorem blank_error : AppSlice.prepare AppSlice.initial ⟨AppSlice.initial.epoch, .form .submit⟩ =
    .error (.form .required) := by rfl
def ada_submitted : Bool := adaSubmit.toOption.map (fun state => state.decoded.form.submitted.map Form.Name.value) == some (some "Ada")
def rows_keys : Bool := reverseRemoveAppend.toOption.map (fun state => state.decoded.rows.map KeyedList.Row.key) == some [2,3]
def requests_serial : Bool := requestTwice.toOption.map (fun state => state.decoded.serial) == some 2

def staged_selected : Bool := (prepareTxn schema 4 30 stagedInitial stagedReadSelected).toOption.map
    (fun p => (p.state.canonical.decoded.counter.count, p.state.canonical.decoded.serial, p.commands)) ==
      some (1,1,[commandEncode (.fetch ⟨AppSlice.initial.epoch,1⟩ "")])

def late_failure_atomic : Bool :=
    (attempt schema 4 30 stagedInitial nestedLateFailure).state.canonical.domain == initial.domain &&
    (attempt schema 4 30 stagedInitial nestedLateFailure).state.canonical.table.bindings == initial.table.bindings &&
    (attempt schema 4 30 stagedInitial nestedLateFailure).state.canonical.table.authority.issued == initial.table.authority.issued &&
    (attempt schema 4 30 stagedInitial nestedLateFailure).state.canonical.table.authority.disposed == initial.table.authority.disposed &&
    (attempt schema 4 30 stagedInitial nestedLateFailure).state.canonical.table.authority.nextIndex == initial.table.authority.nextIndex &&
    (attempt schema 4 30 stagedInitial nestedLateFailure).state.subscriptions == stagedInitial.subscriptions &&
    (attempt schema 4 30 stagedInitial nestedLateFailure).commands == []

theorem initial_productive : ∃ depth budget, ∃ result : PreparedView viewPlan initial budget,
    prepareView viewPlan initial depth budget 0 = .ok result :=
  prepareView_productive AppSlice.initial initial_owners

theorem bad_event_code : admitRoute Routes.eventRepr (fun _ => true) .nat (.nat 0) = .error .wrongCode := by rfl
theorem malformed_event : admitRoute Routes.eventRepr (fun _ => true) Routes.eventCode .unit = .error .noncanonical := by rfl


/-- A recycled index never authorizes a different full handle, including in
    diagnostic export. This challenges index-only membership mutations. -/
def same_index_subject_denied : Bool :=
  let stale := {countHandle.val with generation := 1}
  (sanitize initial.table ⟨.semantic,0,some stale,[]⟩).subject == .none
end ReactiveApp.Fixtures
