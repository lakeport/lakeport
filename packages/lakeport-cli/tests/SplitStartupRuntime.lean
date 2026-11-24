import LakeportCli.WasmSplit

open LakeportCli

#print axioms WasmSplit.makeSplitStartupDescriptor_rejects_bad_digest

private def require (ok : Bool) (message : String) : IO Unit :=
  unless ok do throw <| IO.userError message

/-- Execute the production descriptor decoder and final-byte guard. A guarded
    caller supplies a private fixture copy when testing physical mutations. -/
def main (args : List String) : IO Unit := do
  let [contractFile, webDir, manifestSha, expected] := args
    | throw <| IO.userError "expected CONTRACT WEB_DIR MANIFEST_SHA ok|ERROR_SUBSTRING"
  let contract ← IO.FS.readFile (System.FilePath.mk contractFile)
  let descriptor ← match WasmSplit.makeSplitStartupDescriptor contract manifestSha with
    | .ok value => pure value
    | .error err => throw <| IO.userError err
  require ((descriptor.getObjValAs? Bool "progressive").toOption == some false) "progressive mode was not refused"
  require ((descriptor.getObjValAs? (Array String) "initializationChunks").toOption == some #["core", "deferred"])
    "incomplete initialization closure"
  require ((descriptor.getObjValAs? String "url").toOption == some s!"/hydration-manifest-{manifestSha}.json")
    "manifest address mismatch"
  for invalid in #["", "0", String.ofList (List.replicate 64 'A'), String.ofList (List.replicate 64 'g')] do
    require ((WasmSplit.makeSplitStartupDescriptor contract invalid).toOption.isNone) "bad digest admitted"
  for invalid in #[contract.replace "\"progressive\":false" "\"progressive\":true",
      contract.replace "\"core\",\"deferred\"" "\"core\"", "export default Object.freeze({});"] do
    require ((WasmSplit.makeSplitStartupDescriptor invalid manifestSha).toOption.isNone) "unsupported contract admitted"
  match ← WasmSplit.verifySplitStartupArtifacts (System.FilePath.mk webDir) manifestSha with
  | .ok () => require (expected == "ok") s!"unexpected final-byte admission: {expected}"
  | .error err =>
    require (expected != "ok" && (err.splitOn expected).length > 1) s!"unexpected final-byte refusal: {err}"
  IO.println s!"PASS executed split descriptor and final bytes: {expected}"
