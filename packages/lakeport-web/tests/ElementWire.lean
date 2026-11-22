import LakeportWeb.Wire2.Request2
import LakeportWeb.Wire2.ValueLaws
import LakeportWeb.Wire2.ReplySemanticDecode
open Lakeport.Web Lakeport.Web.ElementWire ViewApi

private def same [DecidableEq α] [DecidableEq ε] : Except ε α → Except ε α → Bool
  | .ok a, .ok b => decide (a = b)
  | .error a, .error b => decide (a = b)
  | _, _ => false

private def check (ok : Bool) (message : String) : IO Unit :=
  unless ok do throw (IO.userError message)

def main : IO Unit := do
  let p : ElementProps Unit Unit := { content := .nativeView ⟨"test",[("integer",.integer (-9007199254740993)),("text",.string "λ\n")]⟩ }
  check (Structural.parseProps (props p) == some p) "structural props inverse"
  for op in [Wire2.Reply2.Structural.Op.createElement 7 p, .setElement 8 p .preserve] do
    check (Wire2.Reply2.Structural.parseOp (Wire2.Reply2.Structural.opRecord op) == some op) "typed op inverse"
  let header : Wire2.Reply2.Structural.Header := ⟨.remounting,⟨1,2,3⟩,4,5,6,.awaitRemountAck,0,none,none,true,.acceptExternal⟩
  let reply : Wire2.Reply2.Structural.Message := ⟨header,[.createElement 7 p,.setElement 7 p .preserve],[],none,none⟩
  let admitted ← match Wire2.Reply2.check reply with
    | .ok admitted => pure admitted
    | .error e => throw (IO.userError s!"reply semantic admission: {repr e}")
  match Wire2.Reply2.encode admitted with
  | .error e => throw (IO.userError s!"productive reply refused: {repr e}")
  | .ok bytes => check (same ((Wire2.Reply2.decode bytes).map (·.fields)) (.ok reply)) "reply physical inverse"
  check (same (Wire2.Reply2.Structural.parseHeader { Wire2.Reply2.Structural.headerRecord header with payload := some .unit })
    (.error .invalidHeader)) "valid header with payload accepted"
  let ops : List Wire2.Reply2.Structural.Op := [.createText 1 "t",.remove 1,
    .place 1 none 0,.setText 1 "t"]
  for op in ops do
    let record := Wire2.Reply2.Structural.opRecord op
    check (Wire2.Reply2.Structural.parseOp record == some op) "current op inverse"
    check (Wire2.Reply2.Structural.parseOp { record with payload := some .unit } == none) "unexpected op payload accepted"
  -- Specialized view opcodes were removed with the old constructors. Their
  -- original inverse specimens are archived in the migration receipt.
  for tag in ([0x2611,0x2612,0x2613,0x2617,0x2618,0x2619] : List UInt32) do
    check (Wire2.Reply2.Structural.parseOp ⟨tag,[1],[],none⟩ == none) "retired opcode accepted"
  check (Wire2.Reply2.Structural.parseOp ⟨0x2610,[1],["text"],some .unit⟩ == none) "legacy payload accepted"
  check (Wire2.Reply2.Structural.parseOp ⟨0x261a,[1],[],none⟩ == none) "missing props accepted"
  check (Wire2.Reply2.Structural.parseOp ⟨0x261b,[1],[],some .unit⟩ == none) "malformed props accepted"
  let pointer : PointerData := ⟨1,-2,3,1,5,⟨false,true,false,false⟩⟩
  let key : KeyData := ⟨"λ","KeyL",false,⟨false,false,false,false⟩⟩
  let gesture : GestureData := ⟨1,2,3,4,100⟩
  let events : List ElementEvent := [⟨.click,()⟩,
    ⟨.pointerDown,pointer⟩,⟨.pointerMove,pointer⟩,⟨.pointerUp,pointer⟩,⟨.pointerCancel,pointer⟩,
    ⟨.keyDown,key⟩,⟨.keyUp,key⟩,⟨.focus,()⟩,⟨.blur,()⟩,⟨.scroll,⟨1,2,-3,4⟩⟩,
    ⟨.touchStart,[pointer]⟩,⟨.touchMove,[pointer]⟩,⟨.touchEnd,[pointer]⟩,⟨.touchCancel,[]⟩,
    ⟨.pan,gesture⟩,⟨.pinch,gesture⟩,⟨.swipe,gesture⟩]
  for event in events do
    let request ← match Wire2.Request2.check ⟨⟨1,2,3⟩,4,.elementCapture 5 6 event⟩ with
      | .ok request => pure request
      | .error e => throw (IO.userError s!"event admission: {repr e}")
    match Wire2.Request2.encode request with
    | .error e => throw (IO.userError s!"productive request refused: {repr e}")
    | .ok bytes =>
      check (same ((Wire2.Request2.decode bytes).map (·.fields)) (.ok request.fields)) "request physical inverse"
      check (bytes.length == Wire2.Request2.size request) "request physical size"
  let oldPayloads : List Wire2.Request2.Payload := [.capture 1 2 .click 0 "" .captured,
    .ack 1 2,.presentationFailed 1,.recoverHostInvariant 1,.named 1 [0,255],.drain,.retire,.initialize]
  for payload in oldPayloads do
    let request : Wire2.Request2.Structural.Request := ⟨⟨1,2,3⟩,4,payload⟩
    match Wire2.Request2.Structural.record request with
    | .error e => throw (IO.userError s!"legacy record refused: {repr e}")
    | .ok record =>
      check (same (Wire2.Request2.Structural.parseRecord record) (.ok request)) "legacy request inverse"
      check (same (Wire2.Request2.Structural.parseRecord { record with payload := some .unit }) (.error .invalidRecord)) "legacy request payload accepted"
  check (same (Wire2.Request2.Structural.parseRecord ⟨0x2408,[1,2,3,4,0,6,5],[],some .unit⟩) (.error .invalidRecord)) "malformed event accepted"
  check (same (Wire2.Request2.Structural.parseRecord ⟨0x2405,[1,2,3,4,0],[],some .unit⟩) (.error .invalidRecord)) "control payload accepted"
  check (same (Wire2.Reply2.Structural.parseHeader ⟨0x2600,[],[],some .unit⟩) (.error .invalidHeader)) "header payload accepted"
  check (same (Wire2.Reply2.Structural.parsePresented ⟨0x2620,[0,0,0],[],some .unit⟩) (.error .invalidPresented)) "presentation payload accepted"
  check (same (Wire2.Reply2.Structural.parseMetadata ⟨0x2630,[],[],some .unit⟩) (.error .invalidMetadata)) "metadata payload accepted"
  check (same (Wire2.Reply2.Structural.parseAppInfo ⟨0x2640,[0,0],[],some .unit⟩) (.error .invalidAppInfo)) "app-info payload accepted"
  IO.println "typed Wire2 productive/malformed tests passed"
