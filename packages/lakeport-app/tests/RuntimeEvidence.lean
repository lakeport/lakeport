import Lakeport.App.Gates
namespace RuntimeSmoke
open Lakeport Lakeport.App Lakeport.Signals ViewApi
set_option maxRecDepth 4000
set_option maxHeartbeats 1000000

def natRepr : UserTypeRepr [] Nat .nat :=
  ⟨Term.nat, (fun term => match term with | .nat n => some n | _ => none), fun _ => rfl, fun _ => .nat⟩
def hCount : TypedHandle .nat := ⟨⟨0, 0, 0, 0, 0, 0, .nat⟩, rfl⟩
def hOwner : TypedHandle .unit := ⟨⟨0, 0, 0, 1, 1, 0, .unit⟩, rfl⟩
def table : IdentityTable [] :=
  ⟨⟨0, 0, 0, 2, [hCount.val, hOwner.val], []⟩,
    [⟨hCount.val, .source 0⟩, ⟨hOwner.val, .source 1⟩]⟩
def registry : CheckedRegistry [] 0 := ⟨by decide, [], by simp [Registry.valid], by decide⟩
abbrev schema : Schema where
  Domain := Nat
  Event := Nat
  Command := Nat
  Error := Unit
  declarations := []
  domainCode := .nat
  domainRepr := natRepr
  moduleEpoch := ⟨0⟩
  registry := registry
  sources := fun id => if id = 0 then some ⟨.nat, fun n => some ⟨.nat n, .nat⟩⟩
    else if id = 1 then some ⟨.unit, fun _ => some ⟨.unit, .unit⟩⟩ else none
  commandCode := .nat
  commandRepr := natRepr
  errorCode := fun _ => .denied
  reconcile := fun _ t next => if next = 200 then
    match retire t hOwner.val with | .error _ => .error 0 | .ok t => .ok t
    else .ok t
  tableValid := fun _ _ => true
  maxSubscriptions := 4
  reactions := fun id => if id = 0 then some ⟨.nat, .nat⟩ else none
  prepare := fun state event => if event = 99 then .error ()
    else if event ≥ 1000 then .ok ⟨state, [event]⟩
    else .ok ⟨event, if event = 42 then [42] else []⟩

def natValue (value : Val [] .nat) : Nat := by
  rcases value with ⟨term, typed⟩
  cases term
  case nat n => exact n
  all_goals exact False.elim (by cases typed)

def view : ViewPlan schema where
  Field := Nat
  eventCode := .nat
  eventRepr := natRepr
  fieldCode := .nat
  fieldRepr := natRepr
  inputCode := .nat
  readInputs := fun _ => .read hCount .pure
  render := fun input => .ok (.group [.text (toString (natValue input)), .element { content := .button, label := "Set", bindings := .ofList [⟨.click, natValue input⟩] } [(.position 0, .text "Set")]])
  eventCurrent := fun _ _ => true
  fieldCurrent := fun _ _ => true

def reactions : ReactionRegistry schema where
  body := fun id signature known parameter previous seen => by
    change (if id = 0 then some ⟨.nat, .nat⟩ else none) = some signature at known
    split at known
    · cases known
      let p := natValue parameter
      let a := natValue previous
      let b := natValue seen
      let bDecl : Nat → SubDecl := fun parameter => ⟨⟨hOwner.val, 0⟩, hCount.val, 0, .nat parameter⟩
      exact if p = 1 then .reject
        else if p = 2 then .dispatch (.event (b + 1)) (.pure ())
        else if p = 4 ∧ a = 0 then .reject
        else if p = 5 then .dispatch (.event 2) (.pure ())
        else if p = 6 then .dispatch (.event 0) (.pure ())
        else if p = 7 then .dispatch (.event 200) (.pure ())
        else if p = 8 then .dispatch (.subscribe (bDecl 1)) (.pure ())
        else if p = 9 then .dispatch (.unsubscribe (bDecl 0).key) (.dispatch (.subscribe (bDecl 0)) (.pure ()))
        else .dispatch (.event (1000 + a * 100 + b)) (.pure ())
    · contradiction

def plan (jobs : Nat := 3) : RuntimePlan schema := ⟨view, ⟨fun _ => .ok []⟩, reactions, 8, jobs⟩
def declaration (parameter : Nat) : SubDecl := ⟨⟨hOwner.val, 0⟩, hCount.val, 0, .nat parameter⟩
def subscriptions (parameter : Nat) : SubTable := ⟨1, [⟨0, declaration parameter⟩]⟩
def initial (jobs parameter count : Nat) := initializeApp (plan jobs) (.nat count) table (subscriptions parameter) 20

def event (n : Nat) : TxnM schema Unit := .dispatch (.event n) (.pure ())
def batch (ns : List Nat) : TxnM schema Unit := dispatches schema ns

def baselines (a : Aggregate (plan jobs)) : List (Nat × Term × Term) :=
  a.observers.values.map (fun v => (v.subId, v.lastAttempted, v.lastSeen))

def seedFinal : Bool :=
  (initializeApp (plan 3) (.nat 0) table {} 20).toOption.any (fun a =>
    let r := stepExternal schema (plan 3) a true
      (.dispatch (.subscribe (declaration 0)) (.dispatch (.event 2) (.pure ()))) 20
    r.state.staged.canonical.domain == .nat 2 && baselines r.state == [(0, .nat 2, .nat 2)] &&
      r.state.observers.dirty == [] && r.commands == [] && r.state.commitId.value == 1)

def pair02 : Bool := (initial 3 0 0).toOption.any (fun a =>
  let changed := stepExternal schema (plan 3) a true (batch [1, 2]) 20
  let attempted := runQueued schema (plan 3) changed.state true 20
  changed.state.observers.dirty == [0] && baselines changed.state == [(0, .nat 0, .nat 2)] &&
    attempted.commands == [.nat 1002] && attempted.state.observers.dirty == [] &&
    baselines attempted.state == [(0, .nat 2, .nat 2)] && attempted.state.jobsLeft == 2)

def aba : Bool := (initial 3 0 0).toOption.any (fun a =>
  let changed := stepExternal schema (plan 3) a true (batch [1, 0]) 20
  changed.state.observers.dirty == [] && baselines changed.state == [(0, .nat 0, .nat 0)] &&
    changed.state.jobsLeft == 3 && changed.state.commitId.value == 1)

def failedThen3 : Bool := (initial 3 4 0).toOption.any (fun a =>
  let one := stepExternal schema (plan 3) a true (event 2) 20
  let failed := runQueued schema (plan 3) one.state true 20
  let three := stepExternal schema (plan 3) failed.state true (event 3) 20
  let success := runQueued schema (plan 3) three.state true 20
  failed.disposition == .adminConsumed && failed.commands == [] &&
    failed.state.staged.canonical.domain == .nat 2 && failed.state.observers.dirty == [] &&
    baselines failed.state == [(0, .nat 2, .nat 2)] && failed.state.commitId.value == 2 &&
    failed.state.jobsLeft == 2 && success.commands == [.nat 1203] &&
    baselines success.state == [(0, .nat 3, .nat 3)])

def zeroThen3 : Bool := (initial 0 0 0).toOption.any (fun a =>
  let one := stepExternal schema (plan 0) a true (event 1) 20
  let skipped := runQueued schema (plan 0) one.state true 20
  let three := stepExternal schema (plan 0) skipped.state true (event 3) 20
  skipped.disposition == .skipped && skipped.commands == [] && skipped.state.jobsLeft == 0 &&
    skipped.state.observers.dirty == [] && baselines skipped.state == [(0, .nat 0, .nat 1)] &&
    observerStatus skipped.state.observers 0 == some .starved &&
    baselines three.state == [(0, .nat 0, .nat 3)] && three.state.observers.dirty == [0])

def replacement : Bool := (initial 3 0 0).toOption.any (fun a =>
  let r := stepExternal schema (plan 3) a true
    (.dispatch (.event 1) (.dispatch (.subscribe (declaration 1)) (.pure ()))) 20
  r.state.staged.subscriptions.next == 2 && r.state.observers.dirty == [] &&
    baselines r.state == [(1, .nat 1, .nat 1)])

def resubscribe : Bool := (initial 3 0 0).toOption.any (fun a =>
  let r := stepExternal schema (plan 3) a true
    (.dispatch (.event 1) (.dispatch (.unsubscribe (declaration 0).key)
      (.dispatch (.subscribe (declaration 0)) (.pure ())))) 20
  r.state.staged.subscriptions.next == 2 && r.state.observers.dirty == [] &&
    baselines r.state == [(1, .nat 1, .nat 1)])

def disposal : Bool := (initial 3 0 0).toOption.any (fun a =>
  let r := stepExternal schema (plan 3) a true (batch [1, 200]) 20
  r.state.staged.canonical.domain == .nat 200 && r.state.staged.subscriptions.records == [] &&
    r.state.observers.dirty == [] && r.state.observers.values == [] &&
    r.state.staged.subscriptions.next == 1)

def hostRejectAdmin : Bool := (initial 3 1 0).toOption.any (fun a =>
  let changed := stepExternal schema (plan 3) a true (event 1) 20
  let r := runQueued schema (plan 3) changed.state false 20
  r.disposition == .hostRejected && r.commands == [] && r.state.commitId.value == 1 &&
    r.state.jobsLeft == 3 && r.state.observers.dirty == [0] && baselines r.state == [(0, .nat 0, .nat 1)])

def deferred : Bool := (initial 3 0 0).toOption.any (fun a =>
  let changed := stepExternal schema (plan 3) a true (event 1) 20
  let r := stepExternal schema (plan 3) changed.state true (event 2) 20
  r.disposition == .deferred && !r.inputConsumed && r.commands == [] &&
    r.state.staged.canonical.domain == .nat 1 && r.state.commitId.value == 1 && r.ready == .drainObserver)

def terminal : Bool := (initial 3 0 0).toOption.any (fun a =>
  let halted := {a with terminal := true}
  let r := stepExternal schema (plan 3) halted true (event 2) 20
  r.disposition == .halted && !r.inputConsumed && r.state.commitId.value == 0 &&
    r.state.staged.canonical.domain == .nat 0 && r.ready == .halted)

def lateFailure : Bool := (initial 3 0 0).toOption.any (fun a =>
  let r := stepExternal schema (plan 3) a true (.dispatch (.event 42) .reject) 20
  r.disposition == .rejected && r.commands == [] && r.state.commitId.value == 0 &&
    r.state.staged.canonical.domain == .nat 0 && baselines r.state == [(0, .nat 0, .nat 0)])

def fuelAdmin : Bool := (initial 3 0 0).toOption.any (fun a =>
  let changed := stepExternal schema (plan 3) a true (event 1) 20
  let r := runQueued schema (plan 3) changed.state true 0
  r.disposition == .adminConsumed && r.commands == [] && r.state.commitId.value == 2 &&
    r.state.jobsLeft == 2 && r.state.observers.dirty == [] && baselines r.state == [(0, .nat 1, .nat 1)] &&
    r.diagnostic.any (fun d => d.category == .fuel))

def boundedDrain : Bool := (initial 3 2 0).toOption.any (fun a =>
  let changed := stepExternal schema (plan 3) a true (event 1) 20
  let drained := drainAccepted schema (plan 3) changed.state 20
  drained.steps == 4 && drained.state.jobsLeft == 0 && drained.state.observers.dirty == [] &&
    drained.state.commitId.value == 5 && drained.state.staged.canonical.domain == .nat 4 &&
    observerStatus drained.state.observers 0 == some .starved)

def readDriven : Bool := (initial 3 0 0).toOption.any (fun a =>
  let program : TxnM schema Unit := .dispatch (.event 2)
    (.read (.read hCount .pure) (fun value => if natValue value = 2 then .dispatch (.event 42) (.pure ()) else .reject))
  let r := stepExternal schema (plan 3) a true program 20
  r.state.staged.canonical.domain == .nat 42 && r.commands == [.nat 42])

def namedRegistry : CheckedTxnRegistry schema :=
  ⟨[⟨0, .nat, fun parameter => event (natValue parameter)⟩], by decide, by decide⟩
def namedEntry : Bool := (initial 3 0 0).toOption.any (fun a =>
  match prepareNamedExternal schema (plan 3) namedRegistry a ⟨0, .nat, ⟨.nat 2, .nat⟩⟩ 20 with
  | .error _ => false
  | .ok decision => let r := applyHost a true decision
                    r.state.staged.canonical.domain == .nat 2 && r.state.commitId.value == 1)
def namedMalformedDefers : Bool := (initial 3 0 0).toOption.any (fun a =>
  let changed := stepExternal schema (plan 3) a true (event 1) 20
  match prepareNamedTermExternal schema (plan 3) namedRegistry changed.state 0 .nat (.string "bad") 20 with
  | .ok .deferred => true
  | _ => false)
def namedUnknown : Bool := (initial 3 0 0).toOption.any (fun a =>
  match prepareNamedTermExternal schema (plan 3) namedRegistry a 77 .nat (.nat 2) 20 with
  | .error .missingCode => true
  | _ => false)

def twoSubscriptions (parameterA : Nat) : SubTable :=
  ⟨2, [⟨0, ⟨⟨hCount.val, 1⟩, hCount.val, 0, .nat parameterA⟩⟩, ⟨1, declaration 0⟩]⟩
def twoInitial (parameterA : Nat) := initializeApp (plan 3) (.nat 0) table (twoSubscriptions parameterA) 20

def retainedCoalescing : Bool := (twoInitial 5).toOption.any (fun a =>
  let changed := stepExternal schema (plan 3) a true (event 1) 20
  let first := runQueued schema (plan 3) changed.state true 20
  let second := runQueued schema (plan 3) first.state true 20
  changed.state.observers.dirty == [0, 1] && first.state.observers.dirty == [1, 0] &&
    baselines first.state == [(0, .nat 1, .nat 2), (1, .nat 0, .nat 2)] &&
    second.commands == [.nat 1002] && second.state.observers.dirty == [0] &&
    baselines second.state == [(0, .nat 1, .nat 2), (1, .nat 2, .nat 2)] && second.state.jobsLeft == 1)

def retainedABA : Bool := (twoInitial 6).toOption.any (fun a =>
  let changed := stepExternal schema (plan 3) a true (event 1) 20
  let first := runQueued schema (plan 3) changed.state true 20
  let second := runQueued schema (plan 3) first.state true 20
  changed.state.observers.dirty == [0, 1] && first.state.observers.dirty == [0] &&
    baselines first.state == [(0, .nat 1, .nat 0), (1, .nat 0, .nat 0)] && first.state.jobsLeft == 2 &&
    second.commands == [] && second.state.observers.dirty == [] && second.state.jobsLeft == 1 &&
    baselines second.state == [(0, .nat 0, .nat 0), (1, .nat 0, .nat 0)] && second.state.commitId.value == 3)

def retainedReplacement : Bool := (twoInitial 8).toOption.any (fun a =>
  let changed := stepExternal schema (plan 3) a true (event 1) 20
  let first := runQueued schema (plan 3) changed.state true 20
  changed.state.observers.dirty == [0, 1] && first.commands == [] &&
    first.state.staged.subscriptions.next == 3 && first.state.observers.dirty == [] &&
    baselines first.state == [(0, .nat 1, .nat 1), (2, .nat 1, .nat 1)] && first.state.jobsLeft == 2)

def retainedResubscribe : Bool := (twoInitial 9).toOption.any (fun a =>
  let changed := stepExternal schema (plan 3) a true (event 1) 20
  let first := runQueued schema (plan 3) changed.state true 20
  changed.state.observers.dirty == [0, 1] && first.commands == [] &&
    first.state.staged.subscriptions.next == 3 && first.state.observers.dirty == [] &&
    baselines first.state == [(0, .nat 1, .nat 1), (2, .nat 1, .nat 1)] && first.state.jobsLeft == 2)

def retainedDisposal : Bool := (twoInitial 7).toOption.any (fun a =>
  let changed := stepExternal schema (plan 3) a true (event 1) 20
  let first := runQueued schema (plan 3) changed.state true 20
  changed.state.observers.dirty == [0, 1] && first.state.observers.dirty == [0] &&
    first.state.staged.subscriptions.records.map SubRecord.id == [0] &&
    baselines first.state == [(0, .nat 1, .nat 200)] && first.state.jobsLeft == 2 && first.commands == [])

def finalSettleSharedBudget : Bool := (twoInitial 0).toOption.any (fun a =>
  let low := settle view a.staged a.stagedValid a.staged.subscriptions.next a.observers 8 2 0
  let sufficient := settle view a.staged a.stagedValid a.staged.subscriptions.next a.observers 8 3 0
  match low, sufficient with
  | .error fault, .ok result => fault.category == .fuel && result.candidate.remaining == 0 &&
      result.candidate.presentation.remaining == 2 &&
      (collectObservers schema a.staged.canonical a.staged.subscriptions.next a.observers.values
        8 0 (a.staged.subscriptions.records.take 1) 1).toOption.isSome
  | _, _ => false)

def checks : List (String × Bool) :=
  [("final_graph_seed_no_reaction", seedFinal), ("coalesced_0_to_2_pair", pair02),
   ("ABA_no_attempt_budget", aba), ("failed_attempt_then_3", failedThen3),
   ("zero_budget_then_3_starved", zeroThen3), ("replacement_fresh_marker_isolation", replacement),
   ("resubscribe_fresh_marker_isolation", resubscribe), ("owner_disposal_marker_isolation", disposal),
   ("host_reject_admin_exact_metadata", hostRejectAdmin), ("external_defers_unconsumed", deferred),
   ("terminal_absorbing", terminal), ("request_then_late_failure", lateFailure),
   ("queued_final_fuel_admin", fuelAdmin), ("piecewise_rank_bounded_drain", boundedDrain),
   ("read_driven_domain_dispatch", readDriven),
   ("named_checked_transaction_entry", namedEntry), ("named_malformed_input_defers", namedMalformedDefers),
   ("named_unknown_code_finite", namedUnknown),
   ("retained_pending_0_to_2_position", retainedCoalescing), ("retained_pending_ABA_no_B_attempt", retainedABA),
   ("retained_pending_replacement_isolation", retainedReplacement), ("retained_pending_resubscribe_isolation", retainedResubscribe),
   ("retained_pending_disposal_isolation", retainedDisposal),
   ("final_view_two_observers_shared_budget", finalSettleSharedBudget)]
end RuntimeSmoke
