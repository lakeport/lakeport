import Lean.Data.Json
import LakeportCli.Ffi
import LakeportCli.Types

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
  if let some profile := ((← IO.getEnv "USERPROFILE").map strTrim).filter (!·.isEmpty) then
    return System.FilePath.mk profile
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

def releaseInputsCacheDir : System.FilePath := cacheHome / "lakeport/release-inputs"

def exeName (base : String) : String :=
  if System.Platform.isWindows then
    if base.toLower.endsWith ".exe" then base else base ++ ".exe"
  else base

def batName (base : String) : String :=
  if System.Platform.isWindows then
    if base.toLower.endsWith ".bat" then base else base ++ ".bat"
  else base

def cmdName (base : String) : String :=
  if System.Platform.isWindows then
    if base.toLower.endsWith ".cmd" then base else base ++ ".cmd"
  else base

def pathSep : String :=
  if System.Platform.isWindows then ";" else ":"

def normSlashes (s : String) : String :=
  s.replace "\\" "/"

def normPathForCompare (s : String) : String :=
  let slash := normSlashes s
  if System.Platform.isWindows then slash.toLower else slash

/-- On Windows, `.bat`/`.cmd` wrappers cannot be executed directly by `CreateProcess`;
    route them through `cmd.exe /c` with backslash-normalized script paths.
    On POSIX, return `(cmd, args)` unchanged. -/
def spawnSpec (cmd : String) (args : Array String) : String × Array String :=
  if System.Platform.isWindows then
    let lo := cmd.toLower
    if lo.endsWith ".bat" || lo.endsWith ".cmd" then
      ("cmd.exe", #["/c", cmd.replace "/" "\\"] ++ args)
    else
      (cmd, args)
  else
    (cmd, args)

/-- Discover a real `python.exe` on Windows (skipping the WindowsApps Store stub) so
    Emscripten's `emcc.bat` / `em++.bat` work under minimal `env -i` PATHs. -/
def discoverPythonExe : IO (Option System.FilePath) := do
  if !System.Platform.isWindows then return none
  if let some p ← IO.getEnv "EMSDK_PYTHON" then
    let t := strTrim p
    if !t.isEmpty && (← (System.FilePath.mk t).pathExists) then
      return some (System.FilePath.mk t)
  if let some pathEnv ← IO.getEnv "PATH" then
    for dir in pathEnv.splitOn ";" do
      let td := strTrim dir
      if td.isEmpty || (td.toLower.splitOn "windowsapps").length > 1 then continue
      for name in #["python.exe", "python3.exe"] do
        let cand := System.FilePath.mk td / name
        if ← cand.pathExists then return some cand
  let mut roots : Array System.FilePath := #[System.FilePath.mk "C:\\Program Files", System.FilePath.mk "C:\\"]
  if let some pf ← IO.getEnv "ProgramFiles" then
    if !(strTrim pf).isEmpty then roots := roots.push (System.FilePath.mk (strTrim pf))
  if let some la ← IO.getEnv "LOCALAPPDATA" then
    if !(strTrim la).isEmpty then roots := roots.push (System.FilePath.mk (strTrim la) / "Programs/Python")
  for root in roots do
    if ← root.pathExists then
      try
        let entries ← root.readDir
        let sorted := entries.qsort fun a b => a.fileName > b.fileName
        for e in sorted do
          if e.fileName.toLower.startsWith "python3" then
            let cand := e.path / "python.exe"
            if ← cand.pathExists then return some cand
      catch _ => pure ()
  return none

def detectHostOsKey : IO String := do
  if System.Platform.isWindows then
    return "win32"
  if let some osEnv ← IO.getEnv "OS" then
    if (osEnv.toLower.splitOn "windows").length > 1 then
      return "win32"
  try
    let out ← IO.Process.output { cmd := "uname", args := #["-s"] }
    if out.exitCode == 0 then
      let lo := (strTrim out.stdout).toLower
      if (lo.splitOn "darwin").length > 1 then return "darwin"
      if (lo.splitOn "linux").length > 1 then return "linux"
      if (lo.splitOn "mingw").length > 1 || (lo.splitOn "msys").length > 1 || (lo.splitOn "cygwin").length > 1 then
        return "win32"
      return lo
  catch _ => pure ()
  return "linux"

def detectHostArchKey : IO String := do
  if System.Platform.isWindows then
    if let some pa ← IO.getEnv "PROCESSOR_ARCHITECTURE" then
      let lo := (strTrim pa).toLower
      if lo == "amd64" || lo == "x86_64" then return "x64"
      if lo == "arm64" || lo == "aarch64" then return "arm64"
    return "x64"
  try
    let out ← IO.Process.output { cmd := "uname", args := #["-m"] }
    if out.exitCode == 0 then
      let lo := (strTrim out.stdout).toLower
      if lo == "x86_64" || lo == "amd64" then return "x64"
      if lo == "aarch64" || lo == "arm64" then return "arm64"
      return lo
  catch _ => pure ()
  return "x64"

def detectHostPlatformKey : IO String := do
  let os ← detectHostOsKey
  let arch ← detectHostArchKey
  pure s!"{os}-{arch}"

def defaultNdkPrebuiltForPlatform (platformKey : String) : String :=
  if platformKey.startsWith "darwin" then "darwin-x86_64"
  else if platformKey.startsWith "win32" || platformKey.startsWith "windows" then "windows-x86_64"
  else "linux-x86_64"

/-- Android SDK discovery candidates in canonical priority order:
    ANDROID_HOME, ANDROID_SDK_ROOT, ~/Android/Sdk, ~/Library/Android/sdk, %LOCALAPPDATA%/Android/Sdk. -/
def discoverAndroidSdkCandidates : IO (Array System.FilePath) := do
  let mut cands : Array System.FilePath := #[]
  let pushUnique (arr : Array System.FilePath) (p : System.FilePath) : Array System.FilePath :=
    if arr.contains p then arr else arr.push p
  for envKey in #["ANDROID_HOME", "ANDROID_SDK_ROOT"] do
    if let some v := ((← IO.getEnv envKey).map strTrim).filter (!·.isEmpty) then
      cands := pushUnique cands (System.FilePath.mk v)
  cands := pushUnique cands (userHome / "Android/Sdk")
  cands := pushUnique cands (userHome / "Library/Android/sdk")
  if let some lad := ((← IO.getEnv "LOCALAPPDATA").map strTrim).filter (!·.isEmpty) then
    cands := pushUnique cands (System.FilePath.mk lad / "Android/Sdk")
  return cands

def discoverAndroidSdk : IO (Option System.FilePath) := do
  for c in ← discoverAndroidSdkCandidates do
    if ← c.pathExists then
      return some c
  return none

private def jdkHomeHasJavac (home : System.FilePath) : IO Bool := do
  if ← (home / "bin/javac").pathExists then return true
  if ← (home / "bin/javac.exe").pathExists then return true
  return false

/-- Resolve a usable JDK home directory from a candidate root (handling macOS `.jdk/Contents/Home`). -/
def normalizeJdkHomeCandidate (cand : System.FilePath) : IO (Option System.FilePath) := do
  if ← jdkHomeHasJavac cand then
    return some cand
  let macHome := cand / "Contents/Home"
  if ← jdkHomeHasJavac macHome then
    return some macHome
  return none

/-- Discover JDK 17+ home directory in canonical priority order:
    1. `JAVA_HOME`
    2. `/usr/libexec/java_home -v 17+` (macOS only)
    3. Android Studio JBR paths (macOS / Linux / Windows)
    4. Managed JDK under `toolchains/jdk-17` -/
def discoverJdkHomeUsing
    (javaHomeEnv : Option String)
    (hostOs : String)
    (homeDir tcDir : System.FilePath)
    (probeMacJavaHome : Bool := true) : IO (Option System.FilePath) := do
  if let some jh := javaHomeEnv.map strTrim |>.filter (!·.isEmpty) then
    if let some valid ← normalizeJdkHomeCandidate (System.FilePath.mk jh) then
      return some valid

  if hostOs == "darwin" && probeMacJavaHome then
    let jhBin := System.FilePath.mk "/usr/libexec/java_home"
    if ← jhBin.pathExists then
      try
        let out ← IO.Process.output { cmd := jhBin.toString, args := #["-v", "17+"] }
        if out.exitCode == 0 then
          let p := strTrim out.stdout
          if !p.isEmpty then
            if let some valid ← normalizeJdkHomeCandidate (System.FilePath.mk p) then
              return some valid
      catch _ => pure ()

  let jbrCandidates : Array System.FilePath :=
    if hostOs == "darwin" then #[
      "/Applications/Android Studio.app/Contents/jbr/Contents/Home",
      homeDir / "Applications/Android Studio.app/Contents/jbr/Contents/Home",
      "/Applications/Android Studio.app/Contents/jre/Contents/Home"
    ] else if hostOs == "win32" then #[
      "C:/Program Files/Android/Android Studio/jbr",
      "C:/Program Files/Android/Android Studio/jre"
    ] else #[
      "/opt/android-studio/jbr",
      "/usr/local/android-studio/jbr",
      homeDir / "android-studio/jbr",
      homeDir / ".local/share/JetBrains/Toolbox/apps/android-studio/jbr"
    ]
  for cand in jbrCandidates do
    if let some valid ← normalizeJdkHomeCandidate cand then
      return some valid

  -- Managed JDK under LAKEPORT_HOME/toolchains/jdk-17
  if let some valid ← normalizeJdkHomeCandidate (tcDir / "jdk-17") then
    return some valid
  return none

def discoverJdkHome : IO (Option System.FilePath) := do
  let envJh ← IO.getEnv "JAVA_HOME"
  let hostOs ← detectHostOsKey
  discoverJdkHomeUsing envJh hostOs userHome toolchainsDir true

def discoverJdkTool (toolName : String) : IO (Option System.FilePath) := do
  let some jh ← discoverJdkHome | return none
  let p := jh / "bin" / toolName
  if ← p.pathExists then return some p
  let pExe := jh / "bin" / (toolName ++ ".exe")
  if ← pExe.pathExists then return some pExe
  return none

def jdkEnvOverrides : IO (Array (String × Option String)) := do
  let some jh ← discoverJdkHome | return #[]
  let curPath := (← IO.getEnv "PATH").getD "/usr/local/bin:/usr/bin:/bin"
  let binDir := (jh / "bin").toString
  let sep := if System.Platform.isWindows then ";" else ":"
  let newPath := if curPath.isEmpty then binDir else binDir ++ sep ++ curPath
  return #[("JAVA_HOME", some jh.toString), ("PATH", some newPath)]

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

/-- Resolve the Apple runtime bundle root (`<runtime>/apple` or `LAKEPORT_APPLE_RUNTIME_DIR`). -/
def resolveAppleRuntimeRoot : IO (Option System.FilePath) := do
  if let some p := ((← IO.getEnv "LAKEPORT_APPLE_RUNTIME_DIR").map strTrim).filter (!·.isEmpty) then
    let fp := System.FilePath.mk p
    if ← fp.pathExists then return some fp
  let tcCfgApple : Option System.FilePath :=
    match config.resources.getObjValAs? String "appleRuntimeDir" with
    | .ok p => if (strTrim p).isEmpty then none else some (System.FilePath.mk (strTrim p))
    | .error _ => none
  if let some fp := tcCfgApple then
    if ← fp.pathExists then return some fp
  let managedApple := toolchainsDir / "runtime/apple"
  if ← managedApple.pathExists then
    return some managedApple
  return none

/-- Resolve the Windows COFF closure root (`<runtime>/windows/x64` or `LAKEPORT_WINDOWS_CLOSURE_DIR`). -/
def resolveWindowsClosureRoot : IO (Option System.FilePath) := do
  if let some p := ((← IO.getEnv "LAKEPORT_WINDOWS_CLOSURE_DIR").map strTrim).filter (!·.isEmpty) then
    let fp := System.FilePath.mk p
    if ← fp.pathExists then return some fp
  let tcCfgWin : Option System.FilePath :=
    match config.resources.getObjValAs? String "windowsClosureDir" with
    | .ok p => if (strTrim p).isEmpty then none else some (System.FilePath.mk (strTrim p))
    | .error _ => none
  if let some fp := tcCfgWin then
    if ← fp.pathExists then return some fp
  let managedWin := toolchainsDir / "runtime/windows/x64"
  if ← managedWin.pathExists then
    return some managedWin
  return none

/-- Dynamically discovered Visual Studio BuildTools (MSVC) and Windows 10/11 SDK layout. -/
structure WindowsToolchainInfo where
  vsRoot : System.FilePath
  msvcVersion : String
  msvcDir : System.FilePath
  msvcInclude : System.FilePath
  msvcLibX64 : System.FilePath
  clExe : System.FilePath
  dumpbinExe : System.FilePath
  redistCrtDir : Option System.FilePath := none
  sdkRoot : System.FilePath
  sdkVersion : String
  sdkUcrtInclude : System.FilePath
  sdkUmInclude : System.FilePath
  sdkSharedInclude : System.FilePath
  sdkUcrtLibX64 : System.FilePath
  sdkUmLibX64 : System.FilePath
  signtoolExe : Option System.FilePath := none
  deriving Repr, Inhabited

private def parseDottedVersion (s : String) : Array Nat :=
  (s.splitOn ".").toArray.filterMap fun p => p.toNat?

private def dottedVersionGt (a b : String) : Bool := Id.run do
  let pa := parseDottedVersion a
  let pb := parseDottedVersion b
  let n := max pa.size pb.size
  for i in [0:n] do
    let va := pa[i]?.getD 0
    let vb := pb[i]?.getD 0
    if va != vb then return va > vb
  return a > b

/-- Dynamically discover Visual Studio BuildTools (MSVC `cl.exe`/`dumpbin.exe`/CRT redist) and
    Windows 10/11 SDK (`ucrt`/`um`/`shared` + `signtool.exe`) with zero hardcoded version strings. -/
def discoverWindowsToolchain : IO (Except String WindowsToolchainInfo) := do
  let pf86 := ((← IO.getEnv "ProgramFiles(x86)").map strTrim).filter (!·.isEmpty)
    |>.getD "C:/Program Files (x86)"
  let pf := ((← IO.getEnv "ProgramFiles").map strTrim).filter (!·.isEmpty)
    |>.getD "C:/Program Files"

  -- 1. Locate VS / BuildTools root via VCToolsInstallDir, vswhere.exe, or standard install dirs
  let mut vsRootOpt : Option System.FilePath := none
  let mut msvcDirOpt : Option System.FilePath := none

  if let some vcTools := ((← IO.getEnv "VCToolsInstallDir").map strTrim).filter (!·.isEmpty) then
    let p := System.FilePath.mk vcTools
    if ← (p / "bin/Hostx64/x64/cl.exe").pathExists then
      msvcDirOpt := some p
      if let some p1 := p.parent then
        if let some p2 := p1.parent then
          if let some p3 := p2.parent then
            if let some p4 := p3.parent then
              vsRootOpt := some p4

  if vsRootOpt.isNone then
    let vswhere := System.FilePath.mk pf86 / "Microsoft Visual Studio/Installer/vswhere.exe"
    if ← vswhere.pathExists then
      try
        let r ← IO.Process.output {
          cmd := vswhere.toString
          args := #["-latest", "-products", "*", "-requires", "Microsoft.VisualStudio.Component.VC.Tools.x86.x64", "-property", "installationPath"]
        }
        if r.exitCode == 0 then
          let p := strTrim r.stdout
          if !p.isEmpty && (← (System.FilePath.mk p / "VC/Tools/MSVC").pathExists) then
            vsRootOpt := some (System.FilePath.mk p)
        if vsRootOpt.isNone then
          let r2 ← IO.Process.output {
            cmd := vswhere.toString
            args := #["-latest", "-products", "*", "-property", "installationPath"]
          }
          if r2.exitCode == 0 then
            let p := strTrim r2.stdout
            if !p.isEmpty && (← (System.FilePath.mk p / "VC/Tools/MSVC").pathExists) then
              vsRootOpt := some (System.FilePath.mk p)
      catch _ => pure ()

  if vsRootOpt.isNone then
    let cands : Array System.FilePath := #[
      "C:/BuildTools",
      System.FilePath.mk pf / "Microsoft Visual Studio/2022/BuildTools",
      System.FilePath.mk pf / "Microsoft Visual Studio/2022/Community",
      System.FilePath.mk pf / "Microsoft Visual Studio/2022/Professional",
      System.FilePath.mk pf / "Microsoft Visual Studio/2022/Enterprise",
      System.FilePath.mk pf86 / "Microsoft Visual Studio/2022/BuildTools"
    ]
    for c in cands do
      if ← (c / "VC/Tools/MSVC").pathExists then
        vsRootOpt := some c
        break

  let some vsRoot := vsRootOpt
    | return .error "Visual Studio BuildTools (VC/Tools/MSVC) not found. Install Visual Studio Build Tools with the 'Desktop development with C++' workload (winget install Microsoft.VisualStudio.2022.BuildTools --override \"--quiet --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended\")."

  -- 2. Pick latest installed MSVC toolset version under <vsRoot>/VC/Tools/MSVC
  let mut msvcVer := ""
  let msvcDir ← match msvcDirOpt with
    | some d =>
      msvcVer := d.fileName.getD "unknown"
      pure d
    | none =>
      let msvcBase := vsRoot / "VC/Tools/MSVC"
      let mut best : Option (String × System.FilePath) := none
      if ← msvcBase.isDir then
        for e in ← msvcBase.readDir do
          let d := e.path
          if (← (d / "bin/Hostx64/x64/cl.exe").pathExists) && (← (d / "include").pathExists) && (← (d / "lib/x64").pathExists) then
            let v := e.fileName
            match best with
            | none => best := some (v, d)
            | some (bv, _) => if dottedVersionGt v bv then best := some (v, d)
      match best with
      | some (v, d) => msvcVer := v; pure d
      | none => return .error s!"No x64 MSVC toolset (cl.exe + include + lib/x64) found under {msvcBase}. Install the 'MSVC v143 - VS 2022 C++ x64/x86 build tools' component."

  let clExe := msvcDir / "bin/Hostx64/x64/cl.exe"
  let dumpbinExe := msvcDir / "bin/Hostx64/x64/dumpbin.exe"
  if !(← dumpbinExe.pathExists) then
    return .error s!"dumpbin.exe not found at {dumpbinExe}"

  -- 3. Discover VC CRT redistributable directory under <vsRoot>/VC/Redist/MSVC/*/x64/Microsoft.VC*.CRT
  let mut redistOpt : Option System.FilePath := none
  let redistBase := vsRoot / "VC/Redist/MSVC"
  if ← redistBase.isDir then
    let mut bestRedist : Option (String × System.FilePath) := none
    for e in ← redistBase.readDir do
      let x64Dir := e.path / "x64"
      if ← x64Dir.isDir then
        for sub in ← x64Dir.readDir do
          if sub.fileName.startsWith "Microsoft.VC" && sub.fileName.endsWith ".CRT" then
            if ← sub.path.isDir then
              let v := e.fileName
              match bestRedist with
              | none => bestRedist := some (v, sub.path)
              | some (bv, _) => if dottedVersionGt v bv then bestRedist := some (v, sub.path)
    redistOpt := bestRedist.map (·.2)

  -- 4. Discover Windows 10/11 SDK root and latest complete version
  let sdkRoot : System.FilePath :=
    match ((← IO.getEnv "WindowsSdkDir").map strTrim).filter (!·.isEmpty) with
    | some p => System.FilePath.mk p
    | none => System.FilePath.mk pf86 / "Windows Kits/10"
  let incBase := sdkRoot / "Include"
  let libBase := sdkRoot / "Lib"
  if !(← incBase.isDir) || !(← libBase.isDir) then
    return .error s!"Windows 10/11 SDK not found under {sdkRoot}. Install the Windows 10/11 SDK component in Visual Studio Installer."

  let mut bestSdk : Option String := none
  for e in ← incBase.readDir do
    let v := e.fileName
    let okInc := (← (incBase / v / "ucrt").isDir) && (← (incBase / v / "um").isDir) && (← (incBase / v / "shared").isDir)
    let okLib := (← (libBase / v / "ucrt/x64").isDir) && (← (libBase / v / "um/x64/d2d1.lib").pathExists)
    if okInc && okLib then
      match bestSdk with
      | none => bestSdk := some v
      | some bv => if dottedVersionGt v bv then bestSdk := some v

  let some sdkVer := bestSdk
    | return .error s!"No complete Windows 10/11 SDK (Include/ucrt+um+shared + Lib/ucrt+um/x64/d2d1.lib) found under {sdkRoot}."

  -- 5. Discover signtool.exe (prefer matching SDK version, else latest installed bin/<ver>/x64/signtool.exe)
  let mut signtoolOpt : Option System.FilePath := none
  let matchSign := sdkRoot / "bin" / sdkVer / "x64/signtool.exe"
  if ← matchSign.pathExists then
    signtoolOpt := some matchSign
  else if ← (sdkRoot / "bin").isDir then
    let mut bestSign : Option (String × System.FilePath) := none
    for e in ← (sdkRoot / "bin").readDir do
      let cand := e.path / "x64/signtool.exe"
      if ← cand.pathExists then
        let v := e.fileName
        match bestSign with
        | none => bestSign := some (v, cand)
        | some (bv, _) => if dottedVersionGt v bv then bestSign := some (v, cand)
    signtoolOpt := bestSign.map (·.2)
  if signtoolOpt.isNone then
    let flatSign := sdkRoot / "bin/x64/signtool.exe"
    if ← flatSign.pathExists then
      signtoolOpt := some flatSign

  return .ok {
    vsRoot
    msvcVersion := msvcVer
    msvcDir
    msvcInclude := msvcDir / "include"
    msvcLibX64 := msvcDir / "lib/x64"
    clExe
    dumpbinExe
    redistCrtDir := redistOpt
    sdkRoot
    sdkVersion := sdkVer
    sdkUcrtInclude := incBase / sdkVer / "ucrt"
    sdkUmInclude := incBase / sdkVer / "um"
    sdkSharedInclude := incBase / sdkVer / "shared"
    sdkUcrtLibX64 := libBase / sdkVer / "ucrt/x64"
    sdkUmLibX64 := libBase / sdkVer / "um/x64"
    signtoolExe := signtoolOpt
  }

initialize leanTcDir : System.FilePath ← do
  if let some p := ((← IO.getEnv "LAKEPORT_LEAN_TC").map strTrim).filter (!·.isEmpty) then
    return System.FilePath.mk p
  if let .ok p := config.resources.getObjValAs? String "leanTcDir" then return System.FilePath.mk p
  let managedLean := toolchainsDir / "lean-4.35.0"
  if (← (managedLean / "bin/lean").pathExists) || (← (managedLean / "bin/lean.exe").pathExists) then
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
  if System.Platform.isWindows then
    return false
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


def leanBin : System.FilePath := leanTcDir / "bin" / exeName "lean"
def leancBin : System.FilePath := leanTcDir / "bin" / exeName "leanc"
def libLeanDir : System.FilePath := leanTcDir / "lib/lean"

initialize emsdkDir : System.FilePath ← do
  if let some p := ((← IO.getEnv "EMSDK").map strTrim).filter (!·.isEmpty) then return System.FilePath.mk p
  if let some p := ((← IO.getEnv "LAKEPORT_EMSDK_DIR").map strTrim).filter (!·.isEmpty) then return System.FilePath.mk p
  if let .ok p := config.resources.getObjValAs? String "emsdkDir" then return System.FilePath.mk p
  let managed := toolchainsDir / "emsdk-3.1.44"
  if (← (managed / "upstream/emscripten/emcc").pathExists) || (← (managed / "upstream/emscripten/emcc.bat").pathExists) then
    return managed
  return repoDir / ".lakeport/missing-resource-configure/emsdkDir"
def emccBin : System.FilePath := emsdkDir / "upstream/emscripten" / batName "emcc"
def emxxBin : System.FilePath := emsdkDir / "upstream/emscripten" / batName "em++"
def emarBin : System.FilePath := emsdkDir / "upstream/emscripten" / batName "emar"
def llvmNmBin : System.FilePath := emsdkDir / "upstream/bin" / exeName "llvm-nm"
def llvmArBin : System.FilePath := emsdkDir / "upstream/bin" / exeName "llvm-ar"
def llvmStripBin : System.FilePath := emsdkDir / "upstream/bin" / exeName "llvm-strip"
def llvmReadelfBin : System.FilePath := emsdkDir / "upstream/bin" / exeName "llvm-readelf"
def llvmReadobjBin : System.FilePath := emsdkDir / "upstream/bin" / exeName "llvm-readobj"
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
  let wantKey := normPathForCompare path.toString
  let some (_, expected) := resourcePins.find? (fun (p, _) => normPathForCompare p == wantKey)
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

def webrtPins : Array (String × String) :=
  let pinOr (rel fallback : String) : String × String :=
    let full := (webrtDir / rel).toString
    let wantKey := normPathForCompare full
    (full, ((resourcePins.find? (fun (p, _) => normPathForCompare p == wantKey)).map (·.2)).getD fallback)
  #[
    pinOr "build/init/libInit.a" "46b3d7afb52632e00e6e8d3763c5f8dfa55777a0c39f2eecc0d98ae3bd9a0258",
    pinOr "build/leanrt/libleanrt.a" "7e64eb493758454fe14b00fb2681574f24890d3b9c965a8a3995160ca6fb0093",
    pinOr "build/libuv/libuv.a" "4f6dded4f1a9e4ad84bd8a8890da3b2b5ab3e24377315da2c5097dda053f3a00",
    pinOr "build/init/cflags.txt" "d903c08dabbdd7fcb913bbd16c315ab6b121972ad0564ea950220b8956b81094"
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

def wasmOptBin : System.FilePath := emsdkDir / "upstream/bin" / exeName "wasm-opt"
def wasmSplitBin : System.FilePath := emsdkDir / "upstream/bin" / exeName "wasm-split"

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
  let rootNorm := normSlashes root.toString
  let rootPfx := if rootNorm.endsWith "/" then rootNorm else rootNorm ++ "/"
  let relOf (pStr name : String) : String :=
    let pNorm := normSlashes pStr
    if pNorm.startsWith rootPfx then strDrop pNorm rootPfx.length else name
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
        cur := cur.push (relOf pStr name, "symlink:" ++ target)
      else if ← p.isDir then
        if !excludeDirs.contains name then
          cur ← visit p cur
      else
        let h ← Ffi.sha256File pStr
        cur := cur.push (relOf pStr name, h)
    return cur
  let raw ← visit root #[]
  return raw.qsort fun a b => byteLt a.1 b.1

/-- Pure-Lean recursive directory copy (copies regular files and directories, no `cp -a` dependency). -/
partial def copyDirRecursive (src dst : System.FilePath) : IO Unit := do
  if !(← src.pathExists) then
    throw <| IO.userError s!"copyDirRecursive: source does not exist: {src}"
  if ← src.isDir then
    IO.FS.createDirAll dst
    for e in ← src.readDir do
      let sp := e.path
      let dp := dst / e.fileName
      if ← sp.isDir then
        copyDirRecursive sp dp
      else
        let bytes ← IO.FS.readBinFile sp
        IO.FS.writeBinFile dp bytes
  else
    if let some par := dst.parent then IO.FS.createDirAll par
    let bytes ← IO.FS.readBinFile src
    IO.FS.writeBinFile dst bytes

/-- Pure-Lean recursive remove that safely unlinks symlinks and Windows directory junctions
    without recursing into their targets. -/
partial def removeDirRecursiveSafe (path : System.FilePath) : IO Unit := do
  let sym ← try Ffi.isSymlink path.toString catch _ => pure false
  if sym then
    if System.Platform.isWindows then
      let isD ← try path.isDir catch _ => pure false
      if isD then
        let _ ← try IO.Process.output { cmd := "cmd.exe", args := #["/c", "rmdir", path.toString] }
          catch _ => pure { exitCode := 1, stdout := "", stderr := "" }
        return ()
    try IO.FS.removeFile path catch _ => pure ()
    return ()
  if !(← path.pathExists) then return ()
  if ← path.isDir then
    for e in ← path.readDir do
      removeDirRecursiveSafe e.path
    try IO.FS.removeDir path catch _ => pure ()
  else
    try IO.FS.removeFile path catch _ => pure ()

/-! ## Toolchain Environment, Dual `flock`, and Subprocess Runners -/

def cflagsWasm : IO (Array String) := do
  let raw ← IO.FS.readFile (webrtDir / "build/init/cflags.txt")
  let replaced := (strTrim raw).replace "/dev/shm/lakeport-web-runtime" (normSlashes webrtDir.toString)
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
      copyDirRecursive src dst
      let afterDst ← walkTree dst
      let afterSrc ← walkTree src
      if afterDst != before || afterSrc != before then
        throw <| IO.userError s!"{name} copy differs from its source"
  pure oleanBase

def buildEnv (extra : Array (String × Option String) := #[]) : IO (Array (String × Option String)) := do
  let (_, tmp, emCache, _) ← ensureDirs
  let defaultPath := if System.Platform.isWindows then "C:\\Windows\\System32;C:\\Windows" else "/usr/local/bin:/usr/bin:/bin"
  let curPath := (← IO.getEnv "PATH").getD defaultPath
  let newPath := s!"{emsdkDir / "upstream/emscripten"}{pathSep}{emsdkDir / "upstream/bin"}{pathSep}{curPath}"
  let tmpStr := tmp.toString
  let mut base : Array (String × Option String) := #[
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
  if System.Platform.isWindows then
    for k in #["SYSTEMROOT", "WINDIR", "COMSPEC", "PATHEXT", "OS", "PROCESSOR_ARCHITECTURE",
               "USERPROFILE", "LOCALAPPDATA", "APPDATA", "ProgramFiles", "ProgramFiles(x86)", "EMSDK_PYTHON"] do
      if let some v ← IO.getEnv k then
        base := base.push (k, some v)
    if (← IO.getEnv "EMSDK_PYTHON").isNone then
      if let some py ← discoverPythonExe then
        base := base.push ("EMSDK_PYTHON", some py.toString)
  pure (base ++ extra)

def lockedArgv (cmd : String) (args : Array String) (timeoutSec : Nat := 900) : String × Array String :=
  ("/usr/bin/flock", #["-n", locks[0]!, "/usr/bin/flock", "-n", locks[1]!, "/usr/bin/timeout", toString timeoutSec, cmd] ++ args)

/-- Map a canonical `.lock` file path to its sibling mkdir lockdir (e.g. `pure-compile.lock` -> `pure-compile.lockdir`). -/
def lockDirPathFor (lockPath : String) : System.FilePath :=
  if lockPath.endsWith ".lock" then
    System.FilePath.mk (strTake lockPath (lockPath.length - 5) ++ ".lockdir")
  else if lockPath.endsWith ".lockdir" then
    System.FilePath.mk lockPath
  else
    System.FilePath.mk (lockPath ++ ".lockdir")

/-- Portable process liveness probe using native `Ffi.pidAlive` (POSIX `kill(pid,0)` / Win32 `OpenProcess`). -/
def pidIsAlive (pid : Nat) : IO Bool := do
  if pid == 0 then return false
  try Ffi.pidAlive (UInt32.ofNat pid) catch _ => pure false

private def writeLockDirPid (lockDir : System.FilePath) (pid : Nat) : IO Unit := do
  let tmp := lockDir / s!".pid.{pid}.tmp"
  let dst := lockDir / "pid"
  IO.FS.writeFile tmp (toString pid ++ "\n")
  IO.FS.rename tmp dst

private def readLockDirPid (lockDir : System.FilePath) : IO (Option Nat) := do
  let pidFile := lockDir / "pid"
  if !(← pidFile.pathExists) then return none
  try
    let raw := strTrim (← IO.FS.readFile pidFile)
    if raw.isEmpty || !raw.all Char.isDigit then return none
    return raw.toNat?
  catch _ =>
    return none

private def removeDirSafe (dir : System.FilePath) : IO Unit :=
  removeDirRecursiveSafe dir

private def tryAtomicCreateDir (dir : System.FilePath) : IO Bool := do
  try
    IO.FS.createDir dir
    return true
  catch _ =>
    return false

/-- Acquire a single non-blocking portable `mkdir` lock directory with safe stale-PID recovery.
    NEVER deletes a lock directory held by a live PID or an initializing holder. -/
def acquireMkdirLockDir (lockDir : System.FilePath) : IO Unit := do
  assertNotDevShm "compiler lockdir" lockDir
  if let some par := lockDir.parent then
    IO.FS.createDirAll par
  let myPid := (← IO.Process.getPID).toNat
  if ← tryAtomicCreateDir lockDir then
    try
      writeLockDirPid lockDir myPid
      return ()
    catch e =>
      removeDirSafe lockDir
      throw e

  -- Existing lockdir: wait briefly (up to 100ms) for a concurrent creator to finish writing `pid`.
  let mut holderPid? : Option Nat := none
  for _ in [0:5] do
    holderPid? ← readLockDirPid lockDir
    if holderPid?.isSome then break
    IO.sleep 20

  let some holderPid := holderPid?
    | throw <| IO.userError s!"compile lock busy or incomplete metadata (refusing to remove {lockDir})"

  if ← pidIsAlive holderPid then
    throw <| IO.userError s!"compile locks busy (lockdir {lockDir} held by live PID {holderPid})"

  -- Serialize stale-lock recovery so two contenders seeing a dead PID cannot delete each other's lock.
  let recoverDir := System.FilePath.mk (lockDir.toString ++ ".recover")
  if !(← tryAtomicCreateDir recoverDir) then
    throw <| IO.userError s!"compile locks busy (stale-lock recovery in progress for {lockDir})"
  try
    let recheck? ← readLockDirPid lockDir
    if recheck? != some holderPid then
      throw <| IO.userError s!"compile locks busy (holder changed during recovery for {lockDir})"
    if ← pidIsAlive holderPid then
      throw <| IO.userError s!"compile locks busy (lockdir {lockDir} held by live PID {holderPid})"
    removeDirSafe lockDir
    if !(← tryAtomicCreateDir lockDir) then
      throw <| IO.userError s!"compile locks busy (lost race reacquiring {lockDir})"
    try
      writeLockDirPid lockDir myPid
    catch e =>
      removeDirSafe lockDir
      throw e
    removeDirSafe recoverDir
  catch e =>
    removeDirSafe recoverDir
    throw e

/-- Release a `mkdir` lock directory owned by this process. -/
def releaseMkdirLockDir (lockDir : System.FilePath) : IO Unit := do
  if !(← lockDir.pathExists) then return ()
  let myPid := (← IO.Process.getPID).toNat
  let holder? ← readLockDirPid lockDir
  if holder? == some myPid || holder?.isNone then
    removeDirSafe lockDir

/-- Hold a single portable `mkdir` lock directory for the duration of `act`. -/
def withMkdirLockDir {α : Type} (lockDir : System.FilePath) (act : IO α) : IO α := do
  acquireMkdirLockDir lockDir
  try
    let r ← act
    releaseMkdirLockDir lockDir
    pure r
  catch e =>
    releaseMkdirLockDir lockDir
    throw e

/-- Hold ordered portable `mkdir` lock directories (same order as `locks`: `[0]` then `[1]`). -/
def withMkdirCompileLocks {α : Type} (lockPaths : Array String) (act : IO α) : IO α := do
  let acquiredRef ← IO.mkRef (#[] : Array System.FilePath)
  try
    for lp in lockPaths do
      let ld := lockDirPathFor lp
      acquireMkdirLockDir ld
      acquiredRef.modify (·.push ld)
    let r ← act
    let acquired ← acquiredRef.get
    for ld in acquired.reverse do
      releaseMkdirLockDir ld
    pure r
  catch e =>
    let acquired ← acquiredRef.get
    for ld in acquired.reverse do
      releaseMkdirLockDir ld
    throw e

/-- Portable subprocess runner with wall-clock timeout preserving exact exit code semantics
    (returns exit code 124 on timeout, matching GNU `/usr/bin/timeout`). -/
def runWithTimeout (cmd : String) (args : Array String) (timeoutSec : Nat)
    (cwd : Option System.FilePath := none)
    (env : Array (String × Option String) := #[]) : IO (IO.Process.Output × Array String) := do
  let (effCmd, effArgs) := spawnSpec cmd args
  if !System.Platform.isWindows then
    let timeoutBin := System.FilePath.mk "/usr/bin/timeout"
    if ← timeoutBin.pathExists then
      let fullArgs := #[toString timeoutSec, effCmd] ++ effArgs
      let res ← IO.Process.output { cmd := timeoutBin.toString, args := fullArgs, cwd, env }
      return (res, #[timeoutBin.toString] ++ fullArgs)
    let perlBin := System.FilePath.mk "/usr/bin/perl"
    if ← perlBin.pathExists then
      let perlScript :=
        "use POSIX qw(setsid); " ++
        "my $t = shift @ARGV; " ++
        "my $pid = fork(); die \"fork: $!\" unless defined $pid; " ++
        "if ($pid == 0) { setsid(); exec @ARGV; exit 127; } " ++
        "$SIG{ALRM} = sub { kill -9, $pid; waitpid($pid, 0); exit 124; }; " ++
        "alarm($t); waitpid($pid, 0); my $st = $?; alarm(0); " ++
        "if ($st == -1) { exit 127; } " ++
        "if ($st & 127) { exit 128 + ($st & 127); } " ++
        "exit ($st >> 8);"
      let fullArgs := #["-e", perlScript, "--", toString timeoutSec, effCmd] ++ effArgs
      let res ← IO.Process.output { cmd := perlBin.toString, args := fullArgs, cwd, env }
      return (res, #[effCmd] ++ effArgs)
    let pyBin := System.FilePath.mk "/usr/bin/python3"
    if ← pyBin.pathExists then
      let pyScript :=
        "import subprocess, sys\n" ++
        "t = int(sys.argv[1])\n" ++
        "try:\n" ++
        "    r = subprocess.run(sys.argv[2:], timeout=t)\n" ++
        "    sys.exit(r.returncode if r.returncode >= 0 else 128 - r.returncode)\n" ++
        "except subprocess.TimeoutExpired:\n" ++
        "    sys.exit(124)\n"
      let fullArgs := #["-c", pyScript, toString timeoutSec, effCmd] ++ effArgs
      let res ← IO.Process.output { cmd := pyBin.toString, args := fullArgs, cwd, env }
      return (res, #[effCmd] ++ effArgs)
  let res ← IO.Process.output { cmd := effCmd, args := effArgs, cwd, env }
  return (res, #[effCmd] ++ effArgs)

/-- Snapshot active Lean toolchain binaries for before/after mutation detection.
    On Linux x64 checks the pinned `toolchainPins` table; on macOS hashes `leanBin` and
    `libleanshared.dylib`; on Windows hashes `lean.exe` and `bin/lib*shared*.dll`. -/
def snapshotActiveLeanPins : IO (Array (String × String)) := do
  let plat ← detectHostPlatformKey
  if plat == "linux-x64" then
    checkPins toolchainPins "toolchain"
  else
    let mut out : Array (String × String) := #[]
    if !(← leanBin.pathExists) then
      throw <| IO.userError s!"toolchain pin mismatch:\n{leanBin}: missing"
    out := out.push (leanBin.toString, ← Ffi.sha256File leanBin.toString)
    if plat.startsWith "win32" then
      for dll in #["libleanshared.dll", "libleanshared_1.dll", "libleanshared_2.dll", "libInit_shared.dll"] do
        let p := leanTcDir / "bin" / dll
        if ← p.pathExists then
          out := out.push (p.toString, ← Ffi.sha256File p.toString)
    else
      let dylib := libLeanDir / "libleanshared.dylib"
      if ← dylib.pathExists then
        out := out.push (dylib.toString, ← Ffi.sha256File dylib.toString)
    return out

structure RunLeanResult where
  exitCode : UInt32
  output : String
  seconds : Float
  argv : Array String
  deriving Repr

/-- Acquire two ordered coordination lock files via `flock` + `timeout` on Linux, or portable
    ordered `mkdir` lock directories (`pure-compile.lockdir` -> `lean-build.lockdir`) when
    `flock` is unavailable. Ensures locks are released on every path. -/
def withCompileLocksUsing {α : Type} (lockPaths : Array String)
    (flockBin : System.FilePath := "/usr/bin/flock")
    (timeoutBin : System.FilePath := "/usr/bin/timeout")
    (act : IO α) (timeoutSec : Nat := 7200) : IO α := do
  if lockPaths.size != 2 then
    throw <| IO.userError s!"withCompileLocksUsing requires exactly 2 lock paths, got {lockPaths.size}"
  if timeoutSec == 0 then
    throw <| IO.userError "compiler lock lifetime must be positive"
  for lp in lockPaths do
    if (strTrim lp).isEmpty then
      throw <| IO.userError "compiler lock path must be nonempty"
    assertNotDevShm "compiler lock" (System.FilePath.mk lp)
  let hasFlock ← flockBin.pathExists
  let hasTimeout ← timeoutBin.pathExists
  if !hasFlock || !hasTimeout then
    -- Portable mkdir-based lockdirs when flock/timeout are not installed (e.g. macOS).
    return ← withMkdirCompileLocks lockPaths act
  for lp in lockPaths do
    if let some par := (System.FilePath.mk lp).parent then
      IO.FS.createDirAll par
    assertNotDevShm "compiler lock" (System.FilePath.mk lp)
  let child ← IO.Process.spawn {
    cmd := flockBin.toString
    args := #["-n", lockPaths[0]!, flockBin.toString, "-n", lockPaths[1]!, timeoutBin.toString, toString timeoutSec,
              "/bin/sh", "-c", "echo LAKEPORT_LOCKS_HELD; read _lakeport_release || true"]
    stdin := .piped
    stdout := .piped
    stderr := .inherit
  }
  let killAndWait : IO Unit := do
    try child.kill catch _ => pure ()
    let _ ← try child.wait catch _ => pure 0
  let line ←
    try
      child.stdout.getLine
    catch e =>
      killAndWait
      throw e
  if strTrim line != "LAKEPORT_LOCKS_HELD" then
    killAndWait
    throw <| IO.userError s!"compile locks busy or holder failed: {lockPaths}"
  let release : IO Unit := do
    let signaled ←
      try
        child.stdin.putStrLn "release"
        child.stdin.flush
        pure true
      catch _ =>
        pure false
    if !signaled then
      try child.kill catch _ => pure ()
    let _ ← try child.wait catch _ => pure 0
  try
    let r ← act
    release
    pure r
  catch e =>
    release
    throw e

/-- Hold BOTH existing coordination locks (same lock files, same order as `lockedArgv`) for the
    duration of `act`, so a batch of unlocked compiler workers can run concurrently inside one
    critical section. On hosts without `/usr/bin/flock`, acquires `pure-compile.lockdir` ->
    `lean-build.lockdir` in the same locks directory. Never call a locked runner (`runEm`/`runLean`)
    from inside `act`: that would self-deadlock. -/
def withCompileLocks {α : Type} (act : IO α) (timeoutSec : Nat := 7200) : IO α := do
  withCompileLocksUsing locks "/usr/bin/flock" "/usr/bin/timeout" act timeoutSec

/-- Run pinned `lean -j1` under both coordination locks with toolchain pins verified before and after. -/
def runLean (args : Array String) (leanPath : Array System.FilePath) (cwd : System.FilePath)
    (logFile : Option System.FilePath := none) (timeoutSec : Nat := 900) : IO RunLeanResult := do
  let _ ← ensureDirs
  let before ← snapshotActiveLeanPins
  let lp := pathSep.intercalate (leanPath.map (·.toString)).toList
  let envVars ← buildEnv #[("LEAN_PATH", some lp)]
  let t0 ← Ffi.nowMs
  let (res, argv) ← do
    if !System.Platform.isWindows && (← (System.FilePath.mk "/usr/bin/flock").pathExists) && (← (System.FilePath.mk "/usr/bin/timeout").pathExists) then
      let (cmd, fullArgs) := lockedArgv leanBin.toString (#["-j1"] ++ args) timeoutSec
      let out ← IO.Process.output { cmd := cmd, args := fullArgs, cwd := some cwd, env := envVars }
      pure (out, #[cmd] ++ fullArgs)
    else
      withCompileLocks (timeoutSec := timeoutSec) do
        runWithTimeout leanBin.toString (#["-j1"] ++ args) timeoutSec (some cwd) envVars
  let t1 ← Ffi.nowMs
  let dt := Float.ofNat (t1 - t0).toNat / 1000.0
  let after ← snapshotActiveLeanPins
  if before != after then
    throw <| IO.userError "toolchain pins changed during a Lean invocation"
  let combined := res.stdout ++ res.stderr
  if let some lf := logFile then
    if let some par := lf.parent then IO.FS.createDirAll par
    IO.FS.writeFile lf combined
  pure {
    exitCode := res.exitCode
    output := combined
    seconds := dt
    argv := argv
  }

/-- Run Lean inside an existing compile lock scope. Caller checks toolchain pins. -/
def runLeanUnlocked (args : Array String) (leanPath : Array System.FilePath) (cwd : System.FilePath)
    (logFile : Option System.FilePath := none) (timeoutSec : Nat := 900) (threads : Nat := 1) : IO RunLeanResult := do
  let _ ← ensureDirs
  let lp := pathSep.intercalate (leanPath.map (·.toString)).toList
  let envVars ← buildEnv #[("LEAN_PATH", some lp)]
  let t0 ← Ffi.nowMs
  let jArg := s!"-j{Nat.max 1 threads}"
  let (res, argv) ← runWithTimeout leanBin.toString (#[jArg] ++ args) timeoutSec (some cwd) envVars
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
    argv := argv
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
  let t0 ← Ffi.nowMs
  let (res, argv) ← do
    if !System.Platform.isWindows && (← (System.FilePath.mk "/usr/bin/flock").pathExists) && (← (System.FilePath.mk "/usr/bin/timeout").pathExists) then
      let (cmd, fullArgs) := lockedArgv tool.toString args timeoutSec
      let out ← IO.Process.output { cmd := cmd, args := fullArgs, cwd := cwd, env := envVars }
      pure (out, #[cmd] ++ fullArgs)
    else
      withCompileLocks (timeoutSec := timeoutSec) do
        runWithTimeout tool.toString args timeoutSec cwd envVars
  let t1 ← Ffi.nowMs
  let dt := Float.ofNat (t1 - t0).toNat / 1000.0
  pure {
    exitCode := res.exitCode
    stdout := res.stdout
    stderr := res.stderr
    seconds := dt
    argv := argv
  }

/-- Run `emcc`/`em++` WITHOUT taking the locks; only valid inside `withCompileLocks`. -/
def runEmUnlocked (tool : System.FilePath) (args : Array String) (cwd : Option System.FilePath := none)
    (timeoutSec : Nat := 3600) : IO RunEmResult := do
  let envVars ← buildEnv
  let t0 ← Ffi.nowMs
  let (res, _) ← runWithTimeout tool.toString args timeoutSec cwd envVars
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

/-! ## Pinned Release Inputs Lock (`lakeport.release-inputs/1`) -/

def isValidLockSha256 (s : String) : Bool :=
  let bs := s.toUTF8
  if bs.size != 64 then false
  else
    let allHex := bs.data.all fun b =>
      (b >= 48 && b <= 57) || (b >= 97 && b <= 102) || (b >= 65 && b <= 70)
    let nonZero := bs.data.any fun b => b != 48
    allHex && nonZero

/-- Enforce that a lock hash field is a measured 64-hex SHA-256; explicitly refuses `"unmeasured"`. -/
def requireLockHash (field raw : String) : Except String String :=
  let trimmed := strTrim raw
  if trimmed.toLower == "unmeasured" then
    .error s!"release-inputs.lock.json: {field} is \"unmeasured\" (measured SHA-256 required; refusing unmeasured input)"
  else if !isValidLockSha256 trimmed then
    .error s!"release-inputs.lock.json: {field} has invalid SHA-256 '{trimmed}'"
  else
    .ok trimmed.toLower

structure LockHostTarball where
  url : String
  sha256 : String
  bytes : Nat := 0
  strip : Nat := 1
  deriving Repr, Inhabited, BEq

structure LockEmsdkHost where
  url : String
  sha256 : String
  clangSha256 : Option String := none
  deriving Repr, Inhabited, BEq

structure LockAndroidNdkHost where
  url : String := ""
  sha256 : String := ""
  prebuilt : String
  tools : Array (String × String)
  deriving Repr, Inhabited, BEq

structure LockTailwindHost where
  url : String
  sha256 : String
  deriving Repr, Inhabited, BEq

structure LockLeanToolchain where
  version : String
  commit : String := ""
  hosts : Array (String × LockHostTarball)
  deriving Repr, Inhabited, BEq

structure LockEmsdk where
  version : String
  releasesHash : String := ""
  hosts : Array (String × LockEmsdkHost)
  deriving Repr, Inhabited, BEq

structure LockAndroidNdk where
  version : String
  release : String := ""
  sourcePropertiesSha256 : String
  hosts : Array (String × LockAndroidNdkHost)
  deriving Repr, Inhabited, BEq

structure LockAndroidSdkPackages where
  buildTools : String := "35.0.0"
  platform : String := "android-35"
  platformTools : String := "any"
  cmdlineToolsHosts : Array (String × LockHostTarball) := #[]
  deriving Repr, Inhabited, BEq

structure LockTailwind where
  version : String
  hosts : Array (String × LockTailwindHost)
  deriving Repr, Inhabited, BEq

structure LockHostPrereqJdk where
  version : String := "17.0.21.1+2"
  vendor : String := "Eclipse Temurin"
  hosts : Array (String × LockHostTarball) := #[]
  deriving Repr, Inhabited, BEq

structure ReleaseInputsLock where
  schema : String
  leanToolchain : LockLeanToolchain
  emsdk : LockEmsdk
  androidNdk : LockAndroidNdk
  androidSdkPackages : LockAndroidSdkPackages
  tailwind : LockTailwind
  hostPrereqJdk : Option LockHostPrereqJdk := none
  deriving Repr, Inhabited, BEq

private def parseLockHostTarballMap (ctx : String) (obj : Lean.Json) :
    Except String (Array (String × LockHostTarball)) := do
  let mut out : Array (String × LockHostTarball) := #[]
  for (host, val) in jsonObjToArray obj do
    let url ← match val.getObjValAs? String "url" with
      | .ok s => pure s
      | .error e => throw s!"{ctx}.{host}.url: {e}"
    let sha ← match val.getObjValAs? String "sha256" with
      | .ok s => pure s
      | .error e => throw s!"{ctx}.{host}.sha256: {e}"
    let bytes := (val.getObjValAs? Nat "bytes").toOption.getD 0
    let strip := (val.getObjValAs? Nat "strip").toOption.getD 1
    out := out.push (host, { url, sha256 := sha, bytes, strip })
  pure out

def parseReleaseInputsLock (raw : String) : Except String ReleaseInputsLock := do
  let j ← Lean.Json.parse raw
  let schema ← match j.getObjValAs? String "schema" with
    | .ok s => pure s
    | .error _ => throw "release-inputs.lock.json missing string field 'schema'"
  if schema != "lakeport.release-inputs/1" then
    throw s!"unsupported release-inputs.lock.json schema '{schema}' (expected 'lakeport.release-inputs/1')"
  let inputs ← match j.getObjVal? "inputs" with
    | .ok (.obj kvs) => pure (Lean.Json.obj kvs)
    | _ => throw "release-inputs.lock.json missing object field 'inputs'"

  -- lean-toolchain
  let leanObj ← match inputs.getObjVal? "lean-toolchain" with
    | .ok o => pure o
    | .error _ => throw "release-inputs.lock.json missing inputs.lean-toolchain"
  let leanVer ← match leanObj.getObjValAs? String "version" with
    | .ok s => pure s
    | .error _ => throw "release-inputs.lock.json missing inputs.lean-toolchain.version"
  let leanCommit := (leanObj.getObjValAs? String "commit").toOption.getD ""
  let leanHostsObj ← match leanObj.getObjVal? "hosts" with
    | .ok (.obj kvs) => pure (Lean.Json.obj kvs)
    | _ => throw "release-inputs.lock.json missing inputs.lean-toolchain.hosts"
  let leanHosts ← parseLockHostTarballMap "inputs.lean-toolchain.hosts" leanHostsObj

  -- emsdk
  let emsdkObj ← match inputs.getObjVal? "emsdk" with
    | .ok o => pure o
    | .error _ => throw "release-inputs.lock.json missing inputs.emsdk"
  let emsdkVer ← match emsdkObj.getObjValAs? String "version" with
    | .ok s => pure s
    | .error _ => throw "release-inputs.lock.json missing inputs.emsdk.version"
  let emsdkRelHash := (emsdkObj.getObjValAs? String "releases_hash").toOption.getD ""
  let emsdkHostsObj ← match emsdkObj.getObjVal? "hosts" with
    | .ok (.obj kvs) => pure (Lean.Json.obj kvs)
    | _ => throw "release-inputs.lock.json missing inputs.emsdk.hosts"
  let mut emsdkHosts : Array (String × LockEmsdkHost) := #[]
  for (host, val) in jsonObjToArray emsdkHostsObj do
    let url ← match val.getObjValAs? String "url" with
      | .ok s => pure s
      | .error e => throw s!"inputs.emsdk.hosts.{host}.url: {e}"
    let sha ← match val.getObjValAs? String "sha256" with
      | .ok s => pure s
      | .error e => throw s!"inputs.emsdk.hosts.{host}.sha256: {e}"
    let clangSha := (val.getObjValAs? String "clang_sha256").toOption
    emsdkHosts := emsdkHosts.push (host, { url, sha256 := sha, clangSha256 := clangSha })

  -- android-ndk
  let ndkObj ← match inputs.getObjVal? "android-ndk" with
    | .ok o => pure o
    | .error _ => throw "release-inputs.lock.json missing inputs.android-ndk"
  let ndkVer ← match ndkObj.getObjValAs? String "version" with
    | .ok s => pure s
    | .error _ => throw "release-inputs.lock.json missing inputs.android-ndk.version"
  let ndkRel := (ndkObj.getObjValAs? String "release").toOption.getD ""
  let ndkSrcPropsSha ← match ndkObj.getObjValAs? String "source_properties_sha256" with
    | .ok s => pure s
    | .error _ => throw "release-inputs.lock.json missing inputs.android-ndk.source_properties_sha256"
  let ndkHostsObj ← match ndkObj.getObjVal? "hosts" with
    | .ok (.obj kvs) => pure (Lean.Json.obj kvs)
    | _ => throw "release-inputs.lock.json missing inputs.android-ndk.hosts"
  let mut ndkHosts : Array (String × LockAndroidNdkHost) := #[]
  for (host, val) in jsonObjToArray ndkHostsObj do
    let url := (val.getObjValAs? String "url").toOption.getD ""
    let sha := (val.getObjValAs? String "sha256").toOption.getD ""
    let prebuilt ← match val.getObjValAs? String "prebuilt" with
      | .ok s => pure s
      | .error e => throw s!"inputs.android-ndk.hosts.{host}.prebuilt: {e}"
    let toolsObj ← match val.getObjVal? "tools" with
      | .ok (.obj kvs) => pure (Lean.Json.obj kvs)
      | _ => throw s!"inputs.android-ndk.hosts.{host} missing object field 'tools'"
    let mut tools : Array (String × String) := #[]
    for (tname, tval) in jsonObjToArray toolsObj do
      match tval.getStr? with
      | .ok tsha => tools := tools.push (tname, tsha)
      | .error e => throw s!"inputs.android-ndk.hosts.{host}.tools.{tname}: {e}"
    ndkHosts := ndkHosts.push (host, { url, sha256 := sha, prebuilt, tools })

  -- android-sdk-packages (optional object with defaults)
  let sdkPkgs : LockAndroidSdkPackages ← match inputs.getObjVal? "android-sdk-packages" with
    | .ok obj =>
      let bt := (obj.getObjValAs? String "build-tools").toOption.getD "35.0.0"
      let plat := (obj.getObjValAs? String "platform").toOption.getD "android-35"
      let ptools := (obj.getObjValAs? String "platform-tools").toOption.getD "any"
      let cmdHosts ← match obj.getObjVal? "cmdline-tools" with
        | .ok ctObj =>
          match ctObj.getObjVal? "hosts" with
          | .ok (.obj kvs) => parseLockHostTarballMap "inputs.android-sdk-packages.cmdline-tools.hosts" (Lean.Json.obj kvs)
          | _ => pure #[]
        | .error _ => pure #[]
      pure { buildTools := bt, platform := plat, platformTools := ptools, cmdlineToolsHosts := cmdHosts }
    | .error _ => pure {}

  -- tailwind
  let twObj ← match inputs.getObjVal? "tailwind" with
    | .ok o => pure o
    | .error _ => throw "release-inputs.lock.json missing inputs.tailwind"
  let twVer ← match twObj.getObjValAs? String "version" with
    | .ok s => pure s
    | .error _ => throw "release-inputs.lock.json missing inputs.tailwind.version"
  let twHostsObj ← match twObj.getObjVal? "hosts" with
    | .ok (.obj kvs) => pure (Lean.Json.obj kvs)
    | _ => throw "release-inputs.lock.json missing inputs.tailwind.hosts"
  let mut twHosts : Array (String × LockTailwindHost) := #[]
  for (host, val) in jsonObjToArray twHostsObj do
    let url ← match val.getObjValAs? String "url" with
      | .ok s => pure s
      | .error e => throw s!"inputs.tailwind.hosts.{host}.url: {e}"
    let sha ← match val.getObjValAs? String "sha256" with
      | .ok s => pure s
      | .error e => throw s!"inputs.tailwind.hosts.{host}.sha256: {e}"
    twHosts := twHosts.push (host, { url, sha256 := sha })

  -- optional host-prereqs.jdk
  let hostPrereqJdk : Option LockHostPrereqJdk ← match j.getObjVal? "host-prereqs" with
    | .ok hpObj =>
      match hpObj.getObjVal? "jdk" with
      | .ok jdkObj =>
        let jdkVer := (jdkObj.getObjValAs? String "version").toOption.getD "17.0.21.1+2"
        let jdkVendor := (jdkObj.getObjValAs? String "vendor").toOption.getD "Eclipse Temurin"
        let jdkHosts ← match jdkObj.getObjVal? "hosts" with
          | .ok (.obj kvs) => parseLockHostTarballMap "host-prereqs.jdk.hosts" (Lean.Json.obj kvs)
          | _ => pure #[]
        pure (some { version := jdkVer, vendor := jdkVendor, hosts := jdkHosts })
      | .error _ => pure none
    | .error _ => pure none

  return {
    schema
    leanToolchain := { version := leanVer, commit := leanCommit, hosts := leanHosts }
    emsdk := { version := emsdkVer, releasesHash := emsdkRelHash, hosts := emsdkHosts }
    androidNdk := { version := ndkVer, release := ndkRel, sourcePropertiesSha256 := ndkSrcPropsSha, hosts := ndkHosts }
    androidSdkPackages := sdkPkgs
    tailwind := { version := twVer, hosts := twHosts }
    hostPrereqJdk
  }

def ReleaseInputsLock.resolveJdkHost (lock : ReleaseInputsLock) (host : String) :
    Except String (String × LockHostTarball) := do
  let some jdk := lock.hostPrereqJdk
    | throw "release-inputs.lock.json: missing host-prereqs.jdk section"
  let some (_, entry) := jdk.hosts.find? (fun (h, _) => h == host)
    | throw s!"release-inputs.lock.json: no host-prereqs.jdk entry for host '{host}'"
  if (strTrim entry.url).isEmpty then
    throw s!"release-inputs.lock.json: host-prereqs.jdk.hosts.{host}.url is empty"
  let sha ← requireLockHash s!"host-prereqs.jdk.hosts.{host}.sha256" entry.sha256
  pure (jdk.version, { entry with sha256 := sha })

def ReleaseInputsLock.resolveLeanHost (lock : ReleaseInputsLock) (host : String) :
    Except String LockHostTarball := do
  let some (_, entry) := lock.leanToolchain.hosts.find? (fun (h, _) => h == host)
    | throw s!"release-inputs.lock.json: no lean-toolchain entry for host '{host}'"
  if (strTrim entry.url).isEmpty then
    throw s!"release-inputs.lock.json: inputs.lean-toolchain.hosts.{host}.url is empty"
  let sha ← requireLockHash s!"inputs.lean-toolchain.hosts.{host}.sha256" entry.sha256
  pure { entry with sha256 := sha }

def ReleaseInputsLock.resolveEmsdkHost (lock : ReleaseInputsLock) (host : String) :
    Except String LockEmsdkHost := do
  let some (_, entry) := lock.emsdk.hosts.find? (fun (h, _) => h == host)
    | throw s!"release-inputs.lock.json: no emsdk entry for host '{host}'"
  if (strTrim entry.url).isEmpty then
    throw s!"release-inputs.lock.json: inputs.emsdk.hosts.{host}.url is empty"
  let sha ← requireLockHash s!"inputs.emsdk.hosts.{host}.sha256" entry.sha256
  let clangSha? ← match entry.clangSha256 with
    | some raw => some <$> requireLockHash s!"inputs.emsdk.hosts.{host}.clang_sha256" raw
    | none => pure none
  pure { entry with sha256 := sha, clangSha256 := clangSha? }

def ReleaseInputsLock.resolveTailwindHost (lock : ReleaseInputsLock) (host : String) :
    Except String LockTailwindHost := do
  let some (_, entry) := lock.tailwind.hosts.find? (fun (h, _) => h == host)
    | throw s!"release-inputs.lock.json: no tailwind entry for host '{host}'"
  if (strTrim entry.url).isEmpty then
    throw s!"release-inputs.lock.json: inputs.tailwind.hosts.{host}.url is empty"
  let sha ← requireLockHash s!"inputs.tailwind.hosts.{host}.sha256" entry.sha256
  pure { entry with sha256 := sha }

def ReleaseInputsLock.resolveAndroidNdkHost (lock : ReleaseInputsLock) (host : String) :
    Except String (String × String × LockAndroidNdkHost) := do
  let srcPropsSha ← requireLockHash "inputs.android-ndk.source_properties_sha256" lock.androidNdk.sourcePropertiesSha256
  let some (_, entry) := lock.androidNdk.hosts.find? (fun (h, _) => h == host)
    | throw s!"release-inputs.lock.json: no android-ndk entry for host '{host}'"
  if (strTrim entry.prebuilt).isEmpty then
    throw s!"release-inputs.lock.json: inputs.android-ndk.hosts.{host}.prebuilt is empty"
  if !(strTrim entry.sha256).isEmpty then
    let _ ← requireLockHash s!"inputs.android-ndk.hosts.{host}.sha256" entry.sha256
  if entry.tools.isEmpty then
    throw s!"release-inputs.lock.json: inputs.android-ndk.hosts.{host}.tools must not be empty"
  let mut verifiedTools : Array (String × String) := #[]
  for (toolName, rawSha) in entry.tools do
    let sha ← requireLockHash s!"inputs.android-ndk.hosts.{host}.tools.{toolName}" rawSha
    verifiedTools := verifiedTools.push (toolName, sha)
  pure (lock.androidNdk.version, srcPropsSha, { entry with tools := verifiedTools })

/-- Locate `release-inputs.lock.json`: explicit env override, next to the CLI binary
    (`<appPath>/../share/lakeport/release-inputs.lock.json`), or in the repo (developer mode). -/
def resolveReleaseInputsLockPathUsing
    (envLockOpt : Option String)
    (appPath repoDirPath cliDirPath tcDirPath : System.FilePath) : IO (Option System.FilePath) := do
  if let some p := envLockOpt.map strTrim |>.filter (!·.isEmpty) then
    let fp := System.FilePath.mk p
    if ← fp.pathExists then return some fp
  let mut cands : Array System.FilePath := #[]
  let addShareFor (binPath : System.FilePath) (arr : Array System.FilePath) : Array System.FilePath :=
    match binPath.parent with
    | some binDir =>
      match binDir.parent with
      | some prefixDir =>
        let p := prefixDir / "share/lakeport/release-inputs.lock.json"
        if arr.contains p then arr else arr.push p
      | none => arr
    | none => arr
  cands := addShareFor appPath cands
  if let some realBin ← (try some <$> IO.FS.realPath appPath catch _ => pure none) then
    cands := addShareFor realBin cands
  for extra in #[
    repoDirPath / "packages/lakeport-cli/release-inputs.lock.json",
    cliDirPath / "release-inputs.lock.json",
    tcDirPath / "repo/packages/lakeport-cli/release-inputs.lock.json"
  ] do
    if !cands.contains extra then
      cands := cands.push extra
  for c in cands do
    if ← c.pathExists then
      return some c
  return none

def resolveReleaseInputsLockPath : IO (Option System.FilePath) := do
  let envOpt ← IO.getEnv "LAKEPORT_RELEASE_INPUTS_LOCK"
  let appP ← IO.appPath
  resolveReleaseInputsLockPathUsing envOpt appP repoDir cliDir toolchainsDir

def loadReleaseInputsLock : IO (Except String (System.FilePath × ReleaseInputsLock)) := do
  match ← resolveReleaseInputsLockPath with
  | none =>
    return .error "release-inputs.lock.json not found (checked <appPath>/../share/lakeport/release-inputs.lock.json and packages/lakeport-cli/release-inputs.lock.json)"
  | some p =>
    try
      let raw ← IO.FS.readFile p
      match parseReleaseInputsLock raw with
      | .ok lock => return .ok (p, lock)
      | .error e => return .error s!"{p}: {e}"
    catch e =>
      return .error s!"cannot read {p}: {e}"

def loadReleaseInputsLock? : IO (Option (System.FilePath × ReleaseInputsLock)) := do
  match ← loadReleaseInputsLock with
  | .ok r => return some r
  | .error _ => return none

/-- Resolve the NDK prebuilt host directory (`linux-x86_64`, `darwin-x86_64`, `windows-x86_64`)
    from `release-inputs.lock.json`, falling back to `toolchain.json` or host OS mapping. -/
def resolveHostNdkPrebuilt (platformKey : String) : IO String := do
  if let some (_, lock) ← loadReleaseInputsLock? then
    if let some (_, hostEntry) := lock.androidNdk.hosts.find? (fun (h, _) => h == platformKey) then
      if !(strTrim hostEntry.prebuilt).isEmpty then
        return hostEntry.prebuilt
  if let .ok p := config.resources.getObjValAs? String "androidNdkPrebuilt" then
    if !(strTrim p).isEmpty then
      return p
  return defaultNdkPrebuiltForPlatform platformKey

/-- Resolve a pinned LLVM tool (`llvm-ar`, `llvm-nm`, `llvm-strip`, `llvm-readelf`, `llvm-readobj`, `llvm-size`)
    strictly from the pinned emsdk, Lean toolchain, or configured Android NDK prebuilt bin directory — never from PATH. -/
def resolvePinnedLlvmTool (toolName : String) : IO (Option System.FilePath) := do
  let tName := exeName toolName
  for cand in #[
    emsdkDir / "upstream/bin" / tName,
    toolchainsDir / "emsdk-3.1.44/upstream/bin" / tName,
    leanTcDir / "bin" / tName
  ] do
    if ← cand.pathExists then
      return some cand
  let ndkDirOpt : Option System.FilePath ← do
    if let some p := ((← IO.getEnv "LAKEPORT_ANDROID_NDK_DIR").map strTrim).filter (!·.isEmpty) then
      pure (some (System.FilePath.mk p))
    else if let .ok p := config.resources.getObjValAs? String "androidNdkDir" then
      pure (some (System.FilePath.mk p))
    else
      pure none
  if let some ndkDir := ndkDirOpt then
    let plat ← detectHostPlatformKey
    let prebuilt ← resolveHostNdkPrebuilt plat
    let ndkCand := ndkDir / "toolchains/llvm/prebuilt" / prebuilt / "bin" / tName
    if ← ndkCand.pathExists then
      return some ndkCand
  return none

end LakeportCli.Toolchain
