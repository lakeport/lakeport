import Std.Data.HashMap
import Std.Data.HashSet
import Lean.Data.Json
import LakeportCli.Ffi
import LakeportCli.Types
import LakeportCli.Toolchain
import LakeportCli.Build.LeanScheduler

namespace LakeportCli.WasmCache

open LakeportCli.Build

/-! ## Content-Addressed Web Wasm Runtime Cache, Fast Object Cache & Initializer Tree-Shaker

Eliminates the ~8-minute cold Emscripten sysroot build, accelerates incremental `.lp` rebuilds
via header-verified zero-subprocess object caching and fast `-O1` dev links, and slashes Wasm
bundle size by >50% via sound link-time `Init`/`Std`/`Closure` initializer tree-shaking. -/

/-- Persistent disk-backed runtime cache root (`~/.cache/lakeport/runtime-cache`). Never `/dev/shm`. -/
def runtimeCacheRoot : IO System.FilePath := do
  let p ← match (← IO.getEnv "LAKEPORT_RUNTIME_CACHE_DIR") with
    | some v =>
      let t := strTrim v
      if t.isEmpty then pure (Toolchain.cacheHome / "lakeport/runtime-cache")
      else pure (System.FilePath.mk t)
    | none => pure (Toolchain.cacheHome / "lakeport/runtime-cache")
  Toolchain.assertNotDevShm "LAKEPORT_RUNTIME_CACHE_DIR" p
  IO.FS.createDirAll p
  pure p

/-! ## Shared Bounded Worker-Budget IO Wrapper & Settled Batch Launcher

All parallel compiler phases (`Lean`, `emcc`, native C, Apple packager scripts) resolve
worker concurrency through the kernel-proved pure functions in `LakeportCli.Build.LeanScheduler`
and execute concurrent `IO.asTask` batches through `runBatchSettled`.

Trust boundary:
- `LeanScheduler` proofs cover pure budget bounds, precedence, zero-worker rejection, and
  checked batch partitioning under standard Lean axioms only.
- `probeMemoryHeadroomMiB` is an unproved best-effort OS/cgroup telemetry hint used ONLY
  on the unconfigured default path (explicit `LAKEPORT_JOBS` / `LAKEPORT_LEAN_JOBS` overrides
  override the memory hint while still enforcing `1..policy.hardMax`).
- `runBatchSettled` provides runtime resource safety (unconditionally awaiting every launched
  `IO.asTask` before returning, rethrowing, or releasing compile locks), verified empirically
  by dedicated failing-first/slow-second and lock-contention regressions. -/

/-- Best-effort, explicitly unproved parser for Linux `/proc/meminfo` `MemAvailable:` (MiB). -/
private def parseMemInfoAvailableMiB (text : String) : Option Nat :=
  (text.splitOn "\n").findSome? fun line =>
    if !line.startsWith "MemAvailable:" then
      none
    else
      let rest := strDrop line "MemAvailable:".length
      let toks := (rest.splitOn " ").filter fun tok => !(strTrim tok).isEmpty
      match toks with
      | first :: _ => (LeanScheduler.parseAsciiNat first).map (· / 1024)
      | [] => none

/-- Best-effort, explicitly unproved parser for Linux cgroup v2 path from `/proc/self/cgroup`. -/
private def parseCgroupV2RelPath (text : String) : Option String :=
  (text.splitOn "\n").findSome? fun line =>
    if line.startsWith "0::" then
      some (strTrim (strDrop line 3))
    else
      none

/-- Best-effort, explicitly unproved host memory headroom probe (MiB).
    Returns `none` on non-Linux hosts or if `/proc/meminfo` is unavailable. -/
private def probeHostMemAvailableMiB : IO (Option Nat) := do
  try
    let p : System.FilePath := "/proc/meminfo"
    if !(← p.pathExists) then return none
    return parseMemInfoAvailableMiB (← IO.FS.readFile p)
  catch _ =>
    return none

/-- Best-effort, explicitly unproved Linux cgroup v2 ancestor headroom probe (MiB).
    Checks the process cgroup and every ancestor up to `/sys/fs/cgroup`, returning the
    minimum finite `(memory.max - memory.current) / 1048576` when present, or `none`
    on non-Linux hosts / unbounded cgroups. -/
private def probeCgroupHeadroomMiB : IO (Option Nat) := do
  try
    let procCg : System.FilePath := "/proc/self/cgroup"
    let cgRoot : System.FilePath := "/sys/fs/cgroup"
    if !(← procCg.pathExists) || !(← cgRoot.pathExists) then return none
    let some rel := parseCgroupV2RelPath (← IO.FS.readFile procCg) | return none
    let segs : Array String := ((rel.splitOn "/").filter fun s => !s.isEmpty).toArray
    let mut minHeadroom : Option Nat := none
    for depth in [0:segs.size + 1] do
      let mut dir := cgRoot
      for idx in [0:depth] do
        dir := dir / segs[idx]!
      let maxPath := dir / "memory.max"
      let curPath := dir / "memory.current"
      if (← maxPath.pathExists) && (← curPath.pathExists) then
        let maxRaw ← IO.FS.readFile maxPath
        let curRaw ← IO.FS.readFile curPath
        if let (some maxBytes, some curBytes) :=
            (LeanScheduler.parseAsciiNat maxRaw, LeanScheduler.parseAsciiNat curRaw) then
          let headroomMiB := (maxBytes - curBytes) / 1048576
          minHeadroom := match minHeadroom with
            | none => some headroomMiB
            | some prev => some (Nat.min prev headroomMiB)
    return minHeadroom
  catch _ =>
    return none

/-- Best-effort, explicitly unproved memory headroom hint (MiB) combining host `MemAvailable`
    and any finite Linux cgroup v2 ancestor limit. All worker-budget theorems quantify
    universally over `Option Nat` and do not depend on OS telemetry accuracy. -/
def probeMemoryHeadroomMiB : IO (Option Nat) := do
  let host ← probeHostMemAvailableMiB
  let cg ← probeCgroupHeadroomMiB
  match host, cg with
  | some h, some c => return some (Nat.min h c)
  | some h, none => return some h
  | none, some c => return some c
  | none, none => return none

/-- Resolve scoped worker concurrency from an optional phase-specific env knob (e.g.
    `LAKEPORT_LEAN_JOBS`) and the common CLI knob (`LAKEPORT_JOBS`), guarded by the
    kernel-proved `LeanScheduler.resolveScopedWorkerBudget`. -/
def resolveScopedWorkerBudgetEnv (phaseVar? : Option String := none)
    (policy : LeanScheduler.WorkerBudgetPolicy := LeanScheduler.defaultWorkerBudgetPolicy) :
    IO (Except String (LeanScheduler.WorkerBudgetDecision × Option Nat)) := do
  let phaseRaw ← match phaseVar? with
    | some v => IO.getEnv v
    | none => pure none
  let commonRaw ← IO.getEnv "LAKEPORT_JOBS"
  let memHeadroomMiB ← probeMemoryHeadroomMiB
  let input : LeanScheduler.ScopedWorkerBudgetInput := {
    phaseRaw
    commonRaw
    memHeadroomMiB
    phaseVarName := phaseVar?.getD "LAKEPORT_JOBS"
    commonVarName := "LAKEPORT_JOBS"
  }
  match LeanScheduler.resolveScopedWorkerBudget policy input with
  | .ok decision => return .ok (decision, memHeadroomMiB)
  | .error err => return .error err.toMessage

/-- Resolve common CLI worker concurrency (`LAKEPORT_JOBS` or default bounded policy). -/
def resolveCommonWorkerBudgetEnv
    (policy : LeanScheduler.WorkerBudgetPolicy := LeanScheduler.defaultWorkerBudgetPolicy) :
    IO (Except String (LeanScheduler.WorkerBudgetDecision × Option Nat)) :=
  resolveScopedWorkerBudgetEnv none policy

/-- Resolve Lean compiler worker concurrency (`LAKEPORT_LEAN_JOBS` > `LAKEPORT_JOBS` > default). -/
def resolveLeanWorkerBudgetEnv
    (policy : LeanScheduler.WorkerBudgetPolicy := LeanScheduler.defaultWorkerBudgetPolicy) :
    IO (Except String (LeanScheduler.WorkerBudgetDecision × Option Nat)) :=
  resolveScopedWorkerBudgetEnv (some "LAKEPORT_LEAN_JOBS") policy

/-- Validate an explicit programmatic worker count via `LeanScheduler.validateWorkerCount`,
    or fall back to `resolveCommonWorkerBudgetEnv` when `explicit? = none`.
    Rejects `0` and any count above `policy.hardMax` before any batch executes. -/
def resolveExplicitOrCommonWorkers (explicit? : Option Nat) (varName : String := "workers")
    (policy : LeanScheduler.WorkerBudgetPolicy := LeanScheduler.defaultWorkerBudgetPolicy) :
    IO (Except String (Nat × String × Option Nat)) := do
  match explicit? with
  | some w =>
    match LeanScheduler.validateWorkerCount policy w varName with
    | .ok validW => return .ok (validW, s!"explicit:{varName}", none)
    | .error err => return .error err.toMessage
  | none =>
    match ← resolveCommonWorkerBudgetEnv policy with
    | .ok (decision, memHint) => return .ok (decision.workers, decision.source.toLabel, memHint)
    | .error msg => return .error msg

/-- Launch one bounded batch of IO workers via `IO.asTask (prio := .dedicated)` and
    unconditionally await (`IO.wait`) EVERY launched task before returning or rethrowing.
    Even if spawning a later task throws an `IO.Error`, every already-launched task is
    awaited to completion first so no orphan worker can survive past lock release. -/
def runBatchSettled {α β : Type} (batch : Array α) (worker : α → IO β) :
    IO (Array (α × Except IO.Error β)) := do
  let mut tasks : Array (α × Task (Except IO.Error β)) := #[]
  let mut spawnErr : Option IO.Error := none
  for item in batch do
    try
      let t ← IO.asTask (prio := .dedicated) (worker item)
      tasks := tasks.push (item, t)
    catch e =>
      spawnErr := some e
      break
  let mut settled : Array (α × Except IO.Error β) := #[]
  for (item, t) in tasks do
    let res ← IO.wait t
    settled := settled.push (item, res)
  if let some e := spawnErr then
    throw e
  return settled

/-- Essential Emscripten `wasm32-emscripten` sysroot archives needed to link compiled Lean Wasm
    without triggering an 8-minute single-threaded sysroot rebuild. -/
private def essentialEmSysrootFiles : Array String := #[
  "crt1.o", "crt1_reactor.o", "crtbegin.o",
  "libc.a", "libc_optz.a", "libc-debug.a",
  "libc++-except.a", "libc++-noexcept.a",
  "libc++abi-except.a", "libc++abi-noexcept.a",
  "libunwind-except.a", "libdlmalloc.a",
  "libcompiler_rt.a", "libcompiler_rt-wasm-sjlj.a",
  "libstubs.a", "libstubs-debug.a", "libnoexit.a",
  "libsockets.a", "libal.a", "libGL.a", "libhtml5.a",
  "libstandalonewasm-nocatch.a"
]

private def emCacheIsWarm (emCache : System.FilePath) : IO Bool := do
  let libDir := emCache / "sysroot/lib/wasm32-emscripten"
  let hasLibc ← (libDir / "libc.a").pathExists
  let hasLibcxx ← (libDir / "libc++-except.a").pathExists
  let hasLibcxxAbi ← (libDir / "libc++abi-except.a").pathExists
  let hasInc ← (emCache / "sysroot/include").pathExists
  pure (hasLibc && hasLibcxx && hasLibcxxAbi && hasInc)

private def seedEmCacheSubset (srcRoot dstRoot : System.FilePath) : IO Bool := do
  let srcLib := srcRoot / "sysroot/lib/wasm32-emscripten"
  if !(← (srcLib / "libc.a").pathExists) || !(← (srcLib / "libc++-except.a").pathExists) then
    return false
  let pid ← IO.Process.getPID
  let now ← Ffi.nowMs
  let tmpDst := System.FilePath.mk (dstRoot.toString ++ s!".seed-{pid}-{now}")
  let dstLib := tmpDst / "sysroot/lib/wasm32-emscripten"
  IO.FS.createDirAll dstLib
  IO.FS.createDirAll (tmpDst / "build")
  IO.FS.createDirAll (tmpDst / "symbol_lists")
  -- Copy sysroot headers & cmake/pkgconfig metadata
  for sub in #["sysroot/include", "sysroot/lib/cmake", "sysroot/lib/pkgconfig"] do
    let sp := srcRoot / sub
    if ← sp.pathExists then
      let dp := tmpDst / sub
      if let some par := dp.parent then IO.FS.createDirAll par
      let r ← IO.Process.output { cmd := "cp", args := #["-a", sp.toString, dp.toString] }
      if r.exitCode != 0 then
        let _ ← IO.Process.output { cmd := "rm", args := #["-rf", tmpDst.toString] }
        return false
  -- Copy essential archives
  for f in essentialEmSysrootFiles do
    let sp := srcLib / f
    if ← sp.pathExists then
      let r ← IO.Process.output { cmd := "cp", args := #["-a", sp.toString, (dstLib / f).toString] }
      if r.exitCode != 0 then
        let _ ← IO.Process.output { cmd := "rm", args := #["-rf", tmpDst.toString] }
        return false
  -- Copy top-level stamps & symbol_lists
  for f in #["sanity.txt", "sysroot_install.stamp"] do
    let sp := srcRoot / f
    if ← sp.pathExists then
      let _ ← IO.Process.output { cmd := "cp", args := #["-a", sp.toString, (tmpDst / f).toString] }
  let symSrc := srcRoot / "symbol_lists"
  if ← symSrc.pathExists then
    let _ ← IO.Process.output { cmd := "cp", args := #["-a", symSrc.toString ++ "/.", (tmpDst / "symbol_lists").toString] }
  -- Atomic publish (if dstRoot doesn't exist yet, rename; otherwise populate into dstRoot)
  if !(← dstRoot.pathExists) then
    if let some par := dstRoot.parent then IO.FS.createDirAll par
    try
      IO.FS.rename tmpDst dstRoot
      return true
    catch _ =>
      -- Concurrent writer won the race; clean up temp
      let _ ← IO.Process.output { cmd := "rm", args := #["-rf", tmpDst.toString] }
      return ← emCacheIsWarm dstRoot
  else
    -- dstRoot already exists (e.g. cold empty em-cache copied from emCacheSource); populate lib files into it
    let r ← IO.Process.output { cmd := "cp", args := #["-a", (tmpDst / ".").toString, dstRoot.toString] }
    let _ ← IO.Process.output { cmd := "rm", args := #["-rf", tmpDst.toString] }
    return (r.exitCode == 0) && (← emCacheIsWarm dstRoot)

/-- Ensure `taskDir/em-cache` contains prebuilt Emscripten sysroot archives (`libc.a`,
    `libc++-except.a`, `libc++abi-except.a`, etc.), seeding from our persistent content-addressed
    runtime cache or the installed Emscripten SDK cache in <0.3s instead of an 8-minute cold build. -/
def ensureWarmEmCache : IO (Bool × String) := do
  let (_, _, emCache, _) ← Toolchain.ensureDirs
  if ← emCacheIsWarm emCache then
    return (true, "already-warm")
  let root ← runtimeCacheRoot
  let clangPath := Toolchain.emsdkDir / "upstream/bin/clang"
  let clangSha ← if ← clangPath.pathExists then Ffi.sha256File clangPath.toString else pure "no-clang"
  let fp := strTake (Ffi.sha256Str (Toolchain.emsdkDir.toString ++ ":" ++ clangSha)) 16
  let sharedEmCache := root / s!"em-cache-{fp}"
  if !(← emCacheIsWarm sharedEmCache) then
    let candidates : Array System.FilePath := #[
      Toolchain.emsdkDir / "upstream/emscripten/cache",
      Toolchain.emCacheSource,
      Toolchain.cacheHome / "lakeport/tasks/lean-cli-v1/em-cache"
    ]
    for cand in candidates do
      if ← emCacheIsWarm cand then
        let ok ← seedEmCacheSubset cand sharedEmCache
        if ok then break
  if ← emCacheIsWarm sharedEmCache then
    let ok ← seedEmCacheSubset sharedEmCache emCache
    if ok then
      return (true, s!"seeded-from-runtime-cache:{sharedEmCache}")
  -- Fallback: try direct seed from SDK cache
  let sdkCache := Toolchain.emsdkDir / "upstream/emscripten/cache"
  if ← emCacheIsWarm sdkCache then
    let ok ← seedEmCacheSubset sdkCache emCache
    if ok then
      return (true, s!"seeded-from-emsdk:{sdkCache}")
  return (false, "cold-em-cache-unavailable")

/-- Sync Emscripten's generated `symbol_lists/*.json` back into the shared runtime cache
    after a successful link so future cold `LAKEPORT_TASK_DIR` runs skip the ~30s sysroot
    archive symbol-indexing pass too. -/
private def syncEmSymbolListsBackImpl : IO Unit := do
  let (_, _, emCache, _) ← Toolchain.ensureDirs
  let srcSyms := emCache / "symbol_lists"
  if !(← srcSyms.pathExists) then return
  let entries ← srcSyms.readDir
  let hasJson := entries.any fun e => e.fileName.endsWith ".json"
  if !hasJson then return
  let root ← runtimeCacheRoot
  let clangPath := Toolchain.emsdkDir / "upstream/bin/clang"
  let clangSha ← if ← clangPath.pathExists then Ffi.sha256File clangPath.toString else pure "no-clang"
  let fp := strTake (Ffi.sha256Str (Toolchain.emsdkDir.toString ++ ":" ++ clangSha)) 16
  let sharedEmCache := root / s!"em-cache-{fp}"
  if !(← emCacheIsWarm sharedEmCache) then return
  let dstSyms := sharedEmCache / "symbol_lists"
  IO.FS.createDirAll dstSyms
  for e in entries do
    if e.fileName.endsWith ".json" then
      let dst := dstSyms / e.fileName
      if !(← dst.pathExists) then
        let pid ← IO.Process.getPID
        let tmp := System.FilePath.mk (dst.toString ++ s!".tmp-{pid}")
        try
          Toolchain.copyFileVerified e.path tmp
          IO.FS.rename tmp dst
        catch _ =>
          if ← tmp.pathExists then
            try IO.FS.removeFile tmp catch _ => pure ()

def syncEmSymbolListsBack : IO Unit :=
  try syncEmSymbolListsBackImpl catch _ => pure ()

/-! ## Fast Dev vs Release Wasm Compiler/Linker Profiles -/

/-- Fast dev/debug Wasm compile flags: `-O1` instead of `-O3` for rapid incremental `.c -> .o`. -/
def cflagsWasmDev : IO (Array String) := do
  let fl ← Toolchain.cflagsWasm
  pure <| fl.map fun f => if f == "-O3" then "-O1" else f

/-- Fast dev/debug Wasm link flags: `-O1` instead of `-O3`, skipping the ~25s Binaryen `-O3` pass
    while retaining `-Wl,--gc-sections` and `--emit-symbol-map`. -/
def ldflagsWasmDev : Array String :=
  Toolchain.ldflagsWasm.map fun f => if f == "-O3" then "-O1" else f

/-! ## Header-Verified Zero-Subprocess Fast Object Cache -/

private def preprocessedFlagsOnly (flags : Array String) : Array String := Id.run do
  let mut out := #[]
  let mut skipNext := false
  for flag in flags do
    if skipNext then
      skipNext := false
    else if #["-I", "-D", "-U", "-include", "-imacros", "-isystem", "-iquote", "-idirafter"].contains flag then
      skipNext := true
    else if #["-I", "-D", "-U", "-include", "-imacros", "-isystem", "-iquote", "-idirafter"].any (fun p => flag.startsWith p) then
      pure ()
    else
      out := out.push flag
  return out

private def objKey (srcSha compiler triple : String) (flags : Array String) : String :=
  let lines := #["lakeport-obj-cache/preprocessed-2", s!"compiler={compiler}", s!"triple={triple}", s!"src={srcSha}"] ++
    flags.map (s!"flag={·}")
  Ffi.sha256Str ("\n".intercalate lines.toList)

private def fastDepKey (rawSrcSha compiler triple : String) (flags : Array String) : String :=
  let lines := #["lakeport-fast-dep/1", s!"compiler={compiler}", s!"triple={triple}", s!"raw_src={rawSrcSha}"] ++
    flags.map (s!"flag={·}")
  Ffi.sha256Str ("\n".intercalate lines.toList)

/-- Extract unique existing header file paths referenced by `# <line> "<path>"` linemarkers in `.i`. -/
private def extractIncludedHeaders (iText : String) (mainSrc : String) : IO (Array String) := do
  let mut seen : Std.HashSet String := {}
  let mut out : Array String := #[]
  for line in iText.splitOn "\n" do
    if line.startsWith "# " then
      let parts := line.splitOn "\""
      if parts.length >= 3 then
        let p := parts[1]!
        if !p.isEmpty && !p.startsWith "<" && p != mainSrc && !seen.contains p then
          seen := seen.insert p
          if ← (System.FilePath.mk p).pathExists then
            out := out.push p
  pure (Toolchain.sortByteOrder out)

private def tryFastCacheHit (cacheDir : System.FilePath) (fKey : String) :
    IO (Option (System.FilePath × String × String × String)) := do
  let depFile := cacheDir / (fKey ++ ".deps.json")
  if !(← depFile.pathExists) then return none
  try
    let j ← Toolchain.loadJson depFile
    let some oKey := (j.getObjValAs? String "key").toOption | return none
    let some prepSha := (j.getObjValAs? String "preprocessed_sha256").toOption | return none
    let some expectedOSha := (j.getObjValAs? String "out_sha256").toOption | return none
    let oPath := cacheDir / (oKey ++ ".o")
    let manPath := cacheDir / (oKey ++ ".o.sha256")
    if !(← oPath.pathExists) || !(← manPath.pathExists) then return none
    let hdrArr ← match j.getObjVal? "headers" with
      | .ok (.arr xs) => pure xs
      | _ => return none
    for item in hdrArr do
      match item with
      | .arr #[.str hp, .str wantSha] =>
        let fp := System.FilePath.mk hp
        if !(← fp.pathExists) then return none
        if (← Ffi.sha256File hp) != wantSha then return none
      | _ => return none
    let actualMan := strTrim (← IO.FS.readFile manPath)
    if actualMan != expectedOSha then return none
    return some (oPath, oKey, prepSha, expectedOSha)
  catch _ =>
    return none

private def writeFastDepManifest (cacheDir : System.FilePath) (fKey oKey prepSha outSha : String)
    (headers : Array String) : IO Unit := do
  let mut hdrJson : Array Lean.Json := #[]
  for hp in headers do
    if ← (System.FilePath.mk hp).pathExists then
      let h ← Ffi.sha256File hp
      hdrJson := hdrJson.push (.arr #[.str hp, .str h])
  let j := Lean.Json.mkObj [
    ("schema", .str "lakeport-fast-dep/1"),
    ("key", .str oKey),
    ("preprocessed_sha256", .str prepSha),
    ("out_sha256", .str outSha),
    ("headers", .arr hdrJson)
  ]
  Toolchain.saveJson (cacheDir / (fKey ++ ".deps.json")) j

structure FastObjJob where
  name : String
  src : System.FilePath
  flags : Array String
  deriving Inhabited

structure FastObjOutcome where
  objects : Array System.FilePath
  hits : Nat
  misses : Nat
  fastHits : Nat
  sharedHits : Nat
  json : Lean.Json
  deriving Inhabited

private def tailStr (s : String) (n : Nat) : String :=
  if s.length > n then strDrop s (s.length - n) else s

/-- Content-addressed parallel object compilation with L1 (project) + L2 (shared runtime-cache)
    and header-verified zero-subprocess fast hits (eliminates ~10s of redundant `emcc -E` calls). -/
def compileObjectsFast (cacheDir : System.FilePath) (profile : String) (jobs : Array FastObjJob)
    (parallelism? : Option Nat := none) (log : String → IO Unit) : IO (Except CliError FastObjOutcome) := do
  let (parallelism, budgetSource, memHeadroomHintMiB) ←
    match ← resolveExplicitOrCommonWorkers parallelism? "emcc-parallelism" with
    | .ok r => pure r
    | .error msg => return .error (.toolError msg)
  let _ ← ensureWarmEmCache
  IO.FS.createDirAll cacheDir
  let rtRoot ← runtimeCacheRoot
  let compiler := Toolchain.emccBin.toString
  let driverSha ← Ffi.sha256File compiler
  let clangSha ← Ffi.sha256File (Toolchain.emsdkDir / "upstream/bin/clang").toString
  let compilerIdentity := compiler ++ ":" ++ driverSha ++ ":" ++ clangSha
  let compFp := strTake (Ffi.sha256Str compilerIdentity) 12
  let sharedObjDir := rtRoot / s!"obj-web-{profile}-{compFp}"
  let disableShared := ((← IO.getEnv "LAKEPORT_NO_SHARED_OBJ_CACHE").getD "") == "1"
  if !disableShared then
    IO.FS.createDirAll sharedObjDir
  let triple := Toolchain.wasmTargetTriple
  let pid ← IO.Process.getPID
  let t0 ← Ffi.nowMs

  let mut objs : Array System.FilePath := Array.replicate jobs.size (System.FilePath.mk "")
  let mut rows : Array (String × Lean.Json) := #[]
  let mut needPreprocess : Array (Nat × FastObjJob × String × String) := #[]
  let mut hits : Nat := 0
  let mut fastHits : Nat := 0
  let mut sharedHits : Nat := 0

  -- Phase 1: Instant header-verified fast hits (L1 project cache, then L2 shared runtime cache)
  for idx in [0:jobs.size] do
    let j := jobs[idx]!
    let srcSha ← Ffi.sha256File j.src.toString
    let fKey := fastDepKey srcSha compilerIdentity triple j.flags
    match ← tryFastCacheHit cacheDir fKey with
    | some (oPath, oKey, prepSha, outSha) =>
      objs := objs.set! idx oPath
      hits := hits + 1
      fastHits := fastHits + 1
      rows := rows.push (j.name, Lean.Json.mkObj [
        ("src_sha256", .str srcSha), ("preprocessed_sha256", .str prepSha),
        ("key", .str oKey), ("cached", .bool true), ("fast_hit", .bool true),
        ("out_sha256", .str outSha)])
    | none =>
      let sharedOpt ← if disableShared then pure none else tryFastCacheHit sharedObjDir fKey
      match sharedOpt with
      | some (sPath, oKey, prepSha, outSha) =>
        -- Materialize into L1 cacheDir for project isolation
        let dstO := cacheDir / (oKey ++ ".o")
        let dstMan := cacheDir / (oKey ++ ".o.sha256")
        if !(← dstO.pathExists) then
          Toolchain.copyFileVerified sPath dstO
        if !(← dstMan.pathExists) then
          IO.FS.writeFile dstMan (outSha ++ "\n")
        let sDep := sharedObjDir / (fKey ++ ".deps.json")
        if ← sDep.pathExists then
          Toolchain.copyFileVerified sDep (cacheDir / (fKey ++ ".deps.json"))
        objs := objs.set! idx dstO
        hits := hits + 1
        fastHits := fastHits + 1
        sharedHits := sharedHits + 1
        rows := rows.push (j.name, Lean.Json.mkObj [
          ("src_sha256", .str srcSha), ("preprocessed_sha256", .str prepSha),
          ("key", .str oKey), ("cached", .bool true), ("fast_hit", .bool true),
          ("shared_runtime_cache", .bool true), ("out_sha256", .str outSha)])
      | none =>
        needPreprocess := needPreprocess.push (idx, j, srcSha, fKey)

  -- Phase 2: Parallel preprocessing (`emcc -E`) + parallel compilation (`emcc -c`) under ONE lock hold
  let mut pending : Array (Nat × FastObjJob × String × String × String × String × System.FilePath × Array String) := #[]
  let mut preFailures : Array Diag := #[]
  if !needPreprocess.isEmpty then
    let preBatches ← match LeanScheduler.partitionJobsChecked LeanScheduler.defaultWorkerBudgetPolicy
        parallelism needPreprocess "emcc-parallelism" with
      | .ok bs => pure bs
      | .error err => return .error (.toolError err.toMessage)
    let preSettled ← Toolchain.withCompileLocks do
      let mut acc : Array ((Nat × FastObjJob × String × String) × Except IO.Error (Toolchain.RunEmResult × System.FilePath)) := #[]
      for batch in preBatches do
        let settled ← runBatchSettled batch fun (idx, j, _, _) => do
          let scratch := cacheDir / s!".preprocess-{pid}-{idx}.i"
          let r ← Toolchain.runEmUnlocked Toolchain.emccBin (j.flags ++ #["-E", j.src.toString, "-o", scratch.toString])
          pure (r, scratch)
        let mut batchFailed := false
        for item in settled do
          acc := acc.push item
          match item.2 with
          | .error _ => batchFailed := true
          | .ok (r, _) => if r.exitCode != 0 then batchFailed := true
        -- Every task in `batch` has settled above; do not launch the next batch after failure.
        if batchFailed then
          break
      pure acc

    let mut anyPreFailed := false
    for (_, res) in preSettled do
      match res with
      | .error _ => anyPreFailed := true
      | .ok (pre, _) => if pre.exitCode != 0 then anyPreFailed := true

    for ((idx, j, srcSha, fKey), res) in preSettled do
      match res with
      | .ok (pre, scratch) =>
        if pre.exitCode != 0 then
          if ← scratch.pathExists then try IO.FS.removeFile scratch catch _ => pure ()
          preFailures := preFailures.push {
            file := j.src.toString, line := 1, col := 1,
            message := "emcc preprocessing failed: " ++ tailStr pre.stderr 3000, code := "emcc-preprocess"
          }
        else if anyPreFailed then
          if ← scratch.pathExists then try IO.FS.removeFile scratch catch _ => pure ()
        else
          let prepSha ← Ffi.sha256File scratch.toString
          if (← Ffi.sha256File j.src.toString) != srcSha then
            IO.FS.removeFile scratch
            preFailures := preFailures.push {
              file := j.src.toString, line := 1, col := 1,
              message := "C source changed during preprocessing", code := "inputs-changed"
            }
          else
            let iText ← IO.FS.readFile scratch
            let hdrs ← extractIncludedHeaders iText j.src.toString
            let oKey := objKey prepSha compilerIdentity triple j.flags
            let oPath := cacheDir / (oKey ++ ".o")
            let manPath := cacheDir / (oKey ++ ".o.sha256")
            let sharedO := sharedObjDir / (oKey ++ ".o")
            let sharedMan := sharedObjDir / (oKey ++ ".o.sha256")
            let mut hit := false
            let mut hitSha := ""
            if (← oPath.pathExists) && (← manPath.pathExists) then
              let expected := strTrim (← IO.FS.readFile manPath)
              let actual ← Ffi.sha256File oPath.toString
              if expected != actual then
                IO.FS.removeFile scratch
                return .error (.buildFailed #[{ file := oPath.toString, line := 1, col := 1, message := "Cached object SHA256 mismatch", code := "object-tamper" }] "emcc")
              hit := true; hitSha := actual
            else if !disableShared && (← sharedO.pathExists) && (← sharedMan.pathExists) then
              let expected := strTrim (← IO.FS.readFile sharedMan)
              let actual ← Ffi.sha256File sharedO.toString
              if expected == actual then
                Toolchain.copyFileVerified sharedO oPath
                IO.FS.writeFile manPath (actual ++ "\n")
                hit := true; hitSha := actual; sharedHits := sharedHits + 1
            if hit then
              IO.FS.removeFile scratch
              writeFastDepManifest cacheDir fKey oKey prepSha hitSha hdrs
              if !disableShared then
                writeFastDepManifest sharedObjDir fKey oKey prepSha hitSha hdrs
              objs := objs.set! idx oPath
              hits := hits + 1
              rows := rows.push (j.name, Lean.Json.mkObj [
                ("src_sha256", .str srcSha), ("preprocessed_sha256", .str prepSha),
                ("key", .str oKey), ("cached", .bool true), ("out_sha256", .str hitSha)])
            else
              let prepared := cacheDir / (oKey ++ ".i")
              if ← prepared.pathExists then
                if (← Ffi.sha256File prepared.toString) != prepSha then
                  IO.FS.removeFile scratch
                  return .error (.buildFailed #[{ file := prepared.toString, line := 1, col := 1, message := "Cached preprocessed input SHA256 mismatch", code := "input-tamper" }] "emcc")
                IO.FS.removeFile scratch
              else
                IO.FS.rename scratch prepared
              objs := objs.set! idx oPath
              pending := pending.push (idx, j, srcSha, fKey, prepSha, oKey, oPath, hdrs)
      | .error e =>
        preFailures := preFailures.push { file := j.src.toString, line := 1, col := 1, message := s!"emcc preprocess worker error: {e}", code := "emcc-preprocess" }

  if !preFailures.isEmpty then
    return .error (.buildFailed preFailures "emcc")

  let mut batches : Nat := 0
  let mut failures : Array Diag := #[]
  if !pending.isEmpty then
    let compileBatches ← match LeanScheduler.partitionJobsChecked LeanScheduler.defaultWorkerBudgetPolicy
        parallelism pending "emcc-parallelism" with
      | .ok bs => pure bs
      | .error err => return .error (.toolError err.toMessage)
    let (compileSettled, executedBatches, anyCompileFailed) ← Toolchain.withCompileLocks do
      let mut acc : Array ((Nat × FastObjJob × String × String × String × String × System.FilePath × Array String) × Except IO.Error (Toolchain.RunEmResult × System.FilePath × String)) := #[]
      let mut ranBatches : Nat := 0
      let mut failedAny := false
      for batch in compileBatches do
        ranBatches := ranBatches + 1
        let settled ← runBatchSettled batch fun (_, j, _, _, prepSha, oKey, oPath, _) => do
          let tmp : System.FilePath := oPath.toString ++ s!".tmp-{pid}-{strTake oKey 8}"
          let r ← Toolchain.runEmUnlocked Toolchain.emccBin (preprocessedFlagsOnly j.flags ++ #["-c", (cacheDir / (oKey ++ ".i")).toString, "-o", tmp.toString])
          if r.exitCode == 0 then
            if (← Ffi.sha256File (cacheDir / (oKey ++ ".i")).toString) != prepSha then
              if ← tmp.pathExists then try IO.FS.removeFile tmp catch _ => pure ()
              throw <| IO.userError "Preprocessed input changed during compilation"
            let outputSha ← Ffi.sha256File tmp.toString
            pure (r, tmp, outputSha)
          else
            if ← tmp.pathExists then try IO.FS.removeFile tmp catch _ => pure ()
            pure (r, tmp, "")
        let mut batchFailed := false
        for item in settled do
          acc := acc.push item
          match item.2 with
          | .error _ => batchFailed := true
          | .ok (r, _, _) => if r.exitCode != 0 then batchFailed := true
        -- Every task in `batch` has settled above; do not launch the next batch after failure.
        if batchFailed then
          failedAny := true
          break
      if failedAny then
        for (_, res) in acc do
          if let .ok (_, tmp, _) := res then
            if ← tmp.pathExists then try IO.FS.removeFile tmp catch _ => pure ()
      pure (acc, ranBatches, failedAny)
    batches := executedBatches
    for ((_, j, srcSha, fKey, prepSha, oKey, oPath, hdrs), res) in compileSettled do
      match res with
      | .ok (r, tmp, outputSha) =>
        if r.exitCode != 0 then
          failures := failures.push {
            file := j.src.toString, line := 1, col := 1,
            message := s!"emcc failed (exit {r.exitCode}) for {j.name}: " ++ tailStr r.stderr 3000, code := "emcc"
          }
        else if !anyCompileFailed then
          IO.FS.rename tmp oPath
          let man := cacheDir / (oKey ++ ".o.sha256")
          let manTmp := System.FilePath.mk (man.toString ++ s!".tmp-{pid}")
          IO.FS.writeFile manTmp (outputSha ++ "\n")
          IO.FS.rename manTmp man
          writeFastDepManifest cacheDir fKey oKey prepSha outputSha hdrs
          if !disableShared then
            let sO := sharedObjDir / (oKey ++ ".o")
            if !(← sO.pathExists) then
              let sTmp := System.FilePath.mk (sO.toString ++ s!".tmp-{pid}")
              try
                Toolchain.copyFileVerified oPath sTmp
                IO.FS.rename sTmp sO
                IO.FS.writeFile (sharedObjDir / (oKey ++ ".o.sha256")) (outputSha ++ "\n")
                writeFastDepManifest sharedObjDir fKey oKey prepSha outputSha hdrs
              catch _ =>
                if ← sTmp.pathExists then try IO.FS.removeFile sTmp catch _ => pure ()
          let secJson : Lean.Json := match Lean.JsonNumber.fromFloat? r.seconds with
            | .inr n => .num n | .inl _ => .num 0
          rows := rows.push (j.name, Lean.Json.mkObj [
            ("src_sha256", .str srcSha), ("preprocessed_sha256", .str prepSha),
            ("key", .str oKey), ("cached", .bool false),
            ("out_sha256", .str outputSha), ("seconds", secJson)])
          log s!"  emcc {j.name} {r.seconds}s"
      | .error e =>
        failures := failures.push { file := j.src.toString, line := 1, col := 1, message := s!"emcc worker error for {j.name}: {e}", code := "emcc" }

  let t1 ← Ffi.nowMs
  if !failures.isEmpty then
    return .error (.buildFailed failures "emcc")
  let misses := pending.size
  let compileSecs := Float.ofNat (t1 - t0).toNat / 1000.0
  let compileSecsJson : Lean.Json := match Lean.JsonNumber.fromFloat? compileSecs with
    | .inr n => .num n | .inl _ => .num 0
  let json := Lean.Json.mkObj [
    ("dir", .str cacheDir.toString),
    ("shared_dir", .str sharedObjDir.toString),
    ("profile", .str profile),
    ("key", .str "sha256(preprocessed C, header-verified fast manifest, driver+clang hashes, flags, triple)"),
    ("compiler", .str compiler),
    ("driver_sha256", .str driverSha), ("clang_sha256", .str clangSha),
    ("triple", .str triple),
    ("hits", .num hits),
    ("fast_hits", .num fastHits),
    ("shared_hits", .num sharedHits),
    ("misses", .num misses),
    ("parallelism", .num parallelism),
    ("worker_budget", .num parallelism),
    ("worker_budget_source", .str budgetSource),
    ("memory_headroom_hint_mib", match memHeadroomHintMiB with | some m => .num m | none => .null),
    ("batches", .num batches),
    ("locks", .arr (Toolchain.locks.map Lean.Json.str)),
    ("compile_seconds", compileSecsJson),
    ("objects", Lean.Json.mkObj rows.toList)
  ]
  return .ok { objects := objs, hits, misses, fastHits, sharedHits, json }

/-! ## Sound Link-Time `Init` / `Std` / `Closure` Initializer Tree-Shaker -/

structure SymGraph where
  objTag : Std.HashMap String String := {}
  defs : Std.HashMap String (Array String) := {}
  undefs : Std.HashMap String (Array String) := {}

private def isModInitSym (s : String) : Bool :=
  s.startsWith "initialize_" || s.startsWith "runtime_initialize_" ||
  s.startsWith "builtin_initialize_" || s.startsWith "meta_initialize_"

private def parseNmPosixSinglePass (tag : String) (nmOut : String) (g0 : SymGraph) : SymGraph := Id.run do
  let mut g := g0
  let mut cur : String := ""
  let mut idx : Nat := 0
  for line in nmOut.splitOn "\n" do
    if line.endsWith ":" then
      let mem := strTake line (line.length - 1)
      idx := idx + 1
      cur := s!"{tag}#{idx}:{mem}"
      if !g.objTag.contains cur then
        g := { g with objTag := g.objTag.insert cur tag }
    else
      let t := strTrimStart line
      if !t.isEmpty then
        if cur.isEmpty then
          idx := idx + 1
          cur := s!"{tag}#{idx}:single"
          g := { g with objTag := g.objTag.insert cur tag }
        let sym := strTakeWhile t (fun c => c != ' ' && c != '\t')
        let rest := strTrimStart (strDrop t sym.length)
        let symType := strTakeWhile rest (fun c => c != ' ' && c != '\t')
        if !sym.isEmpty && !symType.isEmpty then
          if symType == "U" || symType == "u" || symType == "w" then
            let prev := g.undefs.getD cur #[]
            g := { g with undefs := g.undefs.insert cur (prev.push sym) }
          else
            let prev := g.defs.getD cur #[]
            g := { g with defs := g.defs.insert cur (prev.push sym) }
  return g

def scanPathsWithNm (nmBin : System.FilePath) (envVars : Array (String × Option String))
    (tag : String) (paths : Array System.FilePath) (g0 : SymGraph) : IO SymGraph := do
  if paths.isEmpty then return g0
  let pArgs := paths.map (·.toString)
  let r ← IO.Process.output { cmd := nmBin.toString, args := #["-g", "-P"] ++ pArgs, env := envVars }
  if r.exitCode != 0 then
    throw <| IO.userError s!"{nmBin} -g -P failed ({tag}): {tailStr r.stderr 1000}"
  pure (parseNmPosixSinglePass tag r.stdout g0)

private def serializeSymGraph (g : SymGraph) : String := Id.run do
  let mut lines : Array String := #["lakeport-symgraph/2"]
  for (obj, tag) in g.objTag.toArray do
    lines := lines.push s!"O\t{tag}\t{obj}"
    for s in g.defs.getD obj #[] do
      lines := lines.push s!"D\t{obj}\t{s}"
    for s in g.undefs.getD obj #[] do
      lines := lines.push s!"U\t{obj}\t{s}"
  return "\n".intercalate lines.toList ++ "\n"

private def deserializeSymGraph (raw : String) : Option SymGraph := Id.run do
  let lines := raw.splitOn "\n"
  if lines.head? != some "lakeport-symgraph/2" then return none
  let mut g : SymGraph := {}
  for line in lines.drop 1 do
    if line.isEmpty then continue
    let parts := line.splitOn "\t"
    match parts with
    | ["O", tag, obj] =>
      g := { g with objTag := g.objTag.insert obj tag }
    | ["D", obj, sym] =>
      g := { g with defs := g.defs.insert obj ((g.defs.getD obj #[]).push sym) }
    | ["U", obj, sym] =>
      g := { g with undefs := g.undefs.insert obj ((g.undefs.getD obj #[]).push sym) }
    | _ => pure ()
  return some g

/-- Load or build the persistent content-addressed archive symbol graph for `(closure, Std, Init, leanrt)`.
    Cached under `~/.cache/lakeport/runtime-cache/symgraph-<sha>.tsv`. -/
def loadCachedArchiveSymGraph (nmBin : System.FilePath) (envVars : Array (String × Option String))
    (taggedArchives : Array (String × System.FilePath)) : IO (SymGraph × Bool) := do
  let root ← runtimeCacheRoot
  let mut keyParts : Array String := #["symgraph-v3", nmBin.toString]
  for (tag, p) in taggedArchives do
    let h ← Ffi.sha256File p.toString
    keyParts := keyParts.push s!"{tag}={h}"
  let gHash := strTake (Ffi.sha256Str ("\n".intercalate keyParts.toList)) 24
  let cacheFile := root / s!"symgraph-{gHash}.tsv"
  if ← cacheFile.pathExists then
    let raw ← IO.FS.readFile cacheFile
    if let some g := deserializeSymGraph raw then
      return (g, true)
  let mut g : SymGraph := {}
  for (tag, p) in taggedArchives do
    g ← scanPathsWithNm nmBin envVars tag #[p] g
  let pid ← IO.Process.getPID
  let tmp := System.FilePath.mk (cacheFile.toString ++ s!".tmp-{pid}")
  IO.FS.writeFile tmp (serializeSymGraph g)
  IO.FS.rename tmp cacheFile
  return (g, false)

structure TreeshakePlan where
  cSource : String
  liveInit : Nat
  totalInit : Nat
  liveStd : Nat
  totalStd : Nat
  liveClosure : Nat
  totalClosure : Nat
  deadStubCount : Nat
  liveInitCallCount : Nat
  deriving Inhabited

/-- Compute the sound `Init` + `Std` + `Closure` initializer tree-shaking C source from `appObjs`
    and the archive symbol graph. Mandatory runtime core (`Init_Core`, `Init_Prelude`, `Init_System_IO`)
    is always retained; every live module's initializer is still executed (idempotently) in dependency
    order through dead aggregators; dead modules' initializers become 1-line no-op stubs so the linker
    never pulls dead `.o` files out of `libInit.a`, `libStd.a`, or `libComponentEntry2Closure.a`. -/
def computeTreeshakePlan (g : SymGraph) : TreeshakePlan := Id.run do
  -- Map defined symbol -> defining object (prefer app > closure > Std > Init > leanrt)
  let mut symToObj : Std.HashMap String String := {}
  for prioTag in #["leanrt", "Init", "Std", "closure", "app"] do
    for (obj, tag) in g.objTag.toArray do
      if tag == prioTag then
        for s in g.defs.getD obj #[] do
          symToObj := symToObj.insert s obj

  -- Seed live set with all app objects + mandatory core Init objects
  let mut live : Std.HashSet String := {}
  let mut queue : Array String := #[]
  for (obj, tag) in g.objTag.toArray do
    let oDefs := g.defs.getD obj #[]
    let isMandatoryCore :=
      tag == "Init" &&
      ((obj.splitOn "Init_Core.").length > 1 ||
       (obj.splitOn "Init_Prelude.").length > 1 ||
       (obj.splitOn "Init_System_IO.").length > 1 ||
       oDefs.contains "initialize_Init_Core" ||
       oDefs.contains "initialize_Init_Prelude" ||
       oDefs.contains "initialize_Init_System_IO")
    if tag == "app" || isMandatoryCore then
      if !live.contains obj then
        live := live.insert obj
        queue := queue.push obj

  -- BFS over non-initializer symbol references
  let mut qHead : Nat := 0
  while qHead < queue.size do
    let o := queue[qHead]!
    qHead := qHead + 1
    for u in g.undefs.getD o #[] do
      if isModInitSym u then continue
      if let some t := symToObj.get? u then
        if !live.contains t then
          live := live.insert t
          queue := queue.push t

  -- Build init-call edges across Init, Std, closure AND partition live vs dead initializers
  let mut initEdges : Std.HashMap String (Array String) := {}
  let mut liveInitSet : Std.HashSet String := {}
  let mut liveInitList : Array String := #[]
  let mut liveStdList : Array String := #[]
  let mut deadInits : Std.HashSet String := {}
  let mut totalInit : Nat := 0; let mut liveInitCnt : Nat := 0
  let mut totalStd : Nat := 0; let mut liveStdCnt : Nat := 0
  let mut totalClosure : Nat := 0; let mut liveClosureCnt : Nat := 0

  for (obj, tag) in g.objTag.toArray do
    if tag != "Init" && tag != "Std" && tag != "closure" then continue
    let isLive := live.contains obj
    if tag == "Init" then totalInit := totalInit + 1; if isLive then liveInitCnt := liveInitCnt + 1
    else if tag == "Std" then totalStd := totalStd + 1; if isLive then liveStdCnt := liveStdCnt + 1
    else if tag == "closure" then totalClosure := totalClosure + 1; if isLive then liveClosureCnt := liveClosureCnt + 1

    let oDefs := g.defs.getD obj #[]
    let oUndefs := g.undefs.getD obj #[]
    let mut calledInits : Array String := #[]
    for u in oUndefs do
      if u.startsWith "initialize_" then
        calledInits := calledInits.push u
    for s in oDefs do
      if isModInitSym s then
        if isLive then
          if s.startsWith "initialize_" then
            if !liveInitSet.contains s then
              liveInitSet := liveInitSet.insert s
              if tag == "Init" then liveInitList := liveInitList.push s
              else if tag == "Std" then liveStdList := liveStdList.push s
        else
          deadInits := deadInits.insert s
        if s.startsWith "initialize_" && !calledInits.isEmpty then
          initEdges := initEdges.insert s calledInits

  liveInitList := Toolchain.sortByteOrder liveInitList
  liveStdList := Toolchain.sortByteOrder liveStdList

  -- Collect dead initializers referenced directly by any live object (these may need forwarding
  -- to transitively reachable live initializers through dead aggregator modules!)
  let mut refdDeadByLive : Std.HashSet String := {}
  for o in queue do
    for u in g.undefs.getD o #[] do
      if deadInits.contains u then
        refdDeadByLive := refdDeadByLive.insert u
  -- Always include initialize_Init and initialize_Std if dead
  if deadInits.contains "initialize_Init" then refdDeadByLive := refdDeadByLive.insert "initialize_Init"
  if deadInits.contains "initialize_Std" then refdDeadByLive := refdDeadByLive.insert "initialize_Std"

  let deadSorted := Toolchain.sortByteOrder deadInits.toArray
  let mut allForwardedLive : Std.HashSet String := {}
  let mut bodyLines : Array String := #[]

  for d in deadSorted do
    if refdDeadByLive.contains d && d.startsWith "initialize_" then
      -- Iterative DFS through dead aggregators to find all reachable live initializers
      let mut vis : Std.HashSet String := {}
      let mut stack : Array String := #[d]
      let mut targets : Array String := #[]
      while !stack.isEmpty do
        let u := stack.back!
        stack := stack.pop
        if vis.contains u then continue
        vis := vis.insert u
        for v in Toolchain.sortByteOrder (initEdges.getD u #[]) do
          if liveInitSet.contains v then
            if !vis.contains v then
              vis := vis.insert v
              targets := targets.push v
          else if deadInits.contains v && !vis.contains v then
            stack := stack.push v
      if d == "initialize_Init" then
        for s in liveInitList do
          if !targets.contains s then targets := targets.push s
      else if d == "initialize_Std" then
        for s in liveStdList do
          if !targets.contains s then targets := targets.push s
      for t in targets do allForwardedLive := allForwardedLive.insert t
      if targets.isEmpty then
        bodyLines := bodyLines.push s!"lean_object* {d}(uint8_t builtin) \{ return lp_ts_noop(builtin); }"
      else
        bodyLines := bodyLines.push s!"static uint8_t _G_lpts_{d} = 0;"
        bodyLines := bodyLines.push s!"lean_object* {d}(uint8_t builtin) \{"
        bodyLines := bodyLines.push s!"  lean_object* res;"
        bodyLines := bodyLines.push s!"  if (_G_lpts_{d}) return lean_io_result_mk_ok(lean_box(0));"
        bodyLines := bodyLines.push s!"  _G_lpts_{d} = 1;"
        for t in targets do
          bodyLines := bodyLines.push s!"  res = {t}(builtin); if (lean_io_result_is_error(res)) return res; lean_dec_ref(res);"
        bodyLines := bodyLines.push "  return lean_io_result_mk_ok(lean_box(0));"
        bodyLines := bodyLines.push "}"
    else
      -- Unreferenced or non-aggregator dead initializer: pure 1-line no-op stub so even if
      -- another archive member's initializer references it, the dead object is never pulled in.
      bodyLines := bodyLines.push s!"lean_object* {d}(uint8_t builtin) \{ return lp_ts_noop(builtin); }"

  let mut headerLines : Array String := #[
    "/* Generated by LakeportCli.WasmCache initializer tree-shaker (sound live-closure subset). */",
    "#include <lean/lean.h>",
    "static inline lean_object* lp_ts_noop(uint8_t builtin) { (void)builtin; return lean_io_result_mk_ok(lean_box(0)); }"
  ]
  for s in Toolchain.sortByteOrder allForwardedLive.toArray do
    headerLines := headerLines.push s!"lean_object* {s}(uint8_t builtin);"

  let cSource := "\n".intercalate (headerLines ++ bodyLines).toList ++ "\n"
  {
    cSource
    liveInit := liveInitCnt
    totalInit
    liveStd := liveStdCnt
    totalStd
    liveClosure := liveClosureCnt
    totalClosure
    deadStubCount := deadSorted.size
    liveInitCallCount := allForwardedLive.size
  }

structure TreeshakeOutcome where
  stubObj : System.FilePath
  json : Lean.Json
  deriving Inhabited

/-- Generate and compile (content-addressed cached!) `init_treeshake.o` for Wasm linking.
    Place `stubObj` BEFORE `Toolchain.baseLibs` on the `em++` link line. -/
def buildWasmInitTreeshake (cacheDir : System.FilePath) (profile : String) (appObjs : Array System.FilePath)
    (release : Bool) : IO (Except String (Option TreeshakeOutcome)) := do
  if ((← IO.getEnv "LAKEPORT_NO_INIT_TREESHAKE").getD "") == "1" then
    return .ok none
  let t0 ← Ffi.nowMs
  try
    let envVars ← Toolchain.buildEnv
    let taggedArchives : Array (String × System.FilePath) := #[
      ("closure", Toolchain.closureArchive),
      ("Std", Toolchain.stdArchive),
      ("Init", Toolchain.webrtDir / "build/init/libInit.a"),
      ("leanrt", Toolchain.webrtDir / "build/leanrt/libleanrt.a")
    ]
    let (baseGraph, symGraphCached) ← loadCachedArchiveSymGraph Toolchain.llvmNmBin envVars taggedArchives
    let fullGraph ← scanPathsWithNm Toolchain.llvmNmBin envVars "app" appObjs baseGraph
    let plan := computeTreeshakePlan fullGraph
    let cSha := Ffi.sha256Str plan.cSource
    let optFlag := if release then "-Oz" else "-O1"
    let flags : Array String := #[
      optFlag, "-DNDEBUG", "-ffunction-sections", "-fdata-sections",
      "-fwasm-exceptions", "-DLEAN_EMSCRIPTEN",
      "-I", (Toolchain.webrtDir / "build/include").toString
    ]
    let stubKey := strTake (Ffi.sha256Str (cSha ++ ":" ++ Toolchain.emccBin.toString ++ ":" ++ " ".intercalate flags.toList)) 24
    let tsDir := cacheDir / "treeshake"
    IO.FS.createDirAll tsDir
    let stubC := tsDir / s!"init_treeshake_{stubKey}.c"
    let stubO := tsDir / s!"init_treeshake_{stubKey}.o"
    let mut objCached := false
    if ← stubO.pathExists then
      objCached := true
    else
      IO.FS.writeFile stubC plan.cSource
      let r ← Toolchain.runEm Toolchain.emccBin (flags ++ #["-c", stubC.toString, "-o", stubO.toString])
      if r.exitCode != 0 then
        return .error s!"init_treeshake compile failed: {tailStr r.stderr 1500}"
    let t1 ← Ffi.nowMs
    let secs := Float.ofNat (t1 - t0).toNat / 1000.0
    let j := Lean.Json.mkObj [
      ("enabled", .bool true),
      ("profile", .str profile),
      ("symgraph_cached", .bool symGraphCached),
      ("stub_obj_cached", .bool objCached),
      ("stub_key", .str stubKey),
      ("live_init", .num plan.liveInit),
      ("total_init", .num plan.totalInit),
      ("live_std", .num plan.liveStd),
      ("total_std", .num plan.totalStd),
      ("live_closure", .num plan.liveClosure),
      ("total_closure", .num plan.totalClosure),
      ("dead_stubs", .num plan.deadStubCount),
      ("forwarded_live_inits", .num plan.liveInitCallCount),
      ("seconds", match Lean.JsonNumber.fromFloat? secs with
        | .inr n => Lean.Json.num n
        | .inl _ => Lean.Json.num 0)
    ]
    return .ok (some { stubObj := stubO, json := j })
  catch e =>
    return .error s!"init_treeshake error: {e}"

/-! ## Deterministic Brotli Pre-compression (via built-in Node `node:zlib`) -/

/-- Compress `p` to `<p>.br` using Brotli via Node's built-in `zlib.brotliCompressSync`.
    Returns `(rawBytes, brotliBytes)` or `none` if `node` is unavailable. -/
def brotliKeep (p : System.FilePath) (quality : Nat := 11) : IO (Option (Nat × Nat)) := do
  let nodeCmd := ((← IO.getEnv "LAKEPORT_NODE").filter (fun s => !(strTrim s).isEmpty)).getD "node"
  let brPath : System.FilePath := p.toString ++ ".br"
  let script := s!"const fs=require('fs'),z=require('zlib');const b=fs.readFileSync(process.argv[1]);const o=z.brotliCompressSync(b,\{params:\{[z.constants.BROTLI_PARAM_QUALITY]:{quality}}});fs.writeFileSync(process.argv[2],o);console.log(b.length+' '+o.length);"
  let r ← try IO.Process.output { cmd := nodeCmd, args := #["-e", script, p.toString, brPath.toString] }
    catch _ => return none
  if r.exitCode != 0 then return none
  let parts := (strTrim r.stdout).splitOn " "
  match parts with
  | [a, b] =>
    match a.toNat?, b.toNat? with
    | some raw, some br => return some (raw, br)
    | _, _ => return none
  | _ => return none

end LakeportCli.WasmCache
