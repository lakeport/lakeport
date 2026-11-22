import LakeportAppMemo
import AppEvidenceFixtures
import SignalConsumers
namespace AppMemoFixtures
open Lakeport Lakeport.App Lakeport.AppMemo Lakeport.Signals Lakeport.Memo Lakeport.Memo.Bounded ViewApi
set_option maxRecDepth 12000
set_option maxHeartbeats 4000000

def ample : Limits := ⟨64, 1024, 100000, 1000000⟩
def one : Limits := {ample with maxEntries := 1}
def zero : Limits := {ample with maxEntries := 0}
def cacheSummary (cache : Cache ds) := cache.map fun entry =>
  (entry.2.handle.val, entry.2.value.val, entry.2.footprint, entry.2.cost, entry.2.need)

def sameReport (a b : Report plan) : Bool :=
  AppEvidence.sameAggregate a.state b.state && a.commands == b.commands &&
  a.disposition == b.disposition && a.diagnostic == b.diagnostic && a.inputConsumed == b.inputConsumed && a.ready == b.ready

def sameState (a b : OptimizedState limits plan) : Bool :=
  AppEvidence.sameAggregate a.aggregate b.aggregate && cacheSummary a.cache.entries == cacheSummary b.cache.entries

namespace Diamond
open ReactiveApp.SignalConsumers

def start (limits : Limits) := VCache.empty limits schema initial.canonical

def expectedFoot : List RawHandle := [22,20,0,21,0,22,20,0,21,0].map (fun index => (nodeHandle index).val)
def pairResult (result : Res (Nat × Nat) budget) : Bool := match result with
  | .done (.ok value) direct footprint remaining _ =>
      value == (3,3) && direct.length == 2 && footprint == expectedFoot && remaining == 0
  | _ => false

def cold := readBody ample schema initial.canonical 8 [] repeatedDiamond 16 (start ample)
def diamond : Bool := pairResult cold.result && cold.work.bodies == 3 && cold.work.hits == 1 && cold.work.need == 2 && cold.cache.entries.length == 3

def warm : Bool :=
  let result := readBody ample schema initial.canonical 8 [] repeatedDiamond 16 cold.cache
  pairResult result.result && result.work.bodies == 0 && result.work.hits == 2 && result.work.need == 2

def zeroLimit : Bool :=
  let result := readBody zero schema initial.canonical 8 [] repeatedDiamond 16 (start zero)
  pairResult result.result && result.cache.entries.isEmpty && result.work.bodies == 6 && result.work.hits == 0

def three : ReadM [] (List Nat) := .read (nodeHandle 20) fun x => .read (nodeHandle 21) fun y =>
  .read (nodeHandle 20) fun z => .pure [ReactiveApp.natValue x,ReactiveApp.natValue y,ReactiveApp.natValue z]
def eviction : Bool :=
  let a := readBody one schema initial.canonical 8 [] three 20 (start one)
  let b := readBody ample schema initial.canonical 8 [] three 20 (start ample)
  let exactResult := fun result : Res (List Nat) 20 => match result with
    | .done (.ok values) _ footprint remaining _ => values == [1,2,1] && remaining == 11 && footprint.length == 6
    | _ => false
  exactResult a.result && exactResult b.result && a.work.bodies == 3 && a.work.hits == 0 &&
    b.work.bodies == 2 && b.work.hits == 1

def guards : Bool :=
  let depth := readBody ample schema initial.canonical 0 [] (readNat 20) 8 cold.cache
  let cycle := readBody ample schema initial.canonical 8 [(nodeHandle 20).val] (readNat 20) 8 cold.cache
  (match depth.result with | .outOfFuel => true | _ => false) && depth.work.hits == 0 &&
  (match cycle.result with | .done (.fault (.cycle h)) _ _ _ _ => h == (nodeHandle 20).val | _ => false) && cycle.work.hits == 0

def certReplay : Bool := cold.cache.entries.all fun entry =>
  match valAt (graphOf schema initial.canonical) schema.registry entry.2.need [] entry.2.handle entry.2.cost with
  | .done (.ok value) direct footprint remaining _ => value.val == entry.2.value.val && direct.isEmpty && footprint == entry.2.footprint && remaining == 0
  | _ => false

def eventRebase : Bool :=
  let result := orun ample schema 8 (incrementThenRead 22) ⟨scratch 8,cold.cache⟩
  result.work.scanned == 3 &&
  match result.result with
  | .ok (value, after) => value == 5 && after.scratch.remaining == 0
  | _ => false

def subscriptionTransport : Bool :=
  let program : TxnM schema Nat := .dispatch (.subscribe (ReactiveApp.Fixtures.declaration 1)) (.read (readNat 22) .pure)
  let result := orun ample schema 8 program ⟨scratch 8,cold.cache⟩
  result.work.scanned == 0 && result.work.bodies == 0 && result.work.hits == 1 &&
  result.result.toOption.any (fun out => out.1 == 3 && out.2.scratch.state.subscriptions.records.length == 1)

def branch : Bool :=
  let safe := readBody ample schema initial.canonical 8 [] (readNat 24) 12 (start ample)
  let bad := orun ample schema 8 (incrementThenRead 24) ⟨scratch 12,safe.cache⟩
  (match safe.result with | .done (.ok value) _ _ _ _ => value == 0 | _ => false) &&
    bad.work.scanned == 1 &&
    (match bad.result with | .error fault => fault.category == .semantic && fault.subject == some (nodeHandle 23).val | _ => false)

def sharedFuel : Bool :=
  let low := orun ample schema 8 (.read repeatedDiamond .pure) ⟨scratch 15,start ample⟩
  let exact := orun ample schema 8 (.read repeatedDiamond .pure) ⟨scratch 16,start ample⟩
  low.result.toOption.isNone && exact.result.toOption.any (fun out => out.1 == (3,3) && out.2.scratch.remaining == 0)
end Diamond

def appInitial := oinitializeApp ample (AppEvidence.plan 0) (ReactiveApp.encode AppSlice.initial) ReactiveApp.table {} 128

def appWarm : Bool := appInitial.result.toOption.any fun old =>
  let report := ostepExternal ample ReactiveApp.schema (AppEvidence.plan 0) old true (.pure ()) 128
  old.cache.entries.length == 1 && report.disposition == .external && report.work.bodies == 0 && report.work.hits == 1 &&
    report.state.aggregate.commitId.value == 1 && report.commands.isEmpty &&
    sameReport (eraseReport report) (stepExternal ReactiveApp.schema (AppEvidence.plan 0) old.aggregate true (.pure ()) 128)

def rollback : Bool := appInitial.result.toOption.any fun old =>
  let nested : TxnM ReactiveApp.schema Unit :=
    .dispatch (.event ⟨AppSlice.initial.epoch,.counter .increment⟩) (.read (.read ReactiveApp.textHandle .pure) (fun _ => .reject))
  let rejected := ostepExternal ample ReactiveApp.schema (AppEvidence.plan 0) old true nested 128
  let exhausted := ostepExternal ample ReactiveApp.schema (AppEvidence.plan 0) old true (.pure ()) 0
  let host := ostepExternal ample ReactiveApp.schema (AppEvidence.plan 0) old false (AppEvidence.send .request) 128
  [rejected,exhausted,host].all (fun report => sameState report.state old && report.commands.isEmpty) &&
    rejected.disposition == .rejected && exhausted.disposition == .rejected && host.disposition == .hostRejected

def reload : Bool := appInitial.result.toOption.any fun old =>
  let report := ostepExternal ample ReactiveApp.schema (AppEvidence.plan 0) old true (AppEvidence.send (.reload 1)) 128
  report.disposition == .external && report.work.scanned == 1 &&
    report.state.aggregate.staged.canonical.table.authority.graphEpoch == 1 &&
    report.state.cache.entries.all (fun entry => entry.2.handle.val.graphEpoch == 1) &&
    sameReport (eraseReport report) (stepExternal ReactiveApp.schema (AppEvidence.plan 0) old.aggregate true (AppEvidence.send (.reload 1)) 128)

def rowDisposal : Bool :=
  (oinitializeApp ample ReactiveApp.Rows.runtime (ReactiveApp.RowCodec.encode AuthoringCandidate.initial)
    ReactiveApp.Rows.table {} 128).result.toOption.any fun old =>
    let report := ostepExternal ample ReactiveApp.Rows.schema ReactiveApp.Rows.runtime old true
      (.dispatch (ReactiveApp.Rows.send (.remove 1)) (.pure ())) 128
    report.disposition == .external && old.cache.entries.any (fun e => e.2.handle.val.owner == 9) &&
      !(report.state.cache.entries.any (fun e => e.2.handle.val.owner == 9)) &&
      report.state.cache.entries.any (fun e => e.2.handle.val.owner == 10) &&
      report.state.aggregate.staged.subscriptions.records.length == 1 &&
      sameReport (eraseReport report) (stepExternal ReactiveApp.Rows.schema ReactiveApp.Rows.runtime old.aggregate true
        (.dispatch (ReactiveApp.Rows.send (.remove 1)) (.pure ())) 128)

namespace Observers
open RuntimeSmoke

def initial (jobs parameter count : Nat) := oinitializeApp ample (plan jobs) (.nat count) table (subscriptions parameter) 20

def coalescing : Bool := (initial 3 0 0).result.toOption.any fun old =>
  let changed := ostepExternal ample schema (plan 3) old true (batch [1,2]) 20
  let attempted := orunQueued ample schema (plan 3) changed.state true 20
  changed.state.aggregate.observers.dirty == [0] &&
    baselines changed.state.aggregate == [(0,.nat 0,.nat 2)] && attempted.commands == [.nat 1002] &&
    sameReport (eraseReport attempted) (runQueued schema (plan 3) changed.state.aggregate true 20)

def aba : Bool := (initial 3 0 0).result.toOption.any fun old =>
  let changed := ostepExternal ample schema (plan 3) old true (batch [1,0]) 20
  changed.state.aggregate.observers.dirty.isEmpty && changed.state.aggregate.jobsLeft == 3 &&
    sameReport (eraseReport changed) (stepExternal schema (plan 3) old.aggregate true (batch [1,0]) 20)

def admin : Bool := (initial 3 1 0).result.toOption.any fun old =>
  let changed := ostepExternal ample schema (plan 3) old true (event 2) 20
  let attempted := orunQueued ample schema (plan 3) changed.state true 20
  let rejected := orunQueued ample schema (plan 3) changed.state false 20
  attempted.disposition == .adminConsumed && attempted.state.aggregate.commitId.value == 2 &&
    attempted.state.aggregate.jobsLeft == 2 && attempted.state.aggregate.observers.dirty.isEmpty &&
    baselines attempted.state.aggregate == [(0,.nat 2,.nat 2)] && attempted.commands.isEmpty &&
    sameState rejected.state changed.state && rejected.disposition == .hostRejected &&
    sameReport (eraseReport attempted) (runQueued schema (plan 3) changed.state.aggregate true 20)

def zeroBudget : Bool := (initial 0 0 0).result.toOption.any fun old =>
  let changed := ostepExternal ample schema (plan 0) old true (event 2) 20
  let attempted := orunQueued ample schema (plan 0) changed.state true 20
  attempted.disposition == .skipped && baselines attempted.state.aggregate == [(0,.nat 0,.nat 2)] &&
    attempted.state.aggregate.observers.dirty.isEmpty && observerStatus attempted.state.aggregate.observers 0 == some .starved

def sharedViewObservers : Bool := (initial 3 0 0).result.toOption.any fun old =>
  let low := ostepExternal ample schema (plan 3) old true (event 2) 1
  let exact := ostepExternal ample schema (plan 3) old true (event 2) 2
  low.disposition == .rejected && sameState low.state old && exact.disposition == .external &&
    sameReport (eraseReport exact) (stepExternal schema (plan 3) old.aggregate true (event 2) 2)
end Observers

def rejectPlan : RuntimePlan ReactiveApp.schema :=
  {AppEvidence.plan 0 with reactions := ⟨fun _ _ _ _ _ _ => .reject⟩}
def warmAdmin : Bool :=
  (oinitializeApp ample rejectPlan (ReactiveApp.encode AppSlice.initial) ReactiveApp.table
    ⟨1,[⟨0,ReactiveApp.Fixtures.declaration 1⟩]⟩ 128).result.toOption.any fun old =>
    let changed := ostepExternal ample ReactiveApp.schema rejectPlan old true
      (.dispatch (.event ⟨AppSlice.initial.epoch,.counter .increment⟩) (.pure ())) 128
    let attempted := orunQueued ample ReactiveApp.schema rejectPlan changed.state true 128
    changed.state.cache.entries.length == 1 && attempted.disposition == .adminConsumed &&
      cacheSummary attempted.state.cache.entries == cacheSummary changed.state.cache.entries

def fourZeroLimits : Bool :=
  [zero,{ample with maxFootprint := 0},{ample with maxPayload := 0},{ample with maxWeight := 0}].all fun limits =>
    let result := readBody limits ReactiveApp.SignalConsumers.schema ReactiveApp.SignalConsumers.initial.canonical 8 []
      ReactiveApp.SignalConsumers.repeatedDiamond 16 (VCache.empty limits _ _)
    Diamond.pairResult result.result && result.cache.entries.isEmpty && result.work.bodies == 6 && result.work.hits == 0

def unrelatedEventRetains : Bool := appInitial.result.toOption.any fun old =>
  let report := ostepExternal ample ReactiveApp.schema (AppEvidence.plan 0) old true (AppEvidence.send .request) 128
  report.disposition == .external && report.work.scanned == 1 && report.work.bodies == 0 && report.work.hits == 1 &&
    report.commands.length == 1 && report.state.cache.entries.length == 1

def deferredHalted : Bool := (Observers.initial 3 0 0).result.toOption.any fun old =>
  let pending := ostepExternal ample RuntimeSmoke.schema (RuntimeSmoke.plan 3) old true (RuntimeSmoke.event 2) 20
  let deferred := ostepExternal ample RuntimeSmoke.schema (RuntimeSmoke.plan 3) pending.state true (RuntimeSmoke.event 99) 20
  let stopped : OptimizedState ample (RuntimeSmoke.plan 3) := ⟨{pending.state.aggregate with terminal := true},pending.state.cache⟩
  let halted := orunQueued ample RuntimeSmoke.schema (RuntimeSmoke.plan 3) stopped true 20
  deferred.disposition == .deferred && !deferred.inputConsumed && sameState deferred.state pending.state &&
    halted.disposition == .halted && sameState halted.state stopped

def consumerSequences : Bool := appInitial.result.toOption.any fun old =>
  let counted := (List.range 10).foldl (fun state _ =>
    (ostepExternal ample ReactiveApp.schema (AppEvidence.plan 0) state true (AppEvidence.send (.counter .increment)) 128).state) old
  let cap := ostepExternal ample ReactiveApp.schema (AppEvidence.plan 0) counted true (AppEvidence.send (.counter .increment)) 128
  let form := ostepExternal ample ReactiveApp.schema (AppEvidence.plan 0) old true
    (dispatches ReactiveApp.schema [⟨AppSlice.initial.epoch,.form (.edit "Ada")⟩,⟨AppSlice.initial.epoch,.form .submit⟩]) 128
  let blank := ostepExternal ample ReactiveApp.schema (AppEvidence.plan 0) old true (AppEvidence.send (.form .submit)) 128
  let keys := ostepExternal ample ReactiveApp.schema (AppEvidence.plan 0) old true
    (dispatches ReactiveApp.schema [⟨AppSlice.initial.epoch,.rows .reverse⟩,⟨AppSlice.initial.epoch,.rows (.remove 1)⟩,
      ⟨AppSlice.initial.epoch,.rows (.append 3 "Three")⟩]) 128
  counted.aggregate.staged.canonical.decoded.counter.count == 10 && counted.aggregate.commitId.value == 10 &&
    cap.disposition == .rejected && sameState cap.state counted &&
    form.disposition == .external && form.state.aggregate.staged.canonical.decoded.form.submitted.map Form.Name.value == some "Ada" &&
    blank.disposition == .rejected && sameState blank.state old &&
    keys.disposition == .external && keys.state.aggregate.staged.canonical.decoded.rows.map KeyedList.Row.key == [2,3]

def cases : List (String × Bool) := [
  ("diamond",Diamond.diamond),("warm",Diamond.warm),("zero",Diamond.zeroLimit),
  ("eviction",Diamond.eviction),("guards",Diamond.guards),("cert_replay",Diamond.certReplay),
  ("event_rebase",Diamond.eventRebase),("subscribe_transport",Diamond.subscriptionTransport),
  ("branch",Diamond.branch),("app_warm",appWarm),("rollback",rollback),("reload",reload),
  ("row_disposal",rowDisposal),("coalescing",Observers.coalescing),("ABA",Observers.aba),
  ("admin",Observers.admin),("zero_budget",Observers.zeroBudget),("warm_admin",warmAdmin),
  ("four_zero_limits",fourZeroLimits),("unrelated_event_retains",unrelatedEventRetains),
  ("deferred_halted",deferredHalted),("consumer_sequences",consumerSequences),("shared_fuel",Diamond.sharedFuel),("shared_view_observers",Observers.sharedViewObservers)]
end AppMemoFixtures

def main : IO Unit := do
  for (name,passed) in AppMemoFixtures.cases do
    IO.println ((if passed then "PASS " else "FAIL ") ++ name)
    if !passed then throw (IO.userError ("failed " ++ name))
