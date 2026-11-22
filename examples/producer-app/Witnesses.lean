import Lakeport.Producer
import AppEvidenceFixtures
namespace ProducerWitnesses
open Lakeport Lakeport.App Lakeport.Producer Lakeport.Signals
set_option maxRecDepth 20000
set_option maxHeartbeats 8000000

def companion : Companion ReactiveApp.schema (AppEvidence.plan 0) where
  field := fun field text => eventProgram ⟨field.epoch, .form (.edit text)⟩
  registry := ⟨[⟨7,.unit,fun _ => AppEvidence.send (.counter .increment)⟩],by decide,by decide⟩
def run (old : Aggregate (AppEvidence.plan 0)) (request : Request) :=
  report old (prepare _ _ companion old request 128)
def press (a : AppSlice.Action) := Request.press (ReactiveApp.Routes.eventTerm ⟨AppSlice.initial.epoch,a⟩)
def increment : Bool := (AppEvidence.initial 0).toOption.any (fun old =>
  let r := run old (press (.counter .increment))
  r.disposition == .external && r.inputConsumed && r.commands.isEmpty && r.state.commitId.value == 1 &&
    r.state.staged.canonical.decoded.counter.count == 1)
def edit : Bool := (AppEvidence.initial 0).toOption.any (fun old =>
  let r := run old (.edit (ReactiveApp.Routes.fieldTerm ⟨AppSlice.initial.epoch,.name⟩) "Ada")
  r.disposition == .external && r.inputConsumed && r.state.commitId.value == 1)
def commands : Bool := (AppEvidence.initial 0).toOption.any (fun old =>
  let r := run old (press .request)
  r.disposition == .external && !r.commands.isEmpty &&
    r.commands.all (fun t => (checkCommand ReactiveApp.schema ReactiveApp.schema.commandCode t).isSome))
def rejects : Bool := (AppEvidence.initial 0).toOption.any (fun old =>
  let malformed := run old (.press .unit)
  let stale := run old (.press (ReactiveApp.Routes.eventTerm ⟨⟨99,99,99⟩,.request⟩))
  let named := run old (.named 999 .unit .unit)
  !malformed.inputConsumed && !stale.inputConsumed && !named.inputConsumed &&
    malformed.commands.isEmpty && stale.commands.isEmpty && named.commands.isEmpty)
def named : Bool := (AppEvidence.initial 0).toOption.any (fun old =>
  let r := run old (.named 7 .unit .unit)
  r.disposition == .external && r.inputConsumed && r.state.staged.canonical.decoded.counter.count == 1)
def publication : Bool := (AppEvidence.initial 0).toOption.any (fun old =>
  let o := prepare _ _ companion old (press (.form .submit)) 128
  let installed := publish old true o
  let absent := publish old false o
  installed.inputConsumed && !absent.inputConsumed && absent.commands.isEmpty &&
    AppEvidence.sameAggregate old absent.state)
def smokeCompanion (jobs : Nat) : Companion RuntimeSmoke.schema (RuntimeSmoke.plan jobs) :=
  ⟨fun f _ => eventProgram f,⟨[],by simp,by simp⟩⟩
def queued (jobs parameter : Nat) (kind : Disposition) : Bool :=
  (RuntimeSmoke.initial jobs parameter 0).toOption.any (fun old =>
    let changed := stepExternal _ _ old true (RuntimeSmoke.event 2) 20
    let drained := report changed.state (prepare _ _ (smokeCompanion jobs) changed.state .drain 20)
    drained.disposition == kind && !drained.inputConsumed && drained.commands.isEmpty &&
      drained.state.commitId.value == changed.state.commitId.value + 1 &&
      queueRank RuntimeSmoke.schema drained.state < queueRank RuntimeSmoke.schema changed.state)
def admin := queued 3 1 .adminConsumed
def skipped := queued 0 0 .skipped
def halted : Bool := (AppEvidence.initial 0).toOption.any (fun old =>
  let old := {old with terminal := true}
  match prepare _ _ companion old (press .request) 128 with
  | .notConsumed .halted => true | _ => false)
#eval increment
#eval edit
#eval commands
#eval rejects
#eval named
#eval publication
#eval admin
#eval skipped
#eval halted
end ProducerWitnesses
