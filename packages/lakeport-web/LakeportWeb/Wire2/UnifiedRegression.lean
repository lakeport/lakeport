import LakeportWeb.Wire2.ReplyFrameLaws
namespace Lakeport.Web.Wire2.UnifiedRegression
open Reply2.Structural

def fullProps : ViewApi.ElementProps Unit Unit :=
  { content := .input { value := "猫\x00✓", field := (), error := some "invalid", placeholder := "type", mode := .multiline },
    label := "editor", enabled := false, bindings := .ofList [⟨.focus, ()⟩, ⟨.blur, ()⟩] }
def operations : List Op :=
  [.createText 0 "猫\x00✓", .createElement 1 fullProps,
   .setElement 1 fullProps .preserve, .setElement 1 fullProps (.write "new"),
   .place 1 (some 0) 2, .setText 0 "new", .remove 1]

#eval do
  for op in operations do
    unless parseOp (opRecord op) == some op do
      throw (IO.userError "uniform operation roundtrip failed")
  for tag in ([0x2611,0x2612,0x2613,0x2617,0x2618,0x2619] : List UInt32) do
    for record in ([⟨tag,[],[],none⟩, ⟨tag,[1,1,1],["label","error","value"],none⟩,
        ⟨tag,[1],[],some (ElementWire.props fullProps)⟩] : List Wire.Raw.Record) do
      unless (parseOp record).isNone do
        throw (IO.userError "retired control operation admitted")
  let message : Message := ⟨⟨.noCommit .denied, ⟨1,1,1⟩, 1,0,0,.idle,0,none,none,false,.acceptExternal⟩, operations, [], none, none⟩
  match encode message with
  | .error _ => throw (IO.userError "full typed element frame refused")
  | .ok bytes => match decode bytes with
    | .error _ => throw (IO.userError "full typed element frame did not decode")
    | .ok decoded => unless decoded == message do
        throw (IO.userError "full typed element frame changed semantic props")
  IO.println "uniform typed props/policy/Unicode/NUL operations and retired tags passed"
end Lakeport.Web.Wire2.UnifiedRegression
