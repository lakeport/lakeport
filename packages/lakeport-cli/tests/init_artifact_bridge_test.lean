import LakeportCli.InitArtifactBridge

open LakeportCli InitArtifactBridge

private def check (b : Bool) (msg : String) : IO Unit :=
  unless b do throw <| IO.userError msg

private def field (j : Lean.Json) (key : String) : IO System.FilePath := do
  match j.getObjValAs? String key with
  | .ok s => pure (System.FilePath.mk s)
  | .error e => throw <| IO.userError e

def main (args : List String) : IO Unit := do
  check (args.length == 7) "requires config, cache, work, producer, C, object and expected result"
  check ((parseDependencies "lakeport-bridge.o: /a\\ b.c /h\\#x.h /cash$$.h\n").toOption ==
    some ["/a b.c", "/h#x.h", "/cash$.h"]) "Make escaping"
  check ((parseDependencies "other.o: /a.h").toOption.isNone) "foreign dependency target admitted"
  check ((parseDependencies "lakeport-bridge.o: /a$(X).h").toOption.isNone) "Make variable admitted"
  check ((parseDependencies "lakeport-bridge.o: /a.h\\").toOption.isNone) "truncated escape admitted"
  let cfg ← Toolchain.loadJson (System.FilePath.mk args[0]!)
  let a : Authority := {
    leanToolchain := ← field cfg "leanTcDir"
    emsdk := ← field cfg "emsdkDir"
    webRuntime := ← field cfg "webrtDir"
    emCache := System.FilePath.mk args[1]!
    nativeCompiler := "/usr/bin/cc"
    work := System.FilePath.mk args[2]!
  }
  let producer ← match args[3]! with
    | "native" => pure Producer.linuxAmd64
    | "wasm" => pure Producer.wasmO3
    | _ => throw <| IO.userError "unknown test producer"
  let source := System.FilePath.mk args[4]!
  let filename := source.fileName.getD ""
  let unitName := (filename.dropEnd 2).toString
  let cBytes ← IO.FS.readBinFile source
  let member ← IO.FS.readBinFile (System.FilePath.mk args[5]!)
  let outcome ← try
    let observed ← observe a producer unitName cBytes member
    check (observed.recipe.cSha256 == Ffi.sha256Bytes cBytes) "source digest mismatch"
    check (observed.recipe.objSha256 == Ffi.sha256Bytes member) "object digest mismatch"
    check (!observed.parsed.inits.isEmpty) "no classified initializer"
    if args[6]! == "effectful" then
      check (observed.parsed.inits.any fun d => match d.localEffect with
        | .effectfulOrUnknown _ => true
        | _ => false) "effectful initializer was classified inert"
      pure "effectful"
    else pure "matched"
  catch e => pure e.toString
  if args[6]! == "matched" || args[6]! == "effectful" then
    check (outcome == args[6]!) outcome
  else
    check ((outcome.splitOn args[6]!).length > 1) s!"wrong refusal: {outcome}"
  IO.println (Lean.Json.mkObj [
    ("producer", .str args[3]!), ("source", .str source.toString),
    ("outcome", .str outcome), ("expected", .str args[6]!)
  ]).compress
