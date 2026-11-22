module
import Lean
public section

open Lean Elab Command

-- This comment shifts the full-file Syntax reference retained in Expr metadata.
run_elab do
  let ref ← getRef
  let metadata := KVMap.empty.insert `lakeport.source (DataValue.ofSyntax ref)
  addDecl <| .axiomDecl {
    name := `Lakeport.Context.SyntaxCanary.witness
    levelParams := []
    type := .mdata metadata (.const `True [])
    isUnsafe := false }
