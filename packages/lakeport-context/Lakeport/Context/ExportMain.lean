import Lakeport.Context.Export

open Lean Lakeport.Context

unsafe def main (args : List String) : IO Unit := do
  match args with
  | ["--request", requestPath, "--out", outPath] =>
    Export.run requestPath outPath
  | _ => throw <| IO.userError "usage: export --request FILE --out DIRECTORY"
