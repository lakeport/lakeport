import Lean
import Lakeport.Context.Record
import Lakeport.Context.Graph

namespace Lakeport.Context.Import
open Lean

private def obj := Json.mkObj
private def jstr (j : Json) (key : String) : Except String String := do
  (← j.getObjVal? key).getStr?
private def jarr (j : Json) (key : String) : Except String (Array Json) := do
  (← j.getObjVal? key).getArr?
private def jobj (j : Json) (key : String) : Except String Json := j.getObjVal? key
private def fromExcept (x : Except String α) : IO α :=
  match x with | .ok a => pure a | .error e => throw <| IO.userError e

private def exactFields (j : Json) (keys : List String) : Except String Unit := do
  let fields ← j.getObj?
  let actual := fields.toList.map (·.1)
  unless actual.length == keys.length && actual.all keys.contains do
    throw "unexpected or missing importer object fields"

private def validHash (s : String) : Bool :=
  s.length == 64 && s.toList.all (fun c =>
    ('0' ≤ c && c ≤ '9') || ('a' ≤ c && c ≤ 'f'))

def names (xs : Array Json) : Except String (Array Name) := xs.mapM Codec.nameFromJson

instance : MonadEnv (ReaderT Environment Id) where
  getEnv := read
  modifyEnv _ := pure ()

private def partPath (parts : Array Json) (kind : String) : Except String (Option System.FilePath) := do
  let mut found : Option System.FilePath := none
  for p in parts do
    if (← jstr p "kind") == kind then
      if found.isSome then throw s!"duplicate artifact part {kind}"
      found := some (System.FilePath.mk (← jstr p "path"))
  return found

private def artifactPaths (a : Json) : Except String (Name × ImportArtifacts) := do
  exactFields a ["module", "moduleSystem", "parts"]
  let n ← Codec.nameFromJson (← jobj a "module")
  let ps ← jarr a "parts"
  for p in ps do
    exactFields p ["kind", "path", "sha256"]
    let kind ← jstr p "kind"
    unless ["olean", "olean.server", "olean.private", "ir.sig", "ir"].contains kind do
      throw "unknown importer artifact kind"
    unless validHash (← jstr p "sha256") do throw "invalid importer artifact SHA-256"
    if (← jstr p "path").isEmpty then throw "empty importer artifact path"
  let some olean ← partPath ps "olean" | throw s!"missing olean for {n}"
  let mut os := #[olean]
  if let some p ← partPath ps "olean.server" then os := os.push p
  if let some p ← partPath ps "olean.private" then
    if os.size != 2 then throw "private part requires server part"
    os := os.push p
  let mut ir := #[]
  if let some p ← partPath ps "ir.sig" then ir := ir.push p
  if let some p ← partPath ps "ir" then
    if ir.isEmpty then throw "ir part requires ir.sig"
    ir := ir.push p
  for p in ps do
    let k ← jstr p "kind"
    if !(["olean", "olean.server", "olean.private", "ir.sig", "ir"].contains k) then
      throw s!"unknown artifact part {k}"
  return (n, ImportArtifacts.ofArrays #[os, ir])

private def rawProviders (env : Environment) : Except String (Std.HashMap Name (Array Name)) := do
  let ns := env.header.moduleNames
  let mut seen : Std.HashMap Name (Array Name) := {}
  for i in [:env.header.moduleData.size] do
    let data := env.header.moduleData[i]!
    let provider := ns[i]!
    if data.constNames.size != data.constants.size then
      throw s!"module constant array length mismatch: {provider}"
    for j in [:data.constants.size] do
      let c := data.constNames[j]!
      if c != data.constants[j]!.name then
        throw s!"module constant key mismatch: {provider}"
      seen := seen.insert c ((seen[c]?.getD #[]).push provider)
  return seen

private def structuralIndex (env : Environment) (providers : Std.HashMap Name (Array Name))
    : Std.HashMap Name (Array Name) × NameSet := Id.run do
  let mut idx : Std.HashMap Name (Array Name) := {}
  let mut mismatch : NameSet := {}
  for data in env.header.moduleData do
    for ci in data.constants do
      if let .recInfo v := ci then
        for n in v.all do
          let ps := providers[n]?.getD #[]
          let rs := providers[ci.name]?.getD #[]
          if ps.isEmpty || rs.isEmpty || ps[0]! != rs[0]! then
            mismatch := mismatch.insert n
          idx := idx.insert n ((idx[n]?.getD #[]).push ci.name)
  return (idx, mismatch)

private def classify (ci : ConstantInfo) : String :=
  match ci with | .axiomInfo _ => "genuine" | _ => "not_axiom"

private def sortedExtra (xs : Array Name) : Array Name :=
  let uniq := xs.foldl (fun s n => s.insert n) ({} : NameSet)
  uniq.toArray.qsort (fun a b =>
    (Canon.encode (Codec.nameToJson a)).toOption.getD "" <
    (Canon.encode (Codec.nameToJson b)).toOption.getD "")

private def externEntry : ExternEntry → Json
  | .adhoc backend => Json.arr #[toJson "adhoc", Codec.nameToJson backend]
  | .inline backend pattern => Json.arr #[toJson "inline", Codec.nameToJson backend, toJson pattern]
  | .standard backend symbol => Json.arr #[toJson "standard", Codec.nameToJson backend, toJson symbol]
  | .opaque => Json.arr #[toJson "opaque"]

def mappedLeanShared : IO Json := do
  let .ok maps ← (IO.FS.readFile "/proc/self/maps").toBaseIO | return Json.null
  for line in maps.splitOn "\n" do
    let fields := (line.splitOn " ").filter (· != "")
    if let some path := fields.getLast? then
      if path.endsWith "/libleanshared.so" then
        let bytes ← IO.FS.readBinFile (System.FilePath.mk path)
        return Json.arr #[obj [("path", toJson path),
          ("sha256", toJson (Canon.sha256 bytes))]]
  return Json.null

/-- Independent, uncached walk matching the declaration relation used by
    `collectAxioms`: constructor and recursor types only, inductive type and
    constructors, and full values for definitions/theorems/opaque constants. -/
private def collectorWalk (env : Environment) (root : Name) : Option (Array Name) := Id.run do
  let mut queue := #[root]
  let mut seen : NameSet := {}
  let mut axioms : NameSet := {}
  let mut missing := false
  let mut i := 0
  while i < queue.size do
    let n := queue[i]!
    i := i+1
    if seen.contains n then continue
    seen := seen.insert n
    let some ci := env.checked.get.find? n | missing := true; continue
    let pushExpr (q : Array Name) (e : Expr) := q ++ e.getUsedConstants
    match ci with
    | .axiomInfo v =>
        axioms := axioms.insert n
        queue := pushExpr queue v.type
    | .defnInfo v => queue := pushExpr (pushExpr queue v.type) v.value
    | .thmInfo v => queue := pushExpr (pushExpr queue v.type) v.value
    | .opaqueInfo v => queue := pushExpr (pushExpr queue v.type) v.value
    | .ctorInfo v => queue := pushExpr queue v.type
    | .recInfo v => queue := pushExpr queue v.type
    | .inductInfo v => queue := pushExpr queue v.type ++ v.ctors.toArray
    | .quotInfo _ => pure ()
  if missing then return none else return some (sortedExtra axioms.toArray)

/-- Trusted-artifact import worker. The caller must stage and verify every part first.
    Runs in one process with exactly one extension mode. -/
unsafe def run (request : Json) (mode : String) : IO Json := do
  if mode != "restricted" && mode != "recorded" then
    throw <| IO.userError "invalid importer mode"
  let keys := (← fromExcept request.getObj?).toList.map (·.1)
  let required := ["schema", "modules", "artifacts", "roots", "dimensions", "limits",
    "backend", "policyId", "expectedEnv", "metadataMode"]
  unless required.all keys.contains && keys.all (fun k => required.contains k ||
      ["edgeKinds", "pinnedBoundaries", "extraRoots"].contains k) do
    throw <| IO.userError "unexpected or missing importer request fields"
  unless (← fromExcept <| jstr request "schema") == "lakeport.context.export.v1" do
    throw <| IO.userError "unsupported importer request schema"
  let backend ← fromExcept <| jstr request "backend"
  unless backend == "c" || backend == "llvm" do
    throw <| IO.userError "backend must be c or llvm"
  let roots ← fromExcept <| names (← fromExcept <| jarr request "modules")
  let manifest ← fromExcept <| jarr request "artifacts"
  let mut arts : NameMap ImportArtifacts := {}
  let mut listed : Array Name := #[]
  for a in manifest do
    let (n, paths) ← fromExcept <| artifactPaths a
    if listed.contains n then throw <| IO.userError s!"duplicate artifact module {n}"
    listed := listed.push n
    arts := arts.insert n paths
  -- Read the exact staged public/private parts before importing. This checks
  -- dependency closure and prevents importModulesCore's path-lookup fallback.
  for a in manifest do
    let n ← fromExcept <| Codec.nameFromJson (← fromExcept <| jobj a "module")
    let some p := arts.find? n | throw <| IO.userError "missing staged artifact"
    let selected := p.oleanParts (inServer := false)
    let parts ← readModuleDataParts selected
    if parts.isEmpty then throw <| IO.userError "empty module data"
    let some firstPart := parts[0]? | throw <| IO.userError "empty module data"
    let first := firstPart.1
    let declaredSystem ← fromExcept <| (← fromExcept <| jobj a "moduleSystem").getBool?
    if first.isModule != declaredSystem then throw <| IO.userError s!"module-system mismatch: {n}"
    if (declaredSystem && selected.size != 3) || (!declaredSystem && selected.size != 1) then
      throw <| IO.userError s!"incomplete or extra olean parts: {n}"
    for part in parts do
      if part.1.isModule != first.isModule then
        throw <| IO.userError s!"module-system part mismatch: {n}"
      for dep in part.1.imports do
        unless listed.contains dep.module do
          throw <| IO.userError s!"unlisted transitive import {dep.module} from {n}"
  let imports := roots.map (fun n => { module := n : Lean.Import })
  if mode == "recorded" then enableInitializersExecution
  let env ← importModules imports {} (loadExts := mode == "recorded")
    (level := .private) (arts := arts)
  unless env.header.moduleNames == listed do
    throw <| IO.userError "effective module order differs from artifact manifest"
  let providers ← fromExcept <| rawProviders env
  let (reverse, structuralMismatch) := structuralIndex env providers
  let mut constants : Std.HashMap Name (Array (ConstantInfo × Bool)) := {}
  for data in env.header.moduleData do
    for ci in data.constants do
      constants := constants.insert ci.name ((constants[ci.name]?.getD #[]).push (ci, data.isModule))
  let mut output : Array Json := #[]
  let mut ambiguous : NameSet := {}
  let mut duplicateProviders : Array Json := #[]
  let requested ← fromExcept <| names (← fromExcept <| jarr request "roots")
  let missingRoots := requested.filter (fun n => (constants[n]?).isNone)
  let extra ← match request.getObjVal? "extraRoots" with
    | .ok j => fromExcept <| names (← fromExcept j.getArr?)
    | .error _ => pure #[]
  let mut queue := requested ++ extra
  let mut visited : NameSet := {}
  let mut pos := 0
  while pos < queue.size do
    let n := queue[pos]!
    pos := pos + 1
    if visited.contains n then continue
    visited := visited.insert n
    if let some variants := constants[n]? then
      let (ci, isModule) := variants[0]!
      let some allProviders := providers[ci.name]? |
        throw <| IO.userError s!"missing provider: {ci.name}"
      let provider := allProviders[0]!
      let extra := sortedExtra (reverse[ci.name]?.getD #[])
      let visibility := obj [
        ("run", toJson mode), ("moduleProvider", Codec.nameToJson provider),
        ("moduleSystem", toJson isModule),
        ("loadedParts", toJson (if isModule then
          (["olean", "olean.server", "olean.private"] : List String) else ["olean"])),
        ("structuralExtras", toJson (extra.map Codec.nameToJson)),
        ("bodyAvailable", toJson true),
        ("axiomClassification", toJson (classify ci))]
      let encoded ← fromExcept <| Record.encodeConstant ci visibility extra
      if allProviders.size > 1 then
        duplicateProviders := duplicateProviders.push <| Json.arr #[Codec.nameToJson ci.name,
          toJson (allProviders.map Codec.nameToJson)]
      let sid ← fromExcept <| jstr encoded.json "statementId"
      let bid ← fromExcept <| jstr encoded.json "bodyId"
      let kind ← fromExcept <| jstr (← fromExcept <| jobj encoded.json "body") "kind"
      for (other, _) in variants.extract 1 variants.size do
        let x ← fromExcept <| Record.encodeConstant other visibility extra
        let osid ← fromExcept <| jstr x.json "statementId"
        let obid ← fromExcept <| jstr x.json "bodyId"
        let okind ← fromExcept <| jstr (← fromExcept <| jobj x.json "body") "kind"
        if kind != okind || sid != osid || bid != obid then
          ambiguous := ambiguous.insert ci.name
      let recordId ← fromExcept <| Canon.hashJson "record" encoded.json
      output := output.push <| obj [("record", encoded.json),
        ("recordId", toJson recordId),
        ("strings", toJson (encoded.strings.map (fun (h, s) => Json.arr #[toJson h, toJson s])))]
      let edges ← fromExcept <| encoded.json.getObjVal? "edges"
      for k in ["type", "body", "structural"] do
        let xs ← fromExcept <| jarr edges k
        for x in xs do queue := queue.push (← fromExcept <| Codec.nameFromJson x)
      if mode == "recorded" then
        if let some target := Compiler.getImplementedBy? env n then queue := queue.push target
  let mut recorded : Json := Json.null
  let mut ownCollector : Array Json := #[]
  if mode == "restricted" then
    for root in requested do
      ownCollector := ownCollector.push <| Json.arr #[Codec.nameToJson root,
        (collectorWalk env root).map (fun xs => toJson (xs.map Codec.nameToJson)) |>.getD Json.null]
  let mut executionRecords : Array Json := #[]
  if mode == "recorded" then
    let mut pairs := #[]
    for root in requested do
      if missingRoots.contains root || (env.checked.get.find? root).isNone then
        pairs := pairs.push <| Json.arr #[Codec.nameToJson root, Json.null]
        continue
      let axioms := (collectAxioms root : ReaderT Environment Id (Array Name)) env
      pairs := pairs.push <| Json.arr #[Codec.nameToJson root,
        toJson ((sortedExtra axioms).map Codec.nameToJson)]
    recorded := toJson pairs
    for n in sortedExtra visited.toArray do
      if let some _ := constants[n]? then
        let replacement := (Compiler.getImplementedBy? env n).map Codec.nameToJson |>.getD Json.null
        let externData := getExternAttrData? env n
        let externs := externData.map (fun d => d.entries.toArray.map externEntry)
        let selected := (externData.bind (fun d => getExternEntryFor d backend.toName)).map externEntry
          |>.getD Json.null
        executionRecords := executionRecords.push <| obj [
          ("name", Codec.nameToJson n), ("replacement", replacement),
          ("externVariants", toJson (externs.getD #[])),
          ("selectedExtern", selected), ("producingRun", toJson "recorded"),
          ("coveredKinds", toJson (["implementedBy", "extern"] : List String))]
  return obj [("schema", toJson "lakeport.context.import-run.v1"),
    ("mode", toJson mode), ("moduleOrder", toJson (listed.map Codec.nameToJson)),
    ("records", toJson output), ("recordedAxioms", recorded),
    ("ownCollectorAxioms", toJson ownCollector),
    ("duplicateProviders", toJson duplicateProviders),
    ("missingRoots", toJson (missingRoots.map Codec.nameToJson)),
    ("ambiguousNames", toJson ((sortedExtra ambiguous.toArray).map Codec.nameToJson)),
    ("structuralProviderMismatch", toJson ((sortedExtra structuralMismatch.toArray).map Codec.nameToJson)),
    ("executionRecords", toJson executionRecords),
    ("observedFiles", Json.null), ("inventoryCoverage", toJson "unknown"),
    ("loadExts", toJson (mode == "recorded")), ("initializerEnable", toJson (mode == "recorded")),
    ("trustLevel", toJson "0"), ("plugins", toJson (#[] : Array Json)),
    ("dynamicLibraries", ← mappedLeanShared), ("sourceBinding", toJson "unknown")]

end Lakeport.Context.Import
