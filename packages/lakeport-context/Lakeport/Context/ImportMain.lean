import Lakeport.Context.Import

open Lean Lakeport.Context

unsafe def main (args : List String) : IO Unit := do
  match args with
  | ["--request", requestPath, "--mode", mode, "--out", outputPath] =>
    let bytes ← IO.FS.readBinFile requestPath
    let request ← match Canon.parseBytes bytes with
      | .ok j => pure j | .error e => throw <| IO.userError e
    let result ← Import.run request mode
    let text ← match Canon.encode result with
      | .ok s => pure s | .error e => throw <| IO.userError e
    IO.FS.writeBinFile outputPath text.toUTF8
  | _ => throw <| IO.userError "usage: import --request FILE --mode restricted|recorded --out FILE"
