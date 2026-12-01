import Lean.Data.Json
import LakeportCli.Ffi
import LakeportCli.Types
import LakeportCli.Progress

namespace LakeportCli.Toolchain

/-! ## Pinned Paths & Governance Constants -/

/-- Local deployment configuration is data, never a compiled workstation path. -/
private partial def findRepo (p : System.FilePath) : IO (Option System.FilePath) := do
  if ← (p / "packages/lakeport-cli/src").pathExists then return some p
  match p.parent with
  | some q => if q == p then return none else findRepo q
  | none => return none

initialize userHome : System.FilePath ← do
  if let some home := ((← IO.getEnv "HOME").map strTrim).filter (!·.isEmpty) then
    return System.FilePath.mk home
  IO.currentDir

initialize cacheHome : System.FilePath ← do
  if let some cache := ((← IO.getEnv "XDG_CACHE_HOME").map strTrim).filter (!·.isEmpty) then
    return System.FilePath.mk cache
  pure (userHome / ".cache")

initialize lakeportHome : System.FilePath ← do
  if let some lpHome := ((← IO.getEnv "LAKEPORT_HOME").map strTrim).filter (!·.isEmpty) then
    return System.FilePath.mk lpHome
  pure (cacheHome / "lakeport")

def toolchainsDir : System.FilePath := lakeportHome / "toolchains"

initialize repoDir : System.FilePath ← do
  if let some p := ((← IO.getEnv "LAKEPORT_REPO").map strTrim).filter (!·.isEmpty) then
    return System.FilePath.mk p
  if let some p ← findRepo ((← IO.appPath).parent.getD ".") then return p
  if let some p ← findRepo (← IO.currentDir) then return p
  let cachedRepo := toolchainsDir / "repo"
  if ← (cachedRepo / "packages/lakeport-cli/src").pathExists then
    return cachedRepo
  return lakeportHome / "unconfigured-repo"

def hasDiscoveredRepo : IO Bool :=
  (repoDir / "packages/lakeport-cli/src").pathExists

structure Config where
  resources : Lean.Json
  deriving Inhabited

def resolveToolchainConfigPath : IO System.FilePath := do
  if let some p := ((← IO.getEnv "LAKEPORT_TOOLCHAIN_CONFIG").map strTrim).filter (!·.isEmpty) then
    return System.FilePath.mk p
  let repoCfg := repoDir / ".lakeport/toolchain.json"
  if ← repoCfg.pathExists then
    return repoCfg
  -- If running inside a git worktree, check the main worktree's `.lakeport/toolchain.json`
  let gitDot := repoDir / ".git"
  if (← gitDot.pathExists) && !(← gitDot.isDir) then
    try
      let r ← IO.Process.output { cmd := "git", args := #["-C", repoDir.toString, "rev-parse", "--git-common-dir"] }
      if r.exitCode == 0 then
        let commonRaw := strTrim r.stdout
        if !commonRaw.isEmpty then
          let commonDir :=
            if commonRaw.startsWith "/" then System.FilePath.mk commonRaw
            else repoDir / commonRaw
          if let some mainRoot := commonDir.parent then
            let mainCfg := mainRoot / ".lakeport/toolchain.json"
            if ← mainCfg.pathExists then
              return mainCfg
    catch _ => pure ()
  let managedCfg := toolchainsDir / "toolchain.json"
  if ← managedCfg.pathExists then
    return managedCfg
  return repoCfg

initialize config : Config ← do
  let path ← resolveToolchainConfigPath
  if !(← path.pathExists) then return ⟨Lean.Json.mkObj []⟩
  let raw ← IO.FS.readFile path
  match Lean.Json.parse raw with
  | .ok j => return ⟨j⟩
  | .error e => throw <| IO.userError s!"Invalid toolchain config {path}: {e}"

def configuredPath (key env : String) : IO System.FilePath := do
  if let some p ← IO.getEnv env then return System.FilePath.mk p
  if let .ok p := config.resources.getObjValAs? String key then return System.FilePath.mk p
  return repoDir / ".lakeport/missing-resource-configure" / key

initialize leanTcDir : System.FilePath ← do
  if let some p := ((← IO.getEnv "LAKEPORT_LEAN_TC").map strTrim).filter (!·.isEmpty) then
    return System.FilePath.mk p
  if let .ok p := config.resources.getObjValAs? String "leanTcDir" then return System.FilePath.mk p
  let managedLean := toolchainsDir / "lean-4.35.0"
  if ← (managedLean / "bin/lean").pathExists then
    return managedLean
  try
    let r ← IO.Process.output {cmd := "lean", args := #["--print-prefix"]}
    if r.exitCode == 0 then
      let out := r.stdout.trimAscii.toString
      if !out.isEmpty then
        return System.FilePath.mk out
  catch _ => pure ()
  return toolchainsDir / "missing-lean-4.35.0"


def wire2PureDir : System.FilePath := repoDir / "packages/lakeport-web/wire2-pure"
def s3Dir : System.FilePath := wire2PureDir / "lp2-stage3-wasm-v1"
def s3bDir : System.FilePath := wire2PureDir / "lp2-stage3b-wasm-v2"
def s2Dir : System.FilePath := wire2PureDir / "lp2-stage2-native-v1"
def s1Dir : System.FilePath := wire2PureDir / "lp2-stage1-static-v1"
def webPkgDir : System.FilePath := repoDir / "packages/lakeport-web"
def hostDir : System.FilePath := webPkgDir / "host"
def browser2Dir : System.FilePath := webPkgDir / "browser2"
def tests2Dir : System.FilePath := webPkgDir / "tests2"
def demo2Dir : System.FilePath := webPkgDir / "demo2"
def demoWasmDir : System.FilePath := demo2Dir / "wasm"
def ce2Dir : System.FilePath := repoDir / "experiments/component-view-producer/entry2-root"
def cvpDir : System.FilePath := repoDir / "experiments/component-view-producer"
def parentS3Verification : System.FilePath := repoDir / "experiments/wire2-design-parent/lp2-stage3-5-wasm-verification-v1.json"
def currentGatesFile : System.FilePath := repoDir / "experiments/demo-integration-parent/CURRENT-GATES.md"
def retirementManifestPath : System.FilePath := repoDir / "docs/implementation/140-python-retirement-manifest.json"

initialize cliDir : System.FilePath ← do
  if let some p := ((← IO.getEnv "LAKEPORT_CLI_DIR").map strTrim).filter (!·.isEmpty) then
    return System.FilePath.mk p
  if let some binDir := (← IO.appPath).parent then
    if let some parentDir := binDir.parent then
      if ← (parentDir / "web-runtime/boot.mjs").pathExists then
        return parentDir
  return repoDir / "packages/lakeport-cli"
def webRuntimeDir : System.FilePath := cliDir / "web-runtime"
def shimPath : System.FilePath := hostDir / "lakeport_runtime.c"
def lp2HeaderPath : System.FilePath := hostDir / "lakeport.h"

def sdkPackages : Array System.FilePath := #[
  repoDir / "packages/lakeport-style",
  repoDir / "packages/lakeport-router",
  repoDir / "packages/lakeport-effects",
  repoDir / "packages/lakeport-json",
  repoDir / "packages/lakeport-xml"
]

initialize s3TaskCache : System.FilePath ← configuredPath "s3TaskCache" "LAKEPORT_S3_TASK_CACHE"
initialize s3bTaskCache : System.FilePath ← configuredPath "s3bTaskCache" "LAKEPORT_S3B_TASK_CACHE"
initialize stage2AttemptDir : System.FilePath ← configuredPath "stage2AttemptDir" "LAKEPORT_STAGE2_ATTEMPT_DIR"
initialize emCacheSource : System.FilePath ← configuredPath "emCacheSource" "LAKEPORT_EM_CACHE_SOURCE"
initialize oleanBaseSource : System.FilePath ← configuredPath "oleanBaseSource" "LAKEPORT_OLEAN_BASE_SOURCE"

def defaultTaskDir : System.FilePath := cacheHome / "lakeport/tasks/lean-cli-v1"

private def normalizeLexicalAbsPath (cwd : System.FilePath) (p : System.FilePath) : String := Id.run do
  let raw := p.toString
  let absRaw := if p.isRelative then (cwd / p).toString else raw
  let mut stack : Array String := #[]
  for seg in absRaw.splitOn "/" do
    if seg.isEmpty || seg == "." then
      continue
    else if seg == ".." then
      if !stack.isEmpty then stack := stack.pop
    else
      stack := stack.push seg
  return if stack.isEmpty then "/" else "/" ++ "/".intercalate stack.toList

private def isLexicalDevShm (s : String) : Bool :=
  s == "/dev/shm" || s.startsWith "/dev/shm/"

/-- Check whether `p` (lexically, via multi-hop symlink expansion including dangling symlinks,
    or via `realPath` of its longest existing prefix) resolves to `/dev/shm` or inside `/dev/shm`. -/
def isDevShmPath (p : System.FilePath) : IO Bool := do
  let raw := p.toString
  if isLexicalDevShm raw then
    return true
  let cwd ← IO.currentDir
  let mut curStr := normalizeLexicalAbsPath cwd p
  if isLexicalDevShm curStr then
    return true
  -- Expand symlinks segment-by-segment (handles dangling symlinks like `/tmp/link -> /dev/shm/missing`
  -- where `pathExists` returns `false`, as well as relative multi-hop symlink chains).
  for _ in [0:16] do
    let segs : Array String := ((curStr.splitOn "/").filter fun s => !s.isEmpty).toArray
    let mut expanded : Option String := none
    let mut prefixStr := ""
    for i in [0:segs.size] do
      prefixStr := prefixStr ++ "/" ++ segs[i]!
      let isLnk ← try Ffi.isSymlink prefixStr catch _ => pure false
      if isLnk then
        let target ← try Ffi.readLink prefixStr catch _ => pure ""
        if !target.isEmpty then
          let parentStr :=
            if i == 0 then "/"
            else "/" ++ "/".intercalate (segs.extract 0 i).toList
          let baseTarget :=
            if target.startsWith "/" then target
            else parentStr ++ "/" ++ target
          let rest := segs.extract (i + 1) segs.size
          let combined :=
            if rest.isEmpty then baseTarget
            else baseTarget ++ "/" ++ "/".intercalate rest.toList
          expanded := some (normalizeLexicalAbsPath cwd (System.FilePath.mk combined))
          break
    match expanded with
    | some nextStr =>
      if isLexicalDevShm nextStr then
        return true
      if nextStr == curStr then
        break
      curStr := nextStr
    | none => break
  let finalSegs : Array String := ((curStr.splitOn "/").filter fun s => !s.isEmpty).toArray
  let mut cur := System.FilePath.mk curStr
  let mut suffix : Array String := #[]
  for _ in [0:finalSegs.size + 1] do
    if ← cur.pathExists then
      let realCur ← try IO.FS.realPath cur catch _ => pure cur
      let realFull := suffix.foldr (fun seg acc => acc / seg) realCur
      return isLexicalDevShm realFull.toString
    match cur.parent, cur.fileName with
    | some par, some fn =>
      if par == cur then break
      suffix := suffix.push fn
      cur := par
    | _, _ => break
  return false

/-- Refuse any path that lexically or canonically resolves into `/dev/shm`. -/
def assertNotDevShm (label : String) (p : System.FilePath) : IO Unit := do
  if ← isDevShmPath p then
    throw <| IO.userError s!"{label} ({p}) must be disk-backed, never /dev/shm"

def getTaskDir : IO System.FilePath := do
  let p ← match (← IO.getEnv "LAKEPORT_TASK_DIR") with
    | some v => pure (if (strTrim v).isEmpty then defaultTaskDir else System.FilePath.mk v)
    | none => pure defaultTaskDir
  assertNotDevShm "LAKEPORT_TASK_DIR" p
  pure p


def leanBin : System.FilePath := leanTcDir / "bin/lean"
def leancBin : System.FilePath := leanTcDir / "bin/leanc"
def libLeanDir : System.FilePath := leanTcDir / "lib/lean"

initialize emsdkDir : System.FilePath ← do
  if let some p ← IO.getEnv "EMSDK" then return System.FilePath.mk p
  if let some p ← IO.getEnv "LAKEPORT_EMSDK_DIR" then return System.FilePath.mk p
  if let .ok p := config.resources.getObjValAs? String "emsdkDir" then return System.FilePath.mk p
  let r ← IO.Process.output {cmd := "sh", args := #["-c", "command -v emcc"]}
  if r.exitCode == 0 then
    let executable ← IO.FS.realPath (System.FilePath.mk r.stdout.trimAscii.toString)
    return ((executable.parent.getD ".").parent.getD ".").parent.getD "."
  return repoDir / ".lakeport/missing-resource-configure/emsdkDir"
def emccBin : System.FilePath := emsdkDir / "upstream/emscripten/emcc"
def emxxBin : System.FilePath := emsdkDir / "upstream/emscripten/em++"
def emarBin : System.FilePath := emsdkDir / "upstream/emscripten/emar"
def llvmNmBin : System.FilePath := emsdkDir / "upstream/bin/llvm-nm"
initialize webrtDir : System.FilePath ← configuredPath "webrtDir" "LAKEPORT_WEBRT_DIR"

/-- Versioned closure release; preserve the accepted Stage 3b archive and receipt. -/
initialize closureReleaseDir : System.FilePath ← configuredPath "closureReleaseDir" "LAKEPORT_CLOSURE_RELEASE_DIR"
initialize closureArchive : System.FilePath ← configuredPath "closureArchive" "LAKEPORT_CLOSURE_ARCHIVE"
initialize stdArchive : System.FilePath ← configuredPath "stdArchive" "LAKEPORT_STD_ARCHIVE"
def e2bArchive : System.FilePath := s3bTaskCache / "lib/libEntry2BringupClosure.a"


/-- Expected hashes are deployment inputs; source hashes belong in build receipts. -/
def resourcePins : Array (String × String) :=
  match config.resources.getObjVal? "sha256" with
  | .ok (.obj xs) => xs.toArray.filterMap fun (p, v) => v.getStr?.toOption.map (p, ·)
  | _ => #[]

def validateResource (path : System.FilePath) : IO Unit := do
  let some (_, expected) := resourcePins.find? (fun (p, _) => p == path.toString)
    | throw <| IO.userError s!"Configure sha256 manifest entry for {path} in LAKEPORT_TOOLCHAIN_CONFIG"
  if expected.length != 64 || (← Ffi.sha256File path.toString) != expected then
    throw <| IO.userError s!"Toolchain resource SHA256 mismatch: {path}"

def baseLibs : Array System.FilePath := #[
  closureArchive,
  stdArchive,
  webrtDir / "build/init/libInit.a",
  webrtDir / "build/leanrt/libleanrt.a",
  webrtDir / "build/libuv/libuv.a"
]

def locks : Array String := #[
  (cacheHome / "lakeport/locks/pure-compile.lock").toString,
  (cacheHome / "lakeport/locks/lean-build.lock").toString
]

def toolchainPins : Array (String × String) := #[
  ((leanBin).toString, "bf8d54e4714cc4b03d3f6bb34c83b7202b87e49c8bfcbff6895c085bb90ceb38"),
  ((libLeanDir / "libleanshared.so").toString, "efef27df56f2197139afe12f1a2b63913a05f1aba81ce88824c44100431ed8c4"),
  ((libLeanDir / "libleanshared_1.so").toString, "691bf49d9e542a15808fad9d1f8c5df45860166f77efa57961b5335e65a3a0ed"),
  ((libLeanDir / "libleanshared_2.so").toString, "141cbfdb3bc2016cd68e0bebc2e5494818213b462ed985afa6d975d4872fb8ec"),
  ((libLeanDir / "libInit_shared.so").toString, "7831b707e868cee76c353d26649fbd8981b2f4d7e0329af55bbf4fa9e0c69350")
]

def webrtPins : Array (String × String) := #[
  ((webrtDir / "build/init/libInit.a").toString, "46b3d7afb52632e00e6e8d3763c5f8dfa55777a0c39f2eecc0d98ae3bd9a0258"),
  ((webrtDir / "build/leanrt/libleanrt.a").toString,
    ((resourcePins.find? (fun (p, _) => p == (webrtDir / "build/leanrt/libleanrt.a").toString)).map (·.2)).getD
      "7e64eb493758454fe14b00fb2681574f24890d3b9c965a8a3995160ca6fb0093"),
  ((webrtDir / "build/libuv/libuv.a").toString, "4f6dded4f1a9e4ad84bd8a8890da3b2b5ab3e24377315da2c5097dda053f3a00"),
  ((webrtDir / "build/init/cflags.txt").toString, "d903c08dabbdd7fcb913bbd16c315ab6b121972ad0564ea950220b8956b81094")
]

def historicalStage3bPins : Array (String × String) := #[
  ((hostDir / "lp2.h").toString, "6033d2db2af52c9db3ef46d9330ef7f3027194b12791836c0fde5e5fd205aa6d"),
  ((hostDir / "lp2_shim.c").toString, "149b64fa32d19fd26eb0b47c68cfb5ab73eb0803198d06d15679888061194e7c"),
  ((hostDir / "renderer_host.c").toString, "af7c2ce6588e9e1e6496149cd5d4fbb99658fa380f971a37b6e2917ae6f0363d"),
  ((wire2PureDir / "entry2-c-layout-preparation-v1/status-table-v2.json").toString, "ab8b308f56c169006472a4d066367f541d7f3fd26ef00f0e808c182a1f215e82"),
  ((ce2Dir / "ComponentEntry2Root.lean").toString, "13b0cce5e6ae27f012c28d6fb7f9412498d925b7b3d1e51d5be3d00eff9c8a1a"),
  ((ce2Dir / "interactive-demo-vectors-v1.json").toString, "b297e75b1c1f586eb27949eb8abd38bc0ee433769732e670451b8657dd941d1f"),
  ((ce2Dir / "entry2-root-receipt-v1.json").toString, "d12a40e03985ee402c29ba1c8dc3e6d9738a9bb867dfc1c70309b11ef06eb22f"),
  ((s2Dir / "stage2-native-receipt-v1.json").toString, "5def7dafdfb21223d675a41bebc42fd6c8f0fe91dd92ecd27de1cad8726c1f6c"),
  ((repoDir / "docs/implementation/128-lp2-abi-v4-and-production-root-disposition.md").toString, "76dd4d26ed46c60ddfadc78bac010ceef57ba75155481e21ce34adffb55ade24"),
  ((repoDir / "docs/implementation/129-lp2-stage1-verification-and-stage2-3-release.md").toString, "73da92943781874ed77df1bf55c813847ed6409c7c05750fba2256b9de4ac9b9"),
  ((repoDir / "docs/implementation/130-lp2-stage2-verification-and-stage3-5-wasm-release.md").toString, "a302ac6a6c8f0e0862f9750b6f0549a52e9d06da57452daa281b0d32e238ba6b"),
  ((repoDir / "docs/implementation/131-supervisor-driver-model-acceptance-with-qualifications.md").toString, "154891bcfa434b4d61b5d853430829f9b27534d5d9086a964699c3c7671e9f47"),
  ((repoDir / "docs/implementation/132-lp2-stage3-verification-natlit-wasm32-fix-and-stage4-live-release.md").toString, "4ef4e197b0fc3944a016437f65a0cc65d4c2d92331111c8bb4a3969df501ebd0"),
  (parentS3Verification.toString, "fbbdd41e5163ef3a50720ca632e6c499a9d02ccf0f2eade0063ceb6b3c13a71f"),
  ((browser2Dir / "host2-prep-receipt-v1.json").toString, "81cffcc6a08b4348b7eb0c37929ebbacbb175d55b984ff46c7df9fbc4f4896b8"),
  ((s3Dir / "stage3-5-wasm-receipt-v1.json").toString, "73d44645573af833120ef1e4b8ffc1c60d03c958f122f2a9901ae5a603a6a27c"),
  ((s3Dir / "STAGE3-5-WASM-REPORT.md").toString, "454a20d6f1eb1763229911fb840fc8526a7a36bd59ceb862645e6f9c2a269a61"),
  ((s3Dir / "verify-stage3.py").toString, "c118c29ceb9efadfc5e6a1abeb4e14aae2dde04fc2370b42cf8191c3eb197e3d")
]

def runtimeExports : Array String := #[
  "lp_open", "lp_reserve", "lp_release",
  "lp_glue_abi", "lp_wire_schema", "lp_ptr_bytes", "lp_in_cap", "lp_public_cap", "lp_held_cap",
  "lp_min_public_cap", "lp_in_buf", "lp_lifecycle", "lp_call_token", "lp_init", "lp_dispose",
  "lp_dispatch", "lp_output_status", "lp_public_len", "lp_held_len", "lp_public_buf", "lp_held_buf"
]

def runtimeMethods : Array String := #["HEAPU8", "wasmMemory", "stackSave", "stackRestore", "stackAlloc"]

/-- Browser host interpretation uses the same C decoder/mirror as native hosts. -/
def webHostExports : Array String := #[
  "lp_web_accept", "lp_web_project", "lp_web_json_ptr", "lp_web_json_len", "lp_web_observe_input", "lp_codec_reset", "lp_codec_code", "lp_codec_term", "lp_codec_handle", "lp_codec_data", "lp_codec_frame", "lp_codec_record", "lp_codec_number", "lp_codec_text", "lp_codec_raw", "lp_codec_decode", "lp_codec_get", "lp_codec_span", "lp_codec_ptr", "lp_codec_len"
]

def wasmRuntimeExports : Array String := runtimeExports ++ webHostExports ++ #["lp_hmr_save", "lp_hmr_restore", "lp_activate_deferred"]

def ldflagsWasm : Array String := #[
  "-O3", "-fwasm-exceptions", "--no-entry", "-sMODULARIZE=1", "-sEXPORT_ES6=1",
  "-sEXPORT_NAME=createLakeportRuntime", "-sENVIRONMENT=web,node", "-sALLOW_MEMORY_GROWTH=1",
  "-sINITIAL_MEMORY=33554432", "-sSTACK_SIZE=1048576", "-sDYNAMIC_EXECUTION=0",
  "-sERROR_ON_UNDEFINED_SYMBOLS=1", "-Wl,--gc-sections", "--emit-symbol-map",
  "-sEXPORTED_RUNTIME_METHODS=" ++ ",".intercalate runtimeMethods.toList
]

def wasmOptBin : System.FilePath := emsdkDir / "upstream/bin/wasm-opt"
def wasmSplitBin : System.FilePath := emsdkDir / "upstream/bin/wasm-split"

/-- Target triple folded into the content-addressed object cache key for web objects. -/
def wasmTargetTriple : String := "wasm32-unknown-emscripten"

/-- `--release` link flags: `-O3` → `-Oz` with `-Wl,--gc-sections`. When `lto = true`, app + shim `.o`
    inputs are LLVM IR bitcode (`-flto`), so `wasm-ld` performs LTO codegen across them automatically;
    omitting `-flto` on the `em++` driver keeps sysroot `libc.a` as native Wasm objects so prebuilt
    non-LTO `libuv.a` rescanning `ntohs.o` does not fail with `attempt to add bitcode file after LTO`. -/
def ldflagsWasmRelease (_lto : Bool) : Array String :=
  (ldflagsWasm.map (fun f => if f == "-O3" then "-Oz" else f)).push "--profiling-funcs"

/-- Post-link `wasm-opt` feature set: Lean C uses wasm EH (`-fwasm-exceptions`); emcc 3.1.44
    output also uses sign-ext and mutable-globals (enabled by default in its emitted modules). -/
def wasmOptFeatureFlags : Array String :=
  #["--enable-exception-handling", "--enable-sign-ext", "--enable-mutable-globals"]

def p21Symbols : Array String := #[
  "l_Float_ofScientific",
  "l_UInt32_instUpwardEnumerable___lam__1",
  "l_UInt32_instHasSize__2___lam__0"
]

def p21Strings : Array String := #["9007199254740992"]

/-! ## File, JSON, Hash, and Byte-Order Helpers -/

def byteLt (a b : String) : Bool :=
  let ba := a.toUTF8
  let bb := b.toUTF8
  let n := min ba.size bb.size
  let rec go (i : Nat) : Bool :=
    if i >= n then ba.size < bb.size
    else
      let x := ba.get! i
      let y := bb.get! i
      if x == y then go (i + 1) else x < y
  go 0

def sortByteOrder (xs : Array String) : Array String :=
  xs.qsort byteLt

def saveJson (p : System.FilePath) (j : Lean.Json) : IO Unit := do
  if let some par := p.parent then
    IO.FS.createDirAll par
  let tmp : System.FilePath := p.toString ++ ".tmp"
  IO.FS.writeFile tmp (j.pretty 2 ++ "\n")
  IO.FS.rename tmp p

def loadJson (p : System.FilePath) : IO Lean.Json := do
  let raw ← IO.FS.readFile p
  match Lean.Json.parse raw with
  | .ok j => pure j
  | .error e => throw <| IO.userError s!"JSON parse error in {p}: {e}"

def copyFileVerified (src dst : System.FilePath) : IO Unit := do
  if let some par := dst.parent then
    IO.FS.createDirAll par
  let bytes ← IO.FS.readBinFile src
  IO.FS.writeBinFile dst bytes
  let h1 ← Ffi.sha256File src.toString
  let h2 ← Ffi.sha256File dst.toString
  if h1 != h2 then
    throw <| IO.userError s!"copy mismatch {dst}"

/-- Load optional retired-Python SHA-256 map from `docs/implementation/140-python-retirement-manifest.json`
    (and `packages/lakeport-cli/retired-python-sha256.json`) so retired `.py` pins verify cleanly! -/
def loadRetiredPythonHashes : IO (Array (String × String)) := do
  let repoPfx := repoDir.toString ++ "/"
  let normKey (k : String) : String :=
    if k.startsWith repoPfx then strDrop k repoPfx.length else k
  let mut acc : Array (String × String) := #[]
  for cand in #[retirementManifestPath, cliDir / "retired-python-sha256.json"] do
    if ← cand.pathExists then
      try
        let j ← loadJson cand
        let extractMap (obj : Lean.Json) : Array (String × String) :=
          match obj with
          | .obj _ =>
            (jsonObjToArray obj).foldl (init := #[]) fun arr (k, v) =>
              match v with
              | .str s => arr.push (normKey k, s)
              | .obj _ =>
                match v.getObjValAs? String "sha256" with
                | .ok s => arr.push (normKey k, s)
                | .error _ => arr
              | _ => arr
          | .arr items =>
            items.foldl (init := #[]) fun arr item =>
              match item.getObjValAs? String "path", item.getObjValAs? String "sha256" with
              | .ok p, .ok s => arr.push (normKey p, s)
              | _, _ => arr
          | _ => #[]
        acc := acc ++ extractMap j
        if let .ok sub := j.getObjVal? "entries" then acc := acc ++ extractMap sub
        if let .ok sub := j.getObjVal? "files" then acc := acc ++ extractMap sub
        if let .ok sub := j.getObjVal? "retired" then acc := acc ++ extractMap sub
        if let .ok sub := j.getObjVal? "retired_files" then acc := acc ++ extractMap sub
      catch _ => pure ()
  pure (acc.qsort (fun a b => byteLt a.1 b.1))

def lookupRetiredHash (retired : Array (String × String)) (fullPath : String) : Option String := Id.run do
  if retired.isEmpty then return none
  let repoPfx := repoDir.toString ++ "/"
  let rel := if fullPath.startsWith repoPfx then strDrop fullPath repoPfx.length else fullPath
  let mut lo : Nat := 0
  let mut hi : Nat := retired.size
  while lo < hi do
    let mid := (lo + hi) / 2
    let (k, v) := retired[mid]!
    if k == rel then return some v
    else if byteLt k rel then lo := mid + 1
    else hi := mid
  for (k, v) in retired do
    if k == fullPath then return some v
  return none

/-- Verify a pin map `[(path, expectedSha256)]`; if `allowRetiredPy` is true and a `.py` file has been
    retired, accept its recorded SHA-256 in the retirement manifest. -/
def checkPins (pins : Array (String × String)) (what : String) (allowRetiredPy : Bool := false) :
    IO (Array (String × String)) := do
  let retired ← if allowRetiredPy then loadRetiredPythonHashes else pure #[]
  let mut got : Array (String × String) := #[]
  let mut bad : Array String := #[]
  for (p, want) in pins do
    let fp := System.FilePath.mk p
    let actualOpt : Option String ←
      if ← fp.pathExists then
        some <$> Ffi.sha256File p
      else if allowRetiredPy && p.endsWith ".py" then
        pure (lookupRetiredHash retired p)
      else
        pure none
    match actualOpt with
    | some h =>
      got := got.push (p, h)
      if h != want then
        bad := bad.push s!"{p}: got {h}, expected {want}"
    | none =>
      bad := bad.push s!"{p}: missing (expected {want})"
  if !bad.isEmpty then
    throw <| IO.userError (s!"{what} pin mismatch:\n" ++ "\n".intercalate bad.toList)
  pure got

/-- Walk a directory recursively in C-locale byte order, returning `(relPath, sha256 | "symlink:<target>")`. -/
partial def walkTree (root : System.FilePath) (excludeDirs : Array String := #[]) :
    IO (Array (String × String)) := do
  let rootStr := root.toString
  let rec visit (dir : System.FilePath) (acc : Array (String × String)) : IO (Array (String × String)) := do
    if !(← dir.pathExists) then return acc
    let entries ← dir.readDir
    let mut cur := acc
    for e in entries do
      let name := e.fileName
      let p := e.path
      let pStr := p.toString
      let sym ← Ffi.isSymlink pStr
      if sym then
        let target ← Ffi.readLink pStr
        let rel := if pStr.startsWith (rootStr ++ "/") then strDrop pStr (rootStr.length + 1) else name
        cur := cur.push (rel, "symlink:" ++ target)
      else if ← p.isDir then
        if !excludeDirs.contains name then
          cur ← visit p cur
      else
        let h ← Ffi.sha256File pStr
        let rel := if pStr.startsWith (rootStr ++ "/") then strDrop pStr (rootStr.length + 1) else name
        cur := cur.push (rel, h)
    return cur
  let raw ← visit root #[]
  return raw.qsort fun a b => byteLt a.1 b.1

/-! ## Toolchain Environment, Dual `flock`, and Subprocess Runners -/

def cflagsWasm : IO (Array String) := do
  let raw ← IO.FS.readFile (webrtDir / "build/init/cflags.txt")
  let replaced := (strTrim raw).replace "/dev/shm/lakeport-web-runtime" webrtDir.toString
  pure <| (replaced.splitOn " ").filter (fun s => !s.isEmpty) |>.toArray

/-- `--release` object flags: the pinned runtime cflags with `-O3` → `-Oz`, plus `-flto` when `lto`
    (`-ffunction-sections -fdata-sections` are already part of the pinned cflags). -/
def cflagsWasmRelease (lto : Bool) : IO (Array String) := do
  let fl := (← cflagsWasm).map (fun f => if f == "-O3" then "-Oz" else f)
  let fl := if fl.contains "-ffunction-sections" then fl else fl.push "-ffunction-sections"
  let fl := if fl.contains "-fdata-sections" then fl else fl.push "-fdata-sections"
  pure (if lto then fl.push "-flto" else fl)

def strictShimFlags : IO (Array String) := do
  let fl ← cflagsWasm
  pure <| (fl.filter (· != "-w")) ++ #["-std=c11", "-Wall", "-Wextra", "-Werror"]

def ensureDirs : IO (System.FilePath × System.FilePath × System.FilePath × System.FilePath) := do
  let task ← getTaskDir
  let tmp := task / "tmp"
  let emCache := task / "em-cache"
  for (label, path) in #[("compiler temporary directory", tmp), ("compiler cache", emCache),
                          ("compiler lock directory", cacheHome / "lakeport/locks")] do
    assertNotDevShm label path
  IO.FS.createDirAll task
  IO.FS.createDirAll tmp
  IO.FS.createDirAll (cacheHome / "lakeport/locks")
  pure (task, tmp, emCache, oleanBaseSource)

def ensureInputs : IO System.FilePath := do
  let (_, _, emCache, oleanBase) ← ensureDirs
  if !(← oleanBase.pathExists) then
    throw <| IO.userError s!"Runtime module directory does not exist: {oleanBase}"
  for (name, src, dst) in #[("em-cache", emCacheSource, emCache)] do
    if !(← dst.pathExists) then
      let before ← walkTree src
      let out ← IO.Process.output { cmd := "cp", args := #["-a", src.toString, dst.toString] }
      if out.exitCode != 0 then
        throw <| IO.userError s!"copy {name} failed: {out.stderr}"
      let afterDst ← walkTree dst
      let afterSrc ← walkTree src
      if afterDst != before || afterSrc != before then
        throw <| IO.userError s!"{name} copy differs from its source"
  pure oleanBase

def buildEnv (extra : Array (String × Option String) := #[]) : IO (Array (String × Option String)) := do
  let (_, tmp, emCache, _) ← ensureDirs
  let curPath := (← IO.getEnv "PATH").getD "/usr/local/bin:/usr/bin:/bin"
  let newPath := s!"{emsdkDir / "upstream/emscripten"}:{emsdkDir / "upstream/bin"}:{curPath}"
  let tmpStr := tmp.toString
  let base : Array (String × Option String) := #[
    ("TMPDIR", some tmpStr),
    ("TEMP", some tmpStr),
    ("TMP", some tmpStr),
    ("EM_TMPDIR", some tmpStr),
    ("EM_CACHE", some emCache.toString),
    ("EM_CONFIG", some (emsdkDir / ".emscripten").toString),
    ("EMSDK", some emsdkDir.toString),
    ("JOBS", some "1"),
    ("EMCC_CORES", some "1"),
    ("MAKEFLAGS", some "-j1"),
    ("CMAKE_BUILD_PARALLEL_LEVEL", some "1"),
    ("LC_ALL", some "C"),
    ("PATH", some newPath),
    ("LD_PRELOAD", none),
    ("LD_AUDIT", none),
    ("LEAN_SYSROOT", none)
  ]
  pure (base ++ extra)

def defaultCompileLockWaitSec : Nat := 900
def defaultCompileLockReportWaitSec : Nat := 10
def lockTimeoutPrefix : String := "blocked: compile lock timeout"

def isLockTimeoutMessage (msg : String) : Bool :=
  (msg.splitOn lockTimeoutPrefix).length > 1

def isToolLockTimeout (exitCode : UInt32) (stderr : String) : Bool :=
  exitCode == 75 && isLockTimeoutMessage stderr

def isLockTimeoutError (e : IO.Error) : Bool :=
  isLockTimeoutMessage e.toString

def mkLockTimeoutError (detail : String) : IO.Error :=
  IO.userError s!"{lockTimeoutPrefix} ({detail})"

def resolveCompileLockWaitSec (override? : Option Nat := none) : IO Nat := do
  match override? with
  | some n => return n
  | none =>
    match (← IO.getEnv "LAKEPORT_COMPILE_LOCK_WAIT_SEC").map strTrim with
    | some raw =>
      if raw.isEmpty then return defaultCompileLockWaitSec
      match raw.toNat? with
      | some n => return n
      | none => return defaultCompileLockWaitSec
    | none => return defaultCompileLockWaitSec

def resolveCompileLockReportSec : IO Nat := do
  match (← IO.getEnv "LAKEPORT_COMPILE_LOCK_REPORT_WAIT_SEC").map strTrim with
  | some raw =>
    if raw.isEmpty then return defaultCompileLockReportWaitSec
    match raw.toNat? with
    | some n => return n
    | none => return defaultCompileLockReportWaitSec
  | none => return defaultCompileLockReportWaitSec

def preferLockdirBackend : IO Bool := do
  if System.Platform.isWindows then return true
  match ((← IO.getEnv "LAKEPORT_COMPILE_LOCK_BACKEND").map (fun s => (strTrim s).toLower)) with
  | some "lockdir" => return true
  | _ => return false

private initialize globalLockCancelRef : IO.Ref Bool ← IO.mkRef false
private initialize lockTokenCounter : IO.Ref Nat ← IO.mkRef 0

def defaultCancelGraceMs : Nat := 2000

def requestCompileLockCancel : IO Unit := do
  globalLockCancelRef.set true
  Ffi.compileCancelRequest

def clearCompileLockCancel : IO Unit := do
  globalLockCancelRef.set false
  Ffi.compileCancelClear

def isCompileCancelled (cancelRef? : Option (IO.Ref Bool) := none) (cancelToken : UInt64 := 0) : IO Bool := do
  if ← globalLockCancelRef.get then return true
  if ← Ffi.compileCancelRequested then return true
  if ← Ffi.devStopRequested then return true
  if cancelToken != 0 then
    if ← Ffi.cancelTokenIsCancelled cancelToken then return true
  match cancelRef? with
  | some r => r.get
  | none => return false

/-- Run a command in an owned, cancellable POSIX process group (`setpgid(0, 0)`).
    On cancellation (`requestCompileLockCancel`, `devStopRequested`, or `cancelToken`), sends
    `SIGTERM`, waits up to `graceMs` (default 2000 ms), sends `SIGKILL`, reaps the whole group,
    and throws `"compile cancelled"`. -/
def runCancellableProcess (cmd : String) (args : Array String)
    (cwd : Option System.FilePath := none)
    (env : Array (String × Option String) := #[])
    (inheritEnv : Bool := true)
    (timeoutSec : Nat := 0)
    (graceMs : Nat := defaultCancelGraceMs)
    (cancelToken : UInt64 := 0) : IO IO.Process.Output := do
  if ← isCompileCancelled none cancelToken then
    throw <| IO.userError "compile cancelled"
  if System.Platform.isWindows then
    return ← IO.Process.output { cmd, args, cwd, env, inheritEnv }
  let envKv : Array String := env.map fun (k, v?) =>
    match v? with
    | some v => s!"{k}={v}"
    | none => k
  let timeoutMs : UInt32 :=
    if timeoutSec == 0 then 0
    else UInt32.ofNat (Nat.min (timeoutSec * 1000) 4000000000)
  let parts ← Ffi.runCancellablePgroup cmd args ((cwd.map (·.toString)).getD "")
    envKv (if inheritEnv then 1 else 0) timeoutMs (UInt32.ofNat graceMs) cancelToken
  if parts.size < 5 then
    throw <| IO.userError s!"runCancellableProcess: malformed FFI result (size {parts.size})"
  let exitCode := UInt32.ofNat ((parts[0]!).toNat?.getD 1)
  let stdout := parts[1]!
  let stderr := parts[2]!
  let cancelled := parts[3]! == "1"
  if cancelled then
    throw <| IO.userError "compile cancelled"
  return { exitCode, stdout, stderr }

private def isLockWaitCancelled (cancelRef? : Option (IO.Ref Bool)) : IO Bool :=
  isCompileCancelled cancelRef?

private def nextLockToken : IO String := do
  let pid ← Ffi.getPid
  let ms ← Ffi.nowMs
  let seq ← lockTokenCounter.modifyGet fun n => (n + 1, n + 1)
  pure s!"{pid}-{ms}-{seq}"

/-- Map a canonical `.lock` path (`pure-compile.lock`, `lean-build.lock`) to its matching
    non-flock lockdir (`pure-compile.lockdir`, `lean-build.lockdir`) in the same directory. -/
def lockdirPathFor (lockPath : String) : System.FilePath :=
  if lockPath.endsWith ".lockdir" then
    System.FilePath.mk lockPath
  else if lockPath.endsWith ".lock" then
    System.FilePath.mk (strTake lockPath (lockPath.length - 5) ++ ".lockdir")
  else
    System.FilePath.mk (lockPath ++ ".lockdir")

structure LockdirOwner where
  pid : UInt32
  startTime : String
  token : String
  cmd : String
  pgids : Array UInt32 := #[]
  deriving Repr, Inhabited, BEq

def formatLockdirOwner (o : LockdirOwner) : String :=
  let pgStr := ",".intercalate (o.pgids.map toString).toList
  s!"pid={o.pid}\nstart_time={o.startTime}\ntoken={o.token}\ncmd={o.cmd}\npgids={pgStr}\n"

def parseLockdirOwner (raw : String) : Option LockdirOwner := Id.run do
  let mut pidOpt : Option UInt32 := none
  let mut startOpt : Option String := none
  let mut tokOpt : Option String := none
  let mut cmdStr : String := ""
  let mut pgids : Array UInt32 := #[]
  let mut badPgids := false
  for line in raw.splitOn "\n" do
    let trimmed := strTrim line
    if trimmed.isEmpty then continue
    if trimmed.startsWith "pid=" then
      if let some n := (strDrop trimmed 4).toNat? then
        if n > 0 && n <= UInt32.size - 1 then
          pidOpt := some (UInt32.ofNat n)
    else if trimmed.startsWith "start_time=" then
      let v := strTrim (strDrop trimmed 11)
      if !v.isEmpty then startOpt := some v
    else if trimmed.startsWith "token=" then
      let v := strTrim (strDrop trimmed 6)
      if !v.isEmpty then tokOpt := some v
    else if trimmed.startsWith "cmd=" then
      cmdStr := strTrim (strDrop trimmed 4)
    else if trimmed.startsWith "pgids=" then
      let v := strTrim (strDrop trimmed 6)
      if !v.isEmpty then
        for seg in v.splitOn "," do
          let s := strTrim seg
          if s.isEmpty then continue
          match s.toNat? with
          | some n =>
            if n > 0 && n <= UInt32.size - 1 then
              pgids := pgids.push (UInt32.ofNat n)
            else
              badPgids := true
          | none => badPgids := true
  if badPgids then return none
  match pidOpt, startOpt, tokOpt with
  | some pid, some st, some tok => some { pid, startTime := st, token := tok, cmd := cmdStr, pgids }
  | _, _, _ => none

def readLockdirOwner? (ownerFile : System.FilePath) : IO (Option LockdirOwner) := do
  try
    let raw ← IO.FS.readFile ownerFile
    pure (parseLockdirOwner raw)
  catch _ =>
    pure none

private def formatHolderDesc (pid : UInt32) (cmd : String) : String :=
  if cmd.isEmpty then s!"{pid}" else s!"{pid} {cmd}"

/-- Canonical start-time identity format. A start-time mismatch indicates PID reuse ONLY when
    both the recorded and probed values share the same known canonical kind (`digits`, `secUsec`,
    or `lstart`). Mixed kinds or fallback strings (`mono-`, `ticks-`, `UNKNOWN`) mean unknown. -/
inductive StartTimeKind where
  | digits
  | secUsec
  | lstart
  | unknown
  deriving Repr, BEq, DecidableEq

private def isAsciiAlpha (c : Char) : Bool :=
  (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z')

private def isAsciiDigit (c : Char) : Bool :=
  c >= '0' && c <= '9'

def normalizeStartTimeWs (s : String) : String :=
  let parts := (s.replace "\t" " ").splitOn " " |>.filter (!·.isEmpty)
  " ".intercalate parts

private def isLstartTokenFormat (norm : String) : Bool :=
  match norm.splitOn " " with
  | [dow, mon, day, hms, year] =>
    dow.length == 3 && dow.all isAsciiAlpha &&
    mon.length == 3 && mon.all isAsciiAlpha &&
    (day.length == 1 || day.length == 2) && day.all isAsciiDigit &&
    year.length == 4 && year.all isAsciiDigit &&
    (match hms.splitOn ":" with
     | [hh, mm, ss] =>
       hh.length == 2 && hh.all isAsciiDigit &&
       mm.length == 2 && mm.all isAsciiDigit &&
       ss.length == 2 && ss.all isAsciiDigit
     | _ => false)
  | _ => false

def classifyStartTime (s : String) : StartTimeKind :=
  let norm := normalizeStartTimeWs s
  if norm.isEmpty then
    .unknown
  else if norm.all isAsciiDigit then
    .digits
  else
    match norm.splitOn "." with
    | [a, b] =>
      if !a.isEmpty && !b.isEmpty && a.all isAsciiDigit && b.all isAsciiDigit then
        .secUsec
      else if isLstartTokenFormat norm then
        .lstart
      else
        .unknown
    | _ =>
      if isLstartTokenFormat norm then .lstart else .unknown

/-- Returns `true` ONLY when `recorded` and `probed` share the same known canonical kind and differ. -/
def startTimeIndicatesReuse (recorded probed : String) : Bool :=
  let rNorm := normalizeStartTimeWs recorded
  let pNorm := normalizeStartTimeWs probed
  let kr := classifyStartTime rNorm
  let kp := classifyStartTime pNorm
  kr != .unknown && kr == kp && rNorm != pNorm

/-- Returns `true` ONLY when `owner.pid` is verified dead (ESRCH) or its process start time
    was successfully probed with the same canonical kind and differs from `owner.startTime`,
    **AND** every recorded compiler process group in `owner.pgids` is verified empty
    (`kill(-pgid, 0) == ESRCH`). Never returns `true` on permission errors, failed probes,
    mismatched/unknown start-time formats, live matching owners, or surviving compiler groups. -/
def isLockdirOwnerVerifiedDead (owner : LockdirOwner) : IO Bool := do
  -- First verify every recorded compiler process group is empty (`ESRCH`).
  for pg in owner.pgids do
    let pgSt ← Ffi.pgidStatus pg
    if pgSt != 0 then
      return false
  let st ← Ffi.pidStatus owner.pid
  if st == 0 then
    return true
  if st == 2 then
    return false
  let probe ← Ffi.procStartTime owner.pid
  if probe == "DEAD" then
    let st2 ← Ffi.pidStatus owner.pid
    return st2 == 0
  if probe.startsWith "OK:" then
    let curStart := strDrop probe 3
    return startTimeIndicatesReuse owner.startTime curStart
  return false

/-- Atomically remove `lockdir` ONLY IF its `owner` file currently carries `expectedToken`.
    Uses atomic `owner -> .owner.claim.<id>` claim + token verification + rename-to-tombstone
    so a stale reclaimer or late releaser can never remove a lockdir acquired by a newer owner. -/
def removeLockdirIfTokenMatches (lockdir : System.FilePath) (expectedToken : String)
    (isRelease : Bool := false) : IO Bool := do
  let ownerPath := lockdir / "owner"
  let mut observed? ← readLockdirOwner? ownerPath
  if isRelease && observed?.isNone then
    -- A concurrent reclaimer may have briefly claimed `owner` to inspect and restore it.
    for _ in [0:20] do
      if !(← lockdir.pathExists) then return false
      IO.sleep 10
      observed? ← readLockdirOwner? ownerPath
      if observed?.isSome then break
  match observed? with
  | none => return false
  | some o =>
    if o.token != expectedToken then return false
  let claimId ← nextLockToken
  let claimPath := lockdir / s!".owner.claim.{claimId}"
  let claimed ← try
      IO.FS.rename ownerPath claimPath
      pure true
    catch _ =>
      pure false
  if !claimed then return false
  let claimedOwner? ← readLockdirOwner? claimPath
  match claimedOwner? with
  | some co =>
    if co.token != expectedToken then
      -- Another owner replaced `lockdir` in the window before rename; restore immediately.
      try IO.FS.rename claimPath ownerPath catch _ => pure ()
      return false
  | none =>
    try IO.FS.rename claimPath ownerPath catch _ => pure ()
    return false
  let tomb : System.FilePath := System.FilePath.mk s!"{lockdir}.tombstone.{claimId}"
  let moved ← try
      IO.FS.rename lockdir tomb
      pure true
    catch _ =>
      pure false
  if moved then
    try IO.FS.removeDirAll tomb catch _ => pure ()
  return moved

/-- Atomically create `lockdir` and publish its `owner` file (`pid`, `start_time`, `token`, `cmd`, `pgids`). -/
def tryAcquireLockdirWithOwner (lockdir : System.FilePath) : IO (Option LockdirOwner) := do
  let created ← try
      IO.FS.createDir lockdir
      pure true
    catch _ =>
      pure false
  if !created then return none
  let token ← nextLockToken
  try
    let pid ← Ffi.getPid
    let stProbe ← Ffi.procStartTime pid
    let nowMono ← Ffi.nowMs
    let startTime :=
      if stProbe.startsWith "OK:" then strDrop stProbe 3
      else s!"mono-{nowMono}"
    let cmd ← Ffi.procCmdline pid
    let owner : LockdirOwner := { pid, startTime, token, cmd := strTake cmd 200, pgids := #[] }
    let tmpPath := lockdir / s!".owner.tmp.{token}"
    IO.FS.writeFile tmpPath (formatLockdirOwner owner)
    IO.FS.rename tmpPath (lockdir / "owner")
    return some owner
  catch e =>
    try IO.FS.removeDirAll lockdir catch _ => pure ()
    throw e

def tryAcquireLockdirOnce (lockdir : System.FilePath) : IO (Option String) := do
  return (← tryAcquireLockdirWithOwner lockdir).map (·.token)

private def emitLockWaitSummaryIfLong (waitedMs : UInt64) (holderInfo : String) : IO Unit := do
  let reportSec ← resolveCompileLockReportSec
  if waitedMs > UInt64.ofNat (reportSec * 1000) then
    if !(← Progress.isJsonMode) then
      let secs := waitedMs.toNat / 1000
      if holderInfo.isEmpty then
        IO.eprintln s!"waited {secs}s for compile locks"
      else
        IO.eprintln s!"waited {secs}s for compile locks (holder: {holderInfo})"

/-- Acquire two ordered lockdirs (`pure-compile.lockdir`, `lean-build.lockdir`) under one shared
    monotonic deadline, with race-safe stale-owner reclaim, cancellation cleanup, and progress heartbeats. -/
def withCompileLockdirsUsing {α : Type} (lockPaths : Array String)
    (act : IO α) (waitTimeoutSec? : Option Nat := none)
    (cancelRef? : Option (IO.Ref Bool) := none)
    (afterAcquireHook? : Option (IO Unit) := none) : IO α := do
  if lockPaths.size != 2 then
    throw <| IO.userError s!"withCompileLockdirsUsing requires exactly 2 lock paths, got {lockPaths.size}"
  if ← isLockWaitCancelled cancelRef? then
    throw <| IO.userError "compile lock wait cancelled"
  for lp in lockPaths do
    if (strTrim lp).isEmpty then
      throw <| IO.userError "compiler lock path must be nonempty"
    assertNotDevShm "compiler lock" (System.FilePath.mk lp)
  let ld0 := lockdirPathFor lockPaths[0]!
  let ld1 := lockdirPathFor lockPaths[1]!
  for ld in #[ld0, ld1] do
    if let some par := ld.parent then
      IO.FS.createDirAll par
    assertNotDevShm "compiler lockdir" ld
  let waitSec ← resolveCompileLockWaitSec waitTimeoutSec?
  let startMs ← Ffi.nowMs
  let deadlineMs := startMs + UInt64.ofNat (waitSec * 1000)
  let holderRef ← IO.mkRef ""
  let acquireOne (ld : System.FilePath) (onCancelOrFail : IO Unit) : IO LockdirOwner := do
    -- Fast uncontended try (plus one stale-reclaim try if verified dead)
    if let some own ← tryAcquireLockdirWithOwner ld then
      return own
    if let some owner ← readLockdirOwner? (ld / "owner") then
      holderRef.set (formatHolderDesc owner.pid owner.cmd)
      if ← isLockdirOwnerVerifiedDead owner then
        let _ ← removeLockdirIfTokenMatches ld owner.token false
        if let some own ← tryAcquireLockdirWithOwner ld then
          return own
    if waitSec == 0 then
      onCancelOrFail
      let h ← holderRef.get
      let hNote := if h.isEmpty then "" else s!"; holder: {h}"
      throw <| mkLockTimeoutError s!"lockdir {ld}{hNote}"
    let phase ← Progress.currentPhaseOr "compile"
    let initHolder ← holderRef.get
    let waitRes ← Progress.withSubprocessHeartbeat phase "flock" initHolder
      (fun r => match r with
        | .ok _ => 0
        | .error e => if isLockTimeoutError e then 75 else 1) do
      let mut sleepMs : Nat := 200
      let mut res : Option (Except IO.Error LockdirOwner) := none
      while res.isNone do
        if ← isLockWaitCancelled cancelRef? then
          res := some (.error (IO.userError "compile lock wait cancelled"))
          break
        if let some own ← tryAcquireLockdirWithOwner ld then
          res := some (.ok own)
          break
        if let some owner ← readLockdirOwner? (ld / "owner") then
          holderRef.set (formatHolderDesc owner.pid owner.cmd)
          if ← isLockdirOwnerVerifiedDead owner then
            let _ ← removeLockdirIfTokenMatches ld owner.token false
            if let some own ← tryAcquireLockdirWithOwner ld then
              res := some (.ok own)
              break
        let now ← Ffi.nowMs
        if now >= deadlineMs then
          let h ← holderRef.get
          let hNote := if h.isEmpty then "" else s!"; holder: {h}"
          res := some (.error (mkLockTimeoutError s!"lockdir {ld}{hNote}"))
          break
        let remMs := (deadlineMs - now).toNat
        let stepMs := Nat.min sleepMs remMs
        let mut slept : Nat := 0
        while slept < stepMs do
          if ← isLockWaitCancelled cancelRef? then
            res := some (.error (IO.userError "compile lock wait cancelled"))
            break
          let chunk := Nat.min 100 (stepMs - slept)
          IO.sleep (UInt32.ofNat chunk)
          slept := slept + chunk
        sleepMs := Nat.min 1000 (sleepMs + 100)
      pure (res.getD (.error (mkLockTimeoutError s!"lockdir {ld}")))
    match waitRes with
    | .ok own => return own
    | .error e =>
      onCancelOrFail
      throw e

  let own0 ← acquireOne ld0 (pure ())
  let own1 ← acquireOne ld1 (do let _ ← removeLockdirIfTokenMatches ld0 own0.token true)
  let waitedMs := (← Ffi.nowMs) - startMs
  emitLockWaitSummaryIfLong waitedMs (← holderRef.get)
  let releaseBoth : IO Unit := do
    let _ ← try removeLockdirIfTokenMatches ld1 own1.token true catch _ => pure false
    let _ ← try removeLockdirIfTokenMatches ld0 own0.token true catch _ => pure false
  if let some hook := afterAcquireHook? then
    try
      hook
    catch e =>
      releaseBoth
      throw e
  if ← isLockWaitCancelled cancelRef? then
    releaseBoth
    throw <| IO.userError "compile lock wait cancelled"
  let regHandle ← try
      Ffi.lockdirHoldRegister ld0.toString ld1.toString own0.pid own0.startTime own0.token own1.token own0.cmd
    catch e =>
      releaseBoth
      throw <| IO.userError s!"compile lockdir registration failed: {e}"
  let releaseAll : IO Unit := do
    let retained ← if regHandle != 0 then Ffi.lockdirHoldIsRetained regHandle else pure false
    if retained then
      IO.eprintln s!"lakeport: retaining compile lockdirs ({ld0}, {ld1}) after undrained compiler process group; other builds stay blocked until this lakeport process exits. To recover: check for leftover compiler processes (e.g. emcc, clang, wasm-ld, lean), let them finish or stop them, then restart this command. Restarting alone does not prove the leftover writers have finished."
    else
      if regHandle != 0 then
        try Ffi.lockdirHoldUnregister regHandle catch _ => pure ()
      releaseBoth
  try
    let r ← act
    releaseAll
    pure r
  catch e =>
    releaseAll
    throw e

/-- POSIX `/bin/sh` wrapper enforcing a single acquisition deadline across both locks,
    reporting waits > 10s with holder info when readable, exiting 75 with
    `blocked: compile lock timeout` on timeout, and falling back to race-safe lockdirs
    with verified stale-owner reclaim when `flock` is unavailable. -/
def lockedArgvWrapperSh : String := String.intercalate "\n" [
  "L0=\"$1\"; L1=\"$2\"; WAIT_DEF=\"$3\"; EXEC_T=\"$4\"; shift 4",
  "WAIT_S=\"${LAKEPORT_COMPILE_LOCK_WAIT_SEC:-$WAIT_DEF}\"",
  "REPORT_S=\"${LAKEPORT_COMPILE_LOCK_REPORT_WAIT_SEC:-10}\"",
  "lp_uname_s() {",
  "  if [ -n \"${LAKEPORT_TEST_UNAME_S:-}\" ]; then printf '%s\\n' \"$LAKEPORT_TEST_UNAME_S\"; else uname -s 2>/dev/null || true; fi",
  "}",
  "lp_is_msys() {",
  "  case \"$(lp_uname_s)\" in MINGW*|MSYS*|CYGWIN*) return 0 ;; *) return 1 ;; esac",
  "}",
  "LP_PY_INIT=0; LP_PY_BIN=\"\"; LP_PY_ARG=\"\"",
  "lp_init_python() {",
  "  if [ \"${LP_PY_INIT:-0}\" -eq 1 ]; then [ -n \"${LP_PY_BIN:-}\" ]; return $?; fi",
  "  LP_PY_INIT=1; LP_PY_BIN=\"\"; LP_PY_ARG=\"\"",
  "  for _py_name in python3 python py; do",
  "    _py_cand=\"$(command -v \"$_py_name\" 2>/dev/null || true)\"",
  "    if [ -n \"$_py_cand\" ]; then",
  "      case \"$_py_cand\" in *WindowsApps*|*windowsapps*|*WINDOWSAPPS*) _py_cand=\"\" ;; esac",
  "    fi",
  "    if [ -n \"$_py_cand\" ]; then",
  "      if [ \"$_py_name\" = \"py\" ]; then",
  "        if \"$_py_cand\" -3 -c 'import sys' >/dev/null 2>&1; then LP_PY_BIN=\"$_py_cand\"; LP_PY_ARG=\"-3\"; return 0; fi",
  "      else",
  "        if \"$_py_cand\" -c 'import sys' >/dev/null 2>&1; then LP_PY_BIN=\"$_py_cand\"; LP_PY_ARG=\"\"; return 0; fi",
  "      fi",
  "    fi",
  "    _py_old_ifs=\"$IFS\"; IFS=:",
  "    for _py_dir in $PATH; do",
  "      IFS=\"$_py_old_ifs\"",
  "      [ -n \"$_py_dir\" ] || _py_dir=\".\"",
  "      case \"$_py_dir\" in *WindowsApps*|*windowsapps*|*WINDOWSAPPS*) continue ;; esac",
  "      for _py_ext in \"\" \".exe\"; do",
  "        _py_cand=\"${_py_dir%/}/${_py_name}${_py_ext}\"",
  "        [ -f \"$_py_cand\" ] && [ -x \"$_py_cand\" ] || continue",
  "        if [ \"$_py_name\" = \"py\" ]; then",
  "          if \"$_py_cand\" -3 -c 'import sys' >/dev/null 2>&1; then LP_PY_BIN=\"$_py_cand\"; LP_PY_ARG=\"-3\"; return 0; fi",
  "        else",
  "          if \"$_py_cand\" -c 'import sys' >/dev/null 2>&1; then LP_PY_BIN=\"$_py_cand\"; LP_PY_ARG=\"\"; return 0; fi",
  "        fi",
  "      done",
  "    done",
  "    IFS=\"$_py_old_ifs\"",
  "  done",
  "  return 1",
  "}",
  "lp_run_py() {",
  "  lp_init_python || return 127",
  "  if [ -n \"${LP_PY_ARG:-}\" ]; then \"$LP_PY_BIN\" \"$LP_PY_ARG\" \"$@\"; else \"$LP_PY_BIN\" \"$@\"; fi",
  "}",
  "lp_find_powershell() {",
  "  for _ps_cand in pwsh powershell.exe powershell; do",
  "    _ps_found=\"$(command -v \"$_ps_cand\" 2>/dev/null || true)\"",
  "    if [ -n \"$_ps_found\" ]; then printf '%s\\n' \"$_ps_found\"; return 0; fi",
  "  done",
  "  return 1",
  "}",
  "lp_msys_win32_probe() {",
  "  _mw_pid=\"$1\"",
  "  case \"$_mw_pid\" in ''|*[!0-9]*) printf 'UNKNOWN\\n'; return 0 ;; esac",
  "  [ \"$_mw_pid\" -gt 0 ] || { printf 'UNKNOWN\\n'; return 0; }",
  "  if lp_init_python; then",
  "    if _mw_raw=\"$(lp_run_py - \"$_mw_pid\" <<'PYW32' 2>/dev/null",
  "import ctypes, json, os, sys",
  "pid = int(sys.argv[1])",
  "if os.name == 'nt':",
  "    class FILETIME(ctypes.Structure):",
  "        _fields_ = [('dwLowDateTime', ctypes.c_uint32), ('dwHighDateTime', ctypes.c_uint32)]",
  "    k32 = ctypes.WinDLL('kernel32', use_last_error=True)",
  "    k32.OpenProcess.argtypes = [ctypes.c_uint32, ctypes.c_int, ctypes.c_uint32]",
  "    k32.OpenProcess.restype = ctypes.c_void_p",
  "    k32.GetExitCodeProcess.argtypes = [ctypes.c_void_p, ctypes.POINTER(ctypes.c_uint32)]",
  "    k32.GetExitCodeProcess.restype = ctypes.c_int",
  "    k32.GetProcessTimes.argtypes = [ctypes.c_void_p, ctypes.POINTER(FILETIME), ctypes.POINTER(FILETIME), ctypes.POINTER(FILETIME), ctypes.POINTER(FILETIME)]",
  "    k32.GetProcessTimes.restype = ctypes.c_int",
  "    k32.CloseHandle.argtypes = [ctypes.c_void_p]",
  "    k32.CloseHandle.restype = ctypes.c_int",
  "    h = k32.OpenProcess(0x1000, 0, pid)",
  "    if not h: print('DEAD' if ctypes.get_last_error() == 87 else 'UNKNOWN'); sys.exit(0)",
  "    try:",
  "        code = ctypes.c_uint32(0)",
  "        if not k32.GetExitCodeProcess(h, ctypes.byref(code)): print('UNKNOWN'); sys.exit(0)",
  "        if code.value != 259: print('DEAD'); sys.exit(0)",
  "        ct, et, kt, ut = FILETIME(), FILETIME(), FILETIME(), FILETIME()",
  "        if k32.GetProcessTimes(h, ctypes.byref(ct), ctypes.byref(et), ctypes.byref(kt), ctypes.byref(ut)):",
  "            ticks = (ct.dwHighDateTime << 32) | ct.dwLowDateTime",
  "            if ticks > 0: print(f'ALIVE:{ticks}'); sys.exit(0)",
  "        print('ALIVE:UNKNOWN'); sys.exit(0)",
  "    finally:",
  "        k32.CloseHandle(h)",
  "test_map = os.environ.get('LAKEPORT_TEST_WIN32_PROBE_JSON', '')",
  "if test_map:",
  "    data = json.loads(test_map)",
  "    print(data.get(str(pid), data.get('*', 'UNKNOWN'))); sys.exit(0)",
  "sys.exit(2)",
  "PYW32",
  ")\"; then",
  "      _mw_out=\"$(printf '%s\\n' \"$_mw_raw\" | tr -d '\\r' | head -n 1)\"",
  "      case \"$_mw_out\" in DEAD|ALIVE:*|UNKNOWN) printf '%s\\n' \"$_mw_out\"; return 0 ;; esac",
  "    fi",
  "  fi",
  "  _mw_ps=\"$(lp_find_powershell || true)\"",
  "  if [ -n \"$_mw_ps\" ]; then",
  "    if _mw_ps_raw=\"$(\"$_mw_ps\" -NoProfile -NonInteractive -Command \"try { \\$p = Get-Process -Id $_mw_pid -ErrorAction Stop; try { Write-Output ('ALIVE:' + \\$p.StartTime.ToFileTimeUtc()) } catch { Write-Output 'ALIVE:UNKNOWN' } } catch [System.ArgumentException] { Write-Output 'DEAD' } catch { Write-Output 'UNKNOWN' }\" 2>/dev/null)\"; then",
  "      _mw_ps_out=\"$(printf '%s\\n' \"$_mw_ps_raw\" | tr -d '\\r' | head -n 1)\"",
  "      case \"$_mw_ps_out\" in DEAD|ALIVE:*|UNKNOWN) printf '%s\\n' \"$_mw_ps_out\"; return 0 ;; esac",
  "    fi",
  "  fi",
  "  printf 'UNKNOWN\\n'",
  "}",
  "lp_self_pid() {",
  "  if lp_is_msys; then",
  "    _sp_file=\"${LAKEPORT_TEST_WINPID_FILE:-/proc/$$/winpid}\"",
  "    if [ -r \"$_sp_file\" ]; then",
  "      _sp_val=\"$(tr -d '\\r\\n \\t' < \"$_sp_file\" 2>/dev/null || true)\"",
  "      case \"$_sp_val\" in",
  "        ''|*[!0-9]*) ;;",
  "        *) if [ \"$_sp_val\" -gt 0 ] 2>/dev/null; then printf '%s\\n' \"$_sp_val\"; return 0; fi ;;",
  "      esac",
  "    fi",
  "    return 1",
  "  fi",
  "  printf '%s\\n' \"$$\"",
  "}",
  "lp_init_python || true",
  "lp_now_ms() {",
  "  _nm_out=\"\"",
  "  if lp_init_python; then",
  "    _nm_out=\"$(lp_run_py -c 'import time; print(int(time.monotonic() * 1000))' 2>/dev/null | tr -d '\\r' | head -n 1 || true)\"",
  "  fi",
  "  case \"$_nm_out\" in ''|*[!0-9]*) printf '%s000\\n' \"$(date +%s)\" ;; *) printf '%s\\n' \"$_nm_out\" ;; esac",
  "}",
  "lp_flock_holder_info() {",
  "  if [ -r /proc/locks ] && lp_init_python; then",
  "    lp_run_py - \"$1\" \"$2\" <<'PYH' 2>/dev/null || true",
  "import os, sys",
  "targets = set()",
  "for p in sys.argv[1:]:",
  "    try:",
  "        st = os.stat(p)",
  "        targets.add(f\"{os.major(st.st_dev):02x}:{os.minor(st.st_dev):02x}:{st.st_ino}\")",
  "    except OSError:",
  "        pass",
  "if not targets: sys.exit(0)",
  "try:",
  "    with open('/proc/locks', 'r', encoding='utf-8', errors='replace') as f:",
  "        for line in f:",
  "            if 'FLOCK' not in line: continue",
  "            parts = line.split()",
  "            if len(parts) < 6 or parts[5] not in targets: continue",
  "            pid = parts[4]",
  "            cmd = ''",
  "            try:",
  "                raw = open(f'/proc/{pid}/cmdline', 'rb').read().rstrip(b'\\x00')",
  "                cmd = raw.replace(b'\\x00', b' ').decode('utf-8', 'replace').strip()[:200]",
  "            except OSError: pass",
  "            print(f'{pid} {cmd}'.strip())",
  "            sys.exit(0)",
  "except OSError: pass",
  "PYH",
  "  fi",
  "}",
  "START_MS=\"$(lp_now_ms)\"",
  "DEADLINE_MS=$((START_MS + WAIT_S * 1000))",
  "HOLDER=\"\"",
  "USE_FLOCK=0",
  "if ! lp_is_msys && [ \"${LAKEPORT_COMPILE_LOCK_BACKEND:-}\" != \"lockdir\" ] && [ -x /usr/bin/flock ]; then USE_FLOCK=1; fi",
  "if [ \"$USE_FLOCK\" -eq 1 ]; then",
  "  mkdir -p \"$(dirname \"$L0\")\" \"$(dirname \"$L1\")\"",
  "  exec 9>\"$L0\" || exit 1",
  "  rc=0",
  "  if ! /usr/bin/flock -n -E 75 9 2>/dev/null; then",
  "    HOLDER=\"$(lp_flock_holder_info \"$L0\" \"$L1\")\"",
  "    if [ \"$WAIT_S\" -le 0 ]; then rc=75; else /usr/bin/flock -w \"$WAIT_S\" -E 75 9 || rc=$?; fi",
  "  fi",
  "  if [ \"$rc\" -ne 0 ]; then",
  "    exec 9>&-",
  "    if [ \"$rc\" -eq 75 ]; then",
  "      WAITED_S=$(( ($(lp_now_ms) - START_MS) / 1000 ))",
  "      echo \"blocked: compile lock timeout after ${WAITED_S}s ($L0${HOLDER:+; holder: $HOLDER})\" >&2",
  "    fi",
  "    exit \"$rc\"",
  "  fi",
  "  exec 8>\"$L1\" || { exec 9>&-; exit 1; }",
  "  rc=0",
  "  if ! /usr/bin/flock -n -E 75 8 2>/dev/null; then",
  "    if [ -z \"$HOLDER\" ]; then HOLDER=\"$(lp_flock_holder_info \"$L1\" \"$L0\")\"; fi",
  "    NOW_MS=\"$(lp_now_ms)\"; REM_MS=$((DEADLINE_MS - NOW_MS))",
  "    if [ \"$REM_MS\" -le 0 ]; then",
  "      rc=75",
  "    else",
  "      REM_ARG=\"$(lp_run_py -c \"print(f'{max(0.001, $REM_MS / 1000.0):.3f}')\" 2>/dev/null | tr -d '\\r' | head -n 1 || true)\"",
  "      [ -n \"$REM_ARG\" ] || REM_ARG=\"$(( (REM_MS + 999) / 1000 ))\"",
  "      /usr/bin/flock -w \"$REM_ARG\" -E 75 8 || rc=$?",
  "    fi",
  "  fi",
  "  if [ \"$rc\" -ne 0 ]; then",
  "    exec 8>&-; exec 9>&-",
  "    if [ \"$rc\" -eq 75 ]; then",
  "      WAITED_S=$(( ($(lp_now_ms) - START_MS) / 1000 ))",
  "      echo \"blocked: compile lock timeout after ${WAITED_S}s ($L1${HOLDER:+; holder: $HOLDER})\" >&2",
  "    fi",
  "    exit \"$rc\"",
  "  fi",
  "  WAITED_MS=$(( $(lp_now_ms) - START_MS ))",
  "  if [ \"$WAITED_MS\" -gt $((REPORT_S * 1000)) ]; then",
  "    WAITED_S=$((WAITED_MS / 1000))",
  "    if [ -n \"$HOLDER\" ]; then echo \"waited ${WAITED_S}s for compile locks (holder: $HOLDER)\" >&2; else echo \"waited ${WAITED_S}s for compile locks\" >&2; fi",
  "  fi",
  "  exec /usr/bin/timeout --kill-after=5 \"$EXEC_T\" \"$@\"",
  "else",
  "  case \"$L0\" in *.lock) LD0=\"${L0%.lock}.lockdir\" ;; *) LD0=\"${L0}.lockdir\" ;; esac",
  "  case \"$L1\" in *.lock) LD1=\"${L1%.lock}.lockdir\" ;; *) LD1=\"${L1}.lockdir\" ;; esac",
  "  mkdir -p \"$(dirname \"$LD0\")\" \"$(dirname \"$LD1\")\"",
  "  lp_proc_start_time() {",
  "    _p_pid=\"$1\"",
  "    if lp_is_msys; then",
  "      _p_mp=\"$(lp_msys_win32_probe \"$_p_pid\")\"",
  "      case \"$_p_mp\" in",
  "        DEAD) printf 'DEAD\\n' ;;",
  "        ALIVE:*)",
  "          _p_mv=\"${_p_mp#ALIVE:}\"",
  "          case \"$_p_mv\" in ''|0|*[!0-9]*) printf 'UNKNOWN\\n' ;; *) printf 'OK:%s\\n' \"$_p_mv\" ;; esac ;;",
  "        *) printf 'UNKNOWN\\n' ;;",
  "      esac",
  "      return 0",
  "    fi",
  "    if [ -r \"/proc/$_p_pid/stat\" ]; then",
  "      awk -F') ' '{split($2, a, \" \"); print \"OK:\" a[20]}' \"/proc/$_p_pid/stat\" 2>/dev/null || printf 'UNKNOWN\\n'",
  "    elif [ -d /proc ]; then",
  "      if [ ! -e \"/proc/$_p_pid\" ]; then printf 'DEAD\\n'; else printf 'UNKNOWN\\n'; fi",
  "    else",
  "      _p_ls=\"$(TZ=UTC LC_ALL=C ps -o lstart= -p \"$_p_pid\" 2>/dev/null | tr -s ' ' | sed 's/^ //; s/ $//' || true)\"",
  "      if [ -n \"$_p_ls\" ]; then printf 'OK:%s\\n' \"$_p_ls\"; else printf 'UNKNOWN\\n'; fi",
  "    fi",
  "  }",
  "  lp_norm_ws() { printf '%s' \"$1\" | tr '\\t' ' ' | tr -s ' ' | sed 's/^ //; s/ $//'; }",
  "  lp_start_time_kind() {",
  "    _k_s=\"$(lp_norm_ws \"$1\")\"",
  "    case \"$_k_s\" in",
  "      '') printf 'unknown\\n'; return 0 ;;",
  "      *[!0-9]*) ;;",
  "      *) printf 'digits\\n'; return 0 ;;",
  "    esac",
  "    case \"$_k_s\" in",
  "      *.*.*) ;;",
  "      *.*)",
  "        _k_a=\"${_k_s%%.*}\"; _k_b=\"${_k_s#*.}\"",
  "        case \"$_k_a\" in ''|*[!0-9]*) ;; *) case \"$_k_b\" in ''|*[!0-9]*) ;; *) printf 'sec_usec\\n'; return 0 ;; esac ;; esac ;;",
  "    esac",
  "    if printf '%s\\n' \"$_k_s\" | grep -Eq '^[A-Za-z]{3} [A-Za-z]{3} [0-9]{1,2} [0-9]{2}:[0-9]{2}:[0-9]{2} [0-9]{4}$'; then",
  "      printf 'lstart\\n'",
  "    else",
  "      printf 'unknown\\n'",
  "    fi",
  "  }",
  "  lp_start_time_indicates_reuse() {",
  "    _cmp_r=\"$(lp_norm_ws \"$1\")\"; _cmp_p=\"$(lp_norm_ws \"$2\")\"",
  "    _cmp_kr=\"$(lp_start_time_kind \"$_cmp_r\")\"; _cmp_kp=\"$(lp_start_time_kind \"$_cmp_p\")\"",
  "    [ \"$_cmp_kr\" != \"unknown\" ] && [ \"$_cmp_kr\" = \"$_cmp_kp\" ] && [ \"$_cmp_r\" != \"$_cmp_p\" ]",
  "  }",
  "  lp_owner_is_verified_dead() {",
  "    _d_pid=\"$1\"; _d_start=\"$2\"; _d_pgids=\"${3:-}\"",
  "    case \"$_d_pid\" in ''|*[!0-9]*) return 1 ;; esac",
  "    [ \"$_d_pid\" -gt 0 ] && [ -n \"$_d_start\" ] || return 1",
  "    if lp_is_msys; then",
  "      [ -z \"$_d_pgids\" ] || return 1",
  "      _d_mp=\"$(lp_msys_win32_probe \"$_d_pid\")\"",
  "      case \"$_d_mp\" in",
  "        DEAD) return 0 ;;",
  "        ALIVE:*)",
  "          _d_mv=\"${_d_mp#ALIVE:}\"",
  "          case \"$_d_mv\" in",
  "            ''|0|*[!0-9]*) ;;",
  "            *) lp_start_time_indicates_reuse \"$_d_start\" \"$_d_mv\" && return 0 ;;",
  "          esac",
  "          return 1 ;;",
  "        *) return 1 ;;",
  "      esac",
  "    fi",
  "    if [ -n \"$_d_pgids\" ]; then",
  "      if lp_init_python; then",
  "        _d_pgst=\"$(lp_run_py - \"$_d_pgids\" <<'PYPG' 2>/dev/null | tr -d '\\r' | head -n 1 || echo UNKNOWN",
  "import errno, os, sys",
  "if os.name == 'nt': print('UNKNOWN'); sys.exit(0)",
  "for seg in sys.argv[1].split(','):",
  "    s = seg.strip()",
  "    if not s: continue",
  "    try:",
  "        pg = int(s)",
  "        if pg <= 0: print('UNKNOWN'); sys.exit(0)",
  "        os.kill(-pg, 0); print('ALIVE'); sys.exit(0)",
  "    except ProcessLookupError: continue",
  "    except PermissionError: print('UNKNOWN'); sys.exit(0)",
  "    except ValueError: print('UNKNOWN'); sys.exit(0)",
  "    except OSError as e:",
  "        if e.errno == errno.ESRCH: continue",
  "        print('UNKNOWN'); sys.exit(0)",
  "print('DEAD')",
  "PYPG",
  ")\"",
  "        if [ \"$_d_pgst\" != \"DEAD\" ]; then return 1; fi",
  "      else",
  "        return 1",
  "      fi",
  "    fi",
  "    if lp_init_python; then",
  "      _d_pst=\"$(lp_run_py - \"$_d_pid\" <<'PYP' 2>/dev/null | tr -d '\\r' | head -n 1 || echo UNKNOWN",
  "import errno, os, sys",
  "pid = int(sys.argv[1])",
  "if os.name == 'nt':",
  "    import ctypes",
  "    k32 = ctypes.WinDLL('kernel32', use_last_error=True)",
  "    h = k32.OpenProcess(0x1000, False, pid)",
  "    if not h: print('DEAD' if ctypes.get_last_error() == 87 else 'UNKNOWN'); sys.exit(0)",
  "    code = ctypes.c_ulong(0); ok = k32.GetExitCodeProcess(h, ctypes.byref(code)); k32.CloseHandle(h)",
  "    print(('ALIVE' if code.value == 259 else 'DEAD') if ok else 'UNKNOWN'); sys.exit(0)",
  "try:",
  "    os.kill(pid, 0); print('ALIVE')",
  "except ProcessLookupError: print('DEAD')",
  "except PermissionError: print('UNKNOWN')",
  "except OSError as e: print('DEAD' if e.errno == errno.ESRCH else 'UNKNOWN')",
  "PYP",
  ")\"",
  "      if [ \"$_d_pst\" = \"DEAD\" ]; then return 0; fi",
  "      if [ \"$_d_pst\" != \"ALIVE\" ]; then return 1; fi",
  "    else",
  "      _d_kerr=\"$(kill -0 \"$_d_pid\" 2>&1 || true)\"",
  "      if [ -n \"$_d_kerr\" ]; then",
  "        case \"$_d_kerr\" in *[Nn]o\\ such\\ process*|*ESRCH*) return 0 ;; *) return 1 ;; esac",
  "      fi",
  "    fi",
  "    _d_cur=\"$(lp_proc_start_time \"$_d_pid\")\"",
  "    if [ \"$_d_cur\" = \"DEAD\" ]; then return 0; fi",
  "    case \"$_d_cur\" in",
  "      OK:*) _d_val=\"${_d_cur#OK:}\"; lp_start_time_indicates_reuse \"$_d_start\" \"$_d_val\" && return 0 ;;",
  "    esac",
  "    return 1",
  "  }",
  "  lp_read_field() { tr -d '\\r' < \"$1\" 2>/dev/null | sed -n \"s/^${2}=//p\" | head -n 1 || true; }",
  "  LP_SEQ=0",
  "  rel_ld() {",
  "    _r_ld=\"$1\"; _r_tok=\"$2\"; _r_is_rel=\"${3:-0}\"; _r_of=\"$_r_ld/owner\"; _r_att=0",
  "    if [ \"$_r_is_rel\" = \"1\" ]; then",
  "      while [ ! -f \"$_r_of\" ] && [ -d \"$_r_ld\" ] && [ \"$_r_att\" -lt 20 ]; do sleep 0.01; _r_att=$((_r_att + 1)); done",
  "    fi",
  "    [ -f \"$_r_of\" ] || return 1",
  "    _r_cur=\"$(lp_read_field \"$_r_of\" token)\"",
  "    [ \"$_r_cur\" = \"$_r_tok\" ] || return 1",
  "    LP_SEQ=$((LP_SEQ + 1)); _r_cid=\"${MY_PID:-$$}-$(lp_now_ms)-$LP_SEQ\"",
  "    _r_cf=\"$_r_ld/.owner.claim.$_r_cid\"",
  "    mv \"$_r_of\" \"$_r_cf\" 2>/dev/null || return 1",
  "    _r_ctok=\"$(lp_read_field \"$_r_cf\" token)\"",
  "    if [ \"$_r_ctok\" != \"$_r_tok\" ]; then mv \"$_r_cf\" \"$_r_of\" 2>/dev/null || true; return 1; fi",
  "    _r_tb=\"${_r_ld}.tombstone.$_r_cid\"",
  "    if mv \"$_r_ld\" \"$_r_tb\" 2>/dev/null; then rm -rf \"$_r_tb\" 2>/dev/null || true; return 0; fi",
  "    return 1",
  "  }",
  "  MY_PID=\"$(lp_self_pid || true)\"",
  "  if [ -z \"$MY_PID\" ]; then echo \"lockedArgvWrapper: cannot determine native Windows PID from /proc/$$/winpid on MSYS\" >&2; exit 1; fi",
  "  MY_ST_RAW=\"$(lp_proc_start_time \"$MY_PID\")\"",
  "  case \"$MY_ST_RAW\" in",
  "    OK:*) MY_ST=\"${MY_ST_RAW#OK:}\" ;;",
  "    *) if lp_is_msys; then MY_ST=\"UNKNOWN\"; else MY_ST=\"mono-$START_MS\"; fi ;;",
  "  esac",
  "  if [ -z \"$MY_ST\" ]; then if lp_is_msys; then MY_ST=\"UNKNOWN\"; else MY_ST=\"mono-$START_MS\"; fi; fi",
  "  MY_CMD=\"$(printf '%s' \"${1:-cmd}\" | tr '\\n\\r' '  ' | cut -c1-200)\"",
  "  TOK0=\"$MY_PID-$START_MS-0\"; TOK1=\"$MY_PID-$START_MS-1\"",
  "  HELD0=0; HELD1=0",
  "  try_acq_once() {",
  "    _t_ld=\"$1\"; _t_tok=\"$2\"",
  "    mkdir \"$_t_ld\" 2>/dev/null || return 1",
  "    if printf 'pid=%s\\nstart_time=%s\\ntoken=%s\\ncmd=%s\\n' \"$MY_PID\" \"$MY_ST\" \"$_t_tok\" \"$MY_CMD\" > \"$_t_ld/.owner.tmp.$_t_tok\" 2>/dev/null && mv \"$_t_ld/.owner.tmp.$_t_tok\" \"$_t_ld/owner\" 2>/dev/null; then return 0; fi",
  "    rm -rf \"$_t_ld\" 2>/dev/null || true; return 1",
  "  }",
  "  cleanup_lds() {",
  "    if [ \"$HELD1\" -eq 1 ]; then rel_ld \"$LD1\" \"$TOK1\" 1 || true; HELD1=0; fi",
  "    if [ \"$HELD0\" -eq 1 ]; then rel_ld \"$LD0\" \"$TOK0\" 1 || true; HELD0=0; fi",
  "  }",
  "  trap cleanup_lds EXIT INT TERM",
  "  acq_ld() {",
  "    _a_ld=\"$1\"; _a_tok=\"$2\"; _a_slp=200",
  "    while true; do",
  "      if try_acq_once \"$_a_ld\" \"$_a_tok\"; then return 0; fi",
  "      if [ -f \"$_a_ld/owner\" ]; then",
  "        _a_opid=\"$(lp_read_field \"$_a_ld/owner\" pid)\"",
  "        _a_ostart=\"$(lp_read_field \"$_a_ld/owner\" start_time)\"",
  "        _a_otok=\"$(lp_read_field \"$_a_ld/owner\" token)\"",
  "        _a_ocmd=\"$(lp_read_field \"$_a_ld/owner\" cmd)\"",
  "        _a_opgids=\"$(lp_read_field \"$_a_ld/owner\" pgids)\"",
  "        if [ -n \"$_a_opid\" ]; then HOLDER=\"${_a_opid}${_a_ocmd:+ $_a_ocmd}\"; fi",
  "        if [ -n \"$_a_opid\" ] && [ -n \"$_a_ostart\" ] && [ -n \"$_a_otok\" ] && lp_owner_is_verified_dead \"$_a_opid\" \"$_a_ostart\" \"$_a_opgids\"; then",
  "          if rel_ld \"$_a_ld\" \"$_a_otok\" 0; then",
  "            if try_acq_once \"$_a_ld\" \"$_a_tok\"; then return 0; fi",
  "          fi",
  "        fi",
  "      fi",
  "      _a_now=\"$(lp_now_ms)\"; _a_rem=$((DEADLINE_MS - _a_now))",
  "      if [ \"$_a_rem\" -le 0 ]; then",
  "        _a_waited=$(( (_a_now - START_MS) / 1000 ))",
  "        echo \"blocked: compile lock timeout after ${_a_waited}s ($_a_ld${HOLDER:+; holder: $HOLDER})\" >&2",
  "        return 75",
  "      fi",
  "      _a_step=\"$_a_slp\"; if [ \"$_a_rem\" -lt \"$_a_step\" ]; then _a_step=\"$_a_rem\"; fi",
  "      _a_slp_s=\"$(lp_run_py -c \"print(f'{$_a_step / 1000.0:.3f}')\" 2>/dev/null | tr -d '\\r' | head -n 1 || true)\"",
  "      [ -n \"$_a_slp_s\" ] || _a_slp_s=\"0.2\"",
  "      sleep \"$_a_slp_s\"",
  "      if [ \"$_a_slp\" -lt 1000 ]; then _a_slp=$((_a_slp + 100)); fi",
  "    done",
  "  }",
  "  acq_ld \"$LD0\" \"$TOK0\" || exit $?",
  "  HELD0=1",
  "  acq_ld \"$LD1\" \"$TOK1\" || { rc=$?; cleanup_lds; trap - EXIT INT TERM; exit \"$rc\"; }",
  "  HELD1=1",
  "  WAITED_MS=$(( $(lp_now_ms) - START_MS ))",
  "  if [ \"$WAITED_MS\" -gt $((REPORT_S * 1000)) ]; then",
  "    WAITED_S=$((WAITED_MS / 1000))",
  "    if [ -n \"$HOLDER\" ]; then echo \"waited ${WAITED_S}s for compile locks (holder: $HOLDER)\" >&2; else echo \"waited ${WAITED_S}s for compile locks\" >&2; fi",
  "  fi",
  "  rc=0; /usr/bin/timeout --kill-after=5 \"$EXEC_T\" \"$@\" || rc=$?",
  "  cleanup_lds; trap - EXIT INT TERM",
  "  exit \"$rc\"",
  "fi"
]

def lockedArgv (cmd : String) (args : Array String) (timeoutSec : Nat := 900)
    (waitTimeoutSec : Nat := defaultCompileLockWaitSec) : String × Array String :=
  ("/bin/sh", #["-eu", "-c", lockedArgvWrapperSh, "_",
    locks[0]!, locks[1]!, toString waitTimeoutSec, toString timeoutSec, cmd] ++ args)

private def lookupFlockHolder (lockPaths : Array String) : IO String := do
  for lp in lockPaths do
    let info ← Ffi.flockHolderInfo lp
    if !info.isEmpty then return info
  return ""

/-- Acquire two ordered coordination lock files (`pure-compile.lock` then `lean-build.lock`)
    under one shared bounded acquisition deadline (`LAKEPORT_COMPILE_LOCK_WAIT_SEC`, default 900s),
    pollable so `Progress` heartbeats (`subprocess: "flock"`) are emitted during wait and
    cancellation leaves no orphan holder child and no retained first lock. Falls back to
    race-safe lockdirs (`pure-compile.lockdir` -> `lean-build.lockdir`) when `flock` is unavailable. -/
def withCompileLocksUsing {α : Type} (lockPaths : Array String)
    (flockBin : System.FilePath := "/usr/bin/flock")
    (timeoutBin : System.FilePath := "/usr/bin/timeout")
    (act : IO α) (timeoutSec : Nat := 7200)
    (waitTimeoutSec? : Option Nat := none)
    (forceLockdir : Bool := false)
    (cancelRef? : Option (IO.Ref Bool) := none)
    (afterAcquireHook? : Option (IO Unit) := none) : IO α := do
  if lockPaths.size != 2 then
    throw <| IO.userError s!"withCompileLocksUsing requires exactly 2 lock paths, got {lockPaths.size}"
  if timeoutSec == 0 then
    throw <| IO.userError "compiler lock lifetime must be positive"
  if ← isLockWaitCancelled cancelRef? then
    throw <| IO.userError "compile lock wait cancelled"
  for lp in lockPaths do
    if (strTrim lp).isEmpty then
      throw <| IO.userError "compiler lock path must be nonempty"
    assertNotDevShm "compiler lock" (System.FilePath.mk lp)
  let preferLd ← preferLockdirBackend
  let hasFlock ← flockBin.pathExists
  -- Keep darwin (macOS), Windows, and forced-lockdir on lockdirs so lock identity matches build.sh.
  if forceLockdir || preferLd || System.Platform.isOSX || System.Platform.isWindows || !hasFlock then
    return ← withCompileLockdirsUsing lockPaths act waitTimeoutSec? cancelRef? afterAcquireHook?
  let hasTimeout ← timeoutBin.pathExists
  if !hasTimeout then
    throw <| IO.userError s!"compiler coordination requires timeout ({timeoutBin})"
  for lp in lockPaths do
    if let some par := (System.FilePath.mk lp).parent then
      IO.FS.createDirAll par
    assertNotDevShm "compiler lock" (System.FilePath.mk lp)
  let waitSec ← resolveCompileLockWaitSec waitTimeoutSec?
  let startMs ← Ffi.nowMs
  let deadlineMs := startMs + UInt64.ofNat (waitSec * 1000)
  let holderRef ← IO.mkRef ""

  -- Linux default path: acquire flock(2) in-process via FFI so surviving synchronous holders
  -- (`timeout`, then the toolchain driver) keep the locked open file descriptions held under
  -- a CLI/dev-server SIGKILL. Custom non-standard flockBin paths retain the helper path for tests.
  if flockBin.toString == "/usr/bin/flock" then
    let handle ← Ffi.flockOpenPair lockPaths[0]! lockPaths[1]!
    let closePair : IO Unit := Ffi.flockClosePair handle
    let acquireFd (which : UInt8) (lockLabel : String) : IO Unit := do
      let fast ← Ffi.flockTryLock handle which
      if fast == 1 then return ()
      if fast == 2 then
        closePair
        throw <| IO.userError s!"compile lock flock(2) error on {lockLabel}"
      let h0 ← lookupFlockHolder lockPaths
      if !h0.isEmpty then holderRef.set h0
      if waitSec == 0 then
        closePair
        let hFinal ← holderRef.get
        let hNote := if hFinal.isEmpty then "" else s!"; holder: {hFinal}"
        throw <| mkLockTimeoutError s!"{lockLabel}{hNote}"
      let phase ← Progress.currentPhaseOr "compile"
      let waitOutcome ← Progress.withSubprocessHeartbeat phase "flock" (← holderRef.get)
        (fun r => match r with
          | .ok _ => 0
          | .error e => if isLockTimeoutError e then 75 else 1) do
        let mut res : Option (Except IO.Error Unit) := none
        let mut sleepMs : Nat := 5
        while res.isNone do
          if ← isLockWaitCancelled cancelRef? then
            res := some (.error (IO.userError "compile lock wait cancelled"))
            break
          let st ← Ffi.flockTryLock handle which
          if st == 1 then
            res := some (.ok ())
            break
          if st == 2 then
            res := some (.error (IO.userError s!"compile lock flock(2) error on {lockLabel}"))
            break
          if (← holderRef.get).isEmpty then
            let h ← lookupFlockHolder lockPaths
            if !h.isEmpty then holderRef.set h
          let now ← Ffi.nowMs
          if now >= deadlineMs then
            let h ← lookupFlockHolder lockPaths
            if !h.isEmpty then holderRef.set h
            let hFinal ← holderRef.get
            let hNote := if hFinal.isEmpty then "" else s!"; holder: {hFinal}"
            res := some (.error (mkLockTimeoutError s!"{lockLabel}{hNote}"))
            break
          let remMs := (deadlineMs - now).toNat
          let stepMs := Nat.min sleepMs remMs
          if stepMs > 0 then
            IO.sleep (UInt32.ofNat stepMs)
          sleepMs := Nat.min 15 (sleepMs + 5)
        pure (res.getD (.error (mkLockTimeoutError lockLabel)))
      match waitOutcome with
      | .ok () => pure ()
      | .error e =>
        closePair
        throw e

    try
      acquireFd 0 lockPaths[0]!
      acquireFd 1 lockPaths[1]!
    catch e =>
      closePair
      throw e

    let waitedMs := (← Ffi.nowMs) - startMs
    emitLockWaitSummaryIfLong waitedMs (← holderRef.get)
    if let some hook := afterAcquireHook? then
      try
        hook
      catch e =>
        closePair
        throw e
    if ← isLockWaitCancelled cancelRef? then
      closePair
      throw <| IO.userError "compile lock wait cancelled"
    let releaseFlock : IO Unit := do
      let retained ← Ffi.flockHoldIsRetained handle
      if retained then
        IO.eprintln s!"lakeport: retaining compile flock FDs ({lockPaths[0]!}, {lockPaths[1]!}) after undrained compiler process group; other builds stay blocked until this lakeport process exits. To recover: check for leftover compiler processes (e.g. emcc, clang, wasm-ld, lean), let them finish or stop them, then restart this command. Restarting alone does not prove the leftover writers have finished."
      else
        closePair
    try
      let r ← act
      releaseFlock
      return r
    catch e =>
      releaseFlock
      throw e

  let handle ← Ffi.lockHolderSpawn flockBin.toString timeoutBin.toString
    lockPaths[0]! lockPaths[1]! waitSec.toUInt32 timeoutSec.toUInt32
  let killHolder : IO Unit := Ffi.lockHolderKill handle
  let releaseHolder : IO Unit := Ffi.lockHolderRelease handle

  let initialStatus ← Ffi.lockHolderPoll handle 20
  match initialStatus with
  | 1 => pure ()
  | 2 =>
    let h ← lookupFlockHolder lockPaths
    killHolder
    let hNote := if h.isEmpty then "" else s!"; holder: {h}"
    throw <| mkLockTimeoutError s!"{lockPaths[0]!} / {lockPaths[1]!}{hNote}"
  | 3 =>
    killHolder
    throw <| IO.userError s!"compile locks busy or holder failed: {lockPaths}"
  | _ =>
    let h0 ← lookupFlockHolder lockPaths
    if !h0.isEmpty then holderRef.set h0
    let phase ← Progress.currentPhaseOr "compile"
    let waitOutcome ← Progress.withSubprocessHeartbeat phase "flock" h0
      (fun r => match r with
        | .ok _ => 0
        | .error e => if isLockTimeoutError e then 75 else 1) do
      let mut res : Option (Except IO.Error Unit) := none
      while res.isNone do
        if ← isLockWaitCancelled cancelRef? then
          killHolder
          res := some (.error (IO.userError "compile lock wait cancelled"))
          break
        let st ← Ffi.lockHolderPoll handle 50
        if st == 1 then
          res := some (.ok ())
          break
        if st == 2 then
          let h ← lookupFlockHolder lockPaths
          if !h.isEmpty then holderRef.set h
          killHolder
          let hFinal ← holderRef.get
          let hNote := if hFinal.isEmpty then "" else s!"; holder: {hFinal}"
          res := some (.error (mkLockTimeoutError s!"{lockPaths[0]!} / {lockPaths[1]!}{hNote}"))
          break
        if st == 3 then
          killHolder
          res := some (.error (IO.userError s!"compile locks busy or holder failed: {lockPaths}"))
          break
        if (← holderRef.get).isEmpty then
          let h ← lookupFlockHolder lockPaths
          if !h.isEmpty then holderRef.set h
        let now ← Ffi.nowMs
        if now >= deadlineMs && (waitSec == 0 || now >= deadlineMs + 50) then
          let h ← lookupFlockHolder lockPaths
          if !h.isEmpty then holderRef.set h
          killHolder
          let hFinal ← holderRef.get
          let hNote := if hFinal.isEmpty then "" else s!"; holder: {hFinal}"
          res := some (.error (mkLockTimeoutError s!"{lockPaths[0]!} / {lockPaths[1]!}{hNote}"))
          break
      pure (res.getD (.error (mkLockTimeoutError s!"{lockPaths[0]!} / {lockPaths[1]!}")))
    match waitOutcome with
    | .ok () => pure ()
    | .error e => throw e

  let waitedMs := (← Ffi.nowMs) - startMs
  emitLockWaitSummaryIfLong waitedMs (← holderRef.get)
  if let some hook := afterAcquireHook? then
    try
      hook
    catch e =>
      releaseHolder
      throw e
  if ← isLockWaitCancelled cancelRef? then
    releaseHolder
    throw <| IO.userError "compile lock wait cancelled"
  try
    let r ← act
    releaseHolder
    pure r
  catch e =>
    releaseHolder
    throw e

/-- Hold BOTH existing coordination locks (same lock files, same order as `lockedArgv`) for the
    duration of `act`, so a batch of unlocked compiler workers can run concurrently inside one
    critical section. Never call a locked runner (`runEm`/`runLean`) from inside `act`: that would
    self-deadlock. -/
def withCompileLocks {α : Type} (act : IO α) (timeoutSec : Nat := 7200) : IO α := do
  withCompileLocksUsing locks "/usr/bin/flock" "/usr/bin/timeout" act timeoutSec

/-- Like `withCompileLocks`, converting lock-wait timeouts into `Except.error (.lockTimeout _)`. -/
def withCompileLocksExcept {α : Type} (act : IO α) (timeoutSec : Nat := 7200) : IO (Except CliError α) := do
  try
    return .ok (← withCompileLocks act timeoutSec)
  catch e =>
    if isLockTimeoutError e then
      return .error (.lockTimeout e.toString)
    throw e

structure RunLeanResult where
  exitCode : UInt32
  output : String
  seconds : Float
  argv : Array String
  deriving Repr

/-- Run pinned `lean -j1` under both coordination locks with toolchain pins verified before and after. -/
def runLean (args : Array String) (leanPath : Array System.FilePath) (cwd : System.FilePath)
    (logFile : Option System.FilePath := none) (timeoutSec : Nat := 900) : IO RunLeanResult := do
  let _ ← ensureDirs
  let before ← checkPins toolchainPins "toolchain"
  let leanArgs := #["-j1"] ++ args
  let lp := ":".intercalate (leanPath.map (·.toString)).toList
  let envVars ← buildEnv #[("LEAN_PATH", some lp)]
  let (res, dt) ← withCompileLocks (timeoutSec := Nat.max 7200 (timeoutSec + 60)) do
    let t0 ← Ffi.nowMs
    let r ← runCancellableProcess "/usr/bin/timeout"
      (#["--kill-after=5", toString timeoutSec, leanBin.toString] ++ leanArgs)
      (cwd := some cwd) (env := envVars) (timeoutSec := timeoutSec + 15)
    let t1 ← Ffi.nowMs
    pure (r, Float.ofNat (t1 - t0).toNat / 1000.0)
  let after ← checkPins toolchainPins "toolchain (after)"
  if before != after then
    throw <| IO.userError "toolchain pins changed during a Lean invocation"
  let combined := res.stdout ++ res.stderr
  if let some lf := logFile then
    if let some par := lf.parent then IO.FS.createDirAll par
    IO.FS.writeFile lf combined
  let (cmd, fullArgs) := lockedArgv leanBin.toString leanArgs timeoutSec
  pure {
    exitCode := res.exitCode
    output := combined
    seconds := dt
    argv := #[cmd] ++ fullArgs
  }

/-- Run Lean inside an existing compile lock scope. Caller checks toolchain pins. -/
def runLeanUnlocked (args : Array String) (leanPath : Array System.FilePath) (cwd : System.FilePath)
    (logFile : Option System.FilePath := none) (timeoutSec : Nat := 900) (threads : Nat := 1) : IO RunLeanResult := do
  let _ ← ensureDirs
  let cmd := "/usr/bin/timeout"
  let jArg := s!"-j{Nat.max 1 threads}"
  let fullArgs := #["--kill-after=5", toString timeoutSec, leanBin.toString, jArg] ++ args
  let lp := ":".intercalate (leanPath.map (·.toString)).toList
  let envVars ← buildEnv #[("LEAN_PATH", some lp)]
  let t0 ← Ffi.nowMs
  let res ← runCancellableProcess cmd fullArgs (cwd := some cwd) (env := envVars) (timeoutSec := timeoutSec + 15)
  let t1 ← Ffi.nowMs
  let dt := Float.ofNat (t1 - t0).toNat / 1000.0
  let combined := res.stdout ++ res.stderr
  if let some lf := logFile then
    if let some par := lf.parent then IO.FS.createDirAll par
    IO.FS.writeFile lf combined
  pure {
    exitCode := res.exitCode
    output := combined
    seconds := dt
    argv := #[cmd] ++ fullArgs
  }

structure RunEmResult where
  exitCode : UInt32
  stdout : String
  stderr : String
  seconds : Float
  argv : Array String
  deriving Repr

/-- Run `emcc` / `em++` under both coordination locks with `EMCC_CORES=1`. -/
def runEm (tool : System.FilePath) (args : Array String) (cwd : Option System.FilePath := none)
    (timeoutSec : Nat := 3600) : IO RunEmResult := do
  let _ ← ensureDirs
  let envVars ← buildEnv
  let (res, dt) ← withCompileLocks (timeoutSec := Nat.max 7200 (timeoutSec + 60)) do
    let t0 ← Ffi.nowMs
    let r ← runCancellableProcess "/usr/bin/timeout"
      (#["--kill-after=5", toString timeoutSec, tool.toString] ++ args)
      (cwd := cwd) (env := envVars) (timeoutSec := timeoutSec + 15)
    let t1 ← Ffi.nowMs
    pure (r, Float.ofNat (t1 - t0).toNat / 1000.0)
  let (cmd, fullArgs) := lockedArgv tool.toString args timeoutSec
  pure {
    exitCode := res.exitCode
    stdout := res.stdout
    stderr := res.stderr
    seconds := dt
    argv := #[cmd] ++ fullArgs
  }

/-- Run `emcc`/`em++` WITHOUT taking the locks; only valid inside `withCompileLocks`. -/
def runEmUnlocked (tool : System.FilePath) (args : Array String) (cwd : Option System.FilePath := none)
    (timeoutSec : Nat := 3600) : IO RunEmResult := do
  let envVars ← buildEnv
  let t0 ← Ffi.nowMs
  let res ← runCancellableProcess "/usr/bin/timeout"
    (#["--kill-after=5", toString timeoutSec, tool.toString] ++ args)
    (cwd := cwd) (env := envVars) (timeoutSec := timeoutSec + 15)
  let t1 ← Ffi.nowMs
  let dt := Float.ofNat (t1 - t0).toNat / 1000.0
  pure {
    exitCode := res.exitCode
    stdout := res.stdout
    stderr := res.stderr
    seconds := dt
    argv := #[tool.toString] ++ args
  }

/-! ## Minimal WebAssembly Binary Reader (export section) -/

/-- Decode an unsigned LEB128 at `i`, returning `(value, nextIndex)`. -/
def readUleb (b : ByteArray) (i : Nat) : Option (Nat × Nat) := Id.run do
  let mut j := i
  let mut shift := 0
  let mut acc := 0
  while j < b.size && shift < 64 do
    let byte := (b.get! j).toNat
    acc := acc + ((byte % 128) <<< shift)
    j := j + 1
    if byte < 128 then
      return some (acc, j)
    shift := shift + 7
  return none

/-- Parse the export section of a wasm module: `(name, kind)` with kind 0=func 1=table 2=mem 3=global 4=tag. -/
def wasmExports (b : ByteArray) : Except String (Array (String × Nat)) := do
  if b.size < 8 || b.get! 0 != 0x00 || b.get! 1 != 0x61 || b.get! 2 != 0x73 || b.get! 3 != 0x6d then
    throw "not a wasm module (bad magic)"
  let mut i := 8
  let mut out : Array (String × Nat) := #[]
  while i < b.size do
    let sid := (b.get! i).toNat
    let some (sz, j) := readUleb b (i + 1) | throw s!"bad section size at {i}"
    let stop := j + sz
    if stop > b.size then throw s!"truncated section {sid} at {i}"
    if sid == 7 then
      let some (cnt, k0) := readUleb b j | throw "bad export count"
      let mut k := k0
      for _ in [0:cnt] do
        let some (nlen, k1) := readUleb b k | throw "bad export name length"
        if k1 + nlen >= stop then throw "truncated export entry"
        let name := (String.fromUTF8? (b.extract k1 (k1 + nlen))).getD "<invalid-utf8>"
        let kind := (b.get! (k1 + nlen)).toNat
        let some (_, k2) := readUleb b (k1 + nlen + 1) | throw "bad export index"
        out := out.push (name, kind)
        k := k2
      return out
    i := stop
  return out

/-! ## GNU/SysV/BSD `.a` Archive Reader (for Stage 3b verification & provenance) -/

private def sliceAscii (ba : ByteArray) (start stop : Nat) : String :=
  String.fromUTF8! (ba.extract start stop)

private def trimRightSpaces (s : String) : String :=
  strDropRightWhile s (fun c => c == ' ' || c == '\n' || c == '\r' || c == '\x00')

private def findByteFrom (ba : ByteArray) (b : UInt8) (start : Nat) : Option Nat := Id.run do
  let mut i := start
  while i < ba.size do
    if ba.get! i == b then return some i
    i := i + 1
  return none

/-- Parse a GNU/SysV/BSD `ar` archive into `(memberName, memberBytes)`, skipping `/` and `//` tables. -/
def readAr (path : System.FilePath) : IO (Array (String × ByteArray)) := do
  let data ← IO.FS.readBinFile path
  if data.size < 8 || sliceAscii data 0 8 != "!<arch>\n" then
    throw <| IO.userError s!"not an ar archive: {path}"
  let mut i : Nat := 8
  let mut longnames := ByteArray.empty
  let mut out : Array (String × ByteArray) := #[]
  while i < data.size do
    if i + 60 > data.size then
      throw <| IO.userError s!"trailing or truncated ar header at {i} in {path}"
    if data.get! (i + 58) != 0x60 || data.get! (i + 59) != 0x0a then
      throw <| IO.userError s!"bad ar header at {i} in {path}"
    let rawName := trimRightSpaces (sliceAscii data i (i + 16))
    let sizeStr := strTrim (sliceAscii data (i + 48) (i + 58))
    if sizeStr.isEmpty || !sizeStr.all (fun c => c >= '0' && c <= '9') then
      throw <| IO.userError s!"nondecimal ar member size at {i} in {path}"
    let sz ← match sizeStr.toNat? with
      | some n => pure n
      | none => throw <| IO.userError s!"bad ar member size '{sizeStr}' in {path}"
    let bodyStart := i + 60
    let bodyEnd := bodyStart + sz
    if bodyEnd > data.size then
      throw <| IO.userError s!"truncated ar member at {i} in {path}"
    let body := data.extract bodyStart bodyEnd
    if sz % 2 == 1 && (bodyEnd >= data.size || data[bodyEnd]! != 0x0a) then
      throw <| IO.userError s!"missing or invalid ar padding at {bodyEnd} in {path}"
    i := bodyEnd + (sz % 2)
    if rawName == "/" || rawName == "/SYM64/" then
      continue
    if rawName == "//" then
      longnames := body
      continue
    if rawName.startsWith "#1/" then
      let some n := (strDrop rawName 3).toNat?
        | throw <| IO.userError s!"invalid BSD ar name length in {path}"
      if n == 0 || n > body.size then
        throw <| IO.userError s!"BSD ar name exceeds member in {path}"
      let some text := String.fromUTF8? (body.extract 0 n)
        | throw <| IO.userError s!"invalid UTF-8 BSD ar name in {path}"
      let mname := trimRightSpaces text
      if mname.isEmpty then throw <| IO.userError s!"empty BSD ar name in {path}"
      if !mname.startsWith "__.SYMDEF" then
        out := out.push (mname, body.extract n body.size)
      continue
    let afterSlash := strDrop rawName 1
    if rawName.startsWith "/" && !afterSlash.isEmpty && afterSlash.all Char.isDigit then
      if let some off := afterSlash.toNat? then
        if off >= longnames.size || (off > 0 && longnames[off - 1]! != 0x0a) then
          throw <| IO.userError s!"invalid GNU ar long-name offset in {path}"
        let some endIdx := findByteFrom longnames 0x0a off
          | throw <| IO.userError s!"unterminated GNU ar long name in {path}"
        let some _ := String.fromUTF8? (longnames.extract off endIdx)
          | throw <| IO.userError s!"invalid UTF-8 GNU ar name in {path}"
        let mname := strDropRightWhile (sliceAscii longnames off endIdx) (· == '/')
        if mname.isEmpty then throw <| IO.userError s!"empty GNU ar name in {path}"
        out := out.push (mname, body)
      continue
    let cleanName := strDropRightWhile rawName (· == '/')
    if cleanName.isEmpty then throw <| IO.userError s!"empty ar member name in {path}"
    if !cleanName.startsWith "__.SYMDEF" then out := out.push (cleanName, body)
  pure out

end LakeportCli.Toolchain
