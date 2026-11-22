import LakeportWeb.Wire2.ReplyDecode
namespace CurrentElementWitnesses
open Lakeport Lakeport.Web Lakeport.Web.Wire2
-- Exact independently authored Python structural/layout bytes, not Lean encoder output.
#eval (do
  let op : Reply2.Structural.Op := .createElement 3 { content := .container .div }
  let passed := decide (Wire.Raw.encodeRecord (Reply2.Structural.opRecord op) = [26, 38, 0, 0, 1, 0, 0, 0, 3, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 87, 0, 0, 0, 16, 1, 0, 0, 0, 4, 0, 0, 0, 0, 8, 16, 1, 0, 0, 0, 3, 0, 0, 0, 0, 3, 0, 0, 0, 0, 8, 6, 0, 0, 0, 0, 8, 2, 8, 16, 1, 0, 0, 0, 1, 0, 0, 0, 0, 0, 8, 13, 8, 13, 8, 8, 6, 0, 0, 0, 0, 8, 16, 1, 0, 0, 0, 1, 0, 0, 0, 0, 0, 8, 16, 1, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 8, 13, 8, 13, 0]) && decide (Reply2.Structural.parseOp (Reply2.Structural.opRecord op) = some op)
  IO.println s!"independent-div-bytes {passed}"
  unless passed do throw (IO.userError "independent-div-bytes failed") : IO Unit)
#eval (do
  let op : Reply2.Structural.Op := .createElement 3 { content := .button, label := "Increment", bindings := .ofList [⟨.click, ()⟩] }
  let passed := decide (Wire.Raw.encodeRecord (Reply2.Structural.opRecord op) = [26, 38, 0, 0, 1, 0, 0, 0, 3, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 102, 0, 0, 0, 16, 1, 0, 0, 0, 4, 0, 0, 0, 0, 8, 16, 1, 0, 0, 0, 3, 1, 0, 0, 0, 1, 0, 8, 6, 9, 0, 0, 0, 73, 110, 99, 114, 101, 109, 101, 110, 116, 8, 2, 8, 16, 1, 0, 0, 0, 1, 1, 0, 0, 0, 1, 8, 3, 0, 0, 0, 0, 8, 0, 0, 8, 13, 8, 13, 8, 8, 6, 0, 0, 0, 0, 8, 16, 1, 0, 0, 0, 1, 0, 0, 0, 0, 0, 8, 16, 1, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 8, 13, 8, 13, 0]) && decide (Reply2.Structural.parseOp (Reply2.Structural.opRecord op) = some op)
  IO.println s!"independent-button-bytes {passed}"
  unless passed do throw (IO.userError "independent-button-bytes failed") : IO Unit)
#eval (do
  let op : Reply2.Structural.Op := .createElement 3 { content := .input {value := "", field := (), error := some "Required"}, label := "Name" }
  let passed := decide (Wire.Raw.encodeRecord (Reply2.Structural.opRecord op) = [26, 38, 0, 0, 1, 0, 0, 0, 3, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 123, 0, 0, 0, 16, 1, 0, 0, 0, 4, 0, 0, 0, 0, 8, 16, 1, 0, 0, 0, 3, 1, 0, 0, 0, 2, 8, 6, 0, 0, 0, 0, 8, 0, 8, 14, 6, 8, 0, 0, 0, 82, 101, 113, 117, 105, 114, 101, 100, 8, 6, 0, 0, 0, 0, 8, 3, 0, 0, 0, 0, 0, 8, 6, 4, 0, 0, 0, 78, 97, 109, 101, 8, 2, 8, 16, 1, 0, 0, 0, 1, 0, 0, 0, 0, 0, 8, 13, 8, 13, 8, 8, 6, 0, 0, 0, 0, 8, 16, 1, 0, 0, 0, 1, 0, 0, 0, 0, 0, 8, 16, 1, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 8, 13, 8, 13, 0]) && decide (Reply2.Structural.parseOp (Reply2.Structural.opRecord op) = some op)
  IO.println s!"independent-input-bytes {passed}"
  unless passed do throw (IO.userError "independent-input-bytes failed") : IO Unit)
-- Ordered typed controls retain ordinary text children and explicit value-write policy.
#eval (do
  let ops : List Reply2.Structural.Op := [.createElement 3 {content := .button, label := "Go", bindings := .ofList [⟨.click, ()⟩]},
    .createText 4 "Go",
    .place 4 (some 3) 0,
    .setElement 3 {content := .button, label := "Wait", enabled := false, bindings := .ofList [⟨.click, ()⟩]} .preserve,
    .setText 4 "Wait",
    .setElement 5 {content := .input {value := "x", field := (), error := none}, label := "Input"} (.write "x"),
    .remove 4]
  let passed := decide (ops.flatMap (fun op => Wire.Raw.encodeRecord (Reply2.Structural.opRecord op)) = [26, 38, 0, 0, 1, 0, 0, 0, 3, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 95, 0, 0, 0, 16, 1, 0, 0, 0, 4, 0, 0, 0, 0, 8, 16, 1, 0, 0, 0, 3, 1, 0, 0, 0, 1, 0, 8, 6, 2, 0, 0, 0, 71, 111, 8, 2, 8, 16, 1, 0, 0, 0, 1, 1, 0, 0, 0, 1, 8, 3, 0, 0, 0, 0, 8, 0, 0, 8, 13, 8, 13, 8, 8, 6, 0, 0, 0, 0, 8, 16, 1, 0, 0, 0, 1, 0, 0, 0, 0, 0, 8, 16, 1, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 8, 13, 8, 13, 0, 16, 38, 0, 0, 1, 0, 0, 0, 4, 0, 0, 0, 1, 0, 0, 0, 2, 0, 0, 0, 71, 111, 0, 0, 0, 0, 21, 38, 0, 0, 4, 0, 0, 0, 4, 0, 0, 0, 1, 0, 0, 0, 3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 27, 38, 0, 0, 1, 0, 0, 0, 3, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 109, 0, 0, 0, 8, 16, 1, 0, 0, 0, 4, 0, 0, 0, 0, 8, 16, 1, 0, 0, 0, 3, 1, 0, 0, 0, 1, 0, 8, 6, 4, 0, 0, 0, 87, 97, 105, 116, 8, 1, 8, 16, 1, 0, 0, 0, 1, 1, 0, 0, 0, 1, 8, 3, 0, 0, 0, 0, 8, 0, 0, 8, 13, 8, 13, 8, 8, 6, 0, 0, 0, 0, 8, 16, 1, 0, 0, 0, 1, 0, 0, 0, 0, 0, 8, 16, 1, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 8, 13, 8, 13, 0, 16, 1, 0, 0, 0, 5, 0, 0, 0, 0, 0, 22, 38, 0, 0, 1, 0, 0, 0, 4, 0, 0, 0, 1, 0, 0, 0, 4, 0, 0, 0, 87, 97, 105, 116, 0, 0, 0, 0, 27, 38, 0, 0, 1, 0, 0, 0, 5, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 130, 0, 0, 0, 8, 16, 1, 0, 0, 0, 4, 0, 0, 0, 0, 8, 16, 1, 0, 0, 0, 3, 1, 0, 0, 0, 2, 8, 6, 1, 0, 0, 0, 120, 8, 0, 8, 13, 8, 6, 0, 0, 0, 0, 8, 3, 0, 0, 0, 0, 0, 8, 6, 5, 0, 0, 0, 73, 110, 112, 117, 116, 8, 2, 8, 16, 1, 0, 0, 0, 1, 0, 0, 0, 0, 0, 8, 13, 8, 13, 8, 8, 6, 0, 0, 0, 0, 8, 16, 1, 0, 0, 0, 1, 0, 0, 0, 0, 0, 8, 16, 1, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 8, 13, 8, 13, 0, 16, 1, 0, 0, 0, 5, 1, 0, 0, 0, 1, 6, 1, 0, 0, 0, 120, 20, 38, 0, 0, 1, 0, 0, 0, 4, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]) && ops.all (fun op => decide (Reply2.Structural.parseOp (Reply2.Structural.opRecord op) = some op))
  IO.println s!"typed-control-sequence {passed}"
  unless passed do throw (IO.userError "typed-control-sequence failed") : IO Unit)
end CurrentElementWitnesses
