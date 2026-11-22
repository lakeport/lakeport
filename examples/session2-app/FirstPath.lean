import LakeportWeb.Session2.Step
import LakeportWeb.Session2.App
import AppEvidenceFixtures
namespace FirstPath
open Lakeport Lakeport.App Lakeport.Producer Lakeport.Signals
open Lakeport.DataCodec (Limits Bytes)
open Lakeport.Web.Session2
set_option maxRecDepth 20000
set_option maxHeartbeats 8000000

def limits : Limits := ⟨512,32,16,by decide⟩
def companion : Companion ReactiveApp.schema (AppEvidence.plan 0) where
  field := fun field text => eventProgram ⟨field.epoch,.form (.edit text)⟩
  registry := ⟨[
    ⟨7,.unit,fun _ => AppEvidence.send (.counter .increment)⟩,
    ⟨8,.unit,fun _ => AppEvidence.send .request⟩,
    ⟨10,.unit,fun _ => do
      AppEvidence.send .request
      AppEvidence.send .request⟩],by decide,by decide⟩
def profile : Profile := ⟨⟨2,104⟩,⟨2,52⟩⟩
def host : Web.Wire.Request.HostEpoch Nat := ⟨91,2,3⟩
def unitBytes : Bytes := [76,80,68,84,1,0,0,0,0,0,0,0,0,0]
def image0 : Bytes := [76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,1,6,0,0,0,0]
def image1 : Bytes := [76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,2,6,0,0,0,0]
def request (seq : Nat) (payload : Payload) : Web.Session2.Request := ⟨host,seq,payload⟩
abbrev TestSpec := Web.Session2.App.AppSpec ReactiveApp.schema (AppEvidence.plan 0)
def withSession (mode : Mode) (test : (spec : TestSpec) → State spec → Bool) : Bool :=
  (AppEvidence.initial 0).toOption.any fun genesis =>
    (Web.Session2.App.mount ReactiveApp.schema (AppEvidence.plan 0) companion limits limits profile 128 mode).toOption.any fun spec =>
      test spec (.pending ⟨host,256,genesis⟩)
def bootDelivery (spec : TestSpec) (state : State spec) := step spec state (request 0 .initialize) .ok
def acknowledged (spec : TestSpec) (state : State spec) :=
  step spec (bootDelivery spec state).state (request 1 (.ack 1 0)) .ok

def boot : Bool := withSession .coordinator fun spec initial =>
  match bootDelivery spec initial with
  | .installed c => decide (c.outcome = .remounting 1) && c.next.machine.generation == 1 &&
      c.next.machine.commitId == 0 && c.next.machine.nextTransportSeq == 1 &&
      c.next.machine.held.isNone && c.next.genesisAppCommit.value == 0 && c.snapshot.isNone &&
      decide (c.next.machine.phase = .awaitRemountAck 1) && !c.inputConsumed
  | _ => false

def initialAck : Bool := withSession .publicOnly fun spec initial =>
  match acknowledged spec initial with
  | .installed c => decide (c.outcome = .presented 0) && decide (c.next.machine.phase = .idle) &&
      c.next.machine.generation == 1 && c.next.machine.nextTransportSeq == 2 && c.presented.isEmpty
  | _ => false

def increment (mode : Mode) : Bool := withSession mode fun spec initial =>
  match step spec (acknowledged spec initial).state (request 2 (.named 7 unitBytes)) .ok with
  | .installed c => decide (c.outcome = .committed 1) && c.next.machine.generation == 2 &&
      c.next.machine.commitId == 1 && c.next.machine.nextTransportSeq == 3 &&
      c.next.machine.domain.commitId.value == 1 && c.next.machine.domain.staged.canonical.decoded.counter.count == 1 &&
      c.presented.isEmpty && c.inputConsumed &&
      (match c.app with | some m => m.disposition == .external && m.diagnostic.isNone | none => false)
  | _ => false

def snapshot (mode : Mode) : Bool := withSession mode fun spec initial =>
  match step spec (acknowledged spec initial).state (request 2 (.named 7 unitBytes)) .ok with
  | .installed c =>
      match mode,c.snapshot with
      | .publicOnly,none => true
      | .coordinator,some snap => snap.images.isEmpty && snap.binding.count == 0 &&
          snap.binding.imageBytes == 0 && snap.binding.appCommit.value == 1 &&
          snap.binding.presentationCommit == 1 && snap.binding.requestSeq == 2 &&
          snap.binding.hostEpoch == host
      | _,_ => false
  | _ => false

def incrementAck : Bool := withSession .publicOnly fun spec initial =>
  let inc := step spec (acknowledged spec initial).state (request 2 (.named 7 unitBytes)) .ok
  match step spec inc.state (request 3 (.ack 2 1)) .ok with
  | .installed c => decide (c.outcome = .presented 1) && c.next.machine.nextTransportSeq == 4 &&
      c.next.machine.generation == 2 && c.next.machine.commitId == 1 && c.presented.isEmpty
  | _ => false

def emptyDrain : Bool := withSession .publicOnly fun spec initial =>
  let inc := step spec (acknowledged spec initial).state (request 2 (.named 7 unitBytes)) .ok
  let ack := step spec inc.state (request 3 (.ack 2 1)) .ok
  [EncodeVerdict.ok,.capacity 1 2,.resource .wireValueOutOfRange,.fault].all fun verdict =>
    match step spec ack.state (request 4 .drain) verdict with
    | .rejected (.ready old) (.refused .deferred) => old.machine.nextTransportSeq == 4 &&
        old.machine.domain.commitId.value == 1 && !((step spec ack.state (request 4 .drain) verdict).inputConsumed)
    | _ => false

def capacity : Bool := withSession .publicOnly fun spec initial =>
  match step spec (acknowledged spec initial).state (request 2 (.named 7 unitBytes)) (.capacity 100 200) with
  | .rejected (.ready old) (.capacity 100 200) => old.machine.nextTransportSeq == 2 &&
      old.machine.commitId == 0 && old.machine.generation == 1 && old.machine.domain.commitId.value == 0 &&
      old.machine.domain.staged.canonical.decoded.counter.count == 0
  | _ => false

def phaseFirst : Bool := withSession .publicOnly fun spec initial =>
  match step spec (bootDelivery spec initial).state (request 1 .drain) .ok with
  | .rejected _ (.transport .wrongPhase) => true
  | _ => false

def twoCommands : Bool := withSession .coordinator fun spec initial =>
  match step spec (acknowledged spec initial).state (request 2 (.named 10 unitBytes)) .ok with
  | .installed c => c.presented.isEmpty && c.next.machine.nextTransportSeq == 3 &&
      (match c.next.machine.held with | some held => held.commands.length == 2 | none => false) &&
      (match c.snapshot with | some s => decide (s.images = [image0,image1]) && s.binding.count == 2 &&
          s.binding.imageBytes == 104 | none => false)
  | _ => false

def ackTwo : Bool := withSession .publicOnly fun spec initial =>
  let commit := step spec (acknowledged spec initial).state (request 2 (.named 10 unitBytes)) .ok
  match step spec commit.state (request 3 (.ack 2 1)) .ok with
  | .installed c => decide (c.presented.map (·.bytes) = [image0,image1]) &&
      c.presented.all (fun image => image.id.commitId == 1) &&
      decide (c.presented.map (·.id.index) = [0,1]) && c.next.machine.held.isNone
  | _ => false

def ackRetry : Bool := withSession .publicOnly fun spec initial =>
  let commit := step spec (acknowledged spec initial).state (request 2 (.named 10 unitBytes)) .ok
  let failed := step spec commit.state (request 3 (.ack 2 1)) (.capacity 100 0)
  match failed,step spec failed.state (request 3 (.ack 2 1)) .ok with
  | .rejected (.ready prior) (.capacity 100 0),.installed c =>
      prior.machine.nextTransportSeq == 3 && prior.machine.held.isSome &&
      decide (c.presented.map (·.bytes) = [image0,image1])
  | _,_ => false

def refusalMappings : Bool := decide (Web.Session2.App.unready .acceptExternal = .deferred) &&
  decide (Web.Session2.App.unready .drainObserver = .busy) &&
  decide (Web.Session2.App.unready .halted = .halted)

def drainClass : Bool := withSession .publicOnly fun spec initial =>
  match step spec (acknowledged spec initial).state (request 2 (.named 10 unitBytes)) .ok with
  | .installed c => match c.next.machine.held with
    | some held => match spec.batch .drain held.commitId held.commands with | .error .totalTooLarge => true | _ => false
    | none => false
  | _ => false

def correspondence : Bool := withSession .publicOnly fun spec initial =>
  match (acknowledged spec initial).state with
  | .pending _ => false
  | .ready old =>
      let actual := Lakeport.App.prepareNamedTermExternal ReactiveApp.schema (AppEvidence.plan 0)
        companion.registry old.machine.domain 7 .unit .unit 128
      match actual,step spec (.ready old) (request 2 (.named 7 unitBytes)) .ok with
      | .ok decision,.installed c =>
          let report := applyHost old.machine.domain true decision
          AppEvidence.sameAggregate report.state c.next.machine.domain &&
            report.commands.isEmpty && report.inputConsumed == c.inputConsumed &&
            (match c.app with
             | some metadata =>
                 (metadata.disposition == report.disposition) && decide (metadata.diagnostic = report.diagnostic)
             | none => false)
      | _,_ => false

#eval (do
  let passed : Bool := boot
  IO.println s!"FirstPath: boot {passed}"
  unless passed do throw (IO.userError "FirstPath: boot failed") : IO Unit)
#eval (do
  let passed : Bool := initialAck
  IO.println s!"FirstPath: initialAck {passed}"
  unless passed do throw (IO.userError "FirstPath: initialAck failed") : IO Unit)
#eval (do
  let passed : Bool := increment .coordinator
  IO.println s!"FirstPath: increment .coordinator {passed}"
  unless passed do throw (IO.userError "FirstPath: increment .coordinator failed") : IO Unit)
#eval (do
  let passed : Bool := snapshot .coordinator
  IO.println s!"FirstPath: snapshot .coordinator {passed}"
  unless passed do throw (IO.userError "FirstPath: snapshot .coordinator failed") : IO Unit)
#eval (do
  let passed : Bool := snapshot .publicOnly
  IO.println s!"FirstPath: snapshot .publicOnly {passed}"
  unless passed do throw (IO.userError "FirstPath: snapshot .publicOnly failed") : IO Unit)
#eval (do
  let passed : Bool := incrementAck
  IO.println s!"FirstPath: incrementAck {passed}"
  unless passed do throw (IO.userError "FirstPath: incrementAck failed") : IO Unit)
#eval (do
  let passed : Bool := emptyDrain
  IO.println s!"FirstPath: emptyDrain {passed}"
  unless passed do throw (IO.userError "FirstPath: emptyDrain failed") : IO Unit)
#eval (do
  let passed : Bool := capacity
  IO.println s!"FirstPath: capacity {passed}"
  unless passed do throw (IO.userError "FirstPath: capacity failed") : IO Unit)
#eval (do
  let passed : Bool := phaseFirst
  IO.println s!"FirstPath: phaseFirst {passed}"
  unless passed do throw (IO.userError "FirstPath: phaseFirst failed") : IO Unit)
#eval (do
  let passed : Bool := twoCommands
  IO.println s!"FirstPath: twoCommands {passed}"
  unless passed do throw (IO.userError "FirstPath: twoCommands failed") : IO Unit)
#eval (do
  let passed : Bool := ackTwo
  IO.println s!"FirstPath: ackTwo {passed}"
  unless passed do throw (IO.userError "FirstPath: ackTwo failed") : IO Unit)
#eval (do
  let passed : Bool := ackRetry
  IO.println s!"FirstPath: ackRetry {passed}"
  unless passed do throw (IO.userError "FirstPath: ackRetry failed") : IO Unit)
#eval (do
  let passed : Bool := refusalMappings
  IO.println s!"FirstPath: refusalMappings {passed}"
  unless passed do throw (IO.userError "FirstPath: refusalMappings failed") : IO Unit)
#eval (do
  let passed : Bool := drainClass
  IO.println s!"FirstPath: drainClass {passed}"
  unless passed do throw (IO.userError "FirstPath: drainClass failed") : IO Unit)
#eval (do
  let passed : Bool := correspondence
  IO.println s!"FirstPath: correspondence {passed}"
  unless passed do throw (IO.userError "FirstPath: correspondence failed") : IO Unit)
end FirstPath
