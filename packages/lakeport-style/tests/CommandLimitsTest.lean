import LakeportStyle.App
import LakeportWeb.Wire2.ReplyDecode
import LakeportWeb.Wire2.SnapshotDecode
import LakeportWeb.Wire2.RejectX

open Lakeport LakeportStyle Lakeport.Web Lakeport.Web.Entry2

namespace CommandLimitsRegression

-- Compile-time guards: defaultProfile fits within default 256 KiB host caps.
#guard maxHeldSnapshotBytes defaultProfile.input ≤ defaultHeldCap
#guard maxHeldSnapshotBytes defaultProfile.drain ≤ defaultHeldCap
#guard maxAckReplyBytes defaultProfile.input ≤ defaultPublicCap
#guard maxAckReplyBytes defaultProfile.drain ≤ defaultPublicCap
#guard defaultProfile.input.maxCount == 64
#guard defaultProfile.input.maxTotalBytes == 131072
#guard defaultProfile.drain.maxCount == 64
#guard defaultProfile.drain.maxTotalBytes == 131072

private def mkApp (cmdCount : Nat) (prof : Session2.Profile := defaultProfile) :
    StyledApp Nat Unit Unit Unit Nat where
  initial := fun _ => 0
  view := fun n => el .div {} [child (button {} s!"Emit ({n})" ())]
  handleEvent := fun n _ _ => some (n + 1, List.range cmdCount)
  edit := fun _ _ _ => none
  message := fun n _ => (n, [])
  decodeNamed := fun _ _ => .ok ()
  commandImage := fun _ k => (Named.encodeNat k).mapError .codec
  appCommit := fun n => n
  descriptor := "Command limits regression app"
  profile := prof

private def stepRaw (app : StyledApp Nat Unit Unit Unit Nat)
    (ctx : StyledApp.Context app) (seq : UInt32) (payload : Wire2.Request2.Payload) :
    Except String (Stepped (StyledApp.Context app)) := do
  let req ← (Wire2.Request2.check ⟨⟨42, 1, 1⟩, seq, payload⟩).mapError reprStr
  let bytes ← (Wire2.Request2.encode req).mapError reprStr
  pure (StyledApp.step ctx (ByteArray.mk bytes.toArray)
    (UInt32.ofNat defaultPublicCap) (UInt32.ofNat defaultHeldCap))

private def bootAndClick (app : StyledApp Nat Unit Unit Unit Nat) :
    Except String (Stepped (StyledApp.Context app)) := do
  let ctx ← (StyledApp.create app ()).mapError reprStr
  let boot ← stepRaw app ctx 0 .initialize
  if boot.kind != .installed then throw s!"boot failed: {reprStr boot.kind}"
  let bootReply ← (Wire2.Reply2.decode boot.pub.data.toList).mapError reprStr
  let buttonId ← match bootReply.fields.ops.findSome? (fun op => match op with
    | .createElement id props => if props.label.startsWith "Emit" then some id else none
    | _ => none) with
    | some id => pure id
    | none => throw "missing Emit button"
  let ack ← stepRaw app boot.next 1
    (.ack bootReply.fields.header.generation bootReply.fields.header.hostDeliveryCommit)
  if ack.kind != .installed then throw s!"ack failed: {reprStr ack.kind}"
  stepRaw app ack.next 2 (.elementCapture buttonId bootReply.fields.header.generation ⟨.click, ()⟩)

/-- 5 commands in one step (previously refused by the old 4-command default) succeeds under
    `defaultProfile` and fits inside the default 256 KiB host caps without retry. -/
def runDefaultAcceptsFive : Except String Unit := do
  let app := mkApp 5
  let clicked ← bootAndClick app
  if clicked.kind != .installed then
    throw s!"expected .installed for 5 commands under defaultProfile, got {reprStr clicked.kind}"
  let held ← (Wire2.Snapshot.decode clicked.held.data.toList).mapError reprStr
  let expected ← ((List.range 5).mapM Named.encodeNat).mapError reprStr
  unless held.images == expected do
    throw s!"expected 5 held command images, got {held.images.length}"
  let clickReply ← (Wire2.Reply2.decode clicked.pub.data.toList).mapError reprStr
  let ack ← stepRaw app clicked.next 3
    (.ack clickReply.fields.header.generation clickReply.fields.header.hostDeliveryCommit)
  if ack.kind != .installed then throw s!"release ack failed: {reprStr ack.kind}"
  let released ← (Wire2.Reply2.decode ack.pub.data.toList).mapError reprStr
  unless released.fields.presented.map (·.bytes) == expected do
    throw "ACK did not release all 5 commands"

/-- Old 4-command profile rejects 5 commands with RejectX `.commandTooMany`. -/
def runLegacyProfileRefusesFive : Except String Unit := do
  let app := mkApp 5 ⟨⟨4, 512⟩, ⟨4, 512⟩⟩
  let clicked ← bootAndClick app
  if clicked.kind != .refused then
    throw s!"expected .refused under 4-command profile, got {reprStr clicked.kind}"
  let reject ← (Wire2.RejectX.decode clicked.pub.data.toList).mapError reprStr
  unless reject == .base .commandTooMany do
    throw s!"expected .base .commandTooMany, got {reprStr reject}"

/-- Exceeding `defaultProfile.input.maxCount` (65 > 64) fails with `.commandTooMany`. -/
def runOverDefaultCountRefuses : Except String Unit := do
  let app := mkApp 65
  let clicked ← bootAndClick app
  if clicked.kind != .refused then
    throw s!"expected .refused for 65 commands under defaultProfile, got {reprStr clicked.kind}"
  let reject ← (Wire2.RejectX.decode clicked.pub.data.toList).mapError reprStr
  unless reject == .base .commandTooMany do
    throw s!"expected .base .commandTooMany, got {reprStr reject}"

/-- Exceeding `maxTotalBytes` fails with `.commandTotalTooLarge`. -/
def runOverTotalBytesRefuses : Except String Unit := do
  let app := mkApp 2 ⟨⟨64, 10⟩, ⟨64, 10⟩⟩
  let clicked ← bootAndClick app
  if clicked.kind != .refused then
    throw s!"expected .refused for bytes > 10, got {reprStr clicked.kind}"
  let reject ← (Wire2.RejectX.decode clicked.pub.data.toList).mapError reprStr
  unless reject == .base .commandTotalTooLarge do
    throw s!"expected .base .commandTotalTooLarge, got {reprStr reject}"

#eval match runDefaultAcceptsFive with
  | .ok () => IO.println "PASS defaultProfile accepts 5 commands in one step within default 256 KiB caps"
  | .error e => throw (IO.userError e)

#eval match runLegacyProfileRefusesFive with
  | .ok () => IO.println "PASS legacy 4-command profile refuses 5 commands with commandTooMany"
  | .error e => throw (IO.userError e)

#eval match runOverDefaultCountRefuses with
  | .ok () => IO.println "PASS defaultProfile refuses 65 commands with commandTooMany"
  | .error e => throw (IO.userError e)

#eval match runOverTotalBytesRefuses with
  | .ok () => IO.println "PASS small maxTotalBytes refuses with commandTotalTooLarge"
  | .error e => throw (IO.userError e)

end CommandLimitsRegression
