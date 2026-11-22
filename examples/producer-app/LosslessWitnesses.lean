import Lakeport.Producer.AppAdapter
import ProducerWitnesses
namespace LosslessWitnesses
open Lakeport Lakeport.App Lakeport.Producer Lakeport.Producer.AppAdapter Lakeport.Signals
set_option maxRecDepth 20000
set_option maxHeartbeats 8000000

def api := AppAdapter.interface ReactiveApp.schema (AppEvidence.plan 0) ProducerWitnesses.companion
def input (a : AppSlice.Action) : ProducerNeutral.Input Term Term Message :=
  .press (ReactiveApp.Routes.eventTerm ⟨AppSlice.initial.epoch,a⟩)
def increment : Bool := (AppEvidence.initial 0).toOption.any (fun old =>
  match ProducerNeutral.publish old true (api.prepare old (input (.counter .increment)) 128) with
  | .installed r => r.metadata.disposition == .external && r.inputConsumed && r.commands.isEmpty &&
      r.state.staged.canonical.decoded.counter.count == 1 && r.state.commitId.value == 1
  | _ => false)
def liveRoutes : Bool := (AppEvidence.initial 0).toOption.any (fun old =>
  let terms := routeTerms (api.view old).tree
  terms.any (fun t => match t with
    | .inl term => (decodeEvent (AppEvidence.plan 0).view old.staged.canonical (AppEvidence.plan 0).view.eventCode term).isOk
    | _ => false) && terms.any (fun t => match t with
    | .inr term => (decodeField (AppEvidence.plan 0).view old.staged.canonical (AppEvidence.plan 0).view.fieldCode term).isOk
    | _ => false))
def edit : Bool := (AppEvidence.initial 0).toOption.any (fun old =>
  match ProducerNeutral.publish old true (api.prepare old
    (.edit (ReactiveApp.Routes.fieldTerm ⟨AppSlice.initial.epoch,.name⟩) "Ada") 128) with
  | .installed r => r.metadata.disposition == .external && r.inputConsumed &&
      r.state.staged.canonical.decoded.form.draft == "Ada"
  | _ => false)
def named : Bool := (AppEvidence.initial 0).toOption.any (fun old =>
  match ProducerNeutral.publish old true (api.prepare old (.message (.named 7 .unit .unit)) 128) with
  | .installed r => r.metadata.disposition == .external && r.state.staged.canonical.decoded.counter.count == 1
  | _ => false)
def commands : Bool := (AppEvidence.initial 0).toOption.any (fun old =>
  match ProducerNeutral.publish old true (api.prepare old (input .request) 128) with
  | .installed r => !r.commands.isEmpty && r.commands.all (fun t =>
      (checkCommand ReactiveApp.schema ReactiveApp.schema.commandCode t).isSome)
  | _ => false)
def refusal (old : Aggregate (AppEvidence.plan 0)) (decision : AppAdapter.NeutralDecision (AppEvidence.plan 0))
    (reason : Refusal) : Bool :=
  [true,false].all (fun deliver => match ProducerNeutral.publish old deliver decision with
    | .refused state r => r == reason && AppEvidence.sameAggregate old state
    | _ => false)
def malformed : Bool := (AppEvidence.initial 0).toOption.any (fun old =>
  refusal old (api.prepare old (.press .unit) 128) (.route .noncanonical))
def stale : Bool := (AppEvidence.initial 0).toOption.any (fun old =>
  refusal old (api.prepare old (.press (ReactiveApp.Routes.eventTerm ⟨⟨99,99,99⟩,.request⟩)) 128) (.route .stale))
def missing : Bool := (AppEvidence.initial 0).toOption.any (fun old =>
  refusal old (api.prepare old (.message (.named 999 .unit .unit)) 128) (.activation .missingCode))
def busy : Bool := (RuntimeSmoke.initial 3 1 0).toOption.any (fun old =>
  let dirty := (stepExternal _ _ old true (RuntimeSmoke.event 2) 20).state
  let api := AppAdapter.interface _ _ (ProducerWitnesses.smokeCompanion 3)
  match ProducerNeutral.publish dirty true (api.prepare dirty (.press (.nat 3)) 20) with
  | .refused state .busy => state.commitId.value == dirty.commitId.value &&
      state.observers == dirty.observers && api.readiness dirty == .drainObserver
  | _ => false)
def queued (jobs parameter : Nat) (kind : Disposition) : Bool :=
  (RuntimeSmoke.initial jobs parameter 0).toOption.any (fun old =>
    let dirty := (stepExternal _ _ old true (RuntimeSmoke.event 2) 20).state
    let api := AppAdapter.interface _ _ (ProducerWitnesses.smokeCompanion jobs)
    match ProducerNeutral.publish dirty true (api.drain dirty 20) with
    | .installed r => r.metadata.disposition == kind && !r.inputConsumed && r.commands.isEmpty &&
        r.state.commitId.value == dirty.commitId.value + 1 &&
        queueRank RuntimeSmoke.schema r.state < queueRank RuntimeSmoke.schema dirty
    | _ => false)
def administrative : Bool := queued 3 1 .adminConsumed && queued 0 0 .skipped
def rejected : Bool := (AppEvidence.initial 0).toOption.any (fun old =>
  let decision := api.prepare old (input (.form .submit)) 128
  let installed := match ProducerNeutral.publish old true decision with
    | .installed r => r.metadata.disposition == .rejected && r.inputConsumed && r.commands.isEmpty &&
        r.metadata.diagnostic.isSome && AppEvidence.sameAggregate old r.state
    | _ => false
  installed && match ProducerNeutral.publish old false decision with
    | .notDelivered state => AppEvidence.sameAggregate old state
    | _ => false)
def halted : Bool := (AppEvidence.initial 0).toOption.any (fun old =>
  let old := {old with terminal := true}
  api.readiness old == .halted && refusal old (api.prepare old (input .request) 128) .halted)
#eval increment
#eval liveRoutes
#eval edit
#eval named
#eval commands
#eval malformed
#eval stale
#eval missing
#eval busy
#eval administrative
#eval rejected
#eval halted
end LosslessWitnesses
