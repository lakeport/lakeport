import Lean.Data.Json
import LakeportCli.Ffi
import LakeportCli.Types
import LakeportCli.Toolchain

namespace LakeportCli.Doctor

/-! ## Pinned Toolchain Versions -/

def pinnedLeanVersion : String := "4.35.0"
def pinnedLeanToolchain : String := "leanprover/lean4:v4.35.0"
def pinnedEmsdkVersion : String := "3.1.44"
def pinnedTailwindVersion : String := "4.3.5"
def pinnedAndroidMinSdk : Nat := 24
def pinnedAndroidTargetSdk : Nat := 35
def pinnedAndroidNdk : String := "28.2.13676358"
def pinnedAndroidBuildTools : String := "35.0.0"
def pinnedIosMinVersion : String := "17.0"

/-! ## Check Status & Models -/

inductive CheckStatus where
  | ok
  | warn
  | missing
  | fail
  | osRequired
  deriving Repr, Inhabited, BEq, DecidableEq

namespace CheckStatus

def toString : CheckStatus → String
  | .ok => "ok"
  | .warn => "warn"
  | .missing => "missing"
  | .fail => "fail"
  | .osRequired => "os_required"

def badge : CheckStatus → String
  | .ok => "[OK]     "
  | .warn => "[WARN]   "
  | .missing => "[MISSING]"
  | .fail => "[FAIL]   "
  | .osRequired => "[HOST]   "

end CheckStatus

structure CheckItem where
  id : String
  target : String
  name : String
  status : CheckStatus
  expected : String
  found : String
  path : Option String := none
  remediation : Option String := none
  autoFixable : Bool := false
  deriving Repr, Inhabited

namespace CheckItem

def toJson (c : CheckItem) : Lean.Json :=
  let fields : List (String × Lean.Json) := [
    ("id", .str c.id),
    ("target", .str c.target),
    ("name", .str c.name),
    ("status", .str c.status.toString),
    ("expected", .str c.expected),
    ("found", .str c.found),
    ("autoFixable", .bool c.autoFixable)
  ]
  let fields := match c.path with
    | some p => fields ++ [("path", .str p)]
    | none => fields
  let fields := match c.remediation with
    | some r => fields ++ [("remediation", .str r)]
    | none => fields
  Lean.Json.mkObj fields

end CheckItem

structure TargetSummary where
  target : String
  status : String
  ready : Bool
  missingCount : Nat
  failCount : Nat
  warnCount : Nat
  osRequiredCount : Nat
  deriving Repr, Inhabited

namespace TargetSummary

def toJson (t : TargetSummary) : Lean.Json :=
  Lean.Json.mkObj [
    ("target", .str t.target),
    ("status", .str t.status),
    ("ready", .bool t.ready),
    ("missing", .num t.missingCount),
    ("failed", .num t.failCount),
    ("warnings", .num t.warnCount),
    ("osRequired", .num t.osRequiredCount)
  ]

end TargetSummary

structure DoctorReport where
  hostOs : String
  hostArch : String
  platformKey : String
  lakeportHome : String
  toolchainsDir : String
  configPath : String
  configExists : Bool
  pinsVerified : Bool
  checks : Array CheckItem
  targets : Array TargetSummary
  deriving Repr, Inhabited

/-! ## Host & Tool Probes -/

def strContains (hay needle : String) : Bool :=
  if needle.isEmpty then true
  else (hay.splitOn needle).length > 1

def firstLine (s : String) : String :=
  match (s.splitOn "\n").find? (fun l => !(strTrim l).isEmpty) with
  | some l => strTrim l
  | none => ""

def runProbe (cmd : String) (args : Array String) : IO (Option String) := do
  try
    let (effCmd, effArgs) := Toolchain.spawnSpec cmd args
    let mut envVars : Array (String × Option String) := #[]
    if System.Platform.isWindows && cmd.toLower.endsWith ".bat" then
      if (← IO.getEnv "EMSDK_PYTHON").isNone then
        if let some py ← Toolchain.discoverPythonExe then
          envVars := envVars.push ("EMSDK_PYTHON", some py.toString)
    let out ← IO.Process.output { cmd := effCmd, args := effArgs, env := envVars }
    if out.exitCode == 0 then
      let txt := firstLine (if !(strTrim out.stdout).isEmpty then out.stdout else out.stderr)
      return some txt
    else
      return none
  catch _ =>
    return none

def findInPath (exe : String) : IO (Option System.FilePath) := do
  let pathVal := (← IO.getEnv "PATH").getD ""
  if !pathVal.isEmpty then
    let exts : Array String :=
      if System.Platform.isWindows then #["", ".exe", ".cmd", ".bat"]
      else #[""]
    for rawDir in pathVal.splitOn Toolchain.pathSep do
      let dir := strTrim rawDir
      if !dir.isEmpty then
        for ext in exts do
          let cand := System.FilePath.mk dir / (exe ++ ext)
          if (← cand.pathExists) && !(← cand.isDir) then
            return some cand
  if System.Platform.isWindows then
    match ← runProbe "where.exe" #[exe] with
    | some p => if p.isEmpty then pure none else pure (some (System.FilePath.mk p))
    | none => pure none
  else
    match ← runProbe "/bin/sh" #["-c", s!"command -v {exe} 2>/dev/null"] with
    | some p => if p.isEmpty then pure none else pure (some (System.FilePath.mk p))
    | none => pure none

/-- Node.js is required by Emscripten (`NODE_JS`). Prefer PATH, then standard install
    locations, so a narrow PATH still resolves the same node the user installed. -/
def findNode : IO (Option System.FilePath) := do
  if let some p ← findInPath "node" then return some p
  let home := Toolchain.userHome
  let localAppData := (← IO.getEnv "LOCALAPPDATA").getD ""
  let candidates : Array System.FilePath := #[
    "/usr/local/bin/node", "/opt/homebrew/bin/node", "/usr/bin/node",
    home / ".local/bin/node", home / ".volta/bin/node",
    System.FilePath.mk "C:\\Program Files\\nodejs\\node.exe",
    System.FilePath.mk localAppData / "Programs/nodejs/node.exe"]
  for c in candidates do
    if !c.toString.isEmpty && (← c.pathExists) then return some c
  return none

def detectHostOs : IO String :=
  Toolchain.detectHostOsKey

def detectHostArch : IO String :=
  Toolchain.detectHostArchKey

def detectPlatformKey : IO String := do
  let os ← detectHostOs
  let arch ← detectHostArch
  pure s!"{os}-{arch}"

def findElanBin : IO (Option System.FilePath) := do
  let elanExe := Toolchain.exeName "elan"
  let cands : Array System.FilePath := #[
    Toolchain.toolchainsDir / "elan/bin" / elanExe,
    Toolchain.userHome / ".elan/bin" / elanExe
  ]
  for c in cands do
    if ← c.pathExists then return some c
  findInPath "elan"

def findTailwindBin : IO (Option System.FilePath) := do
  if let some p := ((← IO.getEnv "LAKEPORT_TAILWIND_BIN").map strTrim).filter (!·.isEmpty) then
    let fp := System.FilePath.mk p
    if ← fp.pathExists then return some fp
  let cands : Array System.FilePath := #[
    Toolchain.toolchainsDir / s!"tailwind-{pinnedTailwindVersion}/tailwindcss",
    Toolchain.toolchainsDir / s!"tailwind-{pinnedTailwindVersion}/tailwindcss.exe",
    Toolchain.toolchainsDir / "bin" / Toolchain.exeName "tailwindcss"
  ]
  for c in cands do
    if ← c.pathExists then return some c
  findInPath "tailwindcss"

def findAndroidSdk : IO (Option System.FilePath) :=
  Toolchain.discoverAndroidSdk

def findEmsdkDir : IO (Option System.FilePath) := do
  let emccName := Toolchain.batName "emcc"
  if ← (Toolchain.emsdkDir / "upstream/emscripten" / emccName).pathExists then
    return some Toolchain.emsdkDir
  let managed := Toolchain.toolchainsDir / s!"emsdk-{pinnedEmsdkVersion}"
  if ← (managed / "upstream/emscripten" / emccName).pathExists then
    return some managed
  pure none

def hasConfiguredResource (key env : String) : IO Bool := do
  if let some p := ((← IO.getEnv env).map strTrim).filter (!·.isEmpty) then
    return !p.isEmpty
  match Toolchain.config.resources.getObjValAs? String key with
  | .ok p => return !p.isEmpty
  | .error _ => return false

/-! ## Individual Readiness Checks -/

private def checkCore (hostOs : String) (configExists : Bool) : IO (Array CheckItem × Bool) := do
  let mut items : Array CheckItem := #[]
  let mut pinsOk := true

  -- 1. Pinned Lean 4.35.0
  let managedLeanBin := Toolchain.toolchainsDir / s!"lean-{pinnedLeanVersion}/bin" / Toolchain.exeName "lean"
  let leanPath ← if ← Toolchain.leanBin.pathExists then pure Toolchain.leanBin
    else if ← managedLeanBin.pathExists then pure managedLeanBin
    else pure Toolchain.leanBin
  let leanExists ← leanPath.pathExists
  let hasTcPin := configExists || ((← IO.getEnv "LAKEPORT_LEAN_TC").isSome)
  if leanExists then
    let verOut ← runProbe leanPath.toString #["--version"]
    let verStr := verOut.getD "unknown"
    let verMatches := strContains verStr pinnedLeanVersion
    if hasTcPin && hostOs == "linux" && (← detectHostArch) == "x64" && leanPath == Toolchain.leanBin then
      try
        let _ ← Toolchain.checkPins Toolchain.toolchainPins "Lean toolchain"
        items := items.push {
          id := "core.lean"
          target := "core"
          name := "Lean compiler (pinned)"
          status := if verMatches then .ok else .warn
          expected := s!"Lean {pinnedLeanVersion} (SHA-256 verified)"
          found := verStr
          path := some leanPath.toString
          remediation := if verMatches then none else some "lakeport setup --web"
          autoFixable := !verMatches
        }
      catch e =>
        pinsOk := false
        items := items.push {
          id := "core.lean"
          target := "core"
          name := "Lean compiler (pinned)"
          status := .fail
          expected := s!"Lean {pinnedLeanVersion} (SHA-256 pin)"
          found := s!"{e}"
          path := some leanPath.toString
          remediation := some "Restore pinned Lean 4.35.0 toolchain or run `lakeport setup --web --force`"
          autoFixable := true
        }
    else
      items := items.push {
        id := "core.lean"
        target := "core"
        name := "Lean compiler"
        status := if verMatches then .ok else .warn
        expected := s!"Lean {pinnedLeanVersion}"
        found := verStr
        path := some leanPath.toString
        remediation := if verMatches then none else some "lakeport setup --web"
        autoFixable := !verMatches
      }
  else
    if hasTcPin then pinsOk := false
    items := items.push {
      id := "core.lean"
      target := "core"
      name := "Lean compiler"
      status := if hasTcPin then .fail else .missing
      expected := s!"Lean {pinnedLeanVersion} ({pinnedLeanToolchain})"
      found := "not found"
      path := some leanPath.toString
      remediation := some "lakeport setup --web"
      autoFixable := true
    }

  -- 2. elan toolchain manager (optional; Lakeport installs pinned Lean 4.35.0 directly from lock)
  match ← findElanBin with
  | some ep =>
    let ver := (← runProbe ep.toString #["--version"]).getD "installed"
    items := items.push {
      id := "core.elan"
      target := "core"
      name := "elan toolchain manager (optional)"
      status := .ok
      expected := "optional (Lakeport installs pinned Lean 4.35.0 directly)"
      found := ver
      path := some ep.toString
    }
  | none =>
    items := items.push {
      id := "core.elan"
      target := "core"
      name := "elan toolchain manager (optional)"
      status := .ok
      expected := "optional (not required when pinned Lean 4.35.0 is managed)"
      found := if leanExists then "optional (not installed; pinned Lean 4.35.0 active)" else "optional (not installed; Lakeport manages Lean 4.35.0 directly)"
    }

  -- 3. Host C compiler
  let mut ccFound : Option (System.FilePath × String) := none
  if hostOs == "win32" then
    let leanClang := Toolchain.leanTcDir / "bin/clang.exe"
    if ← leanClang.pathExists then
      let v := (← runProbe leanClang.toString #["--version"]).getD "clang.exe"
      ccFound := some (leanClang, v)
    if ccFound.isNone then
      match ← Toolchain.discoverWindowsToolchain with
      | .ok winTc => ccFound := some (winTc.clExe, s!"MSVC {winTc.msvcVersion}")
      | .error _ => pure ()
  for cand in #["cc", "clang", "gcc"] do
    if ccFound.isNone then
      if let some p ← findInPath cand then
        let v := (← runProbe p.toString #["--version"]).getD cand
        ccFound := some (p, v)
  match ccFound with
  | some (p, v) =>
    items := items.push {
      id := "core.cc"
      target := "core"
      name := "Host C compiler"
      status := .ok
      expected := "cc / clang / gcc"
      found := v
      path := some p.toString
    }
  | none =>
    let fixCmd := if hostOs == "darwin" then "xcode-select --install"
      else if hostOs == "win32" then "Install Visual Studio Build Tools (C++ workload)"
      else "sudo apt-get install -y build-essential"
    items := items.push {
      id := "core.cc"
      target := "core"
      name := "Host C compiler"
      status := .missing
      expected := "cc / clang / gcc"
      found := "not found"
      remediation := some fixCmd
      autoFixable := false
    }

  -- 4. Configured Lakeport runtime closure & std archives
  let hasClosure ← hasConfiguredResource "closureArchive" "LAKEPORT_CLOSURE_ARCHIVE"
  let hasStd ← hasConfiguredResource "stdArchive" "LAKEPORT_STD_ARCHIVE"
  if hasClosure || hasStd then
    let mut badArchives : Array String := #[]
    for (label, p) in #[("closureArchive", Toolchain.closureArchive), ("stdArchive", Toolchain.stdArchive)] do
      try
        Toolchain.validateResource p
      catch e =>
        badArchives := badArchives.push s!"{label}: {e}"
    if badArchives.isEmpty then
      items := items.push {
        id := "core.runtime_archives"
        target := "core"
        name := "Prebuilt Lakeport runtime archives"
        status := .ok
        expected := "libComponentEntry2Closure.a + libStd.a (SHA-256 verified)"
        found := "verified"
        path := some Toolchain.closureArchive.toString
      }
    else
      pinsOk := false
      items := items.push {
        id := "core.runtime_archives"
        target := "core"
        name := "Prebuilt Lakeport runtime archives"
        status := .fail
        expected := "libComponentEntry2Closure.a + libStd.a (SHA-256 verified)"
        found := "; ".intercalate badArchives.toList
        path := some Toolchain.closureArchive.toString
        remediation := some "lakeport setup --web (or verify .lakeport/toolchain.json sha256 manifest)"
        autoFixable := true
      }
  else
    let cachedManifest := Toolchain.toolchainsDir / "runtime/manifest.json"
    if ← cachedManifest.pathExists then
      items := items.push {
        id := "core.runtime_archives"
        target := "core"
        name := "Prebuilt Lakeport runtime archives"
        status := .ok
        expected := "Prebuilt runtime bundle"
        found := "cached in toolchains/runtime"
        path := some cachedManifest.toString
      }
    else
      items := items.push {
        id := "core.runtime_archives"
        target := "core"
        name := "Prebuilt Lakeport runtime archives"
        status := .missing
        expected := "libComponentEntry2Closure.a + libStd.a"
        found := "not configured"
        remediation := some "lakeport setup --web"
        autoFixable := true
      }

  -- 5. Disk-backed task cache & free space (never /dev/shm)
  try
    let taskDir ← Toolchain.getTaskDir
    let probePath := if ← taskDir.pathExists then taskDir else Toolchain.userHome
    let freeBytes ← Ffi.diskFreeBytes probePath.toString
    let freeGb := freeBytes.toNat / (1024 * 1024 * 1024)
    let lowDisk := freeGb < 2
    items := items.push {
      id := "core.disk_cache"
      target := "core"
      name := "Disk-backed task cache"
      status := if lowDisk then .warn else .ok
      expected := "disk-backed (non-/dev/shm), >= 2 GiB free"
      found := s!"{freeGb} GiB free"
      path := some taskDir.toString
      remediation := if lowDisk then some "Free disk space under cache directory" else none
    }
  catch e =>
    items := items.push {
      id := "core.disk_cache"
      target := "core"
      name := "Disk-backed task cache"
      status := .fail
      expected := "disk-backed (never /dev/shm)"
      found := s!"{e}"
      remediation := some "Unset LAKEPORT_TASK_DIR or point it to a disk-backed path"
    }

  return (items, pinsOk)

private def checkWeb (configExists : Bool) : IO (Array CheckItem × Bool) := do
  let mut items : Array CheckItem := #[]
  let mut pinsOk := true

  -- 1. Pinned EMSDK 3.1.44
  match ← findEmsdkDir with
  | some edir =>
    let emcc := edir / "upstream/emscripten" / Toolchain.batName "emcc"
    let ver := (← runProbe emcc.toString #["--version"]).getD "unknown"
    let matchesPin := strContains ver pinnedEmsdkVersion
    items := items.push {
      id := "web.emsdk"
      target := "web"
      name := s!"Emscripten SDK ({pinnedEmsdkVersion})"
      status := if matchesPin then .ok else .warn
      expected := s!"emcc {pinnedEmsdkVersion}"
      found := ver
      path := some emcc.toString
      remediation := if matchesPin then none else some "lakeport setup --web"
      autoFixable := !matchesPin
    }
  | none =>
    items := items.push {
      id := "web.emsdk"
      target := "web"
      name := s!"Emscripten SDK ({pinnedEmsdkVersion})"
      status := .missing
      expected := s!"emcc {pinnedEmsdkVersion}"
      found := "not found"
      remediation := some "lakeport setup --web"
      autoFixable := true
    }

  -- 2. Prebuilt Web Wasm runtime
  let hasWebrt ← hasConfiguredResource "webrtDir" "LAKEPORT_WEBRT_DIR"
  if hasWebrt || configExists then
    try
      let _ ← Toolchain.checkPins Toolchain.webrtPins "web runtime"
      items := items.push {
        id := "web.runtime"
        target := "web"
        name := "Prebuilt Lakeport Wasm runtime"
        status := .ok
        expected := "libInit.a + libleanrt.a + libuv.a (SHA-256 verified)"
        found := "verified"
        path := some Toolchain.webrtDir.toString
      }
    catch e =>
      pinsOk := false
      items := items.push {
        id := "web.runtime"
        target := "web"
        name := "Prebuilt Lakeport Wasm runtime"
        status := .fail
        expected := "libInit.a + libleanrt.a + libuv.a (SHA-256 verified)"
        found := s!"{e}"
        path := some Toolchain.webrtDir.toString
        remediation := some "lakeport setup --web"
        autoFixable := true
      }
  else
    items := items.push {
      id := "web.runtime"
      target := "web"
      name := "Prebuilt Lakeport Wasm runtime"
      status := .missing
      expected := "libInit.a + libleanrt.a + libuv.a"
      found := "not cached"
      remediation := some "lakeport setup --web"
      autoFixable := true
    }

  -- 3. Standalone Tailwind CSS v4.3.5 CLI
  match ← findTailwindBin with
  | some tw =>
    let ver := (← runProbe tw.toString #["--help"]).getD "installed"
    let matchesPin := strContains ver pinnedTailwindVersion || strContains tw.toString pinnedTailwindVersion
    items := items.push {
      id := "web.tailwind"
      target := "web"
      name := s!"Tailwind CSS CLI (v{pinnedTailwindVersion})"
      status := if matchesPin then .ok else .warn
      expected := s!"tailwindcss v{pinnedTailwindVersion}"
      found := ver
      path := some tw.toString
      remediation := if matchesPin then none else some "lakeport setup --web"
      autoFixable := !matchesPin
    }
  | none =>
    items := items.push {
      id := "web.tailwind"
      target := "web"
      name := s!"Tailwind CSS CLI (v{pinnedTailwindVersion})"
      status := .missing
      expected := s!"tailwindcss v{pinnedTailwindVersion} (standalone binary)"
      found := "not installed"
      remediation := some "lakeport setup --web"
      autoFixable := true
    }

  -- 4. Node.js (required: Emscripten runs node for every emcc invocation)
  match ← findNode with
  | some np =>
    let ver := (← runProbe np.toString #["--version"]).getD "installed"
    items := items.push {
      id := "web.node"
      target := "web"
      name := "Node.js (required by Emscripten)"
      status := .ok
      expected := "node >= 18"
      found := ver
      path := some np.toString
    }
  | none =>
    items := items.push {
      id := "web.node"
      target := "web"
      name := "Node.js (required by Emscripten)"
      status := .missing
      expected := "node >= 18"
      found := "not installed"
      remediation := some "Install Node.js 18+ (e.g. from nodejs.org) and re-run lakeport doctor"
    }

  -- 5. Python 3 (Windows only: emcc.bat / em++.bat run Emscripten's Python driver)
  if System.Platform.isWindows then
    match ← Toolchain.discoverPythonExe with
    | some py =>
      let ver := (← runProbe py.toString #["--version"]).getD "installed"
      items := items.push {
        id := "web.python"
        target := "web"
        name := "Python 3 (required by Emscripten on Windows)"
        status := .ok
        expected := "python >= 3.8"
        found := ver
        path := some py.toString
      }
    | none =>
      items := items.push {
        id := "web.python"
        target := "web"
        name := "Python 3 (required by Emscripten on Windows)"
        status := .missing
        expected := "python >= 3.8"
        found := "not installed"
        remediation := some "Install Python 3 from python.org (\"Add python.exe to PATH\"), or set EMSDK_PYTHON, and re-run lakeport doctor"
      }

  return (items, pinsOk)

private def checkAndroid : IO (Array CheckItem) := do
  let mut items : Array CheckItem := #[]
  match ← Toolchain.discoverJdkHome with
  | some jdkHome =>
    let javacBin := jdkHome / "bin" / Toolchain.exeName "javac"
    let ver := (← runProbe javacBin.toString #["-version"]).getD "detected"
    items := items.push {
      id := "android.jdk"
      target := "android"
      name := "JDK (17+)"
      status := .ok
      expected := "JDK 17+ (JAVA_HOME, java_home, Android Studio JBR, or managed toolchains/jdk-17)"
      found := ver
      path := some jdkHome.toString
    }
  | none =>
    items := items.push {
      id := "android.jdk"
      target := "android"
      name := "JDK (17+)"
      status := .missing
      expected := "JDK 17+ (JAVA_HOME, java_home, Android Studio JBR, or managed toolchains/jdk-17)"
      found := "not found"
      remediation := some "lakeport setup --android"
      autoFixable := true
    }
  let sdkOpt ← findAndroidSdk
  match sdkOpt with
  | none =>
    items := items.push {
      id := "android.sdk"
      target := "android"
      name := "Android SDK"
      status := .missing
      expected := s!"ANDROID_HOME with platforms;android-{pinnedAndroidTargetSdk}, build-tools;{pinnedAndroidBuildTools}, ndk;{pinnedAndroidNdk}"
      found := "not found"
      remediation := some s!"Install Android command-line tools, set ANDROID_HOME, then run:\n  sdkmanager \"platform-tools\" \"platforms;android-{pinnedAndroidTargetSdk}\" \"build-tools;{pinnedAndroidBuildTools}\" \"ndk;{pinnedAndroidNdk}\""
      autoFixable := false
    }
  | some sdk =>
    items := items.push {
      id := "android.sdk"
      target := "android"
      name := "Android SDK"
      status := .ok
      expected := "ANDROID_HOME"
      found := "detected"
      path := some sdk.toString
    }
    let ndkDir := sdk / "ndk" / pinnedAndroidNdk
    let ndkOk ← ndkDir.pathExists
    let platKey ← detectPlatformKey
    let prebuilt ← Toolchain.resolveHostNdkPrebuilt platKey
    let clangPinKey := Toolchain.normPathForCompare (ndkDir / "toolchains/llvm/prebuilt" / prebuilt / "bin" / Toolchain.exeName "clang").toString
    let cfgPath ← Toolchain.resolveToolchainConfigPath
    let hasNdkPins : Bool ← do
      if !(← cfgPath.pathExists) then pure false
      else
        try
          let j ← Toolchain.loadJson cfgPath
          match j.getObjVal? "sha256" with
          | .ok (.obj kvs) =>
            pure (kvs.toArray.any fun (k, v) => Toolchain.normPathForCompare k == clangPinKey && v.getStr?.isOk)
          | _ => pure false
        catch _ => pure false
    items := items.push {
      id := "android.ndk"
      target := "android"
      name := s!"Android NDK ({pinnedAndroidNdk})"
      status := if !ndkOk then .missing else if hasNdkPins then .ok else .missing
      expected := s!"ndk/{pinnedAndroidNdk} (with verified lock sha256 pins in toolchain.json)"
      found := if !ndkOk then "not installed" else if hasNdkPins then s!"{pinnedAndroidNdk} (pins verified)" else s!"{pinnedAndroidNdk} (missing sha256 pins in toolchain.json)"
      path := if ndkOk then some ndkDir.toString else none
      remediation := if ndkOk && hasNdkPins then none else some "lakeport setup --android"
      autoFixable := true
    }
    let btDir := sdk / "build-tools" / pinnedAndroidBuildTools
    let aaptOk ← (btDir / Toolchain.exeName "aapt2").pathExists
    items := items.push {
      id := "android.build_tools"
      target := "android"
      name := s!"Android Build-Tools ({pinnedAndroidBuildTools})"
      status := if aaptOk then .ok else .missing
      expected := s!"build-tools/{pinnedAndroidBuildTools} (aapt2, d8, apksigner)"
      found := if aaptOk then pinnedAndroidBuildTools else "not installed"
      path := if aaptOk then some btDir.toString else none
      remediation := if aaptOk then none else some s!"sdkmanager \"build-tools;{pinnedAndroidBuildTools}\""
    }
    let apiXml := sdk / s!"platforms/android-{pinnedAndroidTargetSdk}/data/api-versions.xml"
    let platOk ← apiXml.pathExists
    items := items.push {
      id := "android.platform"
      target := "android"
      name := s!"Android Platform API {pinnedAndroidTargetSdk}"
      status := if platOk then .ok else .missing
      expected := s!"platforms/android-{pinnedAndroidTargetSdk}"
      found := if platOk then s!"android-{pinnedAndroidTargetSdk}" else "not installed"
      path := if platOk then some apiXml.toString else none
      remediation := if platOk then none else some s!"sdkmanager \"platforms;android-{pinnedAndroidTargetSdk}\""
    }
    let adbPath := sdk / "platform-tools" / Toolchain.exeName "adb"
    let adbOk ← adbPath.pathExists
    items := items.push {
      id := "android.adb"
      target := "android"
      name := "Android Platform-Tools (adb)"
      status := if adbOk then .ok else .warn
      expected := "adb"
      found := if adbOk then "installed" else "not found"
      path := if adbOk then some adbPath.toString else none
      remediation := if adbOk then none else some "sdkmanager \"platform-tools\""
    }
    let rtManifest := Toolchain.toolchainsDir / "runtime/manifest.json"
    if ← rtManifest.pathExists then
      try
        let mj ← Toolchain.loadJson rtManifest
        if (mj.getObjValAs? String "schema").toOption == some "lakeport.runtime-bundle/2" &&
            !(← (Toolchain.toolchainsDir / "runtime/android").pathExists) then
          items := items.push {
            id := "android.runtime_bundle"
            target := "android"
            name := "Prebuilt Lakeport Android runtime"
            status := .warn
            expected := "lakeport.runtime-bundle/3 with android/<abi>/ archives"
            found := "unsupported on lakeport.runtime-bundle/2 (lacks android/)"
            path := some rtManifest.toString
            remediation := some "Install a lakeport.runtime-bundle/3 bundle via `lakeport setup --web --android`"
          }
      catch _ => pure ()
  return items

private def checkIos (hostOs : String) : IO (Array CheckItem) := do
  if hostOs != "darwin" then
    return #[{
      id := "ios.host"
      target := "ios"
      name := "macOS + Xcode iOS SDK"
      status := .osRequired
      expected := s!"macOS host with Xcode 15+ and iOS {pinnedIosMinVersion}+ SDK"
      found := s!"unsupported host OS ({hostOs})"
      remediation := some "Build iOS targets on macOS with Xcode 15+ (`xcode-select --install && xcodebuild -downloadPlatform iOS`), or use a linked macOS build host"
    }]
  let mut items : Array CheckItem := #[]
  match ← runProbe "xcodebuild" #["-version"] with
  | some v =>
    items := items.push {
      id := "ios.xcode"
      target := "ios"
      name := "Xcode"
      status := .ok
      expected := "Xcode 15+"
      found := v
    }
  | none =>
    items := items.push {
      id := "ios.xcode"
      target := "ios"
      name := "Xcode"
      status := .osRequired
      expected := "Xcode 15+"
      found := "not installed"
      remediation := some "Install Xcode from the Mac App Store, then run `sudo xcode-select -s /Applications/Xcode.app/Contents/Developer`"
    }
  match ← runProbe "xcrun" #["--sdk", "iphonesimulator", "--show-sdk-path"] with
  | some sdkPath =>
    items := items.push {
      id := "ios.sim_sdk"
      target := "ios"
      name := s!"iOS Simulator SDK (>= {pinnedIosMinVersion})"
      status := .ok
      expected := s!"iphonesimulator SDK >= {pinnedIosMinVersion}"
      found := "available"
      path := some sdkPath
    }
  | none =>
    items := items.push {
      id := "ios.sim_sdk"
      target := "ios"
      name := s!"iOS Simulator SDK (>= {pinnedIosMinVersion})"
      status := .osRequired
      expected := s!"iphonesimulator SDK >= {pinnedIosMinVersion}"
      found := "not installed"
      remediation := some "xcodebuild -downloadPlatform iOS"
    }
  return items

private def checkDesktop (hostOs : String) : IO (Array CheckItem) := do
  match hostOs with
  | "linux" =>
    let mut items : Array CheckItem := #[]
    match ← findInPath "pkg-config" with
    | none =>
      items := items.push {
        id := "desktop.linux_gtk4"
        target := "desktop"
        name := "Linux GTK4 / Pango / Cairo dev headers"
        status := .missing
        expected := "pkg-config + gtk4 >= 4.10 + pango + cairo"
        found := "pkg-config not found"
        remediation := some "sudo apt-get install -y build-essential pkg-config libgtk-4-dev libpango1.0-dev libcairo2-dev"
      }
    | some pc =>
      for (libId, pkgName, label) in #[
        ("desktop.linux_gtk4", "gtk4", "GTK 4 development headers"),
        ("desktop.linux_pango", "pango", "Pango development headers"),
        ("desktop.linux_cairo", "cairo", "Cairo development headers")
      ] do
        match ← runProbe pc.toString #["--modversion", pkgName] with
        | some v =>
          items := items.push {
            id := libId
            target := "desktop"
            name := label
            status := .ok
            expected := pkgName
            found := v
          }
        | none =>
          items := items.push {
            id := libId
            target := "desktop"
            name := label
            status := .missing
            expected := pkgName
            found := "not installed"
            remediation := some "sudo apt-get install -y build-essential pkg-config libgtk-4-dev libpango1.0-dev libcairo2-dev"
          }
    return items
  | "darwin" =>
    let swiftVer ← runProbe "swiftc" #["--version"]
    return #[{
      id := "desktop.macos_swift"
      target := "desktop"
      name := "macOS Swift / AppKit SDK"
      status := if swiftVer.isSome then .ok else .osRequired
      expected := "Xcode Command Line Tools (swiftc + AppKit)"
      found := swiftVer.getD "not installed"
      remediation := if swiftVer.isSome then none else some "xcode-select --install"
    }]
  | _ =>
    let mut items : Array CheckItem := #[]
    match ← Toolchain.discoverWindowsToolchain with
    | .ok winTc =>
      items := items.push {
        id := "desktop.windows_msvc"
        target := "desktop"
        name := "Visual Studio Build Tools (MSVC x64)"
        status := .ok
        expected := "MSVC cl.exe + dumpbin.exe + VC CRT"
        found := s!"MSVC {winTc.msvcVersion} ({winTc.vsRoot})"
        path := some winTc.clExe.toString
      }
      items := items.push {
        id := "desktop.windows_sdk"
        target := "desktop"
        name := "Windows 10/11 SDK (Direct2D / DirectWrite / UCRT)"
        status := .ok
        expected := "Windows Kits 10 Include + Lib + d2d1.lib"
        found := s!"Windows SDK {winTc.sdkVersion}"
        path := some winTc.sdkRoot.toString
      }
      items := items.push {
        id := "desktop.windows_signtool"
        target := "desktop"
        name := "Windows Code Signing (signtool.exe)"
        status := if winTc.signtoolExe.isSome then .ok else .warn
        expected := "signtool.exe from Windows SDK (required for --release / --distribute)"
        found := match winTc.signtoolExe with | some p => s!"available ({p})" | none => "not found in Windows SDK bin/"
        path := winTc.signtoolExe.map (·.toString)
        remediation := if winTc.signtoolExe.isSome then none else some "Install Windows SDK Signing Tools component in Visual Studio Installer"
      }
      items := items.push {
        id := "desktop.windows_crt_redist"
        target := "desktop"
        name := "MSVC CRT Redistributables"
        status := if winTc.redistCrtDir.isSome then .ok else .warn
        expected := "VC/Redist/MSVC/*/x64/Microsoft.VC*.CRT"
        found := match winTc.redistCrtDir with | some p => p.toString | none => "not found"
        path := winTc.redistCrtDir.map (·.toString)
        remediation := if winTc.redistCrtDir.isSome then none else some "Install 'C++ ATL/MFC/Redistributable' or 'Desktop development with C++' redistributables in Visual Studio Installer"
      }
    | .error err =>
      items := items.push {
        id := "desktop.windows_sdk"
        target := "desktop"
        name := "Windows MSVC / Direct2D SDK"
        status := .osRequired
        expected := "Visual Studio Build Tools (MSVC x64) + Windows 10/11 SDK"
        found := err
        remediation := some "Install Visual Studio Build Tools with 'Desktop development with C++' workload and Windows 10/11 SDK"
      }
    match ← Toolchain.resolveWindowsClosureRoot with
    | some winClosureDir =>
      let hasArchive ← (winClosureDir / "libComponentEntry2Closure.a").pathExists
      let hasReceipt ← (winClosureDir / "receipt.json").pathExists
      items := items.push {
        id := "desktop.windows_closure"
        target := "desktop"
        name := "Prebuilt Windows COFF framework closure"
        status := if hasArchive && hasReceipt then .ok else .missing
        expected := "windows/x64/libComponentEntry2Closure.a + receipt.json"
        found := if hasArchive && hasReceipt then "installed" else "incomplete"
        path := some winClosureDir.toString
        remediation := if hasArchive && hasReceipt then none else some "lakeport setup --web"
        autoFixable := !(hasArchive && hasReceipt)
      }
    | none =>
      items := items.push {
        id := "desktop.windows_closure"
        target := "desktop"
        name := "Prebuilt Windows COFF framework closure"
        status := .missing
        expected := "windows/x64/libComponentEntry2Closure.a + receipt.json"
        found := "not cached"
        remediation := some "lakeport setup --web"
        autoFixable := true
      }
    return items

/-! ## Report Assembly & Formatting -/

private def summarizeTarget (t : String) (checks : Array CheckItem) : TargetSummary :=
  let mine := checks.filter (·.target == t)
  let fails := (mine.filter (·.status == .fail)).size
  let missing := (mine.filter (·.status == .missing)).size
  let warns := (mine.filter (·.status == .warn)).size
  let osReq := (mine.filter (·.status == .osRequired)).size
  let (st, ready) :=
    if fails > 0 then ("failed", false)
    else if osReq > 0 then ("os_required", false)
    else if missing > 0 then ("missing", false)
    else if warns > 0 then ("ready_with_warnings", true)
    else ("ready", true)
  { target := t, status := st, ready := ready, missingCount := missing, failCount := fails, warnCount := warns, osRequiredCount := osReq }

def runChecks (selectedTargets : Array String := #["web", "android", "ios", "desktop"]) : IO DoctorReport := do
  let hostOs ← detectHostOs
  let hostArch ← detectHostArch
  let platformKey := s!"{hostOs}-{hostArch}"
  let cfgPath ← Toolchain.resolveToolchainConfigPath
  let cfgExists ← cfgPath.pathExists

  let (coreItems, corePinsOk) ← checkCore hostOs cfgExists
  let mut checks := coreItems
  let mut pinsOk := corePinsOk
  let mut targetNames : Array String := #["core"]

  if selectedTargets.contains "web" then
    let (webItems, webPinsOk) ← checkWeb cfgExists
    checks := checks ++ webItems
    pinsOk := pinsOk && webPinsOk
    targetNames := targetNames.push "web"
  if selectedTargets.contains "android" then
    checks := checks ++ (← checkAndroid)
    targetNames := targetNames.push "android"
  if selectedTargets.contains "ios" then
    checks := checks ++ (← checkIos hostOs)
    targetNames := targetNames.push "ios"
  if selectedTargets.contains "desktop" then
    checks := checks ++ (← checkDesktop hostOs)
    targetNames := targetNames.push "desktop"

  let summaries := targetNames.map (fun t => summarizeTarget t checks)
  return {
    hostOs
    hostArch
    platformKey
    lakeportHome := Toolchain.lakeportHome.toString
    toolchainsDir := Toolchain.toolchainsDir.toString
    configPath := cfgPath.toString
    configExists := cfgExists
    pinsVerified := pinsOk && cfgExists
    checks
    targets := summaries
  }

def reportToJson (r : DoctorReport) : Lean.Json :=
  let coreOk := (r.targets.find? (·.target == "core")).map (·.ready) |>.getD false
  let anyFail := r.checks.any (·.status == .fail)
  Lean.Json.mkObj [
    ("schema", .str "lakeport.doctor/2"),
    ("ok", .bool (coreOk && !anyFail)),
    ("pinsVerified", .bool r.pinsVerified),
    ("host", Lean.Json.mkObj [
      ("os", .str r.hostOs),
      ("arch", .str r.hostArch),
      ("platform", .str r.platformKey)
    ]),
    ("paths", Lean.Json.mkObj [
      ("lakeportHome", .str r.lakeportHome),
      ("toolchainsDir", .str r.toolchainsDir),
      ("toolchainConfig", .str r.configPath),
      ("toolchainConfigExists", .bool r.configExists)
    ]),
    ("pins", Lean.Json.mkObj [
      ("lean", .str pinnedLeanVersion),
      ("leanToolchain", .str pinnedLeanToolchain),
      ("emsdk", .str pinnedEmsdkVersion),
      ("tailwind", .str pinnedTailwindVersion),
      ("androidNdk", .str pinnedAndroidNdk),
      ("androidBuildTools", .str pinnedAndroidBuildTools),
      ("androidTargetSdk", .num pinnedAndroidTargetSdk),
      ("iosMinVersion", .str pinnedIosMinVersion)
    ]),
    ("targets", .arr (r.targets.map TargetSummary.toJson)),
    ("checks", .arr (r.checks.map CheckItem.toJson))
  ]

def printHumanReport (r : DoctorReport) : IO Unit := do
  IO.println s!"Lakeport Doctor ({r.platformKey})"
  IO.println s!"  Home:       {r.lakeportHome}"
  IO.println s!"  Toolchains: {r.toolchainsDir}"
  IO.println s!"  Pins:       Lean {pinnedLeanVersion} | EMSDK {pinnedEmsdkVersion} | Tailwind v{pinnedTailwindVersion}"
  IO.println ""
  for t in r.targets do
    let header := s!"Target: {t.target} ({t.status})"
    IO.println header
    for c in r.checks do
      if c.target == t.target then
        let pathNote := match c.path with | some p => s!" ({p})" | none => ""
        IO.println s!"  {c.status.badge} {c.name}: {c.found}{pathNote}"
        if c.status != .ok then
          IO.println s!"            expected: {c.expected}"
          if let some rem := c.remediation then
            IO.println s!"            fix:      {rem}"
    IO.println ""
  if r.pinsVerified then
    IO.println "Current toolchain binaries and configured archives verified (historical replay excluded)."
  let fixable := r.checks.filter (fun c => c.autoFixable && c.status != .ok)
  if !fixable.isEmpty then
    IO.println s!"Tip: {fixable.size} issue(s) can be bootstrapped automatically with: lakeport doctor --fix (or lakeport setup)"

def doctorUsageText : String :=
  "Check Lakeport toolchain pins, prebuilt runtimes, and per-target SDK readiness\n\n" ++
  "Usage:\n" ++
  "  lakeport doctor [options]\n\n" ++
  "Options:\n" ++
  "  --target <web|android|ios|desktop|all>  Check core + specified target(s) (default: all)\n" ++
  "  --json                                  Output machine-readable JSON report\n" ++
  "  --fix                                   Bootstrap missing auto-fixable toolchains via `lakeport setup`\n" ++
  "  --strict                                Exit non-zero if any requested target has missing or warned checks\n" ++
  "  --help, -h                              Show this help message\n"

end LakeportCli.Doctor
