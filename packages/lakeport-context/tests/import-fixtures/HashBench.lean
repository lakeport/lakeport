import Lakeport.Context.Canon
open Lakeport.Context

def main (args : List String) : IO Unit := do
  let some path := args[0]? | throw <| IO.userError "path"
  let b ← IO.FS.readBinFile (System.FilePath.mk path)
  let start ← IO.monoMsNow
  let mut h := ""
  for _ in [:4] do
    h := Canon.sha256 b
  let finish ← IO.monoMsNow
  IO.println s!"{b.size * 4} {finish - start} {h}"
