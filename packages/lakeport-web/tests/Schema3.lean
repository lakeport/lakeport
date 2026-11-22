import LakeportWeb.Wire2.Request2
import LakeportWeb.Wire2.ValueLaws
open Lakeport.Web Lakeport.Web.ElementWire ViewApi
private def check (p : Bool) (msg : String) : IO Unit := unless p do throw (IO.userError msg)
private def emit (name : String) (rows : List Wire.Raw.Record) : IO Unit := do
  match Wire.Raw.encode ⟨3,rows⟩ with
  | .error e => throw (IO.userError s!"{name}: {repr e}")
  | .ok bytes =>
    check (match Wire.Raw.decode bytes with | .ok f => f == ⟨3,rows⟩ | .error _ => false) "Raw inverse"
    IO.println ("{\"name\":\"" ++ name ++ "\",\"bytes\":[" ++ String.intercalate "," (bytes.map (fun b => toString b.toNat)) ++ "]}")
def main : IO Unit := do
  let nested := NativeValue.object (.cons "dup" (.integer (-9007199254740993123456789))
    (.cons "dup" (.array (.cons (.string "nul\x00λ") (.cons .null .nil))) .nil))
  let base : ElementProps Unit Unit := { label := "label", enabled := false, bindings := .ofList [⟨.click,()⟩,⟨.pointerDown,()⟩,⟨.change,()⟩,⟨.submit,()⟩,⟨.close,()⟩], router := some ⟨"/a?q=λ#b",true,some "Page λ"⟩, flip := some ⟨"flip",321,.easeInOut⟩, presentation := ⟨"exact class",[("--a","1"),("--a","2")],[("x",""),("x","nul\x00λ")]⟩, draggable := some ⟨4294967295⟩, dropZone := some ⟨0⟩, a11y := { id := some "node-1", role := some .dialog, tabIndex := some (-1), ariaLabel := some "Dialog", ariaExpanded := some true, ariaChecked := some .mixed, ariaLive := some .polite, ariaModal := some true, ariaCurrent := some .page, focusCommand := some (.focus "node-1") } }
  let containers : List ContainerTag := [.div,.span,.header,.«section»,.main,.aside,.footer,.nav,.h1,.h2,.h3,.p,.article,.ul,.ol,.li,.table,.thead,.tbody,.tfoot,.tr,.th,.td,.h4,.h5,.h6,.code,.pre,.fieldset,.legend]
  let texts : List TextTag := [.span,.h1,.h2,.h3,.p,.h4,.h5,.h6,.code,.pre]
  let contents := containers.map ElementContent.container ++ texts.map (fun t => .text t "atomicλ") ++
    [.button,.input { value := "value", field := (), error := some "", placeholder := "placeholder", mode := .singleLine },
      .input { value := "multiline\n", field := (), error := none, placeholder := "", mode := .multiline },
      .input { value := "42", field := (), error := none, placeholder := "num", mode := .singleLine, inputType := .number, min := some "0", max := some "100", step := some "1", required := true, readOnly := false, autoComplete := some "off", name := some "qty", form := some "f1" },
      .input { value := "on", field := (), error := none, placeholder := "", mode := .singleLine, inputType := .checkbox, checked := true, indeterminate := true, name := some "agree" },
      .image ⟨"src","alt",.cover,some "100%",some "auto",.lazy,.async⟩,
      .svg ⟨.path,[(.d,"M0 0"),(.d,"M1 1")]⟩,
      .nativeView ⟨"native",[("nested",nested),("nested",.null)]⟩,
      .link ⟨"/docs", .blank, some "noopener noreferrer"⟩,
      .select ⟨"opt-a", some "country", false, true, some "f1", none⟩,
      .option ⟨"opt-a", true, false⟩,
      .optgroup ⟨"Group A", false⟩,
      .label ⟨some "email-input"⟩,
      .form ⟨false, some true⟩,
      .dialog ⟨true, true⟩,
      .hr]
  for (content,index) in contents.zipIdx do
    let p := { base with content := content }
    check (Structural.parseProps (props p) == some p) "complete props inverse"
    let ops := [Wire2.Reply2.Structural.Op.createElement 7 p,.setElement 7 p .preserve]
    for (op,j) in ops.zipIdx do
      let row := Wire2.Reply2.Structural.opRecord op
      check (Wire2.Reply2.Structural.parseOp row == some op) "op inverse"
      emit s!"content-{index}-op-{j}" [row]
  let p := { base with content := .input { value := "committed", field := (), error := none, placeholder := "ph", mode := .multiline } }
  let op := Wire2.Reply2.Structural.Op.setElement 7 p (.write "committed")
  check (Wire2.Reply2.Structural.parseOp (Wire2.Reply2.Structural.opRecord op) == some op) "write policy inverse"
  emit "setElement-write" [Wire2.Reply2.Structural.opRecord op]
  let values := List.replicate 1000 ("dup",nested)
  let wide := { base with content := .nativeView ⟨"wide",values⟩ }
  check (Structural.parseProps (props wide) == some wide) "wide native inverse"
  emit "wide-native-1000" [Wire2.Reply2.Structural.opRecord (.createElement 8 wide)]
  check (Structural.parseProps (.ctor 1 0 .unit) == none) "retired content accepted"

  let huge := { base with draggable := some ⟨2^100⟩ }
  check (Structural.parseProps (props huge) == some huge) "semantic ID domain restricted"
  check (Structural.getContent (.ctor 1 0 .unit) == none) "old content accepted"
  check (Structural.getContent (.ctor 3 0 (.nat 30)) == none) "unknown container tag"
  check (Structural.getContent (.ctor 3 6 (.pair (.nat 10) (.string "x"))) == none) "unknown text tag"
  check (Structural.getContent (.ctor 3 15 .unit) == none) "unknown content tag"
  check (Structural.getA11yProps (.some (Structural.putA11yPropsRaw {})) == none) "noncanonical empty a11y accepted"
  check (Structural.getValueWrite (.ctor 5 1 .unit) == none) "bad write shape"
  let noncanonical := Lakeport.Signals.Term.ctor 1 2 (.pair (.ctor 1 0 .unit) (.ctor 1 0 .unit))
  check (Sequence.parseSeq Structural.putNat Structural.getNat noncanonical == none) "alternate sequence accepted"
  let pointer : PointerData := ⟨1,-2,3,1,5,⟨false,true,false,false⟩⟩
  let key : KeyData := ⟨"λ","KeyL",false,⟨false,false,false,false⟩⟩
  let gesture : GestureData := ⟨1,2,3,4,100⟩
  let events : List ElementEvent := [⟨.click,()⟩,
    ⟨.pointerDown,pointer⟩,⟨.pointerMove,pointer⟩,⟨.pointerUp,pointer⟩,⟨.pointerCancel,pointer⟩,
    ⟨.keyDown,key⟩,⟨.keyUp,key⟩,⟨.focus,()⟩,⟨.blur,()⟩,⟨.scroll,⟨1,2,-3,4⟩⟩,
    ⟨.touchStart,[pointer]⟩,⟨.touchMove,[pointer]⟩,⟨.touchEnd,[pointer]⟩,⟨.touchCancel,[]⟩,
    ⟨.pan,gesture⟩,⟨.pinch,gesture⟩,⟨.swipe,gesture⟩,
    ⟨.change,"new-value"⟩,⟨.submit,()⟩,⟨.close,()⟩]
  for (event,i) in events.zipIdx do
    let request ← match Wire2.Request2.check ⟨⟨1,2,3⟩,4,.elementCapture 5 6 event⟩ with
      | .ok request => pure request
      | .error e => throw (IO.userError s!"event admission: {repr e}")
    match Wire2.Request2.Structural.record request.fields with
    | .error e => throw (IO.userError s!"event: {repr e}")
    | .ok row => emit s!"event-{i}" [row]
