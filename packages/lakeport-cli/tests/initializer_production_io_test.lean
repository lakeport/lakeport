import LakeportCli.NativeOpt

open LakeportCli
open InitSemanticSpec

private def require (ok : Bool) (why : String) : IO Unit :=
  unless ok do throw <| IO.userError why

/-- Exercise the production drivers, not fabricated receipts or a second planner. -/
def main (args : List String) : IO Unit := do
  require (args.length == 4) "requires case directory, target, phase and expected decision"
  require ((← IO.getEnv "LAKEPORT_NO_INIT_TREESHAKE") != some "1") "optimization was manually disabled"
  let root := System.FilePath.mk args[0]!
  let target := args[1]!
  let phase := args[2]!
  let expected := args[3]!
  let app := root / "driver.o"
  let archives : Array WasmCache.TaggedArchiveInput := #[{
    linkPos := 1, tag := "closure", path := root / "libFactory.a", mode := .singlePass
  }]
  let result ← if target == "native" then
    NativeOpt.buildNativeInitTreeshakeWith "linux-debug" "/usr/bin/nm" "/usr/bin/cc"
      #["-O2", "-fPIC", "-I", (Toolchain.leanTcDir / "include").toString]
      #[app] archives (root / ("work-" ++ phase)) (root / "tmp")
      (some (root / "runtime-cache"))
  else if target == "wasm" then do
    match ← WasmCache.buildWasmInitTreeshakeWith (root / "wasm-cache") "debug" #[app] false false
        Toolchain.llvmNmBin Toolchain.emccBin (some archives) with
    | .ok (some outcome) => pure (.ok outcome)
    | .ok none => pure (.error "production driver returned no outcome")
    | .error e => pure (.error e)
  else throw <| IO.userError "unknown producer"
  let record ← match result with
    | .error e =>
      require (expected == "error") e
      pure <| Lean.Json.mkObj [("error", .str e), ("expected", .str expected)]
    | .ok outcome =>
      match outcome.decision with
      | .admittedPruned plan =>
        require (expected == "admitted") s!"unexpected pruning: {expected}"
        require (!plan.stubs.isEmpty) "admitted empty stub list"
        require ((outcome.json.getObjValAs? Bool "stub_compiler_executed").toOption == some true)
          "fresh compiler execution not recorded"
        let some object := outcome.stubObj | throw <| IO.userError "admission without object"
        require (outcome.inputPins.length >= 3) "admission omitted executable input pins"
        WasmCache.verifyInputPins outcome.inputPins
        if phase == "pin-tamper" then
          let saved ← IO.FS.readBinFile app
          IO.FS.writeBinFile app (saved.push 0)
          let refused ← try
            WasmCache.verifyInputPins outcome.inputPins
            pure false
          catch _ => pure true
          IO.FS.writeBinFile app saved
          require refused "changed application input retained admission"
          WasmCache.verifyInputPins outcome.inputPins
        let copy := root / ("output-" ++ phase ++ ".o")
        Toolchain.copyFileVerified object copy
        IO.FS.writeFile (root / ("plan-" ++ phase ++ ".c")) plan.cSource
        pure <| Lean.Json.mkObj [
          ("report", outcome.json), ("output", .str copy.toString),
          ("output_sha256", .str (← Ffi.sha256File copy.toString)),
          ("expected", .str expected)]
      | .fallbackReference _ =>
        require (expected == "reference") s!"unexpected reference: {outcome.json.compress}"
        require outcome.stubObj.isNone "reference decision returned executable stub"
        pure <| Lean.Json.mkObj [("report", outcome.json), ("expected", .str expected)]
      | .rejected e => throw <| IO.userError s!"unexpected rejection: {e.detail}"
  IO.FS.writeFile (root / ("outcome-" ++ phase ++ ".json")) record.compress
  IO.println record.compress
