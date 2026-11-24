import LakeportCli.NativeOpt

open LakeportCli InitSemanticSpec

private def require (ok : Bool) (message : String) : IO Unit :=
  unless ok do throw <| IO.userError message

private def runDriver (root : System.FilePath) (target : String)
    (archives : Array WasmCache.TaggedArchiveInput) (nm : System.FilePath) :
    IO (Except String WasmCache.TreeshakeOutcome) := do
  if target == "native" then
    NativeOpt.buildNativeInitTreeshakeWith "linux-debug" nm "/usr/bin/cc"
      #["-O2", "-fPIC", "-I", (Toolchain.leanTcDir / "include").toString]
      #[root / "driver.o"] archives (root / "work") (root / "tmp")
      (some (root / "runtime-cache"))
  else
    match ← WasmCache.buildWasmInitTreeshakeWith (root / "wasm-cache") "debug"
        #[root / "driver.o"] false false nm Toolchain.emccBin (some archives) with
    | .ok (some result) => pure (.ok result)
    | .ok none => pure (.error "missing production outcome")
    | .error error => pure (.error error)

/-- Run against real fixture archive/object bytes and an executable nm sentinel.
    No-sidecar calls must retain reference code without invoking nm. A present
    invalid bundle must continue into verification and hit that sentinel. -/
def main (args : List String) : IO Unit := do
  require (args.length == 2) "requires fixture root and native/wasm target"
  require ((← IO.getEnv "LAKEPORT_NO_INIT_TREESHAKE") != some "1") "manual disable is forbidden"
  let root := System.FilePath.mk args[0]!
  let target := args[1]!
  require (target == "native" || target == "wasm") "unsupported fixture target"
  let archive := root / "libFactory.a"
  let defaultBundle := System.FilePath.mk (archive.toString ++ ".init-desc.json")
  let overrideBundle := root / "explicit-descriptors.json"
  let sentinel := root / "nm-sentinel"
  let invoked := root / "nm-invoked"
  require (!(← defaultBundle.pathExists) && !(← overrideBundle.pathExists) && !(← invoked.pathExists))
    "fixture must start with no descriptors or sentinel marker"
  for explicit in [false, true] do
    let archives : Array WasmCache.TaggedArchiveInput := #[{
      linkPos := 1, tag := "closure", path := archive, mode := .singlePass
      descBundle := if explicit then some overrideBundle else none
    }]
    require (!(← WasmCache.hasArchiveDescriptorBundle archives)) "absent bundle reported present"
    match ← runDriver root target archives sentinel with
    | .error error => throw <| IO.userError error
    | .ok result =>
      require result.stubObj.isNone "reference preflight returned executable stubs"
      require ((result.json.getObjValAs? String "reason_code").toOption == some "missing_semantic_descriptor")
        "wrong reference reason"
      require ((result.json.getObjValAs? Bool "enabled").toOption == some false) "optimization reported enabled"
      require ((result.json.getObjValAs? Bool "symgraph_cached").toOption == some false) "unobserved graph reported cached"
    require (!(← invoked.pathExists)) "nm executed without any descriptor bundle"
    let bundle := if explicit then overrideBundle else defaultBundle
    IO.FS.writeFile bundle "{\"schema\":\"invalid\"}\n"
    require (← WasmCache.hasArchiveDescriptorBundle archives) "present invalid bundle was skipped"
    let result ← runDriver root target archives sentinel
    require (!result.isOk) "present bundle bypassed the observer sentinel"
    require (← invoked.pathExists) "present bundle did not continue into verification"
    IO.FS.removeFile invoked
    IO.FS.removeFile bundle
  IO.println s!"PASS {target}: default/explicit absence retains reference; present invalid bundles enter verification"
