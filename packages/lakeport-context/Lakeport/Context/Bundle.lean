import Lakeport.Context.Graph
import Init.System.IO

namespace Lakeport.Context.Bundle
open Lean

private def jstr (j : Json) : Except String String := j.getStr?
private def jnat (j : Json) : Except String Nat := do
  Canon.natString (← jstr j)
private def field (j : Json) (k : String) : Except String Json := j.getObjVal? k
private def fail (s : String) : Except String α := .error s
private def require (b : Bool) (s : String) : Except String Unit := if b then pure () else fail s
private def exact (j : Json) (ks : List String) : Except String Unit := do
  let o ← j.getObj?
  require (o.size == ks.length && ks.all o.contains) "unexpected or missing object fields"
private def hex (s : String) : Bool :=
  s.length == 64 && s.toList.all (fun c => ('0' ≤ c && c ≤ '9') || ('a' ≤ c && c ≤ 'f'))
private def liftE (x : Except String α) : IO α :=
  match x with
  | .ok a => pure a
  | .error e => throw <| IO.userError e
private def efield (j : Json) (k : String) : IO Json := liftE (field j k)
private def estr (j : Json) (k : String) : IO String := do
  liftE (jstr (← efield j k))
private def canonicalFile (p : System.FilePath) : IO (Json × ByteArray) := do
  let md ← p.symlinkMetadata
  if md.type != .file then throw <| IO.userError "canonical input must be a regular file"
  let b ← IO.FS.readBinFile p
  let j ← liftE (Canon.parseCanonicalBytes b)
  pure (j,b)
private def inputFile (p : System.FilePath) : IO (Json × ByteArray) := do
  let md ← p.symlinkMetadata
  if md.type != .file then throw <| IO.userError "request input must be a regular file"
  let b ← IO.FS.readBinFile p
  pure (← liftE <| Canon.parseBytes b, b)

private def safeRel (p : String) : Bool :=
  !p.isEmpty && !p.startsWith "/" && !p.contains '\\' &&
    (p.splitOn "/").all (fun x => !x.isEmpty && x != "." && x != "..")
private def allowedPath (p : String) : Bool :=
  match p.splitOn "/" with
  | ["records", x] => x.endsWith ".json" && hex ((x.dropEnd 5).toString)
  | ["strings", x] => hex x
  | ["dimensions", x] => x == "meaning.json" || x == "axioms.json" || x == "proofAudit.json" || x == "execution.json"
  | ["ext", "execution.v1.json"] => true
  | _ => false
private partial def filesUnder (base : System.FilePath) (rel : String := "") : IO (Array String) := do
  let dir := if rel.isEmpty then base else base / rel
  let mut out := #[]
  for ent in (← dir.readDir) do
    let path := if rel.isEmpty then ent.fileName else rel ++ "/" ++ ent.fileName
    if !safeRel path then throw <| IO.userError "unsafe file path"
    let md ← ent.path.symlinkMetadata
    match md.type with
    | .symlink => throw <| IO.userError "symlink in bundle"
    | .dir =>
      if !(#["records", "strings", "dimensions", "ext"] : Array String).contains path then
        throw <| IO.userError "extra directory in bundle"
      out := out ++ (← filesUnder base path)
    | .file => out := out.push path
    | .other => throw <| IO.userError "nonregular bundle entry"
  pure out

structure Loaded where
  manifest : Json
  manifestHash : String
  bundleBytes : Nat
  records : Array (Json × String)
  strings : Array (String × String)
  dimensions : Array (String × Json)
  execution : Json
  envID : String
  requestId : String
  roots : Array Name
  labels : Array String

private def parseNames (j : Json) : Except String (Array Name) := do
  (← j.getArr?).mapM Codec.nameFromJson
private def parseLabels (j : Json) : Except String (Array String) := do
  let xs ← (← j.getArr?).mapM Json.getStr?
  let standard := #["meaning", "axioms", "proofAudit", "execution"]
  let mut prev := 0
  for x in xs do
    let some i := standard.toList.idxOf? x | fail "unknown dimension"
    if i < prev then fail "dimension order/duplicate"
    prev := i + 1
  pure xs

private def validateRun (run : Json) : Except String Unit := do
  exact run ["schema", "mode", "moduleOrder", "recordIds", "recordedAxioms",
    "ownCollectorAxioms", "axiomComparison",
    "duplicateProviders", "ambiguousNames", "missingRoots", "structuralProviderMismatch",
    "observedFiles", "inventoryCoverage", "loadExts", "initializerEnable",
    "trustLevel", "plugins", "dynamicLibraries", "sourceBinding"]
  require ((← jstr (← field run "schema")) == "lakeport.context.import-run.v1") "unknown run schema"
  let mode ← jstr (← field run "mode")
  require (mode == "restricted" || mode == "recorded") "unknown import mode"
  require ((← jstr (← field run "trustLevel")) == "0") "unsupported trust level"
  require ((← jstr (← field run "sourceBinding")) == "unknown")
    "unsupported source binding claim"
  let _ ← parseNames (← field run "moduleOrder")
  for item in (← (← field run "duplicateProviders").getArr?) do
    let pair ← item.getArr?
    require (pair.size == 2) "invalid duplicate provider pair"
    let _ ← Codec.nameFromJson pair[0]!
    let providers ← parseNames pair[1]!
    require (providers.size >= 2) "duplicate provider evidence needs two providers"
  let _ ← parseNames (← field run "ambiguousNames")
  let _ ← parseNames (← field run "missingRoots")
  let _ ← parseNames (← field run "structuralProviderMismatch")
  require ((← field run "observedFiles") == Json.null &&
    (← jstr (← field run "inventoryCoverage")) == "unknown") "unsupported inventory claim"
  require ((← (← field run "loadExts").getBool?) == (mode == "recorded") &&
    (← (← field run "initializerEnable").getBool?) == (mode == "recorded")) "run mode flags disagree"
  require ((← (← field run "plugins").getArr?).isEmpty) "plugins were enabled"
  let dynamic ← field run "dynamicLibraries"
  if dynamic != Json.null then
    let dyns ← dynamic.getArr?
    require (dyns.size == 1) "invalid mapped Lean shared library count"
    exact dyns[0]! ["path", "sha256"]
    let path ← jstr (← field dyns[0]! "path")
    require (path.startsWith "/" && path.endsWith "/libleanshared.so" &&
      hex (← jstr (← field dyns[0]! "sha256")))
      "invalid mapped Lean shared library evidence"
  let recorded ← field run "recordedAxioms"
  if mode == "restricted" then
    require (recorded == Json.null) "restricted run carries recorded axioms"
  else
    for pair in (← recorded.getArr?) do
      let a ← pair.getArr?
      require (a.size == 2) "invalid recorded axiom pair"
      let _ ← Codec.nameFromJson a[0]!
      if a[1]! != Json.null then
        let _ ← parseNames a[1]!
  for pair in (← (← field run "ownCollectorAxioms").getArr?) do
    let a ← pair.getArr?
    require (a.size == 2) "invalid own collector axiom pair"
    let _ ← Codec.nameFromJson a[0]!
    if a[1]! != Json.null then let _ ← parseNames a[1]!
  let comparison ← field run "axiomComparison"
  if comparison != Json.null then
    for item in (← comparison.getArr?) do
      exact item ["root", "status", "own", "recorded"]
      let _ ← Codec.nameFromJson (← field item "root")
      let status ← jstr (← field item "status")
      require (status == "equal" || status == "notCompared")
        "invalid axiom comparison status"
      for key in ["own", "recorded"] do
        let value ← field item key
        if value != Json.null then let _ ← parseNames value
      if status == "equal" then
        let own ← (← field item "own").getArr?
        let recorded ← (← field item "recorded").getArr?
        let a ← own.mapM Canon.encode
        let b ← recorded.mapM Canon.encode
        require (a.qsort (· < ·) == b.qsort (· < ·))
          "equal axiom comparison disagrees"
      else
        require ((← field item "own") == Json.null ||
          (← field item "recorded") == Json.null)
          "comparable axiom sets marked notCompared"
  let mut seenNames := #[]
  let mut seenIds := #[]
  let mut keys := #[]
  for item in (← (← field run "recordIds").getArr?) do
    let pair ← item.getArr?
    require (pair.size == 2) "invalid run record ID pair"
    let name ← Codec.nameFromJson pair[0]!
    let id ← jstr pair[1]!
    require (hex id) "invalid run record ID"
    let key ← Canon.encode (Codec.nameToJson name)
    require (!seenNames.contains name && !seenIds.contains id) "duplicate run record ID/name"
    seenNames := seenNames.push name
    seenIds := seenIds.push id
    keys := keys.push key
  require (keys == keys.qsort (· < ·)) "run record IDs not sorted"

private unsafe def validateRecord (r : Json) (ss : Array (String × String)) : Except String String := do
  Record.validate r ss
  Canon.hashJson "record" r

/-- Load only bytes listed in an exact immutable manifest, then recompute identities. -/
unsafe def load (base : System.FilePath) : IO Loaded := do
  let baseMd ← base.symlinkMetadata
  if baseMd.type != .dir then throw <| IO.userError "bundle path must be a real directory"
  let (m, mb) ← canonicalFile (base / "manifest.json")
  let manifestHash := Canon.sha256 mb
  liftE <| exact m ["schema", "envID", "requestId", "exporter", "runs", "files", "roots", "dimensions"]
  liftE <| require ((← liftE <| jstr (← efield m "schema")) == "lakeport.context.bundle.v1") "unknown bundle schema"
  let envID ← liftE <| jstr (← efield m "envID")
  let requestId ← liftE <| jstr (← efield m "requestId")
  liftE <| require (hex envID && hex requestId) "invalid identity"
  let exporter ← liftE <| field m "exporter"
  liftE <| exact exporter ["tool", "schema", "toolchain", "environmentIdentity"]
  liftE <| require ((← liftE <| jstr (← efield exporter "schema")) == "lakeport.context.exporter.v1") "unknown exporter schema"
  liftE <| require ((← estr exporter "tool") == "lakeport-context-export" &&
    (← estr exporter "toolchain") == "lean-4.35.0") "unknown exporter/toolchain"
  let envPayload ← liftE <| field exporter "environmentIdentity"
  liftE <| exact envPayload ["modules", "artifacts", "backend", "policyId", "importMode",
    "effectiveOrder", "trustLevel", "toolchain", "toolBinaries", "leanCommit",
    "exporterSchema", "sourceBinding"]
  liftE <| require ((← estr envPayload "trustLevel") == "0" &&
    (← estr envPayload "toolchain") == "lean-4.35.0" &&
    (← estr envPayload "exporterSchema") == "lakeport.context.exporter.v1" &&
    (← estr envPayload "sourceBinding") == "unknown")
    "unsupported environment identity claim"
  let bins ← efield envPayload "toolBinaries"
  liftE <| exact bins ["lean", "lake", "export", "import", "leanShared", "kill"]
  for k in ["lean", "lake", "export", "import", "leanShared", "kill"] do
    let h ← estr bins k
    liftE <| require (hex h) "invalid tool binary hash"
  let computedEnv ← liftE <| Canon.hashJson "environment" envPayload
  liftE <| require (computedEnv == envID) "environment identity mismatch"
  let runs ← liftE <| (← efield m "runs").getArr?
  let importMode ← estr envPayload "importMode"
  liftE <| require (runs.size == (if importMode == "recorded" then 2 else 1))
    "run count/import mode mismatch"
  let mode0 ← efield runs[0]! "mode"
  liftE <| require (mode0 == toJson "restricted") "first run must be restricted"
  if importMode == "recorded" then
    let mode1 ← efield runs[1]! "mode"
    liftE <| require (mode1 == toJson "recorded") "second run must be recorded"
  for run in runs do liftE <| validateRun run
  let pinnedShared ← estr bins "leanShared"
  for run in runs do
    let dynamic ← efield run "dynamicLibraries"
    if dynamic != Json.null then
      let entries ← liftE dynamic.getArr?
      let mapped ← estr entries[0]! "sha256"
      liftE <| require (mapped == pinnedShared) "mapped Lean library differs from pinned hash"
  if !runs.isEmpty then
    liftE <| require ((← efield envPayload "effectiveOrder") == (← efield runs[0]! "moduleOrder"))
      "environment module order differs from run"
  let roots ← liftE <| parseNames (← efield m "roots")
  let labels ← liftE <| parseLabels (← efield m "dimensions")
  let listed ← liftE <| (← efield m "files").getArr?
  let mut actual := (← filesUnder base).filter (· != "manifest.json")
  actual := actual.qsort (· < ·)
  let mut paths := #[]
  let mut records := #[]
  let mut strings := #[]
  let mut dimensions := #[]
  let mut execution := Json.null
  let mut bundleBytes := mb.size
  for item in listed do
    liftE <| exact item ["path", "sha256", "bytes"]
    let p ← liftE <| jstr (← efield item "path")
    let h ← liftE <| jstr (← efield item "sha256")
    let n ← liftE <| jnat (← efield item "bytes")
    liftE <| require (safeRel p && allowedPath p && hex h) "invalid manifest path/hash"
    if paths.any (· == p) then throw <| IO.userError "duplicate manifest file"
    paths := paths.push p
    let b ← IO.FS.readBinFile (base / p)
    liftE <| require (b.size == n && Canon.sha256 b == h) s!"tampered bundle file {p}"
    bundleBytes := bundleBytes + b.size
    if p.startsWith "strings/" then
      let some raw := String.fromUTF8? b | throw <| IO.userError "invalid UTF-8 source string"
      let key := (p.drop 8).toString
      liftE <| require (key == h) "string path/hash mismatch"
      strings := strings.push (key, raw)
    else
      let j ← liftE <| Canon.parseCanonicalBytes b
      if p.startsWith "records/" then
        records := records.push (j,p)
      else if p.startsWith "dimensions/" then
        dimensions := dimensions.push ((p.drop 11 |>.dropEnd 5).toString, j)
      else if p == "ext/execution.v1.json" then execution := j
  liftE <| require (paths == paths.qsort (· < ·)) "manifest files not sorted"
  liftE <| require (paths == actual) "bundle file set differs from manifest"
  let mut validRecords := #[]
  for (r,p) in records do
    let id ← liftE <| validateRecord r strings
    let name ← liftE <| Codec.nameFromJson (← efield r "name")
    let nameId ← liftE <| Canon.hashJson "name" (Codec.nameToJson name)
    liftE <| require (p == "records/" ++ nameId ++ ".json") "record filename mismatch"
    validRecords := validRecords.push (r,id)
  let artifacts ← liftE <| (← efield envPayload "artifacts").getArr?
  for (r,_) in validRecords do
    let visibility ← efield r "visibility"
    let producingRun ← estr visibility "run"
    liftE <| require (producingRun == "restricted")
      "selected record was not produced by restricted run"
    let provider ← liftE <| Codec.nameFromJson (← efield visibility "moduleProvider")
    let some artifact := artifacts.find? (fun a =>
      (Codec.nameFromJson (a.getObjValD "module")).toOption == some provider) |
      throw <| IO.userError "selected record provider absent from artifact manifest"
    liftE <| require ((← efield visibility "moduleSystem") ==
      (← efield artifact "moduleSystem")) "record module-system flag differs from artifact"
    let parts ← liftE <| (← efield artifact "parts").getArr?
    let mut kinds := #[]
    for part in parts do kinds := kinds.push (← estr part "kind")
    let loaded ← liftE <| (← efield visibility "loadedParts").getArr?
    for item in loaded do
      let kind ← liftE item.getStr?
      liftE <| require (kinds.contains kind) "record loaded part absent from artifact"
  let runRecords ← liftE <| (← efield runs[0]! "recordIds").getArr?
  let mut attestedIds := #[]
  for item in runRecords do
    let pair ← liftE item.getArr?
    attestedIds := attestedIds.push (← liftE <| jstr pair[1]!)
  for (_,id) in validRecords do
    liftE <| require (attestedIds.contains id) "bundle record absent from restricted run"
  for run in runs do
    let ambiguous ← liftE <| parseNames (← efield run "ambiguousNames")
    let mismatch ← liftE <| parseNames (← efield run "structuralProviderMismatch")
    let missing ← liftE <| parseNames (← efield run "missingRoots")
    for (r,_) in validRecords do
      let n ← liftE <| Codec.nameFromJson (← efield r "name")
      liftE <| require (!ambiguous.contains n && !mismatch.contains n && !missing.contains n)
        "selected record has ambiguous/missing provider evidence"
    for n in roots do
      liftE <| require (!missing.contains n) "requested root missing from import run"
  let mut names := #[]
  let mut ids := #[]
  for (_,id) in validRecords do
    if ids.contains id then throw <| IO.userError "duplicate record ID"
    ids := ids.push id
  for (r,_) in records do
    let n ← liftE <| Codec.nameFromJson (← efield r "name")
    if names.contains n then throw <| IO.userError "duplicate record Name"
    names := names.push n
  let mut used := #[]
  for (r,_) in records do
    for (h,_) in (← liftE <| Codec.referencedStrings r strings) do
      if !used.contains h then used := used.push h
  for (h,_) in strings do liftE <| require (used.contains h) "orphan string file"
  for label in labels do
    liftE <| require (dimensions.any (fun x => x.1 == label)) "missing dimension file"
  liftE <| require (dimensions.size == labels.size) "extra dimension file"
  liftE <| require (execution != Json.null) "missing execution extension"
  let backend ← estr envPayload "backend"
  let _ ← liftE <| Graph.traverse #[] #[] .execution (default : Graph.Limits)
    execution Json.null Json.null backend
  let coverage ← estr execution "coverage"
  liftE <| require (coverage == (if importMode == "recorded" then "recorded" else "unknown"))
    "execution coverage disagrees with import mode"
  return ⟨m, manifestHash, bundleBytes, validRecords, strings, dimensions, execution,
    envID, requestId, roots, labels⟩

private def sidecar (path : System.FilePath) : IO Json :=
  return (← canonicalFile path).1

/-- A newer started/failed attempt invalidates a retained old success receipt. -/
def checkAttempt (base : System.FilePath) (b : Loaded) : IO Unit := do
  if (← (⟨base.toString ++ ".failure.json"⟩ : System.FilePath).pathExists) then
    throw <| IO.userError "latest attempt has failure receipt"
  let start ← sidecar ⟨base.toString ++ ".attempt-start.json"⟩
  let receipt ← sidecar ⟨base.toString ++ ".receipt.json"⟩
  liftE <| exact start ["schema", "attemptId", "rawRequestHash", "requestId", "expectedEnv", "status"]
  liftE <| exact receipt ["schema", "attemptId", "requestId", "manifestSha256", "envID", "status"]
  let startSchema ← estr start "schema"
  let startStatus ← estr start "status"
  let receiptSchema ← estr receipt "schema"
  let receiptStatus ← estr receipt "status"
  liftE <| require (startSchema == "lakeport.context.attempt.v1" && startStatus == "started")
    "invalid attempt start"
  liftE <| require (receiptSchema == "lakeport.context.receipt.v1" && receiptStatus == "complete")
    "invalid success receipt"
  let aid ← estr start "attemptId"
  let rid ← estr receipt "attemptId"
  let srq ← estr start "requestId"
  let rawHash ← estr start "rawRequestHash"
  let (_, rawRequest) ← inputFile ⟨base.toString ++ ".request.json"⟩
  let sev ← efield start "expectedEnv"
  let rrq ← estr receipt "requestId"
  let rev ← estr receipt "envID"
  let rmh ← estr receipt "manifestSha256"
  let expectedOK := sev == Json.null || sev == toJson b.envID
  liftE <| require (hex aid && hex rawHash && Canon.sha256 rawRequest == rawHash &&
    aid == rid && srq == b.requestId &&
    rrq == b.requestId && expectedOK && rev == b.envID && rmh == b.manifestHash) "stale or mismatched attempt receipt"

private def limitsFrom (j : Json) : Except String Graph.Limits := do
  exact j ["nodes", "edges", "depth", "inputBytes", "outputBytes", "wallMilliseconds"]
  let nodes ← jnat (← field j "nodes")
  let edges ← jnat (← field j "edges")
  let depth ← jnat (← field j "depth")
  let inputBytes ← jnat (← field j "inputBytes")
  let outputBytes ← jnat (← field j "outputBytes")
  let wallMilliseconds ← jnat (← field j "wallMilliseconds")
  pure { nodes, edges, depth, inputBytes, outputBytes, wallMilliseconds }
def validateRequest (q : Json) : Except String Graph.Limits := do
  let required := ["schema", "modules", "artifacts", "roots", "dimensions", "limits",
    "backend", "policyId", "expectedEnv", "metadataMode"]
  let actual := (← q.getObj?).toList.map (·.1)
  require (required.all actual.contains && actual.all (fun k =>
    required.contains k || ["edgeKinds", "pinnedBoundaries"].contains k))
    "unexpected or missing request fields"
  require ((← jstr (← field q "schema")) == "lakeport.context.export.v1")
    "unknown request schema"
  let modules ← parseNames (← field q "modules")
  let roots ← parseNames (← field q "roots")
  let labels ← parseLabels (← field q "dimensions")
  require (!modules.isEmpty && !roots.isEmpty && !labels.isEmpty) "empty request selection"
  require (modules.toList.eraseDups.length == modules.size &&
    roots.toList.eraseDups.length == roots.size) "duplicate module/root"
  let arts ← (← field q "artifacts").getArr?
  let mut artifactNames : Array Name := #[]
  for i in [:arts.size] do
    let art := arts[i]!
    exact art ["module", "moduleSystem", "parts"]
    let artifactName ← Codec.nameFromJson (← field art "module")
    require (!artifactNames.contains artifactName) "duplicate artifact module"
    artifactNames := artifactNames.push artifactName
    let isModule ← (← field art "moduleSystem").getBool?
    let parts ← (← field art "parts").getArr?
    let mut kinds := #[]
    for part in parts do
      exact part ["kind", "path", "sha256"]
      let kind ← jstr (← field part "kind")
      require ((["olean", "olean.server", "olean.private", "ir.sig", "ir"] : List String).contains kind)
        "unknown artifact kind"
      kinds := kinds.push kind
      let path ← jstr (← field part "path")
      require (!path.isEmpty) "empty artifact path"
      let hash ← jstr (← field part "sha256")
      require (hex hash) "invalid artifact hash"
    let mut expectedKinds := if isModule then
      #["olean", "olean.server", "olean.private"] else #["olean"]
    if kinds.contains "ir.sig" then
      expectedKinds := expectedKinds.push "ir.sig" |>.push "ir"
    require (kinds == expectedKinds) "artifact parts missing or out of load order"
  let _ ← jstr (← field q "backend")
  let _ ← jstr (← field q "policyId")
  let mode ← jstr (← field q "metadataMode")
  require (mode == "restricted" || mode == "recorded") "invalid metadata mode"
  let backend ← jstr (← field q "backend")
  require (backend == "c" || backend == "llvm") "unsupported backend"
  let expected ← field q "expectedEnv"
  if expected != Json.null then require (hex (← jstr expected)) "invalid expectedEnv"
  limitsFrom (← field q "limits")

private def validateQueryRequest (q : Json) : Except String (Array Name × Array String × Graph.Limits) := do
  exact q ["schema", "expectedEnv", "roots", "dimensions", "limits"]
  require ((← jstr (← field q "schema")) == "lakeport.context.query-request.v1")
    "unknown query request schema"
  require (hex (← jstr (← field q "expectedEnv"))) "invalid query expectedEnv"
  let roots ← parseNames (← field q "roots")
  let labels ← parseLabels (← field q "dimensions")
  require (!roots.isEmpty && !labels.isEmpty) "empty query selection"
  let keys ← roots.mapM (fun n => Canon.encode (Codec.nameToJson n))
  require (keys == keys.qsort (· < ·) && keys.toList.eraseDups.length == keys.size)
    "query roots must be sorted and unique"
  pure (roots, labels, ← limitsFrom (← field q "limits"))

private def dimension (s : String) : Except String Graph.Dimension :=
  match s with
  | "meaning" => pure .meaning | "axioms" => pure .axioms
  | "proofAudit" => pure .proofAudit | "execution" => pure .execution
  | _ => fail "unknown dimension"

private def optional (j : Json) (k : String) : Json :=
  (field j k).toOption.getD Json.null

def checkClosures (b : Loaded) (request : Json) (limits : Graph.Limits) : Except String Unit := do
  require (b.bundleBytes <= limits.outputBytes)
    s!"output byte limit exceeded: required {b.bundleBytes} > {limits.outputBytes}"
  let exporter ← field b.manifest "exporter"
  let env ← field exporter "environmentIdentity"
  for (rk, ek) in [("modules", "modules"), ("artifacts", "artifacts"),
    ("backend", "backend"), ("policyId", "policyId"), ("metadataMode", "importMode")] do
    require ((← field request rk) == (← field env ek)) "request/environment identity mismatch"
  require ((← field request "roots") == (← field b.manifest "roots")) "manifest roots differ from request"
  require ((← field request "dimensions") == (← field b.manifest "dimensions"))
    "manifest dimensions differ from request"
  let pins := optional request "pinnedBoundaries"
  if pins != Json.null then
    for pin in (← pins.getArr?) do
      exact pin ["name", "artifactHash", "statementId"]
      let _ ← Codec.nameFromJson (← field pin "name")
      let artifactHash ← jstr (← field pin "artifactHash")
      let statementId ← jstr (← field pin "statementId")
      require (hex artifactHash && hex statementId) "invalid pinned boundary hash"
  let kinds := optional request "edgeKinds"
  let backend ← jstr (← field request "backend")
  let mut appliedPins : Array Name := #[]
  let mut reachedIds : Array String := #[]
  let mut cut := false
  for label in b.labels do
    let d ← dimension label
    let fresh ← Graph.traverse b.records b.roots d limits b.execution pins kinds backend
    let some stored := b.dimensions.find? (fun x => x.1 == label) | fail "missing dimension"
    require (fresh == stored.2) s!"forged closure/frontier: {label}"
    let status ← jstr (← field fresh "status")
    if status != "complete" && status != "completeModuloPinnedBoundary" then cut := true
    for entry in (← (← field fresh "records").getArr?) do
      let pair ← entry.getArr?
      require (pair.size == 2) "invalid recomputed record entry"
      let id ← jstr pair[1]!
      if !reachedIds.contains id then reachedIds := reachedIds.push id
    for boundary in (← (← field fresh "boundaries").getArr?) do
      let n ← Codec.nameFromJson (← field boundary "name")
      if !appliedPins.contains n then
        let some (r,_) := b.records.find? (fun x =>
          (Codec.nameFromJson (x.1.getObjValD "name")).toOption == some n) |
          fail "applied pinned boundary lacks record"
        require ((← field boundary "statementId") == (← field r "statementId"))
          "applied pinned statement ID mismatch"
        let visibility ← field r "visibility"
        let provider ← Codec.nameFromJson (← field visibility "moduleProvider")
        let artifacts ← (← field request "artifacts").getArr?
        let mut matched := false
        for artifact in artifacts do
          if (← Codec.nameFromJson (← field artifact "module")) == provider then
            for part in (← (← field artifact "parts").getArr?) do
              if (← field part "sha256") == (← field boundary "artifactHash") then
                matched := true
        require matched "pinned artifact hash does not match provider manifest"
        appliedPins := appliedPins.push n
  require (reachedIds.size == b.records.size &&
    b.records.all (fun row => reachedIds.contains row.2))
    "bundle record files differ from recomputed closure union"
  if pins != Json.null && !cut then
    for pin in (← pins.getArr?) do
      let n ← Codec.nameFromJson (← field pin "name")
      require (appliedPins.contains n) "unused pinned boundary across complete dimensions"
  let runs ← (← field b.manifest "runs").getArr?
  if runs.size == 2 then
    let ownPairs ← (← field runs[0]! "ownCollectorAxioms").getArr?
    let metadataPairs ← (← field runs[1]! "recordedAxioms").getArr?
    let comparisons ← (← field runs[0]! "axiomComparison").getArr?
    require (ownPairs.size == metadataPairs.size && ownPairs.size == comparisons.size)
      "axiom comparison root count mismatch"
    for item in comparisons do
      let root ← Codec.nameFromJson (← field item "root")
      let some ownPair := ownPairs.find? (fun pair =>
        (pair.getArr?).toOption.bind (·[0]?) == some (Codec.nameToJson root)) |
        fail "axiom comparison lacks own root"
      let some metadataPair := metadataPairs.find? (fun pair =>
        (pair.getArr?).toOption.bind (·[0]?) == some (Codec.nameToJson root)) |
        fail "axiom comparison lacks recorded root"
      let own ← ownPair.getArr?
      let recorded ← metadataPair.getArr?
      require ((← field item "own") == own[1]! &&
        (← field item "recorded") == recorded[1]!)
        "axiom comparison values differ from run evidence"

/-- Validate the unpublished staged bundle without relying on attempt sidecars. -/
unsafe def verifyStaged (bundlePath : System.FilePath) (request : Json) : IO Unit := do
  let b ← load bundlePath
  let requestId ← liftE <| Canon.hashJson "request" request
  liftE <| require (requestId == b.requestId) "staged request ID mismatch"
  let limits ← liftE <| validateRequest request
  liftE <| checkClosures b request limits

/-- Verify an immutable bundle against an explicit expected environment and request. -/
unsafe def verify (base expect : System.FilePath) : IO Json := do
  let b ← load base
  checkAttempt base b
  let (e,_) ← inputFile expect
  let o ← liftE e.getObj?
  if !(o.size == 1 || o.size == 2 || o.size == 3) then throw <| IO.userError "invalid expect fields"
  for (k,_) in o.toList do
    if k != "expectedEnv" && k != "requestId" && k != "currentManifest" then
      throw <| IO.userError "unknown expect field"
  let expected ← liftE <| jstr (← efield e "expectedEnv")
  liftE <| require (expected == b.envID) "stale expected environment"
  if let .ok x := field e "requestId" then
    let requestId ← liftE <| jstr x
    liftE <| require (requestId == b.requestId) "request ID mismatch"
  let freshness ← if let .ok x := field e "currentManifest" then do
    let currentId ← liftE <| Canon.hashJson "environment" x
    pure (if currentId == b.envID then "matchesSuppliedManifest" else "stale")
    else pure "unknown"
  let request ← inputFile ⟨base.toString ++ ".request.json"⟩
  let rid ← liftE <| Canon.hashJson "request" request.1
  liftE <| require (rid == b.requestId) "request sidecar mismatch"
  let limits ← liftE <| validateRequest request.1
  liftE <| checkClosures b request.1 limits
  pure <| Json.mkObj [("schema", toJson "lakeport.context.verify.v1"),
    ("envID", toJson b.envID), ("requestId", toJson b.requestId),
    ("manifestSha256", toJson b.manifestHash),
    ("integrity", toJson "verified"), ("sourceBinding", toJson "unknown"),
    ("freshness", toJson freshness), ("kernelReplay", toJson "notPerformed")]

/-- Query exact names with independent limits after verifying the stored export request. -/
unsafe def query (base request : System.FilePath) : IO Json := do
  let b ← load base
  checkAttempt base b
  let (exportRequest,_) ← inputFile ⟨base.toString ++ ".request.json"⟩
  let exportRequestId ← liftE <| Canon.hashJson "request" exportRequest
  liftE <| require (exportRequestId == b.requestId) "stored export request mismatch"
  let exportLimits ← liftE <| validateRequest exportRequest
  liftE <| checkClosures b exportRequest exportLimits
  let (q,qb) ← inputFile request
  let (queryRoots, queryLabels, limits) ← liftE <| validateQueryRequest q
  let expected ← estr q "expectedEnv"
  liftE <| require (expected == b.envID) "stale expected environment"
  liftE <| require (qb.size <= limits.inputBytes) "query input budget exceeded"
  let queryRequestId ← liftE <| Canon.hashJson "queryRequest" q
  let env ← efield (← efield b.manifest "exporter") "environmentIdentity"
  let backend ← estr env "backend"
  let mut roots := #[]
  for n in queryRoots do
    let found := b.records.find? (fun x =>
      match Codec.nameFromJson (x.1.getObjValD "name") with
      | .ok m => m == n | .error _ => false)
    let (retrieval, recordId, record) := match found with
      | some (r,id) => ("found", toJson id, r)
      | none => ("retrievalMissing", Json.null, Json.null)
    roots := roots.push <| Json.mkObj [("name", Codec.nameToJson n),
      ("retrieval", toJson retrieval), ("claim", toJson "unknown"),
      ("recordId", recordId), ("record", record)]
  let mut closures := #[]
  for label in queryLabels do
    let d ← liftE <| dimension label
    let closure ← liftE <| Graph.traverse b.records queryRoots d limits b.execution Json.null Json.null backend
    closures := closures.push closure
  let out := Json.mkObj [("schema", toJson "lakeport.context.query.v1"),
    ("envID", toJson b.envID), ("requestId", toJson b.requestId),
    ("queryRequestId", toJson queryRequestId),
    ("rootRecords", toJson roots), ("dimensions", toJson closures),
    ("sourceBinding", toJson "unknown"), ("freshness", toJson "unknown"),
    ("kernelReplay", toJson "notPerformed"),
    ("logicalDependsOnExecution", toJson "unknown")]
  let bytes ← liftE <| Canon.encode out
  liftE <| require (bytes.utf8ByteSize <= limits.outputBytes) "query output budget exceeded"
  pure out

end Lakeport.Context.Bundle
