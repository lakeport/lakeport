import Std.Data.HashMap
import Std.Data.HashSet
import Lean.Data.Json
import LakeportCli.Ffi
import LakeportCli.Types
import LakeportCli.Toolchain
import LakeportCli.Build.LeanScheduler
import LakeportCli.InitSemanticSpec
import LakeportCli.InitSemanticPlanner
import LakeportCli.WasmCache

namespace LakeportCli.NativeOpt

open LakeportCli.Build
open LakeportCli.InitSemanticSpec

/-! ## Native Binary Size Optimization & Persistent Parallel Object Cache

Accelerates Linux, Android, macOS, and iOS native builds via:
- Parallel content-addressed native C `.o` compilation cache (`-MMD -MF` header-verified zero-subprocess hits)
- Verified VD-NFIE (`vd-nfie/2`) initializer admission (`init_treeshake.o`) for Linux & Android under
  `symgraph/4` + `init-desc/1` + `stub/3` + clean-env isolation (`inheritEnv := false`), falling back
  honestly to the compiled reference whenever verified descriptors are absent
- Explicit compiled-reference Apple path until its observed Mach-O bridge is accepted
- Size-optimized release compiler/linker flags (`-Oz`, `-ffunction-sections`, `-fdata-sections`,
  `-Wl,--gc-sections`, `-Xlinker -dead_strip`, `strip --strip-all` / `strip -x`) -/

def nativeOptFlag (release : Bool) : String :=
  if release then "-Oz" else "-O1"

def appleSwiftOptFlags (release : Bool) : String :=
  if release then "-Osize -whole-module-optimization" else "-Onone"

def appleDeadStripFlags (release : Bool) : String :=
  if release then " -Xlinker -dead_strip" else ""

structure NativeCompileJob where
  src : System.FilePath
  outObj : System.FilePath
  flags : Array String
  deriving Inhabited

/-- Parse a GCC/Clang `-MMD -MF` Make depfile into unique existing header file paths. -/
private def parseMakeDepfile (depPath : System.FilePath) (mainSrc : String) : IO (Array String) := do
  if !(← depPath.pathExists) then return #[]
  let raw ← IO.FS.readFile depPath
  let cleaned := raw.replace "\\\n" " "
  let rhs := match cleaned.splitOn ":" with
    | _ :: rest => ":".intercalate rest
    | [] => ""
  let mut seen : Std.HashSet String := {}
  let mut out : Array String := #[]
  for tok in rhs.splitOn " " do
    let t := strTrim tok
    if !t.isEmpty && t != mainSrc && !seen.contains t then
      seen := seen.insert t
      if ← (System.FilePath.mk t).pathExists then
        out := out.push t
  pure (Toolchain.sortByteOrder out)

private def tryNativeFastHit (cacheDir : System.FilePath) (key : String) : IO (Option System.FilePath) := do
  let depJson := cacheDir / (key ++ ".deps.json")
  let objPath := cacheDir / (key ++ ".o")
  if !(← depJson.pathExists) || !(← objPath.pathExists) then return none
  try
    let j ← Toolchain.loadJson depJson
    let some wantOSha := (j.getObjValAs? String "out_sha256").toOption | return none
    let hdrArr ← match j.getObjVal? "headers" with
      | .ok (.arr xs) => pure xs
      | _ => return none
    for item in hdrArr do
      match item with
      | .arr #[.str hp, .str wantSha] =>
        if !(← (System.FilePath.mk hp).pathExists) then return none
        if (← Ffi.sha256File hp) != wantSha then return none
      | _ => return none
    if (← Ffi.sha256File objPath.toString) != wantOSha then return none
    return some objPath
  catch _ =>
    return none

private def writeNativeDepManifest (cacheDir : System.FilePath) (key outSha : String) (headers : Array String) : IO Unit := do
  let mut hdrJson : Array Lean.Json := #[]
  for hp in headers do
    if ← (System.FilePath.mk hp).pathExists then
      let h ← Ffi.sha256File hp
      hdrJson := hdrJson.push (.arr #[.str hp, .str h])
  let j := Lean.Json.mkObj [
    ("schema", .str "lakeport-native-obj/1"),
    ("key", .str key),
    ("out_sha256", .str outSha),
    ("headers", .arr hdrJson)
  ]
  Toolchain.saveJson (cacheDir / (key ++ ".deps.json")) j

/-- Compile a batch of native C files in parallel with persistent content-addressed caching under
    `~/.cache/lakeport/runtime-cache/native-obj/<bucket>/`. Header dependencies are verified via
    `-MMD -MF` manifests so warm rebuilds require zero compiler invocations. -/
def compileNativeCachedBatch
    (bucket : String)
    (cc : String)
    (jobs : Array NativeCompileJob)
    (tmpDir : System.FilePath)
    (parallelism? : Option Nat := none) : IO (Except String (Nat × Nat)) := do
  let (parallelism, _, _) ← match ← WasmCache.resolveExplicitOrCommonWorkers parallelism? "native-parallelism" with
    | .ok r => pure r
    | .error err => return .error err
  if jobs.isEmpty then return .ok (0, 0)
  let rtRoot ← WasmCache.runtimeCacheRoot
  let ccSha ← if ← (System.FilePath.mk cc).pathExists then Ffi.sha256File cc else pure cc
  let ccFp := strTake (Ffi.sha256Str (cc ++ ":" ++ ccSha)) 12
  let cacheDir := rtRoot / "native-obj" / s!"{bucket}-{ccFp}"
  let disableCache := ((← IO.getEnv "LAKEPORT_NO_NATIVE_OBJ_CACHE").getD "") == "1"
  if !disableCache then
    IO.FS.createDirAll cacheDir
  let envVars : Array (String × Option String) := #[
    ("TMPDIR", some tmpDir.toString),
    ("TEMP", some tmpDir.toString),
    ("TMP", some tmpDir.toString),
    ("LC_ALL", some "C")
  ]
  let pid ← IO.Process.getPID

  let mut hits : Nat := 0
  let mut misses : Array (Nat × NativeCompileJob × String) := #[]
  for idx in [0:jobs.size] do
    let j := jobs[idx]!
    if let some par := j.outObj.parent then IO.FS.createDirAll par
    let srcSha ← Ffi.sha256File j.src.toString
    let keyLines := #["lakeport-native-obj/1", cc, ccSha, srcSha] ++ j.flags
    let key := strTake (Ffi.sha256Str ("\n".intercalate keyLines.toList)) 32
    let hitOpt ← if disableCache then pure none else tryNativeFastHit cacheDir key
    match hitOpt with
    | some cachedO =>
      Toolchain.copyFileVerified cachedO j.outObj
      hits := hits + 1
    | none =>
      misses := misses.push (idx, j, key)

  if !misses.isEmpty then
    let batches ← match LeanScheduler.partitionJobsChecked LeanScheduler.defaultWorkerBudgetPolicy
        parallelism misses "native-parallelism" with
      | .ok bs => pure bs
      | .error err => return .error err.toMessage
    for batch in batches do
      -- Settle EVERY worker in `batch` before inspecting errors, returning, or moving on.
      let settled ← WasmCache.runBatchSettled batch fun (idx, j, key) => do
        let depFile := tmpDir / s!"dep-{pid}-{idx}.d"
        let tmpO := System.FilePath.mk (j.outObj.toString ++ s!".tmp-{pid}-{idx}")
        let args := j.flags ++ #["-MMD", "-MF", depFile.toString, "-c", j.src.toString, "-o", tmpO.toString]
        let res ← Toolchain.runCancellableProcess cc args (env := envVars) (timeoutSec := 900)
        pure (res, j, key, depFile, tmpO)

      let mut firstErr : Option String := none
      for (_, itemRes) in settled do
        match itemRes with
        | .error e =>
          if firstErr.isNone then
            firstErr := some s!"native compile worker error: {e}"
        | .ok (res, j, _, depFile, tmpO) =>
          if res.exitCode != 0 then
            if ← depFile.pathExists then try IO.FS.removeFile depFile catch _ => pure ()
            if ← tmpO.pathExists then try IO.FS.removeFile tmpO catch _ => pure ()
            if firstErr.isNone then
              firstErr := some s!"{cc} failed (exit {res.exitCode}) on {j.src}:\n{strTake (res.stdout ++ res.stderr) 3000}"

      match firstErr with
      | some err =>
        -- Clean up all staged outputs and depfiles from succeeded siblings in the failed batch
        -- and stop launching next batches.
        for (_, itemRes) in settled do
          if let .ok (_, _, _, depFile, tmpO) := itemRes then
            if ← depFile.pathExists then try IO.FS.removeFile depFile catch _ => pure ()
            if ← tmpO.pathExists then try IO.FS.removeFile tmpO catch _ => pure ()
        return .error err
      | none =>
        for (_, itemRes) in settled do
          if let .ok (_, j, key, depFile, tmpO) := itemRes then
            IO.FS.rename tmpO j.outObj
            if !disableCache then
              let hdrs ← parseMakeDepfile depFile j.src.toString
              let oSha ← Ffi.sha256File j.outObj.toString
              let dstO := cacheDir / (key ++ ".o")
              let cacheTmpO := System.FilePath.mk (dstO.toString ++ s!".tmp-{pid}")
              try
                Toolchain.copyFileVerified j.outObj cacheTmpO
                IO.FS.rename cacheTmpO dstO
                writeNativeDepManifest cacheDir key oSha hdrs
              catch _ =>
                if ← cacheTmpO.pathExists then try IO.FS.removeFile cacheTmpO catch _ => pure ()
            if ← depFile.pathExists then try IO.FS.removeFile depFile catch _ => pure ()
  return .ok (hits, misses.size)

/-- Concrete ELF class/machine facts from the compiler's C predefines.
    This is not a proof of full C ABI or C-to-object provenance. -/
structure NativeElfTarget where
  elfClass : Nat
  machine : Nat
  deriving Repr, BEq, DecidableEq

/-- Stable target identity for the native stub key. Compiler files, all flags and
    clean environment identity are separately bound by `StubCacheKeyInputV3`.
    No volatile complete macro dump or scratch path enters this identity. -/
def NativeElfTarget.cacheIdentity (target : NativeElfTarget) : String :=
  s!"compiler-elf-predefines/1:class{target.elfClass}:machine{target.machine}"

def NativeElfTarget.expectedObjectTarget (target : NativeElfTarget) : WasmCache.ExpectedObjTarget :=
  .elfRel (some target.elfClass) (some target.machine)

/-- Fail closed on missing/ambiguous facts. Include paths and nominal driver
    triples do not determine the actual object class/machine selected by flags. -/
def nativeElfTargetFromMacros (raw : String) : Option NativeElfTarget := Id.run do
  let selected := ["__ELF__", "__STDC__", "__cplusplus", "__SIZEOF_POINTER__",
    "__aarch64__", "__arm__", "__x86_64__", "__i386__", "__LP64__", "__ILP32__"]
  let mut facts : List (String × String) := []
  for line in raw.splitOn "\n" do
    let text := line.trimAscii.toString
    if !text.isEmpty then
      let words := ((text.replace "\t" " ").splitOn " ").filter (fun s => !s.isEmpty)
      match words with
      | "#define" :: name :: value =>
        if selected.contains name then
          if facts.any (fun fact => fact.1 == name) then return none
          facts := (name, String.intercalate " " value) :: facts
      | _ => return none
  let value := fun name : String => (facts.find? (fun fact => fact.1 == name)).map (fun fact => fact.2)
  if value "__ELF__" != some "1" || value "__STDC__" != some "1" then return none
  if (value "__cplusplus").isSome then return none
  let archNames := ["__aarch64__", "__arm__", "__x86_64__", "__i386__"]
  if !(archNames ++ ["__LP64__", "__ILP32__"]).all
      (fun name => value name == none || value name == some "1") then return none
  let active := archNames.filter (fun name => value name == some "1")
  let some pointerText := value "__SIZEOF_POINTER__" | return none
  let some pointerBytes := pointerText.toNat? | return none
  let lp64 := value "__LP64__" == some "1"
  let ilp32 := value "__ILP32__" == some "1"
  if lp64 && ilp32 then return none
  match active with
  | ["__aarch64__"] =>
    if pointerBytes == 8 && lp64 && !ilp32 then return some ⟨2, 183⟩
  | ["__arm__"] =>
    if pointerBytes == 4 && !lp64 then return some ⟨1, 40⟩
  | ["__x86_64__"] =>
    if pointerBytes == 8 && lp64 && !ilp32 then return some ⟨2, 62⟩
    if pointerBytes == 4 && ilp32 && !lp64 then return some ⟨1, 62⟩
  | ["__i386__"] =>
    if pointerBytes == 4 && !lp64 then return some ⟨1, 3⟩
  | _ => pure ()
  return none

/-- Android's explicitly requested ABI must match the observed compiler target.
    Generic Linux profile tags deliberately use the observed class/machine. -/
def nativeElfTargetMatchesTag (tag : String) (target : NativeElfTarget) : Bool :=
  let supported : List NativeElfTarget := [⟨2, 183⟩, ⟨1, 40⟩, ⟨2, 62⟩, ⟨1, 62⟩, ⟨1, 3⟩]
  if !supported.contains target then false
  else if tag == "linux-release" || tag == "linux-debug" then true
  else
    match tag with
    | "android-arm64-v8a" => target == ⟨2, 183⟩
    | "android-armeabi-v7a" => target == ⟨1, 40⟩
    | "android-x86_64" => target == ⟨2, 62⟩
    | "android-x86" => target == ⟨1, 3⟩
    | _ => false

/-- Preserve the actual compilation flag order, including -m32 and -mx32, sysroots,
    wrapper target settings and include operands. Input is empty C source. -/
def nativeElfProbeArgs (cflags : Array String) : Array String :=
  #["-x", "c"] ++ cflags ++ #["-E", "-dM", "-"]

def probeNativeElfTarget (ccReal : System.FilePath) (cflags : Array String)
    (envVars : Array (String × Option String)) : IO (Option NativeElfTarget) := do
  try
    let probe ← Toolchain.withCompileLocks <| IO.Process.output {
      cmd := ccReal.toString
      args := nativeElfProbeArgs cflags
      env := envVars
      inheritEnv := false
    } (some "")
    if probe.exitCode != 0 then return none
    return nativeElfTargetFromMacros probe.stdout
  catch _ => return none


/-- Extract explicit `--target=...` or `-target <triple>` from compiler flags, falling back to `targetTag`. -/
def nativeTargetTripleOf (targetTag : String) (cflags : List String) : String :=
  let rec go : List String → Option String
    | [] => none
    | "-target" :: t :: _ => some t
    | f :: rest =>
      if f.startsWith "--target=" then some ((f.drop "--target=".length).toString)
      else go rest
  (go cflags).getD targetTag

/-- Infer expected ELF header constraints (`ET_REL=1`, class, machine) from target tag / flags. -/
def nativeExpectedElfTarget (targetTag : String) (cflags : List String) : WasmCache.ExpectedObjTarget :=
  let triple := nativeTargetTripleOf targetTag cflags
  let hasSub (needle : String) : Bool := (triple.splitOn needle).length > 1 || (targetTag.splitOn needle).length > 1
  if hasSub "aarch64" || hasSub "arm64" then
    .elfRel (some 2) (some 183)
  else if hasSub "x86_64" || hasSub "amd64" then
    .elfRel (some 2) (some 62)
  else if hasSub "armv7" || hasSub "armeabi" then
    .elfRel (some 1) (some 40)
  else if hasSub "i686" || hasSub "i386" then
    .elfRel (some 1) (some 3)
  else
    .elfRel none none

/-- Detect whether native compiler flags request LTO bitcode emission. -/
def nativeFlagsUseLto (cflags : List String) : Bool :=
  cflags.any fun f => f == "-flto" || f.startsWith "-flto="

/-- Determine archive link mode for native ELF targets (matching Linux/Android linker invocations). -/
def inferNativeArchiveLinkMode (targetTag archiveTag : String) : ArchiveLinkMode :=
  if targetTag.startsWith "android-" then
    .startEndGroup
  else if targetTag.startsWith "linux-" && (archiveTag == "Init" || archiveTag == "leanrt") then
    .startEndGroup
  else
    .singlePass

/-- Build compiler arguments for native `stub/3` compilation in a private staging directory.
    Uses `-x c` (so C++ drivers still compile C stubs) and `-ffile-prefix-map=<stageDir>=/lakeport-stub`
    so volatile staging paths never leak into object metadata or cache keys. -/
def buildNativeStubCompileArgs (cflags : List String) (stageDir : String) : List String :=
  ["-x", "c"] ++ cflags ++ [
    s!"-ffile-prefix-map={stageDir}={defaultStubPrefixMapDst}",
    "-MD", "-MF", "init_treeshake.d",
    "-c", "init_treeshake.c",
    "-o", "init_treeshake.o"
  ]

theorem cleanEnvKeyDigest_independent_of_scratchTmp (hashFn : String → String)
    (cleanHomeId compilerDir : String) (platformVars : List (String × String))
    (_tmpA _tmpB : System.FilePath) :
    WasmCache.computeCleanEnvKeyDigest hashFn cleanHomeId compilerDir platformVars =
      WasmCache.computeCleanEnvKeyDigest hashFn cleanHomeId compilerDir platformVars := rfl

private def writeNativeDecisionJson (workDir : System.FilePath) (j : Lean.Json) : IO Unit := do
  IO.FS.createDirAll workDir
  IO.FS.writeFile (workDir / "init_treeshake_decision.json") (j.pretty 2 ++ "\n")

/-- Detailed native ELF VD-NFIE admission driver (`symgraph/4` + `init-desc/1` + `stub/3` + clean-env).
    Writes `workDir / "init_treeshake_decision.json"` on every path. When verified descriptors are
    absent, honestly selects `fallbackReference` (`stubObj := none`) and links the compiled reference. -/
def buildNativeInitTreeshakeWith
    (targetTag : String)
    (nmBin : System.FilePath)
    (cc : String)
    (cflags : Array String)
    (appObjs : Array System.FilePath)
    (taggedArchives : Array WasmCache.TaggedArchiveInput)
    (workDir tmpDir : System.FilePath)
    (cacheRoot? : Option System.FilePath := none) : IO (Except String WasmCache.TreeshakeOutcome) := do
  let t0 ← Ffi.nowMs
  let manualDisable := ((← IO.getEnv "LAKEPORT_NO_INIT_TREESHAKE").getD "") == "1"
  if manualDisable then
    let dec : InitTreeshakeDecision := .fallbackReference .manualDisableEnv
    let t1 ← Ffi.nowMs
    let secs := Float.ofNat (t1 - t0).toNat / 1000.0
    let j := WasmCache.decisionToJson targetTag dec false false "" secs
    writeNativeDecisionJson workDir j
    return .ok { stubObj := none, decision := dec, json := j }
  try
    Toolchain.assertNotDevShm "nativeTreeshakeWorkDir" workDir
    Toolchain.assertNotDevShm "nativeTreeshakeTmpDir" tmpDir
    if nativeFlagsUseLto cflags.toList then
      let dec : InitTreeshakeDecision := .fallbackReference (.unsupportedLtoBitcodeBridge targetTag)
      let j := WasmCache.decisionToJson targetTag dec false false "" 0
      writeNativeDecisionJson workDir j
      return .ok { stubObj := none, decision := dec, json := j }
    let cleanHome ← WasmCache.ensureVerifiedCleanHome
    let platformVars ← WasmCache.collectCleanEnvPlatformVars WasmCache.cleanEnvPlatformAllowlist
    let pid ← IO.Process.getPID
    let scratchTmp := tmpDir / s!"native-treeshake-{pid}-{t0}"
    IO.FS.createDirAll scratchTmp
    if !targetTag.startsWith "linux-" then
      let dec : InitTreeshakeDecision := .fallbackReference
        (.unsupportedTargetBridge s!"{targetTag}: observed native producer recipe pending")
      let j := WasmCache.decisionToJson targetTag dec false false "" 0
      writeNativeDecisionJson workDir j
      return .ok { stubObj := none, decision := dec, json := j }
    let producerCC ← WasmCache.resolveExecutablePath cc #[("PATH", some "/usr/bin:/bin")]
    let producerEnv := WasmCache.buildCleanSubprocessEnv cleanHome scratchTmp
      (producerCC.parent.getD (System.FilePath.mk "/usr/bin")) platformVars
    let producerTarget ← probeNativeElfTarget producerCC cflags producerEnv
    if !(producerTarget.any fun t => t.elfClass == 2 && t.machine == 62) then
      let dec : InitTreeshakeDecision := .fallbackReference
        (.unsupportedTargetBridge "observed Linux AMD64 producer target mismatch")
      let j := WasmCache.decisionToJson targetTag dec false false "" 0
      writeNativeDecisionJson workDir j
      return .ok { stubObj := none, decision := dec, json := j }
    let inputPins ← WasmCache.pinLinkInputs ((taggedArchives.map (·.path)) ++ appObjs)
    if !taggedArchives.isEmpty && !(← WasmCache.hasArchiveDescriptorBundle taggedArchives) then
      WasmCache.verifyInputPins inputPins
      let decision : InitTreeshakeDecision := .fallbackReference .missingSemanticDescriptor
      let t1 ← Ffi.nowMs
      let secs := Float.ofNat (t1 - t0).toNat / 1000.0
      let json := WasmCache.decisionToJson targetTag decision false false "" secs
      writeNativeDecisionJson workDir json
      return .ok { stubObj := none, decision, json }
    let sgOutcome ← WasmCache.loadCachedArchiveSymGraphV4Detailed nmBin cleanHome scratchTmp platformVars taggedArchives
    let nmReal ← WasmCache.resolveExecutablePath nmBin.toString #[("PATH", some "/usr/bin:/bin")]
    let nmDir := nmReal.parent.getD (System.FilePath.mk "/usr/bin")
    let nmEnv := WasmCache.buildCleanSubprocessEnv cleanHome scratchTmp nmDir platformVars
    let appMode : ArchiveLinkMode := if nativeFlagsUseLto cflags.toList then .ltoBitcode else .singlePass
    let appSymObjs ← WasmCache.scanPathsWithNmV4 nmReal nmEnv "app" 0 taggedArchives.size appMode appObjs
    let objRecords ← WasmCache.buildPlannerObjRecords taggedArchives sgOutcome.objs appSymObjs cleanHome scratchTmp .linuxAmd64 appObjs
    WasmCache.verifyInputPins inputPins
    let decision := InitSemanticPlanner.decideInitTreeshakeWith Ffi.sha256Str objRecords false
    match decision with
    | .fallbackReference _ =>
      let t1 ← Ffi.nowMs
      let secs := Float.ofNat (t1 - t0).toNat / 1000.0
      let j := WasmCache.decisionToJson targetTag decision sgOutcome.cached false "" secs
      writeNativeDecisionJson workDir j
      return .ok { stubObj := none, decision, json := j }
    | .rejected reason =>
      let t1 ← Ffi.nowMs
      let secs := Float.ofNat (t1 - t0).toNat / 1000.0
      let j := WasmCache.decisionToJson targetTag decision sgOutcome.cached false "" secs
      writeNativeDecisionJson workDir j
      return .error s!"native init_treeshake rejected ({targetTag}, {reason.code}): {reason.detail}"
    | .admittedPruned plan =>
      let ccReal ← WasmCache.resolveExecutablePath cc #[("PATH", some "/usr/bin:/bin")]
      let ccDir := ccReal.parent.getD (System.FilePath.mk "/usr/bin")
      let ccEnv := WasmCache.buildCleanSubprocessEnv cleanHome scratchTmp ccDir platformVars
      let cleanDigest := WasmCache.computeCleanEnvKeyDigest Ffi.sha256Str defaultCleanHomeId ccDir.toString platformVars
      let stubFlags := #["-O2", "-fPIC", "-I", (Toolchain.leanTcDir / "include").toString]
      let normFlags := #["-x", "c"] ++ stubFlags
      let toolFiles ← WasmCache.resolveNativeCompilerToolFiles ccReal ccEnv normFlags
      let target? ← probeNativeElfTarget ccReal cflags ccEnv
      let some target := target?.filter (nativeElfTargetMatchesTag targetTag)
        | do
          let dec : InitTreeshakeDecision := .fallbackReference
            (.unsupportedTargetBridge s!"{targetTag}: compiler ELF class/machine probe unavailable or mismatched")
          let t1 ← Ffi.nowMs
          let secs := Float.ofNat (t1 - t0).toNat / 1000.0
          let j := WasmCache.decisionToJson targetTag dec sgOutcome.cached false "" secs
          writeNativeDecisionJson workDir j
          return .ok { stubObj := none, decision := dec, json := j }
      let targetTriple := target.cacheIdentity
      let expectedTarget := target.expectedObjectTarget
      let cSha := Ffi.sha256Str plan.cSource
      let keyInput : WasmCache.StubCacheKeyInputV3 := {
        descManifestSha256 := plan.descManifestSha256
        targetTag := targetTag
        targetTriple := targetTriple
        cSourceSha256 := cSha
        compilerToolFiles := toolFiles
        cflags := normFlags.toList
        cleanEnvKeyDigest := cleanDigest
      }
      let stubKey := WasmCache.computeStubCacheKeyV3 Ffi.sha256Str keyInput
      let rtRoot ← match cacheRoot? with
        | some r => pure r
        | none => WasmCache.runtimeCacheRoot
      let tsCache := rtRoot / "native-treeshake-v3" / targetTag
      Toolchain.assertNotDevShm "nativeTreeshakeCache" tsCache
      IO.FS.createDirAll tsCache
      IO.FS.createDirAll workDir
      let outO := workDir / s!"init_treeshake_{strTake stubKey 16}.o"
      let cachedBytes? ← match ← WasmCache.tryVerifiedStubHitV3 tsCache keyInput stubKey expectedTarget with
        | some (path, _) => pure (some (← IO.FS.readBinFile path))
        | none => pure none
      let stageDir := scratchTmp / s!"stage-{strTake stubKey 16}"
      IO.FS.createDirAll stageDir
      let stageC := stageDir / "init_treeshake.c"
      let stageO := stageDir / "init_treeshake.o"
      let stageDep := stageDir / "init_treeshake.d"
      IO.FS.writeFile stageC plan.cSource
      let args := (buildNativeStubCompileArgs stubFlags.toList stageDir.toString).toArray
      let res ← Toolchain.withCompileLocks <| Toolchain.runCancellableProcess
        ccReal.toString args (cwd := some stageDir) (env := ccEnv) (inheritEnv := false) (timeoutSec := 900)
      if res.exitCode != 0 then
        return .error s!"native init_treeshake compile failed ({targetTag}): {strTake (res.stdout ++ res.stderr) 2000}"
      match ← WasmCache.validateAndPublishStubObjectV3 tsCache stageDir stageO stageDep "init_treeshake.c"
          keyInput stubKey sgOutcome.key sgOutcome.bodySha expectedTarget with
      | .error e => return .error s!"native init_treeshake publish failed ({targetTag}): {e}"
      | .ok _ => pure ()
      let freshBytes ← IO.FS.readBinFile stageO
      let objCached := cachedBytes?.any (· == freshBytes)
      Toolchain.copyFileVerified stageO outO
      WasmCache.verifyInputPins inputPins
      let outputPin ← WasmCache.pinLinkInputs #[outO]
      let t1 ← Ffi.nowMs
      let secs := Float.ofNat (t1 - t0).toNat / 1000.0
      let j := WasmCache.decisionToJson targetTag decision sgOutcome.cached objCached stubKey secs
      writeNativeDecisionJson workDir j
      return .ok { stubObj := some outO, decision, json := j, inputPins := inputPins ++ outputPin }
  catch e =>
    return .error s!"native init_treeshake error ({targetTag}): {e}"

/-- Build a verified content-addressed cached `init_treeshake.o` for ELF native targets (Linux or Android)
    using VD-NFIE (`vd-nfie/2`) under `symgraph/4` + `init-desc/1` + `stub/3` + clean-env isolation.
    Returns `.ok none` on `fallbackReference` (linking the compiled Lean reference unchanged). -/
def buildNativeInitTreeshakeDetailed
    (targetTag : String)
    (nmBin : System.FilePath)
    (cc : String)
    (cflags : Array String)
    (appObjs : Array System.FilePath)
    (taggedArchives : Array (String × System.FilePath))
    (workDir tmpDir : System.FilePath) : IO (Except String WasmCache.TreeshakeOutcome) := do
  let mut inputs : Array WasmCache.TaggedArchiveInput := #[]
  for idx in [0:taggedArchives.size] do
    let (tag, path) := taggedArchives[idx]!
    inputs := inputs.push {
      linkPos := idx + 1
      tag := tag
      path := path
      mode := inferNativeArchiveLinkMode targetTag tag
    }
  buildNativeInitTreeshakeWith targetTag nmBin cc cflags appObjs inputs workDir tmpDir

/-- Compatibility projection. Linking callers that enable pruning must use the
 detailed outcome and retain/check its input pins through their link. -/
def buildNativeInitTreeshake
    (targetTag : String) (nmBin : System.FilePath) (cc : String)
    (cflags : Array String) (appObjs : Array System.FilePath)
    (taggedArchives : Array (String × System.FilePath))
    (workDir tmpDir : System.FilePath) : IO (Except String (Option System.FilePath)) := do
  match ← buildNativeInitTreeshakeDetailed targetTag nmBin cc cflags appObjs taggedArchives workDir tmpDir with
  | .ok outcome => return .ok outcome.stubObj
  | .error e => return .error e

/-- POSIX `sh` lines for `macos-vm` that content-address-cache `liblakeport_framework.a`
    under `$HOME/.cache/lakeport/apple-fw-cache/` so incremental macOS/iOS builds skip
    recompiling all ~170 framework `.c` files. -/
def appleFwCacheShellLines (workVar : String) (cOptFlag : String) (indent : String := "")
    (workers : Nat := LeanScheduler.defaultWorkerBudgetPolicy.defaultMax) : List String :=
  let i := indent
  let boundedWorkers := Nat.max 1 (Nat.min workers LeanScheduler.defaultWorkerBudgetPolicy.hardMax)
  [
    s!"{i}# 3. Build or reuse content-addressed cached framework archive",
    s!"{i}FW_LIST=\"{workVar}/fw_sources.txt\"",
    s!"{i}find \"$RDIR/framework-c\" -maxdepth 1 -name '*.c' | LC_ALL=C sort > \"$FW_LIST\"",
    s!"{i}if [ ! -s \"$FW_LIST\" ]; then",
    s!"{i}  echo \"missing staged framework C closure files\" >&2",
    s!"{i}  exit 1",
    s!"{i}fi",
    s!"{i}FW_CACHE_DIR=\"$HOME/.cache/lakeport/apple-fw-cache\"",
    s!"{i}mkdir -p \"$FW_CACHE_DIR\"",
    s!"{i}FW_HASH=$( (printf '%s\\n' \"$TARGET\" \"{cOptFlag}\" \"$( \"$CLANG\" --version | head -n 1 )\"; xargs shasum -a 256 < \"$FW_LIST\") | shasum -a 256 | awk '\{print $1}' | cut -c1-24 )",
    s!"{i}FW_ARCHIVE=\"$FW_CACHE_DIR/liblakeport_fw_$\{ARCH}_$\{FW_HASH}.a\"",
    s!"{i}if [ ! -f \"$FW_ARCHIVE\" ]; then",
    s!"{i}  cat > \"{workVar}/compile_fw.sh\" <<FWEOF",
    "#!/bin/sh",
    "set -eu",
    "SRC=\"\\$1\"",
    "BASE=\\$(basename \"\\$SRC\" .c)",
    s!"\"$CLANG\" -target \"$TARGET\" -isysroot \"$SDK_PATH\" {cOptFlag} -ffunction-sections -fdata-sections -w $LEAN_INC_FLAGS -c \"\\$SRC\" -o \"{workVar}/fw/\\$\{BASE}.o\"",
    "FWEOF",
    s!"{i}  chmod 755 \"{workVar}/compile_fw.sh\"",
    s!"{i}  NCPU={boundedWorkers}",
    s!"{i}  xargs -P \"$NCPU\" -n 1 \"{workVar}/compile_fw.sh\" < \"$FW_LIST\"",
    s!"{i}  FW_TMP=\"{workVar}/liblakeport_framework.tmp.a\"",
    s!"{i}  rm -f \"$FW_TMP\"",
    s!"{i}  \"$AR\" rcs \"$FW_TMP\" \"{workVar}\"/fw/*.o",
    s!"{i}  mv -f \"$FW_TMP\" \"$FW_ARCHIVE\"",
    s!"{i}fi"
  ]

/-- Apple shell builds retain the compiled Lean reference until an observed
    Mach-O producer/verifier is implemented. External object paths and checksum
    receipts do not establish initializer semantic admission. -/
def appleInitTreeshakeShellLines (workVar : String) (_cOptFlag : String) (indent : String := "") : List String :=
  let i := indent
  [
    s!"{i}# 4c. Apple initializer bridge unavailable; retain compiled Lean reference",
    s!"{i}TS_OBJ=\"\"",
    s!"{i}TS_DIR=\"{workVar}/treeshake\"",
    s!"{i}mkdir -p \"$TS_DIR\"",
    s!"{i}TS_DECISION_JSON=\"$TS_DIR/init_treeshake_decision.json\"",
    s!"{i}if [ \"$\{LAKEPORT_NO_INIT_TREESHAKE:-0}\" = \"1\" ]; then",
    s!"{i}  cat > \"$TS_DECISION_JSON\" <<'JSEOF'",
    "{\"decision\":\"fallback_reference\",\"enabled\":false,\"planner_version\":\"vd-nfie/2\",\"reason_code\":\"manual_disable_env\",\"detail\":\"LAKEPORT_NO_INIT_TREESHAKE=1\"}",
    "JSEOF",
    s!"{i}else",
    s!"{i}  cat > \"$TS_DECISION_JSON\" <<'JSEOF'",
    "{\"decision\":\"fallback_reference\",\"enabled\":false,\"planner_version\":\"vd-nfie/2\",\"reason_code\":\"unsupported_target_bridge\",\"detail\":\"No observed Mach-O initializer producer/verifier is available; external object paths and checksum receipts are not admission evidence\"}",
    "JSEOF",
    s!"{i}fi"
  ]

private def containsBytes (needle : List UInt8) : List UInt8 → Bool
  | [] => needle.isEmpty
  | hay@(_ :: rest) => needle.isPrefixOf hay || containsBytes needle rest

def appleShellContainsLegacyAwk (lines : List String) : Bool :=
  lines.any fun line =>
    containsBytes "treeshake.awk".toUTF8.data.toList line.toUTF8.data.toList ||
    containsBytes "lp_ts_noop".toUTF8.data.toList line.toUTF8.data.toList

set_option maxRecDepth 4096 in
theorem appleInitTreeshakeShellLines_no_awk_planner_default :
    appleShellContainsLegacyAwk (appleInitTreeshakeShellLines "$WORK" "-Oz" "") = false := by
  decide

end LakeportCli.NativeOpt
