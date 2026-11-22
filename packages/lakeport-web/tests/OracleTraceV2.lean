import LakeportWeb.Oracle

namespace Lakeport.Web.Oracle.TraceV2

open Lakeport Lakeport.Web Lakeport.Signals Lakeport.DataCodec
variable {D Msg Meta Ref CE IE E F C : Type} {spec : Session2.Spec D Msg Meta Ref CE IE E F C}
def caps : Entry2.Caps := ⟨20000,20000⟩
def external (value : Reference.External) : Wire2.Request2.Payload :=
  let pair : Nat × DataCodec.Payload := match value with
    | .baseReply epoch request value => (0,⟨0,ConsumerCodec.code5,
      .pair (.nat epoch.owner) (.pair (.nat epoch.lifetime) (.pair (.nat epoch.reload) (.pair (.nat request) (.nat value))))⟩)
    | .rowReply epoch key serial value => (1,⟨0,ConsumerCodec.code6,
      .pair (.nat epoch.owner) (.pair (.nat epoch.lifetime) (.pair (.nat epoch.reload) (.pair (.nat key) (.pair (.nat serial) (.nat value)))))⟩)
  .named pair.1.toUInt32 ((encodePayload ConsumerCodec.limits pair.2).toOption.getD [])

open Lakeport.Web.Entry Lakeport.Web.Oracle Lakeport.Web.Session2 Lakeport.Web.Wire2
open Lakeport.Web.Consumers Lakeport.Host.Renderer

private def encoded (message : Request2.Structural.Request) : ByteArray :=
  match (Request2.check message >>= Request2.encode) with
  | .ok bytes => bytes.toByteArray
  | .error _ => ByteArray.empty

private def nibble (n : Nat) : Char :=
  if n < 10 then Char.ofNat (48 + n) else Char.ofNat (87 + n)

private def hex (bytes : ByteArray) : String :=
  bytes.data.toList.foldl (fun out byte =>
    out ++ String.singleton (nibble (byte.toNat / 16)) ++
      String.singleton (nibble (byte.toNat % 16))) ""

structure TraceStep where
  requestHex : String
  cap : Nat
  replyHex : String
  projection : Projection

private def TraceStep.toJSON (step : TraceStep) : String :=
  "{\"requestHex\":" ++ quoteString step.requestHex ++
    ",\"cap\":" ++ toString step.cap ++
    ",\"replyHex\":" ++ quoteString step.replyHex ++
    ",\"projection\":" ++ step.projection.toJSON ++ "}"

private def traceJSON (consumer : String) (steps : List TraceStep) : String :=
  "{\"consumer\":" ++ quoteString consumer ++ ",\"steps\":[" ++
    String.intercalate "," (steps.map TraceStep.toJSON) ++ "]}"

private def host : Lakeport.Web.Wire.Request.HostEpoch UInt32 := ⟨11,2,3⟩

private def request (seq : Nat) (payload : Request2.Payload) :
    Request2.Structural.Request := ⟨host, seq.toUInt32, payload⟩

structure TraceRun (spec : Spec D Msg Meta Ref CE IE E F C) where
  state : State spec
  seq : Nat
  steps : List TraceStep

private def nextSeq (state : State spec) : Nat :=
  match state with
  | .pending _ => 0
  | .ready ready => ready.machine.nextTransportSeq

private def advance (step : State spec → ByteArray → Lakeport.Web.Entry2.Caps →
    State spec × (ByteArray × ByteArray)) (run : TraceRun spec)
    (payload : Request2.Payload) : TraceRun spec :=
  let bytes := encoded (request run.seq payload)
  let result := step run.state bytes caps
  let trace : TraceStep := ⟨hex bytes, caps.publicCap.toNat, hex result.2.1,
    projectState result.1⟩
  ⟨result.1, nextSeq result.1, run.steps ++ [trace]⟩

private def generation (state : State spec) : Nat :=
  match state with
  | .pending _ => 0
  | .ready ready => ready.machine.generation

private def commitId (state : State spec) : Nat :=
  match state with
  | .pending _ => 0
  | .ready ready => ready.machine.commitId

private def ack (step : State spec → ByteArray → Lakeport.Web.Entry2.Caps →
    State spec × (ByteArray × ByteArray)) (run : TraceRun spec) : TraceRun spec :=
  advance step run (.ack (generation run.state).toUInt32 (commitId run.state).toUInt32)

private def mountedSerial? {spec : Spec D Msg Meta Ref CE IE E F C}
    (state : State spec)
    (choose : TargetNode E F → Bool) : Option Nat :=
  match state with
  | .pending _ => none
  | .ready ready =>
      (ready.machine.replica.replica.mounted.labels.find? fun label =>
        choose label.2.2).map (fun label => label.1.serial)

private def clickLabel? {spec : Spec D Msg Meta Ref CE IE E F C}
    (state : State spec) (name : String) : Option Nat :=
  mountedSerial? (spec := spec) state fun
  | .element props => (match props.content with | .button => true | _ => false) && props.label == name
  | _ => false

private def inputSerial? {spec : Spec D Msg Meta Ref CE IE E F C}
    (state : State spec) : Option Nat :=
  mountedSerial? (spec := spec) state fun
  | .element props => match props.content with | .input _ => true | _ => false
  | _ => false

private def click (step : State spec → ByteArray → Lakeport.Web.Entry2.Caps →
    State spec × (ByteArray × ByteArray)) (run : TraceRun spec) (serial : Nat) :
    TraceRun spec :=
  advance step run (.capture serial.toUInt32 (generation run.state).toUInt32 .click 0 "" .captured)

private def input (step : State spec → ByteArray → Lakeport.Web.Entry2.Caps →
    State spec × (ByteArray × ByteArray)) (run : TraceRun spec) (serial : Nat)
    (value : String) : TraceRun spec :=
  advance step run (.capture serial.toUInt32 (generation run.state).toUInt32 .input 0 value .captured)

def appRun : TraceRun appSpec := Id.run do
  let mut run : TraceRun appSpec := ⟨appInitState (), 0, []⟩
  run := advance appStep run .initialize
  run := ack appStep run
  run := click appStep run ((clickLabel? run.state "Submit").getD 0)
  let increment := (clickLabel? run.state "Increment").getD 0
  for _ in [:10] do
    run := click appStep run increment
    run := ack appStep run
  run := click appStep run increment
  let inputId := (inputSerial? run.state).getD 0
  for value in ["A", "Ad", "Ada"] do
    run := input appStep run inputId value
    run := ack appStep run
  run := click appStep run ((clickLabel? run.state "Submit").getD 0)
  run := ack appStep run
  run := click appStep run ((clickLabel? run.state "Remove").getD 0)
  run := ack appStep run
  return run

private def candidateRowSerial? (state : State candidateSpec) (key : Nat)
    (isRequest : Bool) : Option Nat :=
  mountedSerial? state fun
  | .element props => props.bindings.values.any fun b => match b.handler with
    | ⟨_,.request rowKey⟩ => isRequest && rowKey == key
    | ⟨_,.remove rowKey⟩ => !isRequest && rowKey == key
    | _ => false
  | _ => false

def candidateRun : TraceRun candidateSpec := Id.run do
  let mut run : TraceRun candidateSpec := ⟨candidateInitState (), 0, []⟩
  run := advance candidateStep run .initialize
  run := ack candidateStep run
  run := click candidateStep run ((clickLabel? run.state "Add item").getD 0)
  run := ack candidateStep run
  run := click candidateStep run
    ((candidateRowSerial? run.state 3 true).getD 0)
  run := ack candidateStep run
  run := click candidateStep run
    ((candidateRowSerial? run.state 3 false).getD 0)
  run := ack candidateStep run
  run := advance candidateStep run
    (external (.rowReply ⟨7, 0, 0⟩ 3 1 9))
  run := click candidateStep run ((clickLabel? run.state "Add item").getD 0)
  run := ack candidateStep run
  return run

#guard (match appRun.state with
  | .pending _ => false
  | .ready ready =>
      ready.machine.domain.value.counter.count == 10 &&
      ready.machine.domain.value.form.draft == "Ada" &&
      ready.machine.domain.value.form.submitted.map ViewApi.Form.Name.value ==
        some "Ada" &&
      ready.machine.domain.value.rows.map ViewApi.KeyedList.Row.key == [2])
#guard (match candidateRun.state with
  | .pending _ => false
  | .ready ready =>
      ready.machine.domain.value.base.rows.map ViewApi.KeyedList.Row.key ==
        [1, 2, 4] &&
      ready.machine.domain.value.base.nextKey == 5 &&
      ready.machine.domain.value.serial == 1 &&
      ready.machine.domain.value.pending.isEmpty)

#eval IO.println (traceJSON "app" appRun.steps)
#eval IO.println (traceJSON "candidate" candidateRun.steps)

end Lakeport.Web.Oracle.TraceV2
