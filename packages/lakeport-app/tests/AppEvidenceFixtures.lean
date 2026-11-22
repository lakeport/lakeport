import ConsumerWitnesses
import ConsumerCounterexamples
import SignalConsumers
import InterfaceEvidence
import RowEvidence
import RuntimeEvidence
import Lean
namespace AppEvidence
open Lakeport Lakeport.App Lakeport.Signals ViewApi ReactiveApp
set_option maxRecDepth 10000
set_option maxHeartbeats 4000000

def viewFor (kind : Nat) : ViewPlan schema :=
  if kind = 1 then {viewPlan with render := fun input =>
    match input.val with
    | .pair domain _ => match decode domain with
      | some state => if state.pending then .error .invalidView else render input
      | none => .error .schema
    | _ => .error .schema}
  else viewPlan
def plan (kind : Nat := 0) : RuntimePlan schema :=
  ⟨viewFor kind,⟨fun state => if kind = 2 ∧ state.canonical.decoded.pending then .error .resource else .ok []⟩,
    Fixtures.appReactions,64,4⟩
def initial (kind : Nat := 0) : Except ExternalAbort (Aggregate (plan kind)) :=
  initializeApp (plan kind) (encode AppSlice.initial) table {} 128

def sameAggregate (old next : Aggregate p) : Bool :=
  old.staged.canonical.domain == next.staged.canonical.domain &&
  old.staged.canonical.table.authority == next.staged.canonical.table.authority &&
  old.staged.canonical.table.bindings == next.staged.canonical.table.bindings &&
  old.staged.subscriptions == next.staged.subscriptions && old.observers == next.observers &&
  old.input.val == next.input.val && reprStr old.tree.tree == reprStr next.tree.tree &&
  old.commitId == next.commitId && old.jobsLeft == next.jobsLeft &&
  old.enabled == next.enabled && old.terminal == next.terminal

def send (action : AppSlice.Action) : TxnM schema Unit :=
  .dispatch (.event ⟨AppSlice.initial.epoch,action⟩) (.pure ())
def failureExact (kind budget : Nat) : Bool := (initial kind).toOption.any (fun old =>
  let report := stepExternal schema (plan kind) old true (send .request) budget
  report.disposition == .rejected && sameAggregate old report.state && report.commands.isEmpty)
def lateFailureExact : Bool := (initial 0).toOption.any (fun old =>
  let report := stepExternal schema (plan 0) old true Fixtures.nestedLateFailure 128
  report.disposition == .rejected && sameAggregate old report.state && report.commands.isEmpty)

def afterCount (old : Aggregate (plan 0)) (n : Nat) : Aggregate (plan 0) :=
  (List.range n).foldl (fun old _ => (stepExternal schema (plan 0) old true (send (.counter .increment)) 128).state) old

def counter : Bool := (initial 0).toOption.any (fun old =>
  (List.range 11).all (fun n =>
    let state := afterCount old n
    state.staged.canonical.decoded.counter.count == n && state.commitId.value == n &&
    (Fixtures.summarize state.tree.tree).any (fun summary => summary.count == toString n && summary.enabled == (n < 10))) &&
  let cap := afterCount old 10
  let rejected := stepExternal schema (plan 0) cap true (send (.counter .increment)) 128
  rejected.disposition == .rejected && sameAggregate cap rejected.state && rejected.commands.isEmpty)

def form : Bool := Fixtures.ada_submitted &&
  (Fixtures.summaryAfter [.form (.edit "Ada"),.form .submit]).any (fun view => view.draft == "Ada" && view.error.isNone) &&
  (initial 0).toOption.any (fun old =>
    let rejected := stepExternal schema (plan 0) old true (send (.form .submit)) 128
    rejected.disposition == .rejected && sameAggregate old rejected.state && rejected.commands.isEmpty)

def keys : Bool := Fixtures.rows_keys && reverse_surviving_handles && remove_disposes_owner &&
  remove_preserves_survivor && append_fresh_and_frontier &&
  (Fixtures.summaryAfter [.rows .reverse]).any (fun view => view.keys.map Identity.key == [2,1]) &&
  (Fixtures.summaryAfter [.rows .reverse,.rows (.remove 1)]).any (fun view => view.keys.map Identity.key == [2]) &&
  (Fixtures.reverseRemoveAppend.toOption.bind (fun state => (Fixtures.advance state (.rows (.append 1 "reuse"))).toOption)).isNone

def requestReplies : Bool := Fixtures.requestTwice.toOption.any (fun state =>
  (Fixtures.advance state (.reply ⟨AppSlice.initial.epoch,1⟩ 17)).toOption.isNone &&
  (Fixtures.advance state (.reply ⟨AppSlice.initial.epoch,2⟩ 19)).toOption.any (fun next => next.decoded.answer == some 19)) &&
  ordered_commands

def malformedOutput : Bool :=
  let changed : Canonical schema := {ReactiveApp.initial with table := {ReactiveApp.initial.table with
    bindings := ⟨handle 0 .string,.source 0⟩ :: ReactiveApp.initial.table.bindings.tail}}
  (checkProjection schema changed).toOption.isNone

def malformedGeneration : Bool :=
  let changed : Canonical schema := {ReactiveApp.initial with table := {ReactiveApp.initial.table with
    bindings := ⟨{countHandle.val with generation := 1},.source 0⟩ :: ReactiveApp.initial.table.bindings.tail}}
  (checkProjection schema changed).toOption.isNone

def malformedEpoch : Bool :=
  let changed : Canonical schema := {ReactiveApp.initial with table := {ReactiveApp.initial.table with
    authority := {ReactiveApp.initial.table.authority with graphEpoch := 1}}}
  (checkProjection schema changed).toOption.isNone

def actualFault : TxnM schema Unit :=
  .dispatch (ReactiveApp.send (.rows (.append 3 "Three")))
    (.dispatch (ReactiveApp.send (.rows (.remove 3)))
      (.read (.read (⟨rowThree,rfl⟩ : TypedHandle (.prod .nat .string)) (fun _ => .pure ())) .pure))
def actualFaultExpected : Bool :=
  match prepareTxn schema 8 8 ReactiveApp.stagedInitial actualFault with
  | .error ⟨.semantic,2,.tentative 0⟩ => true
  | _ => false

def declarationRollback : Bool :=
  let report := attempt schema 8 8 ReactiveApp.stagedInitial
    (.dispatch (.subscribe (ReactiveApp.declaration 1)) .reject : TxnM schema Unit)
  report.state.subscriptions == ⟨0,[]⟩ && report.commands.isEmpty && report.rejected.isSome

def lifetimeDenied : Bool :=
  (checkProjection schema (canonical {AppSlice.initial with epoch := ⟨7,1,0⟩})).toOption.isNone
def nestedSingle : Bool := (initial 0).toOption.any (fun old =>
  let program : TxnM schema Unit := (send (.counter .increment)).bind (fun _ => send (.counter .increment))
  let report := stepExternal schema (plan 0) old true program 128
  report.disposition == .external && report.state.commitId.value == 1 &&
  report.state.staged.canonical.decoded.counter.count == 2 && report.commands.isEmpty &&
  report.publicationTrace == [.snapshot ⟨1⟩,.observationPhase ⟨1⟩])
def coalescingOrder : Bool :=
  coalesce [1,0] [⟨0,.nat 2,.nat 0⟩,⟨1,.nat 2,.nat 0⟩,⟨2,.nat 2,.nat 0⟩] == [1,0,2]
def adminChecks : Bool := (RuntimeSmoke.initial 3 1 0).toOption.any (fun old =>
  let changed := stepExternal RuntimeSmoke.schema (RuntimeSmoke.plan 3) old true (RuntimeSmoke.event 1) 20
  match prepareQueued RuntimeSmoke.schema (RuntimeSmoke.plan 3) changed.state 20 with
  | .prepared proposal =>
    let next := proposal.prepared.state
    proposal.kind == .adminConsumed && proposal.prepared.commands.isEmpty &&
    next.staged.canonical.domain == changed.state.staged.canonical.domain &&
    next.staged.canonical.table.authority == changed.state.staged.canonical.table.authority &&
    next.staged.canonical.table.bindings == changed.state.staged.canonical.table.bindings &&
    next.staged.subscriptions == changed.state.staged.subscriptions &&
    reprStr next.tree.tree == reprStr changed.state.tree.tree && next.input.val == changed.state.input.val &&
    next.observers.dirty.isEmpty && next.commitId.value == changed.state.commitId.value + 1 &&
    next.jobsLeft + 1 == changed.state.jobsLeft && RuntimeSmoke.baselines next == [(0,.nat 1,.nat 1)]
  | _ => false)
def hostExact : Bool := (RuntimeSmoke.initial 3 1 0).toOption.any (fun old =>
  let changed := stepExternal RuntimeSmoke.schema (RuntimeSmoke.plan 3) old true (RuntimeSmoke.event 1) 20
  let report := runQueued RuntimeSmoke.schema (RuntimeSmoke.plan 3) changed.state false 20
  report.disposition == .hostRejected && sameAggregate changed.state report.state && report.commands.isEmpty)
def terminalPending : Bool := (RuntimeSmoke.initial 3 0 0).toOption.any (fun old =>
  let changed := stepExternal RuntimeSmoke.schema (RuntimeSmoke.plan 3) old true (RuntimeSmoke.event 1) 20
  let halted := {changed.state with terminal := true}
  let queued := runQueued RuntimeSmoke.schema (RuntimeSmoke.plan 3) halted true 20
  let external := stepExternal RuntimeSmoke.schema (RuntimeSmoke.plan 3) halted true (RuntimeSmoke.event 2) 20
  sameAggregate halted queued.state && sameAggregate halted external.state &&
  queued.ready == .halted && external.ready == .halted && !external.inputConsumed)
def unknownCrossEpoch : Bool :=
  (sanitize ReactiveApp.initial.table ⟨.semantic,0,some (rebaseHandle 999 countHandle.val),[]⟩).subject == .none

def survivingRowReply : Bool :=
  (stage Rows.schema Rows.initialCanonical (Rows.event (.request 2)) 0).toOption.any (fun requested =>
    (stage Rows.schema requested.state (Rows.event (.remove 1)) 1).toOption.any (fun removed =>
      (stage Rows.schema removed.state (Rows.event (.reply ⟨AppSlice.initial.epoch,2,1⟩ 23)) 2).toOption.any (fun replied =>
        replied.state.decoded.answers == [(2,23)] && replied.state.decoded.pending.isEmpty &&
        decide (Live replied.state.table Rows.rowSourceTwo) && decide (Live replied.state.table Rows.rowAnswerTwo) &&
        !decide (Live replied.state.table Rows.rowSourceOne) && !decide (Live replied.state.table Rows.rowAnswerOne) &&
        (prepareView Rows.viewPlan replied.state 128 128 0).toOption.isSome)))
def twoAllocationFault : TxnM schema Unit :=
  .dispatch (ReactiveApp.send (.rows (.append 3 "Three")))
    (.dispatch (ReactiveApp.send (.rows (.append 4 "Four")))
      (.dispatch (ReactiveApp.send (.rows (.remove 4)))
        (.read (.read (⟨rowFour,rfl⟩ : TypedHandle (.prod .nat .string)) (fun _ => .pure ())) .pure)))
def actualTwoAllocationFault : Bool :=
  let outcome := prepareTxn schema 8 16 ReactiveApp.stagedInitial twoAllocationFault
  let rejected := attempt schema 8 16 ReactiveApp.stagedInitial twoAllocationFault
  (match outcome with | .error ⟨.semantic,3,.tentative 1⟩ => true | _ => false) &&
  rejected.state.canonical.domain == ReactiveApp.initial.domain &&
  rejected.state.canonical.table.authority == ReactiveApp.initial.table.authority &&
  rejected.state.canonical.table.bindings == ReactiveApp.initial.table.bindings &&
  rejected.state.subscriptions == ReactiveApp.stagedInitial.subscriptions && rejected.commands.isEmpty

end AppEvidence
