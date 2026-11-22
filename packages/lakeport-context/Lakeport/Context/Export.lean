import Lakeport.Context.Import
import Lakeport.Context.Bundle

namespace Lakeport.Context.Export
open Lean

private def obj := Json.mkObj
private def resolvePinnedSysroot : IO System.FilePath := do
  for envKey in #["LAKEPORT_TOOLCHAIN", "LAKEPORT_LEAN_TC", "LEAN_SYSROOT"] do
    if let some v ← IO.getEnv envKey then
      let t := v.trimAscii.toString
      if !t.isEmpty then
        if t.startsWith "/dev/shm" then
          throw <| IO.userError s!"{envKey} ({t}) must be disk-backed, never /dev/shm"
        return System.FilePath.mk t
  try
    let out ← IO.Process.output { cmd := "lean", args := #["--print-prefix"] }
    if out.exitCode == 0 then
      let t := out.stdout.trimAscii.toString
      if !t.isEmpty && !t.startsWith "/dev/shm" then
        return System.FilePath.mk t
  catch _ => pure ()
  let cacheHome ← match (← IO.getEnv "XDG_CACHE_HOME") with
    | some c => if !c.trimAscii.toString.isEmpty then pure c.trimAscii.toString else pure s!"{(← IO.getEnv "HOME").getD "."}/.cache"
    | none => pure s!"{(← IO.getEnv "HOME").getD "."}/.cache"
  return System.FilePath.mk s!"{cacheHome}/lakeport/toolchains/lean-4.35.0"
private def killTool : System.FilePath := System.FilePath.mk "/usr/bin/kill"
private def fromExcept (x : Except String α) : IO α :=
  match x with | .ok a => pure a | .error e => throw <| IO.userError e
private def field (j : Json) (k : String) : IO Json := fromExcept (j.getObjVal? k)
private def string (j : Json) (k : String) : IO String := do fromExcept ((← field j k).getStr?)
private def array (j : Json) (k : String) : IO (Array Json) := do fromExcept ((← field j k).getArr?)
private def nat (j : Json) (k : String) : IO Nat := do
  fromExcept (Canon.natString (← string j k))
private def enc (j : Json) : IO String := fromExcept (Canon.encode j)
private def hash (tag : String) (j : Json) : IO String := fromExcept (Canon.hashJson tag j)

private def exactFields (j : Json) (expected : List String) : IO Unit := do
  let fields ← fromExcept j.getObj?
  let actual := fields.toList.map (·.1)
  unless actual.length == expected.length && actual.all expected.contains do
    throw <| IO.userError s!"unexpected or missing fields: {actual}"

private def optional (j : Json) (key : String) : Json :=
  (j.getObjVal? key).toOption.getD Json.null

private def requestInfo (r : Json) : IO (Array Name × Array Name × Array Graph.Dimension × Graph.Limits × String) := do
  let _ ← fromExcept (Bundle.validateRequest r)
  let required := ["schema", "modules", "artifacts", "roots", "dimensions", "limits",
    "backend", "policyId", "expectedEnv", "metadataMode"]
  let actual := (← fromExcept r.getObj?).toList.map (·.1)
  unless required.all actual.contains &&
      actual.all (fun k => required.contains k || ["edgeKinds", "pinnedBoundaries"].contains k) do
    throw <| IO.userError "unexpected or missing request fields"
  unless (← string r "schema") == "lakeport.context.export.v1" do
    throw <| IO.userError "unsupported request schema"
  let modules ← fromExcept <| Import.names (← array r "modules")
  let roots ← fromExcept <| Import.names (← array r "roots")
  if modules.isEmpty || roots.isEmpty then throw <| IO.userError "empty module or root list"
  let mut dims := #[]
  for j in (← array r "dimensions") do
    let s ← fromExcept j.getStr?
    let d ← match s with
      | "meaning" => pure Graph.Dimension.meaning
      | "axioms" => pure Graph.Dimension.axioms
      | "proofAudit" => pure Graph.Dimension.proofAudit
      | "execution" => pure Graph.Dimension.execution
      | _ => throw <| IO.userError s!"unknown dimension: {s}"
    if dims.contains d then throw <| IO.userError "duplicate dimension"
    dims := dims.push d
  if dims.isEmpty then throw <| IO.userError "empty dimensions"
  let ordered := #[Graph.Dimension.meaning, .axioms, .proofAudit, .execution]
  unless dims == ordered.filter dims.contains do
    throw <| IO.userError "dimensions must follow fixed order"
  let limits ← field r "limits"
  exactFields limits ["nodes", "edges", "depth", "inputBytes", "outputBytes", "wallMilliseconds"]
  let lim : Graph.Limits := {
    nodes := ← nat limits "nodes", edges := ← nat limits "edges",
    depth := ← nat limits "depth", inputBytes := ← nat limits "inputBytes",
    outputBytes := ← nat limits "outputBytes",
    wallMilliseconds := ← nat limits "wallMilliseconds" }
  let mode ← string r "metadataMode"
  unless mode == "restricted" || mode == "recorded" do
    throw <| IO.userError "invalid metadata mode"
  let backend ← string r "backend"
  unless backend == "c" || backend == "llvm" do
    throw <| IO.userError "backend must be c or llvm"
  let _ ← string r "policyId"
  let expected ← field r "expectedEnv"
  if expected != Json.null then
    let _ ← fromExcept expected.getStr?
  return (modules, roots, dims, lim, mode)

private def sourcePath (p : Json) : IO System.FilePath := do
  let path ← string p "path"
  if path.isEmpty then throw <| IO.userError "empty artifact path"
  return System.FilePath.mk path

private def fileEntry (path : String) (bytes : ByteArray) : Json := obj [
  ("path", toJson path), ("sha256", toJson (Canon.sha256 bytes)),
  ("bytes", toJson (toString bytes.size))]

private def writeFile (root : System.FilePath) (path : String) (bytes : ByteArray)
    : IO Json := do
  let target := root / path
  IO.FS.createDirAll (target.parent.getD root)
  IO.FS.writeBinFile target bytes
  return fileEntry path bytes

private def cleanup (path : System.FilePath) : IO Unit := do
  try
    if (← path.pathExists) then IO.FS.removeDirAll path
  catch _ => pure ()

private def existsNoFollow (path : System.FilePath) : BaseIO Bool := do
  return (← path.symlinkMetadata.toBaseIO).toBool

private def isHash (s : String) : Bool :=
  s.length == 64 && s.toList.all (fun c =>
    ('0' ≤ c && c ≤ '9') || ('a' ≤ c && c ≤ 'f'))

private def validatePinShapes (pins : Json) : IO Unit := do
  if pins == Json.null then return
  let mut seen : Array Name := #[]
  for pin in (← fromExcept pins.getArr?) do
    exactFields pin ["name", "artifactHash", "statementId"]
    let n ← fromExcept <| Codec.nameFromJson (← field pin "name")
    if seen.contains n then throw <| IO.userError "duplicate pinned boundary"
    seen := seen.push n
    unless isHash (← string pin "artifactHash") &&
        isHash (← string pin "statementId") do
      throw <| IO.userError "invalid pinned boundary hash"

private def writeSidecar (path : System.FilePath) (bytes : ByteArray) : IO Unit := do
  if let .ok metadata ← path.symlinkMetadata.toBaseIO then
    if metadata.type == .symlink then throw <| IO.userError "sidecar path is a symlink"
  let nonce := Canon.sha256 (← IO.getRandomBytes 32)
  let temp := System.FilePath.mk (path.toString ++ ".tmp-" ++ nonce)
  unless !(← existsNoFollow temp) do throw <| IO.userError "sidecar temporary path exists"
  IO.FS.writeBinFile temp bytes
  IO.FS.rename temp path

private def capturePrevious (outPath : System.FilePath) : IO (String × Array (String × ByteArray)) := do
  let names := #["attempt-start.json", "request.json", "receipt.json", "failure.json"]
  let mut oldFiles : Array (String × ByteArray) := #[]
  for name in names do
    let path := System.FilePath.mk (outPath.toString ++ "." ++ name)
    if let .ok metadata ← path.symlinkMetadata.toBaseIO then
      if metadata.type == .symlink then throw <| IO.userError "sidecar path is a symlink"
      if metadata.type != .file then throw <| IO.userError "sidecar path is not a file"
      oldFiles := oldFiles.push (name, ← IO.FS.readBinFile path)
  if oldFiles.isEmpty then return ("", #[])
  let primary := (oldFiles.find? (fun x => x.1 == "attempt-start.json")).getD oldFiles[0]!
  let parsed := Canon.parseBytes primary.2
  let oldId := (parsed.toOption.bind (fun j =>
    (j.getObjVal? "attemptId").toOption.bind (fun x => x.getStr?.toOption))).getD
      (Canon.sha256 primary.2)
  if !isHash oldId then throw <| IO.userError "invalid previous attempt ID"
  return (oldId, oldFiles)

private def archiveCaptured (outPath : System.FilePath)
    (oldId : String) (oldFiles : Array (String × ByteArray)) : IO Unit := do
  if oldFiles.isEmpty then return
  let archiveRoot := System.FilePath.mk (outPath.toString ++ ".attempts")
  if let .ok metadata ← archiveRoot.symlinkMetadata.toBaseIO then
    if metadata.type != .dir then throw <| IO.userError "attempt archive is not a directory"
  let dir := archiveRoot / oldId
  if let .ok metadata ← dir.symlinkMetadata.toBaseIO then
    if metadata.type != .dir then throw <| IO.userError "attempt archive entry is not a directory"
  IO.FS.createDirAll dir
  for (name, bytes) in oldFiles do
    let path := dir / name
    if (← existsNoFollow path) then
      let metadata ← path.symlinkMetadata
      let conflict ← if metadata.type != .file then pure true
        else do pure ((← IO.FS.readBinFile path) != bytes)
      if conflict then
        let fallback := archiveRoot /
          (oldId ++ "-" ++ Canon.sha256 (← IO.getRandomBytes 32))
        IO.FS.createDirAll fallback
        for (oldName, oldBytes) in oldFiles do
          writeSidecar (fallback / oldName) oldBytes
        throw <| IO.userError "previous attempt archive collision"
    else
      writeSidecar path bytes

private def stagedRequest (r : Json) (stage : System.FilePath) (maxBytes deadline : Nat) : IO (Json × Nat) := do
  let artifacts ← array r "artifacts"
  -- Validate every part's kind, hash and order before interpreting any kind
  -- as a staging path component or reading any artifact bytes.
  for a in artifacts do
    exactFields a ["module", "moduleSystem", "parts"]
    let _ ← fromExcept <| Codec.nameFromJson (← field a "module")
    let isModule ← fromExcept <| (← field a "moduleSystem").getBool?
    let ps ← array a "parts"
    let mut kinds := #[]
    for p in ps do
      exactFields p ["kind", "path", "sha256"]
      let kind ← string p "kind"
      unless (["olean", "olean.server", "olean.private", "ir.sig", "ir"] : List String).contains kind do
        throw <| IO.userError "unknown artifact kind"
      let h ← string p "sha256"
      unless isHash h do throw <| IO.userError "invalid artifact SHA-256"
      let _ ← sourcePath p
      kinds := kinds.push kind
    let mut expectedKinds := if isModule then
      #["olean", "olean.server", "olean.private"] else #["olean"]
    if kinds.contains "ir.sig" then expectedKinds := expectedKinds.push "ir.sig" |>.push "ir"
    unless kinds == expectedKinds do
      throw <| IO.userError "artifact parts missing or out of load order"
  let mut statTotal := 0
  for a in artifacts do
    for p in (← array a "parts") do
      let source ← sourcePath p
      let metadata ← source.metadata
      if metadata.type != .file then throw <| IO.userError "artifact is not a regular file"
      statTotal := statTotal + metadata.byteSize.toNat
      if statTotal > maxBytes then throw <| IO.userError s!"input byte limit exceeded: declared {statTotal} > {maxBytes}"
  let mut staged := #[]
  let mut total := 0
  for i in [:artifacts.size] do
    if (← IO.monoMsNow) >= deadline then throw <| IO.userError "export wall limit exceeded"
    let a := artifacts[i]!
    exactFields a ["module", "moduleSystem", "parts"]
    let mut parts := #[]
    let mut seen := #[]
    for p in (← array a "parts") do
      if (← IO.monoMsNow) >= deadline then throw <| IO.userError "export wall limit exceeded"
      exactFields p ["kind", "path", "sha256"]
      let kind ← string p "kind"
      if seen.contains kind then throw <| IO.userError "duplicate artifact kind"
      seen := seen.push kind
      let hashExpected ← string p "sha256"
      let source ← sourcePath p
      let b ← IO.FS.readBinFile source
      total := total + b.size
      if total > maxBytes then throw <| IO.userError "input byte limit exceeded"
      unless Canon.sha256 b == hashExpected do
        throw <| IO.userError s!"artifact hash mismatch: {source}"
      let target := stage / s!"module-{i}" / kind
      IO.FS.createDirAll (target.parent.getD stage)
      IO.FS.writeBinFile target b
      unless Canon.sha256 (← IO.FS.readBinFile target) == hashExpected do
        throw <| IO.userError "staged artifact changed"
      parts := parts.push <| obj [("kind", toJson kind),
        ("path", toJson target.toString), ("sha256", toJson hashExpected)]
    let isModule ← fromExcept <| (← field a "moduleSystem").getBool?
    let mut expectedKinds := if isModule then
      #["olean", "olean.server", "olean.private"] else #["olean"]
    if seen.contains "ir.sig" then expectedKinds := expectedKinds.push "ir.sig" |>.push "ir"
    unless seen == expectedKinds do
      throw <| IO.userError "artifact parts missing or out of load order"
    staged := staged.push <| obj [("module", ← field a "module"),
      ("moduleSystem", ← field a "moduleSystem"), ("parts", toJson parts)]
  let out := obj ([("schema", ← field r "schema"), ("modules", ← field r "modules"),
    ("artifacts", toJson staged), ("roots", ← field r "roots"),
    ("dimensions", ← field r "dimensions"), ("limits", ← field r "limits"),
    ("backend", ← field r "backend"), ("policyId", ← field r "policyId"),
    ("expectedEnv", ← field r "expectedEnv"), ("metadataMode", ← field r "metadataMode")] ++
    (if optional r "edgeKinds" == Json.null then [] else [("edgeKinds", optional r "edgeKinds")]) ++
    (if optional r "pinnedBoundaries" == Json.null then [] else [("pinnedBoundaries", optional r "pinnedBoundaries")]))
  return (out, total)

private def importWorker (exe : System.FilePath) (request : System.FilePath)
    (mode : String) (out : System.FilePath) (deadline : Nat) : IO Json := do
  let sysroot ← resolvePinnedSysroot
  let child ← IO.Process.spawn {
    cmd := exe.toString, args := #["--request", request.toString,
      "--mode", mode, "--out", out.toString], inheritEnv := false,
    env := #[("HOME", some "/nonexistent"), ("PATH", some "/usr/bin:/bin"),
      ("LEAN_PATH", some ""),
      ("LD_LIBRARY_PATH", some (sysroot / "lib/lean").toString)],
    cwd := out.parent, setsid := true }
  let mut exitCode : Option UInt32 := none
  while exitCode.isNone do
    exitCode ← child.tryWait
    if exitCode.isNone then
      if (← IO.monoMsNow) >= deadline then
        child.kill
        let grace := (← IO.monoMsNow) + 500
        let mut stopped := false
        while !stopped && (← IO.monoMsNow) < grace do
          stopped := (← child.tryWait).isSome
          if !stopped then IO.sleep 20
        -- setsid puts the worker and descendants in a dedicated process
        -- group. Escalate without a potentially unbounded child.wait.
        let signal ← IO.Process.output {
          cmd := killTool.toString,
          args := #["-KILL", "--", s!"-{child.pid}"],
          inheritEnv := false }
        if signal.exitCode != 0 then
          let probe ← IO.Process.output {
            cmd := killTool.toString,
            args := #["-0", "--", s!"-{child.pid}"],
            inheritEnv := false }
          if probe.exitCode == 0 then
            throw <| IO.userError s!"import worker {mode} timed out; group SIGKILL failed: {signal.stderr}"
        let reapUntil := (← IO.monoMsNow) + 1000
        while (← child.tryWait).isNone && (← IO.monoMsNow) < reapUntil do
          IO.sleep 20
        throw <| IO.userError s!"import worker {mode} timed out"
      IO.sleep 20
  unless exitCode == some 0 do
    throw <| IO.userError s!"import worker {mode} failed with exit code {exitCode}"
  fromExcept <| Canon.parseCanonicalBytes (← IO.FS.readBinFile out)

private unsafe def recordPairs (run : Json) : IO (Array (Json × String) × Array (String × String)) := do
  let mut records := #[]
  let mut strings := #[]
  for item in (← array run "records") do
    let r ← field item "record"
    let id ← string item "recordId"
    unless (← hash "record" r) == id do throw <| IO.userError "worker record ID mismatch"
    let mut recordStrings := #[]
    for pair in (← array item "strings") do
      let xs ← fromExcept pair.getArr?
      unless xs.size == 2 do throw <| IO.userError "bad string pair"
      let h ← fromExcept xs[0]!.getStr?
      let s ← fromExcept xs[1]!.getStr?
      unless Canon.sha256 s.toUTF8 == h do throw <| IO.userError "string hash mismatch"
      recordStrings := recordStrings.push (h, s)
      match strings.find? (fun x => x.1 == h) with
      | some x => unless x.2 == s do throw <| IO.userError "string hash collision"
      | none => strings := strings.push (h, s)
    fromExcept <| Record.validate r recordStrings
    records := records.push (r, id)
  return (records, strings)

private def recName (r : Json) : IO Name := do fromExcept <| Codec.nameFromJson (← field r "name")

private def validateBoundaryArtifacts (request : Json)
    (records : Array (Json × String)) (appliedPins : Array Json) : IO Unit := do
  let artifacts ← array request "artifacts"
  for pin in appliedPins do
    let n ← fromExcept <| Codec.nameFromJson (← field pin "name")
    let h ← string pin "artifactHash"
    let some (record, _) := records.find? (fun x =>
      (Codec.nameFromJson ((x.1.getObjVal? "name").toOption.getD Json.null)).toOption == some n) |
      throw <| IO.userError "pinned boundary lacks record"
    let provider ← fromExcept <| Codec.nameFromJson (← field (← field record "visibility") "moduleProvider")
    let some artifact := artifacts.find? (fun x =>
      (Codec.nameFromJson ((x.getObjVal? "module").toOption.getD Json.null)).toOption == some provider) |
      throw <| IO.userError "pinned boundary provider lacks artifact"
    let parts ← array artifact "parts"
    let mut matched := false
    for p in parts do
      if (← string p "sha256") == h then matched := true
    unless matched do throw <| IO.userError "pinned boundary artifact hash mismatch"

private def reached (dimensions : Array Json) : IO (Array Name) := do
  let mut names : NameSet := {}
  for d in dimensions do
    for pair in (← array d "records") do
      let xs ← fromExcept pair.getArr?
      names := names.insert (← fromExcept <| Codec.nameFromJson xs[0]!)
  return names.toArray

private def envIdentity (r : Json) (run : Json) : IO (String × Json) := do
  let sysroot ← resolvePinnedSysroot
  let self ← IO.appPath
  let importer := (self.parent.getD (System.FilePath.mk ".")) / "lakeport-context-import"
  let toolBinaries := obj [
    ("lean", toJson (Canon.sha256 (← IO.FS.readBinFile (sysroot / "bin/lean")))),
    ("lake", toJson (Canon.sha256 (← IO.FS.readBinFile (sysroot / "bin/lake")))),
    ("leanShared", toJson (Canon.sha256 (← IO.FS.readBinFile (sysroot / "lib/lean/libleanshared.so")))),
    ("kill", toJson (Canon.sha256 (← IO.FS.readBinFile killTool))),
    ("export", toJson (Canon.sha256 (← IO.FS.readBinFile self))),
    ("import", toJson (Canon.sha256 (← IO.FS.readBinFile importer)))]
  let mapped ← Import.mappedLeanShared
  let entries ← fromExcept mapped.getArr?
  unless entries.size == 1 && (← string entries[0]! "sha256") ==
      (← string toolBinaries "leanShared") do
    throw <| IO.userError "exporter mapped libleanshared differs from pinned library"
  let identity := obj [
    ("modules", ← field r "modules"), ("artifacts", ← field r "artifacts"),
    ("backend", ← field r "backend"), ("policyId", ← field r "policyId"),
    ("importMode", ← field r "metadataMode"),
    ("effectiveOrder", ← field run "moduleOrder"),
    ("trustLevel", toJson "0"), ("toolchain", toJson "lean-4.35.0"),
    ("toolBinaries", toolBinaries), ("leanCommit", toJson Lean.githash),
    ("exporterSchema", toJson "lakeport.context.exporter.v1"),
    ("sourceBinding", toJson "unknown")]
  return (← hash "environment" identity, identity)

private def runSummary (run : Json) (comparison : Json := Json.null) : IO Json := do
  let sysroot ← resolvePinnedSysroot
  let leanSharedHash := Canon.sha256 (← IO.FS.readBinFile (sysroot / "lib/lean/libleanshared.so"))
  let mapped ← field run "dynamicLibraries"
  if mapped != Json.null then
    let entries ← fromExcept mapped.getArr?
    unless entries.size == 1 && (← string entries[0]! "sha256") == leanSharedHash do
      throw <| IO.userError "mapped libleanshared differs from pinned library"
  let mut ids := #[]
  for item in (← array run "records") do
    let record ← field item "record"
    ids := ids.push <| Json.arr #[← field record "name", ← field item "recordId"]
  ids := ids.qsort (fun a b => (Canon.encode a).toOption.getD "" <
    (Canon.encode b).toOption.getD "")
  return obj [("schema", ← field run "schema"), ("mode", ← field run "mode"),
    ("moduleOrder", ← field run "moduleOrder"),
    ("recordIds", toJson ids),
    ("recordedAxioms", ← field run "recordedAxioms"),
    ("ownCollectorAxioms", ← field run "ownCollectorAxioms"),
    ("axiomComparison", comparison),
    ("duplicateProviders", ← field run "duplicateProviders"),
    ("missingRoots", ← field run "missingRoots"),
    ("ambiguousNames", ← field run "ambiguousNames"),
    ("structuralProviderMismatch", ← field run "structuralProviderMismatch"),
    ("observedFiles", ← field run "observedFiles"),
    ("inventoryCoverage", ← field run "inventoryCoverage"),
    ("loadExts", ← field run "loadExts"),
    ("initializerEnable", ← field run "initializerEnable"),
    ("trustLevel", ← field run "trustLevel"),
    ("plugins", ← field run "plugins"),
    ("dynamicLibraries", mapped),
    ("sourceBinding", ← field run "sourceBinding")]

/-- Stages artifacts, imports in isolated modes, writes a content-addressed bundle
    and publishes by a final directory rename. Attempt sidecars stay external. -/
unsafe def run (requestPath outPath : System.FilePath) : IO Unit := do
  let stamp ← IO.monoMsNow
  let attemptId := Canon.sha256 (← IO.getRandomBytes 32)
  let startPath := System.FilePath.mk (outPath.toString ++ ".attempt-start.json")
  let requestSidecar := System.FilePath.mk (outPath.toString ++ ".request.json")
  let receiptPath := System.FilePath.mk (outPath.toString ++ ".receipt.json")
  let failurePath := System.FilePath.mk (outPath.toString ++ ".failure.json")
  let stage := System.FilePath.mk (outPath.toString ++ ".stage-" ++ attemptId)
  let prior ← capturePrevious outPath
  let start := obj [("schema", toJson "lakeport.context.attempt.v1"),
    ("attemptId", toJson attemptId), ("rawRequestHash", Json.null),
    ("requestId", Json.null), ("expectedEnv", Json.null), ("status", toJson "started")]
  writeSidecar startPath (← enc start).toUTF8
  try
    archiveCaptured outPath prior.1 prior.2
    if (← existsNoFollow failurePath) then IO.FS.removeFile failurePath
    let rawRequest ← IO.FS.readBinFile requestPath
    let request ← fromExcept <| Canon.parseBytes rawRequest
    let requestId ← hash "request" request
    let start := obj [("schema", toJson "lakeport.context.attempt.v1"),
      ("attemptId", toJson attemptId), ("rawRequestHash", toJson (Canon.sha256 rawRequest)),
      ("requestId", toJson requestId), ("expectedEnv", ← field request "expectedEnv"),
      ("status", toJson "started")]
    writeSidecar startPath (← enc start).toUTF8
    writeSidecar requestSidecar rawRequest
    unless !(← existsNoFollow outPath) do throw <| IO.userError "output already exists"
    let (_, roots, dims, limits, mode) ← requestInfo request
    validatePinShapes (optional request "pinnedBoundaries")
    let deadline := stamp + limits.wallMilliseconds
    if (← IO.monoMsNow) >= deadline then throw <| IO.userError "export wall limit exceeded"
    unless !(← existsNoFollow stage) do throw <| IO.userError "staging path exists"
    IO.FS.createDirAll stage
    let (staged, _) ← stagedRequest request (stage / "inputs") limits.inputBytes deadline
    if (← IO.monoMsNow) >= deadline then throw <| IO.userError "export wall limit exceeded"
    let stagedPath := stage / "request.json"
    IO.FS.writeBinFile stagedPath (← enc staged).toUTF8
    let self ← IO.appPath
    let exe := (self.parent.getD (System.FilePath.mk ".")) / "lakeport-context-import"
    let mut recorded : Json := Json.null
    let mut recordedRecords : Array (Json × String) := #[]
    if mode == "recorded" then
      recorded ← importWorker exe stagedPath "recorded" (stage / "recorded.json") deadline
      let (rr, _) ← recordPairs recorded
      recordedRecords := rr
    let mut restrictedRequest := staged
    if mode == "recorded" then
      let mut extras := #[]
      for x in (← array recorded "executionRecords") do
        let replacement ← field x "replacement"
        if replacement != Json.null then extras := extras.push replacement
      restrictedRequest := Json.obj ((← fromExcept staged.getObj?).insert "extraRoots" (toJson extras))
    let restrictedPath := stage / "restricted-request.json"
    IO.FS.writeBinFile restrictedPath (← enc restrictedRequest).toUTF8
    let restricted ← importWorker exe restrictedPath "restricted" (stage / "restricted.json") deadline
    let (allRecords, allStrings) ← recordPairs restricted
    if mode == "recorded" then
      unless allRecords.size == recordedRecords.size do
        throw <| IO.userError "restricted/recorded reached-name count differs"
      for (r, _) in allRecords do
        let n ← recName r
        let some (other, _) := recordedRecords.find? (fun x =>
          (Codec.nameFromJson ((x.1.getObjVal? "name").toOption.getD Json.null)).toOption == some n) |
          throw <| IO.userError s!"recorded run missing reached declaration {n}"
        unless (← field r "statementId") == (← field other "statementId") &&
            (← field r "bodyId") == (← field other "bodyId") do
          throw <| IO.userError s!"restricted/recorded identity mismatch: {n}"
    unless (← array restricted "missingRoots").isEmpty do
      throw <| IO.userError "retrievalMissing: requested root absent from private import"
    if (← IO.monoMsNow) >= deadline then throw <| IO.userError "export wall limit exceeded"
    let (envID, envPayload) ← envIdentity request restricted
    let expected ← field request "expectedEnv"
    if expected != Json.null then
      unless (← fromExcept expected.getStr?) == envID do
        throw <| IO.userError s!"expectedEnv mismatch: actual {envID}"
    let mut dimensionResults := #[]
    let executionRecords ← if mode == "recorded" then field recorded "executionRecords"
      else pure (toJson (#[] : Array Json))
    let execution := obj [("schema", toJson "lakeport.context.execution.v1"),
      ("coverage", toJson (if mode == "recorded" then "recorded" else "unknown")),
      ("unsupportedKinds", toJson (["sourcePartial", "csimp", "init", "export", "noncomputable", "inline", "specialize", "builtins"] : List String)),
      ("callbackTargets", toJson "unknown"), ("foreignCorrespondence", toJson "unknown"),
      ("sourceBinding", toJson "unknown"), ("freshness", toJson "unknown"),
      ("kernelReplay", toJson "notPerformed"), ("logicalDependsOnExecution", toJson "unknown"),
      ("sorry", toJson "unknown"),
      ("records", executionRecords)]
    for d in dims do
      let result ← fromExcept <| Graph.traverse allRecords roots d limits
        (if d == .execution then execution else Json.null)
        (optional request "pinnedBoundaries") (optional request "edgeKinds")
        (← string request "backend")
      let status ← string result "status"
      if status == "boundedFailure" || status == "retrievalMissing" then
        throw <| IO.userError s!"dimension {d.label}: {status}"
      dimensionResults := dimensionResults.push result
    let mut appliedPins : Array Json := #[]
    let mut hasCut := false
    for result in dimensionResults do
      let status ← string result "status"
      unless status == "complete" || status == "completeModuloPinnedBoundary" do
        hasCut := true
      for pin in (← array result "boundaries") do
        let n ← fromExcept <| Codec.nameFromJson (← field pin "name")
        unless appliedPins.any (fun p =>
            (Codec.nameFromJson ((p.getObjVal? "name").toOption.getD Json.null)).toOption == some n) do
          appliedPins := appliedPins.push pin
    validateBoundaryArtifacts request allRecords appliedPins
    let pins := optional request "pinnedBoundaries"
    if pins != Json.null && !hasCut then
      for pin in (← fromExcept pins.getArr?) do
        let n ← fromExcept <| Codec.nameFromJson (← field pin "name")
        unless appliedPins.any (fun p =>
            (Codec.nameFromJson ((p.getObjVal? "name").toOption.getD Json.null)).toOption == some n) do
          throw <| IO.userError "unused pinned boundary across complete dimensions"
    -- Compare the same declaration relation as collectAxioms, using the
    -- uncached, extension-independent restricted worker walk. The Graph
    -- dimension uses a broader structural relation and remains separate.
    let mut axiomComparison := #[]
    if mode == "recorded" then
      let ownPairs ← array restricted "ownCollectorAxioms"
      let metadataPairs ← array recorded "recordedAxioms"
      unless ownPairs.size == metadataPairs.size do
        throw <| IO.userError "axiom comparison root count mismatch"
      for pair in ownPairs do
        let xs ← fromExcept pair.getArr?
        let root ← fromExcept <| Codec.nameFromJson xs[0]!
        let some metadataPair := metadataPairs.find? (fun p =>
          (p.getArr?).toOption.bind (·[0]?) == some xs[0]!) |
          throw <| IO.userError "recorded axiom root absent"
        let ms ← fromExcept metadataPair.getArr?
        let status ← if xs[1]! == Json.null || ms[1]! == Json.null then
          pure "notCompared"
        else do
          let ownNames ← fromExcept xs[1]!.getArr?
          let metaNames ← fromExcept ms[1]!.getArr?
          let a := (ownNames.map (fun j => (Canon.encode j).toOption.getD "")).qsort (· < ·)
          let b := (metaNames.map (fun j => (Canon.encode j).toOption.getD "")).qsort (· < ·)
          unless a == b do throw <| IO.userError s!"own/recorded axiom disagreement: {root}"
          pure "equal"
        axiomComparison := axiomComparison.push <| obj [("root", xs[0]!),
          ("status", toJson status), ("own", xs[1]!), ("recorded", ms[1]!)]
    let bundle := stage / "bundle"
    IO.FS.createDirAll bundle
    let chosen ← reached dimensionResults
    for key in ["ambiguousNames", "structuralProviderMismatch"] do
      for j in (← array restricted key) do
        let n ← fromExcept <| Codec.nameFromJson j
        if chosen.contains n then throw <| IO.userError s!"reached declaration has {key}: {n}"
    let mut entries := #[]
    let mut chosenRecords := #[]
    for (r, _) in allRecords do
      let n ← recName r
      if chosen.contains n then
        chosenRecords := chosenRecords.push r
        let filename := "records/" ++ (← hash "name" (Codec.nameToJson n)) ++ ".json"
        entries := entries.push (← writeFile bundle filename (← enc r).toUTF8)
    let mut chosenStrings : Array (String × String) := #[]
    for r in chosenRecords do
      for pair in (← fromExcept <| Codec.referencedStrings r allStrings) do
        unless chosenStrings.any (fun x => x.1 == pair.1) do
          chosenStrings := chosenStrings.push pair
    for (h, s) in chosenStrings do
      entries := entries.push (← writeFile bundle ("strings/" ++ h) s.toUTF8)
    for d in dimensionResults do
      let label ← string d "dimension"
      entries := entries.push (← writeFile bundle ("dimensions/" ++ label ++ ".json") (← enc d).toUTF8)
    entries := entries.push (← writeFile bundle "ext/execution.v1.json" (← enc execution).toUTF8)
    entries := entries.qsort (fun a b =>
      ((a.getObjValAs? String "path").toOption.getD "") < ((b.getObjValAs? String "path").toOption.getD ""))
    let restrictedSummary ← runSummary restricted (toJson axiomComparison)
    let mut runSummaries := #[restrictedSummary]
    if mode == "recorded" then runSummaries := runSummaries.push (← runSummary recorded)
    let manifest := obj [("schema", toJson "lakeport.context.bundle.v1"),
      ("envID", toJson envID), ("requestId", toJson requestId),
      ("exporter", obj [("tool", toJson "lakeport-context-export"),
        ("schema", toJson "lakeport.context.exporter.v1"),
        ("toolchain", toJson "lean-4.35.0"), ("environmentIdentity", envPayload)]),
      ("runs", toJson runSummaries),
      ("files", toJson entries), ("roots", ← field request "roots"),
      ("dimensions", toJson (dims.map Graph.Dimension.label))]
    let manifestBytes := (← enc manifest).toUTF8
    let bytes := entries.foldl (fun total e => total +
      (Canon.natString ((e.getObjValAs? String "bytes").toOption.getD "0")).toOption.getD 0) manifestBytes.size
    if bytes > limits.outputBytes then
      throw <| IO.userError s!"output byte limit exceeded: required {bytes} > {limits.outputBytes}"
    IO.FS.writeBinFile (bundle / "manifest.json") manifestBytes
    Bundle.verifyStaged bundle request
    if (← IO.monoMsNow) >= deadline then throw <| IO.userError "export wall limit exceeded"
    -- Rehash original and staged inputs before publication.
    let original ← array request "artifacts"
    let stagedArts ← array staged "artifacts"
    for i in [:original.size] do
      let originalParts ← array original[i]! "parts"
      let stagedParts ← array stagedArts[i]! "parts"
      for j in [:originalParts.size] do
        let p := originalParts[j]!
        let h ← string p "sha256"
        unless Canon.sha256 (← IO.FS.readBinFile (← sourcePath p)) == h &&
            Canon.sha256 (← IO.FS.readBinFile (← sourcePath stagedParts[j]!)) == h do
          throw <| IO.userError "artifact mutated during export"
    unless !(← existsNoFollow outPath) do throw <| IO.userError "output appeared during export"
    if (← IO.monoMsNow) >= deadline then throw <| IO.userError "export wall limit exceeded"
    IO.FS.rename bundle outPath
    let receipt := obj [("schema", toJson "lakeport.context.receipt.v1"),
      ("attemptId", toJson attemptId), ("requestId", toJson requestId),
      ("manifestSha256", toJson (Canon.sha256 manifestBytes)),
      ("envID", toJson envID), ("status", toJson "complete")]
    writeSidecar receiptPath (← enc receipt).toUTF8
    cleanup stage
  catch e =>
    let failure := obj [("schema", toJson "lakeport.context.failure.v1"),
      ("attemptId", toJson attemptId), ("status", toJson "failed"),
      ("error", toJson (toString e))]
    writeSidecar failurePath (← enc failure).toUTF8
    cleanup stage
    throw e

end Lakeport.Context.Export
