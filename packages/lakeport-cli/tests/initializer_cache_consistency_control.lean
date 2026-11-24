import LakeportCli.NativeOpt

open LakeportCli InitSemanticSpec

private def stringField (j : Lean.Json) (name : String) : IO String :=
  IO.ofExcept (j.getObjValAs? String name)

private def stringList (j : Lean.Json) (name : String) : IO (List String) := do
  let values ← IO.ofExcept (j.getObjValAs? (Array Lean.Json) name)
  values.toList.mapM fun value => IO.ofExcept value.getStr?

private def pairs (j : Lean.Json) (name : String) : IO (List (String × String)) := do
  let values ← IO.ofExcept (j.getObjValAs? (Array Lean.Json) name)
  values.toList.mapM fun value => do
    match value with
    | .arr #[.str path, .str sha] => pure (path, sha)
    | _ => throw <| IO.userError "invalid control pair"

/-- These controls deliberately forge internally consistent cache data. They prove
consistency checks alone are insufficient; they never grant execution authority. -/
def main (args : List String) : IO Unit := do
  unless args.length == 4 do throw <| IO.userError "requires kind, cache/input path, metadata/archive path, target"
  let target := args[3]!
  if args[0]! == "stub" then
    let j ← Toolchain.loadJson (System.FilePath.mk args[2]!)
    let keyInput : WasmCache.StubCacheKeyInputV3 := {
      plannerVersion := ← stringField j "planner_version"
      parserVersion := ← stringField j "parser_version"
      descManifestSha256 := ← stringField j "desc_manifest_sha256"
      targetTag := ← stringField j "target_tag"
      targetTriple := ← stringField j "target_triple"
      cSourceSha256 := ← stringField j "c_source_sha256"
      compilerToolFiles := ← pairs j "compiler_tool_files"
      cflags := ← stringList j "cflags"
      prefixMapRecipe := ← stringField j "prefix_map_recipe"
      cleanHomeId := ← stringField j "clean_home_id"
      cleanEnvKeyDigest := ← stringField j "clean_env_key_digest"
    }
    let key ← stringField j "stub_key"
    unless WasmCache.computeStubCacheKeyV3 Ffi.sha256Str keyInput == key do
      throw <| IO.userError "forged control changed cache identity"
    let format := if target == "native" then WasmCache.ExpectedObjTarget.elfRel (some 2) (some 62) else .wasm32
    let candidate ← WasmCache.tryVerifiedStubHitV3 (System.FilePath.mk args[1]!) keyInput key format
    unless candidate.isSome do throw <| IO.userError "control did not pass consistency validation"
    IO.println "CONSISTENT_STUB_IS_NOT_OBSERVATION"
  else if args[0]! == "graph" then
    let text ← IO.FS.readFile (System.FilePath.mk args[1]!)
    let fields := ((text.splitOn "\n")[1]!).splitOn "\t"
    unless fields.length == 6 do throw <| IO.userError "bad control META"
    let tool := if target == "native" then System.FilePath.mk "/usr/bin/nm" else Toolchain.llvmNmBin
    let real ← IO.FS.realPath tool
    let expected : WasmCache.SymGraphExpectedMetaV4 := {
      key := fields[1]!
      nmRealPath := real.toString
      nmSha256 := ← Ffi.sha256File real.toString
      cleanHomeId := defaultCleanHomeId
      cleanEnvKeyDigest := fields[4]!
      archives := [{ linkPos := 1, tag := "closure", archiveSha256 := ← Ffi.sha256File args[2]!, mode := .singlePass }]
    }
    unless (WasmCache.validateSymGraphV4Pure Ffi.sha256Str expected text).isOk do
      throw <| IO.userError "graph control did not pass consistency validation"
    IO.println "CONSISTENT_GRAPH_IS_NOT_OBSERVATION"
  else throw <| IO.userError "unknown control"
