import LakeportWeb.Entry
namespace Lakeport.Web.RequestPriority
open Host.Protocol Session2 Wire2
private def invoke (prior : Entry.AppState) (fields : Request2.Structural.Request)
    (caps : Entry2.Caps) := do
  let bytes ← (Request2.Structural.encode fields).toOption
  pure (Entry.appStep prior bytes.toByteArray caps)
private def idle : Option Entry.AppState := do
  let boot ← invoke (Entry.appInitState ()) ⟨⟨11,2,3⟩,0,.initialize⟩ ⟨20000,20000⟩
  let ack ← invoke boot.1 ⟨⟨11,2,3⟩,1,.ack 1 0⟩ ⟨20000,20000⟩
  pure ack.1
private def invalids : List Request2.Payload :=
  [.capture 1 2 .click 0 "bad" .captured,.capture 1 2 .click 1 "" .captured,
   .capture 1 2 .click 0 "" .resync,.capture 1 2 .compositionStart 0 "" .resync,
   .capture 1 2 .compositionUpdate 0 "" .resync,.capture 1 2 .compositionEnd 0 "" .resync]
private def unchanged (prior next : Entry.AppState) : Bool :=
  match prior,next with
  | .pending before,.pending after => before.epoch == after.epoch && before.capacity == after.capacity
  | .ready before,.ready after =>
      before.machine.epoch == after.machine.epoch &&
      before.machine.nextTransportSeq == after.machine.nextTransportSeq &&
      before.machine.commitId == after.machine.commitId &&
      before.machine.releasedThrough == after.machine.releasedThrough &&
      decide (before.machine.phase = after.machine.phase)
  | _,_ => false
private def scenario : Bool := match idle with
  | none => false
  | some ready => [Entry.appInitState (),ready].all fun prior => invalids.all fun payload =>
      match invoke prior ⟨⟨99,98,97⟩,42,payload⟩ ⟨56,0⟩ with
      | none => false
      | some (next,publicBytes,heldBytes) => unchanged prior next && heldBytes.isEmpty &&
          publicBytes.size == 56 && (match RejectX.decode publicBytes.data.toList with
          | .ok (.base (.requestDecode .invalidRecord)) => true | _ => false)
#eval (do
  unless scenario do throw (IO.userError "malformed request must precede wrong epoch and sequence")
  IO.println "PASS six lexical refusals before epoch/sequence for actual pending and ready Entry" : IO Unit)
end Lakeport.Web.RequestPriority
