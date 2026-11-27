import LakeportWeb.Entry2.Projection
open Lakeport.Web ViewApi
private def check (p : Bool) (msg : String) : IO Unit := unless p do throw (IO.userError msg)
def main : IO Unit := do
  let h : Wire2.Reply2.Structural.Header := ⟨.committed,⟨1,2,3⟩,4,5,6,.idle,0,none,none,true,.acceptExternal⟩
  let p : ElementProps Unit Unit := { draggable := some ⟨2^32-1⟩, dropZone := some ⟨2^32-1⟩ }
  let msg : Wire2.Reply2.Structural.Message := ⟨h,[.createElement 7 p,.setElement 7 p .preserve],[],none,none⟩
  check (match Entry2.checkPayload msg with | .ok () => true | _ => false) "max u32 ID rejected"
  for q in [{ p with draggable := some ⟨2^32⟩ },{ p with dropZone := some ⟨2^100⟩ }] do
    for op in [Wire2.Reply2.Structural.Op.createElement 7 q,.setElement 7 q .preserve] do
      check (match Entry2.checkPayload {msg with ops := [op]} with | .error .outOfRange => true | _ => false) "oversize ID admitted"
  let wide := { p with presentation := ⟨"wide",List.replicate 1000 ("--v","λ"),List.replicate 1000 ("x","y")⟩ }
  check (match Entry2.checkPayload {msg with ops := [.createElement 8 wide]} with | .ok () => true | _ => false) "balanced payload refused"
  IO.println "schema3 complete-payload and interaction ID admission tests passed"
