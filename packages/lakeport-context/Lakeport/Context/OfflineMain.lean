import Lakeport.Context.Bundle

namespace Lakeport.Context.OfflineMain
open Lean

private def usage : IO α :=
  throw <| IO.userError "usage: query --bundle B --request Q | verify --bundle B --expect E"

private def paths (args : List String) (last : String) : IO (System.FilePath × System.FilePath) := do
  match args with
  | ["--bundle", b, k, p] =>
    if k != last then usage
    pure (⟨b⟩, ⟨p⟩)
  | _ => usage

unsafe def main (args : List String) : IO Unit := do
  let out ← match args with
    | "query" :: rest => do
      let (b,q) ← paths rest "--request"
      Bundle.query b q
    | "verify" :: rest => do
      let (b,e) ← paths rest "--expect"
      Bundle.verify b e
    | _ => usage
  match Canon.encode out with
  | .ok s => IO.println s
  | .error e => throw <| IO.userError e

end Lakeport.Context.OfflineMain

unsafe def main (args : List String) : IO Unit := Lakeport.Context.OfflineMain.main args
