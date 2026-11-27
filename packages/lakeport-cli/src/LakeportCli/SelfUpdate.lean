import Lean.Data.Json
import LakeportCli.Ffi
import LakeportCli.Types
import LakeportCli.Toolchain
import LakeportCli.Setup

/-!
# `LakeportCli.SelfUpdate` — Transactional CLI `upgrade` and `rollback`

Implements standalone `lakeport upgrade` and `lakeport rollback` compatible with
`scripts/install.sh`'s generation directory layout:

- `<prefix>/releases/<gen-id>/{bin,lib,.lakeport-gen.meta}`
- `<prefix>/current`  -> `releases/<gen-id>` (atomic `rename(2)` symlink swap)
- `<prefix>/previous` -> `releases/<prev-gen-id>` (atomic `rename(2)` symlink swap)
- `<prefix>/bin`      -> `current/bin`
- `<prefix>/lib`      -> `current/lib`
- `<prefix>/.install.lock/{pid,host}` + `<prefix>/.tx-journal`

Security & integrity invariants:
- Refuses `/` and `/dev/shm` paths (`Toolchain.assertNotDevShm`).
- Verifies candidate archive SHA-256 against `SHA256SUMS.txt` (or `<archive>.sha256` sidecar)
  BEFORE inspecting or extracting any archive bytes. Note: `SHA256SUMS.txt` from the same
  source authority verifies byte integrity (corruption/truncation detection), not independent
  publisher cryptographic signature authenticity.
- Inspects `tar` member types, permission bits, and normalized relative paths before extraction
  (no symlinks, hardlinks, special files, setuid/setgid/sticky bits, traversal, or unexpected
  entries outside `bin/`, `lib/`, and root metadata).
- Verifies native binary header format (ELF64 / Mach-O / PE) and isolated `--version` smoke
  execution BEFORE acquiring the prefix lock or mutating any active generation.
-/

namespace LakeportCli.SelfUpdate

def defaultReleaseBaseUrl : String := "https://github.com/lakeport/lakeport/releases"

def upgradeUsageText : String :=
  "Upgrade a managed Lakeport CLI installation transactionally with SHA-256 verification\n\n" ++
  "Usage:\n" ++
  "  lakeport upgrade [--version <v>] [--prefix <dir>] [--source <url-or-file>] [--dry-run]\n\n" ++
  "Options:\n" ++
  "  --version <ver>        Release version to install (e.g. v1.0.1, default: latest)\n" ++
  "  --prefix, --dir <dir>  Managed install prefix (default: active prefix or ~/.lakeport)\n" ++
  "  --source <url-or-file> Release base URL, local release directory, or archive file/URL\n" ++
  "  --dry-run              Print resolved target, source, and generation plan without changes\n" ++
  "  --help, -h             Show this help message\n"

def rollbackUsageText : String :=
  "Atomically roll back a managed Lakeport CLI installation to its previous generation\n\n" ++
  "Usage:\n" ++
  "  lakeport rollback [--prefix <dir>] [--dry-run]\n\n" ++
  "Options:\n" ++
  "  --prefix, --dir <dir>  Managed install prefix (default: active prefix or ~/.lakeport)\n" ++
  "  --dry-run              Print current and previous generations without modifying disk\n" ++
  "  --help, -h             Show this help message\n"

structure UpgradeOptions where
  version : String := "latest"
  prefixOpt : Option String := none
  sourceOpt : Option String := none
  dryRun : Bool := false
  showHelp : Bool := false
  deriving Repr, Inhabited

structure RollbackOptions where
  prefixOpt : Option String := none
  dryRun : Bool := false
  showHelp : Bool := false
  deriving Repr, Inhabited

def parseUpgradeArgs (args : List String) : Except String UpgradeOptions := do
  let mut opts : UpgradeOptions := {}
  let mut rest := args
  while !rest.isEmpty do
    match rest with
    | "--help" :: _ | "-h" :: _ =>
      return { opts with showHelp := true }
    | "--dry-run" :: tl =>
      opts := { opts with dryRun := true }
      rest := tl
    | "--version" :: v :: tl =>
      opts := { opts with version := v }
      rest := tl
    | ["--version"] =>
      throw "missing value for --version"
    | "--prefix" :: v :: tl | "--dir" :: v :: tl =>
      opts := { opts with prefixOpt := some v }
      rest := tl
    | ["--prefix"] | ["--dir"] =>
      throw s!"missing value for {rest.head!}"
    | "--source" :: v :: tl | "--base-url" :: v :: tl =>
      opts := { opts with sourceOpt := some v }
      rest := tl
    | ["--source"] | ["--base-url"] =>
      throw s!"missing value for {rest.head!}"
    | hd :: tl =>
      if hd.startsWith "--version=" then
        opts := { opts with version := strDrop hd 10 }
        rest := tl
      else if hd.startsWith "--prefix=" then
        opts := { opts with prefixOpt := some (strDrop hd 9) }
        rest := tl
      else if hd.startsWith "--dir=" then
        opts := { opts with prefixOpt := some (strDrop hd 6) }
        rest := tl
      else if hd.startsWith "--source=" then
        opts := { opts with sourceOpt := some (strDrop hd 9) }
        rest := tl
      else if hd.startsWith "--base-url=" then
        opts := { opts with sourceOpt := some (strDrop hd 11) }
        rest := tl
      else
        throw s!"unknown option '{hd}'"
    | [] => break
  let validVer ← Setup.validateVersionToken (strTrim opts.version)
  return { opts with version := validVer }

def parseRollbackArgs (args : List String) : Except String RollbackOptions := do
  let mut opts : RollbackOptions := {}
  let mut rest := args
  while !rest.isEmpty do
    match rest with
    | "--help" :: _ | "-h" :: _ =>
      return { opts with showHelp := true }
    | "--dry-run" :: tl =>
      opts := { opts with dryRun := true }
      rest := tl
    | "--prefix" :: v :: tl | "--dir" :: v :: tl =>
      opts := { opts with prefixOpt := some v }
      rest := tl
    | ["--prefix"] | ["--dir"] =>
      throw s!"missing value for {rest.head!}"
    | hd :: tl =>
      if hd.startsWith "--prefix=" then
        opts := { opts with prefixOpt := some (strDrop hd 9) }
        rest := tl
      else if hd.startsWith "--dir=" then
        opts := { opts with prefixOpt := some (strDrop hd 6) }
        rest := tl
      else
        throw s!"unknown option '{hd}'"
    | [] => break
  return opts

private def normalizeLexicalAbs (cwd : System.FilePath) (raw : String) : System.FilePath := Id.run do
  let p := System.FilePath.mk raw
  let combined := if p.isRelative then (cwd / p).toString else raw
  let mut stack : Array String := #[]
  for seg in combined.splitOn "/" do
    if seg.isEmpty || seg == "." then
      continue
    else if seg == ".." then
      if !stack.isEmpty then stack := stack.pop
    else
      stack := stack.push seg
  if stack.isEmpty then
    return System.FilePath.mk "/"
  else
    return System.FilePath.mk ("/" ++ "/".intercalate stack.toList)

/-- Infer default install prefix:
    1. Explicit `--prefix <dir>`
    2. `LAKEPORT_INSTALL_ROOT` environment variable
    3. Enclosing managed prefix if `IO.appPath` lives inside `<root>/releases/<gen>/bin/lakeport`
       or `<root>/current/bin/lakeport`
    4. `~/.lakeport` (or `%LOCALAPPDATA%\lakeport` on Windows) -/
private def resolveInstallPrefix (explicitOpt : Option String) : IO System.FilePath := do
  let cwd ← IO.currentDir
  if let some raw := explicitOpt then
    let t := strTrim raw
    if t.isEmpty then
      throw <| IO.userError "install prefix cannot be empty"
    let abs := normalizeLexicalAbs cwd t
    if abs.toString == "/" then
      throw <| IO.userError "refusing '/' as install prefix"
    Toolchain.assertNotDevShm "install prefix" abs
    return abs
  if let some envRoot := ((← IO.getEnv "LAKEPORT_INSTALL_ROOT").map strTrim).filter (!·.isEmpty) then
    let abs := normalizeLexicalAbs cwd envRoot
    if abs.toString == "/" then
      throw <| IO.userError "refusing '/' as install prefix"
    Toolchain.assertNotDevShm "LAKEPORT_INSTALL_ROOT" abs
    return abs
  -- Check if running from `<prefix>/releases/<gen>/bin/lakeport` or `<prefix>/current/bin/lakeport`
  let selfPath ← try IO.FS.realPath (← IO.appPath) catch _ => IO.appPath
  if let some binDir := selfPath.parent then
    if binDir.fileName == some "bin" then
      if let some genOrRoot := binDir.parent then
        if let some maybeReleases := genOrRoot.parent then
          if maybeReleases.fileName == some "releases" then
            if let some rootDir := maybeReleases.parent then
              if !(← Toolchain.isDevShmPath rootDir) && rootDir.toString != "/" then
                return rootDir
        if (← Ffi.isSymlink (genOrRoot / "current").toString) || (← (genOrRoot / "releases").isDir) then
          if !(← Toolchain.isDevShmPath genOrRoot) && genOrRoot.toString != "/" then
            return genOrRoot
  let fallback :=
    if System.Platform.isWindows then
      Toolchain.cacheHome / "lakeport-cli"
    else
      Toolchain.userHome / ".lakeport"
  Toolchain.assertNotDevShm "default install prefix" fallback
  return fallback

private def detectHostTarget : IO String := do
  if System.Platform.isWindows then
    return "win32-x64"
  let osRes ← IO.Process.output { cmd := "uname", args := #["-s"] }
  let archRes ← IO.Process.output { cmd := "uname", args := #["-m"] }
  if osRes.exitCode != 0 || archRes.exitCode != 0 then
    throw <| IO.userError "failed to detect host OS/architecture via uname"
  let osStr ← match strTrim osRes.stdout with
    | "Linux" => pure "linux"
    | "Darwin" => pure "darwin"
    | other => throw <| IO.userError s!"unsupported OS '{other}'"
  let mut archStr ← match strTrim archRes.stdout with
    | "x86_64" | "amd64" => pure "x64"
    | "aarch64" | "arm64" => pure "arm64"
    | other => throw <| IO.userError s!"unsupported CPU architecture '{other}'"
  if osStr == "darwin" && archStr == "x64" then
    let tr ← try IO.Process.output { cmd := "sysctl", args := #["-n", "sysctl.proc_translated"] }
      catch _ => pure { exitCode := 1, stdout := "0", stderr := "" }
    if tr.exitCode == 0 && strTrim tr.stdout == "1" then
      archStr := "arm64"
  return s!"{osStr}-{archStr}"

structure ResolvedUpgradeSource where
  archiveName : String
  archiveSource : String
  checksumsSource : String
  isSingleHashSidecar : Bool := false
  deriving Repr, Inhabited

private def isArchiveFilename (s : String) : Bool :=
  s.endsWith ".tar.gz" || s.endsWith ".tgz" || s.endsWith ".zip"

private def resolveUpgradeSource (target ver rawSource : String) : IO ResolvedUpgradeSource := do
  let cwd ← IO.currentDir
  let trimmed := Setup.stripTrailingSlashes (strTrim rawSource)
  if trimmed.isEmpty then
    throw <| IO.userError "upgrade source cannot be empty"
  if Setup.hasControlOrWhitespace trimmed then
    throw <| IO.userError s!"upgrade source contains whitespace or control characters: '{trimmed}'"

  -- Case 1: Direct archive file or URL (`--source /path/to/lakeport-1.0.1-linux-x64.tar.gz`)
  let isHttp := trimmed.startsWith "http://" || trimmed.startsWith "https://"
  let isFileUrl := trimmed.startsWith "file://"
  let localCandidateOpt : Option System.FilePath :=
    if isHttp then none
    else if isFileUrl then some (normalizeLexicalAbs cwd (strDrop trimmed 7))
    else some (normalizeLexicalAbs cwd trimmed)

  if let some lp := localCandidateOpt then
    Toolchain.assertNotDevShm "upgrade source" lp

  let isDirectArchive ← do
    if isArchiveFilename trimmed then
      pure true
    else if let some lp := localCandidateOpt then
      if (← lp.pathExists) && !(← lp.isDir) then pure true else pure false
    else
      pure false

  if isDirectArchive then
    if isHttp then
      let parts := trimmed.splitOn "/"
      let name := parts.getLastD ""
      if !Setup.isSafeBasename name then
        throw <| IO.userError s!"unsafe archive basename in URL: '{trimmed}'"
      let base := "/".intercalate parts.dropLast
      return {
        archiveName := name
        archiveSource := trimmed
        checksumsSource := s!"{base}/SHA256SUMS.txt"
        isSingleHashSidecar := false
      }
    else
      let lp := localCandidateOpt.get!
      let some name := lp.fileName
        | throw <| IO.userError s!"invalid archive path: {lp}"
      let par := lp.parent.getD (System.FilePath.mk ".")
      let sumsInDir := par / "SHA256SUMS.txt"
      let sidecar := System.FilePath.mk (lp.toString ++ ".sha256")
      let (sumsPath, isSidecar) ← do
        if ← sumsInDir.pathExists then pure (sumsInDir, false)
        else if ← sidecar.pathExists then pure (sidecar, true)
        else pure (sumsInDir, false)
      let pfx := if isFileUrl then "file://" else ""
      return {
        archiveName := name
        archiveSource := pfx ++ lp.toString
        checksumsSource := pfx ++ sumsPath.toString
        isSingleHashSidecar := isSidecar
      }

  -- Case 2: Base URL or local directory (matches `scripts/install.sh` layout)
  let ext := if target.startsWith "win32-" then ".zip" else ".tar.gz"
  let archiveName :=
    if ver == "latest" then s!"lakeport-{target}{ext}"
    else s!"lakeport-{ver}-{target}{ext}"

  if let some localDir := localCandidateOpt then
    let candidates : Array System.FilePath :=
      if ver == "latest" then
        #[localDir / "latest/download", localDir / "latest", localDir]
      else
        #[localDir / "download" / ver, localDir / ver, localDir]
    let mut chosen := if ver == "latest" then localDir / "latest" else localDir / ver
    for c in candidates do
      if ← (c / archiveName).pathExists then
        chosen := c
        break
    let pfx := if isFileUrl then "file://" else ""
    return {
      archiveName
      archiveSource := pfx ++ (chosen / archiveName).toString
      checksumsSource := pfx ++ (chosen / "SHA256SUMS.txt").toString
      isSingleHashSidecar := false
    }

  let baseSpec ← match Setup.normalizeReleaseBaseUrl trimmed with
    | .ok s => pure s
    | .error e => throw <| IO.userError e
  let resolvedBase :=
    match baseSpec.kind with
    | .githubReleases =>
      if ver == "latest" then s!"{baseSpec.normalizedBase}/latest/download"
      else s!"{baseSpec.normalizedBase}/download/{ver}"
    | .httpMirror =>
      if ver == "latest" then s!"{baseSpec.normalizedBase}/latest"
      else s!"{baseSpec.normalizedBase}/{ver}"
    | .localDir =>
      if ver == "latest" then s!"{baseSpec.normalizedBase}/latest"
      else s!"{baseSpec.normalizedBase}/{ver}"
  return {
    archiveName
    archiveSource := s!"{resolvedBase}/{archiveName}"
    checksumsSource := s!"{resolvedBase}/SHA256SUMS.txt"
    isSingleHashSidecar := false
  }

private def makeDiskStagingDir (tag : String) : IO System.FilePath := do
  let defaultTmp := Toolchain.cacheHome / "lakeport/tmp"
  let envTmp := (← IO.getEnv "TMPDIR").map strTrim |>.filter (!·.isEmpty)
  let mut base := match envTmp with
    | some t => System.FilePath.mk t
    | none => defaultTmp
  if ← Toolchain.isDevShmPath base then
    base := defaultTmp
  Toolchain.assertNotDevShm "SelfUpdate staging base" base
  IO.FS.createDirAll base
  let pid ← IO.Process.getPID
  let ts ← Ffi.nowMs
  let dir := base / s!"lakeport-{tag}-{pid}-{ts}"
  if ← dir.pathExists then
    IO.FS.removeDirAll dir
  IO.FS.createDirAll dir
  return dir

private def fetchToFile (src : String) (dst : System.FilePath) (tmpDir : System.FilePath) : IO Unit := do
  if src.startsWith "http://" || src.startsWith "https://" then
    let r ← IO.Process.output {
      cmd := "curl"
      args := #[
        "-fsSL",
        "--proto", "=https,http",
        "--proto-redir", "=https,http",
        "--retry", "3",
        "--connect-timeout", "15",
        "-o", dst.toString,
        src
      ]
      env := #[("TMPDIR", some tmpDir.toString)]
    }
    if r.exitCode != 0 then
      throw <| IO.userError s!"failed to download {src}: {strTrim r.stderr}"
  else
    let localPath := System.FilePath.mk (if src.startsWith "file://" then strDrop src 7 else src)
    Toolchain.assertNotDevShm "source file" localPath
    if !(← localPath.pathExists) || (← localPath.isDir) then
      throw <| IO.userError s!"source file not found: {localPath}"
    Toolchain.copyFileVerified localPath dst
  let sz := (← dst.metadata).byteSize.toNat
  if sz == 0 then
    throw <| IO.userError s!"downloaded asset is empty: {src}"

private def parseExpectedArchiveSha (sumsFile : System.FilePath) (archiveName : String) (isSidecar : Bool) : IO String := do
  let raw ← IO.FS.readFile sumsFile
  if isSidecar then
    let tok := strTrim ((raw.splitOn " ").headD "")
    let tok := strTrim ((tok.splitOn "\t").headD "")
    let tok := strTrim ((tok.splitOn "\n").headD "")
    let lower := tok.toLower
    if !Setup.isValidHex64 lower then
      throw <| IO.userError s!"invalid SHA-256 sidecar '{sumsFile}'"
    return lower
  match Setup.parseSha256SumsStrict raw with
  | .error e => throw <| IO.userError e
  | .ok entries =>
    match entries.toList.find? (fun (n, _) => n == archiveName) with
    | some (_, h) => return h
    | none => throw <| IO.userError s!"missing SHA-256 entry for '{archiveName}' in {sumsFile}"

private def isAllowedCliTarRelPath (norm : String) : Bool :=
  norm == "bin" || norm.startsWith "bin/" ||
  norm == "lib" || norm.startsWith "lib/" ||
  norm == "checksums.json" || norm == "manifest.json" ||
  norm == "MANIFEST.sha256" || norm == "LICENSE" || norm == "README.md"

private def validateAndExtractCliTar (archivePath extractDir tmpDir : System.FilePath) : IO Unit := do
  let tNames ← IO.Process.output {
    cmd := "tar", args := #["-tzf", archivePath.toString],
    env := #[("TMPDIR", some tmpDir.toString), ("LC_ALL", some "C")]
  }
  if tNames.exitCode != 0 then
    throw <| IO.userError s!"corrupt or truncated tar.gz archive: {strTrim tNames.stderr}"
  let tVerb ← IO.Process.output {
    cmd := "tar", args := #["-tvzf", archivePath.toString],
    env := #[("TMPDIR", some tmpDir.toString), ("LC_ALL", some "C")]
  }
  if tVerb.exitCode != 0 then
    throw <| IO.userError s!"failed to inspect tar.gz archive entries: {strTrim tVerb.stderr}"

  let nameLines := Setup.splitOutputLines tNames.stdout
  let verbLines := Setup.splitOutputLines tVerb.stdout
  if nameLines.isEmpty then
    throw <| IO.userError "archive is empty"
  if nameLines.size != verbLines.size then
    throw <| IO.userError "archive contains malformed entry names (line-count mismatch)"

  let mut seen : Array String := #[]
  for i in [0:nameLines.size] do
    let vline := Setup.pureDropRightWhile verbLines[i]! (· == '\r')
    let nline := Setup.pureDropRightWhile nameLines[i]! (· == '\r')
    if (vline.splitOn " link to ").length > 1 then
      throw <| IO.userError s!"unsafe tar hardlink entry rejected: {vline}"
    match vline.toList with
    | [] => throw <| IO.userError s!"malformed tar verbose entry: {vline}"
    | ftype :: rest =>
      if rest.length < 9 then
        throw <| IO.userError s!"malformed tar mode in entry: {vline}"
      if ftype != '-' && ftype != 'd' then
        throw <| IO.userError s!"unsafe tar entry type '{ftype}' rejected: {nline}"
      if !Setup.isSafeTarModeChars (rest.take 9) then
        throw <| IO.userError s!"unsafe setuid/setgid/sticky tar entry rejected: {vline}"
      let isDir := ftype == 'd'
      match Setup.normalizeTarMemberPath nline isDir with
      | .error e => throw <| IO.userError e
      | .ok none => pure ()
      | .ok (some norm) =>
        if !isAllowedCliTarRelPath norm then
          throw <| IO.userError s!"unexpected archive entry outside bin/ and lib/ rejected: {nline}"
        if seen.contains norm then
          throw <| IO.userError s!"duplicate tar archive entry rejected: {norm}"
        seen := seen.push norm

  IO.FS.createDirAll extractDir
  let helpOut ← IO.Process.output { cmd := "tar", args := #["--help"] }
  let helpTxt := helpOut.stdout ++ helpOut.stderr
  let mut tarArgs : Array String := #["-xzf", archivePath.toString]
  if (helpTxt.splitOn "--no-same-owner").length > 1 then
    tarArgs := tarArgs.push "--no-same-owner"
  if (helpTxt.splitOn "--no-same-permissions").length > 1 then
    tarArgs := tarArgs.push "--no-same-permissions"
  tarArgs := tarArgs ++ #["-C", extractDir.toString]
  let ex ← IO.Process.output {
    cmd := "tar", args := tarArgs,
    env := #[("TMPDIR", some tmpDir.toString), ("LC_ALL", some "C")]
  }
  if ex.exitCode != 0 then
    throw <| IO.userError s!"failed to extract archive: {strTrim ex.stderr}"

  -- Post-extraction symlink audit (iterative worklist; total without recursion)
  let mut pendingDirs : Array System.FilePath := #[extractDir]
  while !pendingDirs.isEmpty do
    let d := pendingDirs[pendingDirs.size - 1]!
    pendingDirs := pendingDirs.pop
    for e in (← d.readDir) do
      if ← Ffi.isSymlink e.path.toString then
        throw <| IO.userError s!"post-extraction check rejected symlink: {e.path}"
      if ← e.path.isDir then
        pendingDirs := pendingDirs.push e.path

private def validateNativeBinaryFormat (binPath : System.FilePath) (target : String) : IO Unit := do
  let bytes ← IO.FS.readBinFile binPath
  if bytes.size < 20 then
    throw <| IO.userError s!"binary too small: {binPath}"
  let b0 := bytes.get! 0
  let b1 := bytes.get! 1
  let b2 := bytes.get! 2
  let b3 := bytes.get! 3
  -- Allow `#!` POSIX wrapper scripts in synthetic test fixtures (matching `scripts/install.sh:732`)
  if b0 == 0x23 && b1 == 0x21 then
    return ()
  if b0 == 0x7F && b1 == 0x45 && b2 == 0x4C && b3 == 0x46 then
    if !target.startsWith "linux-" then
      throw <| IO.userError s!"ELF binary in archive does not match target '{target}'"
    if bytes.get! 4 != 0x02 || bytes.get! 5 != 0x01 then
      throw <| IO.userError s!"ELF binary is not 64-bit little-endian: {binPath}"
    let emLo := bytes.get! 18
    let emHi := bytes.get! 19
    if target == "linux-x64" && !(emLo == 0x3E && emHi == 0x00) then
      throw <| IO.userError "ELF machine does not match linux-x64 (expected EM_X86_64)"
    if target == "linux-arm64" && !(emLo == 0xB7 && emHi == 0x00) then
      throw <| IO.userError "ELF machine does not match linux-arm64 (expected EM_AARCH64)"
    return ()
  let isMachO :=
    (b0 == 0xCF && b1 == 0xFA && b2 == 0xED && b3 == 0xFE) ||
    (b0 == 0xFE && b1 == 0xED && b2 == 0xFA && b3 == 0xCF) ||
    (b0 == 0xCA && b1 == 0xFE && b2 == 0xBA && b3 == 0xBE)
  if isMachO then
    if !target.startsWith "darwin-" then
      throw <| IO.userError s!"Mach-O binary in archive does not match target '{target}'"
    return ()
  if b0 == 0x4D && b1 == 0x5A then
    if !target.startsWith "win32-" then
      throw <| IO.userError s!"Windows PE binary cannot be installed on '{target}'"
    return ()
  throw <| IO.userError s!"unsupported or corrupt binary format in '{binPath}'"

private def validateInArchiveChecksums (extractDir : System.FilePath) (target ver : String) : IO Unit := do
  let manifestSha := extractDir / "MANIFEST.sha256"
  if ← manifestSha.pathExists then
    let entries ← match Setup.parseSha256SumsStrict (← IO.FS.readFile manifestSha) with
      | .ok es => pure es
      | .error _ =>
        -- `MANIFEST.sha256` may contain relative paths like `bin/lakeport`
        let raw ← IO.FS.readFile manifestSha
        let mut parsed : Array (String × String) := #[]
        for line in raw.splitOn "\n" do
          let t := strTrim (Setup.pureDropRightWhile line (· == '\r'))
          if t.isEmpty || t.startsWith "#" then continue
          let toks := (t.splitOn " ").filter (!·.isEmpty)
          if toks.length < 2 then
            throw <| IO.userError s!"malformed MANIFEST.sha256 line: {t}"
          let sha := toks[0]!.toLower
          let mut rel := toks[1]!
          if rel.startsWith "*" then rel := strDrop rel 1
          if rel.startsWith "./" then rel := strDrop rel 2
          if !Setup.isValidHex64 sha || !Setup.isSafeRelPath rel then
            throw <| IO.userError s!"invalid entry in MANIFEST.sha256: {t}"
          parsed := parsed.push (rel, sha)
        if parsed.isEmpty then throw <| IO.userError "MANIFEST.sha256 is empty"
        pure parsed
    for (rel, expectedSha) in entries do
      let fp := extractDir / rel
      if !(← fp.pathExists) || (← Ffi.isSymlink fp.toString) then
        throw <| IO.userError s!"missing required file declared in MANIFEST.sha256: {rel}"
      let actual ← Ffi.sha256File fp.toString
      if actual.toLower != expectedSha.toLower then
        throw <| IO.userError s!"SHA-256 mismatch for {rel} against MANIFEST.sha256"

  let checksumsJson := extractDir / "checksums.json"
  if ← checksumsJson.pathExists then
    let j ← Toolchain.loadJson checksumsJson
    if let .ok cTarget := j.getObjValAs? String "target" then
      if !cTarget.isEmpty && cTarget != target then
        throw <| IO.userError s!"archive checksums.json target '{cTarget}' does not match '{target}'"
    if let .ok cStatus := j.getObjValAs? String "status" then
      if !cStatus.isEmpty && cStatus != "built" then
        throw <| IO.userError s!"archive checksums.json status is '{cStatus}' (expected 'built')"
    if ver != "latest" then
      if let .ok cVer := j.getObjValAs? String "version" then
        if !cVer.isEmpty && cVer != ver then
          throw <| IO.userError s!"archive checksums.json version '{cVer}' does not match '{ver}'"
    let filesObj ← match j.getObjVal? "files" with
      | .ok o => pure o
      | .error _ => throw <| IO.userError "archive checksums.json missing 'files' map"
    let kvs := jsonObjToArray filesObj
    if kvs.isEmpty then
      throw <| IO.userError "archive checksums.json declares zero files"
    for (rel, v) in kvs do
      let expectedSha ← match v.getStr? with
        | .ok s => pure s.toLower
        | .error _ => throw <| IO.userError s!"checksums.json non-string hash for {rel}"
      if !Setup.isSafeRelPath rel || !Setup.isValidHex64 expectedSha then
        throw <| IO.userError s!"invalid entry '{rel}' in checksums.json"
      let fp := extractDir / rel
      if !(← fp.pathExists) || (← Ffi.isSymlink fp.toString) then
        throw <| IO.userError s!"missing file declared in checksums.json: {rel}"
      let actual ← Ffi.sha256File fp.toString
      if actual.toLower != expectedSha then
        throw <| IO.userError s!"SHA-256 mismatch for {rel} against checksums.json"

private def runSmokeVersionClean (binPath tmpDir : System.FilePath) : IO String := do
  let r ← IO.Process.output {
    cmd := binPath.toString
    args := #["--version"]
    env := #[
      ("LD_LIBRARY_PATH", none),
      ("DYLD_LIBRARY_PATH", none),
      ("DYLD_FALLBACK_LIBRARY_PATH", none),
      ("TMPDIR", some tmpDir.toString)
    ]
  }
  if r.exitCode != 0 then
    throw <| IO.userError s!"smoke check failed ('{binPath} --version' exited {r.exitCode}): {strTrim r.stderr}"
  let out := strTrim r.stdout
  if out.isEmpty then
    throw <| IO.userError s!"smoke check failed ('{binPath} --version' produced empty output)"
  return out

private def chmodMode (path : System.FilePath) (mode : String) : IO Unit := do
  if !System.Platform.isWindows then
    let r ← IO.Process.output { cmd := "chmod", args := #[mode, path.toString] }
    if r.exitCode != 0 then
      throw <| IO.userError s!"chmod {mode} {path} failed: {strTrim r.stderr}"

private def removeFileQuiet (p : System.FilePath) : IO Unit := do
  try
    IO.FS.removeFile p
  catch _ =>
    pure ()

private def removeDirAllQuiet (p : System.FilePath) : IO Unit := do
  try
    IO.FS.removeDirAll p
  catch _ =>
    pure ()

/-- Create a temporary symlink in the same directory and atomically swap it into `dstLink`
    via `IO.FS.rename` (POSIX `rename(2)` syscall). -/
private def atomicReplaceSymlink (dstLink : System.FilePath) (relTarget : String) : IO Unit := do
  let par := dstLink.parent.getD (System.FilePath.mk ".")
  let name := dstLink.fileName.getD "link"
  let pid ← IO.Process.getPID
  let ts ← Ffi.nowMs
  let tmpLink := par / s!".{name}.next.{pid}.{ts}"
  if (← tmpLink.pathExists) || (← Ffi.isSymlink tmpLink.toString) then
    removeFileQuiet tmpLink
  let lnRes ← IO.Process.output {
    cmd := "ln"
    args := #["-s", relTarget, tmpLink.toString]
  }
  if lnRes.exitCode != 0 then
    throw <| IO.userError s!"failed to stage temporary symlink {tmpLink}: {strTrim lnRes.stderr}"
  try
    IO.FS.rename tmpLink dstLink
  catch e =>
    removeFileQuiet tmpLink
    throw <| IO.userError s!"atomic symlink rename into {dstLink} failed: {e}"

private def readSymlinkOpt (p : System.FilePath) : IO (Option String) := do
  if ← Ffi.isSymlink p.toString then
    let t ← Ffi.readLink p.toString
    return if t.isEmpty then none else some t
  return none

private def acquirePrefixLock (root : System.FilePath) : IO System.FilePath := do
  IO.FS.createDirAll root
  let lockDir := root / ".install.lock"
  let pid ← IO.Process.getPID
  let hostRes ← try IO.Process.output { cmd := "uname", args := #["-n"] }
    catch _ => pure { exitCode := 0, stdout := "local", stderr := "" }
  let myHost := if (strTrim hostRes.stdout).isEmpty then "local" else strTrim hostRes.stdout

  let writeMeta : IO Unit := do
    IO.FS.writeFile (lockDir / "pid") s!"{pid}\n"
    IO.FS.writeFile (lockDir / "host") s!"{myHost}\n"

  let mkRes ← IO.Process.output { cmd := "mkdir", args := #[lockDir.toString] }
  if mkRes.exitCode == 0 then
    writeMeta
    return lockDir

  let pidFile := lockDir / "pid"
  if ← pidFile.pathExists then
    let rawPid := strTrim (← IO.FS.readFile pidFile)
    if let some oldPid := rawPid.toNat? then
      let hostFile := lockDir / "host"
      let sameHost ← if ← hostFile.pathExists then
        let h := strTrim (← IO.FS.readFile hostFile)
        pure (h.isEmpty || h == myHost)
      else pure true
      if sameHost then
        let alive ← Ffi.pidAlive (UInt32.ofNat oldPid)
        if !alive then
          IO.FS.removeDirAll lockDir
          let retry ← IO.Process.output { cmd := "mkdir", args := #[lockDir.toString] }
          if retry.exitCode == 0 then
            writeMeta
            return lockDir
  throw <| IO.userError s!"another installation/upgrade is in progress for {root} (lock held at {lockDir})"

private def releasePrefixLock (lockDir : System.FilePath) : IO Unit := do
  if ← lockDir.pathExists then
    let pid ← IO.Process.getPID
    let pidFile := lockDir / "pid"
    let okToRemove ← if ← pidFile.pathExists then
      let held := strTrim (← IO.FS.readFile pidFile)
      pure (held.isEmpty || held == toString pid)
    else pure true
    if okToRemove then
      removeDirAllQuiet lockDir

private def recoverInterruptedJournal (root : System.FilePath) : IO Unit := do
  let relRoot := root / "releases"
  if ← relRoot.isDir then
    for e in (← relRoot.readDir) do
      if e.fileName.startsWith ".staging." then
        removeDirAllQuiet e.path

  let journal := root / ".tx-journal"
  if !(← journal.pathExists) then
    return ()

  let content ← IO.FS.readFile journal
  let mut mode := ""
  let mut prevTarget := ""
  let mut oldPrevTarget := ""
  let mut genDir := ""
  for line in content.splitOn "\n" do
    let parts := line.splitOn "="
    if parts.length >= 2 then
      let k := parts[0]!
      let v := "=".intercalate (parts.drop 1)
      match k with
      | "MODE" => mode := v
      | "PREV_TARGET" => prevTarget := v
      | "OLD_PREV_TARGET" => oldPrevTarget := v
      | "GEN_DIR" => genDir := v
      | _ => pure ()

  if mode == "steady-swap" then
    if !prevTarget.isEmpty && (← (root / prevTarget).isDir) then
      atomicReplaceSymlink (root / "current") prevTarget
    if oldPrevTarget.isEmpty then
      if ← Ffi.isSymlink (root / "previous").toString then
        removeFileQuiet (root / "previous")
    else if ← (root / oldPrevTarget).isDir then
      atomicReplaceSymlink (root / "previous") oldPrevTarget
    if !genDir.isEmpty then
      let curNow := (← readSymlinkOpt (root / "current")).getD ""
      let genFp := System.FilePath.mk genDir
      if (root / curNow).toString != genFp.toString && (← genFp.isDir) then
        removeDirAllQuiet genFp
  else if mode == "fresh" then
    for linkName in #["bin", "lib", "current"] do
      if ← Ffi.isSymlink (root / linkName).toString then
        removeFileQuiet (root / linkName)
    if !genDir.isEmpty then
      let genFp := System.FilePath.mk genDir
      if ← genFp.isDir then
        removeDirAllQuiet genFp

  removeFileQuiet journal

private def pruneOldGenerations (root : System.FilePath) : IO Unit := do
  let relRoot := root / "releases"
  if !(← relRoot.isDir) then return ()
  let curBase := ((← readSymlinkOpt (root / "current")).bind (fun s => (System.FilePath.mk s).fileName)).getD ""
  let prevBase := ((← readSymlinkOpt (root / "previous")).bind (fun s => (System.FilePath.mk s).fileName)).getD ""
  for e in (← relRoot.readDir) do
    if (← e.path.isDir) && e.fileName != curBase && e.fileName != prevBase then
      removeDirAllQuiet e.path

private def validateRelGenerationTarget (rel : String) : IO Unit := do
  if !rel.startsWith "releases/" || !Setup.isSafeRelPath rel then
    throw <| IO.userError s!"unsafe generation symlink target rejected: '{rel}'"

private def promoteVerifiedUpgradeLocked
    (root staging : System.FilePath)
    (opts : UpgradeOptions)
    (target actualSha exeName initName : String)
    (candBin candInit candLib : System.FilePath) : IO UInt32 := do
  recoverInterruptedJournal root
  IO.FS.createDirAll (root / "releases")
  let pid ← IO.Process.getPID
  let shortSha := strTake actualSha 12
  let genId := s!"{opts.version}-{target}-{shortSha}-{pid}"
  let relGen := s!"releases/{genId}"
  let stageGen := root / "releases" / s!".staging.{genId}"
  let finalGen := root / relGen
  if ← stageGen.pathExists then IO.FS.removeDirAll stageGen
  if ← finalGen.pathExists then IO.FS.removeDirAll finalGen
  IO.FS.createDirAll (stageGen / "bin")
  IO.FS.createDirAll (stageGen / "lib")

  Toolchain.copyFileVerified candBin (stageGen / "bin" / exeName)
  chmodMode (stageGen / "bin" / exeName) "755"
  if ← candInit.pathExists then
    Toolchain.copyFileVerified candInit (stageGen / "bin" / initName)
    chmodMode (stageGen / "bin" / initName) "755"
  for e in (← candLib.readDir) do
    if !(← e.path.isDir) then
      Toolchain.copyFileVerified e.path (stageGen / "lib" / e.fileName)
      chmodMode (stageGen / "lib" / e.fileName) "644"

  let cliSha ← Ffi.sha256File (stageGen / "bin" / exeName).toString
  let metaText :=
    s!"version={opts.version}\n" ++
    s!"target={target}\n" ++
    s!"archive_sha256={actualSha}\n" ++
    s!"cli_sha256={cliSha}\n"
  IO.FS.writeFile (stageGen / ".lakeport-gen.meta") metaText

  IO.FS.rename stageGen finalGen
  let _ ← runSmokeVersionClean (finalGen / "bin" / exeName) staging

  let prevTargetOpt ← readSymlinkOpt (root / "current")
  let oldPrevOpt ← readSymlinkOpt (root / "previous")
  let journalPath := root / ".tx-journal"

  let curIsLink ← Ffi.isSymlink (root / "current").toString
  let binIsLink ← Ffi.isSymlink (root / "bin").toString
  let libIsLink ← Ffi.isSymlink (root / "lib").toString
  let binExists ← (root / "bin").pathExists
  let libExists ← (root / "lib").pathExists

  if curIsLink && binIsLink && libIsLink then
    let prevT := prevTargetOpt.getD ""
    let oldPrevT := oldPrevOpt.getD ""
    IO.FS.writeFile journalPath
      s!"MODE=steady-swap\nGEN_DIR={finalGen}\nPREV_TARGET={prevT}\nOLD_PREV_TARGET={oldPrevT}\n"
    atomicReplaceSymlink (root / "current") relGen
    if !prevT.isEmpty && prevT != relGen then
      atomicReplaceSymlink (root / "previous") prevT
  else if !curIsLink && !binIsLink && !libIsLink && !binExists && !libExists then
    IO.FS.writeFile journalPath s!"MODE=fresh\nGEN_DIR={finalGen}\n"
    atomicReplaceSymlink (root / "current") relGen
    atomicReplaceSymlink (root / "bin") "current/bin"
    atomicReplaceSymlink (root / "lib") "current/lib"
  else if curIsLink && binExists && !binIsLink then
    -- Shared `bin/` Mode B layout
    let prevT := prevTargetOpt.getD ""
    let oldPrevT := oldPrevOpt.getD ""
    IO.FS.writeFile journalPath
      s!"MODE=steady-swap\nGEN_DIR={finalGen}\nPREV_TARGET={prevT}\nOLD_PREV_TARGET={oldPrevT}\n"
    atomicReplaceSymlink (root / "current") relGen
    atomicReplaceSymlink (root / "bin" / exeName) ((root / "current/bin" / exeName).toString)
    if ← (finalGen / "bin" / initName).pathExists then
      atomicReplaceSymlink (root / "bin" / initName) ((root / "current/bin" / initName).toString)
    if !prevT.isEmpty && prevT != relGen then
      atomicReplaceSymlink (root / "previous") prevT
  else
    throw <| IO.userError s!"unmanaged non-symlink bin/lib directory at {root}; run scripts/install.sh --prefix {root} once to migrate"

  let installedVer ← runSmokeVersionClean (root / "bin" / exeName) staging
  removeFileQuiet journalPath
  pruneOldGenerations root
  IO.println s!"Upgraded: {installedVer}"
  IO.println s!"Generation: {genId}"
  return 0

private def runUpgradeInStaging
    (root staging : System.FilePath)
    (opts : UpgradeOptions)
    (target : String)
    (srcSpec : ResolvedUpgradeSource) : IO UInt32 := do
  let sumsDst := staging / "SHA256SUMS.txt"
  let archDst := staging / srcSpec.archiveName
  fetchToFile srcSpec.checksumsSource sumsDst staging
  fetchToFile srcSpec.archiveSource archDst staging

  let expectedSha ← parseExpectedArchiveSha sumsDst srcSpec.archiveName srcSpec.isSingleHashSidecar
  let actualSha := (← Ffi.sha256File archDst.toString).toLower
  if actualSha != expectedSha.toLower then
    IO.eprintln s!"lakeport upgrade: SHA-256 verification FAILED for {srcSpec.archiveName}"
    IO.eprintln s!"  expected: {expectedSha.toLower}"
    IO.eprintln s!"  actual:   {actualSha}"
    return 1
  IO.println s!"SHA-256 verified (archive byte integrity): {actualSha}"

  let extractDir := staging / "extract"
  validateAndExtractCliTar archDst extractDir staging

  let exeName := if target.startsWith "win32-" then "lakeport.exe" else "lakeport"
  let initName := if target.startsWith "win32-" then "lakeport-init.exe" else "lakeport-init"
  let candBin := extractDir / "bin" / exeName
  let candInit := extractDir / "bin" / initName
  let candLib := extractDir / "lib"

  if !(← candBin.pathExists) || (← candBin.isDir) || (← Ffi.isSymlink candBin.toString) then
    throw <| IO.userError s!"archive did not contain a valid bin/{exeName} executable"
  if (← candBin.metadata).byteSize.toNat == 0 then
    throw <| IO.userError s!"archive bin/{exeName} is empty"
  chmodMode candBin "755"

  if (← candInit.pathExists) || (← Ffi.isSymlink candInit.toString) then
    if (← candInit.isDir) || (← Ffi.isSymlink candInit.toString) || (← candInit.metadata).byteSize.toNat == 0 then
      throw <| IO.userError s!"archive contains invalid bin/{initName}"
    chmodMode candInit "755"

  if !(← candLib.isDir) || (← Ffi.isSymlink candLib.toString) then
    throw <| IO.userError "archive is missing required lib/ directory inventory"

  validateInArchiveChecksums extractDir target opts.version
  validateNativeBinaryFormat candBin target
  if ← candInit.pathExists then
    validateNativeBinaryFormat candInit target

  let _ ← runSmokeVersionClean candBin staging

  -- Candidate fully verified; acquire prefix lock and promote atomically
  let lockDir ← acquirePrefixLock root
  try
    promoteVerifiedUpgradeLocked root staging opts target actualSha exeName initName candBin candInit candLib
  finally
    releasePrefixLock lockDir

private def runUpgradeInner (opts : UpgradeOptions) : IO UInt32 := do
  let root ← resolveInstallPrefix opts.prefixOpt
  let target ← detectHostTarget
  let defaultSrc := ((← IO.getEnv "LAKEPORT_RELEASE_BASE_URL").map strTrim).filter (!·.isEmpty) |>.getD defaultReleaseBaseUrl
  let rawSource := opts.sourceOpt.getD defaultSrc
  let srcSpec ← resolveUpgradeSource target opts.version rawSource
  let curGen := (← readSymlinkOpt (root / "current")).getD "<none>"
  let prevGen := (← readSymlinkOpt (root / "previous")).getD "<none>"

  IO.println "Lakeport Upgrade"
  IO.println s!"  Platform:      {target}"
  IO.println s!"  Version:       {opts.version}"
  IO.println s!"  Install root:  {root}"
  IO.println s!"  Current gen:   {curGen}"
  IO.println s!"  Previous gen:  {prevGen}"
  IO.println s!"  Checksums URL: {srcSpec.checksumsSource}"
  IO.println s!"  Archive URL:   {srcSpec.archiveSource}"

  if opts.dryRun then
    IO.println "  Mode:          dry-run (no files downloaded or modified)"
    return 0

  let staging ← makeDiskStagingDir "upgrade"
  try
    runUpgradeInStaging root staging opts target srcSpec
  finally
    removeDirAllQuiet staging

def runUpgrade (args : List String) : IO UInt32 := do
  let opts ← match parseUpgradeArgs args with
    | .ok o => pure o
    | .error msg =>
      IO.eprintln s!"lakeport upgrade: {msg}\n"
      IO.eprintln upgradeUsageText
      return 2

  if opts.showHelp then
    IO.println upgradeUsageText
    return 0

  try
    runUpgradeInner opts
  catch e =>
    IO.eprintln s!"lakeport upgrade: {e}"
    return 1

private def performRollbackLocked (root staging : System.FilePath) : IO UInt32 := do
  recoverInterruptedJournal root
  let some prevRel ← readSymlinkOpt (root / "previous")
    | throw <| IO.userError s!"no previous generation recorded at {root / "previous"}; cannot roll back"
  validateRelGenerationTarget prevRel

  let target ← detectHostTarget
  let exeName := if target.startsWith "win32-" then "lakeport.exe" else "lakeport"
  let initName := if target.startsWith "win32-" then "lakeport-init.exe" else "lakeport-init"
  let prevAbs := root / prevRel
  let prevBin := prevAbs / "bin" / exeName

  if !(← prevAbs.isDir) || !(← prevBin.pathExists) then
    throw <| IO.userError s!"previous generation is missing or incomplete: {prevAbs}"
  validateNativeBinaryFormat prevBin target
  let _ ← runSmokeVersionClean prevBin staging

  let curRelOpt ← readSymlinkOpt (root / "current")
  atomicReplaceSymlink (root / "current") prevRel

  if let some curRel := curRelOpt then
    if !curRel.isEmpty && curRel != prevRel then
      validateRelGenerationTarget curRel
      atomicReplaceSymlink (root / "previous") curRel

  -- Refresh Mode B shared bin symlinks if `<root>/bin` is a real directory
  let binPath := root / "bin"
  if (← binPath.isDir) && !(← Ffi.isSymlink binPath.toString) then
    atomicReplaceSymlink (binPath / exeName) ((root / "current/bin" / exeName).toString)
    if ← (prevAbs / "bin" / initName).pathExists then
      atomicReplaceSymlink (binPath / initName) ((root / "current/bin" / initName).toString)
    else if ← Ffi.isSymlink (binPath / initName).toString then
      removeFileQuiet (binPath / initName)

  let restoredVer ← runSmokeVersionClean (root / "bin" / exeName) staging
  IO.println s!"Rolled back to: {restoredVer} ({prevRel})"
  return 0

private def runRollbackInStaging (root staging : System.FilePath) : IO UInt32 := do
  let lockDir ← acquirePrefixLock root
  try
    performRollbackLocked root staging
  finally
    releasePrefixLock lockDir

private def runRollbackInner (opts : RollbackOptions) : IO UInt32 := do
  let root ← resolveInstallPrefix opts.prefixOpt
  let curOpt ← readSymlinkOpt (root / "current")
  let prevOpt ← readSymlinkOpt (root / "previous")

  if opts.dryRun then
    IO.println "Lakeport Rollback"
    IO.println s!"  Install root: {root}"
    IO.println s!"  Current gen:  {curOpt.getD "<none>"}"
    IO.println s!"  Previous gen: {prevOpt.getD "<none>"}"
    IO.println "  Mode:         dry-run (no files modified)"
    return 0

  if !(← root.isDir) then
    throw <| IO.userError s!"install prefix does not exist: {root}"

  let staging ← makeDiskStagingDir "rollback"
  try
    runRollbackInStaging root staging
  finally
    removeDirAllQuiet staging

def runRollback (args : List String) : IO UInt32 := do
  let opts ← match parseRollbackArgs args with
    | .ok o => pure o
    | .error msg =>
      IO.eprintln s!"lakeport rollback: {msg}\n"
      IO.eprintln rollbackUsageText
      return 2

  if opts.showHelp then
    IO.println rollbackUsageText
    return 0

  try
    runRollbackInner opts
  catch e =>
    IO.eprintln s!"lakeport rollback: {e}"
    return 1

end LakeportCli.SelfUpdate
