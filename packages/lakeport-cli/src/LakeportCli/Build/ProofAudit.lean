import Lean
import Lean.Data.Json
import LakeportCli.Ffi
import LakeportCli.Types
import LakeportCli.Toolchain

namespace LakeportCli.Build.ProofAudit

open Lean

/-- Canonical proof-admission policy identifier bound into local stamps, shared cache keys,
    and build/check manifests. Bump whenever allowed-axiom, artifact-digest, or inspection
    semantics change. -/
def admissionPolicyId : String := "lakeport-proof-admission/2"

/-- Subprocess JSON response envelope schema for `lakeport __proof-audit`. -/
def auditSubprocessSchema : String := "lakeport-proof-audit-response/2"

/-- Explicit importer/visibility configuration recorded in every admission receipt.
    `importAll := true` + `setExporting false` loads private bodies (including split `module`
    `.olean.private` companions) while `loadExts := false` avoids executing user initializers. -/
def admissionImportMode : String := "importAll=true,loadExts=false,setExporting=false"

/-- Machine-readable trust-boundary identifier for cached admission JSON receipts.
    Local/shared cache receipts are unsigned JSON integrity bindings, NOT cryptographic
    kernel certificates. -/
def admissionTrustBoundary : String :=
  "unsigned_local_cache_receipt_not_cryptographic_certificate"

/-- Human-readable trust-boundary statement recorded in build/check manifests. -/
def admissionTrustBoundaryNote : String :=
  "Compiled .olean (+ split-module .olean.private/.olean.server/.ir/.ir.sig companions) transitive kernel-environment axiom closure verified under pinned Lean 4.35 with loadExts=false (no user initializers run). Local/shared admission JSON receipts bind source, dependency cache key, runtime base, .olean, split companions, and generated .c SHA-256 digests against accidental drift, stale stamps, and single-artifact tampering, but are unsigned local JSON (NOT cryptographic kernel certificates) and do not defend against a same-UID adversary who rewrites both artifacts and receipts; Lean compiler/kernel soundness, audited @[extern]/C/JS/host FFI implementations, and OS/hardware remain outside pure Lean proof."

/-- Strict default logical axiom whitelist: standard Lean 4 logic only (`propext`,
    `Classical.choice`, `Quot.sound`). Disallows `sorryAx`, custom `axiom`s, `native_decide`
    native axioms (`._native.native_decide.ax_*`), `Lean.ofReduceBool`, and `Lean.trustCompiler`. -/
def allowedStandardAxioms : Array Name := #[``propext, ``Classical.choice, ``Quot.sound]

def allowedStandardAxiomNames : Array String :=
  allowedStandardAxioms.map (·.toString)

def isSha256Hex (s : String) : Bool :=
  s.length == 64 && s.toList.all fun c =>
    ('0' <= c && c <= '9') || ('a' <= c && c <= 'f')

/-- Canonical sorted list of Lean 4.35 split-`module` companion artifacts next to `<stem>.olean`. -/
def companionArtifactPaths (olean : System.FilePath) : Array (String × System.FilePath) := #[
  ("ir",            olean.withExtension "ir"),
  ("ir.sig",        olean.withExtension "ir.sig"),
  ("olean.private", System.FilePath.mk (olean.toString ++ ".private")),
  ("olean.server",  System.FilePath.mk (olean.toString ++ ".server"))
]

/-- Exact on-disk SHA-256 digest inventory for a compiled Lean module's `.olean`,
    split-module companions (all 4 for `module` files, 0 for non-split files), and
    generated `.c` output (empty when `proofOnly = true`). -/
structure ModuleArtifactDigests where
  oleanSha256      : String
  splitModule      : Bool
  companionsSha256 : Array (String × String) := #[]
  proofOnly        : Bool := false
  cSha256          : String := ""
  deriving Repr, Inhabited, BEq

def ModuleArtifactDigests.companionsJson (d : ModuleArtifactDigests) : Lean.Json :=
  Lean.Json.mkObj (d.companionsSha256.toList.map fun (k, v) => (k, .str v))

/-- Inspect and SHA-256-hash a compiled module's `.olean`, all split-module companions, and
    optional generated `.c` file on disk. Fails closed on missing `.olean`, missing `.c`
    (when `!proofOnly`), or partial/stray split-module companion sets (neither 0 nor all 4). -/
def collectModuleArtifactDigests
    (olean cfile : System.FilePath)
    (proofOnly : Bool) : IO (Except String ModuleArtifactDigests) := do
  if !(← olean.pathExists) then
    return .error s!"missing compiled .olean artifact: {olean}"
  let oleanSha ← try Ffi.sha256File olean.toString catch e =>
    return .error s!"failed hashing .olean artifact {olean}: {e}"
  if !isSha256Hex oleanSha then
    return .error s!"invalid SHA-256 digest for .olean artifact: {olean}"
  let companions := companionArtifactPaths olean
  let mut present : Array (String × String) := #[]
  for (key, path) in companions do
    if ← path.pathExists then
      let sha ← try Ffi.sha256File path.toString catch e =>
        return .error s!"failed hashing companion artifact {path}: {e}"
      if !isSha256Hex sha then
        return .error s!"invalid SHA-256 digest for companion artifact: {path}"
      present := present.push (key, sha)
  if present.size != 0 && present.size != companions.size then
    return .error s!"incomplete or stray split-module companions ({present.size}/{companions.size} present) for {olean}"
  let splitModule := present.size == companions.size
  let cSha ←
    if proofOnly then
      pure ""
    else
      if !(← cfile.pathExists) then
        return .error s!"missing generated .c artifact: {cfile}"
      let sha ← try Ffi.sha256File cfile.toString catch e =>
        return .error s!"failed hashing generated .c artifact {cfile}: {e}"
      if !isSha256Hex sha then
        return .error s!"invalid SHA-256 digest for generated .c artifact: {cfile}"
      pure sha
  return .ok {
    oleanSha256 := oleanSha
    splitModule
    companionsSha256 := present
    proofOnly
    cSha256 := cSha
  }

structure DeclAuditViolation where
  declName : String
  nonStandardAxioms : Array String
  missingConstants : Array String
  deriving Repr, Inhabited

structure ModuleAuditRecord where
  moduleName : String
  checkedConstants : Nat
  observedStandardAxioms : Array String
  violations : Array DeclAuditViolation
  missingModule : Bool := false
  deriving Repr, Inhabited

def ModuleAuditRecord.isAdmitted (r : ModuleAuditRecord) : Bool :=
  !r.missingModule && r.violations.isEmpty

private structure ConstSummary where
  stdAxioms : Array Name := #[]
  nonStdAxioms : Array Name := #[]
  missingConsts : Array Name := #[]
  deriving Inhabited

private def pushUniqueName (arr : Array Name) (n : Name) : Array Name :=
  if arr.contains n then arr else arr.push n

private def mergeSummary (dst src : ConstSummary) : ConstSummary :=
  {
    stdAxioms := src.stdAxioms.foldl pushUniqueName dst.stdAxioms
    nonStdAxioms := src.nonStdAxioms.foldl pushUniqueName dst.nonStdAxioms
    missingConsts := src.missingConsts.foldl pushUniqueName dst.missingConsts
  }

private structure TarjanState where
  memo : Std.HashMap Name ConstSummary := {}
  index : Std.HashMap Name Nat := {}
  lowlink : Std.HashMap Name Nat := {}
  onStack : NameSet := {}
  stack : Array Name := #[]
  localSummary : Std.HashMap Name ConstSummary := {}
  nextIdx : Nat := 0

/-- Linear `O(V + E)` Tarjan SCC transitive axiom traversal over the kernel environment
    (`env.checked.get`). Does not rely on extension-cached axiom tables (`loadExts := false`)
    and treats unavailable constant lookups as explicit missing-constant frontiers rather than
    silently clean. Because Lean inductive types, constructors, and mutual definitions form
    strongly connected components (cycles), collapsing each SCC at its root (`low == idx`)
    simultaneously prevents cycle-truncated memo poisoning AND guarantees every constant is
    visited at most once.
    Legitimate `@[extern ...]` declarations are `.opaqueInfo` whose bodies only use standard
    Lean primitives (`Inhabited.default` / `Classical.choice` at most), preserving audited host
    FFI boundaries while still catching `sorry`/custom axioms inside opaque bodies. -/
private partial def tarjanDfs (env : Environment) (c : Name) : StateRefT TarjanState IO Unit := do
  if (← get).memo.contains c then
    return ()
  let idx ← modifyGet fun s =>
    (s.nextIdx, { s with
      nextIdx := s.nextIdx + 1
      index := s.index.insert c s.nextIdx
      lowlink := s.lowlink.insert c s.nextIdx
      onStack := s.onStack.insert c
      stack := s.stack.push c
    })
  let mut acc : ConstSummary := {}
  let mut deps : Array Name := #[]
  let pushExprDeps (e : Expr) (ds : Array Name) : Array Name :=
    e.getUsedConstants.foldl (fun a d => a.push d) ds
  match env.checked.get.find? c with
  | none =>
    acc := { acc with missingConsts := pushUniqueName acc.missingConsts c }
  | some (.axiomInfo v) =>
    if allowedStandardAxioms.contains c then
      acc := { acc with stdAxioms := pushUniqueName acc.stdAxioms c }
    else
      acc := { acc with nonStdAxioms := pushUniqueName acc.nonStdAxioms c }
    deps := pushExprDeps v.type deps
  | some (.defnInfo v) =>
    deps := pushExprDeps v.type deps
    deps := pushExprDeps v.value deps
  | some (.thmInfo v) =>
    deps := pushExprDeps v.type deps
    deps := pushExprDeps v.value deps
  | some (.opaqueInfo v) =>
    deps := pushExprDeps v.type deps
    deps := pushExprDeps v.value deps
  | some (.quotInfo _) =>
    pure ()
  | some (.ctorInfo v) =>
    deps := pushExprDeps v.type deps
  | some (.recInfo v) =>
    deps := pushExprDeps v.type deps
    for r in v.rules do
      deps := pushExprDeps r.rhs deps
  | some (.inductInfo v) =>
    deps := pushExprDeps v.type deps
    for ctor in v.ctors do
      deps := deps.push ctor
  let mut low := idx
  for d in deps do
    if let some cached := (← get).memo.get? d then
      acc := mergeSummary acc cached
    else if !((← get).index.contains d) then
      tarjanDfs env d
      let dLow := (← get).lowlink.getD d idx
      if dLow < low then
        low := dLow
      if let some cached := (← get).memo.get? d then
        acc := mergeSummary acc cached
    else if (← get).onStack.contains d then
      let dIdx := (← get).index.getD d idx
      if dIdx < low then
        low := dIdx
  modify fun s => { s with
    lowlink := s.lowlink.insert c low
    localSummary := s.localSummary.insert c acc
  }
  if low == idx then
    let mut members : Array Name := #[]
    let mut sccSummary : ConstSummary := {}
    let mut done := false
    while !done do
      let top? ← modifyGet fun s =>
        match s.stack.back? with
        | none => (none, s)
        | some u =>
          let uSum := s.localSummary.getD u {}
          (some (u, uSum), { s with
            stack := s.stack.pop
            onStack := s.onStack.erase u
            localSummary := s.localSummary.erase u
          })
      match top? with
      | none => done := true
      | some (u, uSum) =>
        members := members.push u
        sccSummary := mergeSummary sccSummary uSum
        if u == c then
          done := true
    modify fun s =>
      let memo' := members.foldl (fun m u => m.insert u sccSummary) s.memo
      { s with memo := memo' }

private def collectConstSummary (env : Environment) (c : Name) : StateRefT TarjanState IO ConstSummary := do
  tarjanDfs env c
  return (← get).memo.getD c {}

def DeclAuditViolation.toJson (v : DeclAuditViolation) : Lean.Json :=
  Lean.Json.mkObj [
    ("decl_name", .str v.declName),
    ("non_standard_axioms", .arr (v.nonStandardAxioms.map Lean.Json.str)),
    ("missing_constants", .arr (v.missingConstants.map Lean.Json.str))
  ]

def DeclAuditViolation.fromJson? (j : Lean.Json) : Except String DeclAuditViolation := do
  let declName ← j.getObjValAs? String "decl_name"
  let nonStandardAxioms ← j.getObjValAs? (Array String) "non_standard_axioms"
  let missingConstants ← j.getObjValAs? (Array String) "missing_constants"
  return { declName, nonStandardAxioms, missingConstants }

def ModuleAuditRecord.toJson (r : ModuleAuditRecord) : Lean.Json :=
  Lean.Json.mkObj [
    ("module_name", .str r.moduleName),
    ("checked_constants", .num r.checkedConstants),
    ("observed_standard_axioms", .arr (r.observedStandardAxioms.map Lean.Json.str)),
    ("violations", .arr (r.violations.map DeclAuditViolation.toJson)),
    ("missing_module", .bool r.missingModule)
  ]

def ModuleAuditRecord.fromJson? (j : Lean.Json) : Except String ModuleAuditRecord := do
  let moduleName ← j.getObjValAs? String "module_name"
  let checkedConstants ← j.getObjValAs? Nat "checked_constants"
  let observedStandardAxioms ← j.getObjValAs? (Array String) "observed_standard_axioms"
  let missingModule ← j.getObjValAs? Bool "missing_module"
  let violArr ← match j.getObjVal? "violations" with
    | .ok (.arr xs) => pure xs
    | .ok _ => throw "violations must be a JSON array"
    | .error e => throw e
  let mut violations : Array DeclAuditViolation := #[]
  for x in violArr do
    violations := violations.push (← DeclAuditViolation.fromJson? x)
  return { moduleName, checkedConstants, observedStandardAxioms, violations, missingModule }

/-- In-process `.olean` audit implementation. Note that `Lean.importModules` maps `.olean`
    compacted regions into the current process address space and Lean's GC does not automatically
    unmap them (`CompactedRegion` has no reference counts). Long-lived processes (`lakeport build`,
    `lakeport dev`, `lakeport test --framework`) MUST invoke this via `auditCompiledModules`, which
    executes it in a short-lived `lakeport __proof-audit` child process so the OS kernel reclaims
    100% of mapped regions and kernel environment heap on exit. -/
def auditCompiledModulesInProcess
    (oleanDir : System.FilePath)
    (moduleNames : Array String)
    (toolchainLibLean : System.FilePath := Toolchain.libLeanDir)
    (extraOleanDirs : Array System.FilePath := #[]) :
    IO (Except String (Array ModuleAuditRecord)) := do
  if moduleNames.isEmpty then
    return .ok #[]
  let prevSearchPath ← Lean.searchPathRef.get
  try
    Lean.searchPathRef.set ([oleanDir] ++ extraOleanDirs.toList ++ [toolchainLibLean])
    let imports : Array Import := moduleNames.map fun m => { module := m.toName, importAll := true }
    let env0 ← importModules imports {} (loadExts := false)
    let env := env0.setExporting false
    let records ← (do
      let mut records : Array ModuleAuditRecord := #[]
      for modStr in moduleNames do
        let modName := modStr.toName
        match env.getModuleIdx? modName with
        | none =>
          records := records.push {
            moduleName := modStr
            checkedConstants := 0
            observedStandardAxioms := #[]
            violations := #[]
            missingModule := true
          }
        | some idx =>
          let modData := env.header.moduleData[idx.toNat]!
          let mut stdSeen : Array String := #[]
          let mut violations : Array DeclAuditViolation := #[]
          for cName in modData.constNames do
            let summary ← collectConstSummary env cName
            for ax in summary.stdAxioms do
              let axStr := ax.toString
              if !stdSeen.contains axStr then
                stdSeen := stdSeen.push axStr
            if !summary.nonStdAxioms.isEmpty || !summary.missingConsts.isEmpty then
              let badAxs := Toolchain.sortByteOrder (summary.nonStdAxioms.map (·.toString))
              let missCs := Toolchain.sortByteOrder (summary.missingConsts.map (·.toString))
              violations := violations.push {
                declName := cName.toString
                nonStandardAxioms := badAxs
                missingConstants := missCs
              }
          let sortedViolations := violations.qsort fun a b => Toolchain.byteLt a.declName b.declName
          records := records.push {
            moduleName := modStr
            checkedConstants := modData.constNames.size
            observedStandardAxioms := Toolchain.sortByteOrder stdSeen
            violations := sortedViolations
            missingModule := false
          }
      return records
    : StateRefT TarjanState IO (Array ModuleAuditRecord)).run' {}
    Lean.searchPathRef.set prevSearchPath
    return .ok records
  catch e =>
    Lean.searchPathRef.set prevSearchPath
    return .error s!"proof-admission .olean audit failed: {e}"

/-- Structured JSON response envelope emitted by `lakeport __proof-audit`. -/
def mkAuditResponseEnvelope (moduleNames : Array String) (records : Array ModuleAuditRecord) : Lean.Json :=
  Lean.Json.mkObj [
    ("schema", .str auditSubprocessSchema),
    ("policy", .str admissionPolicyId),
    ("import_mode", .str admissionImportMode),
    ("allowed_axioms", .arr (allowedStandardAxiomNames.map Lean.Json.str)),
    ("modules", .arr (moduleNames.map Lean.Json.str)),
    ("records", .arr (records.map ModuleAuditRecord.toJson))
  ]

/-- Parse and strictly validate a `lakeport __proof-audit` response envelope against the exact
    requested `moduleNames` list, policy, import mode, and allowed-axiom whitelist. -/
def parseAuditResponseEnvelope
    (rawStdout : String)
    (expectedModules : Array String) : Except String (Array ModuleAuditRecord) := do
  let parsed ← match Lean.Json.parse rawStdout.trimAscii.toString with
    | .ok j => pure j
    | .error e => throw s!"proof-admission subprocess returned invalid JSON: {e}"
  let schema ← match parsed.getObjValAs? String "schema" with
    | .ok s => pure s
    | .error _ => throw "proof-admission subprocess response missing schema envelope"
  if schema != auditSubprocessSchema then
    throw s!"proof-admission subprocess schema mismatch: got {schema}, expected {auditSubprocessSchema}"
  if (parsed.getObjValAs? String "policy").toOption != some admissionPolicyId then
    throw "proof-admission subprocess policy mismatch"
  if (parsed.getObjValAs? String "import_mode").toOption != some admissionImportMode then
    throw "proof-admission subprocess import_mode mismatch"
  if (parsed.getObjValAs? (Array String) "allowed_axioms").toOption != some allowedStandardAxiomNames then
    throw "proof-admission subprocess allowed_axioms mismatch"
  if (parsed.getObjValAs? (Array String) "modules").toOption != some expectedModules then
    throw "proof-admission subprocess modules list mismatch"
  let recArr ← match parsed.getObjVal? "records" with
    | .ok (.arr xs) => pure xs
    | _ => throw "proof-admission subprocess response missing records array"
  if recArr.size != expectedModules.size then
    throw s!"proof-admission subprocess returned {recArr.size} record(s) for {expectedModules.size} requested module(s)"
  let mut records : Array ModuleAuditRecord := #[]
  for i in [0:recArr.size] do
    let r ← match ModuleAuditRecord.fromJson? recArr[i]! with
      | .ok r => pure r
      | .error e => throw s!"proof-admission subprocess returned malformed record: {e}"
    if r.moduleName != expectedModules[i]! then
      throw s!"proof-admission subprocess record mismatch at index {i}: got {r.moduleName}, expected {expectedModules[i]!}"
    records := records.push r
  return records

/-- Internal CLI subcommand `lakeport __proof-audit <oleanDir> <toolchainLibLean> <mod1> ...`.
    Runs the `.olean` kernel axiom audit in an isolated short-lived process and exits immediately
    so the OS reclaims all compacted regions and kernel environment allocations. -/
def runAuditSubcommand (args : List String) : IO UInt32 := do
  match args with
  | oleanDirArg :: tcLib :: modNames =>
    let mods := modNames.toArray
    let parsedDirs := System.SearchPath.parse oleanDirArg
    let (primaryDir, extraDirs) := match parsedDirs with
      | [] => (System.FilePath.mk oleanDirArg, #[])
      | d :: rest => (d, rest.toArray)
    match ← auditCompiledModulesInProcess primaryDir mods (System.FilePath.mk tcLib) extraDirs with
    | .ok records =>
      IO.println (mkAuditResponseEnvelope mods records).compress
      return 0
    | .error msg =>
      IO.eprintln msg
      return 1
  | _ =>
    IO.eprintln "lakeport __proof-audit: expected <oleanDir> <toolchainLibLean> [module ...]"
    return 2

/-- Execute `lakeport __proof-audit` using an explicit executable path with fail-closed spawn
    handling, sanitized environment, bounded wall-clock timeout (when `/usr/bin/timeout` exists),
    and strict JSON envelope + exact module-set verification. -/
def auditCompiledModulesWithExe
    (exePath : System.FilePath)
    (oleanDir : System.FilePath)
    (moduleNames : Array String)
    (toolchainLibLean : System.FilePath := Toolchain.libLeanDir)
    (timeoutSecs : Nat := 180)
    (extraOleanDirs : Array System.FilePath := #[]) :
    IO (Except String (Array ModuleAuditRecord)) := do
  if moduleNames.isEmpty then
    return .ok #[]
  let tmpDir ← try
    let td ← Toolchain.getTaskDir
    let d := td / "tmp"
    IO.FS.createDirAll d
    pure (some d.toString)
  catch e =>
    return .error s!"proof-admission disk-backed task/tmp preflight failed: {e}"
  let childEnv : Array (String × Option String) := #[
    ("LD_PRELOAD", none),
    ("LD_AUDIT", none),
    ("LEAN_SYSROOT", none),
    ("LAKEPORT_PROOF_AUDIT_IN_PROCESS", none),
    ("TMPDIR", tmpDir),
    ("TEMP", tmpDir),
    ("TMP", tmpDir)
  ]
  let oleanSearchArg :=
    if extraOleanDirs.isEmpty then oleanDir.toString
    else System.SearchPath.toString ([oleanDir] ++ extraOleanDirs.toList)
  let timeoutBin : System.FilePath := "/usr/bin/timeout"
  let useTimeout ← try timeoutBin.pathExists catch _ => pure false
  let (cmd, args) :=
    if useTimeout && timeoutSecs > 0 then
      (timeoutBin.toString,
       #["--kill-after=5s", s!"{timeoutSecs}s", exePath.toString,
         "__proof-audit", oleanSearchArg, toolchainLibLean.toString] ++ moduleNames)
    else
      (exePath.toString,
       #["__proof-audit", oleanSearchArg, toolchainLibLean.toString] ++ moduleNames)
  let res ← try
    IO.Process.output { cmd, args, env := childEnv }
  catch e =>
    return .error s!"proof-admission subprocess spawn failed ({exePath}): {e}"
  if res.exitCode != 0 then
    let stderrTrim := res.stderr.trimAscii.toString
    let stdoutTrim := res.stdout.trimAscii.toString
    let detail := if !stderrTrim.isEmpty then stderrTrim else stdoutTrim
    return .error s!"proof-admission subprocess failed (exit {res.exitCode}): {detail}"
  return parseAuditResponseEnvelope res.stdout moduleNames

/-- Audit compiled `.olean` (and `.olean.private` for split modules) files in `oleanDir` for
    every module in `moduleNames` by loading them into Lean 4.35's environment with
    `importAll := true`, `loadExts := false`, `setExporting false`, and traversing the full
    transitive kernel-environment axiom closure of every constant in each module.
    Executes in a short-lived `lakeport __proof-audit` child process (after all batch `lean`
    workers have settled) so `.olean` compacted regions never accumulate RSS in the parent CLI. -/
def auditCompiledModules
    (oleanDir : System.FilePath)
    (moduleNames : Array String)
    (toolchainLibLean : System.FilePath := Toolchain.libLeanDir)
    (extraOleanDirs : Array System.FilePath := #[]) :
    IO (Except String (Array ModuleAuditRecord)) := do
  if moduleNames.isEmpty then
    return .ok #[]
  let forceInProc := ((← IO.getEnv "LAKEPORT_PROOF_AUDIT_IN_PROCESS").getD "") == "1"
  let selfExe ← try
    IO.appPath
  catch e =>
    return .error s!"proof-admission failed resolving CLI executable path: {e}"
  let isLeanInterpreter := selfExe.fileName == some "lean" || selfExe.fileName == some "lean.exe"
  if forceInProc || isLeanInterpreter then
    return ← auditCompiledModulesInProcess oleanDir moduleNames toolchainLibLean extraOleanDirs
  auditCompiledModulesWithExe selfExe oleanDir moduleNames toolchainLibLean 180 extraOleanDirs

/-- Format a concise, deterministic diagnostic message for a failed module audit record. -/
def formatModuleViolation (rec : ModuleAuditRecord) : String := Id.run do
  if rec.missingModule then
    return s!"proof admission rejected module {rec.moduleName}: compiled .olean not loaded into kernel environment"
  let maxShown : Nat := 8
  let shown := rec.violations.toList.take maxShown
  let parts := shown.map fun v =>
    let axPart :=
      if v.nonStandardAxioms.isEmpty then ""
      else s!"disallowed axiom(s) [{", ".intercalate v.nonStandardAxioms.toList}]"
    let missPart :=
      if v.missingConstants.isEmpty then ""
      else s!"missing constant frontier [{", ".intercalate v.missingConstants.toList}]"
    let detail :=
      if !axPart.isEmpty && !missPart.isEmpty then axPart ++ "; " ++ missPart
      else axPart ++ missPart
    s!"{v.declName}: {detail}"
  let more :=
    if rec.violations.size > maxShown then
      s!" (+{rec.violations.size - maxShown} more declaration(s))"
    else ""
  return s!"proof admission rejected module {rec.moduleName} (policy {admissionPolicyId}, allowed axioms: propext, Classical.choice, Quot.sound): {"; ".intercalate parts}{more}"

/-- Construct a policy-, source-, dependency-, `.olean`-, split-companion-, and `.c`-hash-bound
    admission receipt JSON for an admitted module.
    Explicitly records `trust_boundary = unsigned_local_cache_receipt_not_cryptographic_certificate`. -/
def mkAdmissionReceiptJson
    (modName srcSha : String)
    (digests : ModuleArtifactDigests)
    (runtimeBaseSha cacheKey : String)
    (rec : ModuleAuditRecord) : Lean.Json :=
  Lean.Json.mkObj [
    ("schema", .str admissionPolicyId),
    ("policy", .str admissionPolicyId),
    ("trust_boundary", .str admissionTrustBoundary),
    ("allowed_axioms", .arr (allowedStandardAxiomNames.map Lean.Json.str)),
    ("import_mode", .str admissionImportMode),
    ("module", .str modName),
    ("ok", .bool rec.isAdmitted),
    ("source_sha256", .str srcSha),
    ("olean_sha256", .str digests.oleanSha256),
    ("split_module", .bool digests.splitModule),
    ("companions_sha256", digests.companionsJson),
    ("proof_only", .bool digests.proofOnly),
    ("c_sha256", .str digests.cSha256),
    ("runtime_base_sha256", .str runtimeBaseSha),
    ("cache_key", .str cacheKey),
    ("checked_constants", .num rec.checkedConstants),
    ("observed_standard_axioms", .arr (rec.observedStandardAxioms.map Lean.Json.str)),
    ("non_standard_axioms", .arr #[]),
    ("missing_constants", .arr #[])
  ]

/-- Verify that a stored admission receipt JSON (from a local stamp or shared cache entry)
    strictly matches the active admission policy, explicit unsigned-cache trust boundary,
    allowed-axiom whitelist, import mode, module name, source SHA-256, actual `.olean` SHA-256,
    exact split-module companion digests (`.olean.private`, `.olean.server`, `.ir`, `.ir.sig`),
    generated `.c` SHA-256 (when `!proofOnly`), runtime base SHA-256, and transitive dependency
    `cacheKey`, with zero non-standard axioms and zero missing frontiers. -/
def validateAdmissionReceiptJson
    (j : Lean.Json)
    (modName srcSha : String)
    (actual : ModuleArtifactDigests)
    (runtimeBaseSha cacheKey : String) : Bool :=
  let okSchema := (j.getObjValAs? String "schema").toOption == some admissionPolicyId
  let okPolicy := (j.getObjValAs? String "policy").toOption == some admissionPolicyId
  let okTrust := (j.getObjValAs? String "trust_boundary").toOption == some admissionTrustBoundary
  let okAllowed := (j.getObjValAs? (Array String) "allowed_axioms").toOption == some allowedStandardAxiomNames
  let okMode := (j.getObjValAs? String "import_mode").toOption == some admissionImportMode
  let okMod := (j.getObjValAs? String "module").toOption == some modName
  let okFlag := (j.getObjValAs? Bool "ok").toOption == some true
  let okSrc := (j.getObjValAs? String "source_sha256").toOption == some srcSha
  let okOlean := isSha256Hex actual.oleanSha256 &&
    (j.getObjValAs? String "olean_sha256").toOption == some actual.oleanSha256
  let okSplitShape :=
    if actual.splitModule then actual.companionsSha256.size == 4
    else actual.companionsSha256.isEmpty
  let okSplit := okSplitShape &&
    (j.getObjValAs? Bool "split_module").toOption == some actual.splitModule
  let okCompanions := match j.getObjVal? "companions_sha256" with
    | .ok (.obj kvs) =>
      kvs.toArray.size == actual.companionsSha256.size &&
      actual.companionsSha256.all fun (k, wantSha) =>
        isSha256Hex wantSha &&
        (Lean.Json.obj kvs |>.getObjValAs? String k).toOption == some wantSha
    | _ => false
  let okProofOnly := (j.getObjValAs? Bool "proof_only").toOption == some actual.proofOnly
  let okCSha :=
    if actual.proofOnly then
      actual.cSha256.isEmpty && (j.getObjValAs? String "c_sha256").toOption == some ""
    else
      isSha256Hex actual.cSha256 &&
      (j.getObjValAs? String "c_sha256").toOption == some actual.cSha256
  let okBase := (j.getObjValAs? String "runtime_base_sha256").toOption == some runtimeBaseSha
  let okKey := (j.getObjValAs? String "cache_key").toOption == some cacheKey
  let okConsts := (j.getObjValAs? Nat "checked_constants").toOption.isSome
  let okStd := (j.getObjValAs? (Array String) "observed_standard_axioms").toOption.isSome
  let okNonStd := (j.getObjValAs? (Array String) "non_standard_axioms").toOption == some #[]
  let okMissing := (j.getObjValAs? (Array String) "missing_constants").toOption == some #[]
  okSchema && okPolicy && okTrust && okAllowed && okMode && okMod && okFlag &&
    okSrc && okOlean && okSplit && okCompanions && okProofOnly && okCSha &&
    okBase && okKey && okConsts && okStd && okNonStd && okMissing

end LakeportCli.Build.ProofAudit
