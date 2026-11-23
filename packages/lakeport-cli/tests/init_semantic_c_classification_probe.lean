import Lean.Data.Json
import LakeportCli.InitCParser

open Lean LakeportCli.InitSemanticSpec LakeportCli.InitCParser

def main (args : List String) : IO Unit := do
  for path in args do
    let source ← IO.FS.readFile path
    -- Classification only; source/object cryptographic digests are observed by the driver.
    let unit := parseGeneratedCUnit (fun _ => String.ofList (List.replicate 64 '0')) source path
    let rows := unit.inits.map fun init => Json.mkObj [
      ("symbol", .str init.sym),
      ("effect", .str (reprStr init.localEffect))]
    IO.println (Json.compress (Json.mkObj [
      ("path", .str path),
      ("parser_version", .str unit.parserVersion),
      ("forbidden", .bool unit.hasForbiddenCtorOrAsm),
      ("reason", .str unit.forbiddenReason),
      ("source_digest_is_fixture", .bool true),
      ("initializers", .arr rows.toArray)]))
