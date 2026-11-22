import LakeportStyle.App
import LakeportWeb.Wire2.ReplyDecode
import LakeportWeb.Wire2.SnapshotDecode

open Lakeport LakeportStyle Lakeport.Web Lakeport.Web.Entry2

namespace GenericAppRegression

-- Function values deliberately have no serialization or equality instances.
structure Event where
  run : Nat → Nat
structure Field where
  run : String → Nat
structure Command where
  run : Unit → Nat
structure Domain where
  count : Nat := 0
  text : String := ""

def app : StyledApp Domain Unit Event Field Command where
  initial := fun _ => {}
  view := fun d => el .div {} [
    child (button {} "Opaque handler" ⟨fun n => n + 7⟩),
    child (input {} { field := ⟨fun text => text.utf8ByteSize⟩, value := d.text } "Opaque field")]
  handleEvent := fun d event _ => some ({ d with count := event.run d.count }, [⟨fun _ => 19⟩, ⟨fun _ => 23⟩])
  edit := fun _ field text => some ({ count := field.run text, text }, [⟨fun _ => 29⟩])
  message := fun d _ => (d, [])
  decodeNamed := fun _ _ => .ok ()
  commandImage := fun _ command => (Named.encodeNat (command.run ())).mapError .codec
  appCommit := fun d => d.count
  descriptor := "Function-valued internal types, actual Entry2 byte pipeline"

def call (ctx : StyledApp.Context app) (seq : UInt32) (payload : Wire2.Request2.Payload) :
    Except String (Stepped (StyledApp.Context app) × Wire2.Reply2.Message) := do
  let request ← (Wire2.Request2.check ⟨⟨42, 1, 1⟩, seq, payload⟩).mapError (fun e => reprStr e)
  let bytes ← (Wire2.Request2.encode request).mapError (fun e => reprStr e)
  let result := StyledApp.step ctx (ByteArray.mk bytes.toArray) 1000000 1000000
  if result.kind != .installed then throw s!"unexpected Entry2 result {reprStr result.kind}"
  let reply ← (Wire2.Reply2.decode result.pub.data.toList).mapError (fun e => reprStr e)
  pure (result, reply)

def domain (ctx : StyledApp.Context app) : Domain :=
  match ctx.2 with
  | .pending p => p.genesis
  | .ready r => r.machine.domain

def serial (reply : Wire2.Reply2.Message) (label : String) : Except String UInt32 :=
  match reply.fields.ops.findSome? (fun op => match op with
    | .createElement id props => if props.label == label then some id else none
    | _ => none) with
  | some id => .ok id
  | none => .error s!"missing semantic element {label}"

def run : Except String Unit := do
  let ctx ← (StyledApp.create app ()).mapError (fun e => reprStr e)
  let (boot, bootReply) ← call ctx 0 .initialize
  let buttonId ← serial bootReply "Opaque handler"
  let inputId ← serial bootReply "Opaque field"
  let (ack, _) ← call boot.next 1 (.ack bootReply.fields.header.generation bootReply.fields.header.hostDeliveryCommit)
  let (clicked, clickReply) ← call ack.next 2 (.elementCapture buttonId bootReply.fields.header.generation ⟨.click, ()⟩)
  unless (domain clicked.next).count == 7 do throw "function-valued event was not invoked"
  let held ← (Wire2.Snapshot.decode clicked.held.data.toList).mapError (fun e => reprStr e)
  let expected ← ([19, 23].mapM Named.encodeNat).mapError (fun e => reprStr e)
  unless held.images == expected do throw "typed commands lost their order or images"
  let (ackClick, released) ← call clicked.next 3 (.ack clickReply.fields.header.generation clickReply.fields.header.hostDeliveryCommit)
  unless released.fields.presented.map (·.bytes) == expected do throw "ACK did not release exact typed command images"
  let text := "猫\x00😀é"
  let (edited, _) ← call ackClick.next 4 (.capture inputId clickReply.fields.header.generation .input 0 text .captured)
  unless (domain edited.next).text == text && (domain edited.next).count == text.utf8ByteSize do
    throw "function-valued field or exact Unicode/NUL edit changed"
  let images ← (Wire2.Snapshot.decode edited.held.data.toList).mapError (fun e => reprStr e)
  let image ← (Named.encodeNat 29).mapError (fun e => reprStr e)
  unless images.images == [image] do throw "typed edit command image changed"

#eval match run with
  | .ok () => IO.println "actual StyledApp/Entry2 function-valued event, field and command pipeline passed"
  | .error e => throw (IO.userError e)

-- The authoring boundary receives both assigned ID coordinates before encoding.
-- This command still has a function value and no serialization instance.
def idAwareApp : StyledApp Domain Unit Event Field Command :=
  { app with commandImage := fun id command =>
      (Named.encodeNat (100 * id.commitId + id.index + command.run ())).mapError .codec }

def runAssignedIds : Except String Unit := do
  let ctx ← (StyledApp.create idAwareApp ()).mapError (fun e => reprStr e)
  let (boot, initial) ← call ctx 0 .initialize
  let id ← serial initial "Opaque handler"
  let (ready, _) ← call boot.next 1 (.ack initial.fields.header.generation initial.fields.header.hostDeliveryCommit)
  let (clicked, response) ← call ready.next 2 (.elementCapture id initial.fields.header.generation ⟨.click, ()⟩)
  let held ← (Wire2.Snapshot.decode clicked.held.data.toList).mapError (fun e => reprStr e)
  let expected ← ([119,124].mapM Named.encodeNat).mapError (fun e => reprStr e)
  unless held.images == expected do throw "StyledApp lost the assigned commit or index"
  let (_, released) ← call clicked.next 3 (.ack response.fields.header.generation response.fields.header.hostDeliveryCommit)
  unless released.fields.presented.map (·.bytes) == expected do throw "ACK changed assigned-ID command payloads"
  unless released.fields.presented.map (fun c => (c.commitId,c.index)) == [(1,0),(1,1)] do
    throw "outer command identities differ from the encoding identities"

#eval match runAssignedIds with
  | .ok () => IO.println "actual StyledApp assigned commit/index reach held and released command images"
  | .error e => throw (IO.userError e)

end GenericAppRegression
