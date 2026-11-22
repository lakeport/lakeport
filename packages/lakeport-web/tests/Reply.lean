import LakeportWeb.Wire2.ReplySemanticDecode
import LakeportWeb.ConsumerCodec
import LakeportWeb.Guarantees.FixedRefusal
namespace Lakeport.Web.Wire2.Reply2.Test
open Lakeport Signals DataCodec
open Structural
set_option maxRecDepth 20000
set_option maxHeartbeats 8000000
private def rejected (x : Except ε α) : Bool :=
  match x with | .error _ => true | .ok _ => false
private def image : Bytes :=
  (Reference.CommandBody.encode ConsumerCodec.limits
    (.fetchBase ⟨1,2,3⟩ 9 "A\x00B")).toOption.getD []
private def presented : Structural.Message :=
  ⟨⟨.presented,⟨1,2,3⟩,4,5,6,.idle,5,none,none,false,.acceptExternal⟩,
    [],[⟨5,0,image⟩],none,none⟩
private def corrective : Structural.Message :=
  ⟨⟨.noCommit .observationOnly,⟨1,2,3⟩,4,5,6,.awaitAck,4,some ⟨5,0⟩,none,false,.acceptExternal⟩,
    [.setText 7 "update"],[],none,none⟩
private def committed : Structural.Message :=
  ⟨⟨.committed,⟨1,2,3⟩,4,5,6,.awaitAck,4,some ⟨5,1⟩,none,true,.acceptExternal⟩,
    [.createElement 7 { content := .input {value := "value",field := ()},label := "label" },
      .place 7 none 0],[],none,none⟩
private def checkedEncode (value : Structural.Message) := do
  let message ← check value
  encode message
private def roundtrip (value : Structural.Message) : Bool :=
  match checkedEncode value with
  | .error _ => false
  | .ok bytes => match decode bytes with | .ok actual => decide (actual.fields = value) | _ => false
#guard [presented,corrective,committed].all fun value => value.valid && roundtrip value

private def fixed := Entry2.fixedBytes (Guarantees.FixedRefusal.translate .replyTooLarge)
#guard fixed.length == 56
private def fixedExpected : Bytes :=
  [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0] ++ List.replicate 28 0
#guard fixed == fixedExpected
#guard Entry2.allowed ⟨55,0⟩ == false
#guard Entry2.allowed ⟨56,0⟩ == true
#guard (match RejectX.decode fixed with
  | .ok value => decide (value = Guarantees.FixedRefusal.translate .replyTooLarge)
  | _ => false)
#guard (match Reference.CommandBody.encode ConsumerCodec.limits (.fetchRow ⟨1,2,3⟩ 7 8 "row") with
  | .ok bytes => match decodePayload ConsumerCodec.limits bytes with
    | .ok payload => decide (Reference.CommandBody.fromTerm payload.term = some (.fetchRow ⟨1,2,3⟩ 7 8 "row"))
    | _ => false
  | _ => false)
private def initialPresented : Structural.Message :=
  ⟨⟨.presented,⟨1,2,3⟩,1,0,2,.idle,0,none,none,false,.acceptExternal⟩,[],[],none,none⟩
#guard initialPresented.valid
#guard rejected (checkedEncode {initialPresented with presented := [⟨0,0,image⟩]})
private def h := headerRecord presented.header
private def cmd := presentedRecord ⟨5,0,image⟩
private def op := opRecord (.setText 7 "v")
#guard rejected (decodeFrame ⟨3,[h,h]⟩)
#guard (match cmd with | .ok record => rejected (decodeFrame ⟨3,[h,record,op]⟩) | _ => false)
#guard h.numbers.length == 18
#guard rejected (Structural.parseHeader ⟨0x2600,h.numbers.take 10 ++ [9] ++ h.numbers.drop 11,[],none⟩)
#guard rejected (Structural.parseHeader ⟨0x2600,h.numbers.take 1 ++ [1] ++ h.numbers.drop 2,[],none⟩)
#guard rejected (decodeFrame ⟨3,[h,⟨0x2620,[5,0,1,2,3,9],["q"],none⟩]⟩)
#guard rejected (decodeFrame ⟨3,[h,⟨0x261a,[7],["b"],none⟩]⟩)
#guard rejected (decodeFrame ⟨3,[h,⟨0x261a,[7],[],some (.nat 42)⟩]⟩)
#guard rejected (decodeFrame ⟨3,[h,⟨0x2615,[7,0,9,0],[],none⟩]⟩)
#guard rejected (decodeFrame ⟨2,[h]⟩)
#guard rejected (decodeFrame ⟨3,[h,⟨0x222,[7],[],none⟩]⟩)
#guard rejected (decodeFrame ⟨3,[h,⟨0x2610,[7,8],["v"],none⟩]⟩)
#guard rejected (decodeFrame ⟨3,[h,⟨0x2610,[7],["v","extra"],none⟩]⟩)
private def allOps : List Op :=
  [.createText 1 "text",.createElement 2 { content := .button,label := "button" },
   .createElement 3 { content := .input {value := "value",field := ()},label := "input",enabled := false },
   .createElement 4 {},.remove 5,.place 6 (some 4) 0,.setText 7 "more",
   .setElement 8 {content := .button,label := "other",enabled := false} .preserve,
   .setElement 9 {content := .input {value := "final",field := (),error := some ""},label := "label"} (.write "final")]
#guard allOps.all fun value => match parseOp (opRecord value) with
  | some actual => decide (actual = value) | none => false
#guard (match Model.narrow (2^32-1) with | .ok word => word.toNat == 2^32-1 | _ => false)
#guard rejected (Model.narrow (2^32))
#guard rejected (Model.presented ⟨⟨2^32,0⟩,image⟩)
#guard rejected (Model.presented ⟨⟨0,2^32⟩,image⟩)
private def oversizedCommandFields : List Reference.CommandBody :=
  [.fetchBase ⟨2 ^ 32,0,0⟩ 0 "q",
   .fetchBase ⟨0,2 ^ 32,0⟩ 0 "q",
   .fetchBase ⟨0,0,2 ^ 32⟩ 0 "q",
   .fetchBase ⟨0,0,0⟩ (2 ^ 32) "q",
   .fetchRow ⟨0,0,0⟩ (2 ^ 32) 0 "q",
   .fetchRow ⟨0,0,0⟩ 0 (2 ^ 32) "q"]

#guard (match Reference.CommandBody.checkCommands [.fetchBase ⟨1,2,3⟩ 9 "q",.fetchRow ⟨1,2,3⟩ (2^32) 8 "row"] with | .error .outOfRange => true | _ => false)
#guard oversizedCommandFields.all fun value =>
  match Reference.CommandBody.encode ConsumerCodec.limits value with | .error .outOfRange => true | _ => false
#guard rejected (checkedEncode {committed with presented := [⟨5,0,image⟩],header := {committed.header with releasedThrough := 5}})
#guard rejected (checkedEncode {presented with presented := [⟨5,1,image⟩]})
#guard rejected (checkedEncode {presented with presented := [⟨4,0,image⟩]})
#guard rejected (checkedEncode {presented with header := {presented.header with releasedThrough := 4}})
#guard rejected (checkedEncode {corrective with header := {corrective.header with held := some ⟨5,1⟩}})
#guard rejected (checkedEncode {presented with header := {presented.header with undispatched := some ⟨5,1⟩}})
example (bytes : Bytes) (message : Reply2.Message) (decoded : decode bytes = .ok message) :
    encode message = .ok bytes := encode_decode bytes message decoded
end Lakeport.Web.Wire2.Reply2.Test
