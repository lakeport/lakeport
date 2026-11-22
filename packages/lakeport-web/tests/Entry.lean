import LakeportWeb.Entry
namespace Lakeport.Web.Entry.Fixtures
open Lakeport Signals DataCodec Session2 Wire2 Host.Protocol Host.Renderer
set_option maxRecDepth 20000
set_option maxHeartbeats 8000000

def request (seq : UInt32) (payload : Request2.Payload) : ByteArray :=
  match (Request2.check ⟨⟨11,2,3⟩,seq,payload⟩ >>= Request2.encode) with
  | .ok bytes => bytes.toByteArray
  | .error _ => ByteArray.empty
def caps : Entry2.Caps := ⟨20000,20000⟩
def bootApp := appStep (appInitState ()) (request 0 .initialize) caps
def ackApp := appStep bootApp.1 (request 1 (.ack 1 0)) caps

def serial? {spec : Spec D Msg Meta Ref CE IE E F C} (state : State spec) (accept : E → Bool) : Option Nat := do
  let .ready ready := state | none
  let label ← ready.machine.replica.replica.mounted.labels.find? fun label =>
    match label.2.2 with
    | .element props => props.bindings.values.any fun binding => accept binding.handler
    | _ => false
  pure label.1.serial

def clickApp? := do
  let serial ← serial? ackApp.1 fun event => match event with | ⟨_,.request⟩ => true | _ => false
  pure (appStep ackApp.1 (request 2 (.capture serial.toUInt32 1 .click 0 "" .captured)) caps)
def clickAckApp? := do
  let clicked ← clickApp?
  pure (appStep clicked.1 (request 3 (.ack 2 1)) caps)
def bootCandidate := candidateStep (candidateInitState ()) (request 0 .initialize) caps
def ackCandidate := candidateStep bootCandidate.1 (request 1 (.ack 1 0)) caps
def clickRow? := do
  let serial ← serial? ackCandidate.1 fun event => match event with | ⟨_,.request 1⟩ => true | _ => false
  pure (candidateStep ackCandidate.1 (request 2 (.capture serial.toUInt32 1 .click 0 "" .captured)) caps)
def ackRow? := do
  let clicked ← clickRow?
  pure (candidateStep clicked.1 (request 3 (.ack 2 1)) caps)

def outcome (bytes : ByteArray) (expected : Reply2.Structural.Outcome) : Bool :=
  match Reply2.decode bytes.data.toList with
  | .ok reply => decide (reply.fields.header.outcome = expected)
  | .error _ => false

def samePayload (left right : DataCodec.Payload) : Bool :=
  left.moduleEpoch == right.moduleEpoch && decide (left.code = right.code) && decide (left.term = right.term)

def malformed := appStep (appInitState ()) (ByteArray.empty.push 1) ⟨56,0⟩
def malformedReady := appStep ackApp.1 (ByteArray.empty.push 1) ⟨56,0⟩
def malformedReason (bytes : ByteArray) : Bool :=
  match Request2.decode [1] with
  | .ok _ => false
  | .error error => match Model.requestDecode error, RejectX.decode bytes.data.toList with
    | some expected,.ok (.base (.requestDecode actual)) => decide (actual = expected)
    | _,_ => false
def undersized := appStep (appInitState ()) (request 0 .initialize) ⟨55,0⟩
def oversized := appStep (appInitState ()) (request 0 .initialize) ⟨2147483648,0⟩

def cases : List (String × Bool) := [
  ("computed minimum malformed", malformed.2.1.size == 56 && malformed.2.2.isEmpty && malformedReason malformed.2.1),
  ("malformed pending preservation", match malformed.1 with | .pending p => p.epoch.toCore == hostEpoch && p.genesis.value.epoch == Consumers.app.initial.epoch | _ => false),
  ("malformed arbitrary ready", malformedReady.2.1.size == 56 && malformedReason malformedReady.2.1 && (match malformedReady.1 with | .ready r => r.machine.nextTransportSeq == 2 && r.machine.commitId == 0 && r.machine.releasedThrough == 0 && decide (r.machine.phase = .idle) | _ => false)),
  ("strict predecessor preflight", undersized.2.1.isEmpty && undersized.2.2.isEmpty && (match undersized.1 with | .pending _ => true | _ => false)),
  ("maximum resource preflight", oversized.2.1.isEmpty && oversized.2.2.isEmpty && (match oversized.1 with | .pending _ => true | _ => false)),
  ("host identity",decide (hostEpoch = ⟨11,2,3⟩)),
  ("app initial mount",match bootApp.1 with | .ready r => decide (r.machine.phase = .awaitRemountAck 1) && r.machine.epoch == hostEpoch && r.machine.replica.replica.allocation.capacity == 512 | _ => false),
  ("app boot reply",outcome bootApp.2.1 .remounting),
  ("app initial ack",match ackApp.1 with | .ready r => decide (r.machine.phase = .idle) && r.machine.nextTransportSeq == 2 && r.machine.commitId == 0 | _ => false),
  ("app ack reply",outcome ackApp.2.1 .presented),
  ("app held before ack",clickApp?.any fun (state,bytes) => match state with | .ready r => r.machine.commitId == 1 && r.machine.held.isSome && outcome bytes.1 .committed | _ => false),
  ("app assigned DTO after ack",clickAckApp?.any fun (state,bytes) => match state,Reply2.decode bytes.1.data.toList with
    | .ready r,.ok reply => r.machine.releasedThrough == 1 && decide (r.machine.phase = .idle) && (match reply.fields.presented with
      | [image] => image.commitId == 1 && image.index == 0 && (match decodePayload ConsumerCodec.limits image.bytes with
        | .ok payload => samePayload payload (Reference.CommandBody.payload (Consumers.appCommandBody ⟨1,0⟩ (.fetch ⟨⟨7,0,0⟩,1⟩ "")))
        | _ => false)
      | _ => false)
    | _,_ => false),
  ("candidate mount",outcome bootCandidate.2.1 .remounting),
  ("candidate held before ack",clickRow?.any fun (state,bytes) => match state with | .ready r => r.machine.commitId == 1 && r.machine.held.isSome && outcome bytes.1 .committed | _ => false),
  ("candidate assigned DTO after ack",ackRow?.any fun (state,bytes) => match state,Reply2.decode bytes.1.data.toList with
    | .ready r,.ok reply => r.machine.releasedThrough == 1 && (match reply.fields.presented with
      | [image] => image.commitId == 1 && image.index == 0 && (match decodePayload ConsumerCodec.limits image.bytes with
        | .ok payload => samePayload payload (Reference.CommandBody.payload (Consumers.candidateCommandBody ⟨1,0⟩ (.fetch ⟨⟨7,0,0⟩,1,1⟩ "One")))
        | _ => false)
      | _ => false)
    | _,_ => false)]

#eval (do
  for (name,passed) in cases do
    unless passed do throw (IO.userError name)
    IO.println s!"PASS {name}" : IO Unit)
end Lakeport.Web.Entry.Fixtures
