import Lean
import Lean.Data.Json
import LakeportCli.Ffi
import LakeportCli.Types
import LakeportCli.Toolchain

namespace LakeportCli.Build.ProofAudit

open Lean

/-- Canonical proof-admission policy identifier bound into local stamps, shared cache keys,
    and build/check manifests. Bump whenever allowed-axiom or inspection semantics change. -/
def admissionPolicyId : String := "lakeport-proof-admission/1"

/-- Explicit importer/visibility configuration recorded in every admission receipt.
    `importAll := true` + `setExporting false` loads private bodies (including split `module`
    `.olean.private` companions) while `loadExts := false` avoids executing user initializers. -/
def admissionImportMode : String := "importAll=true,loadExts=false,setExporting=false"

/-- Strict default logical axiom whitelist: standard Lean 4 logic only (`propext`,
    `Classical.choice`, `Quot.sound`). Disallows `sorryAx`, custom `axiom`s, `native_decide`
    native axioms (`._native.native_decide.ax_*`), `Lean.ofReduceBool`, and `Lean.trustCompiler`. -/
def allowedStandardAxioms : Array Name := #[``propext, ``Classical.choice, ``Quot.sound]

def allowedStandardAxiomNames : Array String :=
  allowedStandardAxioms.map (·.toString)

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

/-- Memoized body-based transitive axiom traversal over the kernel environment (`env.checked.get`).
    Does not rely on extension-cached axiom tables (`loadExts := false`) and treats unavailable
    constant lookups as explicit missing-constant frontiers rather than silently clean.
    Legitimate `@[extern ...]` declarations are `.opaqueInfo` whose bodies only use standard
    Lean primitives (`Inhabited.default` / `Classical.choice` at most), preserving audited host
    FFI boundaries while still catching `sorry`/custom axioms inside opaque bodies. -/
private partial def collectConstSummary
    (env : Environment)
    (memo : IO.Ref (Std.HashMap Name ConstSummary))
    (inStack : NameSet)
    (c : Name) : IO ConstSummary := do
  if let some cached := (← memo.get).get? c then
    return cached
  if inStack.contains c then
    return {}
  let inStack' := inStack.insert c
  let mut acc : ConstSummary := {}
  let visitExpr (e : Expr) (cur : ConstSummary) : IO ConstSummary := do
    let mut s := cur
    for d in e.getUsedConstants do
      let sub ← collectConstSummary env memo inStack' d
      s := mergeSummary s sub
    return s
  match env.checked.get.find? c with
  | none =>
    acc := { acc with missingConsts := pushUniqueName acc.missingConsts c }
  | some (.axiomInfo v) =>
    if allowedStandardAxioms.contains c then
      acc := { acc with stdAxioms := pushUniqueName acc.stdAxioms c }
    else
      acc := { acc with nonStdAxioms := pushUniqueName acc.nonStdAxioms c }
    acc ← visitExpr v.type acc
  | some (.defnInfo v) =>
    acc ← visitExpr v.type acc
    acc ← visitExpr v.value acc
  | some (.thmInfo v) =>
    acc ← visitExpr v.type acc
    acc ← visitExpr v.value acc
  | some (.opaqueInfo v) =>
    acc ← visitExpr v.type acc
    acc ← visitExpr v.value acc
  | some (.quotInfo _) =>
    pure ()
  | some (.ctorInfo v) =>
    acc ← visitExpr v.type acc
  | some (.recInfo v) =>
    acc ← visitExpr v.type acc
    for r in v.rules do
      acc ← visitExpr r.rhs acc
  | some (.inductInfo v) =>
    acc ← visitExpr v.type acc
    for ctor in v.ctors do
      let sub ← collectConstSummary env memo inStack' ctor
      acc := mergeSummary acc sub
  memo.modify fun m => m.insert c acc
  return acc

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
    (toolchainLibLean : System.FilePath := Toolchain.libLeanDir) :
    IO (Except String (Array ModuleAuditRecord)) := do
  if moduleNames.isEmpty then
    return .ok #[]
  let prevSearchPath ← Lean.searchPathRef.get
  try
    Lean.searchPathRef.set [oleanDir, toolchainLibLean]
    let imports : Array Import := moduleNames.map fun m => { module := m.toName, importAll := true }
    let env0 ← importModules imports {} (loadExts := false)
    let env := env0.setExporting false
    let memo ← IO.mkRef ({} : Std.HashMap Name ConstSummary)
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
          let summary ← collectConstSummary env memo {} cName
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
    Lean.searchPathRef.set prevSearchPath
    return .ok records
  catch e =>
    Lean.searchPathRef.set prevSearchPath
    return .error s!"proof-admission .olean audit failed: {e}"

/-- Internal CLI subcommand `lakeport __proof-audit <oleanDir> <toolchainLibLean> <mod1> ...`.
    Runs the `.olean` kernel axiom audit in an isolated short-lived process and exits immediately
    so the OS reclaims all compacted regions and kernel environment allocations. -/
def runAuditSubcommand (args : List String) : IO UInt32 := do
  match args with
  | oleanDir :: tcLib :: modNames =>
    match ← auditCompiledModulesInProcess (System.FilePath.mk oleanDir) modNames.toArray (System.FilePath.mk tcLib) with
    | .ok records =>
      IO.println (Lean.Json.arr (records.map ModuleAuditRecord.toJson)).compress
      return 0
    | .error msg =>
      IO.eprintln msg
      return 1
  | _ =>
    IO.eprintln "lakeport __proof-audit: expected <oleanDir> <toolchainLibLean> [module ...]"
    return 2

/-- Audit compiled `.olean` (and `.olean.private` for split modules) files in `oleanDir` for
    every module in `moduleNames` by loading them into Lean 4.35's environment with
    `importAll := true`, `loadExts := false`, `setExporting false`, and traversing the full
    transitive kernel-environment axiom closure of every constant in each module.
    Executes in a short-lived `lakeport __proof-audit` child process (after all batch `lean`
    workers have settled) so `.olean` compacted regions never accumulate RSS in the parent CLI. -/
def auditCompiledModules
    (oleanDir : System.FilePath)
    (moduleNames : Array String)
    (toolchainLibLean : System.FilePath := Toolchain.libLeanDir) :
    IO (Except String (Array ModuleAuditRecord)) := do
  if moduleNames.isEmpty then
    return .ok #[]
  let forceInProc := ((← IO.getEnv "LAKEPORT_PROOF_AUDIT_IN_PROCESS").getD "") == "1"
  let selfExe ← IO.appPath
  let isLeanInterpreter := selfExe.fileName == some "lean" || selfExe.fileName == some "lean.exe"
  if forceInProc || isLeanInterpreter then
    return ← auditCompiledModulesInProcess oleanDir moduleNames toolchainLibLean
  let res ← IO.Process.output {
    cmd := selfExe.toString
    args := #["__proof-audit", oleanDir.toString, toolchainLibLean.toString] ++ moduleNames
  }
  if res.exitCode != 0 then
    let stderrTrim := res.stderr.trimAscii.toString
    let stdoutTrim := res.stdout.trimAscii.toString
    let detail := if !stderrTrim.isEmpty then stderrTrim else stdoutTrim
    return .error s!"proof-admission subprocess failed (exit {res.exitCode}): {detail}"
  let parsed ← match Lean.Json.parse res.stdout.trimAscii.toString with
    | .ok j => pure j
    | .error e => return .error s!"proof-admission subprocess returned invalid JSON: {e}"
  match parsed with
  | .arr xs =>
    let mut records : Array ModuleAuditRecord := #[]
    for x in xs do
      match ModuleAuditRecord.fromJson? x with
      | .ok r => records := records.push r
      | .error e => return .error s!"proof-admission subprocess returned malformed record: {e}"
    return .ok records
  | _ =>
    return .error "proof-admission subprocess did not return a JSON array"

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

/-- Construct a policy-, source-, dependency-, and `.olean`-hash-bound admission receipt JSON
    for an admitted module. -/
def mkAdmissionReceiptJson
    (modName srcSha oleanSha runtimeBaseSha cacheKey : String)
    (rec : ModuleAuditRecord) : Lean.Json :=
  Lean.Json.mkObj [
    ("schema", .str admissionPolicyId),
    ("policy", .str admissionPolicyId),
    ("allowed_axioms", .arr (allowedStandardAxiomNames.map Lean.Json.str)),
    ("import_mode", .str admissionImportMode),
    ("module", .str modName),
    ("ok", .bool rec.isAdmitted),
    ("source_sha256", .str srcSha),
    ("olean_sha256", .str oleanSha),
    ("runtime_base_sha256", .str runtimeBaseSha),
    ("cache_key", .str cacheKey),
    ("checked_constants", .num rec.checkedConstants),
    ("observed_standard_axioms", .arr (rec.observedStandardAxioms.map Lean.Json.str)),
    ("non_standard_axioms", .arr #[]),
    ("missing_constants", .arr #[])
  ]

/-- Verify that a stored admission receipt JSON (from a local stamp or shared cache entry)
    strictly matches the active admission policy, allowed-axiom whitelist, import mode,
    module name, source SHA-256, actual `.olean` SHA-256 on disk, runtime base SHA-256,
    and transitive dependency `cacheKey`, with zero non-standard axioms and zero missing frontiers. -/
def validateAdmissionReceiptJson
    (j : Lean.Json)
    (modName srcSha actualOleanSha runtimeBaseSha cacheKey : String) : Bool :=
  let okSchema := (j.getObjValAs? String "schema").toOption == some admissionPolicyId
  let okPolicy := (j.getObjValAs? String "policy").toOption == some admissionPolicyId
  let okAllowed := (j.getObjValAs? (Array String) "allowed_axioms").toOption == some allowedStandardAxiomNames
  let okMode := (j.getObjValAs? String "import_mode").toOption == some admissionImportMode
  let okMod := (j.getObjValAs? String "module").toOption == some modName
  let okFlag := (j.getObjValAs? Bool "ok").toOption == some true
  let okSrc := (j.getObjValAs? String "source_sha256").toOption == some srcSha
  let okOlean := actualOleanSha.length == 64 &&
    (j.getObjValAs? String "olean_sha256").toOption == some actualOleanSha
  let okBase := (j.getObjValAs? String "runtime_base_sha256").toOption == some runtimeBaseSha
  let okKey := (j.getObjValAs? String "cache_key").toOption == some cacheKey
  let okConsts := (j.getObjValAs? Nat "checked_constants").toOption.isSome
  let okStd := (j.getObjValAs? (Array String) "observed_standard_axioms").toOption.isSome
  let okNonStd := (j.getObjValAs? (Array String) "non_standard_axioms").toOption == some #[]
  let okMissing := (j.getObjValAs? (Array String) "missing_constants").toOption == some #[]
  okSchema && okPolicy && okAllowed && okMode && okMod && okFlag &&
    okSrc && okOlean && okBase && okKey && okConsts && okStd && okNonStd && okMissing

end LakeportCli.Build.ProofAudit
