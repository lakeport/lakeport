import LakeportWeb.Wire2.ReplySemanticDecode
import FirstPath
import LegacyWire
import LakeportWeb.Wire2.PublishedProjection
import LakeportWeb.Wire2.ReplyFrameLaws
import LakeportWeb.Wire2.Productivity
import LakeportWeb.Wire2.ModelRejectX
set_option maxErrors 2000
-- Arbitrary raw representation specimens exercise the universal structural codec.
-- Semantic admission is exercised separately in SemanticReplyWitnesses.
namespace ReplyWitnesses
open Lakeport Lakeport.Web Lakeport.Web.Wire2 Lakeport.Web.Session2
instance [DecidableEq α] [DecidableEq β] : DecidableEq (Except α β) := fun a b => by cases a <;> cases b <;> simp <;> infer_instance
def actual_two_command_snapshot : Bool := FirstPath.withSession .coordinator fun spec initial =>
  match step spec (FirstPath.acknowledged spec initial).state (FirstPath.request 2 (.named 10 FirstPath.unitBytes)) .ok with
  | .installed c => match Model.snapshotOptional c with
    | .ok (some image) => decide (Snapshot.encode image = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,3,0,0,0,0,39,0,0,9,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,2,0,0,0,1,0,0,0,1,0,0,0,2,0,0,0,104,0,0,0,0,0,0,0,0,0,0,0,1,39,0,0,14,0,0,0,52,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,1,6,0,0,0,0,0,0,0,0,0,0,0,0,1,39,0,0,14,0,0,0,52,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,2,6,0,0,0,0,0,0,0,0,0,0,0,0])
    | _ => false
  | _ => false
def actual_empty_command_snapshot : Bool := FirstPath.withSession .coordinator fun spec initial =>
  match step spec (FirstPath.acknowledged spec initial).state (FirstPath.request 2 (.named 7 FirstPath.unitBytes)) .ok with
  | .installed c => match Model.snapshotOptional c with
    | .ok (some image) => decide (Snapshot.encode image = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,2,0,0,0,1,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
    | _ => false
  | _ => false
def actual_ack : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let proposal := step spec (FirstPath.acknowledged spec initial).state (FirstPath.request 2 (.named 10 FirstPath.unitBytes)) .ok
  match step spec proposal.state (FirstPath.request 3 (.ack 2 1)) .ok with
  | .installed c => match (Model.replyFields Model.appMetadata spec (FirstPath.request 3 (.ack 2 1)) c >>= fun fields => (Reply2.check fields).mapError (fun _ => Model.Error.invalidReply)) with
    | .ok image => decide (Reply2.encode image = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,3,0,0,0,0,38,0,0,18,0,0,0,2,0,0,0,0,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,1,0,0,0,4,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,16,0,0,0,1,0,0,0,0,0,0,0,52,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,1,6,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,16,0,0,0,1,0,0,0,1,0,0,0,52,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,2,6,0,0,0,0,0,0,0,0,0,0,0,0])
    | _ => false
  | _ => false
def actual_absent : Bool := FirstPath.withSession .publicOnly fun spec initial =>
  match step spec (FirstPath.acknowledged spec initial).state (FirstPath.request 2 (.named 10 FirstPath.unitBytes)) .ok with
  | .installed c => decide (Model.snapshotOptional c = Except.ok none) && decide (Snapshot.encodeOptional none = Except.ok [])
  | _ => false
def actual_initialize_info : Bool := FirstPath.withSession .coordinator fun spec initial =>
  match FirstPath.bootDelivery spec initial with
  | .installed c => match (Model.replyFields Model.appMetadata spec (FirstPath.request 0 .initialize) c >>= fun fields => (Reply2.check fields).mapError (fun _ => Model.Error.invalidReply)) with
    | .ok image => match image.fields.appInfo with
      | some info => decide (info.descriptor = [8,6,25,0,0,0,76,97,107,101,112,111,114,116,46,67,111,109,109,97,110,100,83,99,104,101,109,97,46,118,49,8,3,1,0,0,0,1,8,3,0,0,0,0,8,11,8,7,9,0,0,0,6,2,6,2,6,2,6,2,4,8,3,2,0,0,0,0,2,8,3,1,0,0,0,32,3,1,0,0,0,16]) && decide (Reply2.Structural.appInfoRecord info = Except.ok ⟨0x2640,[1,82] ++ [1639944,1632370688,1869636971,1127117938,1634561391,1666409582,1634559336,137459246,259,50856192,0,117967624,9,33948166,33948166,33753092,0,16975874,536870912,259,4096],[],none⟩)
      | none => false
    | _ => false
  | _ => false
def actual_recovery_info : Bool := FirstPath.withSession .coordinator fun spec initial =>
  let proposal := step spec (FirstPath.acknowledged spec initial).state (FirstPath.request 2 (.named 10 FirstPath.unitBytes)) .ok
  match step spec proposal.state (FirstPath.request 3 (.presentationFailed 2)) .ok with
  | .installed c => match (Model.replyFields Model.appMetadata spec (FirstPath.request 3 (.presentationFailed 2)) c >>= fun fields => (Reply2.check fields).mapError (fun _ => Model.Error.invalidReply)) with
    | .ok image => image.fields.appInfo.isNone
    | _ => false
  | _ => false
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],none,none⟩ : Reply2.Structural.Message)))
  IO.println s!"ReplyWitnesses assertion 48 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 48 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.encode (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],none,none⟩ : Reply2.Structural.Message) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 49 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 49 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,3,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,16,0,0,0,19,0,0,0,0,0,0,0,52,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,1,6,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,16,0,0,0,19,0,0,0,1,0,0,0,52,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,2,6,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[⟨19,0,[76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,1,6,0,0,0,0]⟩,⟨19,1,[76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,2,6,0,0,0,0]⟩],none,none⟩ : Reply2.Structural.Message)))
  IO.println s!"ReplyWitnesses assertion 50 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 50 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.encode (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[⟨19,0,[76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,1,6,0,0,0,0]⟩,⟨19,1,[76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,2,6,0,0,0,0]⟩],none,none⟩ : Reply2.Structural.Message) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,3,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,16,0,0,0,19,0,0,0,0,0,0,0,52,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,1,6,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,16,0,0,0,19,0,0,0,1,0,0,0,52,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,2,6,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 51 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 51 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0,47,0,0,0,53,0,0,0,59,0,0,0,61,0,0,0,0,0,0,0,9,0,0,0,8,10,11,2,0,0,0,1,1,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨(.subscription .targetCode),37,(.oldLive ⟨41,43,47,53,59,61,(.list (.handle (.named 257)))⟩)⟩))),none⟩ : Reply2.Structural.Message)))
  IO.println s!"ReplyWitnesses assertion 52 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 52 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.encode (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨(.subscription .targetCode),37,(.oldLive ⟨41,43,47,53,59,61,(.list (.handle (.named 257)))⟩)⟩))),none⟩ : Reply2.Structural.Message) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0,47,0,0,0,53,0,0,0,59,0,0,0,61,0,0,0,0,0,0,0,9,0,0,0,8,10,11,2,0,0,0,1,1,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 53 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 53 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,1,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.legacy .noHandler)),none⟩ : Reply2.Structural.Message)))
  IO.println s!"ReplyWitnesses assertion 54 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 54 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.encode (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.legacy .noHandler)),none⟩ : Reply2.Structural.Message) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,1,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 55 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 55 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,3,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,1,0,0,0,19,0,0,0,23,0,0,0,2,0,0,0,5,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,23,0,0,0,1,0,0,0,81,0,0,0,8,6,25,0,0,0,76,97,107,101,112,111,114,116,46,67,111,109,109,97,110,100,83,99,104,101,109,97,46,118,49,8,3,1,0,0,0,1,8,3,0,0,0,0,8,11,8,7,9,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,52,8,3,1,0,0,0,5,3,1,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (⟨⟨.remounting,⟨7,11,13⟩,1,19,23,.awaitRemountAck,5,none,none,false,.acceptExternal⟩,[],[],none,(some ⟨.coordinator,[8,6,25,0,0,0,76,97,107,101,112,111,114,116,46,67,111,109,109,97,110,100,83,99,104,101,109,97,46,118,49,8,3,1,0,0,0,1,8,3,0,0,0,0,8,11,8,7,9,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,52,8,3,1,0,0,0,5,3,1,0,0,0,1]⟩)⟩ : Reply2.Structural.Message)))
  IO.println s!"ReplyWitnesses assertion 56 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 56 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.encode (⟨⟨.remounting,⟨7,11,13⟩,1,19,23,.awaitRemountAck,5,none,none,false,.acceptExternal⟩,[],[],none,(some ⟨.coordinator,[8,6,25,0,0,0,76,97,107,101,112,111,114,116,46,67,111,109,109,97,110,100,83,99,104,101,109,97,46,118,49,8,3,1,0,0,0,1,8,3,0,0,0,0,8,11,8,7,9,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,52,8,3,1,0,0,0,5,3,1,0,0,0,1]⟩)⟩ : Reply2.Structural.Message) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,3,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,1,0,0,0,19,0,0,0,23,0,0,0,2,0,0,0,5,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,23,0,0,0,1,0,0,0,81,0,0,0,8,6,25,0,0,0,76,97,107,101,112,111,114,116,46,67,111,109,109,97,110,100,83,99,104,101,109,97,46,118,49,8,3,1,0,0,0,1,8,3,0,0,0,0,8,11,8,7,9,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,52,8,3,1,0,0,0,5,3,1,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 57 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 57 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,3,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,1,0,0,0,19,0,0,0,23,0,0,0,2,0,0,0,5,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (⟨⟨.remounting,⟨7,11,13⟩,1,19,23,.awaitRemountAck,5,none,none,false,.acceptExternal⟩,[],[],none,none⟩ : Reply2.Structural.Message)))
  IO.println s!"ReplyWitnesses assertion 58 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 58 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.encode (⟨⟨.remounting,⟨7,11,13⟩,1,19,23,.awaitRemountAck,5,none,none,false,.acceptExternal⟩,[],[],none,none⟩ : Reply2.Structural.Message) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,3,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,1,0,0,0,19,0,0,0,23,0,0,0,2,0,0,0,5,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 59 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 59 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,11,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,2,0,0,0,1,0,0,0,3,0,0,0,206,187,0,0,0,0,0,17,38,0,0,2,0,0,0,3,0,0,0,1,0,0,0,1,0,0,0,2,0,0,0,71,111,0,0,0,0,18,38,0,0,3,0,0,0,5,0,0,0,0,0,0,0,1,0,0,0,3,0,0,0,4,0,0,0,78,97,109,101,3,0,0,0,98,97,100,1,0,0,0,120,0,0,0,0,19,38,0,0,1,0,0,0,7,0,0,0,0,0,0,0,0,0,0,0,20,38,0,0,1,0,0,0,11,0,0,0,0,0,0,0,0,0,0,0,21,38,0,0,4,0,0,0,13,0,0,0,1,0,0,0,7,0,0,0,17,0,0,0,0,0,0,0,0,0,0,0,22,38,0,0,1,0,0,0,19,0,0,0,1,0,0,0,1,0,0,0,84,0,0,0,0,23,38,0,0,2,0,0,0,23,0,0,0,0,0,0,0,1,0,0,0,4,0,0,0,87,97,105,116,0,0,0,0,24,38,0,0,3,0,0,0,29,0,0,0,1,0,0,0,0,0,0,0,2,0,0,0,5,0,0,0,73,110,112,117,116,0,0,0,0,0,0,0,0,25,38,0,0,1,0,0,0,31,0,0,0,1,0,0,0,3,0,0,0,78,101,119,0,0,0,0] = Except.error Reply2.Structural.Error.invalidOp))
  IO.println s!"ReplyWitnesses assertion 60 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 60 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.parseOp (Reply2.Structural.opRecord (.createElement 3 { content := .button, label := "Go" })) = some (Reply2.Structural.Op.createElement 3 { content := .button, label := "Go" })))
  IO.println s!"ReplyWitnesses assertion 61 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 61 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,29,0,0,0,17,0,0,0,19,0,0,0,31,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (⟨⟨⟨7,11,13⟩,29,17,19,31,0,0⟩,[]⟩ : Snapshot.Message)))
  IO.println s!"ReplyWitnesses assertion 62 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 62 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.encode (⟨⟨⟨7,11,13⟩,29,17,19,31,0,0⟩,[]⟩ : Snapshot.Message) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,29,0,0,0,17,0,0,0,19,0,0,0,31,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 63 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 63 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,3,0,0,0,0,39,0,0,9,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,29,0,0,0,17,0,0,0,19,0,0,0,31,0,0,0,2,0,0,0,104,0,0,0,0,0,0,0,0,0,0,0,1,39,0,0,14,0,0,0,52,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,1,6,0,0,0,0,0,0,0,0,0,0,0,0,1,39,0,0,14,0,0,0,52,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,2,6,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (⟨⟨⟨7,11,13⟩,29,17,19,31,2,104⟩,[[76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,1,6,0,0,0,0],[76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,2,6,0,0,0,0]]⟩ : Snapshot.Message)))
  IO.println s!"ReplyWitnesses assertion 64 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 64 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.encode (⟨⟨⟨7,11,13⟩,29,17,19,31,2,104⟩,[[76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,1,6,0,0,0,0],[76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,2,6,0,0,0,0]]⟩ : Snapshot.Message) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,3,0,0,0,0,39,0,0,9,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,29,0,0,0,17,0,0,0,19,0,0,0,31,0,0,0,2,0,0,0,104,0,0,0,0,0,0,0,0,0,0,0,1,39,0,0,14,0,0,0,52,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,1,6,0,0,0,0,0,0,0,0,0,0,0,0,1,39,0,0,14,0,0,0,52,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,2,6,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 65 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 65 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,255,255,255,255,1,0,0,0,10,0,0,0,0,239,187,191,206,187,240,159,152,128,0,0,0,0] = Except.ok (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[(.createText 4294967295 (String.ofList [Char.ofNat 0,Char.ofNat 65279,Char.ofNat 955,Char.ofNat 128512]))],[],none,none⟩ : Reply2.Structural.Message)))
  IO.println s!"ReplyWitnesses assertion 66 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 66 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.encode (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[(.createText 4294967295 (String.ofList [Char.ofNat 0,Char.ofNat 65279,Char.ofNat 955,Char.ofNat 128512]))],[],none,none⟩ : Reply2.Structural.Message) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,255,255,255,255,1,0,0,0,10,0,0,0,0,239,187,191,206,187,240,159,152,128,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 67 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 67 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .external none)),none⟩ : Reply2.Structural.Message)))
  IO.println s!"ReplyWitnesses assertion 68 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 68 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.encode (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .external none)),none⟩ : Reply2.Structural.Message) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 69 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 69 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .observer none)),none⟩ : Reply2.Structural.Message)))
  IO.println s!"ReplyWitnesses assertion 70 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 70 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.encode (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .observer none)),none⟩ : Reply2.Structural.Message) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 71 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 71 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .adminConsumed none)),none⟩ : Reply2.Structural.Message)))
  IO.println s!"ReplyWitnesses assertion 72 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 72 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.encode (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .adminConsumed none)),none⟩ : Reply2.Structural.Message) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 73 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 73 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,3,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .skipped none)),none⟩ : Reply2.Structural.Message)))
  IO.println s!"ReplyWitnesses assertion 74 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 74 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.encode (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .skipped none)),none⟩ : Reply2.Structural.Message) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,3,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 75 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 75 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected none)),none⟩ : Reply2.Structural.Message)))
  IO.println s!"ReplyWitnesses assertion 76 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 76 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.encode (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected none)),none⟩ : Reply2.Structural.Message) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 77 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 77 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,5,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .deferred none)),none⟩ : Reply2.Structural.Message)))
  IO.println s!"ReplyWitnesses assertion 78 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 78 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.encode (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .deferred none)),none⟩ : Reply2.Structural.Message) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,5,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 79 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 79 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,6,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .halted none)),none⟩ : Reply2.Structural.Message)))
  IO.println s!"ReplyWitnesses assertion 80 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 80 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.encode (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .halted none)),none⟩ : Reply2.Structural.Message) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,6,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 81 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 81 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,7,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .hostRejected none)),none⟩ : Reply2.Structural.Message)))
  IO.println s!"ReplyWitnesses assertion 82 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 82 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.encode (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .hostRejected none)),none⟩ : Reply2.Structural.Message) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,7,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 83 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 83 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,37,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨(.domain .denied),37,.none⟩))),none⟩ : Reply2.Structural.Message)))
  IO.println s!"ReplyWitnesses assertion 84 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 84 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.encode (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨(.domain .denied),37,.none⟩))),none⟩ : Reply2.Structural.Message) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,37,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 85 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 85 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,0,0,0,0,1,0,0,0,37,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨(.domain .counterCap),37,.none⟩))),none⟩ : Reply2.Structural.Message)))
  IO.println s!"ReplyWitnesses assertion 86 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 86 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.encode (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨(.domain .counterCap),37,.none⟩))),none⟩ : Reply2.Structural.Message) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,0,0,0,0,1,0,0,0,37,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 87 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 87 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,0,0,0,0,2,0,0,0,37,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨(.domain .formRequired),37,.none⟩))),none⟩ : Reply2.Structural.Message)))
  IO.println s!"ReplyWitnesses assertion 88 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 88 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.encode (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨(.domain .formRequired),37,.none⟩))),none⟩ : Reply2.Structural.Message) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,0,0,0,0,2,0,0,0,37,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 89 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 89 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,0,0,0,0,3,0,0,0,37,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨(.domain .staleEpoch),37,.none⟩))),none⟩ : Reply2.Structural.Message)))
  IO.println s!"ReplyWitnesses assertion 90 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 90 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.encode (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨(.domain .staleEpoch),37,.none⟩))),none⟩ : Reply2.Structural.Message) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,0,0,0,0,3,0,0,0,37,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 91 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 91 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,0,0,0,0,4,0,0,0,37,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨(.domain .staleReply),37,.none⟩))),none⟩ : Reply2.Structural.Message)))
  IO.println s!"ReplyWitnesses assertion 92 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 92 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.encode (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨(.domain .staleReply),37,.none⟩))),none⟩ : Reply2.Structural.Message) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,0,0,0,0,4,0,0,0,37,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 93 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 93 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,0,0,0,0,5,0,0,0,37,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨(.domain .unsupportedSchema),37,.none⟩))),none⟩ : Reply2.Structural.Message)))
  IO.println s!"ReplyWitnesses assertion 94 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 94 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.encode (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨(.domain .unsupportedSchema),37,.none⟩))),none⟩ : Reply2.Structural.Message) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,0,0,0,0,5,0,0,0,37,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 95 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 95 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,0,0,0,0,6,0,0,0,37,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨(.domain .keyReuse),37,.none⟩))),none⟩ : Reply2.Structural.Message)))
  IO.println s!"ReplyWitnesses assertion 96 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 96 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.encode (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨(.domain .keyReuse),37,.none⟩))),none⟩ : Reply2.Structural.Message) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,0,0,0,0,6,0,0,0,37,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 97 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 97 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,37,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨(.domain .duplicate),37,.none⟩))),none⟩ : Reply2.Structural.Message)))
  IO.println s!"ReplyWitnesses assertion 98 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 98 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.encode (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨(.domain .duplicate),37,.none⟩))),none⟩ : Reply2.Structural.Message) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,37,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 99 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 99 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,0,0,0,0,8,0,0,0,37,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨(.domain .missingOwner),37,.none⟩))),none⟩ : Reply2.Structural.Message)))
  IO.println s!"ReplyWitnesses assertion 100 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 100 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.encode (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨(.domain .missingOwner),37,.none⟩))),none⟩ : Reply2.Structural.Message) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,0,0,0,0,8,0,0,0,37,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 101 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 101 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,0,0,0,0,37,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨(.subscription .deadOwner),37,.none⟩))),none⟩ : Reply2.Structural.Message)))
  IO.println s!"ReplyWitnesses assertion 102 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 102 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.encode (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨(.subscription .deadOwner),37,.none⟩))),none⟩ : Reply2.Structural.Message) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,0,0,0,0,37,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 103 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 103 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,1,0,0,0,37,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨(.subscription .unboundOwner),37,.none⟩))),none⟩ : Reply2.Structural.Message)))
  IO.println s!"ReplyWitnesses assertion 104 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 104 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.encode (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨(.subscription .unboundOwner),37,.none⟩))),none⟩ : Reply2.Structural.Message) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,1,0,0,0,37,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 105 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 105 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,2,0,0,0,37,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨(.subscription .deadTarget),37,.none⟩))),none⟩ : Reply2.Structural.Message)))
  IO.println s!"ReplyWitnesses assertion 106 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 106 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.encode (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨(.subscription .deadTarget),37,.none⟩))),none⟩ : Reply2.Structural.Message) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,2,0,0,0,37,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 107 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 107 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,3,0,0,0,37,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨(.subscription .unboundTarget),37,.none⟩))),none⟩ : Reply2.Structural.Message)))
  IO.println s!"ReplyWitnesses assertion 108 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 108 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.encode (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨(.subscription .unboundTarget),37,.none⟩))),none⟩ : Reply2.Structural.Message) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,3,0,0,0,37,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 109 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 109 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,4,0,0,0,37,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨(.subscription .unknownReaction),37,.none⟩))),none⟩ : Reply2.Structural.Message)))
  IO.println s!"ReplyWitnesses assertion 110 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 110 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.encode (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨(.subscription .unknownReaction),37,.none⟩))),none⟩ : Reply2.Structural.Message) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,4,0,0,0,37,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 111 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 111 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,5,0,0,0,37,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨(.subscription .unknownCode),37,.none⟩))),none⟩ : Reply2.Structural.Message)))
  IO.println s!"ReplyWitnesses assertion 112 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 112 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.encode (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨(.subscription .unknownCode),37,.none⟩))),none⟩ : Reply2.Structural.Message) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,5,0,0,0,37,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 113 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 113 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨(.subscription .targetCode),37,.none⟩))),none⟩ : Reply2.Structural.Message)))
  IO.println s!"ReplyWitnesses assertion 114 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 114 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.encode (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨(.subscription .targetCode),37,.none⟩))),none⟩ : Reply2.Structural.Message) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 115 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 115 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,7,0,0,0,37,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨(.subscription .parameter),37,.none⟩))),none⟩ : Reply2.Structural.Message)))
  IO.println s!"ReplyWitnesses assertion 116 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 116 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.encode (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨(.subscription .parameter),37,.none⟩))),none⟩ : Reply2.Structural.Message) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,7,0,0,0,37,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 117 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 117 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,8,0,0,0,37,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨(.subscription .capacity),37,.none⟩))),none⟩ : Reply2.Structural.Message)))
  IO.println s!"ReplyWitnesses assertion 118 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 118 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.encode (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨(.subscription .capacity),37,.none⟩))),none⟩ : Reply2.Structural.Message) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,8,0,0,0,37,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 119 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 119 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,9,0,0,0,37,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨(.subscription .invariant),37,.none⟩))),none⟩ : Reply2.Structural.Message)))
  IO.println s!"ReplyWitnesses assertion 120 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 120 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.encode (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨(.subscription .invariant),37,.none⟩))),none⟩ : Reply2.Structural.Message) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,9,0,0,0,37,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 121 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 121 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,2,0,0,0,0,0,0,0,37,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨.rejected,37,.none⟩))),none⟩ : Reply2.Structural.Message)))
  IO.println s!"ReplyWitnesses assertion 122 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 122 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.encode (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨.rejected,37,.none⟩))),none⟩ : Reply2.Structural.Message) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,2,0,0,0,0,0,0,0,37,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 123 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 123 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,3,0,0,0,0,0,0,0,37,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨.semantic,37,.none⟩))),none⟩ : Reply2.Structural.Message)))
  IO.println s!"ReplyWitnesses assertion 124 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 124 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.encode (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨.semantic,37,.none⟩))),none⟩ : Reply2.Structural.Message) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,3,0,0,0,0,0,0,0,37,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 125 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 125 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,4,0,0,0,0,0,0,0,37,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨.fuel,37,.none⟩))),none⟩ : Reply2.Structural.Message)))
  IO.println s!"ReplyWitnesses assertion 126 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 126 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.encode (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨.fuel,37,.none⟩))),none⟩ : Reply2.Structural.Message) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,4,0,0,0,0,0,0,0,37,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 127 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 127 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,5,0,0,0,0,0,0,0,37,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨.schema,37,.none⟩))),none⟩ : Reply2.Structural.Message)))
  IO.println s!"ReplyWitnesses assertion 128 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 128 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.encode (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨.schema,37,.none⟩))),none⟩ : Reply2.Structural.Message) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,5,0,0,0,0,0,0,0,37,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 129 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 129 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,6,0,0,0,0,0,0,0,37,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨.invalidView,37,.none⟩))),none⟩ : Reply2.Structural.Message)))
  IO.println s!"ReplyWitnesses assertion 130 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 130 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.encode (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨.invalidView,37,.none⟩))),none⟩ : Reply2.Structural.Message) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,6,0,0,0,0,0,0,0,37,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 131 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 131 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,7,0,0,0,0,0,0,0,37,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨.resource,37,.none⟩))),none⟩ : Reply2.Structural.Message)))
  IO.println s!"ReplyWitnesses assertion 132 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 132 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.encode (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨.resource,37,.none⟩))),none⟩ : Reply2.Structural.Message) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,7,0,0,0,0,0,0,0,37,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 133 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 133 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,37,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,41,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨(.domain .denied),37,(.tentative 41)⟩))),none⟩ : Reply2.Structural.Message)))
  IO.println s!"ReplyWitnesses assertion 134 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 134 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.encode (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨(.domain .denied),37,(.tentative 41)⟩))),none⟩ : Reply2.Structural.Message) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,37,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,41,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 135 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 135 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0,47,0,0,0,53,0,0,0,59,0,0,0,61,0,0,0,0,0,0,0,12,0,0,0,8,10,11,5,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0] = Except.ok (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨(.subscription .targetCode),37,(.oldLive ⟨41,43,47,53,59,61,(.list (.handle (.named 4294967296)))⟩)⟩))),none⟩ : Reply2.Structural.Message)))
  IO.println s!"ReplyWitnesses assertion 136 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 136 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.encode (⟨⟨.committed,⟨7,11,13⟩,17,19,23,.awaitAck,5,(some ⟨19,2⟩),none,true,.acceptExternal⟩,[],[],(some (.app .rejected (some ⟨(.subscription .targetCode),37,(.oldLive ⟨41,43,47,53,59,61,(.list (.handle (.named 4294967296)))⟩)⟩))),none⟩ : Reply2.Structural.Message) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0,47,0,0,0,53,0,0,0,59,0,0,0,61,0,0,0,0,0,0,0,12,0,0,0,8,10,11,5,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 137 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 137 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,3,0,0,0,0,39,0,0,9,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,2,0,0,0,1,0,0,0,1,0,0,0,2,0,0,0,104,0,0,0,0,0,0,0,0,0,0,0,1,39,0,0,14,0,0,0,52,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,1,6,0,0,0,0,0,0,0,0,0,0,0,0,1,39,0,0,14,0,0,0,52,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,2,6,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (⟨⟨⟨91,2,3⟩,2,2,1,1,2,104⟩,[[76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,1,6,0,0,0,0],[76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,2,6,0,0,0,0]]⟩ : Snapshot.Message)))
  IO.println s!"ReplyWitnesses assertion 138 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 138 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.encode (⟨⟨⟨91,2,3⟩,2,2,1,1,2,104⟩,[[76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,1,6,0,0,0,0],[76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,2,6,0,0,0,0]]⟩ : Snapshot.Message) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,3,0,0,0,0,39,0,0,9,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,2,0,0,0,1,0,0,0,1,0,0,0,2,0,0,0,104,0,0,0,0,0,0,0,0,0,0,0,1,39,0,0,14,0,0,0,52,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,1,6,0,0,0,0,0,0,0,0,0,0,0,0,1,39,0,0,14,0,0,0,52,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,2,6,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 139 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 139 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,2,0,0,0,1,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (⟨⟨⟨91,2,3⟩,2,2,1,1,0,0⟩,[]⟩ : Snapshot.Message)))
  IO.println s!"ReplyWitnesses assertion 140 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 140 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.encode (⟨⟨⟨91,2,3⟩,2,2,1,1,0,0⟩,[]⟩ : Snapshot.Message) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,2,0,0,0,1,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 141 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 141 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,3,0,0,0,0,38,0,0,18,0,0,0,2,0,0,0,0,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,1,0,0,0,4,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,16,0,0,0,1,0,0,0,0,0,0,0,52,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,1,6,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,16,0,0,0,1,0,0,0,1,0,0,0,52,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,2,6,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (⟨⟨.presented,⟨91,2,3⟩,2,1,4,.idle,1,none,none,false,.acceptExternal⟩,[],[⟨1,0,[76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,1,6,0,0,0,0]⟩,⟨1,1,[76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,2,6,0,0,0,0]⟩],none,none⟩ : Reply2.Structural.Message)))
  IO.println s!"ReplyWitnesses assertion 142 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 142 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.encode (⟨⟨.presented,⟨91,2,3⟩,2,1,4,.idle,1,none,none,false,.acceptExternal⟩,[],[⟨1,0,[76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,1,6,0,0,0,0]⟩,⟨1,1,[76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,2,6,0,0,0,0]⟩],none,none⟩ : Reply2.Structural.Message) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,3,0,0,0,0,38,0,0,18,0,0,0,2,0,0,0,0,0,0,0,91,0,0,0,2,0,0,0,3,0,0,0,2,0,0,0,1,0,0,0,4,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,16,0,0,0,1,0,0,0,0,0,0,0,52,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,1,6,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,16,0,0,0,1,0,0,0,1,0,0,0,52,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,2,6,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 143 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 143 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,1,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidSchema))
  IO.println s!"ReplyWitnesses assertion 144 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 144 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 145 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 145 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,1,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidSchema))
  IO.println s!"ReplyWitnesses assertion 146 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 146 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,1,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 147 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 147 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,99,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidOutcome))
  IO.println s!"ReplyWitnesses assertion 148 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 148 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,99,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidPhase))
  IO.println s!"ReplyWitnesses assertion 149 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 149 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,99,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 150 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 150 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,99,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidReadiness))
  IO.println s!"ReplyWitnesses assertion 151 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 151 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,1,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidOutcome))
  IO.println s!"ReplyWitnesses assertion 152 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 152 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 153 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 153 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 154 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 154 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 155 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 155 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,17,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 156 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 156 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,19,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 157 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 157 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 158 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 158 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.wrongOrder))
  IO.println s!"ReplyWitnesses assertion 159 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 159 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,37,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.wrongOrder))
  IO.println s!"ReplyWitnesses assertion 160 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 160 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,28,38,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.wrongOrder))
  IO.println s!"ReplyWitnesses assertion 161 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 161 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,33,38,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.wrongOrder))
  IO.println s!"ReplyWitnesses assertion 162 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 162 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,65,38,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.wrongOrder))
  IO.println s!"ReplyWitnesses assertion 163 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 163 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,39,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.wrongOrder))
  IO.println s!"ReplyWitnesses assertion 164 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 164 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,39,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.wrongOrder))
  IO.println s!"ReplyWitnesses assertion 165 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 165 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,0,0,0,0,1,0,0,0,3,0,0,0,206,187,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidOp))
  IO.println s!"ReplyWitnesses assertion 166 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 166 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,17,38,0,0,0,0,0,0,1,0,0,0,2,0,0,0,71,111,0,0,0,0] = Except.error Reply2.Structural.Error.invalidOp))
  IO.println s!"ReplyWitnesses assertion 167 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 167 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,18,38,0,0,0,0,0,0,3,0,0,0,4,0,0,0,78,97,109,101,3,0,0,0,98,97,100,1,0,0,0,120,0,0,0,0] = Except.error Reply2.Structural.Error.invalidOp))
  IO.println s!"ReplyWitnesses assertion 168 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 168 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,19,38,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidOp))
  IO.println s!"ReplyWitnesses assertion 169 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 169 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,20,38,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidOp))
  IO.println s!"ReplyWitnesses assertion 170 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 170 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,21,38,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidOp))
  IO.println s!"ReplyWitnesses assertion 171 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 171 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,22,38,0,0,0,0,0,0,1,0,0,0,1,0,0,0,84,0,0,0,0] = Except.error Reply2.Structural.Error.invalidOp))
  IO.println s!"ReplyWitnesses assertion 172 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 172 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,23,38,0,0,0,0,0,0,1,0,0,0,4,0,0,0,87,97,105,116,0,0,0,0] = Except.error Reply2.Structural.Error.invalidOp))
  IO.println s!"ReplyWitnesses assertion 173 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 173 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,24,38,0,0,0,0,0,0,2,0,0,0,5,0,0,0,73,110,112,117,116,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidOp))
  IO.println s!"ReplyWitnesses assertion 174 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 174 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,25,38,0,0,0,0,0,0,1,0,0,0,3,0,0,0,78,101,119,0,0,0,0] = Except.error Reply2.Structural.Error.invalidOp))
  IO.println s!"ReplyWitnesses assertion 175 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 175 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,17,38,0,0,2,0,0,0,3,0,0,0,2,0,0,0,1,0,0,0,2,0,0,0,71,111,0,0,0,0] = Except.error Reply2.Structural.Error.invalidOp))
  IO.println s!"ReplyWitnesses assertion 176 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 176 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,24,38,0,0,3,0,0,0,29,0,0,0,1,0,0,0,0,0,0,0,2,0,0,0,5,0,0,0,73,110,112,117,116,10,0,0,0,117,110,101,120,112,101,99,116,101,100,0,0,0,0] = Except.error Reply2.Structural.Error.invalidOp))
  IO.println s!"ReplyWitnesses assertion 177 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 177 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,21,38,0,0,4,0,0,0,13,0,0,0,0,0,0,0,9,0,0,0,17,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidOp))
  IO.println s!"ReplyWitnesses assertion 178 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 178 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.wrongOrder))
  IO.println s!"ReplyWitnesses assertion 179 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 179 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,4,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,16,0,0,0,19,0,0,0,0,0,0,0,52,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,1,6,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,16,0,0,0,19,0,0,0,1,0,0,0,52,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,2,6,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,2,0,0,0,1,0,0,0,3,0,0,0,206,187,0,0,0,0,0] = Except.error Reply2.Structural.Error.wrongOrder))
  IO.println s!"ReplyWitnesses assertion 180 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 180 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,3,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,1,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,16,0,0,0,19,0,0,0,0,0,0,0,52,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,1,6,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.wrongOrder))
  IO.println s!"ReplyWitnesses assertion 181 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 181 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,3,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,1,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,1,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.wrongOrder))
  IO.println s!"ReplyWitnesses assertion 182 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 182 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,3,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,23,0,0,0,1,0,0,0,81,0,0,0,8,6,25,0,0,0,76,97,107,101,112,111,114,116,46,67,111,109,109,97,110,100,83,99,104,101,109,97,46,118,49,8,3,1,0,0,0,1,8,3,0,0,0,0,8,11,8,7,9,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,52,8,3,1,0,0,0,5,3,1,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,1,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.wrongOrder))
  IO.println s!"ReplyWitnesses assertion 183 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 183 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,3,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,23,0,0,0,1,0,0,0,81,0,0,0,8,6,25,0,0,0,76,97,107,101,112,111,114,116,46,67,111,109,109,97,110,100,83,99,104,101,109,97,46,118,49,8,3,1,0,0,0,1,8,3,0,0,0,0,8,11,8,7,9,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,52,8,3,1,0,0,0,5,3,1,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,23,0,0,0,1,0,0,0,81,0,0,0,8,6,25,0,0,0,76,97,107,101,112,111,114,116,46,67,111,109,109,97,110,100,83,99,104,101,109,97,46,118,49,8,3,1,0,0,0,1,8,3,0,0,0,0,8,11,8,7,9,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,52,8,3,1,0,0,0,5,3,1,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.wrongOrder))
  IO.println s!"ReplyWitnesses assertion 184 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 184 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,23,0,0,0,2,0,0,0,81,0,0,0,8,6,25,0,0,0,76,97,107,101,112,111,114,116,46,67,111,109,109,97,110,100,83,99,104,101,109,97,46,118,49,8,3,1,0,0,0,1,8,3,0,0,0,0,8,11,8,7,9,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,52,8,3,1,0,0,0,5,3,1,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidAppInfo))
  IO.println s!"ReplyWitnesses assertion 185 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 185 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,23,0,0,0,1,0,0,0,255,255,255,255,8,6,25,0,0,0,76,97,107,101,112,111,114,116,46,67,111,109,109,97,110,100,83,99,104,101,109,97,46,118,49,8,3,1,0,0,0,1,8,3,0,0,0,0,8,11,8,7,9,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,52,8,3,1,0,0,0,5,3,1,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reply2.Structural.Error.pack .wrongCount)))
  IO.println s!"ReplyWitnesses assertion 186 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 186 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,2,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidMetadata))
  IO.println s!"ReplyWitnesses assertion 187 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 187 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,1,0,0,0,3,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidMetadata))
  IO.println s!"ReplyWitnesses assertion 188 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 188 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,1,0,0,0,2,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidMetadata))
  IO.println s!"ReplyWitnesses assertion 189 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 189 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,1,0,0,0,2,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidMetadata))
  IO.println s!"ReplyWitnesses assertion 190 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 190 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,1,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidMetadata))
  IO.println s!"ReplyWitnesses assertion 191 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 191 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,1,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidMetadata))
  IO.println s!"ReplyWitnesses assertion 192 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 192 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,1,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidMetadata))
  IO.println s!"ReplyWitnesses assertion 193 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 193 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,1,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidMetadata))
  IO.println s!"ReplyWitnesses assertion 194 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 194 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,1,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidMetadata))
  IO.println s!"ReplyWitnesses assertion 195 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 195 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,1,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidMetadata))
  IO.println s!"ReplyWitnesses assertion 196 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 196 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,1,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidMetadata))
  IO.println s!"ReplyWitnesses assertion 197 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 197 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,1,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidMetadata))
  IO.println s!"ReplyWitnesses assertion 198 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 198 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,1,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidMetadata))
  IO.println s!"ReplyWitnesses assertion 199 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 199 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,1,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidMetadata))
  IO.println s!"ReplyWitnesses assertion 200 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 200 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,1,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidMetadata))
  IO.println s!"ReplyWitnesses assertion 201 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 201 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,8,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0,47,0,0,0,53,0,0,0,59,0,0,0,61,0,0,0,0,0,0,0,9,0,0,0,8,10,11,2,0,0,0,1,1,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidMetadata))
  IO.println s!"ReplyWitnesses assertion 202 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 202 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,8,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0,47,0,0,0,53,0,0,0,59,0,0,0,61,0,0,0,0,0,0,0,9,0,0,0,8,10,11,2,0,0,0,1,1,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidMetadata))
  IO.println s!"ReplyWitnesses assertion 203 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 203 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,10,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0,47,0,0,0,53,0,0,0,59,0,0,0,61,0,0,0,0,0,0,0,9,0,0,0,8,10,11,2,0,0,0,1,1,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidMetadata))
  IO.println s!"ReplyWitnesses assertion 204 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 204 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,3,0,0,0,41,0,0,0,43,0,0,0,47,0,0,0,53,0,0,0,59,0,0,0,61,0,0,0,0,0,0,0,9,0,0,0,8,10,11,2,0,0,0,1,1,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidMetadata))
  IO.println s!"ReplyWitnesses assertion 205 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 205 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0,47,0,0,0,53,0,0,0,59,0,0,0,61,0,0,0,1,0,0,0,9,0,0,0,8,10,11,2,0,0,0,1,1,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidMetadata))
  IO.println s!"ReplyWitnesses assertion 206 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 206 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0,47,0,0,0,53,0,0,0,59,0,0,0,61,0,0,0,0,0,0,0,255,255,255,255,8,10,11,2,0,0,0,1,1,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reply2.Structural.Error.pack .wrongCount)))
  IO.println s!"ReplyWitnesses assertion 207 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 207 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,16,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0,47,0,0,0,53,0,0,0,59,0,0,0,61,0,0,0,0,0,0,0,1,0,0,0,255,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reply2.Structural.Error.code .badTag)))
  IO.println s!"ReplyWitnesses assertion 208 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 208 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,16,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0,47,0,0,0,53,0,0,0,59,0,0,0,61,0,0,0,0,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reply2.Structural.Error.code .trailingBytes)))
  IO.println s!"ReplyWitnesses assertion 209 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 209 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,16,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0,47,0,0,0,53,0,0,0,59,0,0,0,61,0,0,0,0,0,0,0,1,0,0,0,8,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reply2.Structural.Error.code .tooDeep)))
  IO.println s!"ReplyWitnesses assertion 210 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 210 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,17,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0,47,0,0,0,53,0,0,0,59,0,0,0,61,0,0,0,0,0,0,0,6,0,0,0,11,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reply2.Structural.Error.code .nonCanonicalNat)))
  IO.println s!"ReplyWitnesses assertion 211 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 211 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0,47,0,0,0,53,0,0,0,59,0,0,0,61,0,0,0,0,0,0,0,9,0,0,0,8,10,11,2,0,0,0,1,1,0,0,1,0,0,0,0,0,0,0,0] = Except.error (Reply2.Structural.Error.pack .nonzeroPadding)))
  IO.println s!"ReplyWitnesses assertion 212 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 212 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,1,0,0,0,1,0,0,0,0,39,0,0,9,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,29,0,0,0,17,0,0,0,19,0,0,0,31,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Snapshot.Error.invalidSchema))
  IO.println s!"ReplyWitnesses assertion 213 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 213 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,0,0,0,0] = Except.error Snapshot.Error.invalidRecord))
  IO.println s!"ReplyWitnesses assertion 214 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 214 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,8,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,29,0,0,0,17,0,0,0,19,0,0,0,31,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Snapshot.Error.invalidRecord))
  IO.println s!"ReplyWitnesses assertion 215 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 215 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,29,0,0,0,17,0,0,0,19,0,0,0,31,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Snapshot.Error.count))
  IO.println s!"ReplyWitnesses assertion 216 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 216 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,29,0,0,0,17,0,0,0,19,0,0,0,31,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0] = Except.error Snapshot.Error.imageBytes))
  IO.println s!"ReplyWitnesses assertion 217 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 217 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,29,0,0,0,17,0,0,0,19,0,0,0,31,0,0,0,1,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0] = Except.error Snapshot.Error.count))
  IO.println s!"ReplyWitnesses assertion 218 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 218 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,39,0,0,9,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,29,0,0,0,17,0,0,0,19,0,0,0,31,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,39,0,0,9,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,29,0,0,0,17,0,0,0,19,0,0,0,31,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Snapshot.Error.invalidRecord))
  IO.println s!"ReplyWitnesses assertion 219 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 219 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,39,0,0,9,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,29,0,0,0,17,0,0,0,19,0,0,0,31,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,3,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Snapshot.Error.invalidRecord))
  IO.println s!"ReplyWitnesses assertion 220 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 220 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,3,0,0,0,0,39,0,0,9,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,29,0,0,0,17,0,0,0,19,0,0,0,31,0,0,0,2,0,0,0,104,0,0,0,0,0,0,0,0,0,0,0,1,39,0,0,14,0,0,0,255,255,255,255,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,1,6,0,0,0,0,0,0,0,0,0,0,0,0,1,39,0,0,14,0,0,0,52,0,0,0,76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,4,8,3,1,0,0,0,7,8,3,0,0,0,0,8,3,0,0,0,0,8,3,1,0,0,0,2,6,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Snapshot.Error.pack .wrongCount)))
  IO.println s!"ReplyWitnesses assertion 221 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 221 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [] = Except.error (Reply2.Structural.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 222 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 222 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76] = Except.error (Reply2.Structural.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 223 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 223 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80] = Except.error (Reply2.Structural.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 224 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 224 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82] = Except.error (Reply2.Structural.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 225 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 225 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84] = Except.error (Reply2.Structural.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 226 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 226 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2] = Except.error (Reply2.Structural.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 227 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 227 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0] = Except.error (Reply2.Structural.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 228 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 228 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0] = Except.error (Reply2.Structural.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 229 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 229 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0] = Except.error (Reply2.Structural.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 230 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 230 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3] = Except.error (Reply2.Structural.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 231 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 231 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0] = Except.error (Reply2.Structural.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 232 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 232 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0] = Except.error (Reply2.Structural.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 233 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 233 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0] = Except.error (Reply2.Structural.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 234 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 234 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1] = Except.error (Reply2.Structural.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 235 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 235 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0] = Except.error (Reply2.Structural.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 236 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 236 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0] = Except.error (Reply2.Structural.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 237 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 237 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 238 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 238 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 239 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 239 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 240 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 240 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 241 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 241 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 242 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 242 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 243 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 243 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 244 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 244 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 245 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 245 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 246 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 246 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 247 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 247 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 248 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 248 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 249 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 249 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 250 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 250 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 251 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 251 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 252 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 252 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 253 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 253 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 254 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 254 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 255 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 255 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 256 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 256 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 257 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 257 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 258 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 258 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 259 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 259 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 260 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 260 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 261 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 261 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 262 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 262 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 263 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 263 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 264 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 264 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 265 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 265 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 266 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 266 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 267 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 267 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 268 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 268 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 269 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 269 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 270 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 270 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 271 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 271 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 272 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 272 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 273 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 273 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 274 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 274 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 275 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 275 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 276 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 276 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 277 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 277 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 278 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 278 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 279 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 279 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 280 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 280 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 281 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 281 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 282 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 282 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 283 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 283 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 284 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 284 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 285 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 285 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 286 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 286 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 287 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 287 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 288 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 288 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 289 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 289 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 290 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 290 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 291 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 291 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 292 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 292 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 293 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 293 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 294 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 294 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 295 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 295 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 296 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 296 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 297 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 297 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 298 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 298 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 299 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 299 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 300 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 300 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 301 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 301 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 302 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 302 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 303 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 303 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 304 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 304 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 305 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 305 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 306 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 306 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 307 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 307 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 308 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 308 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 309 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 309 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 310 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 310 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 311 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 311 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 312 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 312 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 313 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 313 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 314 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 314 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 315 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 315 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 316 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 316 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 317 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 317 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 318 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 318 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 319 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 319 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 320 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 320 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 321 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 321 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .trailingBytes)))
  IO.println s!"ReplyWitnesses assertion 322 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 322 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [] = Except.error (Reply2.Structural.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 323 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 323 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76] = Except.error (Reply2.Structural.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 324 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 324 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80] = Except.error (Reply2.Structural.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 325 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 325 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82] = Except.error (Reply2.Structural.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 326 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 326 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84] = Except.error (Reply2.Structural.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 327 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 327 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2] = Except.error (Reply2.Structural.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 328 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 328 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0] = Except.error (Reply2.Structural.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 329 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 329 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0] = Except.error (Reply2.Structural.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 330 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 330 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0] = Except.error (Reply2.Structural.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 331 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 331 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3] = Except.error (Reply2.Structural.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 332 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 332 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0] = Except.error (Reply2.Structural.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 333 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 333 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0] = Except.error (Reply2.Structural.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 334 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 334 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0] = Except.error (Reply2.Structural.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 335 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 335 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2] = Except.error (Reply2.Structural.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 336 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 336 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0] = Except.error (Reply2.Structural.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 337 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 337 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0] = Except.error (Reply2.Structural.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 338 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 338 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 339 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 339 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 340 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 340 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 341 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 341 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 342 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 342 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 343 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 343 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 344 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 344 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 345 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 345 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 346 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 346 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 347 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 347 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 348 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 348 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 349 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 349 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 350 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 350 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 351 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 351 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 352 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 352 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 353 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 353 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 354 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 354 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 355 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 355 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 356 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 356 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 357 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 357 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 358 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 358 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 359 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 359 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 360 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 360 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 361 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 361 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 362 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 362 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 363 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 363 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 364 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 364 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 365 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 365 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 366 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 366 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 367 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 367 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 368 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 368 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 369 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 369 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 370 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 370 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 371 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 371 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 372 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 372 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 373 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 373 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 374 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 374 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 375 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 375 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 376 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 376 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 377 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 377 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 378 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 378 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 379 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 379 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 380 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 380 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 381 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 381 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 382 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 382 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 383 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 383 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 384 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 384 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 385 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 385 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 386 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 386 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 387 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 387 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 388 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 388 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 389 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 389 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 390 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 390 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 391 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 391 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 392 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 392 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 393 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 393 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 394 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 394 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 395 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 395 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 396 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 396 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 397 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 397 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 398 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 398 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 399 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 399 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 400 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 400 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 401 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 401 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 402 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 402 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 403 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 403 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 404 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 404 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 405 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 405 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 406 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 406 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 407 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 407 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 408 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 408 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 409 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 409 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 410 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 410 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 411 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 411 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 412 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 412 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 413 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 413 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 414 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 414 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 415 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 415 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 416 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 416 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 417 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 417 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 418 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 418 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 419 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 419 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 420 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 420 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 421 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 421 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 422 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 422 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 423 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 423 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48] = Except.error (Reply2.Structural.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 424 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 424 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38] = Except.error (Reply2.Structural.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 425 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 425 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0] = Except.error (Reply2.Structural.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 426 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 426 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0] = Except.error (Reply2.Structural.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 427 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 427 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18] = Except.error (Reply2.Structural.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 428 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 428 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0] = Except.error (Reply2.Structural.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 429 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 429 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0] = Except.error (Reply2.Structural.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 430 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 430 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 431 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 431 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 432 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 432 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 433 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 433 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 434 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 434 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 435 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 435 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 436 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 436 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 437 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 437 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 438 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 438 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 439 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 439 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 440 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 440 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 441 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 441 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 442 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 442 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 443 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 443 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 444 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 444 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 445 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 445 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 446 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 446 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 447 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 447 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 448 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 448 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 449 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 449 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 450 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 450 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 451 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 451 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 452 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 452 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 453 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 453 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 454 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 454 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 455 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 455 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 456 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 456 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 457 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 457 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 458 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 458 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 459 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 459 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 460 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 460 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 461 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 461 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 462 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 462 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 463 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 463 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 464 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 464 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 465 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 465 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 466 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 466 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 467 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 467 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0,47] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 468 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 468 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0,47,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 469 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 469 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0,47,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 470 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 470 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0,47,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 471 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 471 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0,47,0,0,0,53] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 472 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 472 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0,47,0,0,0,53,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 473 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 473 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0,47,0,0,0,53,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 474 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 474 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0,47,0,0,0,53,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 475 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 475 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0,47,0,0,0,53,0,0,0,59] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 476 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 476 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0,47,0,0,0,53,0,0,0,59,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 477 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 477 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0,47,0,0,0,53,0,0,0,59,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 478 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 478 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0,47,0,0,0,53,0,0,0,59,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 479 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 479 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0,47,0,0,0,53,0,0,0,59,0,0,0,61] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 480 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 480 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0,47,0,0,0,53,0,0,0,59,0,0,0,61,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 481 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 481 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0,47,0,0,0,53,0,0,0,59,0,0,0,61,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 482 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 482 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0,47,0,0,0,53,0,0,0,59,0,0,0,61,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 483 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 483 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0,47,0,0,0,53,0,0,0,59,0,0,0,61,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 484 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 484 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0,47,0,0,0,53,0,0,0,59,0,0,0,61,0,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 485 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 485 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0,47,0,0,0,53,0,0,0,59,0,0,0,61,0,0,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 486 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 486 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0,47,0,0,0,53,0,0,0,59,0,0,0,61,0,0,0,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 487 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 487 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0,47,0,0,0,53,0,0,0,59,0,0,0,61,0,0,0,0,0,0,0,9] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 488 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 488 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0,47,0,0,0,53,0,0,0,59,0,0,0,61,0,0,0,0,0,0,0,9,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 489 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 489 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0,47,0,0,0,53,0,0,0,59,0,0,0,61,0,0,0,0,0,0,0,9,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 490 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 490 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0,47,0,0,0,53,0,0,0,59,0,0,0,61,0,0,0,0,0,0,0,9,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 491 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 491 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0,47,0,0,0,53,0,0,0,59,0,0,0,61,0,0,0,0,0,0,0,9,0,0,0,8] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 492 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 492 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0,47,0,0,0,53,0,0,0,59,0,0,0,61,0,0,0,0,0,0,0,9,0,0,0,8,10] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 493 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 493 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0,47,0,0,0,53,0,0,0,59,0,0,0,61,0,0,0,0,0,0,0,9,0,0,0,8,10,11] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 494 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 494 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0,47,0,0,0,53,0,0,0,59,0,0,0,61,0,0,0,0,0,0,0,9,0,0,0,8,10,11,2] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 495 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 495 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0,47,0,0,0,53,0,0,0,59,0,0,0,61,0,0,0,0,0,0,0,9,0,0,0,8,10,11,2,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 496 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 496 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0,47,0,0,0,53,0,0,0,59,0,0,0,61,0,0,0,0,0,0,0,9,0,0,0,8,10,11,2,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 497 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 497 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0,47,0,0,0,53,0,0,0,59,0,0,0,61,0,0,0,0,0,0,0,9,0,0,0,8,10,11,2,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 498 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 498 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0,47,0,0,0,53,0,0,0,59,0,0,0,61,0,0,0,0,0,0,0,9,0,0,0,8,10,11,2,0,0,0,1] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 499 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 499 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0,47,0,0,0,53,0,0,0,59,0,0,0,61,0,0,0,0,0,0,0,9,0,0,0,8,10,11,2,0,0,0,1,1] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 500 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 500 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0,47,0,0,0,53,0,0,0,59,0,0,0,61,0,0,0,0,0,0,0,9,0,0,0,8,10,11,2,0,0,0,1,1,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 501 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 501 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0,47,0,0,0,53,0,0,0,59,0,0,0,61,0,0,0,0,0,0,0,9,0,0,0,8,10,11,2,0,0,0,1,1,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 502 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 502 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0,47,0,0,0,53,0,0,0,59,0,0,0,61,0,0,0,0,0,0,0,9,0,0,0,8,10,11,2,0,0,0,1,1,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 503 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 503 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0,47,0,0,0,53,0,0,0,59,0,0,0,61,0,0,0,0,0,0,0,9,0,0,0,8,10,11,2,0,0,0,1,1,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 504 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 504 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0,47,0,0,0,53,0,0,0,59,0,0,0,61,0,0,0,0,0,0,0,9,0,0,0,8,10,11,2,0,0,0,1,1,0,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 505 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 505 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0,47,0,0,0,53,0,0,0,59,0,0,0,61,0,0,0,0,0,0,0,9,0,0,0,8,10,11,2,0,0,0,1,1,0,0,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 506 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 506 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,18,0,0,0,0,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,37,0,0,0,1,0,0,0,41,0,0,0,43,0,0,0,47,0,0,0,53,0,0,0,59,0,0,0,61,0,0,0,0,0,0,0,9,0,0,0,8,10,11,2,0,0,0,1,1,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .trailingBytes)))
  IO.println s!"ReplyWitnesses assertion 507 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 507 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [] = Except.error (Snapshot.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 508 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 508 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76] = Except.error (Snapshot.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 509 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 509 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80] = Except.error (Snapshot.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 510 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 510 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82] = Except.error (Snapshot.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 511 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 511 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84] = Except.error (Snapshot.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 512 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 512 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2] = Except.error (Snapshot.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 513 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 513 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0] = Except.error (Snapshot.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 514 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 514 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0] = Except.error (Snapshot.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 515 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 515 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0] = Except.error (Snapshot.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 516 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 516 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3] = Except.error (Snapshot.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 517 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 517 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0] = Except.error (Snapshot.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 518 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 518 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0] = Except.error (Snapshot.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 519 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 519 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0] = Except.error (Snapshot.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 520 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 520 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1] = Except.error (Snapshot.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 521 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 521 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0] = Except.error (Snapshot.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 522 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 522 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0] = Except.error (Snapshot.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 523 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 523 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0] = Except.error (Snapshot.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 524 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 524 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0] = Except.error (Snapshot.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 525 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 525 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39] = Except.error (Snapshot.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 526 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 526 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0] = Except.error (Snapshot.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 527 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 527 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0] = Except.error (Snapshot.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 528 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 528 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9] = Except.error (Snapshot.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 529 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 529 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9,0] = Except.error (Snapshot.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 530 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 530 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9,0,0] = Except.error (Snapshot.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 531 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 531 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9,0,0,0] = Except.error (Snapshot.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 532 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 532 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9,0,0,0,7] = Except.error (Snapshot.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 533 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 533 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9,0,0,0,7,0] = Except.error (Snapshot.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 534 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 534 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9,0,0,0,7,0,0] = Except.error (Snapshot.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 535 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 535 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9,0,0,0,7,0,0,0] = Except.error (Snapshot.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 536 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 536 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9,0,0,0,7,0,0,0,11] = Except.error (Snapshot.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 537 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 537 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9,0,0,0,7,0,0,0,11,0] = Except.error (Snapshot.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 538 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 538 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9,0,0,0,7,0,0,0,11,0,0] = Except.error (Snapshot.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 539 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 539 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9,0,0,0,7,0,0,0,11,0,0,0] = Except.error (Snapshot.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 540 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 540 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9,0,0,0,7,0,0,0,11,0,0,0,13] = Except.error (Snapshot.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 541 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 541 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9,0,0,0,7,0,0,0,11,0,0,0,13,0] = Except.error (Snapshot.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 542 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 542 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9,0,0,0,7,0,0,0,11,0,0,0,13,0,0] = Except.error (Snapshot.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 543 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 543 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0] = Except.error (Snapshot.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 544 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 544 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,29] = Except.error (Snapshot.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 545 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 545 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,29,0] = Except.error (Snapshot.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 546 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 546 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,29,0,0] = Except.error (Snapshot.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 547 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 547 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,29,0,0,0] = Except.error (Snapshot.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 548 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 548 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,29,0,0,0,17] = Except.error (Snapshot.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 549 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 549 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,29,0,0,0,17,0] = Except.error (Snapshot.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 550 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 550 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,29,0,0,0,17,0,0] = Except.error (Snapshot.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 551 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 551 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,29,0,0,0,17,0,0,0] = Except.error (Snapshot.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 552 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 552 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,29,0,0,0,17,0,0,0,19] = Except.error (Snapshot.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 553 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 553 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,29,0,0,0,17,0,0,0,19,0] = Except.error (Snapshot.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 554 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 554 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,29,0,0,0,17,0,0,0,19,0,0] = Except.error (Snapshot.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 555 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 555 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,29,0,0,0,17,0,0,0,19,0,0,0] = Except.error (Snapshot.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 556 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 556 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,29,0,0,0,17,0,0,0,19,0,0,0,31] = Except.error (Snapshot.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 557 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 557 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,29,0,0,0,17,0,0,0,19,0,0,0,31,0] = Except.error (Snapshot.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 558 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 558 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,29,0,0,0,17,0,0,0,19,0,0,0,31,0,0] = Except.error (Snapshot.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 559 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 559 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,29,0,0,0,17,0,0,0,19,0,0,0,31,0,0,0] = Except.error (Snapshot.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 560 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 560 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,29,0,0,0,17,0,0,0,19,0,0,0,31,0,0,0,0] = Except.error (Snapshot.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 561 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 561 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,29,0,0,0,17,0,0,0,19,0,0,0,31,0,0,0,0,0] = Except.error (Snapshot.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 562 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 562 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,29,0,0,0,17,0,0,0,19,0,0,0,31,0,0,0,0,0,0] = Except.error (Snapshot.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 563 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 563 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,29,0,0,0,17,0,0,0,19,0,0,0,31,0,0,0,0,0,0,0] = Except.error (Snapshot.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 564 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 564 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,29,0,0,0,17,0,0,0,19,0,0,0,31,0,0,0,0,0,0,0,0] = Except.error (Snapshot.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 565 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 565 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,29,0,0,0,17,0,0,0,19,0,0,0,31,0,0,0,0,0,0,0,0,0] = Except.error (Snapshot.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 566 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 566 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,29,0,0,0,17,0,0,0,19,0,0,0,31,0,0,0,0,0,0,0,0,0,0] = Except.error (Snapshot.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 567 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 567 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,29,0,0,0,17,0,0,0,19,0,0,0,31,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Snapshot.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 568 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 568 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,29,0,0,0,17,0,0,0,19,0,0,0,31,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Snapshot.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 569 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 569 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,29,0,0,0,17,0,0,0,19,0,0,0,31,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Snapshot.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 570 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 570 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,29,0,0,0,17,0,0,0,19,0,0,0,31,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Snapshot.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 571 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 571 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Snapshot.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,39,0,0,9,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,29,0,0,0,17,0,0,0,19,0,0,0,31,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Snapshot.Error.raw .trailingBytes)))
  IO.println s!"ReplyWitnesses assertion 572 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 572 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,16,38,0,0,1,0,0,0,0,0,0,0,1,0,0,0,1,0,0,0,255,0,0,0,0] = Except.error (Reply2.Structural.Error.raw .malformedUTF8)))
  IO.println s!"ReplyWitnesses assertion 573 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 573 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.transport .malformed)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 574 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 574 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.transport .malformed))))
  IO.println s!"ReplyWitnesses assertion 575 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 575 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.transport .epoch)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 576 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 576 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.transport .epoch))))
  IO.println s!"ReplyWitnesses assertion 577 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 577 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.transport .sequence)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 578 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 578 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.transport .sequence))))
  IO.println s!"ReplyWitnesses assertion 579 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 579 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.transport .deadTarget)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,3,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 580 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 580 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,3,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.transport .deadTarget))))
  IO.println s!"ReplyWitnesses assertion 581 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 581 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.transport .disabled)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 582 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 582 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.transport .disabled))))
  IO.println s!"ReplyWitnesses assertion 583 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 583 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.transport .wrongKind)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,5,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 584 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 584 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,5,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.transport .wrongKind))))
  IO.println s!"ReplyWitnesses assertion 585 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 585 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.transport .oldValueGeneration)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,6,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 586 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 586 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,6,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.transport .oldValueGeneration))))
  IO.println s!"ReplyWitnesses assertion 587 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 587 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.transport .compositionSequence)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,7,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 588 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 588 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,7,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.transport .compositionSequence))))
  IO.println s!"ReplyWitnesses assertion 589 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 589 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.transport .busy)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,8,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 590 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 590 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,8,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.transport .busy))))
  IO.println s!"ReplyWitnesses assertion 591 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 591 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.transport .desync)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,9,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 592 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 592 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,9,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.transport .desync))))
  IO.println s!"ReplyWitnesses assertion 593 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 593 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.transport .wrongPhase)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,10,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 594 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 594 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,10,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.transport .wrongPhase))))
  IO.println s!"ReplyWitnesses assertion 595 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 595 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.transport .wrongAckPhase)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,11,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 596 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 596 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,11,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.transport .wrongAckPhase))))
  IO.println s!"ReplyWitnesses assertion 597 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 597 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.transport .wrongAckGeneration)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,12,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 598 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 598 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,12,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.transport .wrongAckGeneration))))
  IO.println s!"ReplyWitnesses assertion 599 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 599 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.transport .wrongAckCommit)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,13,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 600 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 600 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,13,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.transport .wrongAckCommit))))
  IO.println s!"ReplyWitnesses assertion 601 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 601 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.transport .wrongRecoveryGeneration)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,14,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 602 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 602 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,14,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.transport .wrongRecoveryGeneration))))
  IO.println s!"ReplyWitnesses assertion 603 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 603 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.transport .retired)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 604 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 604 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.transport .retired))))
  IO.println s!"ReplyWitnesses assertion 605 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 605 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.refused .busy)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 606 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 606 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.refused .busy))))
  IO.println s!"ReplyWitnesses assertion 607 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 607 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.refused .halted)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 608 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 608 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.refused .halted))))
  IO.println s!"ReplyWitnesses assertion 609 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 609 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.refused .deferred)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 610 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 610 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.refused .deferred))))
  IO.println s!"ReplyWitnesses assertion 611 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 611 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.refused .routeWrongCode)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,3,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 612 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 612 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,3,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.refused .routeWrongCode))))
  IO.println s!"ReplyWitnesses assertion 613 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 613 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.refused .routeUnknownCode)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 614 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 614 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.refused .routeUnknownCode))))
  IO.println s!"ReplyWitnesses assertion 615 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 615 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.refused .routeNoncanonical)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,5,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 616 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 616 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,5,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.refused .routeNoncanonical))))
  IO.println s!"ReplyWitnesses assertion 617 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 617 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.refused .routeStale)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,6,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 618 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 618 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,6,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.refused .routeStale))))
  IO.println s!"ReplyWitnesses assertion 619 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 619 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.refused .activationMissingCode)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,7,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 620 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 620 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,7,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.refused .activationMissingCode))))
  IO.println s!"ReplyWitnesses assertion 621 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 621 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.refused .activationParameterCode)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,8,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 622 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 622 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,8,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.refused .activationParameterCode))))
  IO.println s!"ReplyWitnesses assertion 623 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 623 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.refused .activationParameterIllTyped)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,9,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 624 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 624 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,9,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.refused .activationParameterIllTyped))))
  IO.println s!"ReplyWitnesses assertion 625 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 625 failed")
  (pure () : IO Unit)
#eval do
  -- Retired adapter-only refusal legacyNoRoute is rejected by the current typed protocol.
  let passed : Bool := decide (RejectX.parseRecord ⟨0x2500,[1,256,0,0,0,0],[],none⟩ = Except.error Reject.Error.invalidCode)
  IO.println s!"ReplyWitnesses assertion 626 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 626 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reject.Error.invalidCode))
  IO.println s!"ReplyWitnesses assertion 627 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 627 failed")
  (pure () : IO Unit)
#eval do
  -- Retired adapter-only refusal legacyInvalidMappedView is rejected by the current typed protocol.
  let passed : Bool := decide (RejectX.parseRecord ⟨0x2500,[1,257,0,0,0,0],[],none⟩ = Except.error Reject.Error.invalidCode)
  IO.println s!"ReplyWitnesses assertion 628 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 628 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,1,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reject.Error.invalidCode))
  IO.println s!"ReplyWitnesses assertion 629 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 629 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.refused .legacyEmptyDrain)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,2,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 630 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 630 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,2,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.refused .legacyEmptyDrain))))
  IO.println s!"ReplyWitnesses assertion 631 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 631 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.refused .legacyUnready)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,3,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 632 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 632 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,3,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.refused .legacyUnready))))
  IO.println s!"ReplyWitnesses assertion 633 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 633 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.inboundCodec .truncated)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 634 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 634 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.inboundCodec .truncated))))
  IO.println s!"ReplyWitnesses assertion 635 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 635 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.inboundCodec .badMagic)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,2,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 636 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 636 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,2,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.inboundCodec .badMagic))))
  IO.println s!"ReplyWitnesses assertion 637 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 637 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.inboundCodec .badVersion)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,2,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 638 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 638 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,2,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.inboundCodec .badVersion))))
  IO.println s!"ReplyWitnesses assertion 639 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 639 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.inboundCodec .badTag)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,2,0,0,0,3,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 640 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 640 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,2,0,0,0,3,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.inboundCodec .badTag))))
  IO.println s!"ReplyWitnesses assertion 641 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 641 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.inboundCodec .nonCanonicalNat)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,2,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 642 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 642 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,2,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.inboundCodec .nonCanonicalNat))))
  IO.println s!"ReplyWitnesses assertion 643 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 643 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.inboundCodec .malformedUTF8)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,2,0,0,0,5,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 644 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 644 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,2,0,0,0,5,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.inboundCodec .malformedUTF8))))
  IO.println s!"ReplyWitnesses assertion 645 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 645 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.inboundCodec .trailingBytes)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,2,0,0,0,6,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 646 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 646 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,2,0,0,0,6,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.inboundCodec .trailingBytes))))
  IO.println s!"ReplyWitnesses assertion 647 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 647 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.inboundCodec .tooLarge)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,2,0,0,0,7,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 648 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 648 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,2,0,0,0,7,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.inboundCodec .tooLarge))))
  IO.println s!"ReplyWitnesses assertion 649 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 649 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.inboundCodec .tooDeep)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,2,0,0,0,8,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 650 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 650 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,2,0,0,0,8,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.inboundCodec .tooDeep))))
  IO.println s!"ReplyWitnesses assertion 651 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 651 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.inboundCodec .natTooWide)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,2,0,0,0,9,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 652 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 652 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,2,0,0,0,9,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.inboundCodec .natTooWide))))
  IO.println s!"ReplyWitnesses assertion 653 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 653 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.resource .allocationExhausted)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,8,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 654 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 654 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,8,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.resource .allocationExhausted))))
  IO.println s!"ReplyWitnesses assertion 655 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 655 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.resource .wireValueOutOfRange)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,8,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 656 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 656 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,8,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.resource .wireValueOutOfRange))))
  IO.println s!"ReplyWitnesses assertion 657 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 657 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.resource .identifierExhausted)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,8,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 658 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 658 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,8,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.resource .identifierExhausted))))
  IO.println s!"ReplyWitnesses assertion 659 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 659 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.requestDecode .rawTooLarge)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 660 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 660 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.requestDecode .rawTooLarge))))
  IO.println s!"ReplyWitnesses assertion 661 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 661 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.requestDecode .rawTruncated)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 662 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 662 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.requestDecode .rawTruncated))))
  IO.println s!"ReplyWitnesses assertion 663 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 663 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.requestDecode .rawBadMagic)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 664 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 664 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.requestDecode .rawBadMagic))))
  IO.println s!"ReplyWitnesses assertion 665 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 665 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.requestDecode .rawBadVersion)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,3,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 666 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 666 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,3,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.requestDecode .rawBadVersion))))
  IO.println s!"ReplyWitnesses assertion 667 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 667 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.requestDecode .rawMalformedUTF8)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 668 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 668 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.requestDecode .rawMalformedUTF8))))
  IO.println s!"ReplyWitnesses assertion 669 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 669 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.requestDecode .rawTrailingBytes)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,5,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 670 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 670 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,5,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.requestDecode .rawTrailingBytes))))
  IO.println s!"ReplyWitnesses assertion 671 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 671 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.requestDecode .rawImpossibleCount)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,6,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 672 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 672 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,6,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.requestDecode .rawImpossibleCount))))
  IO.println s!"ReplyWitnesses assertion 673 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 673 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.requestDecode .invalidSchema)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,7,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 674 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 674 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,7,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.requestDecode .invalidSchema))))
  IO.println s!"ReplyWitnesses assertion 675 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 675 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.requestDecode .invalidRecord)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,8,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 676 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 676 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,8,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.requestDecode .invalidRecord))))
  IO.println s!"ReplyWitnesses assertion 677 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 677 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.requestDecode .invalidKind)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,9,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 678 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 678 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,9,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.requestDecode .invalidKind))))
  IO.println s!"ReplyWitnesses assertion 679 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 679 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.requestDecode .invalidOrigin)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,10,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 680 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 680 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,10,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.requestDecode .invalidOrigin))))
  IO.println s!"ReplyWitnesses assertion 681 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 681 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.requestDecode .reservedWord)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,11,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 682 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 682 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,11,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.requestDecode .reservedWord))))
  IO.println s!"ReplyWitnesses assertion 683 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 683 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.requestDecode .packWrongCount)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,12,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 684 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 684 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,12,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.requestDecode .packWrongCount))))
  IO.println s!"ReplyWitnesses assertion 685 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 685 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.requestDecode .packNonzeroPadding)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,13,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 686 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 686 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,13,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.requestDecode .packNonzeroPadding))))
  IO.println s!"ReplyWitnesses assertion 687 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 687 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.commandCodec 4294967295 .truncated)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,6,0,0,0,0,0,0,0,255,255,255,255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 688 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 688 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,6,0,0,0,0,0,0,0,255,255,255,255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.commandCodec 4294967295 .truncated))))
  IO.println s!"ReplyWitnesses assertion 689 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 689 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.commandCodec 4294967295 .badMagic)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,6,0,0,0,1,0,0,0,255,255,255,255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 690 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 690 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,6,0,0,0,1,0,0,0,255,255,255,255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.commandCodec 4294967295 .badMagic))))
  IO.println s!"ReplyWitnesses assertion 691 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 691 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.commandCodec 4294967295 .badVersion)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,6,0,0,0,2,0,0,0,255,255,255,255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 692 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 692 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,6,0,0,0,2,0,0,0,255,255,255,255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.commandCodec 4294967295 .badVersion))))
  IO.println s!"ReplyWitnesses assertion 693 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 693 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.commandCodec 4294967295 .badTag)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,6,0,0,0,3,0,0,0,255,255,255,255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 694 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 694 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,6,0,0,0,3,0,0,0,255,255,255,255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.commandCodec 4294967295 .badTag))))
  IO.println s!"ReplyWitnesses assertion 695 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 695 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.commandCodec 4294967295 .nonCanonicalNat)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,6,0,0,0,4,0,0,0,255,255,255,255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 696 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 696 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,6,0,0,0,4,0,0,0,255,255,255,255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.commandCodec 4294967295 .nonCanonicalNat))))
  IO.println s!"ReplyWitnesses assertion 697 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 697 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.commandCodec 4294967295 .malformedUTF8)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,6,0,0,0,5,0,0,0,255,255,255,255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 698 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 698 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,6,0,0,0,5,0,0,0,255,255,255,255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.commandCodec 4294967295 .malformedUTF8))))
  IO.println s!"ReplyWitnesses assertion 699 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 699 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.commandCodec 4294967295 .trailingBytes)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,6,0,0,0,6,0,0,0,255,255,255,255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 700 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 700 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,6,0,0,0,6,0,0,0,255,255,255,255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.commandCodec 4294967295 .trailingBytes))))
  IO.println s!"ReplyWitnesses assertion 701 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 701 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.commandCodec 4294967295 .tooLarge)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,6,0,0,0,7,0,0,0,255,255,255,255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 702 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 702 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,6,0,0,0,7,0,0,0,255,255,255,255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.commandCodec 4294967295 .tooLarge))))
  IO.println s!"ReplyWitnesses assertion 703 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 703 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.commandCodec 4294967295 .tooDeep)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,6,0,0,0,8,0,0,0,255,255,255,255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 704 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 704 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,6,0,0,0,8,0,0,0,255,255,255,255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.commandCodec 4294967295 .tooDeep))))
  IO.println s!"ReplyWitnesses assertion 705 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 705 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.commandCodec 4294967295 .natTooWide)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,6,0,0,0,9,0,0,0,255,255,255,255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 706 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 706 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,6,0,0,0,9,0,0,0,255,255,255,255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.commandCodec 4294967295 .natTooWide))))
  IO.println s!"ReplyWitnesses assertion 707 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 707 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.wrongModuleEpoch)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,3,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 708 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 708 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,3,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.wrongModuleEpoch))))
  IO.println s!"ReplyWitnesses assertion 709 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 709 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.commandTooMany)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 710 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 710 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.commandTooMany))))
  IO.println s!"ReplyWitnesses assertion 711 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 711 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.commandNotCommand 4294967295)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,5,0,0,0,0,0,0,0,255,255,255,255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 712 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 712 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,5,0,0,0,0,0,0,0,255,255,255,255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.commandNotCommand 4294967295))))
  IO.println s!"ReplyWitnesses assertion 713 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 713 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.commandTotalTooLarge)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,7,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 714 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 714 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,7,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.commandTotalTooLarge))))
  IO.println s!"ReplyWitnesses assertion 715 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 715 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.capacity 17 29)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,17,0,0,0,29,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 716 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 716 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,17,0,0,0,29,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.capacity 17 29))))
  IO.println s!"ReplyWitnesses assertion 717 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 717 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.base (.capacity 4294967295 4294967295)) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,255,255,255,255,255,255,255,255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 718 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 718 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,255,255,255,255,255,255,255,255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.base (.capacity 4294967295 4294967295))))
  IO.println s!"ReplyWitnesses assertion 719 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 719 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,16,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reject.Error.invalidCode))
  IO.println s!"ReplyWitnesses assertion 720 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 720 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,255,255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reject.Error.invalidCode))
  IO.println s!"ReplyWitnesses assertion 721 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 721 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reject.Error.invalidCode))
  IO.println s!"ReplyWitnesses assertion 722 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 722 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,4,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reject.Error.invalidCode))
  IO.println s!"ReplyWitnesses assertion 723 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 723 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,2,0,0,0,10,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reject.Error.invalidCode))
  IO.println s!"ReplyWitnesses assertion 724 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 724 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,3,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reject.Error.invalidCode))
  IO.println s!"ReplyWitnesses assertion 725 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 725 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,4,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reject.Error.invalidCode))
  IO.println s!"ReplyWitnesses assertion 726 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 726 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,5,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reject.Error.invalidCode))
  IO.println s!"ReplyWitnesses assertion 727 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 727 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,6,0,0,0,10,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reject.Error.invalidCode))
  IO.println s!"ReplyWitnesses assertion 728 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 728 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,7,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reject.Error.invalidCode))
  IO.println s!"ReplyWitnesses assertion 729 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 729 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,8,0,0,0,3,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reject.Error.invalidCode))
  IO.println s!"ReplyWitnesses assertion 730 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 730 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reject.Error.invalidCode))
  IO.println s!"ReplyWitnesses assertion 731 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 731 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,255,255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reject.Error.invalidCode))
  IO.println s!"ReplyWitnesses assertion 732 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 732 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reject.Error.invalidCode))
  IO.println s!"ReplyWitnesses assertion 733 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 733 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reject.Error.invalidCode))
  IO.println s!"ReplyWitnesses assertion 734 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 734 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reject.Error.invalidCode))
  IO.println s!"ReplyWitnesses assertion 735 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 735 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reject.Error.invalidCode))
  IO.println s!"ReplyWitnesses assertion 736 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 736 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reject.Error.invalidCode))
  IO.println s!"ReplyWitnesses assertion 737 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 737 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,2,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reject.Error.invalidCode))
  IO.println s!"ReplyWitnesses assertion 738 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 738 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reject.Error.invalidCode))
  IO.println s!"ReplyWitnesses assertion 739 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 739 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,3,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reject.Error.invalidCode))
  IO.println s!"ReplyWitnesses assertion 740 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 740 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,3,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reject.Error.invalidCode))
  IO.println s!"ReplyWitnesses assertion 741 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 741 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,4,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reject.Error.invalidCode))
  IO.println s!"ReplyWitnesses assertion 742 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 742 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reject.Error.invalidCode))
  IO.println s!"ReplyWitnesses assertion 743 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 743 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,7,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reject.Error.invalidCode))
  IO.println s!"ReplyWitnesses assertion 744 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 744 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,7,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reject.Error.invalidCode))
  IO.println s!"ReplyWitnesses assertion 745 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 745 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,8,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reject.Error.invalidCode))
  IO.println s!"ReplyWitnesses assertion 746 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 746 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,8,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reject.Error.invalidCode))
  IO.println s!"ReplyWitnesses assertion 747 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 747 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reject.Error.invalidCode))
  IO.println s!"ReplyWitnesses assertion 748 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 748 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reject.Error.invalidCode))
  IO.println s!"ReplyWitnesses assertion 749 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 749 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,5,0,0,0,0,0,0,0,7,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reject.Error.invalidCode))
  IO.println s!"ReplyWitnesses assertion 750 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 750 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,6,0,0,0,0,0,0,0,7,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reject.Error.invalidCode))
  IO.println s!"ReplyWitnesses assertion 751 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 751 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,17,0,0,0,29,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reject.Error.reservedWord))
  IO.println s!"ReplyWitnesses assertion 752 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 752 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,17,0,0,0,29,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reject.Error.reservedWord))
  IO.println s!"ReplyWitnesses assertion 753 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 753 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,99,0,0,0,99,0,0,0,99,0,0,0,99,0,0,0,1,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reject.Error.reservedWord))
  IO.println s!"ReplyWitnesses assertion 754 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 754 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,5,0,0,0,99,0,0,0,99,0,0,0,99,0,0,0,99,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reject.Error.invalidRecord))
  IO.println s!"ReplyWitnesses assertion 755 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 755 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,1,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,17,0,0,0,29,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reject.Error.invalidSchema))
  IO.println s!"ReplyWitnesses assertion 756 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 756 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,17,0,0,0,29,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,120] = Except.error (Reject.Error.raw .trailingBytes)))
  IO.println s!"ReplyWitnesses assertion 757 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 757 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.legacyInbound .wrongCode) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 758 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 758 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.legacyInbound .wrongCode)))
  IO.println s!"ReplyWitnesses assertion 759 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 759 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reject.Error.invalidCode))
  IO.println s!"ReplyWitnesses assertion 760 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 760 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [] = Except.error (Reject.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 761 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 761 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76] = Except.error (Reject.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 762 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 762 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80] = Except.error (Reject.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 763 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 763 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82] = Except.error (Reject.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 764 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 764 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84] = Except.error (Reject.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 765 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 765 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2] = Except.error (Reject.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 766 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 766 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0] = Except.error (Reject.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 767 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 767 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0] = Except.error (Reject.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 768 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 768 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0] = Except.error (Reject.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 769 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 769 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3] = Except.error (Reject.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 770 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 770 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0] = Except.error (Reject.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 771 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 771 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0] = Except.error (Reject.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 772 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 772 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0] = Except.error (Reject.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 773 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 773 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1] = Except.error (Reject.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 774 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 774 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0] = Except.error (Reject.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 775 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 775 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0] = Except.error (Reject.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 776 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 776 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 777 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 777 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 778 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 778 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 779 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 779 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 780 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 780 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 781 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 781 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 782 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 782 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 783 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 783 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 784 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 784 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 785 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 785 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 786 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 786 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 787 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 787 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 788 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 788 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 789 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 789 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 790 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 790 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,0,1] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 791 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 791 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,0,1,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 792 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 792 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,0,1,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 793 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 793 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,0,1,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 794 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 794 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,0,1,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 795 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 795 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,0,1,0,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 796 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 796 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,0,1,0,0,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 797 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 797 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,0,1,0,0,0,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 798 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 798 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,0,1,0,0,0,0,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 799 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 799 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,0,1,0,0,0,0,0,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 800 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 800 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 801 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 801 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 802 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 802 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 803 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 803 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 804 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 804 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 805 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 805 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 806 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 806 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 807 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 807 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 808 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 808 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 809 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 809 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 810 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 810 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 811 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 811 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 812 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 812 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reject.Error.raw .trailingBytes)))
  IO.println s!"ReplyWitnesses assertion 813 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 813 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.legacyInbound .malformed) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,1,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 814 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 814 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,1,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.legacyInbound .malformed)))
  IO.println s!"ReplyWitnesses assertion 815 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 815 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,1,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reject.Error.invalidCode))
  IO.println s!"ReplyWitnesses assertion 816 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 816 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [] = Except.error (Reject.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 817 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 817 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76] = Except.error (Reject.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 818 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 818 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80] = Except.error (Reject.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 819 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 819 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82] = Except.error (Reject.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 820 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 820 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84] = Except.error (Reject.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 821 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 821 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2] = Except.error (Reject.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 822 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 822 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0] = Except.error (Reject.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 823 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 823 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0] = Except.error (Reject.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 824 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 824 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0] = Except.error (Reject.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 825 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 825 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3] = Except.error (Reject.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 826 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 826 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0] = Except.error (Reject.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 827 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 827 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0] = Except.error (Reject.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 828 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 828 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0] = Except.error (Reject.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 829 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 829 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1] = Except.error (Reject.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 830 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 830 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0] = Except.error (Reject.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 831 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 831 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0] = Except.error (Reject.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 832 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 832 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 833 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 833 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 834 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 834 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 835 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 835 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 836 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 836 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 837 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 837 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 838 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 838 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 839 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 839 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 840 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 840 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 841 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 841 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 842 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 842 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 843 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 843 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 844 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 844 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 845 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 845 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,1] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 846 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 846 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,1,1] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 847 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 847 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,1,1,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 848 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 848 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,1,1,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 849 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 849 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,1,1,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 850 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 850 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,1,1,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 851 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 851 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,1,1,0,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 852 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 852 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,1,1,0,0,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 853 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 853 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,1,1,0,0,0,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 854 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 854 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,1,1,0,0,0,0,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 855 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 855 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,1,1,0,0,0,0,0,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 856 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 856 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,1,1,0,0,0,0,0,0,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 857 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 857 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,1,1,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 858 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 858 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,1,1,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 859 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 859 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,1,1,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 860 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 860 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,1,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 861 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 861 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,1,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 862 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 862 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,1,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 863 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 863 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,1,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 864 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 864 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,1,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 865 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 865 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,1,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 866 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 866 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,1,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 867 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 867 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,1,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 868 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 868 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,1,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reject.Error.raw .trailingBytes)))
  IO.println s!"ReplyWitnesses assertion 869 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 869 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.encode (.legacyInbound .unknownId) = Except.ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,2,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]))
  IO.println s!"ReplyWitnesses assertion 870 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 870 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,2,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.ok (RejectX.Reason.legacyInbound .unknownId)))
  IO.println s!"ReplyWitnesses assertion 871 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 871 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,2,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reject.Error.invalidCode))
  IO.println s!"ReplyWitnesses assertion 872 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 872 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [] = Except.error (Reject.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 873 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 873 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76] = Except.error (Reject.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 874 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 874 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80] = Except.error (Reject.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 875 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 875 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82] = Except.error (Reject.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 876 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 876 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84] = Except.error (Reject.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 877 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 877 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2] = Except.error (Reject.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 878 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 878 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0] = Except.error (Reject.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 879 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 879 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0] = Except.error (Reject.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 880 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 880 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0] = Except.error (Reject.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 881 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 881 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3] = Except.error (Reject.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 882 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 882 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0] = Except.error (Reject.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 883 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 883 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0] = Except.error (Reject.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 884 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 884 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0] = Except.error (Reject.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 885 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 885 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1] = Except.error (Reject.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 886 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 886 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0] = Except.error (Reject.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 887 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 887 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0] = Except.error (Reject.Error.raw .truncated)))
  IO.println s!"ReplyWitnesses assertion 888 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 888 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 889 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 889 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 890 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 890 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 891 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 891 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 892 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 892 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 893 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 893 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 894 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 894 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 895 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 895 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 896 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 896 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 897 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 897 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 898 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 898 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 899 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 899 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 900 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 900 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 901 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 901 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,2] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 902 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 902 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,2,1] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 903 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 903 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,2,1,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 904 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 904 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,2,1,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 905 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 905 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,2,1,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 906 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 906 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,2,1,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 907 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 907 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,2,1,0,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 908 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 908 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,2,1,0,0,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 909 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 909 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,2,1,0,0,0,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 910 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 910 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,2,1,0,0,0,0,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 911 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 911 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,2,1,0,0,0,0,0,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 912 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 912 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,2,1,0,0,0,0,0,0,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 913 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 913 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,2,1,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 914 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 914 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,2,1,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 915 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 915 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,2,1,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 916 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 916 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,2,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 917 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 917 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,2,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 918 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 918 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,2,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 919 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 919 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,2,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 920 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 920 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,2,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 921 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 921 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,2,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 922 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 922 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,2,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 923 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 923 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,2,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reject.Error.raw .impossibleCount)))
  IO.println s!"ReplyWitnesses assertion 924 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 924 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,2,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error (Reject.Error.raw .trailingBytes)))
  IO.println s!"ReplyWitnesses assertion 925 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 925 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reject.Error.invalidCode))
  IO.println s!"ReplyWitnesses assertion 926 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 926 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reject.Error.invalidCode))
  IO.println s!"ReplyWitnesses assertion 927 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 927 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,3,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reject.Error.invalidCode))
  IO.println s!"ReplyWitnesses assertion 928 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 928 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,12,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reject.Error.invalidCode))
  IO.println s!"ReplyWitnesses assertion 929 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 929 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,0,1,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reject.Error.invalidCode))
  IO.println s!"ReplyWitnesses assertion 930 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 930 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,0,1,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reject.Error.invalidCode))
  IO.println s!"ReplyWitnesses assertion 931 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 931 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reject.Error.reservedWord))
  IO.println s!"ReplyWitnesses assertion 932 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 932 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reject.Error.reservedWord))
  IO.println s!"ReplyWitnesses assertion 933 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 933 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reject.Error.reservedWord))
  IO.println s!"ReplyWitnesses assertion 934 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 934 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,2,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reject.Error.invalidCode))
  IO.println s!"ReplyWitnesses assertion 935 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 935 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,4,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reject.Error.invalidCode))
  IO.println s!"ReplyWitnesses assertion 936 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 936 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (RejectX.decode [76,80,82,84,2,0,0,0,4,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reject.Error.invalidSchema))
  IO.println s!"ReplyWitnesses assertion 937 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 937 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide ((Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0]).isOk = true))
  IO.println s!"ReplyWitnesses assertion 938 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 938 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.wrongOrder))
  IO.println s!"ReplyWitnesses assertion 939 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 939 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.wrongOrder))
  IO.println s!"ReplyWitnesses assertion 940 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 940 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.wrongOrder))
  IO.println s!"ReplyWitnesses assertion 941 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 941 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.wrongOrder))
  IO.println s!"ReplyWitnesses assertion 942 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 942 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.wrongOrder))
  IO.println s!"ReplyWitnesses assertion 943 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 943 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.wrongOrder))
  IO.println s!"ReplyWitnesses assertion 944 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 944 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.wrongOrder))
  IO.println s!"ReplyWitnesses assertion 945 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 945 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.wrongOrder))
  IO.println s!"ReplyWitnesses assertion 946 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 946 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0] = Except.error Reply2.Structural.Error.wrongOrder))
  IO.println s!"ReplyWitnesses assertion 947 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 947 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.wrongOrder))
  IO.println s!"ReplyWitnesses assertion 948 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 948 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0] = Except.error Reply2.Structural.Error.wrongOrder))
  IO.println s!"ReplyWitnesses assertion 949 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 949 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.wrongOrder))
  IO.println s!"ReplyWitnesses assertion 950 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 950 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.wrongOrder))
  IO.println s!"ReplyWitnesses assertion 951 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 951 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.wrongOrder))
  IO.println s!"ReplyWitnesses assertion 952 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 952 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0] = Except.error Reply2.Structural.Error.wrongOrder))
  IO.println s!"ReplyWitnesses assertion 953 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 953 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.wrongOrder))
  IO.println s!"ReplyWitnesses assertion 954 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 954 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0] = Except.error Reply2.Structural.Error.wrongOrder))
  IO.println s!"ReplyWitnesses assertion 955 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 955 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.wrongOrder))
  IO.println s!"ReplyWitnesses assertion 956 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 956 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.wrongOrder))
  IO.println s!"ReplyWitnesses assertion 957 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 957 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.wrongOrder))
  IO.println s!"ReplyWitnesses assertion 958 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 958 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0] = Except.error Reply2.Structural.Error.wrongOrder))
  IO.println s!"ReplyWitnesses assertion 959 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 959 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.wrongOrder))
  IO.println s!"ReplyWitnesses assertion 960 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 960 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0] = Except.error Reply2.Structural.Error.wrongOrder))
  IO.println s!"ReplyWitnesses assertion 961 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 961 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 962 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 962 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 963 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 963 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 964 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 964 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 965 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 965 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 966 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 966 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 967 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 967 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 968 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 968 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 969 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 969 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 970 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 970 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 971 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 971 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 972 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 972 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 973 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 973 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 974 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 974 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 975 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 975 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 976 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 976 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 977 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 977 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 978 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 978 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 979 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 979 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 980 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 980 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 981 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 981 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 982 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 982 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 983 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 983 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 984 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 984 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 985 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 985 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 986 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 986 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 987 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 987 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 988 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 988 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 989 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 989 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 990 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 990 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 991 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 991 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 992 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 992 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 993 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 993 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 994 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 994 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 995 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 995 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 996 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 996 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 997 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 997 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 998 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 998 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 999 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 999 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1000 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1000 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1001 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1001 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1002 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1002 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1003 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1003 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1004 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1004 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1005 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1005 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1006 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1006 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1007 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1007 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1008 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1008 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1009 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1009 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1010 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1010 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1011 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1011 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1012 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1012 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1013 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1013 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1014 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1014 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1015 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1015 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1016 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1016 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1017 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1017 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1018 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1018 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1019 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1019 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1020 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1020 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1021 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1021 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1022 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1022 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1023 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1023 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1024 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1024 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1025 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1025 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1026 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1026 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1027 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1027 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1028 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1028 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1029 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1029 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1030 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1030 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1031 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1031 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1032 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1032 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1033 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1033 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1034 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1034 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1035 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1035 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1036 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1036 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1037 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1037 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1038 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1038 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1039 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1039 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1040 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1040 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1041 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1041 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1042 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1042 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1043 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1043 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1044 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1044 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1045 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1045 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1046 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1046 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1047 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1047 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1048 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1048 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1049 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1049 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1050 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1050 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1051 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1051 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1052 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1052 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1053 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1053 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1054 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1054 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1055 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1055 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1056 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1056 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1057 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1057 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide ((Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]).isOk = true))
  IO.println s!"ReplyWitnesses assertion 1058 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1058 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide ((Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0]).isOk = true))
  IO.println s!"ReplyWitnesses assertion 1059 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1059 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide ((Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]).isOk = true))
  IO.println s!"ReplyWitnesses assertion 1060 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1060 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide ((Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,6,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0]).isOk = true))
  IO.println s!"ReplyWitnesses assertion 1061 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1061 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide ((Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,6,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0]).isOk = true))
  IO.println s!"ReplyWitnesses assertion 1062 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1062 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,6,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.wrongOrder))
  IO.println s!"ReplyWitnesses assertion 1063 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1063 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,6,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0,64,38,0,0,3,0,0,0,0,0,0,0,1,0,0,0,114,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.wrongOrder))
  IO.println s!"ReplyWitnesses assertion 1064 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1064 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.wrongOrder))
  IO.println s!"ReplyWitnesses assertion 1065 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1065 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,5,0,0,0,0,38,0,0,18,0,0,0,1,0,0,0,0,0,0,0,7,0,0,0,11,0,0,0,13,0,0,0,17,0,0,0,19,0,0,0,23,0,0,0,1,0,0,0,5,0,0,0,1,0,0,0,19,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,32,38,0,0,4,0,0,0,19,0,0,0,0,0,0,0,1,0,0,0,113,0,0,0,0,0,0,0,0,0,0,0,16,38,0,0,1,0,0,0,29,0,0,0,1,0,0,0,1,0,0,0,65,0,0,0,0,48,38,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.wrongOrder))
  IO.println s!"ReplyWitnesses assertion 1066 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1066 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,0,0,0,0] = Except.error Reply2.Structural.Error.invalidHeader))
  IO.println s!"ReplyWitnesses assertion 1067 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1067 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.parseDiagnosticCode [] = Except.error (Reply2.Structural.Error.code .tooDeep)))
  IO.println s!"ReplyWitnesses assertion 1068 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1068 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.parseDiagnosticCode [8] = Except.error (Reply2.Structural.Error.code .tooDeep)))
  IO.println s!"ReplyWitnesses assertion 1069 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1069 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.parseDiagnosticCode [11] = Except.error (Reply2.Structural.Error.code .truncated)))
  IO.println s!"ReplyWitnesses assertion 1070 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1070 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.parseDiagnosticCode [11,0,0,0,0] = Except.ok (Lakeport.Signals.DataCode.named 0)))
  IO.println s!"ReplyWitnesses assertion 1071 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1071 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.parseDiagnosticCode [8,0] = Except.ok (Lakeport.Signals.DataCode.list .unit)))
  IO.println s!"ReplyWitnesses assertion 1072 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1072 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Reply2.Structural.parseDiagnosticCode [0,0] = Except.error (Reply2.Structural.Error.code .trailingBytes)))
  IO.println s!"ReplyWitnesses assertion 1073 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1073 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Model.narrow 4294967295 = Except.ok 4294967295))
  IO.println s!"ReplyWitnesses assertion 1074 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1074 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Model.narrow 4294967296 = Except.error Model.Error.outOfRange))
  IO.println s!"ReplyWitnesses assertion 1075 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1075 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Model.snapshot (⟨⟨⟨4294967296,0,0⟩,0,0,0,⟨0⟩,1,0⟩,[]⟩ : Lakeport.Web.Session2.Snapshot) = Except.error Model.Error.invalidSnapshot))
  IO.println s!"ReplyWitnesses assertion 1076 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1076 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Model.snapshot (⟨⟨⟨4294967296,0,0⟩,0,0,0,⟨0⟩,0,1⟩,[]⟩ : Lakeport.Web.Session2.Snapshot) = Except.error Model.Error.invalidSnapshot))
  IO.println s!"ReplyWitnesses assertion 1077 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1077 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Model.snapshot (⟨⟨⟨4294967296,0,0⟩,0,0,0,⟨0⟩,0,0⟩,[]⟩ : Lakeport.Web.Session2.Snapshot) = Except.error Model.Error.outOfRange))
  IO.println s!"ReplyWitnesses assertion 1078 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1078 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (LegacyDifferential.decodeNamed 0 [76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,2,8,3,1,0,0,0,7,8,3,1,0,0,0,11,8,3,1,0,0,0,13,8,3,1,0,0,0,17,3,1,0,0,0,19] = Except.ok (Lakeport.Web.MigrationConsumer.Input.External.baseReply ⟨7,11,13⟩ 17 19)))
  IO.println s!"ReplyWitnesses assertion 1079 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1079 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (LegacyDifferential.decodeNamed 1 [76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,6,2,2,8,3,1,0,0,0,23,8,3,1,0,0,0,29,8,3,1,0,0,0,31,8,3,1,0,0,0,37,8,3,1,0,0,0,41,3,1,0,0,0,43] = Except.ok (Lakeport.Web.MigrationConsumer.Input.External.rowReply ⟨23,29,31⟩ 37 41 43)))
  IO.println s!"ReplyWitnesses assertion 1080 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1080 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (LegacyDifferential.decodeNamed 0 [76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,6,2,2,8,3,1,0,0,0,23,8,3,1,0,0,0,29,8,3,1,0,0,0,31,8,3,1,0,0,0,37,8,3,1,0,0,0,41,3,1,0,0,0,43] = Except.error LegacyDifferential.InboundError.wrongCode))
  IO.println s!"ReplyWitnesses assertion 1081 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1081 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (LegacyDifferential.decodeNamed 1 [76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,2,8,3,1,0,0,0,7,8,3,1,0,0,0,11,8,3,1,0,0,0,13,8,3,1,0,0,0,17,3,1,0,0,0,19] = Except.error LegacyDifferential.InboundError.wrongCode))
  IO.println s!"ReplyWitnesses assertion 1082 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1082 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (LegacyDifferential.decodeNamed 2 [76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,2,8,3,1,0,0,0,7,8,3,1,0,0,0,11,8,3,1,0,0,0,13,8,3,1,0,0,0,17,3,1,0,0,0,19] = Except.error LegacyDifferential.InboundError.unknownId))
  IO.println s!"ReplyWitnesses assertion 1083 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1083 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (LegacyDifferential.decodeNamed 0 [76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,2,3,0,0,0,0] = Except.error LegacyDifferential.InboundError.malformed))
  IO.println s!"ReplyWitnesses assertion 1084 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1084 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (LegacyDifferential.decodeNamed 1 [76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,6,2,2,3,0,0,0,0] = Except.error LegacyDifferential.InboundError.malformed))
  IO.println s!"ReplyWitnesses assertion 1085 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1085 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (LegacyDifferential.decodeNamed 0 [76,80,68,84,1,0,0,0,0,0,0,0,6,2,6,2,6,2,6,2,6,2,2,3,0,0,0,0] = Except.error LegacyDifferential.InboundError.wrongCode))
  IO.println s!"ReplyWitnesses assertion 1086 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1086 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (LegacyDifferential.decodeNamed 7 [76,80,68,84,1,0,0,0,1,0,0,0,1,6,2,6,2,6,2,6,2,2,8,3,1,0,0,0,7,8,3,1,0,0,0,11,8,3,1,0,0,0,13,8,3,1,0,0,0,17,3,1,0,0,0,19] = Except.error LegacyDifferential.InboundError.wrongEpoch))
  IO.println s!"ReplyWitnesses assertion 1087 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1087 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (LegacyDifferential.decodeNamed 7 [1] = Except.error (LegacyDifferential.InboundError.codec .truncated)))
  IO.println s!"ReplyWitnesses assertion 1088 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1088 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (actual_two_command_snapshot = true))
  IO.println s!"ReplyWitnesses assertion 1089 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1089 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (actual_empty_command_snapshot = true))
  IO.println s!"ReplyWitnesses assertion 1090 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1090 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (actual_ack = true))
  IO.println s!"ReplyWitnesses assertion 1091 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1091 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (actual_absent = true))
  IO.println s!"ReplyWitnesses assertion 1092 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1092 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (actual_initialize_info = true))
  IO.println s!"ReplyWitnesses assertion 1093 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1093 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (Model.oldLive ⟨41,43,47,53,59,61,(.list (.handle (.named 4294967296)))⟩ = Except.ok (⟨41,43,47,53,59,61,(.list (.handle (.named 4294967296)))⟩ : Reply2.Structural.OldLive)))
  IO.println s!"ReplyWitnesses assertion 1094 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1094 failed")
  (pure () : IO Unit)
#eval do
  let passed : Bool := (decide (actual_recovery_info = true))
  IO.println s!"ReplyWitnesses assertion 1095 {passed}"
  unless passed do throw (IO.userError "ReplyWitnesses assertion 1095 failed")
  (pure () : IO Unit)
-- Retired controls refuse independently, including structurally valid payloads.
#eval (do
  for tag in ([0x2611,0x2612,0x2613,0x2617,0x2618,0x2619] : List UInt32) do
    let passed := (Reply2.Structural.parseOp ⟨tag,[3],[],some (ElementWire.props { content := .button })⟩).isNone
    IO.println s!"retired-control-{tag} {passed}"
    unless passed do throw (IO.userError s!"retired control {tag} accepted") : IO Unit)
end ReplyWitnesses
