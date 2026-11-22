import LakeportWeb.Oracle

namespace Lakeport.Web.Oracle.Trace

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

def encoded (message : Request2.Structural.Request) : ByteArray :=
  match (Request2.check message >>= Request2.encode) with
  | .ok bytes => bytes.toByteArray
  | .error _ => ByteArray.empty

def nibble (n : Nat) : Char :=
  if n < 10 then Char.ofNat (48 + n) else Char.ofNat (87 + n)

def hex (bytes : ByteArray) : String :=
  bytes.data.toList.foldl (fun out byte =>
    out ++ String.singleton (nibble (byte.toNat / 16)) ++
      String.singleton (nibble (byte.toNat % 16))) ""

structure TraceStep where
  requestHex : String
  cap : Nat
  replyHex : String
  projection : Projection

def TraceStep.toJSON (step : TraceStep) : String :=
  "{\"requestHex\":" ++ quoteString step.requestHex ++
    ",\"cap\":" ++ toString step.cap ++
    ",\"replyHex\":" ++ quoteString step.replyHex ++
    ",\"projection\":" ++ step.projection.toJSON ++ "}"

def traceJSON (consumer : String) (steps : List TraceStep) : String :=
  "{\"consumer\":" ++ quoteString consumer ++ ",\"steps\":[" ++
    String.intercalate "," (steps.map TraceStep.toJSON) ++ "]}"

def traceStep (request : ByteArray) (cap : Lakeport.Web.Entry2.Caps)
    (result : State spec × (ByteArray × ByteArray)) : TraceStep :=
  ⟨hex request, cap.publicCap.toNat, hex result.2.1, projectState result.1⟩

def host : Lakeport.Web.Wire.Request.HostEpoch UInt32 := ⟨11,2,3⟩

def request (seq : Nat) (payload : Request2.Payload) :
    Request2.Structural.Request := ⟨host, seq.toUInt32, payload⟩

private def appInit := appInitState ()
private def malformed : ByteArray := ByteArray.empty.push 1
private def app0 := appStep appInit malformed caps
private def appInitReq := encoded (request 0 .initialize)
private def app1 := appStep app0.1 appInitReq caps
private def badAck := encoded (request 1 (.ack 99 0))
private def app2 := appStep app1.1 badAck caps
private def initialAck := encoded (request 1 (.ack 1 0))
private def app3 := appStep app2.1 initialAck caps

private def appSearchSerial? : Option Nat :=
  match app3.1 with
  | .pending _ => none
  | .ready ready =>
      ((ready.machine.replica.replica.mounted.labels).find? fun label =>
        match label.2.2 with
        | .element props => props.bindings.values.any fun b => match b.handler with | ⟨_,.request⟩ => true | _ => false
        | _ => false).map (fun label => label.1.serial)
private def searchReq := encoded (request 2
  (.capture (appSearchSerial?.getD 0).toUInt32 1 .click 0 "" .captured))
private def app4 := appStep app3.1 searchReq caps
private def searchAck := encoded (request 3 (.ack 2 1))
private def app5 := appStep app4.1 searchAck ⟨56,0⟩
private def app6 := appStep app5.1 searchAck caps
private def baseReply := encoded (request 4
  (external (.baseReply ⟨7, 0, 0⟩ 1 42)))
private def app7 := appStep app6.1 baseReply caps
private def baseAck := encoded (request 5 (.ack 3 2))
private def app8 := appStep app7.1 baseAck caps
private def staleBaseReply := encoded (request 6
  (external (.baseReply ⟨7, 0, 0⟩ 1 99)))
private def app9 := appStep app8.1 staleBaseReply caps

private def appInputSerial? : Option Nat :=
  match app9.1 with
  | .pending _ => none
  | .ready ready =>
      ((ready.machine.replica.replica.mounted.labels).find? fun label =>
        match label.2.2 with
        | .element props => match props.content with | .input _ => true | _ => false
        | _ => false).map (fun label => label.1.serial)
private def specialText : String :=
  "A" ++ String.singleton (Char.ofNat 0) ++
    String.singleton (Char.ofNat 0xFEFF) ++
    String.singleton (Char.ofNat 0x10FFFF)
private def specialCapture := encoded (request 7
  (.capture (appInputSerial?.getD 0).toUInt32 3 .input 0 specialText .captured))
private def app10 := appStep app9.1 specialCapture caps

def appSteps : List TraceStep := [
  traceStep malformed caps app0,
  traceStep appInitReq caps app1,
  traceStep badAck caps app2,
  traceStep initialAck caps app3,
  traceStep searchReq caps app4,
  traceStep searchAck ⟨56,0⟩ app5,
  traceStep searchAck caps app6,
  traceStep baseReply caps app7,
  traceStep baseAck caps app8,
  traceStep staleBaseReply caps app9,
  traceStep specialCapture caps app10]

private def candidateInit := candidateInitState ()
private def candidate0 := candidateStep candidateInit malformed caps
private def candidate1 := candidateStep candidate0.1 appInitReq caps
private def candidate2 := candidateStep candidate1.1 initialAck caps
private def rowSerial? : Option Nat :=
  match candidate2.1 with
  | .pending _ => none
  | .ready ready =>
      ((ready.machine.replica.replica.mounted.labels).find? fun label =>
        match label.2.2 with
        | .element props => props.bindings.values.any fun b => match b.handler with | ⟨_,.request 1⟩ => true | _ => false
        | _ => false).map (fun label => label.1.serial)
private def rowClick := encoded (request 2
  (.capture (rowSerial?.getD 0).toUInt32 1 .click 0 "" .captured))
private def candidate3 := candidateStep candidate2.1 rowClick caps
private def rowAck := encoded (request 3 (.ack 2 1))
private def candidate4 := candidateStep candidate3.1 rowAck caps
private def rowReply := encoded (request 4
  (external (.rowReply ⟨7, 0, 0⟩ 1 1 9)))
private def candidate5 := candidateStep candidate4.1 rowReply caps
private def rowReplyAck := encoded (request 5 (.ack 3 2))
private def candidate6 := candidateStep candidate5.1 rowReplyAck caps
private def staleRowReply := encoded (request 6
  (external (.rowReply ⟨7, 0, 0⟩ 1 1 99)))
private def candidate7 := candidateStep candidate6.1 staleRowReply caps

def candidateSteps : List TraceStep := [
  traceStep malformed caps candidate0,
  traceStep appInitReq caps candidate1,
  traceStep initialAck caps candidate2,
  traceStep rowClick caps candidate3,
  traceStep rowAck caps candidate4,
  traceStep rowReply caps candidate5,
  traceStep rowReplyAck caps candidate6,
  traceStep staleRowReply caps candidate7]

#guard appSearchSerial?.isSome
#guard appInputSerial?.isSome
#guard rowSerial?.isSome
#guard (match (Request2.decode specialCapture.data.toList).map (fun value : Request2.Request => value.fields) with
  | .ok { payload := .capture _ _ .input _ text .captured, .. } => text == specialText
  | _ => false)
#guard (specialText.toUTF8.size == 9)
#eval IO.println (traceJSON "app" appSteps)
#eval IO.println (traceJSON "candidate" candidateSteps)

end Lakeport.Web.Oracle.Trace
