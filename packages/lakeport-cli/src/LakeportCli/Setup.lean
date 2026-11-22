import Lean.Data.Json
import LakeportCli.Ffi
import LakeportCli.Types
import LakeportCli.Toolchain
import LakeportCli.Doctor

namespace LakeportCli.Setup

open LakeportCli.Doctor

/-! ## Setup Options & Result Model -/

structure SetupOptions where
  targets : Array String := #[]
  checkOnly : Bool := false
  dryRun : Bool := false
  offline : Bool := false
  force : Bool := false
  jsonOut : Bool := false
  showHelp : Bool := false
  deriving Repr, Inhabited

inductive ActionOutcome where
  | installed
  | cached
  | wouldInstall
  | osActionRequired
  | needsArtifact
  | failed
  deriving Repr, Inhabited, BEq, DecidableEq

namespace ActionOutcome

def toString : ActionOutcome → String
  | .installed => "installed"
  | .cached => "cached"
  | .wouldInstall => "would_install"
  | .osActionRequired => "os_action_required"
  | .needsArtifact => "needs_artifact"
  | .failed => "failed"

def badge : ActionOutcome → String
  | .installed => "[INSTALLED]"
  | .cached => "[CACHED]   "
  | .wouldInstall => "[PLAN]     "
  | .osActionRequired => "[OS-ACTION]"
  | .needsArtifact => "[ARTIFACT] "
  | .failed => "[FAILED]   "

end ActionOutcome

structure SetupStepResult where
  id : String
  target : String
  name : String
  outcome : ActionOutcome
  detail : String
  path : Option String := none
  command : Option String := none
  deriving Repr, Inhabited

namespace SetupStepResult

def toJson (s : SetupStepResult) : Lean.Json :=
  let fields : List (String × Lean.Json) := [
    ("id", .str s.id),
    ("target", .str s.target),
    ("name", .str s.name),
    ("outcome", .str s.outcome.toString),
    ("detail", .str s.detail)
  ]
  let fields := match s.path with
    | some p => fields ++ [("path", .str p)]
    | none => fields
  let fields := match s.command with
    | some c => fields ++ [("command", .str c)]
    | none => fields
  Lean.Json.mkObj fields

end SetupStepResult

def usageText : String :=
  "Bootstrap pinned Lakeport toolchains and prebuilt runtime caches\n\n" ++
  "Usage:\n" ++
  "  lakeport setup [--web] [--android] [--ios] [--desktop] [--all] [options]\n\n" ++
  "Target flags (defaults to --web if none specified):\n" ++
  "  --web          Pinned Lean 4.35.0, EMSDK 3.1.44, Tailwind CSS v4.3.5 CLI & Wasm runtime cache\n" ++
  "  --android      Verify/guide Android SDK, NDK 28, Build-Tools 35 & prebuilt Android std cache\n" ++
  "  --ios          Verify/guide macOS Xcode 15+ & iOS 17+ Simulator SDK\n" ++
  "  --desktop      Verify/guide native desktop SDK (GTK4 on Linux, AppKit on macOS, Direct2D on Windows)\n" ++
  "  --all          Bootstrap/check all targets\n\n" ++
  "Options:\n" ++
  "  --check        Check readiness without modifying disk; exits non-zero if prerequisites are missing\n" ++
  "  --dry-run      Show the exact bootstrap plan without downloading or modifying files\n" ++
  "  --offline      Use only local caches and local LAKEPORT_RUNTIME_TARBALL / LAKEPORT_TAILWIND_URL files\n" ++
  "  --force        Re-run installation into managed cache directory even if present\n" ++
  "  --json         Emit structured JSON output\n" ++
  "  --help, -h     Show this help message\n"

def parseArgs (args : List String) : Except String SetupOptions := do
  let mut opts : SetupOptions := {}
  let addTarget (ts : Array String) (t : String) : Array String :=
    if ts.contains t then ts else ts.push t
  for a in args do
    match a with
    | "--help" | "-h" => return { opts with showHelp := true }
    | "--web" => opts := { opts with targets := addTarget opts.targets "web" }
    | "--android" => opts := { opts with targets := addTarget opts.targets "android" }
    | "--ios" => opts := { opts with targets := addTarget opts.targets "ios" }
    | "--desktop" => opts := { opts with targets := addTarget opts.targets "desktop" }
    | "--all" =>
      opts := { opts with targets := #["web", "android", "ios", "desktop"] }
    | "--check" => opts := { opts with checkOnly := true }
    | "--dry-run" => opts := { opts with dryRun := true }
    | "--offline" => opts := { opts with offline := true }
    | "--force" => opts := { opts with force := true }
    | "--json" => opts := { opts with jsonOut := true }
    | other => throw s!"unknown option '{other}'"
  let finalTargets := if opts.targets.isEmpty then #["web"] else opts.targets
  return { opts with targets := finalTargets }

/-! ## Safe Staging, Download, Checksum & Tarball Helpers -/

private def ensureDiskBacked (p : System.FilePath) : IO Unit := do
  if p.toString.startsWith "/dev/shm" then
    throw <| IO.userError s!"Refusing to use /dev/shm path for toolchain cache: {p}"

private def tailwindAssetName (platformKey : String) : Option String :=
  match platformKey with
  | "linux-x64" => some "tailwindcss-linux-x64"
  | "linux-arm64" => some "tailwindcss-linux-arm64"
  | "darwin-arm64" => some "tailwindcss-macos-arm64"
  | "darwin-x64" => some "tailwindcss-macos-x64"
  | "win32-x64" => some "tailwindcss-windows-x64.exe"
  | _ => none

private def isValidHex64 (s : String) : Bool :=
  s.length == 64 && s.toList.all (fun c =>
    (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F')) &&
  s != "0000000000000000000000000000000000000000000000000000000000000000"

private def verifyFileSha256 (path : System.FilePath) (expected : String) : IO (Except String Unit) := do
  let norm := expected.toLower
  if !isValidHex64 norm then
    return .error s!"invalid or placeholder SHA-256 checksum '{expected}'"
  let actual ← Ffi.sha256File path.toString
  if actual.toLower != norm then
    return .error s!"SHA-256 mismatch for {path}: expected {norm}, got {actual}"
  return .ok ()

private def fetchToFile (urlOrPath : String) (dst : System.FilePath) (offline : Bool) : IO (Except String Unit) := do
  if let some par := dst.parent then
    IO.FS.createDirAll par
  if urlOrPath.startsWith "file://" then
    let localPath := System.FilePath.mk (strDrop urlOrPath 7)
    if !(← localPath.pathExists) then
      return .error s!"local file not found: {localPath}"
    let bytes ← IO.FS.readBinFile localPath
    IO.FS.writeBinFile dst bytes
    return .ok ()
  else if urlOrPath.startsWith "http://" || urlOrPath.startsWith "https://" then
    if offline then
      return .error s!"offline mode enabled; cannot download {urlOrPath}"
    let out ← IO.Process.output {
      cmd := "curl"
      args := #["-fsSL", "--retry", "2", "--connect-timeout", "15", "-o", dst.toString, urlOrPath]
    }
    if out.exitCode != 0 then
      return .error s!"curl failed ({out.exitCode}): {firstLine out.stderr}"
    return .ok ()
  else
    let localPath := System.FilePath.mk urlOrPath
    if !(← localPath.pathExists) then
      return .error s!"local artifact not found: {localPath}"
    let bytes ← IO.FS.readBinFile localPath
    IO.FS.writeBinFile dst bytes
    return .ok ()

private def validateTarEntries (tarPath : System.FilePath) : IO (Except String Unit) := do
  let out ← IO.Process.output { cmd := "tar", args := #["-tzf", tarPath.toString] }
  if out.exitCode != 0 then
    return .error s!"cannot list tarball {tarPath}: {firstLine out.stderr}"
  for line in out.stdout.splitOn "\n" do
    let entry := strTrim line
    if entry.isEmpty then continue
    if entry.startsWith "/" || entry.startsWith "\\" then
      return .error s!"unsafe absolute tar member rejected: {entry}"
    for seg in (entry.replace "\\" "/").splitOn "/" do
      if seg == ".." then
        return .error s!"unsafe path-traversing tar member rejected: {entry}"
  return .ok ()

private def safeExtractTarGz (tarPath dstDir : System.FilePath) : IO (Except String Unit) := do
  match ← validateTarEntries tarPath with
  | .error e => return .error e
  | .ok () =>
    IO.FS.createDirAll dstDir
    let out ← IO.Process.output {
      cmd := "tar"
      args := #["-xzf", tarPath.toString, "-C", dstDir.toString]
    }
    if out.exitCode != 0 then
      return .error s!"tar extraction failed: {firstLine out.stderr}"
    return .ok ()

/-! ## Component Bootstrap Steps -/

private def setupLean (opts : SetupOptions) : IO SetupStepResult := do
  let tcDir := Toolchain.toolchainsDir
  let leanPath := Toolchain.leanBin
  let existingVer ← if ← leanPath.pathExists then runProbe leanPath.toString #["--version"] else pure none
  let alreadyPinned := match existingVer with
    | some v => strContains v pinnedLeanVersion
    | none => false
  if alreadyPinned && !opts.force then
    return {
      id := "setup.lean"
      target := "core"
      name := s!"Lean {pinnedLeanVersion} toolchain"
      outcome := .cached
      detail := s!"Pinned Lean {pinnedLeanVersion} active ({existingVer.getD ""})"
      path := some Toolchain.leanTcDir.toString
    }
  let elanHome := tcDir / "elan"
  let pinFile := tcDir / "lean-toolchain"
  let installCmd :=
    s!"ELAN_HOME=\"{elanHome}\" curl -fsSL https://raw.githubusercontent.com/leanprover/elan/master/elan-init.sh | sh -s -- -y --default-toolchain {pinnedLeanToolchain} --no-modify-path"
  if opts.checkOnly || opts.dryRun then
    return {
      id := "setup.lean"
      target := "core"
      name := s!"Lean {pinnedLeanVersion} toolchain"
      outcome := .wouldInstall
      detail := s!"Would install elan + {pinnedLeanToolchain} into {elanHome} and pin {pinFile}"
      path := some elanHome.toString
      command := some installCmd
    }
  if opts.offline then
    return {
      id := "setup.lean"
      target := "core"
      name := s!"Lean {pinnedLeanVersion} toolchain"
      outcome := .needsArtifact
      detail := s!"Offline mode: Lean {pinnedLeanVersion} not found in cache; set LAKEPORT_LEAN_TC or run without --offline"
      command := some installCmd
    }
  try
    ensureDiskBacked tcDir
    IO.FS.createDirAll elanHome
    IO.FS.writeFile pinFile (pinnedLeanToolchain ++ "\n")
    let elanBinOpt ← findElanBin
    let elanBin : System.FilePath ← match elanBinOpt with
      | some p => pure p
      | none =>
        let shOut ← IO.Process.output {
          cmd := "/bin/sh"
          args := #["-c", s!"curl -fsSL https://raw.githubusercontent.com/leanprover/elan/master/elan-init.sh | sh -s -- -y --default-toolchain {pinnedLeanToolchain} --no-modify-path"]
          env := #[("ELAN_HOME", some elanHome.toString)]
        }
        if shOut.exitCode != 0 then
          return {
            id := "setup.lean"
            target := "core"
            name := s!"Lean {pinnedLeanVersion} toolchain"
            outcome := .failed
            detail := s!"elan installation failed: {firstLine shOut.stderr}"
            command := some installCmd
          }
        pure (elanHome / "bin/elan")
    let tcOut ← IO.Process.output {
      cmd := elanBin.toString
      args := #["toolchain", "install", pinnedLeanToolchain]
      env := #[("ELAN_HOME", some elanHome.toString)]
    }
    if tcOut.exitCode != 0 then
      return {
        id := "setup.lean"
        target := "core"
        name := s!"Lean {pinnedLeanVersion} toolchain"
        outcome := .failed
        detail := s!"elan toolchain install failed: {firstLine tcOut.stderr}"
        command := some s!"ELAN_HOME=\"{elanHome}\" {elanBin} toolchain install {pinnedLeanToolchain}"
      }
    let prefixOut ← IO.Process.output {
      cmd := elanBin.toString
      args := #["run", pinnedLeanToolchain, "lean", "--print-prefix"]
      env := #[("ELAN_HOME", some elanHome.toString)]
    }
    let installedPrefix := firstLine prefixOut.stdout
    return {
      id := "setup.lean"
      target := "core"
      name := s!"Lean {pinnedLeanVersion} toolchain"
      outcome := .installed
      detail := s!"Installed and pinned {pinnedLeanToolchain}"
      path := some (if installedPrefix.isEmpty then elanHome.toString else installedPrefix)
    }
  catch e =>
    return {
      id := "setup.lean"
      target := "core"
      name := s!"Lean {pinnedLeanVersion} toolchain"
      outcome := .failed
      detail := s!"{e}"
      command := some installCmd
    }

private def setupEmsdk (opts : SetupOptions) : IO SetupStepResult := do
  let tcDir := Toolchain.toolchainsDir
  if let some existing ← findEmsdkDir then
    let emcc := existing / "upstream/emscripten/emcc"
    let ver := (← runProbe emcc.toString #["--version"]).getD ""
    if strContains ver pinnedEmsdkVersion && !opts.force then
      return {
        id := "setup.emsdk"
        target := "web"
        name := s!"Emscripten SDK ({pinnedEmsdkVersion})"
        outcome := .cached
        detail := s!"Pinned emcc {pinnedEmsdkVersion} active ({ver})"
        path := some existing.toString
      }
  let dst := tcDir / s!"emsdk-{pinnedEmsdkVersion}"
  let installCmd :=
    s!"git clone --depth 1 https://github.com/emscripten-core/emsdk.git \"{dst}\" && \"{dst}/emsdk\" install {pinnedEmsdkVersion} && \"{dst}/emsdk\" activate {pinnedEmsdkVersion}"
  if opts.checkOnly || opts.dryRun then
    return {
      id := "setup.emsdk"
      target := "web"
      name := s!"Emscripten SDK ({pinnedEmsdkVersion})"
      outcome := .wouldInstall
      detail := s!"Would install and activate EMSDK {pinnedEmsdkVersion} into {dst}"
      path := some dst.toString
      command := some installCmd
    }
  if opts.offline then
    return {
      id := "setup.emsdk"
      target := "web"
      name := s!"Emscripten SDK ({pinnedEmsdkVersion})"
      outcome := .needsArtifact
      detail := s!"Offline mode: EMSDK {pinnedEmsdkVersion} not found; set EMSDK or LAKEPORT_EMSDK_DIR"
      command := some installCmd
    }
  try
    ensureDiskBacked tcDir
    let staging := tcDir / s!".staging-emsdk-{pinnedEmsdkVersion}"
    let _ ← IO.Process.output { cmd := "rm", args := #["-rf", staging.toString] }
    IO.FS.createDirAll tcDir
    let cloneOut ← IO.Process.output {
      cmd := "git"
      args := #["clone", "--depth", "1", "https://github.com/emscripten-core/emsdk.git", staging.toString]
    }
    if cloneOut.exitCode != 0 then
      return {
        id := "setup.emsdk"
        target := "web"
        name := s!"Emscripten SDK ({pinnedEmsdkVersion})"
        outcome := .failed
        detail := s!"git clone emsdk failed: {firstLine cloneOut.stderr}"
        command := some installCmd
      }
    let emsdkExe := staging / "emsdk"
    let instOut ← IO.Process.output { cmd := emsdkExe.toString, args := #["install", pinnedEmsdkVersion] }
    if instOut.exitCode != 0 then
      return {
        id := "setup.emsdk"
        target := "web"
        name := s!"Emscripten SDK ({pinnedEmsdkVersion})"
        outcome := .failed
        detail := s!"emsdk install {pinnedEmsdkVersion} failed: {firstLine instOut.stderr}"
        command := some installCmd
      }
    let actOut ← IO.Process.output { cmd := emsdkExe.toString, args := #["activate", pinnedEmsdkVersion] }
    if actOut.exitCode != 0 then
      return {
        id := "setup.emsdk"
        target := "web"
        name := s!"Emscripten SDK ({pinnedEmsdkVersion})"
        outcome := .failed
        detail := s!"emsdk activate {pinnedEmsdkVersion} failed: {firstLine actOut.stderr}"
        command := some installCmd
      }
    let _ ← IO.Process.output { cmd := "rm", args := #["-rf", dst.toString] }
    IO.FS.rename staging dst
    return {
      id := "setup.emsdk"
      target := "web"
      name := s!"Emscripten SDK ({pinnedEmsdkVersion})"
      outcome := .installed
      detail := s!"Installed and activated EMSDK {pinnedEmsdkVersion}"
      path := some dst.toString
    }
  catch e =>
    return {
      id := "setup.emsdk"
      target := "web"
      name := s!"Emscripten SDK ({pinnedEmsdkVersion})"
      outcome := .failed
      detail := s!"{e}"
      command := some installCmd
    }

private def setupTailwind (opts : SetupOptions) (platformKey : String) : IO SetupStepResult := do
  let tcDir := Toolchain.toolchainsDir
  let dstDir := tcDir / s!"tailwind-{pinnedTailwindVersion}"
  let exeName := if platformKey.startsWith "win32" then "tailwindcss.exe" else "tailwindcss"
  let dstBin := dstDir / exeName
  if !opts.force then
    if let some existing ← findTailwindBin then
      let ver := (← runProbe existing.toString #["--help"]).getD "installed"
      if strContains ver pinnedTailwindVersion || strContains existing.toString pinnedTailwindVersion then
        return {
          id := "setup.tailwind"
          target := "web"
          name := s!"Tailwind CSS CLI (v{pinnedTailwindVersion})"
          outcome := .cached
          detail := s!"Tailwind CSS v{pinnedTailwindVersion} CLI already cached"
          path := some existing.toString
        }
  let urlOpt ← match ((← IO.getEnv "LAKEPORT_TAILWIND_URL").map strTrim).filter (!·.isEmpty) with
    | some u => pure (some u)
    | none =>
      match tailwindAssetName platformKey with
      | some asset => pure (some s!"https://github.com/tailwindlabs/tailwindcss/releases/download/v{pinnedTailwindVersion}/{asset}")
      | none => pure none
  let some url := urlOpt | do
    return {
      id := "setup.tailwind"
      target := "web"
      name := s!"Tailwind CSS CLI (v{pinnedTailwindVersion})"
      outcome := .osActionRequired
      detail := s!"No official standalone Tailwind CLI asset mapped for host {platformKey}"
      command := some "npm install -D @tailwindcss/cli@4.3.5 tailwindcss@4.3.5"
    }
  let installCmd := s!"curl -fsSL \"{url}\" -o \"{dstBin}\" && chmod +x \"{dstBin}\""
  if opts.checkOnly || opts.dryRun then
    return {
      id := "setup.tailwind"
      target := "web"
      name := s!"Tailwind CSS CLI (v{pinnedTailwindVersion})"
      outcome := .wouldInstall
      detail := s!"Would fetch Tailwind CSS v{pinnedTailwindVersion} from {url} -> {dstBin}"
      path := some dstBin.toString
      command := some installCmd
    }
  try
    ensureDiskBacked tcDir
    IO.FS.createDirAll dstDir
    let tmpBin := dstDir / s!".{exeName}.staging"
    match ← fetchToFile url tmpBin opts.offline with
    | .error e =>
      return {
        id := "setup.tailwind"
        target := "web"
        name := s!"Tailwind CSS CLI (v{pinnedTailwindVersion})"
        outcome := if opts.offline then .needsArtifact else .failed
        detail := e
        command := some installCmd
      }
    | .ok () =>
      if let some expectedSha := ((← IO.getEnv "LAKEPORT_TAILWIND_SHA256").map strTrim).filter (!·.isEmpty) then
        match ← verifyFileSha256 tmpBin expectedSha with
        | .error e =>
          let _ ← IO.Process.output { cmd := "rm", args := #["-f", tmpBin.toString] }
          return {
            id := "setup.tailwind"
            target := "web"
            name := s!"Tailwind CSS CLI (v{pinnedTailwindVersion})"
            outcome := .failed
            detail := e
          }
        | .ok () => pure ()
      let _ ← IO.Process.output { cmd := "chmod", args := #["+x", tmpBin.toString] }
      IO.FS.rename tmpBin dstBin
      let sha ← Ffi.sha256File dstBin.toString
      return {
        id := "setup.tailwind"
        target := "web"
        name := s!"Tailwind CSS CLI (v{pinnedTailwindVersion})"
        outcome := .installed
        detail := s!"Installed Tailwind CSS v{pinnedTailwindVersion} CLI (sha256: {sha})"
        path := some dstBin.toString
      }
  catch e =>
    return {
      id := "setup.tailwind"
      target := "web"
      name := s!"Tailwind CSS CLI (v{pinnedTailwindVersion})"
      outcome := .failed
      detail := s!"{e}"
      command := some installCmd
    }

private def defaultReleaseBaseUrl : String :=
  "https://github.com/lakeport-dev/lakeport/releases/download"

private def defaultReleaseVersion : String := "latest"

private def lookupSha256Sums (sumsText : String) (assetName : String) : Option String := Id.run do
  for line in sumsText.splitOn "\n" do
    let t := strTrim line
    if t.isEmpty || t.startsWith "#" then continue
    let parts := (t.splitOn " ").filter (!·.isEmpty)
    if parts.length >= 2 then
      let hash := parts[0]!.toLower
      let rawName := parts.getLast!
      let cleaned := if rawName.startsWith "*" then strDrop rawName 1 else rawName
      let baseName := (cleaned.splitOn "/").getLast?.getD cleaned
      if baseName == assetName && isValidHex64 hash then
        return some hash
  return none

private def writeManagedToolchainConfig (runtimeDir : System.FilePath) : IO System.FilePath := do
  let tcDir := Toolchain.toolchainsDir
  let cfgOut := tcDir / "toolchain.json"
  let mut fields : List (String × Lean.Json) := []
  if ← Toolchain.leanBin.pathExists then
    fields := fields ++ [("leanTcDir", .str Toolchain.leanTcDir.toString)]
  if let some edir ← findEmsdkDir then
    fields := fields ++ [("emsdkDir", .str edir.toString)]
  if let some tw ← findTailwindBin then
    fields := fields ++ [("tailwindBin", .str tw.toString)]
  let mut shaEntries : List (String × Lean.Json) := []
  let closureCoreCand := runtimeDir / "archives/libLakeportCoreClosure.a"
  let closureLegacyCand := runtimeDir / "archives/libComponentEntry2Closure.a"
  let closureCand := if ← closureCoreCand.pathExists then closureCoreCand else closureLegacyCand
  let stdCand := runtimeDir / "archives/libStd.a"
  let webrtCand := runtimeDir / "webrt"
  let oleanCand := runtimeDir / "lib"
  if ← closureCand.pathExists then
    fields := fields ++ [("closureArchive", .str closureCand.toString)]
    let h ← Ffi.sha256File closureCand.toString
    shaEntries := shaEntries ++ [(closureCand.toString, .str h)]
  if ← stdCand.pathExists then
    fields := fields ++ [("stdArchive", .str stdCand.toString)]
    let h ← Ffi.sha256File stdCand.toString
    shaEntries := shaEntries ++ [(stdCand.toString, .str h)]
  if ← webrtCand.pathExists then
    fields := fields ++ [("webrtDir", .str webrtCand.toString)]
    let leanrt := webrtCand / "build/leanrt/libleanrt.a"
    if ← leanrt.pathExists then
      let h ← Ffi.sha256File leanrt.toString
      shaEntries := shaEntries ++ [(leanrt.toString, .str h)]
  if ← oleanCand.pathExists then
    fields := fields ++ [("oleanBaseSource", .str oleanCand.toString)]
  if !shaEntries.isEmpty then
    fields := fields ++ [("sha256", Lean.Json.mkObj shaEntries)]
  Toolchain.saveJson cfgOut (Lean.Json.mkObj fields)
  return cfgOut

private def resolveRuntimeReleaseUrls (platformKey : String) : IO (String × String × String) := do
  let baseRaw := ((← IO.getEnv "LAKEPORT_RELEASE_BASE_URL").map strTrim).filter (!·.isEmpty)
    |>.getD defaultReleaseBaseUrl
  let base := if baseRaw.endsWith "/" then strTake baseRaw (baseRaw.length - 1) else baseRaw
  let ver := ((← IO.getEnv "LAKEPORT_RELEASE_VERSION").map strTrim).filter (!·.isEmpty)
    |>.getD defaultReleaseVersion
  if ver == "latest" then
    let assetName := s!"lakeport-runtime-{platformKey}.tar.gz"
    return (s!"{base}/latest/{assetName}", s!"{base}/latest/SHA256SUMS.txt", assetName)
  else
    let tag := if ver.startsWith "v" then ver else s!"v{ver}"
    let assetName := s!"lakeport-runtime-{tag}-{platformKey}.tar.gz"
    return (s!"{base}/{tag}/{assetName}", s!"{base}/{tag}/SHA256SUMS.txt", assetName)

private def setupPrebuiltRuntime (opts : SetupOptions) (platformKey : String) : IO SetupStepResult := do
  let tcDir := Toolchain.toolchainsDir
  let runtimeDir := tcDir / "runtime"
  let tarballEnv := ((← IO.getEnv "LAKEPORT_RUNTIME_TARBALL").map strTrim).filter (!·.isEmpty)

  -- If user did not explicitly supply a runtime tarball and managed runtime is already active
  if tarballEnv.isNone && !opts.force then
    if ← (runtimeDir / "manifest.json").pathExists then
      return {
        id := "setup.runtime"
        target := "web"
        name := "Prebuilt Lakeport runtime cache"
        outcome := .cached
        detail := s!"Prebuilt runtime bundle cached in {runtimeDir}"
        path := some runtimeDir.toString
      }
    -- Check if active checkout toolchain.json already provides verified closure & webrt
    let hasClosure ← hasConfiguredResource "closureArchive" "LAKEPORT_CLOSURE_ARCHIVE"
    let hasWebrt ← hasConfiguredResource "webrtDir" "LAKEPORT_WEBRT_DIR"
    if hasClosure && hasWebrt then
      let ok ← try
        Toolchain.validateResource Toolchain.closureArchive
        Toolchain.validateResource Toolchain.stdArchive
        let _ ← Toolchain.checkPins Toolchain.webrtPins "web runtime"
        pure true
      catch _ => pure false
      if ok then
        return {
          id := "setup.runtime"
          target := "web"
          name := "Prebuilt Lakeport runtime cache"
          outcome := .cached
          detail := "Verified prebuilt Wasm runtime & closure archives active via toolchain.json"
          path := some Toolchain.closureArchive.toString
        }

  let (tarballSrc, checksumsUrlOpt, assetName) ← match tarballEnv with
    | some explicit =>
      let bn := (System.FilePath.mk explicit).fileName.getD "lakeport-runtime.tar.gz"
      pure (explicit, none, bn)
    | none =>
      let (url, sumsUrl, asset) ← resolveRuntimeReleaseUrls platformKey
      pure (url, some sumsUrl, asset)

  let localFallbackCmd :=
    "scripts/release/package-cli.sh --with-runtime-tarball --out-dir ~/.cache/lakeport/tasks/release && LAKEPORT_RUNTIME_TARBALL=<tarball> lakeport setup --web"

  if opts.checkOnly || opts.dryRun then
    let verifyNote := match checksumsUrlOpt with
      | some su => s!" (verifying against {su})"
      | none => ""
    return {
      id := "setup.runtime"
      target := "web"
      name := "Prebuilt Lakeport runtime cache"
      outcome := .wouldInstall
      detail := s!"Would fetch & verify prebuilt runtime bundle from {tarballSrc}{verifyNote} -> {runtimeDir}"
      path := some runtimeDir.toString
      command := some s!"LAKEPORT_RUNTIME_TARBALL=\"{tarballSrc}\" lakeport setup --web"
    }

  if opts.offline && (tarballSrc.startsWith "http://" || tarballSrc.startsWith "https://") then
    return {
      id := "setup.runtime"
      target := "web"
      name := "Prebuilt Lakeport runtime cache"
      outcome := .needsArtifact
      detail := s!"Offline mode: cannot download {tarballSrc}; supply a local bundle via LAKEPORT_RUNTIME_TARBALL=/path/to/{assetName}"
      path := some runtimeDir.toString
      command := some localFallbackCmd
    }

  try
    ensureDiskBacked tcDir
    IO.FS.createDirAll tcDir
    let stagedTar := tcDir / ".staging-runtime.tar.gz"
    let stagedSums := tcDir / ".staging-runtime-SHA256SUMS.txt"
    let stagedDir := tcDir / ".staging-runtime-dir"
    let _ ← IO.Process.output { cmd := "rm", args := #["-rf", stagedTar.toString, stagedSums.toString, stagedDir.toString] }

    -- Resolve expected SHA-256 from LAKEPORT_RUNTIME_SHA256 or release SHA256SUMS.txt
    let mut expectedShaOpt := ((← IO.getEnv "LAKEPORT_RUNTIME_SHA256").map strTrim).filter (!·.isEmpty)
    if expectedShaOpt.isNone then
      if let some sumsUrl := checksumsUrlOpt then
        match ← fetchToFile sumsUrl stagedSums opts.offline with
        | .ok () =>
          let sumsText ← IO.FS.readFile stagedSums
          let _ ← IO.Process.output { cmd := "rm", args := #["-f", stagedSums.toString] }
          match lookupSha256Sums sumsText assetName with
          | some h => expectedShaOpt := some h
          | none =>
            return {
              id := "setup.runtime"
              target := "web"
              name := "Prebuilt Lakeport runtime cache"
              outcome := .needsArtifact
              detail := s!"Release SHA256SUMS.txt ({sumsUrl}) does not list {assetName}; build locally or set LAKEPORT_RUNTIME_TARBALL"
              path := some runtimeDir.toString
              command := some localFallbackCmd
            }
        | .error e =>
          let _ ← IO.Process.output { cmd := "rm", args := #["-f", stagedSums.toString] }
          return {
            id := "setup.runtime"
            target := "web"
            name := "Prebuilt Lakeport runtime cache"
            outcome := .needsArtifact
            detail := s!"Release checksums unavailable ({e}); runtime tarball may not be published for {platformKey} yet — set LAKEPORT_RUNTIME_TARBALL or build locally"
            path := some runtimeDir.toString
            command := some localFallbackCmd
          }

    match ← fetchToFile tarballSrc stagedTar opts.offline with
    | .error e =>
      let _ ← IO.Process.output { cmd := "rm", args := #["-f", stagedTar.toString] }
      return {
        id := "setup.runtime"
        target := "web"
        name := "Prebuilt Lakeport runtime cache"
        outcome := if checksumsUrlOpt.isSome then .needsArtifact else .failed
        detail := s!"Failed to fetch {tarballSrc}: {e}"
        path := some runtimeDir.toString
        command := some localFallbackCmd
      }
    | .ok () =>
      if let some expectedSha := expectedShaOpt then
        match ← verifyFileSha256 stagedTar expectedSha with
        | .error e =>
          let _ ← IO.Process.output { cmd := "rm", args := #["-f", stagedTar.toString] }
          return {
            id := "setup.runtime"
            target := "web"
            name := "Prebuilt Lakeport runtime cache"
            outcome := .failed
            detail := e
          }
        | .ok () => pure ()
      match ← safeExtractTarGz stagedTar stagedDir with
      | .error e =>
        let _ ← IO.Process.output { cmd := "rm", args := #["-rf", stagedTar.toString, stagedDir.toString] }
        return {
          id := "setup.runtime"
          target := "web"
          name := "Prebuilt Lakeport runtime cache"
          outcome := .failed
          detail := e
        }
      | .ok () =>
        let _ ← IO.Process.output { cmd := "rm", args := #["-rf", runtimeDir.toString, stagedTar.toString] }
        IO.FS.rename stagedDir runtimeDir
        let cfgPath ← writeManagedToolchainConfig runtimeDir
        return {
          id := "setup.runtime"
          target := "web"
          name := "Prebuilt Lakeport runtime cache"
          outcome := .installed
          detail := s!"Verified and extracted runtime bundle ({assetName}) and wrote {cfgPath}"
          path := some runtimeDir.toString
        }
  catch e =>
    return {
      id := "setup.runtime"
      target := "web"
      name := "Prebuilt Lakeport runtime cache"
      outcome := .failed
      detail := s!"{e}"
    }

private def setupOsTarget (target : String) (report : DoctorReport) : Array SetupStepResult :=
  let checks := report.checks.filter (·.target == target)
  checks.map fun c =>
    match c.status with
    | .ok =>
      { id := s!"setup.{c.id}", target := target, name := c.name, outcome := .cached, detail := c.found, path := c.path }
    | _ =>
      { id := s!"setup.{c.id}", target := target, name := c.name, outcome := .osActionRequired, detail := s!"{c.found} (expected: {c.expected})", path := c.path, command := c.remediation }

/-! ## Execution & Reporting -/

def runSetup (opts : SetupOptions) : IO UInt32 := do
  if opts.showHelp then
    IO.println usageText
    return 0
  let platformKey ← detectPlatformKey
  let mut steps : Array SetupStepResult := #[]

  -- Core Lean 4.35.0 is required for every target
  steps := steps.push (← setupLean opts)

  if opts.targets.contains "web" then
    steps := steps.push (← setupEmsdk opts)
    steps := steps.push (← setupTailwind opts platformKey)
    steps := steps.push (← setupPrebuiltRuntime opts platformKey)

  let osTargets := opts.targets.filter (fun t => t == "android" || t == "ios" || t == "desktop")
  if !osTargets.isEmpty then
    let docRep ← Doctor.runChecks osTargets
    for t in osTargets do
      steps := steps ++ setupOsTarget t docRep

  let installedCnt := (steps.filter (·.outcome == .installed)).size
  let cachedCnt := (steps.filter (·.outcome == .cached)).size
  let planCnt := (steps.filter (·.outcome == .wouldInstall)).size
  let osCnt := (steps.filter (·.outcome == .osActionRequired)).size
  let artCnt := (steps.filter (·.outcome == .needsArtifact)).size
  let failCnt := (steps.filter (·.outcome == .failed)).size

  let modeStr := if opts.checkOnly then "check" else if opts.dryRun then "dry-run" else "apply"
  let allReady := failCnt == 0 && planCnt == 0 && artCnt == 0 && osCnt == 0

  if opts.jsonOut then
    let j := Lean.Json.mkObj [
      ("schema", .str "lakeport.setup/1"),
      ("mode", .str modeStr),
      ("platform", .str platformKey),
      ("toolchainsDir", .str Toolchain.toolchainsDir.toString),
      ("targets", .arr (opts.targets.map .str)),
      ("ready", .bool allReady),
      ("summary", Lean.Json.mkObj [
        ("installed", .num installedCnt),
        ("cached", .num cachedCnt),
        ("planned", .num planCnt),
        ("osActionRequired", .num osCnt),
        ("needsArtifact", .num artCnt),
        ("failed", .num failCnt)
      ]),
      ("steps", .arr (steps.map SetupStepResult.toJson))
    ]
    IO.println (j.pretty 2)
  else
    let tgtStr := ", ".intercalate opts.targets.toList
    IO.println s!"Lakeport Setup ({modeStr} | {platformKey} | targets: {tgtStr})"
    IO.println s!"  Cache dir: {Toolchain.toolchainsDir}"
    IO.println ""
    for s in steps do
      let pNote := match s.path with | some p => s!" ({p})" | none => ""
      IO.println s!"  {s.outcome.badge} {s.name}: {s.detail}{pNote}"
      if let some cmd := s.command then
        if s.outcome != .cached && s.outcome != .installed then
          IO.println s!"              run: {cmd}"
    IO.println ""
    IO.println s!"Summary: {installedCnt} installed, {cachedCnt} cached, {planCnt} planned, {osCnt} OS-native action(s), {artCnt} artifact(s) needed, {failCnt} failed"

  if failCnt > 0 then
    return 1
  if opts.checkOnly && !allReady then
    return 1
  return 0

def run (args : List String) : IO UInt32 := do
  match parseArgs args with
  | .ok opts => runSetup opts
  | .error e =>
    IO.eprintln s!"lakeport setup: {e}"
    IO.eprintln usageText
    return 2

end LakeportCli.Setup
