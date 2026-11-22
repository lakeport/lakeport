import LakeportWeb.Wire.Request
import LakeportWeb.ConsumerCodec
namespace Lakeport.Web.Wire.Request.Test
open Lakeport Host.Protocol Session2 Wire2
set_option maxRecDepth 20000
set_option maxHeartbeats 8000000
private def rejected (x : Except ε α) : Bool := match x with | .error _ => true | .ok _ => false
private def boot : Session2.Request := ⟨⟨1,2,3⟩,0,.initialize⟩
-- Independently authored raw2/schema3 record, reserved word and absent payload.
private def bootBytes : DataCodec.Bytes :=
  [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,7,36,0,0,5,0,0,0,
   1,0,0,0,2,0,0,0,3,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]
private def captured : Session2.Request :=
  ⟨⟨1,2,3⟩,1,.capture 7 2 .input 0 (String.ofList [Char.ofNat 65,Char.ofNat 0,Char.ofNat 65279]) .captured⟩
private def captureBytes : DataCodec.Bytes :=
  [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,
   1,0,0,0,2,0,0,0,3,0,0,0,1,0,0,0,0,0,0,0,2,0,0,0,7,0,0,0,
   1,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,5,0,0,0,65,0,239,187,191,0,0,0,0]
#guard (match encode boot with | .ok bytes => bytes == bootBytes | _ => false)
#guard (match decode bootBytes with | .ok value => decide (value = boot) | _ => false)
#guard (match encode captured with | .ok bytes => bytes == captureBytes | _ => false)
#guard (match decode captureBytes with | .ok value => decide (value = captured) | _ => false)
private def external (value : Reference.External) : Session2.Request :=
  ⟨⟨1,2,3⟩,1,.named (ConsumerCodec.externalId value) ((ConsumerCodec.encodeExternal value).toOption.getD [])⟩
private def equalNumericEpochs := external (.baseReply ⟨1,2,3⟩ 6 5)
private def unequalNumericEpochs := external (.rowReply ⟨9,8,7⟩ 6 5 4)
#guard equalNumericEpochs.epoch.toCore == AppTicketEpoch.toCore ⟨1,2,3⟩
#guard unequalNumericEpochs.epoch.toCore != AppTicketEpoch.toCore ⟨9,8,7⟩
private def examples : List Session2.Request :=
  [⟨⟨1,2,3⟩,1,.ack 2 5⟩,⟨⟨1,2,3⟩,1,.presentationFailed 2⟩,
   ⟨⟨1,2,3⟩,1,.recoverHostInvariant 2⟩,external (.baseReply ⟨9,8,7⟩ 6 5),
   unequalNumericEpochs,equalNumericEpochs,⟨⟨1,2,3⟩,1,.retire⟩,
   ⟨⟨1,2,3⟩,1,.capture 7 2 .compositionStart 3 "full text" .captured⟩,
   ⟨⟨1,2,3⟩,1,.capture 7 2 .input 3 "resync" .resync⟩]
#guard examples.all fun value => match encode value with
  | .error _ => false
  | .ok bytes => match decode bytes with | .ok actual => decide (actual = value) | _ => false
#guard [(.baseReply ⟨9,8,7⟩ 6 5 : Reference.External),.rowReply ⟨9,8,7⟩ 6 5 4].all fun value =>
  match ConsumerCodec.encodeExternal value with
  | .error _ => false
  | .ok bytes => match ConsumerCodec.decodeNamed (ConsumerCodec.externalId value) bytes with
    | .ok actual => decide (actual = value) | _ => false
#guard rejected (encode ⟨⟨1,2,3⟩,1,.capture 7 2 .click 0 "bad" .captured⟩)
#guard rejected (encode ⟨⟨1,2,3⟩,1,.capture 7 2 .click 1 "" .captured⟩)
#guard rejected (encode ⟨⟨1,2,3⟩,1,.capture 7 2 .click 0 "" .resync⟩)
#guard rejected (encode ⟨⟨1,2,3⟩,1,.capture 7 2 .compositionEnd 1 "full" .resync⟩)
#guard rejected (encode ⟨⟨2^32,2,3⟩,0,.initialize⟩)
#guard rejected (encode ⟨⟨1,2,3⟩,2^32,.initialize⟩)
#guard rejected (encode ⟨⟨1,2,3⟩,0,.ack 1 (2^32)⟩)
#guard rejected (ConsumerCodec.encodeExternal (.rowReply ⟨4,5,6⟩ 7 (2^32) 8))
private def bootRecord : Raw.Record := ⟨0x2407,[1,2,3,0,0],[],none⟩
#guard rejected (decode (Raw.encodeBody ⟨2,[bootRecord]⟩))
#guard rejected (decode (Raw.encodeBody ⟨3,[]⟩))
#guard rejected (decode (Raw.encodeBody ⟨3,[bootRecord,bootRecord]⟩))
#guard rejected (decode (Raw.encodeBody ⟨3,[⟨0x2409,[1,2,3,0,0],[],none⟩]⟩))
#guard rejected (decode (Raw.encodeBody ⟨3,[⟨0x2407,[1,2,3,0,0,1],[],none⟩]⟩))
#guard rejected (decode (Raw.encodeBody ⟨3,[⟨0x2407,[1,2,3,0,0],["x"],none⟩]⟩))
#guard rejected (decode (Raw.encodeBody ⟨3,[⟨0x2400,[1,2,3,1,0,2,7,5,0,0],["x"],none⟩]⟩))
#guard rejected (decode (Raw.encodeBody ⟨3,[⟨0x2400,[1,2,3,1,0,2,7,1,0,2],["x"],none⟩]⟩))
#guard rejected (decode (bootBytes ++ [0]))
example (bytes : DataCodec.Bytes) (request : Session2.Request) (done : decode bytes = .ok request) :
    encode request = .ok bytes := decode_exact bytes request done
end Lakeport.Web.Wire.Request.Test
