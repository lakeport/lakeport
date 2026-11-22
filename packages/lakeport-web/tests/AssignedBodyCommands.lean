import LakeportWeb.ConsumerCodec
import LakeportWeb.Entry2.SemanticLaws
namespace Lakeport.Web.AssignedBodyCommands
open Lakeport Signals DataCodec Session2 Wire2 Host.Protocol
private def view : ViewApi.View Unit Unit := .text "body"
private def consumer : Reference.Consumer Unit Unit Unit Unit Reference.External where
  initial := ()
  domainInv := fun _ => True
  initialInvariant := True.intro
  view := fun _ => view
  initialViewValid := by simp [view,ViewApi.View.valid]
  routeField := fun _ _ => ()
  onEvent := fun _ _ _ => .noHandler
  onExternal := fun _ _ _ => .accepted ⟨(),True.intro,by simp [view,ViewApi.View.valid],[(),()]⟩
-- Same opaque command value at both positions; both assigned coordinates affect bodies.
private def mapper (id : CommandId) (_ : Unit) : Reference.CommandBody :=
  .fetchBase ⟨id.commitId,0,0⟩ id.index (if id.index = 0 then "first" else "second")
private def spec := ConsumerCodec.specification consumer mapper
  ⟨⟨Wire.Raw.maxBytes,Wire.Raw.maxBytes⟩,⟨0,0⟩⟩ 100 .coordinator
private def initial : State spec :=
  .pending ⟨⟨11,2,3⟩,16,⟨(),by trivial,⟨view,by simp [view,ViewApi.View.valid]⟩,rfl,0⟩⟩
private def invoke (prior : State spec) (seq : UInt32) (payload : Request2.Payload) :
    Option (Entry2.Result spec) := do
  let bytes ← ((Request2.check ⟨⟨11,2,3⟩,seq,payload⟩ >>= Request2.encode)).toOption
  pure (Entry2.enter ConsumerCodec.adapter spec prior bytes ⟨10000,10000⟩)
private def body (bytes : Bytes) : Option Reference.CommandBody := do
  let payload ← (decodePayload ConsumerCodec.limits bytes).toOption
  Reference.CommandBody.fromTerm payload.term
private def scenario : Option Bool := do
  let .installed boot _ ← invoke initial 0 .initialize | none
  let .installed idle _ ← invoke (.ready boot.next) 1 (.ack 1 0) | none
  let incoming : Reference.External := .baseReply ⟨7,0,0⟩ 1 9
  let bytes ← (ConsumerCodec.encodeExternal incoming).toOption
  let .installed committed commitOutput ← invoke (.ready idle.next) 2 (.named 0 bytes) | none
  let some heldSnapshot := committed.snapshot | none
  let .installed presented replyOutput ← invoke (.ready committed.next) 3 (.ack 2 1) | none
  let reply ← (Reply2.decode replyOutput.publicBytes).toOption
  let snapshot ← (Snapshot.decode commitOutput.heldBytes).toOption
  let expected := [mapper ⟨1,0⟩ (),mapper ⟨1,1⟩ ()]
  pure (decide (presented.presented.map (fun image => (image.id.commitId,image.id.index)) = [(1,0),(1,1)]) &&
    decide (presented.presented.map (fun image => body image.bytes) = expected.map some) &&
    decide (heldSnapshot.images = presented.presented.map (·.bytes)) &&
    decide (snapshot.images = heldSnapshot.images) && snapshot.binding.count == 2 &&
    decide (reply.fields.presented.map (fun image => (image.commitId.toNat,image.index.toNat)) = [(1,0),(1,1)]))
#eval (do
  unless scenario == some true do throw (IO.userError "assigned body/snapshot/envelope preservation")
  IO.println "PASS arbitrary ID-dependent body, repeated opaque commands, snapshot and released envelope" : IO Unit)
end Lakeport.Web.AssignedBodyCommands
