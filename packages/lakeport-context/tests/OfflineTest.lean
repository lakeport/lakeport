import Lakeport.Context.Bundle

open Lean Lakeport.Context

def main : IO Unit := do
  let limits : Graph.Limits := ⟨10, 10, 10, 100000, 100000, 10000⟩
  let .ok closure := Graph.traverse #[] #[] .meaning limits |
    throw <| IO.userError "empty closure traversal failed"
  let .ok "complete" := (closure.getObjVal? "status").bind Json.getStr? |
    throw <| IO.userError "empty closure should be complete"
  let .ok "lakeport.context.dimension.v1" :=
    (closure.getObjVal? "schema").bind Json.getStr? |
    throw <| IO.userError "dimension schema mismatch"
  IO.println "OfflineTest: passed"
