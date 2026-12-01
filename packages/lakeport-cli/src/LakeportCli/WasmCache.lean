import Std.Data.HashMap
import Std.Data.HashSet
import Lean.Data.Json
import LakeportCli.Ffi
import LakeportCli.Types
import LakeportCli.Toolchain
import LakeportCli.Build.LeanScheduler
import LakeportCli.InitSemanticSpec
import LakeportCli.InitCParser
import LakeportCli.InitSemanticPlanner
import LakeportCli.InitArtifactBridge
import LakeportCli.InitObjectAudit

namespace LakeportCli.WasmCache

open LakeportCli.Build
open LakeportCli.InitSemanticSpec

/-! ## Content-Addressed Web Wasm Runtime Cache, Fast Object Cache & Initializer Tree-Shaker

Content-addressed object caching and checked initializer optimization. Compiler,
archive and host execution remain explicit trust boundaries; measured component
results do not establish a universal size or build-time guarantee. -/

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
    if ← Toolchain.isCompileCancelled then
      spawnErr := some (IO.userError "compile cancelled")
      break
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
      try
        Toolchain.copyDirRecursive sp dp
      catch _ =>
        Toolchain.removeDirRecursiveSafe tmpDst
        return false
  -- Copy essential archives
  for f in essentialEmSysrootFiles do
    let sp := srcLib / f
    if ← sp.pathExists then
      try
        Toolchain.copyDirRecursive sp (dstLib / f)
      catch _ =>
        Toolchain.removeDirRecursiveSafe tmpDst
        return false
  -- Copy top-level stamps & symbol_lists
  for f in #["sanity.txt", "sysroot_install.stamp"] do
    let sp := srcRoot / f
    if ← sp.pathExists then
      try Toolchain.copyDirRecursive sp (tmpDst / f) catch _ => pure ()
  let symSrc := srcRoot / "symbol_lists"
  if ← symSrc.pathExists then
    try Toolchain.copyDirRecursive symSrc (tmpDst / "symbol_lists") catch _ => pure ()
  -- Atomic publish (if dstRoot doesn't exist yet, rename; otherwise populate into dstRoot)
  if !(← dstRoot.pathExists) then
    if let some par := dstRoot.parent then IO.FS.createDirAll par
    try
      IO.FS.rename tmpDst dstRoot
      return true
    catch _ =>
      -- Concurrent writer won the race; clean up temp
      Toolchain.removeDirRecursiveSafe tmpDst
      return ← emCacheIsWarm dstRoot
  else
    -- dstRoot already exists (e.g. cold empty em-cache copied from emCacheSource); populate lib files into it
    let ok ← try
      Toolchain.copyDirRecursive tmpDst dstRoot
      pure true
    catch _ => pure false
    Toolchain.removeDirRecursiveSafe tmpDst
    return ok && (← emCacheIsWarm dstRoot)

/-! ### Emscripten `sanity.txt` reconciliation

Emscripten records `<version>|<LLVM_ROOT>|<clang major.minor>` in `$EM_CACHE/sanity.txt` and, when
the recorded line differs from the one it computes, logs "config changed, clearing cache" and erases
the whole cache (`tools/shared.py` `check_sanity`). A bundled or seeded em-cache therefore carries the
*producer machine's* LLVM path, and on any other install the first `emcc` call erased the prebuilt
sysroot and rebuilt libc/libc++/compiler-rt inside the release link (measured: 268 s of a 299 s
"link" on t3-dev at load 2–4; ~20 min of the 1245 s benchmark link at load 55–60).

The archives do not depend on the LLVM path. They depend on the compiler and the Emscripten system
library sources. `reconcileEmCacheSanity` removes a stale `sanity.txt` only when the recorded
compiler identity matches the local one. Emscripten then regenerates the file itself on its next run.
No path is guessed. Otherwise the cache is left for Emscripten to clear, and the caller reports an
explicit rebuild warning:
* Bundles carrying `lakeport-em-cache.json` (`lakeport.em-cache/1`) are matched on the local
  `clang` sha256 and the exact Emscripten version. The archive hashes are checked at first use.
* Legacy bundles without the record are matched on the clang `major.minor` and on the Emscripten
  version, ignoring a `-git` suffix. The report labels this `legacy-version-match`. -/

/-- Outcome of reconciling `$EM_CACHE/sanity.txt` with the local Emscripten toolchain. -/
structure EmSanityOutcome where
  /-- `absent` · `current` · `reconciled` · `foreign` · `unparsable`. -/
  status : String
  /-- Which identity check admitted a reconciliation (`provenance-record` · `legacy-version-match`). -/
  basis : String := ""
  recorded : String := ""
  detail : String := ""
  deriving Inhabited

def EmSanityOutcome.toJson (o : EmSanityOutcome) : Lean.Json :=
  Lean.Json.mkObj [("status", .str o.status), ("basis", .str o.basis),
    ("recorded", .str o.recorded), ("detail", .str o.detail)]

/-- `true` when Emscripten will erase this cache on its next run. -/
def EmSanityOutcome.willClear (o : EmSanityOutcome) : Bool :=
  o.status == "foreign" || o.status == "unparsable"

/-- Strip quotes, whitespace and a trailing `-git` from an Emscripten version string. -/
def emVersionBase (v : String) : String :=
  let t := strTrim ((strTrim v).replace "\"" "")
  if t.endsWith "-git" then strTake t (t.length - 4) else t

/-- `major.minor` from `clang --version` output (`… clang version 17.0.0 …`), as Emscripten parses it. -/
def parseClangMajorMinor (out : String) : Option String := Id.run do
  for line in out.splitOn "\n" do
    let parts := (line.splitOn " ").filter (· != "")
    let mut prevVersion := false
    for w in parts do
      if prevVersion then
        let comps := w.splitOn "."
        match comps with
        | maj :: mi :: _ =>
          if !maj.isEmpty && maj.all Char.isDigit && !mi.isEmpty && mi.all Char.isDigit then
            return some s!"{maj}.{mi}"
        | _ => pure ()
      prevVersion := w == "version" || w == "Version"
  return none

private def localEmscriptenVersion : IO String := do
  let p := Toolchain.emsdkDir / "upstream/emscripten/emscripten-version.txt"
  if ← p.pathExists then pure (strTrim ((← IO.FS.readFile p).replace "\"" "")) else pure ""

private def localClangMajorMinor : IO String := do
  let clang := Toolchain.emsdkDir / "upstream/bin" / Toolchain.exeName "clang"
  try
    let r ← IO.Process.output { cmd := clang.toString, args := #["--version"] }
    pure ((parseClangMajorMinor r.stdout).getD "")
  catch _ => pure ""

/-- Pure admission decision for a recorded sanity line, given the local identity. Exposed for tests. -/
def decideEmSanity (recorded localVersion localRoot localClang : String)
    (record? : Option (String × String)) (localClangSha : String) : EmSanityOutcome :=
  match (strTrim recorded).splitOn "|" with
  | [ver, root, clangVer] =>
    if ver == localVersion && root == localRoot && clangVer == localClang then
      { status := "current", recorded }
    else
      match record? with
      | some (recVersion, recClangSha) =>
        if recClangSha == localClangSha && emVersionBase recVersion == emVersionBase localVersion
            && clangVer == localClang then
          { status := "reconciled", basis := "provenance-record", recorded }
        else
          { status := "foreign", recorded,
            detail := s!"provenance record clang {strTake recClangSha 12}/emscripten {recVersion} ≠ local clang {strTake localClangSha 12}/emscripten {localVersion}" }
      | none =>
        if !localClang.isEmpty && clangVer == localClang && !localVersion.isEmpty
            && emVersionBase ver == emVersionBase localVersion then
          { status := "reconciled", basis := "legacy-version-match", recorded }
        else
          { status := "foreign", recorded,
            detail := s!"recorded emscripten {ver}/clang {clangVer} ≠ local emscripten {localVersion}/clang {localClang}" }
  | _ => { status := "unparsable", recorded }

-- Regression: the benchmark bundle's line (dev path, `-git` build) against a consumer install.
#guard parseClangMajorMinor "clang version 17.0.0 (https://github.com/llvm/llvm-project abc)\nTarget: wasm32" == some "17.0"
#guard parseClangMajorMinor "no version here" == none
#guard (decideEmSanity "3.1.44-git|/home/dev/emsdk-3.1.44/upstream/bin|17.0" "3.1.44"
  "/home/consumer/emsdk-3.1.44/upstream/bin" "17.0" none "").status == "reconciled"
#guard (decideEmSanity "3.1.44-git|/home/dev/emsdk-3.1.44/upstream/bin|17.0" "3.1.44"
  "/home/consumer/emsdk-3.1.44/upstream/bin" "17.0" none "").basis == "legacy-version-match"
#guard (decideEmSanity "3.1.44|/a/upstream/bin|17.0" "3.1.44" "/a/upstream/bin" "17.0" none "").status == "current"
-- A different compiler or Emscripten release must not be admitted: Emscripten clears and rebuilds.
#guard (decideEmSanity "3.1.50|/a/upstream/bin|18.1" "3.1.44" "/b/upstream/bin" "17.0" none "").status == "foreign"
#guard (decideEmSanity "3.1.44|/a/upstream/bin|17.0" "3.1.44" "/b/upstream/bin" "17.0"
  (some ("3.1.44", "aaaa")) "bbbb").status == "foreign"
#guard (decideEmSanity "3.1.44|/a/upstream/bin|17.0" "3.1.44" "/b/upstream/bin" "17.0"
  (some ("3.1.44", "aaaa")) "aaaa").basis == "provenance-record"
#guard (decideEmSanity "garbage" "3.1.44" "/b" "17.0" none "").status == "unparsable"

/-- Read the `lakeport.em-cache/1` provenance record (`emscripten_version`, `clang_sha256`, `archives`). -/
private def readEmCacheRecord (root : System.FilePath) :
    IO (Option (String × String × List (String × String))) := do
  let p := root / "lakeport-em-cache.json"
  if !(← p.pathExists) then return none
  match Lean.Json.parse (← IO.FS.readFile p) with
  | .error _ => return none
  | .ok j =>
    if (j.getObjValAs? String "schema").toOption != some "lakeport.em-cache/1" then return none
    let ver := (j.getObjValAs? String "emscripten_version").toOption.getD ""
    let sha := (j.getObjValAs? String "clang_sha256").toOption.getD ""
    let archives : List (String × String) :=
      match j.getObjVal? "archives" with
      | .ok (.obj kvs) => kvs.toList.filterMap fun (k, v) =>
          match v with | .str h => some (k, h) | _ => none
      | _ => []
    return some (ver, sha, archives)

/-- Remove a stale `sanity.txt` from `emCache` when the recorded compiler identity matches the local
    toolchain, so Emscripten regenerates it instead of erasing the prebuilt sysroot. -/
def reconcileEmCacheSanity (emCache : System.FilePath) : IO EmSanityOutcome := do
  let sanity := emCache / "sanity.txt"
  if !(← sanity.pathExists) then
    -- First use of a fresh cache: Emscripten will accept whatever archives are present, so check
    -- them against the provenance record (if shipped) and drop mismatches so they are rebuilt.
    let mut dropped : Array String := #[]
    if let some (_, _, archives) ← readEmCacheRecord emCache then
      for (rel, want) in archives do
        let f := emCache / rel
        if ← f.pathExists then
          if (← Ffi.sha256File f.toString) != want then
            try IO.FS.removeFile f; dropped := dropped.push rel catch _ => pure ()
    return if dropped.isEmpty then { status := "absent" }
      else { status := "absent", detail := s!"removed {dropped.size} archive(s) not matching lakeport-em-cache.json: {", ".intercalate dropped.toList}" }
  let recorded := strTrim (← IO.FS.readFile sanity)
  let localVersion ← localEmscriptenVersion
  let localRoot := (Toolchain.emsdkDir / "upstream/bin").toString
  let localClang ← localClangMajorMinor
  -- Fast path: nothing to do (avoids hashing clang on every build).
  if recorded == s!"{localVersion}|{localRoot}|{localClang}" then
    return { status := "current", recorded }
  let record? ← readEmCacheRecord emCache
  let clangPath := Toolchain.emsdkDir / "upstream/bin" / Toolchain.exeName "clang"
  let localClangSha ← if record?.isSome && (← clangPath.pathExists) then Ffi.sha256File clangPath.toString else pure ""
  let mut out := decideEmSanity recorded localVersion localRoot localClang
    (record?.map fun (v, s, _) => (v, s)) localClangSha
  if out.status == "reconciled" then
    -- With a record, the shipped archives must still be the ones it describes.
    if let some (_, _, archives) := record? then
      for (rel, want) in archives do
        let f := emCache / rel
        if ← f.pathExists then
          let got ← Ffi.sha256File f.toString
          if got != want then
            out := { out with status := "foreign", basis := "", detail := s!"archive {rel} sha256 {strTake got 12} ≠ record {strTake want 12}" }
            break
    if out.status == "reconciled" then
      try IO.FS.removeFile sanity catch _ => pure ()
  return out

/-- Ensure `taskDir/em-cache` contains prebuilt Emscripten sysroot archives (`libc.a`,
    `libc++-except.a`, `libc++abi-except.a`, etc.), seeding from our persistent content-addressed
    runtime cache or the installed Emscripten SDK cache in <0.3s instead of an 8-minute cold build. -/
private def ensureWarmEmCacheLibs : IO (Bool × String) := do
  let (_, _, emCache, _) ← Toolchain.ensureDirs
  if ← emCacheIsWarm emCache then
    return (true, "already-warm")
  let root ← runtimeCacheRoot
  let clangPath := Toolchain.emsdkDir / "upstream/bin" / Toolchain.exeName "clang"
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

/-- Warm the task em-cache and reconcile its `sanity.txt` (see `reconcileEmCacheSanity`). Returns
    `(usable, description)`. `usable = false` means Emscripten will build sysroot libraries on this
    run (cold or foreign cache), which callers must report explicitly. -/
def ensureWarmEmCacheStatus : IO (Bool × String × EmSanityOutcome) := do
  let (warm, how) ← ensureWarmEmCacheLibs
  let (_, _, emCache, _) ← Toolchain.ensureDirs
  let sanity ← try reconcileEmCacheSanity emCache catch e =>
    pure { status := "unparsable", detail := s!"reconcile failed: {e}" }
  pure (warm && !sanity.willClear, how, sanity)

def ensureWarmEmCache : IO (Bool × String) := do
  let (ok, how, sanity) ← ensureWarmEmCacheStatus
  pure (ok, s!"{how}; sanity={sanity.status}{if sanity.basis.isEmpty then "" else "(" ++ sanity.basis ++ ")"}")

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
  let clangPath := Toolchain.emsdkDir / "upstream/bin" / Toolchain.exeName "clang"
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
  let clangSha ← Ffi.sha256File (Toolchain.emsdkDir / "upstream/bin" / Toolchain.exeName "clang").toString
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
    let preSettled ← match ← Toolchain.withCompileLocksExcept (do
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
    ) with
    | .ok r => pure r
    | .error e => return .error e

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
    let (compileSettled, executedBatches, anyCompileFailed) ← match ← Toolchain.withCompileLocksExcept (do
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
    ) with
    | .ok r => pure r
    | .error e => return .error e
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

/-! ## Verified Descriptor-Driven Initializer Admission (`symgraph/4` + `init-desc/1` + `stub/3` + VD-NFIE) -/

/-! ### Pure Lexicographic & Bijective Escape Codec (Cache Key Preimage Injectivity) -/

def charListLt : List Char → List Char → Bool
  | [], [] => false
  | [], _ :: _ => true
  | _ :: _, [] => false
  | a :: as, b :: bs =>
    if a.toNat == b.toNat then charListLt as bs
    else Nat.blt a.toNat b.toNat

def strCodepointLt (a b : String) : Bool :=
  charListLt a.toList b.toList

theorem charListLt_irrefl (xs : List Char) : charListLt xs xs = false := by
  induction xs with
  | nil => rfl
  | cons x xs ih => simp [charListLt, ih]

theorem strCodepointLt_irrefl (s : String) : strCodepointLt s s = false :=
  charListLt_irrefl s.toList

private theorem string_eq_of_toList_eq {a b : String} (h : a.toList = b.toList) : a = b := by
  have h1 := congrArg String.ofList h
  rw [String.ofList_toList, String.ofList_toList] at h1
  exact h1

def escapeChar (c : Char) : List Char :=
  if c == '\\' then ['\\', '\\']
  else if c == '\t' then ['\\', 't']
  else if c == '\n' then ['\\', 'n']
  else if c == '\r' then ['\\', 'r']
  else if c == '\x00' then ['\\', '0']
  else [c]

def escapeChars : List Char → List Char
  | [] => []
  | c :: cs => escapeChar c ++ escapeChars cs

def unescapeChars : List Char → Option (List Char)
  | [] => some []
  | c :: rest =>
    if c == '\\' then
      match rest with
      | 't' :: tail => (unescapeChars tail).map ('\t' :: ·)
      | 'n' :: tail => (unescapeChars tail).map ('\n' :: ·)
      | 'r' :: tail => (unescapeChars tail).map ('\r' :: ·)
      | '0' :: tail => (unescapeChars tail).map ('\x00' :: ·)
      | '\\' :: tail => (unescapeChars tail).map ('\\' :: ·)
      | _ => none
    else if c == '\t' || c == '\n' || c == '\r' || c == '\x00' then
      none
    else
      (unescapeChars rest).map (c :: ·)

def escapeField (s : String) : String :=
  String.ofList (escapeChars s.toList)

def unescapeField (s : String) : Option String :=
  (unescapeChars s.toList).map String.ofList

theorem unescapeChars_escapeChars (cs : List Char) :
    unescapeChars (escapeChars cs) = some cs := by
  induction cs with
  | nil => rfl
  | cons c cs ih =>
    by_cases h1 : c = '\\'
    · subst h1
      change (unescapeChars (escapeChars cs)).map ('\\' :: ·) = some ('\\' :: cs)
      rw [ih]; rfl
    · by_cases h2 : c = '\t'
      · subst h2
        change (unescapeChars (escapeChars cs)).map ('\t' :: ·) = some ('\t' :: cs)
        rw [ih]; rfl
      · by_cases h3 : c = '\n'
        · subst h3
          change (unescapeChars (escapeChars cs)).map ('\n' :: ·) = some ('\n' :: cs)
          rw [ih]; rfl
        · by_cases h4 : c = '\r'
          · subst h4
            change (unescapeChars (escapeChars cs)).map ('\r' :: ·) = some ('\r' :: cs)
            rw [ih]; rfl
          · by_cases h5 : c = '\x00'
            · subst h5
              change (unescapeChars (escapeChars cs)).map ('\x00' :: ·) = some ('\x00' :: cs)
              rw [ih]; rfl
            · have hb1 : (c == '\\') = false := beq_false_of_ne h1
              have hb2 : (c == '\t') = false := beq_false_of_ne h2
              have hb3 : (c == '\n') = false := beq_false_of_ne h3
              have hb4 : (c == '\r') = false := beq_false_of_ne h4
              have hb5 : (c == '\x00') = false := beq_false_of_ne h5
              have hec : escapeChar c = [c] := by simp [escapeChar, hb1, hb2, hb3, hb4, hb5]
              rw [escapeChars, hec, List.singleton_append]
              unfold unescapeChars
              simp [hb1, hb2, hb3, hb4, hb5, ih]

theorem unescapeField_escapeField (s : String) :
    unescapeField (escapeField s) = some s := by
  unfold unescapeField escapeField
  rw [String.toList_ofList, unescapeChars_escapeChars]
  simp [String.ofList_toList]

theorem escapeChars_injective {a b : List Char} (h : escapeChars a = escapeChars b) : a = b := by
  have h1 := congrArg unescapeChars h
  rw [unescapeChars_escapeChars, unescapeChars_escapeChars] at h1
  injection h1

theorem escapeField_injective {a b : String} (h : escapeField a = escapeField b) : a = b := by
  have h1 := congrArg unescapeField h
  rw [unescapeField_escapeField, unescapeField_escapeField] at h1
  injection h1

theorem escapeChar_no_delim (c d : Char)
    (hd : d = '\t' ∨ d = '\n' ∨ d = '\r' ∨ d = '\x00') :
    d ∉ escapeChar c := by
  by_cases h1 : c = '\\'
  · subst h1; rcases hd with rfl | rfl | rfl | rfl <;> decide
  · by_cases h2 : c = '\t'
    · subst h2; rcases hd with rfl | rfl | rfl | rfl <;> decide
    · by_cases h3 : c = '\n'
      · subst h3; rcases hd with rfl | rfl | rfl | rfl <;> decide
      · by_cases h4 : c = '\r'
        · subst h4; rcases hd with rfl | rfl | rfl | rfl <;> decide
        · by_cases h5 : c = '\x00'
          · subst h5; rcases hd with rfl | rfl | rfl | rfl <;> decide
          · have hb1 : (c == '\\') = false := beq_false_of_ne h1
            have hb2 : (c == '\t') = false := beq_false_of_ne h2
            have hb3 : (c == '\n') = false := beq_false_of_ne h3
            have hb4 : (c == '\r') = false := beq_false_of_ne h4
            have hb5 : (c == '\x00') = false := beq_false_of_ne h5
            simp [escapeChar, hb1, hb2, hb3, hb4, hb5]
            rcases hd with rfl | rfl | rfl | rfl
            · intro heq; exact h2 heq.symm
            · intro heq; exact h3 heq.symm
            · intro heq; exact h4 heq.symm
            · intro heq; exact h5 heq.symm

theorem escapeChars_no_delim (cs : List Char) (d : Char)
    (hd : d = '\t' ∨ d = '\n' ∨ d = '\r' ∨ d = '\x00') :
    d ∉ escapeChars cs := by
  induction cs with
  | nil => simp [escapeChars]
  | cons c cs ih =>
    unfold escapeChars
    intro hmem
    rw [List.mem_append] at hmem
    rcases hmem with hhead | htail
    · exact escapeChar_no_delim c d hd hhead
    · exact ih htail

def splitUntilChar (delim : Char) : List Char → Option (List Char × List Char)
  | [] => none
  | c :: cs =>
    if c == delim then some ([], cs)
    else
      match splitUntilChar delim cs with
      | some (pfx, rest) => some (c :: pfx, rest)
      | none => none

theorem splitUntilChar_append (delim : Char) (xs ys : List Char) (hno : delim ∉ xs) :
    splitUntilChar delim (xs ++ delim :: ys) = some (xs, ys) := by
  induction xs with
  | nil => simp [splitUntilChar]
  | cons x xs ih =>
    have hx : x ≠ delim := fun heq => hno (by rw [heq]; exact List.Mem.head _)
    have hxs : delim ∉ xs := fun hmem => hno (List.Mem.tail _ hmem)
    have hxb : (x == delim) = false := beq_false_of_ne hx
    simp [splitUntilChar, hxb, ih hxs]

def encodeKeyPairChars (k v : String) : List Char :=
  escapeChars k.toList ++ ['\t'] ++ escapeChars v.toList ++ ['\n']

def encodeKeyFieldsChars : List (String × String) → List Char
  | [] => []
  | (k, v) :: rest => encodeKeyPairChars k v ++ encodeKeyFieldsChars rest

/-- Canonical unambiguous preimage string hashed with SHA-256 for cache keys. -/
def encodeKeyFields (fields : List (String × String)) : String :=
  String.ofList (encodeKeyFieldsChars fields)

theorem encodeKeyPairChars_split (k v : String) (tail : List Char) :
    splitUntilChar '\n' (encodeKeyPairChars k v ++ tail) =
      some (escapeChars k.toList ++ '\t' :: escapeChars v.toList, tail) := by
  have hno1 : '\n' ∉ escapeChars k.toList := escapeChars_no_delim k.toList '\n' (Or.inr (Or.inl rfl))
  have hno2 : '\n' ∉ escapeChars v.toList := escapeChars_no_delim v.toList '\n' (Or.inr (Or.inl rfl))
  have hnoPair : '\n' ∉ (escapeChars k.toList ++ '\t' :: escapeChars v.toList) := by
    intro hmem
    rw [List.mem_append] at hmem
    rcases hmem with hk | hv
    · exact hno1 hk
    · cases hv with
      | tail _ hv' => exact hno2 hv'
  have hassoc : encodeKeyPairChars k v ++ tail =
      (escapeChars k.toList ++ '\t' :: escapeChars v.toList) ++ '\n' :: tail := by
    simp [encodeKeyPairChars, List.append_assoc]
  rw [hassoc]
  exact splitUntilChar_append '\n' (escapeChars k.toList ++ '\t' :: escapeChars v.toList) tail hnoPair

theorem encodeKeyFieldsChars_injective (xs ys : List (String × String))
    (h : encodeKeyFieldsChars xs = encodeKeyFieldsChars ys) : xs = ys := by
  induction xs generalizing ys with
  | nil =>
    cases ys with
    | nil => rfl
    | cons q ys' =>
      have hs := congrArg (splitUntilChar '\n') h
      simp only [encodeKeyFieldsChars] at hs
      rw [encodeKeyPairChars_split] at hs
      simp [splitUntilChar] at hs
  | cons p xs' ih =>
    cases ys with
    | nil =>
      have hs := congrArg (splitUntilChar '\n') h
      simp only [encodeKeyFieldsChars] at hs
      rw [encodeKeyPairChars_split] at hs
      simp [splitUntilChar] at hs
    | cons q ys' =>
      have hs := congrArg (splitUntilChar '\n') h
      simp only [encodeKeyFieldsChars] at hs
      rw [encodeKeyPairChars_split, encodeKeyPairChars_split] at hs
      injection hs with hpair_tail
      injection hpair_tail with hpair htail
      have htab := congrArg (splitUntilChar '\t') hpair
      rw [splitUntilChar_append '\t' (escapeChars p.1.toList) (escapeChars p.2.toList)
            (escapeChars_no_delim p.1.toList '\t' (Or.inl rfl)),
          splitUntilChar_append '\t' (escapeChars q.1.toList) (escapeChars q.2.toList)
            (escapeChars_no_delim q.1.toList '\t' (Or.inl rfl))] at htab
      injection htab with hkv
      injection hkv with hk hv
      have hkEq : p.1 = q.1 := string_eq_of_toList_eq (escapeChars_injective hk)
      have hvEq : p.2 = q.2 := string_eq_of_toList_eq (escapeChars_injective hv)
      have hpq : p = q := by
        cases p; cases q; simp only at hkEq hvEq; subst hkEq; subst hvEq; rfl
      have hrest : xs' = ys' := ih ys' htail
      subst hpq; subst hrest; rfl

theorem encodeKeyFields_injective (xs ys : List (String × String))
    (h : encodeKeyFields xs = encodeKeyFields ys) : xs = ys := by
  unfold encodeKeyFields at h
  have hl := congrArg String.toList h
  rw [String.toList_ofList, String.toList_ofList] at hl
  exact encodeKeyFieldsChars_injective xs ys hl

private theorem tagList_append_sentinel_inj (tag sentinel : String) (hne : tag ≠ sentinel)
    (xs ys : List String) (tx ty : List (String × String))
    (h : xs.map (fun v => (tag, v)) ++ (sentinel, "") :: tx =
         ys.map (fun v => (tag, v)) ++ (sentinel, "") :: ty) :
    xs = ys ∧ tx = ty := by
  induction xs generalizing ys with
  | nil =>
    cases ys with
    | nil =>
      simp only [List.map_nil, List.nil_append] at h
      injection h with _ ht
      exact ⟨rfl, ht⟩
    | cons y ys' =>
      simp only [List.map_nil, List.map_cons, List.nil_append, List.cons_append] at h
      injection h with hp _
      injection hp with htag _
      exact absurd htag.symm hne
  | cons x xs' ih =>
    cases ys with
    | nil =>
      simp only [List.map_nil, List.map_cons, List.nil_append, List.cons_append] at h
      injection h with hp _
      injection hp with htag _
      exact absurd htag hne
    | cons y ys' =>
      simp only [List.map_cons, List.cons_append] at h
      injection h with hp hrest
      injection hp with _ hxy
      have ⟨hxs, ht⟩ := ih ys' hrest
      subst hxy; subst hxs; exact ⟨rfl, ht⟩

private theorem tagPairs_append_sentinel_inj (kTag vTag sentinel : String) (hne : kTag ≠ sentinel)
    (xs ys : List (String × String)) (tx ty : List (String × String))
    (h : (xs.flatMap fun p => [(kTag, p.1), (vTag, p.2)]) ++ (sentinel, "") :: tx =
         (ys.flatMap fun p => [(kTag, p.1), (vTag, p.2)]) ++ (sentinel, "") :: ty) :
    xs = ys ∧ tx = ty := by
  induction xs generalizing ys with
  | nil =>
    cases ys with
    | nil =>
      simp only [List.flatMap_nil, List.nil_append] at h
      injection h with _ ht
      exact ⟨rfl, ht⟩
    | cons q ys' =>
      simp only [List.flatMap_nil, List.flatMap_cons, List.nil_append, List.cons_append] at h
      injection h with hp _
      injection hp with htag _
      exact absurd htag.symm hne
  | cons p xs' ih =>
    cases ys with
    | nil =>
      simp only [List.flatMap_nil, List.flatMap_cons, List.nil_append, List.cons_append] at h
      injection h with hp _
      injection hp with htag _
      exact absurd htag hne
    | cons q ys' =>
      simp only [List.flatMap_cons, List.cons_append, List.nil_append] at h
      injection h with h1 hrest1
      injection hrest1 with h2 hrest2
      injection h1 with _ hk
      injection h2 with _ hv
      have hpq : p = q := by
        cases p; cases q; simp only at hk hv; subst hk; subst hv; rfl
      have ⟨hxs, ht⟩ := ih ys' hrest2
      subst hpq; subst hxs; exact ⟨rfl, ht⟩

/-! ### Unified Clean-Environment Isolation & Content-Keyed `symgraph/4` / `stub/3` Keys -/

/-- Strictly allowlisted host loader/toolchain variables preserved under `inheritEnv := false`.
    Per-invocation scratch `TMPDIR`/`TEMP`/`TMP` is passed to child processes at runtime for
    scratch isolation but EXCLUDED from semantic cache keys so warm runs hit across tmp dirs. -/
def cleanEnvPlatformAllowlist : List String := []

def cleanEnvWasmAllowlist : List String :=
  cleanEnvPlatformAllowlist ++ ["EM_CONFIG", "EM_CACHE", "EMSDK", "EMSDK_NODE", "EMSDK_PYTHON"]

def computeCleanEnvKeyDigest (hashFn : String → String)
    (cleanHomeId compilerDir : String) (platformVars : List (String × String)) : String :=
  let fields : List (String × String) :=
    [("schema", "lakeport-clean-env-boundary/1"),
     ("inherit_env", "false"),
     ("lc_all", "C"),
     ("ccache_disable", "1"),
     ("clean_home_id", cleanHomeId),
     ("compiler_dir", compilerDir)] ++
    (platformVars.flatMap fun (k, v) => [("env_k", k), ("env_v", v)])
  hashFn (encodeKeyFields fields)

def buildCleanSubprocessEnv (cleanHome scratchTmp compilerDir : System.FilePath)
    (platformVars : List (String × String)) : Array (String × Option String) :=
  let base : Array (String × Option String) := #[
    ("PATH", some s!"{compilerDir}:/usr/bin:/bin"),
    ("HOME", some cleanHome.toString),
    ("XDG_CONFIG_HOME", some cleanHome.toString),
    ("XDG_CACHE_HOME", some cleanHome.toString),
    ("TMPDIR", some scratchTmp.toString),
    ("TEMP", some scratchTmp.toString),
    ("TMP", some scratchTmp.toString),
    ("LC_ALL", some "C"),
    ("CCACHE_DISABLE", some "1")
  ]
  platformVars.foldl (init := base) fun acc (k, v) => acc.push (k, some v)

/-- Ensure a stable, verified-empty clean-home directory under persistent disk cache
    (`~/.cache/lakeport/runtime-cache/clean-home-v1`). Never `/dev/shm`; fails closed if
    any user config files or dotfiles appear inside it. -/
def ensureVerifiedCleanHome : IO System.FilePath := do
  let root ← runtimeCacheRoot
  let cleanHome := root / "clean-home-v1"
  Toolchain.assertNotDevShm "cleanHome" cleanHome
  IO.FS.createDirAll cleanHome
  let entries ← cleanHome.readDir
  if !entries.isEmpty then
    throw <| IO.userError s!"cleanHome {cleanHome} is non-empty ({entries.size} entries); refusing polluted clean-home"
  pure cleanHome

def collectCleanEnvPlatformVars (allowlist : List String) : IO (List (String × String)) := do
  let mut out : List (String × String) := []
  for k in allowlist do
    if let some v ← IO.getEnv k then
      if !v.isEmpty then
        out := out ++ [(k, v)]
  pure out

/-- Acquire a single per-key advisory `flock` lock file for atomic cache publish,
    falling back to a portable `mkdir` lock directory when `flock`/`timeout` are absent (e.g. macOS). -/
def withCacheKeyLock {α : Type} (lockPath : System.FilePath) (act : IO α)
    (timeoutSec : Nat := 120) : IO α := do
  Toolchain.assertNotDevShm "cache key lock" lockPath
  if timeoutSec == 0 then throw <| IO.userError "cache lock lifetime must be positive"
  let flockBin : System.FilePath := "/usr/bin/flock"
  let timeoutBin : System.FilePath := "/usr/bin/timeout"
  if !(← flockBin.pathExists) || !(← timeoutBin.pathExists) then
    return ← Toolchain.withMkdirLockDir (Toolchain.lockDirPathFor lockPath.toString) act
  if let some par := lockPath.parent then IO.FS.createDirAll par
  Toolchain.assertNotDevShm "cache key lock" lockPath
  let child ← IO.Process.spawn {
    cmd := flockBin.toString
    args := #["-n", lockPath.toString, timeoutBin.toString, toString timeoutSec,
              "/bin/sh", "-c", "echo LAKEPORT_CACHE_LOCK_HELD; read _lp_rel || true"]
    stdin := .piped
    stdout := .piped
    stderr := .inherit
  }
  let killAndWait : IO Unit := do
    try child.kill catch _ => pure ()
    let _ ← try child.wait catch _ => pure 0
  let line ← try child.stdout.getLine catch e => killAndWait; throw e
  if strTrim line != "LAKEPORT_CACHE_LOCK_HELD" then
    killAndWait
    throw <| IO.userError s!"could not acquire cache key lock {lockPath}"
  let release : IO Unit := do
    let ok ← try child.stdin.putStrLn "release"; child.stdin.flush; pure true catch _ => pure false
    if !ok then try child.kill catch _ => pure ()
    let _ ← try child.wait catch _ => pure 0
  try
    let r ← act
    release
    pure r
  catch e =>
    release
    throw e

/-- Content-addressed archive descriptor for `lakeport-symgraph/4`.
    Keyed strictly by `(linkPos, tag, archiveSha256, mode)` — NEVER volatile temp archive paths. -/
structure ArchiveContentSpec where
  linkPos       : Nat
  tag           : String
  archiveSha256 : String
  mode          : ArchiveLinkMode := .singlePass
  deriving Repr, Inhabited, BEq, DecidableEq

structure SymGraphKeyInputV4 where
  nmRealPath        : String
  nmSha256          : String
  cleanHomeId       : String := defaultCleanHomeId
  cleanEnvKeyDigest : String
  archives          : List ArchiveContentSpec
  deriving Repr, Inhabited, BEq, DecidableEq

def symGraphKeyFieldsV4 (k : SymGraphKeyInputV4) : List (String × String) :=
  [("schema", symGraphKeySchemaV4),
   ("nm_real_path", k.nmRealPath),
   ("nm_sha256", k.nmSha256),
   ("clean_home_id", k.cleanHomeId),
   ("clean_env_key_digest", k.cleanEnvKeyDigest)] ++
  (k.archives.flatMap fun a =>
    [("arch_pos", toString a.linkPos),
     ("arch_tag", a.tag),
     ("arch_sha256", a.archiveSha256),
     ("arch_mode", a.mode.toTag)]) ++
  [("end_archives", "")]

def encodeSymGraphKeyV4Preimage (k : SymGraphKeyInputV4) : String :=
  encodeKeyFields (symGraphKeyFieldsV4 k)

def computeSymGraphKeyV4 (hashFn : String → String) (k : SymGraphKeyInputV4) : String :=
  hashFn (encodeSymGraphKeyV4Preimage k)

private theorem toString_nat_injective {a b : Nat} (h : toString a = toString b) : a = b := by
  have hr : a.repr = b.repr := by
    rw [← Nat.toString_eq_repr, ← Nat.toString_eq_repr]
    exact h
  have hd : Nat.toDigits 10 a = Nat.toDigits 10 b := by
    rw [← Nat.toList_repr, ← Nat.toList_repr, hr]
  have hv := congrArg (fun ds => Nat.ofDigitChars 10 ds 0) hd
  rw [Nat.ofDigitChars_ten_toDigits, Nat.ofDigitChars_ten_toDigits] at hv
  exact hv

private theorem archiveLinkMode_toTag_injective {a b : ArchiveLinkMode} (h : a.toTag = b.toTag) : a = b := by
  cases a <;> cases b <;> simp_all [ArchiveLinkMode.toTag]

private theorem tagArchivesV4_append_sentinel_inj (xs ys : List ArchiveContentSpec)
    (tx ty : List (String × String))
    (h : (xs.flatMap fun a => [("arch_pos", toString a.linkPos), ("arch_tag", a.tag),
                               ("arch_sha256", a.archiveSha256), ("arch_mode", a.mode.toTag)]) ++
         ("end_archives", "") :: tx =
         (ys.flatMap fun a => [("arch_pos", toString a.linkPos), ("arch_tag", a.tag),
                               ("arch_sha256", a.archiveSha256), ("arch_mode", a.mode.toTag)]) ++
         ("end_archives", "") :: ty) :
    xs = ys ∧ tx = ty := by
  induction xs generalizing ys with
  | nil =>
    cases ys with
    | nil =>
      simp only [List.flatMap_nil, List.nil_append] at h
      injection h with _ ht
      exact ⟨rfl, ht⟩
    | cons b ys' =>
      simp only [List.flatMap_nil, List.flatMap_cons, List.nil_append, List.cons_append] at h
      injection h with hp _
      injection hp with htag _
      simp at htag
  | cons a xs' ih =>
    cases ys with
    | nil =>
      simp only [List.flatMap_nil, List.flatMap_cons, List.nil_append, List.cons_append] at h
      injection h with hp _
      injection hp with htag _
      simp at htag
    | cons b ys' =>
      simp only [List.flatMap_cons, List.cons_append, List.nil_append] at h
      injection h with h1 hr1
      injection hr1 with h2 hr2
      injection hr2 with h3 hr3
      injection hr3 with h4 hr4
      injection h1 with _ hpos
      injection h2 with _ htag
      injection h3 with _ hsha
      injection h4 with _ hmode
      have hposEq : a.linkPos = b.linkPos := toString_nat_injective hpos
      have hmodeEq : a.mode = b.mode := archiveLinkMode_toTag_injective hmode
      have hab : a = b := by
        cases a; cases b; simp only at hposEq htag hsha hmodeEq
        subst hposEq; subst htag; subst hsha; subst hmodeEq; rfl
      have ⟨hxs, ht⟩ := ih ys' hr4
      subst hab; subst hxs; exact ⟨rfl, ht⟩

theorem symGraphKeyFieldsV4_injective (a b : SymGraphKeyInputV4)
    (h : symGraphKeyFieldsV4 a = symGraphKeyFieldsV4 b) : a = b := by
  unfold symGraphKeyFieldsV4 at h
  simp only [List.cons_append] at h
  injection h with _ h1
  injection h1 with hnm h2
  injection h2 with hnms h3
  injection h3 with hch h4
  injection h4 with hce hrest
  injection hnm with _ hnmEq
  injection hnms with _ hnmsEq
  injection hch with _ hchEq
  injection hce with _ hceEq
  have ⟨hArch, _⟩ := tagArchivesV4_append_sentinel_inj a.archives b.archives [] [] hrest
  cases a; cases b
  simp only at hnmEq hnmsEq hchEq hceEq hArch
  subst hnmEq; subst hnmsEq; subst hchEq; subst hceEq; subst hArch; rfl

theorem encodeSymGraphKeyV4Preimage_injective (a b : SymGraphKeyInputV4)
    (h : encodeSymGraphKeyV4Preimage a = encodeSymGraphKeyV4Preimage b) : a = b :=
  symGraphKeyFieldsV4_injective a b (encodeKeyFields_injective _ _ h)

/-- Full 64-hex content-addressed stub cache key input (`stub/3`).
    Folds planner/parser versions, descriptor manifest digest, compiler + backend tool hashes,
    constant prefix-map recipe, and stable clean-home identity (excluding volatile `TMPDIR`). -/
structure StubCacheKeyInputV3 where
  plannerVersion     : String := currentPlannerVersion
  parserVersion      : String := currentParserVersion
  descManifestSha256 : String
  targetTag          : String
  targetTriple       : String
  cSourceSha256      : String
  compilerToolFiles  : List (String × String)
  cflags             : List String
  prefixMapRecipe    : String := s!"-ffile-prefix-map=/stage={defaultStubPrefixMapDst}"
  cleanHomeId        : String := defaultCleanHomeId
  cleanEnvKeyDigest  : String
  deriving Repr, Inhabited, BEq, DecidableEq

def stubCacheKeyFieldsV3 (k : StubCacheKeyInputV3) : List (String × String) :=
  [("schema", stubKeySchemaV3),
   ("planner_version", k.plannerVersion),
   ("parser_version", k.parserVersion),
   ("desc_manifest_sha256", k.descManifestSha256),
   ("target_tag", k.targetTag),
   ("target_triple", k.targetTriple),
   ("c_source_sha256", k.cSourceSha256),
   ("prefix_map_recipe", k.prefixMapRecipe),
   ("clean_home_id", k.cleanHomeId),
   ("clean_env_key_digest", k.cleanEnvKeyDigest)] ++
  (k.compilerToolFiles.flatMap fun p => [("tool_path", p.1), ("tool_sha256", p.2)]) ++
  [("end_tools", "")] ++
  (k.cflags.map fun f => ("cflag", f)) ++
  [("end_cflags", "")]

def encodeStubCacheKeyV3Preimage (k : StubCacheKeyInputV3) : String :=
  encodeKeyFields (stubCacheKeyFieldsV3 k)

def computeStubCacheKeyV3 (hashFn : String → String) (k : StubCacheKeyInputV3) : String :=
  hashFn (encodeStubCacheKeyV3Preimage k)

theorem stubCacheKeyFieldsV3_injective (a b : StubCacheKeyInputV3)
    (h : stubCacheKeyFieldsV3 a = stubCacheKeyFieldsV3 b) : a = b := by
  unfold stubCacheKeyFieldsV3 at h
  simp only [List.cons_append, List.append_assoc] at h
  injection h with _ h1
  injection h1 with hpv h2
  injection h2 with hparv h3
  injection h3 with hdm h4
  injection h4 with htt h5
  injection h5 with htr h6
  injection h6 with hcs h7
  injection h7 with hpm h8
  injection h8 with hch h9
  injection h9 with hce hrest
  injection hpv with _ hpvEq
  injection hparv with _ hparvEq
  injection hdm with _ hdmEq
  injection htt with _ httEq
  injection htr with _ htrEq
  injection hcs with _ hcsEq
  injection hpm with _ hpmEq
  injection hch with _ hchEq
  injection hce with _ hceEq
  have ⟨hTools, hAfterTools⟩ :=
    tagPairs_append_sentinel_inj "tool_path" "tool_sha256" "end_tools" (by decide)
      a.compilerToolFiles b.compilerToolFiles _ _ hrest
  have ⟨hFlags, _⟩ :=
    tagList_append_sentinel_inj "cflag" "end_cflags" (by decide)
      a.cflags b.cflags [] [] hAfterTools
  cases a; cases b
  simp only at hpvEq hparvEq hdmEq httEq htrEq hcsEq hpmEq hchEq hceEq hTools hFlags
  subst hpvEq; subst hparvEq; subst hdmEq; subst httEq; subst htrEq
  subst hcsEq; subst hpmEq; subst hchEq; subst hceEq; subst hTools; subst hFlags; rfl

theorem encodeStubCacheKeyV3Preimage_injective (a b : StubCacheKeyInputV3)
    (h : encodeStubCacheKeyV3Preimage a = encodeStubCacheKeyV3Preimage b) : a = b :=
  stubCacheKeyFieldsV3_injective a b (encodeKeyFields_injective _ _ h)

/-! ### Object Header & Pure Wasm Section Inspection -/

inductive ExpectedObjTarget where
  | wasm32
  | llvmBitcode
  | elfRel (expectedClass? : Option Nat) (expectedMachine? : Option Nat)
  deriving Repr, Inhabited, BEq, DecidableEq

def validateObjectHeaderBytes (target : ExpectedObjTarget) (bytes : List UInt8) :
    Except String String :=
  match target with
  | .wasm32 =>
    match bytes with
    | [] => .error "truncated Wasm object (< 8 bytes)"
    | b0 :: rest =>
      if b0 != 0x00 then .error "invalid Wasm object header (expected \\0asm v1)"
      else
        match rest with
        | b1 :: b2 :: b3 :: b4 :: b5 :: b6 :: b7 :: _ =>
          if b1 == 0x61 && b2 == 0x73 && b3 == 0x6d &&
             b4 == 0x01 && b5 == 0x00 && b6 == 0x00 && b7 == 0x00 then
            .ok "wasm32-obj"
          else .error "invalid Wasm object header (expected \\0asm v1)"
        | _ => .error "truncated Wasm object (< 8 bytes)"
  | .llvmBitcode =>
    match bytes with
    | [] => .error "truncated LLVM bitcode (< 4 bytes)"
    | b0 :: rest =>
      if b0 != 0x42 then .error "invalid LLVM bitcode header (expected BC\\xc0\\xde)"
      else
        match rest with
        | b1 :: b2 :: b3 :: _ =>
          if b1 == 0x43 && b2 == 0xc0 && b3 == 0xde then .ok "llvm-bitcode"
          else .error "invalid LLVM bitcode header (expected BC\\xc0\\xde)"
        | _ => .error "truncated LLVM bitcode (< 4 bytes)"
  | .elfRel expClass? expMachine? =>
    match bytes with
    | [] => .error "truncated ELF object (< 20 bytes)"
    | b0 :: rest =>
      if b0 != 0x7f then .error "invalid ELF magic"
      else
        match rest with
        | b1 :: b2 :: b3 :: b4 :: b5 :: _ :: _ :: _ :: _ :: _ :: _ :: _ :: _ :: _ :: _ ::
          b16 :: b17 :: b18 :: b19 :: _ =>
          if b1 != 0x45 || b2 != 0x4c || b3 != 0x46 then .error "invalid ELF magic"
          else
            let eiClass := b4.toNat
            let eiData := b5.toNat
            if eiClass != 1 && eiClass != 2 then .error s!"invalid ELF class {eiClass}"
            else if eiData != 1 && eiData != 2 then .error s!"invalid ELF endianness {eiData}"
            else
              let eType := if eiData == 1 then b16.toNat + b17.toNat * 256 else b16.toNat * 256 + b17.toNat
              let eMachine := if eiData == 1 then b18.toNat + b19.toNat * 256 else b18.toNat * 256 + b19.toNat
              if eType != 1 then .error s!"expected relocatable ELF object (ET_REL=1), got e_type={eType}"
              else
                let fmt := if eiClass == 2 then "elf64-rel" else "elf32-rel"
                match expClass? with
                | some ec =>
                  if eiClass != ec then .error s!"ELF class mismatch: expected {ec}, got {eiClass}"
                  else
                    match expMachine? with
                    | some em =>
                      if eMachine != em then .error s!"ELF machine mismatch: expected {em}, got {eMachine}"
                      else .ok fmt
                    | none => .ok fmt
                | none =>
                  match expMachine? with
                  | some em =>
                    if eMachine != em then .error s!"ELF machine mismatch: expected {em}, got {eMachine}"
                    else .ok fmt
                  | none => .ok fmt
        | _ => .error "truncated ELF object (< 20 bytes)"

theorem validateObjectHeaderBytes_wasm_rejects_elf (rest : List UInt8) :
    (validateObjectHeaderBytes .wasm32 (0x7f :: rest)).isOk = false := rfl

theorem validateObjectHeaderBytes_elf_rejects_wasm
    (expClass? expMachine? : Option Nat) (rest : List UInt8) :
    (validateObjectHeaderBytes (.elfRel expClass? expMachine?) (0x00 :: rest)).isOk = false := rfl

private def wasmSectionNameOfId : Nat → String
  | 0 => "custom"
  | 1 => "type"
  | 2 => "import"
  | 3 => "function"
  | 4 => "table"
  | 5 => "memory"
  | 6 => "global"
  | 7 => "export"
  | 8 => "start"
  | 9 => "element"
  | 10 => "code"
  | 11 => "data"
  | 12 => "datacount"
  | 13 => "tag"
  | n => s!"section_{n}"

private def decodeUlebList : Nat → Nat → Nat → List UInt8 → Option (Nat × List UInt8)
  | 0, _, _, _ => none
  | _, _, _, [] => none
  | f + 1, acc, shift, b :: rest =>
    let bv := b.toNat
    let acc' := acc + ((bv % 128) <<< shift)
    if bv < 128 then some (acc', rest)
    else decodeUlebList f acc' (shift + 7) rest

private def scanWasmSectionsLoop : Nat → List UInt8 → List String → Except String (List String)
  | 0, [], acc => .ok acc.reverse
  | 0, _ :: _, _ => .error "wasm_section_scan_fuel_exhausted"
  | _, [], acc => .ok acc.reverse
  | f + 1, sidByte :: rest, acc =>
    match decodeUlebList 10 0 0 rest with
    | none => .error "wasm_section_bad_uleb_size"
    | some (sz, afterSz) =>
      if afterSz.length < sz then
        .error "wasm_section_truncated"
      else
        let secName :=
          if sidByte.toNat == 0 then
            match decodeUlebList 10 0 0 (afterSz.take sz) with
            | some (nlen, nameRest) =>
              if nameRest.length >= nlen then
                match String.fromUTF8? (ByteArray.mk (nameRest.take nlen).toArray) with
                | some nm => if nm.isEmpty then "custom" else nm
                | none => "custom"
              else "custom"
            | none => "custom"
          else
            wasmSectionNameOfId sidByte.toNat
        scanWasmSectionsLoop f (afterSz.drop sz) (secName :: acc)

/-- Pure total WebAssembly binary section scanner for `init-desc/1` observed section audits.
    Detects section ID 8 (`"start"`), custom sections (including `"linking"` / `"init_funcs"`),
    and all standard Wasm sections without invoking any external tool. -/
def scanWasmBinarySections (bytes : List UInt8) : Except String (List String) :=
  match bytes with
  | 0x00 :: 0x61 :: 0x73 :: 0x6d :: 0x01 :: 0x00 :: 0x00 :: 0x00 :: body =>
    scanWasmSectionsLoop (body.length + 1) body []
  | _ => .error "not_a_wasm32_binary"

theorem scanWasmBinarySections_detects_start :
    scanWasmBinarySections [0x00, 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00, 0x08, 0x01, 0x00] =
      .ok ["start"] := rfl

/-! ### Pure `stub/3` Receipt Verification & Soundness Theorems -/

structure StubReceiptRecordV3 where
  schema             : String
  stubKey            : String
  plannerVersion     : String
  parserVersion      : String
  descManifestSha256 : String
  targetTag          : String
  targetTriple       : String
  objFormat          : String
  cSourceSha256      : String
  objSha256          : String
  prefixMapRecipe    : String
  cleanHomeId        : String
  cleanEnvKeyDigest  : String
  compilerToolFiles  : List (String × String)
  cflags             : List String
  headers            : List (String × String)
  deriving Repr, Inhabited, BEq, DecidableEq

structure StubAdmissionCheckV3 where
  expectedStubKey            : String
  expectedPlannerVersion     : String
  expectedParserVersion      : String
  expectedDescManifestSha256 : String
  expectedTargetTag          : String
  expectedTargetTriple       : String
  expectedCSourceSha256      : String
  expectedPrefixMapRecipe    : String
  expectedCleanHomeId        : String
  expectedCleanEnvKeyDigest  : String
  expectedCompilerToolFiles  : List (String × String)
  expectedCflags             : List String
  observedObjSha256          : String
  observedObjFormat          : String
  observedHeaders            : List (String × String)
  deriving Repr, Inhabited, BEq, DecidableEq

def validateStubReceiptV3Pure (r : StubReceiptRecordV3) (chk : StubAdmissionCheckV3) :
    Except String Unit :=
  if r.schema != stubReceiptSchemaV3 then
    .error s!"stub receipt schema mismatch: {r.schema}"
  else if !isValidSha256Hex chk.expectedStubKey || r.stubKey != chk.expectedStubKey then
    .error "stub receipt key mismatch"
  else if r.plannerVersion != chk.expectedPlannerVersion then
    .error "stub receipt planner_version mismatch"
  else if r.parserVersion != chk.expectedParserVersion then
    .error "stub receipt parser_version mismatch"
  else if !isValidSha256Hex chk.expectedDescManifestSha256 || r.descManifestSha256 != chk.expectedDescManifestSha256 then
    .error "stub receipt desc_manifest_sha256 mismatch"
  else if r.targetTag != chk.expectedTargetTag then
    .error "stub receipt target_tag mismatch"
  else if r.targetTriple != chk.expectedTargetTriple then
    .error "stub receipt target_triple mismatch"
  else if r.objFormat != chk.observedObjFormat then
    .error "stub receipt obj_format mismatch"
  else if !isValidSha256Hex r.cSourceSha256 || r.cSourceSha256 != chk.expectedCSourceSha256 then
    .error "stub receipt c_source_sha256 mismatch"
  else if !isValidSha256Hex r.objSha256 || r.objSha256 != chk.observedObjSha256 then
    .error "stub receipt obj_sha256 mismatch"
  else if r.prefixMapRecipe != chk.expectedPrefixMapRecipe then
    .error "stub receipt prefix_map_recipe mismatch"
  else if r.cleanHomeId != chk.expectedCleanHomeId then
    .error "stub receipt clean_home_id mismatch"
  else if !isValidSha256Hex r.cleanEnvKeyDigest || r.cleanEnvKeyDigest != chk.expectedCleanEnvKeyDigest then
    .error "stub receipt clean_env_key_digest mismatch"
  else if r.compilerToolFiles.isEmpty || r.compilerToolFiles != chk.expectedCompilerToolFiles then
    .error "stub receipt compiler_tool_files mismatch"
  else if r.cflags != chk.expectedCflags then
    .error "stub receipt cflags mismatch"
  else if r.headers.isEmpty || r.headers != chk.observedHeaders then
    .error "stub receipt headers mismatch"
  else if !(r.headers.all fun (_, h) => isValidSha256Hex h) then
    .error "stub receipt contains invalid header digest"
  else
    .ok ()

private theorem eq_of_not_bne {α : Type} [BEq α] [LawfulBEq α] {a b : α}
    (h : (a != b) = false) : a = b := by
  cases he : (a == b) with
  | true => exact beq_iff_eq.mp he
  | false => simp [bne, he] at h

theorem validateStubReceiptV3Pure_sound (r : StubReceiptRecordV3) (chk : StubAdmissionCheckV3)
    (hOk : validateStubReceiptV3Pure r chk = .ok ()) :
    r.schema = stubReceiptSchemaV3 ∧
    r.stubKey = chk.expectedStubKey ∧
    r.plannerVersion = chk.expectedPlannerVersion ∧
    r.parserVersion = chk.expectedParserVersion ∧
    r.descManifestSha256 = chk.expectedDescManifestSha256 ∧
    r.targetTag = chk.expectedTargetTag ∧
    r.targetTriple = chk.expectedTargetTriple ∧
    r.objFormat = chk.observedObjFormat ∧
    r.cSourceSha256 = chk.expectedCSourceSha256 ∧
    r.objSha256 = chk.observedObjSha256 ∧
    r.prefixMapRecipe = chk.expectedPrefixMapRecipe ∧
    r.cleanHomeId = chk.expectedCleanHomeId ∧
    r.cleanEnvKeyDigest = chk.expectedCleanEnvKeyDigest ∧
    r.compilerToolFiles = chk.expectedCompilerToolFiles ∧
    r.cflags = chk.expectedCflags ∧
    r.headers = chk.observedHeaders := by
  unfold validateStubReceiptV3Pure at hOk
  by_cases h1 : (r.schema != stubReceiptSchemaV3) = true
  · rw [ite_eq_left h1] at hOk
    cases hOk
  rw [ite_eq_right h1] at hOk
  by_cases h2 : (!isValidSha256Hex chk.expectedStubKey || r.stubKey != chk.expectedStubKey) = true
  · rw [ite_eq_left h2] at hOk
    cases hOk
  rw [ite_eq_right h2] at hOk
  by_cases h3 : (r.plannerVersion != chk.expectedPlannerVersion) = true
  · rw [ite_eq_left h3] at hOk
    cases hOk
  rw [ite_eq_right h3] at hOk
  by_cases h4 : (r.parserVersion != chk.expectedParserVersion) = true
  · rw [ite_eq_left h4] at hOk
    cases hOk
  rw [ite_eq_right h4] at hOk
  by_cases h5 : (!isValidSha256Hex chk.expectedDescManifestSha256 || r.descManifestSha256 != chk.expectedDescManifestSha256) = true
  · rw [ite_eq_left h5] at hOk
    cases hOk
  rw [ite_eq_right h5] at hOk
  by_cases h6 : (r.targetTag != chk.expectedTargetTag) = true
  · rw [ite_eq_left h6] at hOk
    cases hOk
  rw [ite_eq_right h6] at hOk
  by_cases h7 : (r.targetTriple != chk.expectedTargetTriple) = true
  · rw [ite_eq_left h7] at hOk
    cases hOk
  rw [ite_eq_right h7] at hOk
  by_cases h8 : (r.objFormat != chk.observedObjFormat) = true
  · rw [ite_eq_left h8] at hOk
    cases hOk
  rw [ite_eq_right h8] at hOk
  by_cases h9 : (!isValidSha256Hex r.cSourceSha256 || r.cSourceSha256 != chk.expectedCSourceSha256) = true
  · rw [ite_eq_left h9] at hOk
    cases hOk
  rw [ite_eq_right h9] at hOk
  by_cases h10 : (!isValidSha256Hex r.objSha256 || r.objSha256 != chk.observedObjSha256) = true
  · rw [ite_eq_left h10] at hOk
    cases hOk
  rw [ite_eq_right h10] at hOk
  by_cases h11 : (r.prefixMapRecipe != chk.expectedPrefixMapRecipe) = true
  · rw [ite_eq_left h11] at hOk
    cases hOk
  rw [ite_eq_right h11] at hOk
  by_cases h12 : (r.cleanHomeId != chk.expectedCleanHomeId) = true
  · rw [ite_eq_left h12] at hOk
    cases hOk
  rw [ite_eq_right h12] at hOk
  by_cases h13 : (!isValidSha256Hex r.cleanEnvKeyDigest || r.cleanEnvKeyDigest != chk.expectedCleanEnvKeyDigest) = true
  · rw [ite_eq_left h13] at hOk
    cases hOk
  rw [ite_eq_right h13] at hOk
  by_cases h14 : (r.compilerToolFiles.isEmpty || r.compilerToolFiles != chk.expectedCompilerToolFiles) = true
  · rw [ite_eq_left h14] at hOk
    cases hOk
  rw [ite_eq_right h14] at hOk
  by_cases h15 : (r.cflags != chk.expectedCflags) = true
  · rw [ite_eq_left h15] at hOk
    cases hOk
  rw [ite_eq_right h15] at hOk
  by_cases h16 : (r.headers.isEmpty || r.headers != chk.observedHeaders) = true
  · rw [ite_eq_left h16] at hOk
    cases hOk
  rw [ite_eq_right h16] at hOk
  by_cases h17 : (!(r.headers.all fun (_, h) => isValidSha256Hex h)) = true
  · rw [ite_eq_left h17] at hOk
    cases hOk
  rw [ite_eq_right h17] at hOk
  have hb (b : Bool) (hn : ¬ b = true) : b = false := by
    cases b with | false => rfl | true => exact absurd rfl hn
  have h1f := hb _ h1
  have h2f := (Bool.or_eq_false_iff.mp (hb _ h2)).2
  have h3f := hb _ h3
  have h4f := hb _ h4
  have h5f := (Bool.or_eq_false_iff.mp (hb _ h5)).2
  have h6f := hb _ h6
  have h7f := hb _ h7
  have h8f := hb _ h8
  have h9f := (Bool.or_eq_false_iff.mp (hb _ h9)).2
  have h10f := (Bool.or_eq_false_iff.mp (hb _ h10)).2
  have h11f := hb _ h11
  have h12f := hb _ h12
  have h13f := (Bool.or_eq_false_iff.mp (hb _ h13)).2
  have h14f := (Bool.or_eq_false_iff.mp (hb _ h14)).2
  have h15f := hb _ h15
  have h16f := (Bool.or_eq_false_iff.mp (hb _ h16)).2
  exact ⟨eq_of_not_bne h1f, eq_of_not_bne h2f, eq_of_not_bne h3f, eq_of_not_bne h4f,
         eq_of_not_bne h5f, eq_of_not_bne h6f, eq_of_not_bne h7f, eq_of_not_bne h8f,
         eq_of_not_bne h9f, eq_of_not_bne h10f, eq_of_not_bne h11f, eq_of_not_bne h12f,
         eq_of_not_bne h13f, eq_of_not_bne h14f, eq_of_not_bne h15f, eq_of_not_bne h16f⟩

theorem validateStubReceiptV3Pure_rejects_obj_tamper (r : StubReceiptRecordV3) (chk : StubAdmissionCheckV3)
    (hne : r.objSha256 ≠ chk.observedObjSha256) :
    (validateStubReceiptV3Pure r chk).isOk = false := by
  cases h : validateStubReceiptV3Pure r chk with
  | error _ => rfl
  | ok u =>
    cases u
    exact absurd (validateStubReceiptV3Pure_sound r chk h).2.2.2.2.2.2.2.2.2.1 hne

theorem validateStubReceiptV3Pure_rejects_compiler_change (r : StubReceiptRecordV3) (chk : StubAdmissionCheckV3)
    (hne : r.compilerToolFiles ≠ chk.expectedCompilerToolFiles) :
    (validateStubReceiptV3Pure r chk).isOk = false := by
  cases h : validateStubReceiptV3Pure r chk with
  | error _ => rfl
  | ok u =>
    cases u
    exact absurd (validateStubReceiptV3Pure_sound r chk h).2.2.2.2.2.2.2.2.2.2.2.2.2.1 hne

theorem validateStubReceiptV3Pure_rejects_header_change (r : StubReceiptRecordV3) (chk : StubAdmissionCheckV3)
    (hne : r.headers ≠ chk.observedHeaders) :
    (validateStubReceiptV3Pure r chk).isOk = false := by
  cases h : validateStubReceiptV3Pure r chk with
  | error _ => rfl
  | ok u =>
    cases u
    exact absurd (validateStubReceiptV3Pure_sound r chk h).2.2.2.2.2.2.2.2.2.2.2.2.2.2.2 hne

theorem validateStubReceiptV3Pure_rejects_desc_manifest_change (r : StubReceiptRecordV3) (chk : StubAdmissionCheckV3)
    (hne : r.descManifestSha256 ≠ chk.expectedDescManifestSha256) :
    (validateStubReceiptV3Pure r chk).isOk = false := by
  cases h : validateStubReceiptV3Pure r chk with
  | error _ => rfl
  | ok u =>
    cases u
    exact absurd (validateStubReceiptV3Pure_sound r chk h).2.2.2.2.1 hne

/-! ### `lakeport-symgraph/4` Pure Parser, Validator & Soundness Proofs -/

private def bytesToStrPure (bs : List UInt8) : String :=
  match String.fromUTF8? (ByteArray.mk bs.toArray) with
  | some s => s
  | none => ""

private def splitOnCharLoop (delim : Char) : List Char → List Char → List String → List String
  | [], cur, acc => (String.ofList cur.reverse :: acc).reverse
  | c :: cs, cur, acc =>
    if c == delim then splitOnCharLoop delim cs [] (String.ofList cur.reverse :: acc)
    else splitOnCharLoop delim cs (c :: cur) acc

def splitOnCharPure (delim : Char) (s : String) : List String :=
  splitOnCharLoop delim s.toList [] []

structure SymGraphObjV4 where
  linkKey    : ObjLinkKey
  defs       : List SymDef
  undefs     : List String
  weakUndefs : List String
  mode       : ArchiveLinkMode := .singlePass
  deriving Repr, Inhabited, BEq, DecidableEq

structure SymGraphExpectedMetaV4 where
  key               : String
  nmRealPath        : String
  nmSha256          : String
  cleanHomeId       : String
  cleanEnvKeyDigest : String
  archives          : List ArchiveContentSpec
  deriving Repr, Inhabited, BEq, DecidableEq

structure ValidatedSymGraphV4 where
  objs    : List SymGraphObjV4
  bodySha : String
  deriving Repr, Inhabited, BEq, DecidableEq

def isAllowedSymGraphTagV4 (s : String) : Bool :=
  (groupRankOfTag s).isSome

private def parseSymGraphV4BodyLoop
    (archives : List ArchiveContentSpec)
    : List String → Option SymGraphObjV4 → List SymGraphObjV4 → List String →
      Except String (List SymGraphObjV4 × List String)
  | [], _, _, _ => .error "symgraph/4 missing END footer"
  | [last], cur?, acc, bodyRev =>
    match splitOnCharPure '\t' last with
    | ["END", wantSha] =>
      let finalAcc := match cur? with | some o => o :: acc | none => acc
      .ok (finalAcc.reverse, wantSha :: bodyRev)
    | _ => .error "symgraph/4 malformed END footer"
  | line :: rest, cur?, acc, bodyRev =>
    match splitOnCharPure '\t' line with
    | ["O", tag, posStr, archIdxStr, memIdxStr, escMem, modeTag] =>
      match groupRankOfTag tag, posStr.toNat?, archIdxStr.toNat?, memIdxStr.toNat?,
            unescapeField escMem, ArchiveLinkMode.ofTag? modeTag with
      | some grp, some lpos, some aIdx, some mIdx, some mName, some mode =>
        if !(aIdx < archives.length) then
          .error s!"symgraph/4 archIdx {aIdx} out of bounds (>= {archives.length})"
        else
          let acc' := match cur? with | some o => o :: acc | none => acc
          let nextObj : SymGraphObjV4 := {
            linkKey := { tag, linkPos := some lpos, groupRank := grp,
                         archiveIdx := aIdx, memberIdx := mIdx, memberName := mName }
            defs := [], undefs := [], weakUndefs := [], mode
          }
          parseSymGraphV4BodyLoop archives rest (some nextObj) acc' (line :: bodyRev)
      | _, _, _, _, _, _ => .error "symgraph/4 malformed O record"
    | ["D", bindTag, escSym] =>
      match cur?, SymBinding.ofTag? bindTag, unescapeField escSym with
      | some o, some b, some sym =>
        if sym.isEmpty then .error "symgraph/4 empty D symbol"
        else
          let o' := { o with defs := o.defs ++ [{ name := sym, binding := b }] }
          parseSymGraphV4BodyLoop archives rest (some o') acc (line :: bodyRev)
      | _, _, _ => .error "symgraph/4 malformed D record"
    | ["U", escSym] =>
      match cur?, unescapeField escSym with
      | some o, some sym =>
        if sym.isEmpty then .error "symgraph/4 empty U symbol"
        else
          let o' := { o with undefs := o.undefs ++ [sym] }
          parseSymGraphV4BodyLoop archives rest (some o') acc (line :: bodyRev)
      | _, _ => .error "symgraph/4 malformed U record"
    | ["W", escSym] =>
      match cur?, unescapeField escSym with
      | some o, some sym =>
        if sym.isEmpty then .error "symgraph/4 empty W symbol"
        else
          let o' := { o with weakUndefs := o.weakUndefs ++ [sym] }
          parseSymGraphV4BodyLoop archives rest (some o') acc (line :: bodyRev)
      | _, _ => .error "symgraph/4 malformed W record"
    | _ => .error "symgraph/4 unexpected record line"

def validateSymGraphV4Lines (hashFn : String → String) (expected : SymGraphExpectedMetaV4)
    (lines : List String) : Except String ValidatedSymGraphV4 :=
  match lines with
  | hdr :: metaLine :: bodyAndTail =>
    if hdr != symGraphSchemaV4 then
      .error s!"symgraph/4 bad header: {hdr}"
    else
      match splitOnCharPure '\t' metaLine with
      | ["META", mKey, mNmSha, mCleanHome, mCleanEnv, mArchCnt] =>
        if mKey != expected.key || mNmSha != expected.nmSha256 ||
           mCleanHome != expected.cleanHomeId || mCleanEnv != expected.cleanEnvKeyDigest ||
           mArchCnt != toString expected.archives.length then
          .error "symgraph/4 META header mismatch"
        else
          -- Require trailing newline so splitOnCharPure '\n' ends with `""`
          match bodyAndTail.reverse with
          | "" :: revNonEmpty =>
            let bodyLines := revNonEmpty.reverse
            match parseSymGraphV4BodyLoop expected.archives bodyLines none [] [] with
            | .error e => .error e
            | .ok (objs, wantShaAndBodyRev) =>
              match wantShaAndBodyRev with
              | [] => .error "symgraph/4 missing footer sha"
              | wantSha :: bodyRev =>
                let bodyText := "\n".intercalate (hdr :: metaLine :: bodyRev.reverse) ++ "\n"
                let actualSha := hashFn bodyText
                if !isValidSha256Hex wantSha || actualSha != wantSha then
                  .error "symgraph/4 body sha256 mismatch"
                else
                  .ok { objs, bodySha := actualSha }
          | _ => .error "symgraph/4 missing trailing newline"
      | _ => .error "symgraph/4 malformed META line"
  | _ => .error "symgraph/4 truncated payload"

def validateSymGraphV4Pure (hashFn : String → String) (expected : SymGraphExpectedMetaV4)
    (raw : String) : Except String ValidatedSymGraphV4 :=
  validateSymGraphV4Lines hashFn expected (splitOnCharPure '\n' raw)

theorem validateSymGraphV4Lines_rejects_bad_header (hashFn : String → String)
    (expected : SymGraphExpectedMetaV4) (hdr metaLine : String) (rest : List String)
    (hne : hdr ≠ symGraphSchemaV4) :
    (validateSymGraphV4Lines hashFn expected (hdr :: metaLine :: rest)).isOk = false := by
  dsimp only [validateSymGraphV4Lines]
  have hneB : (hdr != symGraphSchemaV4) = true := by
    cases h : (hdr == symGraphSchemaV4) with
    | false => simp [bne, h]
    | true => exact absurd (beq_iff_eq.mp h) hne
  rw [ite_eq_left hneB]
  rfl

theorem validateSymGraphV4Lines_sound (hashFn : String → String)
    (expected : SymGraphExpectedMetaV4) (lines : List String) (v : ValidatedSymGraphV4)
    (hOk : validateSymGraphV4Lines hashFn expected lines = .ok v) :
    ∃ metaLine rest, lines = symGraphSchemaV4 :: metaLine :: rest ∧ isValidSha256Hex v.bodySha = true := by
  unfold validateSymGraphV4Lines at hOk
  cases lines with
  | nil => cases hOk
  | cons hdr tl =>
    cases tl with
    | nil => cases hOk
    | cons metaLine rest =>
      simp only at hOk
      split at hOk
      · cases hOk
      · rename_i hHdrNotNe
        have hHdrEq : hdr = symGraphSchemaV4 := by
          have hf : (hdr != symGraphSchemaV4) = false := by
            cases h : (hdr != symGraphSchemaV4) with
            | false => rfl
            | true => exact absurd h hHdrNotNe
          exact eq_of_not_bne hf
        subst hHdrEq
        split at hOk
        · split at hOk
          · cases hOk
          · split at hOk
            · split at hOk
              · cases hOk
              · split at hOk
                · cases hOk
                · rename_i parsedObjs wantSha bodyRev hParse
                  split at hOk
                  · cases hOk
                  · rename_i hShaOk
                    injection hOk with hv
                    subst hv
                    have hf : (!isValidSha256Hex wantSha ||
                        hashFn ("\n".intercalate (symGraphSchemaV4 :: metaLine :: bodyRev.reverse) ++ "\n") != wantSha) = false := by
                      cases h : (!isValidSha256Hex wantSha ||
                          hashFn ("\n".intercalate (symGraphSchemaV4 :: metaLine :: bodyRev.reverse) ++ "\n") != wantSha) with
                      | false => rfl
                      | true => exact absurd h hShaOk
                    have hPair := Bool.or_eq_false_iff.mp hf
                    have hValidWant : isValidSha256Hex wantSha = true := by
                      cases hw : isValidSha256Hex wantSha with
                      | true => rfl
                      | false => simp [hw] at hPair
                    have hEqSha := eq_of_not_bne hPair.2
                    rw [hEqSha]
                    exact ⟨metaLine, rest, rfl, hValidWant⟩
            · cases hOk
        · cases hOk

def serializeSymGraphV4With (hashFn : String → String) (sgMeta : SymGraphExpectedMetaV4)
    (objs : List SymGraphObjV4) : String × String := Id.run do
  let mut lines : Array String := #[
    symGraphSchemaV4,
    s!"META\t{sgMeta.key}\t{sgMeta.nmSha256}\t{sgMeta.cleanHomeId}\t{sgMeta.cleanEnvKeyDigest}\t{sgMeta.archives.length}"
  ]
  for o in objs do
    let lpos := o.linkKey.linkPos.getD o.linkKey.groupRank
    lines := lines.push s!"O\t{o.linkKey.tag}\t{lpos}\t{o.linkKey.archiveIdx}\t{o.linkKey.memberIdx}\t{escapeField o.linkKey.memberName}\t{o.mode.toTag}"
    for sd in o.defs do
      lines := lines.push s!"D\t{sd.binding.toTag}\t{escapeField sd.name}"
    for u in o.undefs do
      lines := lines.push s!"U\t{escapeField u}"
    for w in o.weakUndefs do
      lines := lines.push s!"W\t{escapeField w}"
  let bodyText := "\n".intercalate lines.toList ++ "\n"
  let bodySha := hashFn bodyText
  (bodyText ++ s!"END\t{bodySha}\n", bodySha)

/-! ### Strict POSIX `nm -g -P` Scanner Preserving `SymBinding` and Weak/Strong Undefs -/

private def splitWsTokens (line : String) : List String :=
  (splitOnCharPure ' ' (line.replace "\t" " ")).filter (fun s => !s.isEmpty)

private def nmBindingOfType? (symType : String) : Option (Option SymBinding) :=
  -- `some none` => strong undef (`U`); GNU unique `u` is a definition.
  -- `none`      => invalid/unknown or weak undef handled separately
  match symType with
  | "T" | "D" | "B" | "R" | "S" | "G" | "A" | "t" | "d" | "b" | "r" | "s" | "g" | "a" | "i" | "I" =>
    some (some .strong)
  | "W" | "V" => some (some .weak)
  | "C" => some (some .common)
  | "u" => some (some .strong)
  | "U" => some none
  | _ => none

private def canonicalNmMemberName (heading : String) : String :=
  let raw := strTake heading (heading.length - 1)
  if raw.endsWith "]" then
    match (raw.splitOn "[").reverse with
    | member :: _ :: _ => (member.dropEnd 1).toString
    | _ => raw
  else if raw.endsWith ")" then
    match (raw.splitOn "(").reverse with
    | member :: _ :: _ => (member.dropEnd 1).toString
    | _ => raw
  else raw

def parseNmPosixStrictV4 (tag : String) (linkPos archIdx : Nat) (mode : ArchiveLinkMode)
    (nmOut : String) : Except String (List SymGraphObjV4) := Id.run do
  let some grp := groupRankOfTag tag
    | return .error s!"parseNmPosixStrictV4: invalid tag {tag}"
  let mut out : Array SymGraphObjV4 := #[]
  let mut cur? : Option SymGraphObjV4 := none
  let mut memIdx : Nat := 0
  for rawLine in nmOut.splitOn "\n" do
    let line := if rawLine.endsWith "\r" then (rawLine.dropEnd 1).toString else rawLine
    if line.isEmpty then continue
    if line.endsWith ":" then
      if let some c := cur? then out := out.push c
      let mem := canonicalNmMemberName line
      memIdx := memIdx + 1
      cur? := some {
        linkKey := { tag, linkPos := some linkPos, groupRank := grp,
                     archiveIdx := archIdx, memberIdx := memIdx, memberName := mem }
        defs := [], undefs := [], weakUndefs := [], mode
      }
    else
      let toks := splitWsTokens line
      match toks with
      | sym :: symType :: _ =>
        let o0 ← match cur? with
          | some c => pure c
          | none =>
            memIdx := memIdx + 1
            pure {
              linkKey := { tag, linkPos := some linkPos, groupRank := grp,
                           archiveIdx := archIdx, memberIdx := memIdx, memberName := "single" }
              defs := [], undefs := [], weakUndefs := [], mode
            }
        if symType == "w" || symType == "v" then
          cur? := some { o0 with weakUndefs := o0.weakUndefs ++ [sym] }
        else
          match nmBindingOfType? symType with
          | some (some b) =>
            cur? := some { o0 with defs := o0.defs ++ [{ name := sym, binding := b }] }
          | some none =>
            cur? := some { o0 with undefs := o0.undefs ++ [sym] }
          | none =>
            return .error s!"parseNmPosixStrictV4: unrecognized nm symbol type '{symType}' for '{sym}'"
      | _ =>
        return .error s!"parseNmPosixStrictV4: malformed nm line '{strTake line 80}'"
  if let some c := cur? then out := out.push c
  return .ok out.toList

/-! ### Make Depfile Strict Parser & Compiler Tool/Target Probes -/

private def pushRepByte : Nat → UInt8 → List UInt8 → List UInt8
  | 0, _, acc => acc
  | n + 1, b, acc => pushRepByte n b (b :: acc)

private def splitMakeDepTokensBytesAux (bsCount : Nat) : List UInt8 → List UInt8 → List String → List String
  | [], cur, acc =>
    let cur := pushRepByte bsCount 92 cur
    if cur.isEmpty then acc.reverse else (bytesToStrPure cur.reverse :: acc).reverse
  | 92 :: rest, cur, acc =>
    splitMakeDepTokensBytesAux (bsCount + 1) rest cur acc
  | 32 :: rest, cur, acc =>
    if bsCount > 0 then
      let cur := pushRepByte (bsCount / 2) 92 cur
      if bsCount % 2 == 1 then splitMakeDepTokensBytesAux 0 rest (32 :: cur) acc
      else if cur.isEmpty then splitMakeDepTokensBytesAux 0 rest [] acc
      else splitMakeDepTokensBytesAux 0 rest [] (bytesToStrPure cur.reverse :: acc)
    else if cur.isEmpty then splitMakeDepTokensBytesAux 0 rest [] acc
    else splitMakeDepTokensBytesAux 0 rest [] (bytesToStrPure cur.reverse :: acc)
  | 9 :: rest, cur, acc =>
    if bsCount > 0 then
      let cur := pushRepByte (bsCount / 2) 92 cur
      if bsCount % 2 == 1 then splitMakeDepTokensBytesAux 0 rest (9 :: cur) acc
      else if cur.isEmpty then splitMakeDepTokensBytesAux 0 rest [] acc
      else splitMakeDepTokensBytesAux 0 rest [] (bytesToStrPure cur.reverse :: acc)
    else if cur.isEmpty then splitMakeDepTokensBytesAux 0 rest [] acc
    else splitMakeDepTokensBytesAux 0 rest [] (bytesToStrPure cur.reverse :: acc)
  | 10 :: rest, cur, acc =>
    let cur := pushRepByte bsCount 92 cur
    if cur.isEmpty then splitMakeDepTokensBytesAux 0 rest [] acc
    else splitMakeDepTokensBytesAux 0 rest [] (bytesToStrPure cur.reverse :: acc)
  | 13 :: rest, cur, acc =>
    let cur := pushRepByte bsCount 92 cur
    if cur.isEmpty then splitMakeDepTokensBytesAux 0 rest [] acc
    else splitMakeDepTokensBytesAux 0 rest [] (bytesToStrPure cur.reverse :: acc)
  | 35 :: rest, cur, acc =>
    if bsCount > 0 then
      let cur := pushRepByte (bsCount / 2) 92 cur
      splitMakeDepTokensBytesAux 0 rest (35 :: cur) acc
    else splitMakeDepTokensBytesAux 0 rest (35 :: cur) acc
  | 36 :: 36 :: rest, cur, acc =>
    let cur := pushRepByte bsCount 92 cur
    splitMakeDepTokensBytesAux 0 rest (36 :: cur) acc
  | b :: rest, cur, acc =>
    let cur := pushRepByte bsCount 92 cur
    splitMakeDepTokensBytesAux 0 rest (b :: cur) acc

private def stripDepLineContinuationsBytes : List UInt8 → List UInt8
  | [] => []
  | 92 :: 13 :: 10 :: rest => 32 :: stripDepLineContinuationsBytes rest
  | 92 :: 10 :: rest => 32 :: stripDepLineContinuationsBytes rest
  | b :: rest => b :: stripDepLineContinuationsBytes rest

private def firstNonEmptyDepRuleLine : List String → Option String
  | [] => none
  | l :: rest =>
    if l.toByteArray.data.toList.all (fun b => b == 32 || b == 9 || b == 13 || b == 10) then
      firstNonEmptyDepRuleLine rest
    else some l

private def extractMakeDepRhsBytes (inEsc : Bool) : List UInt8 → Option (List UInt8)
  | [] => none
  | b :: rest =>
    if inEsc then extractMakeDepRhsBytes false rest
    else if b == 92 then extractMakeDepRhsBytes true rest
    else if b == 58 then
      match rest with
      | [] => some []
      | 32 :: tail | 9 :: tail | 10 :: tail | 13 :: tail => some tail
      | _ => extractMakeDepRhsBytes false rest
    else extractMakeDepRhsBytes false rest

private def insertSortedUniqueStr (x : String) : List String → List String
  | [] => [x]
  | y :: ys =>
    if x == y then y :: ys
    else if strCodepointLt x y then x :: y :: ys
    else y :: insertSortedUniqueStr x ys

private def sortDedupStrList : List String → List String
  | [] => []
  | x :: xs => insertSortedUniqueStr x (sortDedupStrList xs)

def parseMakeDepfileStrict (depText : String) (mainSrc mainSrcReal : String) :
    Except String (List String) :=
  let cleaned := bytesToStrPure (stripDepLineContinuationsBytes depText.toByteArray.data.toList)
  match firstNonEmptyDepRuleLine (splitOnCharPure '\n' cleaned) with
  | none => .error "depfile is empty"
  | some ruleLine =>
    match extractMakeDepRhsBytes false ruleLine.toByteArray.data.toList with
    | none => .error "depfile missing ':' target separator"
    | some rhsBytes =>
      let rawToks := splitMakeDepTokensBytesAux 0 rhsBytes [] []
      if rawToks.isEmpty then .error "depfile has empty dependency list"
      else
        let filtered := rawToks.filter fun t => !t.isEmpty && t != mainSrc && t != mainSrcReal
        if filtered.isEmpty then .error "depfile lists zero transitive header dependencies"
        else .ok (sortDedupStrList filtered)

def byteArrayPrefixList (b : ByteArray) (n : Nat) : List UInt8 := Id.run do
  let k := min b.size n
  let mut out : Array UInt8 := #[]
  for i in [0:k] do
    out := out.push (b.get! i)
  return out.toList

def resolveExecutablePath (bin : String) (envVars : Array (String × Option String)) : IO System.FilePath := do
  let p := System.FilePath.mk bin
  if bin.toList.contains '/' || bin.toList.contains '\\' then
    if ← p.pathExists then return (← IO.FS.realPath p)
    if System.Platform.isWindows then
      for ext in #[".exe", ".bat", ".cmd"] do
        let pe := System.FilePath.mk (bin ++ ext)
        if ← pe.pathExists then return (← IO.FS.realPath pe)
    throw <| IO.userError s!"executable not found: {bin}"
  let pathVal :=
    match envVars.find? (fun (k, _) => k == "PATH") with
    | some (_, some v) => v
    | _ => if System.Platform.isWindows then "C:\\Windows\\System32;C:\\Windows" else "/usr/bin:/bin"
  for dir in pathVal.splitOn Toolchain.pathSep do
    if !dir.isEmpty then
      let cand := System.FilePath.mk dir / bin
      if ← cand.pathExists then
        return (← IO.FS.realPath cand)
      if System.Platform.isWindows then
        for ext in #[".exe", ".bat", ".cmd"] do
          let ce := System.FilePath.mk dir / (bin ++ ext)
          if ← ce.pathExists then
            return (← IO.FS.realPath ce)
  throw <| IO.userError s!"executable '{bin}' not found in PATH={pathVal}"

def hashResolvedToolFiles (paths : Array System.FilePath) : IO (List (String × String)) := do
  let mut seen : Std.HashMap String String := {}
  for p in paths do
    if !(← p.pathExists) || (← p.isDir) then
      throw <| IO.userError s!"required input/tool is not a file: {p}"
    let rp ← IO.FS.realPath p
    Toolchain.assertNotDevShm "observed input/tool" rp
    let rps := rp.toString
    if !seen.contains rps then
      let sha ← Ffi.sha256File rps
      seen := seen.insert rps sha
  let sortedKeys := (seen.toArray.map Prod.fst).qsort strCodepointLt
  return sortedKeys.toList.filterMap fun k => (seen.get? k).map (fun v => (k, v))

private def extractQuotedBackendPaths (text : String) : Array String := Id.run do
  let mut out : Array String := #[]
  for line in text.splitOn "\n" do
    match (strTrim line).splitOn "\"" with
    | "" :: command :: _ =>
      if !command.isEmpty && command != "/dev/null" && command.toLower != "nul" then
        out := out.push command
    | _ => pure ()
  return out

private def extractConfigFilePaths (text : String) : Array String := Id.run do
  let mut out : Array String := #[]
  for rawLine in text.splitOn "\n" do
    let s := strTrim rawLine
    if s.startsWith "Configuration file:" then
      let p := strTrim (strDrop s "Configuration file:".length)
      let isAbs := p.startsWith "/" || (p.length >= 2 && (p.toList[0]!).isAlpha && p.toList[1]! == ':')
      if isAbs then out := out.push p
  return out

private def findExplicitTargetFlag : List String → Option String
  | [] => none
  | "-target" :: t :: _ => some t
  | "--target" :: t :: _ => some t
  | f :: rest =>
    if f.startsWith "--target=" then some (strDrop f "--target=".length)
    else findExplicitTargetFlag rest

def inferNativeTargetTriple (targetTag : String) (cflags : List String)
    (probedTriple? : Option String) : String :=
  match findExplicitTargetFlag cflags with
  | some t => t
  | none => probedTriple?.getD targetTag

def inferNativeExpectedTarget (targetTag : String) (cflags : List String)
    (probedTriple? : Option String) : ExpectedObjTarget :=
  let spec := inferNativeTargetTriple targetTag cflags probedTriple?
  if spec.startsWith "aarch64" || spec.startsWith "arm64" then .elfRel (some 2) (some 183)
  else if spec.startsWith "x86_64" || spec.startsWith "amd64" then .elfRel (some 2) (some 62)
  else if spec.startsWith "arm" then .elfRel (some 1) (some 40)
  else if spec.startsWith "i386" || spec.startsWith "i686" then .elfRel (some 1) (some 3)
  else .elfRel none none

def probeNativeTargetTriple (ccReal : System.FilePath) (cflags : Array String)
    (envVars : Array (String × Option String)) : IO (Option String) := do
  let targetArgs : Array String := match findExplicitTargetFlag cflags.toList with
    | some t => #[s!"--target={t}", "-dumpmachine"]
    | none => #["-dumpmachine"]
  try
    let probe ← IO.Process.output {
      cmd := ccReal.toString, args := targetArgs, env := envVars, inheritEnv := false
    }
    if probe.exitCode == 0 then
      let out := strTrim probe.stdout
      if !out.isEmpty && !out.toList.contains '\n' then return some out
    return none
  catch _ => return none

/-- Resolve and hash the native compiler driver, backend `cc1`, assembler `as`, and any
    active `.cfg` files discovered via `-print-prog-name` and `-###` under `inheritEnv := false`. -/
def resolveNativeCompilerToolFiles (ccReal : System.FilePath)
    (envVars : Array (String × Option String)) (cflags : Array String := #[]) :
    IO (List (String × String)) := do
  let nullDev := if System.Platform.isWindows then "NUL" else "/dev/null"
  let (dryCmd, dryArgs) := Toolchain.spawnSpec ccReal.toString (cflags ++ #["-###", "-x", "c", "-c", nullDev, "-o", nullDev])
  let dry ← IO.Process.output {
    cmd := dryCmd
    args := dryArgs
    env := envVars, inheritEnv := false
  }
  if dry.exitCode != 0 then throw <| IO.userError "compiler backend discovery failed"
  let combined := dry.stderr ++ "\n" ++ dry.stdout
  let integrated := (combined.splitOn "-cc1").length > 1
  let mut files : Array System.FilePath := #[ccReal, Toolchain.leanTcDir / "include/lean/lean.h"]
  for command in extractQuotedBackendPaths combined do
    files := files.push (← resolveExecutablePath command envVars)
  for config in extractConfigFilePaths combined do files := files.push (System.FilePath.mk config)
  for prog in #["cc1", "as"] do
    let (pCmd, pArgs) := Toolchain.spawnSpec ccReal.toString (cflags ++ #[s!"-print-prog-name={prog}"])
    let probe ← IO.Process.output {
      cmd := pCmd, args := pArgs,
      env := envVars, inheritEnv := false
    }
    if probe.exitCode != 0 then throw <| IO.userError s!"compiler {prog} discovery failed"
    try
      files := files.push (← resolveExecutablePath (strTrim probe.stdout) envVars)
    catch e =>
      if !integrated then throw e
  hashResolvedToolFiles files

def resolveWasmCompilerToolFiles (emccBin : System.FilePath)
    (envVars : Array (String × Option String)) (cflags : Array String := #[]) :
    IO (List (String × String)) := do
  let emccReal ← resolveExecutablePath emccBin.toString envVars
  let emccDir := emccReal.parent.getD Toolchain.emsdkDir
  let config := match envVars.find? (fun (k, _) => k == "EM_CONFIG") with
    | some (_, some value) => System.FilePath.mk value
    | _ => Toolchain.emsdkDir / ".emscripten"
  let mut files := #[emccReal, emccDir / "emcc.py", Toolchain.emsdkDir / "upstream/bin" / Toolchain.exeName "clang", config,
    Toolchain.webrtDir / "build/include/lean/lean.h"]
  let nullDev := if System.Platform.isWindows then "NUL" else "/dev/null"
  let (dryCmd, dryArgs) := Toolchain.spawnSpec emccReal.toString (cflags ++ #["-###", "-x", "c", "-c", nullDev, "-o", nullDev])
  let dry ← IO.Process.output {
    cmd := dryCmd
    args := dryArgs
    env := envVars, inheritEnv := false
  }
  if dry.exitCode != 0 then throw <| IO.userError "Wasm compiler backend discovery failed"
  for command in extractQuotedBackendPaths (dry.stderr ++ "\n" ++ dry.stdout) do
    files := files.push (← resolveExecutablePath command envVars)
  hashResolvedToolFiles files

/-! ### `symgraph/4` Cached Archive Loader & `init-desc/1` Sidecar Bundle Verifier -/

structure TaggedArchiveInput where
  linkPos    : Nat
  tag        : String
  path       : System.FilePath
  mode       : ArchiveLinkMode := .singlePass
  descBundle : Option System.FilePath := none
  deriving Repr, Inhabited

/-- Presence is not admission. If no archive descriptor bundle exists, no
    archive initializer can be verified inert; retain the compiled reference
    without constructing a symbol graph. Any present bundle, even an invalid
    one, continues through the complete existing observer and planner. -/
def hasArchiveDescriptorBundle (archives : Array TaggedArchiveInput) : IO Bool := do
  for archive in archives do
    let path := archive.descBundle.getD
      (System.FilePath.mk (archive.path.toString ++ ".init-desc.json"))
    Toolchain.assertNotDevShm "initializer descriptor bundle" path
    if ← path.pathExists then return true
  return false

structure SymGraphLoadOutcomeV4 where
  objs       : List SymGraphObjV4
  key        : String
  bodySha    : String
  cached     : Bool
  nmRealPath : String
  nmSha256   : String
  deriving Repr, Inhabited

def scanPathsWithNmV4 (nmReal : System.FilePath) (envVars : Array (String × Option String))
    (tag : String) (linkPos archIdx : Nat) (mode : ArchiveLinkMode)
    (paths : Array System.FilePath) : IO (List SymGraphObjV4) := do
  if paths.isEmpty then return []
  let pArgs := paths.map (·.toString)
  let before ← hashResolvedToolFiles (paths.push nmReal)
  let r ← IO.Process.output {
    cmd := nmReal.toString
    args := #["-g", "-P"] ++ pArgs
    env := envVars
    inheritEnv := false
  }
  if r.exitCode != 0 then
    throw <| IO.userError s!"{nmReal} -g -P failed ({tag}): {tailStr r.stderr 1000}"
  unless before == (← hashResolvedToolFiles (paths.push nmReal)) do
    throw <| IO.userError "nm tool or input changed during observation"
  match parseNmPosixStrictV4 tag linkPos archIdx mode r.stdout with
  | .ok objs => pure objs
  | .error e => throw <| IO.userError s!"strict nm parse failed ({tag}): {e}"

/-- Load or build content-addressed `lakeport-symgraph/4` archive symbol graph.
    Keyed strictly by `(linkPos, tag, archiveSha256, mode)` + `nm` realpath/sha +
    `cleanHomeId` + `cleanEnvKeyDigest` (never per-invocation temp archive paths). -/
def loadCachedArchiveSymGraphV4Detailed
    (nmBin : System.FilePath)
    (cleanHome scratchTmp : System.FilePath)
    (platformVars : List (String × String))
    (archives : Array TaggedArchiveInput)
    (cacheDirOverride? : Option System.FilePath := none) : IO SymGraphLoadOutcomeV4 := do
  let nmReal ← resolveExecutablePath nmBin.toString #[("PATH", some "/usr/bin:/bin")]
  let nmSha ← Ffi.sha256File nmReal.toString
  let nmDir := nmReal.parent.getD (System.FilePath.mk "/usr/bin")
  let envVars := buildCleanSubprocessEnv cleanHome scratchTmp nmDir platformVars
  let cleanDigest := computeCleanEnvKeyDigest Ffi.sha256Str defaultCleanHomeId nmDir.toString platformVars
  let mut archSpecs : Array ArchiveContentSpec := #[]
  for a in archives do
    let sha ← Ffi.sha256File a.path.toString
    archSpecs := archSpecs.push { linkPos := a.linkPos, tag := a.tag, archiveSha256 := sha, mode := a.mode }
  let keyInput : SymGraphKeyInputV4 := {
    nmRealPath := nmReal.toString
    nmSha256 := nmSha
    cleanHomeId := defaultCleanHomeId
    cleanEnvKeyDigest := cleanDigest
    archives := archSpecs.toList
  }
  let sgKey := computeSymGraphKeyV4 Ffi.sha256Str keyInput
  let expectedMeta : SymGraphExpectedMetaV4 := {
    key := sgKey
    nmRealPath := nmReal.toString
    nmSha256 := nmSha
    cleanHomeId := defaultCleanHomeId
    cleanEnvKeyDigest := cleanDigest
    archives := archSpecs.toList
  }
  let cacheDir ← match cacheDirOverride? with
    | some d => Toolchain.assertNotDevShm "symgraphCacheDir" d; IO.FS.createDirAll d; pure d
    | none => let r ← runtimeCacheRoot; let d := r / "symgraph-v4"; IO.FS.createDirAll d; pure d
  let payloadFile := cacheDir / s!"symgraph-{sgKey}.tsv"
  let lockFile := cacheDir / s!"symgraph-{sgKey}.lock"
  let mut cached? : Option ValidatedSymGraphV4 := none
  if ← payloadFile.pathExists then
    let raw ← IO.FS.readFile payloadFile
    if let .ok validated := validateSymGraphV4Pure Ffi.sha256Str expectedMeta raw then
      cached? := some validated
  -- Cached checksums are consistency data, not an attestation of symbol facts.
  -- Reobserve nm before admitting the graph, including a checksum-consistent forgery.
  let mut allObjs : List SymGraphObjV4 := []
  for idx in [0:archives.size] do
    let a := archives[idx]!
    let objs ← scanPathsWithNmV4 nmReal envVars a.tag a.linkPos idx a.mode #[a.path]
    allObjs := allObjs ++ objs
  unless nmSha == (← Ffi.sha256File nmReal.toString) do
    throw <| IO.userError "nm tool changed during archive graph observation"
  for idx in [:archives.size] do
    unless archSpecs[idx]!.archiveSha256 == (← Ffi.sha256File archives[idx]!.path.toString) do
      throw <| IO.userError "archive changed during symbol graph observation"
  if let some cached := cached? then
    if cached.objs == allObjs then
      return {
        objs := allObjs, key := sgKey, bodySha := cached.bodySha
        cached := true, nmRealPath := nmReal.toString, nmSha256 := nmSha }
  let (payloadText, bodySha) := serializeSymGraphV4With Ffi.sha256Str expectedMeta allObjs
  match validateSymGraphV4Pure Ffi.sha256Str expectedMeta payloadText with
  | .error e => throw <| IO.userError s!"fresh symgraph/4 self-validation failed: {e}"
  | .ok validated =>
    let pid ← IO.Process.getPID
    withCacheKeyLock lockFile do
      let tmp := System.FilePath.mk (payloadFile.toString ++ s!".tmp-{pid}")
      IO.FS.writeFile tmp payloadText
      IO.FS.rename tmp payloadFile
    return {
      objs := validated.objs, key := sgKey, bodySha := bodySha,
      cached := false, nmRealPath := nmReal.toString, nmSha256 := nmSha
    }

/-- Trusted ELF section-name inspection adapter (invokes `llvm-readobj` or `readelf` under clean env). -/
def inspectElfObjectSections (objBytes : ByteArray) (scratchTmp cleanHome : System.FilePath) :
    IO (Except String (String × List String × String × String)) := do
  let fmt ← match validateObjectHeaderBytes (.elfRel none none) (byteArrayPrefixList objBytes 20) with
    | .ok f => pure f
    | .error e => return .error e
  let mut tool? : Option System.FilePath := none
  if let some pinned ← Toolchain.resolvePinnedLlvmTool "llvm-readobj" then
    tool? := some (← IO.FS.realPath pinned)
  if tool?.isNone then
    let hostReadelf := System.FilePath.mk "/usr/bin/readelf"
    if ← hostReadelf.pathExists then
      tool? := some (← IO.FS.realPath hostReadelf)
  let some toolReal := tool?
    | return .error "no_elf_section_audit_tool_available"
  let toolSha ← Ffi.sha256File toolReal.toString
  let pid ← IO.Process.getPID
  let tmpObj := scratchTmp / s!"sec-audit-{pid}.o"
  IO.FS.writeBinFile tmpObj objBytes
  let toolDir := toolReal.parent.getD (System.FilePath.mk "/usr/bin")
  let envVars := buildCleanSubprocessEnv cleanHome scratchTmp toolDir []
  let isReadelf := toolReal.toString.endsWith "readelf"
  let args := if isReadelf then #["-W", "-S", tmpObj.toString] else #["--sections", tmpObj.toString]
  let res ← IO.Process.output { cmd := toolReal.toString, args, env := envVars, inheritEnv := false }
  try IO.FS.removeFile tmpObj catch _ => pure ()
  if res.exitCode != 0 then
    return .error s!"section_audit_tool_failed:{strTake res.stderr 200}"
  let mut secs : List String := []
  for rawLine in res.stdout.splitOn "\n" do
    let s := strTrim rawLine
    if isReadelf then
      -- `[ 1] .text PROGBITS ...`
      if s.startsWith "[" then
        match s.splitOn "]" with
        | _ :: after :: _ =>
          match splitWsTokens after with
          | secName :: _ => if !secName.isEmpty then secs := secName :: secs
          | [] => pure ()
        | _ => pure ()
    else
      if s.startsWith "Name:" then
        let rest := strTrim (strDrop s "Name:".length)
        match splitWsTokens rest with
        | secName :: _ => if !secName.isEmpty then secs := secName :: secs
        | [] => pure ()
  return .ok (fmt, secs.reverse, toolReal.toString, toolSha)

/-- Sidecars provide C inputs only. Every admitted member is recompiled and inspected
under framework authority. Reported recipes, verification booleans and checksums cannot
substitute for physical observation. -/
private def loadVerifiedBundleForArchive
    (archive : TaggedArchiveInput) (members : Std.HashMap String ByteArray)
    (producer : InitArtifactBridge.Producer) (scratchTmp : System.FilePath) :
    IO (Std.HashMap String (String × ParsedCUnit × VerifiedMemberReceipt)) := do
  let sidecar := archive.descBundle.getD (System.FilePath.mk (archive.path.toString ++ ".init-desc.json"))
  if !(← sidecar.pathExists) then return {}
  Toolchain.assertNotDevShm "initializer C bundle" sidecar
  let j ← Toolchain.loadJson sidecar
  if (j.getObjValAs? String "schema").toOption != some "lakeport-init-desc-bundle/1" then return {}
  let entries ← match j.getObjVal? "members" with
    | .ok (.arr xs) => pure xs
    | _ => pure #[]
  let mut seen : Std.HashSet String := {}
  for item in entries do
    let some name := (item.getObjValAs? String "member_name").toOption | continue
    if seen.contains name then throw <| IO.userError "duplicate initializer C bundle member"
    seen := seen.insert name
  let mut verified : Std.HashMap String (String × ParsedCUnit × VerifiedMemberReceipt) := {}
  let mut observations : Array Lean.Json := #[]
  let (_, _, emCache, _) ← Toolchain.ensureDirs
  for idx in [:entries.size] do
    let item := entries[idx]!
    let some name := (item.getObjValAs? String "member_name").toOption | continue
    let some bytes := members.get? name | continue
    try
      if !name.endsWith ".o" then throw <| IO.userError "unsupported descriptor member name"
      let cBytes ← match (item.getObjValAs? String "c_source").toOption with
        | some text => pure text.toUTF8
        | none =>
          let some path := (item.getObjValAs? String "c_source_path").toOption
            | throw <| IO.userError "missing generated C input"
          Toolchain.assertNotDevShm "generated C input" (System.FilePath.mk path)
          IO.FS.readBinFile (System.FilePath.mk path)
      let authority : InitArtifactBridge.Authority := {
        leanToolchain := Toolchain.leanTcDir
        emsdk := Toolchain.emsdkDir
        webRuntime := Toolchain.webrtDir
        emCache
        nativeCompiler := "/usr/bin/cc"
        work := scratchTmp / s!"member-{idx}"
      }
      let (actual, receipt) ← InitArtifactBridge.observeForPlanner authority producer
        (name.dropEnd 2).toString cBytes bytes
      let sha := Ffi.sha256Bytes bytes
      verified := verified.insert name (sha, actual.parsed, receipt)
      observations := observations.push <| Lean.Json.mkObj [
        ("member", .str name), ("decision", .str "observed"), ("object_sha256", .str sha)]
    catch e =>
      observations := observations.push <| Lean.Json.mkObj [
        ("member", .str name), ("decision", .str "unverified_keep_reference"), ("reason", .str e.toString)]
  IO.FS.createDirAll scratchTmp
  IO.FS.writeFile (scratchTmp / "descriptor-observations.json") (Lean.Json.arr observations).compress
  return verified

private def memberMetadataSafe (producer : InitArtifactBridge.Producer) (bytes : ByteArray) : Bool :=
  match producer with
  | .linuxAmd64 => (InitObjectAudit.inspectElf bytes).isOk
  | .wasmO3 => (InitObjectAudit.inspectWasm bytes).isOk

private def isBitcode (bytes : ByteArray) : Bool :=
  bytes.size >= 4 && (bytes.extract 0 4).data.toList == [66, 67, 192, 222]

/-- Build records from actual members. Unknown/unsafe initialization metadata is
conservatively live; `hasInitArray = false` is used only after actual byte inspection.
The planner performs its bidirectional descriptor/symbol checks before pruning. -/
def buildPlannerObjRecords
    (archives : Array TaggedArchiveInput)
    (archiveObjs appObjs : List SymGraphObjV4)
    (_cleanHome scratchTmp : System.FilePath)
    (producer : InitArtifactBridge.Producer)
    (appPaths : Array System.FilePath := #[]) : IO (List ObjRecord) := do
  let mut rawByArchive : Array (Std.HashMap String ByteArray) := #[]
  let mut verifiedByArchive : Array (Std.HashMap String (String × ParsedCUnit × VerifiedMemberReceipt)) := #[]
  for idx in [:archives.size] do
    let archive := archives[idx]!
    let before ← Ffi.sha256File archive.path.toString
    let raw ← Toolchain.readAr archive.path
    let mut members : Std.HashMap String ByteArray := {}
    let mut duplicate := false
    for (name, bytes) in raw do
      if members.contains name then duplicate := true
      members := members.insert name bytes
    if duplicate then members := {}
    let ev ← loadVerifiedBundleForArchive archive members producer (scratchTmp / s!"archive-{idx}")
    unless before == (← Ffi.sha256File archive.path.toString) do
      throw <| IO.userError "archive changed during initializer observation"
    rawByArchive := rawByArchive.push members
    verifiedByArchive := verifiedByArchive.push ev
  let archRecords := archiveObjs.map fun o => Id.run do
    let bytes? := (rawByArchive[o.linkKey.archiveIdx]?).bind (·.get? o.linkKey.memberName)
    let ev? := (verifiedByArchive[o.linkKey.archiveIdx]?).bind (·.get? o.linkKey.memberName)
    let (pu?, rcpt?) := match ev? with
      | some (_, pu, receipt) => (some pu, some receipt)
      | none => (none, none)
    let safe := bytes?.map (memberMetadataSafe producer) |>.getD false
    return {
      linkKey := o.linkKey, defs := o.defs, undefs := o.undefs, weakUndefs := o.weakUndefs
      hasInitArray := !safe
      objSha256 := bytes?.map Ffi.sha256Bytes |>.getD ""
      parsedUnit := pu?, verifiedReceipt := rcpt?
      wholeArchive := o.mode == .wholeArchive || o.mode == .forceLoad
      ltoBitcode := o.mode == .ltoBitcode || (bytes?.map isBitcode |>.getD false) : ObjRecord }
  let mut appRecords : List ObjRecord := []
  for o in appObjs do
    let candidates := appPaths.filter fun p =>
      p.toString == o.linkKey.memberName ||
      (o.linkKey.memberName == "single" && appPaths.size == 1)
    let bytes? ← if candidates.size == 1 then pure (some (← IO.FS.readBinFile candidates[0]!)) else pure none
    appRecords := appRecords ++ [{
      linkKey := o.linkKey, defs := o.defs, undefs := o.undefs, weakUndefs := o.weakUndefs
      hasInitArray := !(bytes?.map (memberMetadataSafe producer) |>.getD false)
      objSha256 := bytes?.map Ffi.sha256Bytes |>.getD ""
      parsedUnit := none, verifiedReceipt := none, wholeArchive := false
      ltoBitcode := o.mode == .ltoBitcode || (bytes?.map isBitcode |>.getD false) }]
  return appRecords ++ archRecords

/-! ### `stub/3` Verified Cache Hit, Staged Clean-Env Compile & Per-Key Locked Publish -/

private def decodeJsonStringPairs (j : Lean.Json) (field : String) : Except String (List (String × String)) := do
  let arr ← match j.getObjVal? field with
    | .ok (.arr xs) => pure xs
    | _ => throw s!"missing array field '{field}'"
  let mut out : List (String × String) := []
  for item in arr do
    match item with
    | .arr #[.str a, .str b] => out := out ++ [(a, b)]
    | _ => throw s!"malformed pair in '{field}'"
  return out

private def parseStubReceiptV3Json (j : Lean.Json) : Except String StubReceiptRecordV3 := do
  let schema ← j.getObjValAs? String "schema"
  let stubKey ← j.getObjValAs? String "stub_key"
  let plannerVersion ← j.getObjValAs? String "planner_version"
  let parserVersion ← j.getObjValAs? String "parser_version"
  let descManifestSha256 ← j.getObjValAs? String "desc_manifest_sha256"
  let targetTag ← j.getObjValAs? String "target_tag"
  let targetTriple ← j.getObjValAs? String "target_triple"
  let objFormat ← j.getObjValAs? String "obj_format"
  let cSourceSha256 ← j.getObjValAs? String "c_source_sha256"
  let objSha256 ← j.getObjValAs? String "obj_sha256"
  let prefixMapRecipe ← j.getObjValAs? String "prefix_map_recipe"
  let cleanHomeId ← j.getObjValAs? String "clean_home_id"
  let cleanEnvKeyDigest ← j.getObjValAs? String "clean_env_key_digest"
  let compilerToolFiles ← decodeJsonStringPairs j "compiler_tool_files"
  let cflagsArr ← match j.getObjVal? "cflags" with
    | .ok (.arr xs) => pure xs
    | _ => throw "missing cflags array"
  let cflags ← cflagsArr.toList.mapM (fun v => v.getStr?)
  let headers ← decodeJsonStringPairs j "headers"
  return {
    schema, stubKey, plannerVersion, parserVersion, descManifestSha256,
    targetTag, targetTriple, objFormat, cSourceSha256, objSha256,
    prefixMapRecipe, cleanHomeId, cleanEnvKeyDigest, compilerToolFiles, cflags, headers
  }

private def mkStubReceiptV3Json (r : StubReceiptRecordV3) (symGraphKey symGraphBodySha : String) : Lean.Json :=
  let mkPairs (ps : List (String × String)) : Lean.Json :=
    .arr (ps.toArray.map fun (a, b) => .arr #[.str a, .str b])
  Lean.Json.mkObj [
    ("schema", .str r.schema),
    ("stub_key", .str r.stubKey),
    ("planner_version", .str r.plannerVersion),
    ("parser_version", .str r.parserVersion),
    ("desc_manifest_sha256", .str r.descManifestSha256),
    ("target_tag", .str r.targetTag),
    ("target_triple", .str r.targetTriple),
    ("obj_format", .str r.objFormat),
    ("c_source_sha256", .str r.cSourceSha256),
    ("obj_sha256", .str r.objSha256),
    ("prefix_map_recipe", .str r.prefixMapRecipe),
    ("clean_home_id", .str r.cleanHomeId),
    ("clean_env_key_digest", .str r.cleanEnvKeyDigest),
    ("symgraph_key", .str symGraphKey),
    ("symgraph_body_sha256", .str symGraphBodySha),
    ("compiler_tool_files", mkPairs r.compilerToolFiles),
    ("cflags", .arr (r.cflags.toArray.map .str)),
    ("headers", mkPairs r.headers)
  ]

def tryVerifiedStubHitV3 (cacheDir : System.FilePath) (keyInput : StubCacheKeyInputV3)
    (stubKey : String) (expectedTarget : ExpectedObjTarget) : IO (Option (System.FilePath × String)) := do
  let objPath := cacheDir / s!"init_treeshake_{stubKey}.o"
  let rcptPath := cacheDir / s!"init_treeshake_{stubKey}.receipt.json"
  if !(← objPath.pathExists) || !(← rcptPath.pathExists) then return none
  try
    let j ← Toolchain.loadJson rcptPath
    let .ok rcpt := parseStubReceiptV3Json j | return none
    let bytes ← IO.FS.readBinFile objPath
    let .ok obsFmt := validateObjectHeaderBytes expectedTarget (byteArrayPrefixList bytes 20) | return none
    let obsObjSha := Ffi.sha256Bytes bytes
    let mut obsHdrs : List (String × String) := []
    for (hp, _) in rcpt.headers do
      let p := System.FilePath.mk hp
      if !(← p.pathExists) then return none
      let h ← Ffi.sha256File hp
      obsHdrs := obsHdrs ++ [(hp, h)]
    let chk : StubAdmissionCheckV3 := {
      expectedStubKey := stubKey
      expectedPlannerVersion := keyInput.plannerVersion
      expectedParserVersion := keyInput.parserVersion
      expectedDescManifestSha256 := keyInput.descManifestSha256
      expectedTargetTag := keyInput.targetTag
      expectedTargetTriple := keyInput.targetTriple
      expectedCSourceSha256 := keyInput.cSourceSha256
      expectedPrefixMapRecipe := keyInput.prefixMapRecipe
      expectedCleanHomeId := keyInput.cleanHomeId
      expectedCleanEnvKeyDigest := keyInput.cleanEnvKeyDigest
      expectedCompilerToolFiles := keyInput.compilerToolFiles
      expectedCflags := keyInput.cflags
      observedObjSha256 := obsObjSha
      observedObjFormat := obsFmt
      observedHeaders := obsHdrs
    }
    match validateStubReceiptV3Pure rcpt chk with
    | .ok () => return some (objPath, obsObjSha)
    | .error _ => return none
  catch _ => return none

def hashDepfileHeadersStrict (depPath : System.FilePath) (stageDir : System.FilePath)
    (relMainSrc : String) : IO (Except String (List (String × String))) := do
  if !(← depPath.pathExists) then return .error "missing stub depfile"
  let depText ← IO.FS.readFile depPath
  let mainAbs := (stageDir / relMainSrc).toString
  let mainReal ← try pure (← IO.FS.realPath (stageDir / relMainSrc)).toString catch _ => pure mainAbs
  match parseMakeDepfileStrict depText relMainSrc mainReal with
  | .error e => return .error e
  | .ok hdrs =>
    let mut pairs : List (String × String) := []
    for hp in hdrs do
      if hp == mainAbs || hp == mainReal || hp == relMainSrc then continue
      let p := System.FilePath.mk hp
      if !(← p.pathExists) then return .error s!"depfile header missing: {hp}"
      let rp ← IO.FS.realPath p
      let sha ← Ffi.sha256File rp.toString
      pairs := pairs ++ [(rp.toString, sha)]
    if pairs.isEmpty then return .error "zero transitive headers after normalization"
    return .ok pairs

def validateAndPublishStubObjectV3
    (cacheDir stageDir stageO stageDep : System.FilePath)
    (relMainSrc : String)
    (keyInput : StubCacheKeyInputV3)
    (stubKey symGraphKey symGraphBodySha : String)
    (expectedTarget : ExpectedObjTarget) : IO (Except String (System.FilePath × String)) := do
  if !(← stageO.pathExists) then return .error "staged stub object missing"
  if (← Ffi.sha256File (stageDir / relMainSrc).toString) != keyInput.cSourceSha256 then
    return .error "staged stub C changed during compilation"
  let nowTools ← hashResolvedToolFiles (keyInput.compilerToolFiles.toArray.map (fun (p, _) => System.FilePath.mk p))
  if nowTools != keyInput.compilerToolFiles then return .error "stub compiler inputs changed during compilation"
  let bytes ← IO.FS.readBinFile stageO
  let metadata := match expectedTarget with
    | .wasm32 => InitObjectAudit.inspectWasm bytes
    | .elfRel _ _ => InitObjectAudit.inspectElf bytes
    | .llvmBitcode => .error "unobserved stub bitcode producer"
  if let .error e := metadata then return .error s!"stub metadata refused: {e}"
  let obsFmt ← match validateObjectHeaderBytes expectedTarget (byteArrayPrefixList bytes 20) with
    | .ok f => pure f
    | .error e => return .error s!"fresh stub object header invalid: {e}"
  let obsObjSha := Ffi.sha256Bytes bytes
  let hdrs ← match ← hashDepfileHeadersStrict stageDep stageDir relMainSrc with
    | .ok hs => pure hs
    | .error e => return .error s!"fresh stub depfile verification failed: {e}"
  let rcpt : StubReceiptRecordV3 := {
    schema := stubReceiptSchemaV3
    stubKey := stubKey
    plannerVersion := keyInput.plannerVersion
    parserVersion := keyInput.parserVersion
    descManifestSha256 := keyInput.descManifestSha256
    targetTag := keyInput.targetTag
    targetTriple := keyInput.targetTriple
    objFormat := obsFmt
    cSourceSha256 := keyInput.cSourceSha256
    objSha256 := obsObjSha
    prefixMapRecipe := keyInput.prefixMapRecipe
    cleanHomeId := keyInput.cleanHomeId
    cleanEnvKeyDigest := keyInput.cleanEnvKeyDigest
    compilerToolFiles := keyInput.compilerToolFiles
    cflags := keyInput.cflags
    headers := hdrs
  }
  let chk : StubAdmissionCheckV3 := {
    expectedStubKey := stubKey
    expectedPlannerVersion := keyInput.plannerVersion
    expectedParserVersion := keyInput.parserVersion
    expectedDescManifestSha256 := keyInput.descManifestSha256
    expectedTargetTag := keyInput.targetTag
    expectedTargetTriple := keyInput.targetTriple
    expectedCSourceSha256 := keyInput.cSourceSha256
    expectedPrefixMapRecipe := keyInput.prefixMapRecipe
    expectedCleanHomeId := keyInput.cleanHomeId
    expectedCleanEnvKeyDigest := keyInput.cleanEnvKeyDigest
    expectedCompilerToolFiles := keyInput.compilerToolFiles
    expectedCflags := keyInput.cflags
    observedObjSha256 := obsObjSha
    observedObjFormat := obsFmt
    observedHeaders := hdrs
  }
  match validateStubReceiptV3Pure rcpt chk with
  | .error e => return .error s!"fresh stub receipt self-check failed: {e}"
  | .ok () =>
    let dstO := cacheDir / s!"init_treeshake_{stubKey}.o"
    let dstRcpt := cacheDir / s!"init_treeshake_{stubKey}.receipt.json"
    let lockFile := cacheDir / s!"init_treeshake_{stubKey}.lock"
    let pid ← IO.Process.getPID
    withCacheKeyLock lockFile do
      let tmpO := System.FilePath.mk (dstO.toString ++ s!".tmp-{pid}")
      let tmpRcpt := System.FilePath.mk (dstRcpt.toString ++ s!".tmp-{pid}")
      Toolchain.copyFileVerified stageO tmpO
      IO.FS.rename tmpO dstO
      IO.FS.writeFile tmpRcpt ((mkStubReceiptV3Json rcpt symGraphKey symGraphBodySha).pretty 2 ++ "\n")
      IO.FS.rename tmpRcpt dstRcpt
    return .ok (dstO, obsObjSha)

/-! ### Decision Telemetry & Web/Wasm VD-NFIE Entry Point -/

def decisionToJson (profile : String) (decision : InitTreeshakeDecision)
    (symGraphCached stubCached : Bool) (stubKey : String) (secs : Float) : Lean.Json :=
  let secsJson := match Lean.JsonNumber.fromFloat? secs with
    | .inr n => Lean.Json.num n
    | .inl _ => Lean.Json.num 0
  let common : List (String × Lean.Json) := [
    ("profile", .str profile),
    ("decision", .str decision.kindStr),
    ("planner_version", .str currentPlannerVersion),
    ("parser_version", .str currentParserVersion),
    ("symgraph_schema", .str symGraphSchemaV4),
    ("init_desc_schema", .str initDescSchemaV1),
    ("stub_schema", .str stubReceiptSchemaV3),
    ("clean_home_id", .str defaultCleanHomeId),
    ("symgraph_cached", .bool symGraphCached),
    ("stub_obj_cached", .bool stubCached),
    ("seconds", secsJson)
  ]
  match decision with
  | .admittedPruned plan =>
    Lean.Json.mkObj (common ++ [
      ("enabled", .bool true),
      ("symbol_graph_validation", .str "fresh_nm"),
      ("stub_validation", .str "fresh_compile_and_private_output"),
      ("stub_compiler_executed", .bool true),
      ("reason_code", .str "admitted_verified_inert_pruning"),
      ("desc_manifest_sha256", .str plan.descManifestSha256),
      ("stub_key", .str stubKey),
      ("live_objs", .num plan.liveObjs.length),
      ("promoted_effectful_objs", .num plan.promotedEffectfulObjs.length),
      ("pruned_inert_objs", .num plan.prunedInertObjs.length),
      ("transitively_inert_inits", .num plan.transitivelyInert.length),
      ("inert_needs_rt_boot", .num plan.inertNeedsRtBoot.length),
      ("stub_count", .num plan.stubs.length)
    ])
  | .fallbackReference reason =>
    Lean.Json.mkObj (common ++ [
      ("enabled", .bool false),
      ("reason_code", .str reason.code),
      ("detail", .str reason.detail)
    ])
  | .rejected reason =>
    Lean.Json.mkObj (common ++ [
      ("enabled", .bool false),
      ("reason_code", .str reason.code),
      ("detail", .str reason.detail)
    ])

/-- Pin logical input paths, so a retargeted symlink cannot retain a stale canonical pin. -/
def pinLinkInputs (paths : Array System.FilePath) : IO (List (String × String)) := do
  let cwd ← IO.currentDir
  paths.toList.mapM fun path => do
    let path := if path.isAbsolute then path else cwd / path
    Toolchain.assertNotDevShm "initializer link input" path
    pure (path.toString, ← Ffi.sha256File path.toString)

def verifyInputPins (pins : List (String × String)) : IO Unit := do
  for (path, expected) in pins do
    unless expected == (← Ffi.sha256File path) do
      throw <| IO.userError s!"initializer link input changed: {path}"

structure TreeshakeOutcome where
  stubObj  : Option System.FilePath
  decision : InitTreeshakeDecision
  json     : Lean.Json
  inputPins : List (String × String) := []
  deriving Inhabited

/-- Detailed Wasm VD-NFIE admission driver (`symgraph/4` + `init-desc/1` + `stub/3` + clean-env).
    When verified C descriptors & observed compile/section receipts are absent (e.g. baseline
    prebuilt archives), honestly selects `fallbackReference` (`stubObj := none`) and links the
    compiled Lean reference without fabricating unverified stubs. -/
def buildWasmInitTreeshakeWith
    (cacheDir : System.FilePath)
    (profile : String)
    (appObjs : Array System.FilePath)
    (release : Bool)
    (lto : Bool := false)
    (nmBin : System.FilePath := Toolchain.llvmNmBin)
    (emccBin : System.FilePath := Toolchain.emccBin)
    (taggedArchives? : Option (Array TaggedArchiveInput) := none)
    (useCompileLocks : Bool := true) : IO (Except String (Option TreeshakeOutcome)) := do
  let t0 ← Ffi.nowMs
  let manualDisable := ((← IO.getEnv "LAKEPORT_NO_INIT_TREESHAKE").getD "") == "1"
  if manualDisable then
    let dec : InitTreeshakeDecision := .fallbackReference .manualDisableEnv
    let t1 ← Ffi.nowMs
    let secs := Float.ofNat (t1 - t0).toNat / 1000.0
    return .ok (some { stubObj := none, decision := dec, json := decisionToJson profile dec false false "" secs })
  try
    Toolchain.assertNotDevShm "wasmTreeshakeCacheDir" cacheDir
    if lto then
      let dec : InitTreeshakeDecision := .fallbackReference (.unsupportedLtoBitcodeBridge "Wasm app inputs")
      return .ok (some {
        stubObj := none, decision := dec
        json := decisionToJson profile dec false false "" 0 })
    let cleanHome ← ensureVerifiedCleanHome
    let pid ← IO.Process.getPID
    let scratchTmp := cacheDir / "treeshake-scratch" / s!"wasm-{pid}-{t0}"
    Toolchain.assertNotDevShm "wasmTreeshakeScratch" scratchTmp
    IO.FS.createDirAll scratchTmp
    let (_, _, producerCache, _) ← Toolchain.ensureDirs
    let platformVars : List (String × String) := [
      ("EM_CONFIG", (Toolchain.emsdkDir / ".emscripten").toString),
      ("EM_CACHE", producerCache.toString), ("EMCC_CORES", "1")]
    let archives : Array TaggedArchiveInput := taggedArchives?.getD #[
      { linkPos := 1, tag := "closure", path := Toolchain.closureArchive, mode := .singlePass },
      { linkPos := 2, tag := "Std", path := Toolchain.stdArchive, mode := .singlePass },
      { linkPos := 3, tag := "Init", path := Toolchain.webrtDir / "build/init/libInit.a", mode := .singlePass },
      { linkPos := 4, tag := "leanrt", path := Toolchain.webrtDir / "build/leanrt/libleanrt.a", mode := .singlePass },
      { linkPos := 5, tag := "leanrt", path := Toolchain.webrtDir / "build/libuv/libuv.a", mode := .singlePass }
    ]
    let inputPins ← pinLinkInputs ((archives.map (·.path)) ++ appObjs)
    if !archives.isEmpty && !(← hasArchiveDescriptorBundle archives) then
      verifyInputPins inputPins
      let decision : InitTreeshakeDecision := .fallbackReference .missingSemanticDescriptor
      let t1 ← Ffi.nowMs
      let secs := Float.ofNat (t1 - t0).toNat / 1000.0
      return .ok (some {
        stubObj := none, decision,
        json := decisionToJson profile decision false false "" secs })
    let sgOutcome ← loadCachedArchiveSymGraphV4Detailed nmBin cleanHome scratchTmp platformVars archives
    let nmReal ← resolveExecutablePath nmBin.toString #[("PATH", some "/usr/bin:/bin")]
    let nmDir := nmReal.parent.getD (System.FilePath.mk "/usr/bin")
    let nmEnv := buildCleanSubprocessEnv cleanHome scratchTmp nmDir platformVars
    let appMode : ArchiveLinkMode := if lto then .ltoBitcode else .singlePass
    let appSymObjs ← scanPathsWithNmV4 nmReal nmEnv "app" 0 archives.size appMode appObjs
    let objRecords ← buildPlannerObjRecords archives sgOutcome.objs appSymObjs cleanHome scratchTmp .wasmO3 appObjs
    verifyInputPins inputPins
    let decision := InitSemanticPlanner.decideInitTreeshakeWith Ffi.sha256Str objRecords false
    match decision with
    | .fallbackReference _ =>
      let t1 ← Ffi.nowMs
      let secs := Float.ofNat (t1 - t0).toNat / 1000.0
      return .ok (some {
        stubObj := none, decision,
        json := decisionToJson profile decision sgOutcome.cached false "" secs
      })
    | .rejected reason =>
      return .error s!"wasm init_treeshake rejected ({reason.code}): {reason.detail}"
    | .admittedPruned plan =>
      let emccReal ← resolveExecutablePath emccBin.toString #[("PATH", some "/usr/bin:/bin")]
      let emccDir := emccReal.parent.getD (System.FilePath.mk "/usr/bin")
      let ccEnv := buildCleanSubprocessEnv cleanHome scratchTmp emccDir platformVars
      let cleanDigest := computeCleanEnvKeyDigest Ffi.sha256Str defaultCleanHomeId emccDir.toString platformVars
      let optFlag := if release then "-Oz" else "-O1"
      let cflags : Array String := #[
        "-x", "c", optFlag, "-DNDEBUG", "-ffunction-sections", "-fdata-sections",
        "-fwasm-exceptions", "-DLEAN_EMSCRIPTEN",
        "-I", (Toolchain.webrtDir / "build/include").toString
      ]
      let toolFiles ← resolveWasmCompilerToolFiles emccReal ccEnv cflags
      let cSha := Ffi.sha256Str plan.cSource
      let keyInput : StubCacheKeyInputV3 := {
        descManifestSha256 := plan.descManifestSha256
        targetTag := "wasm32"
        targetTriple := Toolchain.wasmTargetTriple
        cSourceSha256 := cSha
        compilerToolFiles := toolFiles
        cflags := cflags.toList
        cleanEnvKeyDigest := cleanDigest
      }
      let stubKey := computeStubCacheKeyV3 Ffi.sha256Str keyInput
      let tsCacheDir := cacheDir / "treeshake-v3"
      IO.FS.createDirAll tsCacheDir
      let privateOutO := scratchTmp / s!"init_treeshake_{strTake stubKey 16}.o"
      let cachedBytes? ← match ← tryVerifiedStubHitV3 tsCacheDir keyInput stubKey .wasm32 with
        | some (path, _) => pure (some (← IO.FS.readBinFile path))
        | none => pure none
      let stageDir := scratchTmp / s!"stage-{strTake stubKey 16}"
      IO.FS.createDirAll stageDir
      let stageC := stageDir / "init_treeshake.c"
      let stageO := stageDir / "init_treeshake.o"
      let stageDep := stageDir / "init_treeshake.d"
      IO.FS.writeFile stageC plan.cSource
      let prefixMapFlag := s!"-ffile-prefix-map={stageDir}={defaultStubPrefixMapDst}"
      let (compCmd, compArgs) := Toolchain.spawnSpec emccReal.toString
        (cflags ++ #[prefixMapFlag, "-MD", "-MF", "init_treeshake.d", "-c", "init_treeshake.c", "-o", "init_treeshake.o"])
      let compileAct : IO IO.Process.Output := Toolchain.runCancellableProcess compCmd compArgs
        (cwd := some stageDir) (env := ccEnv) (inheritEnv := false) (timeoutSec := 900)
      let res ← if useCompileLocks then Toolchain.withCompileLocks compileAct else compileAct
      if res.exitCode != 0 then
        return .error s!"init_treeshake compile failed: {tailStr (res.stdout ++ res.stderr) 1500}"
      match ← validateAndPublishStubObjectV3 tsCacheDir stageDir stageO stageDep "init_treeshake.c"
          keyInput stubKey sgOutcome.key sgOutcome.bodySha .wasm32 with
      | .error e => return .error e
      | .ok _ => pure ()
      let freshBytes ← IO.FS.readBinFile stageO
      let objCached := cachedBytes?.any (· == freshBytes)
      -- A mutable shared cache object is never the executable output authority.
      Toolchain.copyFileVerified stageO privateOutO
      verifyInputPins inputPins
      let outputPin ← pinLinkInputs #[privateOutO]
      let t1 ← Ffi.nowMs
      let secs := Float.ofNat (t1 - t0).toNat / 1000.0
      return .ok (some {
        stubObj := some privateOutO
        decision
        json := decisionToJson profile decision sgOutcome.cached objCached stubKey secs
        inputPins := inputPins ++ outputPin
      })
  catch e =>
    return .error s!"init_treeshake error: {e}"

/-- Generate and compile (content-addressed cached under `stub/3`) `init_treeshake.o` for Wasm
    linking when verified descriptors admit pruning, or fall back honestly to compiled reference. -/
def buildWasmInitTreeshake (cacheDir : System.FilePath) (profile : String) (appObjs : Array System.FilePath)
    (release : Bool) (lto : Bool := false) : IO (Except String (Option TreeshakeOutcome)) :=
  buildWasmInitTreeshakeWith cacheDir profile appObjs release lto

/-- Keep the `keep` most recently modified entries of a cache directory, removing older ones
    (temporary `.tmp-*` entries younger than an hour are left alone). Best effort. -/
def pruneCacheDir (dir : System.FilePath) (keep : Nat) : IO Unit := do
  try
    let entries ← dir.readDir
    let mut rows : Array (Nat × System.FilePath) := #[]
    for e in entries do
      if e.fileName.startsWith ".tmp-" then continue
      let md ← e.path.metadata
      rows := rows.push (md.modified.sec.toNat, e.path)
    if rows.size <= keep then return
    let sorted := rows.qsort (fun a b => a.1 > b.1)
    for (_, path) in sorted.extract keep sorted.size do
      Toolchain.removeDirRecursiveSafe path
  catch _ => pure ()

/-! ## Deterministic Brotli Pre-compression (via built-in Node `node:zlib`) -/

/-- Content-addressed store of brotli outputs (`runtime-cache/br-q<quality>/<sha256>.br`): release
    brotli at quality 11 costs ~7 s for a 2.2 MB module, and unchanged files (runtime JS, fonts, the
    hashed copy of the wasm) are compressed again on every build otherwise. Entries are written
    atomically, keyed by the uncompressed bytes. Corrupt entries are not detected beyond size. -/
private def brotliCachePath (quality : Nat) (sha : String) : IO System.FilePath := do
  let dir := (← runtimeCacheRoot) / s!"br-q{quality}"
  IO.FS.createDirAll dir
  pure (dir / s!"{sha}.br")

/-- Compress `p` to `brPath` using Brotli via Node's built-in `zlib.brotliCompressSync`.
    Returns `(rawBytes, brotliBytes)` or `none` if `node` is unavailable. -/
private def brotliCompressNode (p brPath : System.FilePath) (quality : Nat) : IO (Option (Nat × Nat)) := do
  let nodeCmd ← do
    if let some envNode := (← IO.getEnv "LAKEPORT_NODE").filter (fun s => !(strTrim s).isEmpty) then
      pure envNode
    else if System.Platform.isWindows then
      let winNode := System.FilePath.mk "C:\\Program Files\\nodejs\\node.exe"
      if ← winNode.pathExists then pure winNode.toString else pure "node.exe"
    else
      pure "node"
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

/-- Write `<p>.br` (brotli at `quality`) and return `(raw, compressed)` sizes, reusing the
    content-addressed brotli store when the same bytes were compressed before. -/
def brotliKeep (p : System.FilePath) (quality : Nat := 11) : IO (Option (Nat × Nat)) := do
  let brPath : System.FilePath := p.toString ++ ".br"
  let sha ← try Ffi.sha256File p.toString catch _ => return ← brotliCompressNode p brPath quality
  let cached ← brotliCachePath quality sha
  if ← cached.pathExists then
    try
      Toolchain.copyFileVerified cached brPath
      return some ((← p.metadata).byteSize.toNat, (← brPath.metadata).byteSize.toNat)
    catch _ => pure ()
  let r ← brotliCompressNode p brPath quality
  if r.isSome then
    try
      let pid ← IO.Process.getPID
      let tmp := System.FilePath.mk (cached.toString ++ s!".tmp-{pid}")
      Toolchain.copyFileVerified brPath tmp
      IO.FS.rename tmp cached
      if let some dir := cached.parent then pruneCacheDir dir 512
    catch _ => pure ()
  return r

/-! ## Linked web artifact cache

`build web` links the same inputs again on a no-op rebuild, and a release link spends ~25–45 s in
Binaryen. The cache stores the post-processed `app_lp2.wasm`, `app_lp2.js` and the symbol map under
`runtime-cache/link-web-<profile>/<key>/`. The key is a sha256 over:
- the link argv, with every input file replaced by its content sha256 and the output path abstracted;
- the post-link step description;
- the identity of the Emscripten toolchain: version, LLVM root and the sha256 of clang and wasm-opt;
- the sysroot archives present in the em-cache.

A hit skips em++ and wasm-opt only. Every post-link audit (exports, symbol and P2-1 audits, size
report) still runs on the restored bytes. Trust: Emscripten's JS library sources are identified by
the version file and the emsdk path, not by hashing them; editing an emsdk in place is unsupported. -/

def linkCacheDir (profile : String) : IO System.FilePath := do
  let dir := (← runtimeCacheRoot) / s!"link-web-{profile}"
  IO.FS.createDirAll dir
  pure dir

/-- Content key for a link. `argv` is the em++ argv; `outPath` is its `-o` target (abstracted);
    `postLink` describes the deterministic post-link step applied before storing. -/
def linkCacheKey (argv : Array String) (outPath : String) (postLink : String) : IO String := do
  let mut parts : Array String := #["lakeport.link-cache/1", s!"post:{postLink}"]
  for a in argv do
    if a == outPath then
      parts := parts.push "out:<o>"
    else
      let fp := System.FilePath.mk a
      if !a.startsWith "-" && (← fp.pathExists) && !(← fp.isDir) then
        let h ← Ffi.sha256File a
        parts := parts.push s!"file:{h}"
      else
        parts := parts.push s!"arg:{a}"
  let emsdk := Toolchain.emsdkDir
  parts := parts.push s!"emsdk:{emsdk}"
  for rel in #["upstream/emscripten/emscripten-version.txt",
      "upstream/bin/" ++ Toolchain.exeName "clang",
      "upstream/bin/" ++ Toolchain.exeName "wasm-opt",
      "upstream/bin/" ++ Toolchain.exeName "wasm-ld"] do
    let f := emsdk / rel
    let h ← if ← f.pathExists then Ffi.sha256File f.toString else pure "absent"
    parts := parts.push s!"{rel}:{h}"
  let (_, _, emCache, _) ← Toolchain.ensureDirs
  let libDir := emCache / "sysroot/lib/wasm32-emscripten"
  for f in essentialEmSysrootFiles do
    let fp := libDir / f
    if ← fp.pathExists then
      let h ← Ffi.sha256File fp.toString
      parts := parts.push s!"sysroot:{f}:{h}"
  pure (Ffi.sha256Str ("\n".intercalate parts.toList))

/-- Restore a cached link into `wasmDir` (`app_lp2.wasm`, `app_lp2.js`) and `symbolsOut`.
    Returns `false` (and leaves no partial outputs it wrote) when the entry is absent or incomplete. -/
def linkCacheRestore (profile key : String) (wasmDir symbolsOut : System.FilePath) : IO Bool := do
  let entry := (← linkCacheDir profile) / key
  let files := #[("app_lp2.wasm", wasmDir / "app_lp2.wasm"), ("app_lp2.js", wasmDir / "app_lp2.js"),
    ("app_lp2.js.symbols", symbolsOut)]
  for (name, _) in files do
    if !(← (entry / name).pathExists) then return false
  try
    for (name, dst) in files do
      Toolchain.copyFileVerified (entry / name) dst
    return true
  catch _ =>
    for (_, dst) in files do
      try IO.FS.removeFile dst catch _ => pure ()
    return false

/-- Store a completed link (after post-link processing) under `key`; best effort, atomic per entry. -/
def linkCacheStore (profile key : String) (wasmDir symbolsPath : System.FilePath) : IO Unit := do
  try
    let dir ← linkCacheDir profile
    let entry := dir / key
    if ← entry.pathExists then return
    let pid ← IO.Process.getPID
    let now ← Ffi.nowMs
    let tmp := dir / s!".tmp-{key}-{pid}-{now}"
    IO.FS.createDirAll tmp
    Toolchain.copyFileVerified (wasmDir / "app_lp2.wasm") (tmp / "app_lp2.wasm")
    Toolchain.copyFileVerified (wasmDir / "app_lp2.js") (tmp / "app_lp2.js")
    Toolchain.copyFileVerified symbolsPath (tmp / "app_lp2.js.symbols")
    try IO.FS.rename tmp entry catch _ =>
      Toolchain.removeDirRecursiveSafe tmp
    pruneCacheDir dir 16
  catch _ => pure ()

end LakeportCli.WasmCache
