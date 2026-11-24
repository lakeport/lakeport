import LakeportCli.WasmSplit

open LakeportCli

#print axioms WasmSplit.admitSplitOutcome_required_failure
#print axioms WasmSplit.admitSplitOutcome_required_success
#print axioms WasmSplit.admitSplitOutcome_auto

def main (args : List String) : IO UInt32 := do
  let [dir, requested, expected] := args
    | throw <| IO.userError "expected DIR required|automatic|disabled EXPECTED_STATUS"
  let root := System.FilePath.mk dir
  let request : Option Bool := match requested with
    | "required" => some true
    | "automatic" => none
    | "disabled" => some false
    | _ => none
  if !(#["required", "automatic", "disabled"].contains requested) then
    throw <| IO.userError "unknown request mode"
  let result ← WasmSplit.emitHydrationManifest root "split-admission-fixture" "spa" false
    #["App.Main", "App.Settings"] (({} : Std.HashMap String (Array String)).insert "App.Main" #["App.Settings"])
    #[{ route := "/", htmlFile := "index.html", staticOnly := false, strategy := "eager" }]
    none { splitOverride := request, deferredModules := #["App.Settings"], verifyWithNode := true }
  match result with
  | .error message =>
    if expected == "split-active" || expected == "eager-core" then
      throw <| IO.userError s!"productive fixture refused: {message}"
    if (message.splitOn expected).length <= 1 then
      throw <| IO.userError s!"unexpected refusal: {message}"
    if ← (root / "hydration-manifest.json").pathExists then
      throw <| IO.userError "failed fresh attempt emitted a manifest"
    IO.println s!"PASS required-split refusal: {expected}"
  | .ok (_, manifest) =>
    let mode := (manifest.getObjValAs? String "splitting_mode").toOption.getD ""
    let wanted := if expected == "split-active" then "wasm-split-deferred" else expected
    if mode != wanted then throw <| IO.userError s!"manifest mode {mode} != {wanted}"
    if requested == "required" && mode != "wasm-split-deferred" then
      throw <| IO.userError "required splitting silently admitted eager output"
    IO.println s!"PASS split manifest: {mode}"
  return 0
