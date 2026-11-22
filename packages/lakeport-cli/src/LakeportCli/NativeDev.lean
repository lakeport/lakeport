import LakeportCli.Build

namespace LakeportCli.NativeDev

/-- One dev server owns an immutable host copy and all published generations.
    The resident host never executes the build output that later links replace. -/
structure Session where
  root : System.FilePath
  platform : String := "linux"
  remoteHost : String := ""
  remoteRoot : String := ""
  remoteWindowsRoot : String := ""
  hostIdentity : String := ""
  sourcePins : Array (String × String) := #[]
  moduleSha : String := ""
  child : Option (IO.Process.Child {}) := none

/-- A resident native SDK cannot be replaced by a Lean generation. Verify the
    exact source bytes consumed by its initial host, even for CSS-only edits. -/
def readSourcePins (json : Lean.Json) : IO (Array (String × String)) := do
  let .obj _ := json | throw <| IO.userError "native host source pins must be an object"
  let mut pins := #[]
  for (path, value) in jsonObjToArray json do
    let .str sha := value | throw <| IO.userError "native host source pin must be a hash"
    if !(System.FilePath.mk path).isAbsolute || sha.length != 64 then
      throw <| IO.userError "native host source pin has an invalid path/hash"
    pins := pins.push (path, sha)
  if pins.isEmpty then throw <| IO.userError "native host source pins are empty"
  return pins

def checkSourcePins (pins : Array (String × String)) : IO Unit := do
  for (path, sha) in pins do
    if !(← (System.FilePath.mk path).pathExists) || (← Ffi.sha256File path) != sha then
      throw <| IO.userError s!"resident native host SDK source changed: {path}; initial host rebuild required"

private def immutableCopy (source destination : System.FilePath) : IO String := do
  let expected ← Ffi.sha256File source.toString
  if ← destination.pathExists then
    if (← Ffi.sha256File destination.toString) != expected then
      throw <| IO.userError s!"immutable native artifact collision: {destination}"
  else
    Toolchain.copyFileVerified source destination
    let permissionSet ← IO.Process.output { cmd := "/bin/chmod", args := #["444", destination.toString] }
    if permissionSet.exitCode != 0 then throw <| IO.userError s!"cannot protect native artifact: {destination}"
  return expected

private def shellQuote (value : String) : String := "'" ++ value.replace "'" "'\\''" ++ "'"

private def required (name : String) : IO String := do
  let value := strTrim ((← IO.getEnv name).getD "")
  if value.isEmpty then throw <| IO.userError s!"{name} must explicitly configure the Windows dev target"
  return value

private def ssh (session : Session) (command : String) : IO String := do
  let result ← IO.Process.output { cmd := "ssh", args := #["-o", "BatchMode=yes", "-o", "ConnectTimeout=20", "--", session.remoteHost, command] }
  if result.exitCode != 0 then throw <| IO.userError s!"Windows dev transport failed: {result.stderr}"
  return strTrim result.stdout

/-- Send binary archive bytes through a pipe, close stdin, then verify its hash
    before extraction. No archive or command data is interpolated unquoted. -/
private def sendDirectory (session : Session) (source : System.FilePath) (relative : String) (serial : Nat) : IO Unit := do
  let archive := session.root / s!"transfer-{serial}.tar"
  let packed ← IO.Process.output { cmd := "tar", args := #["-cf", archive.toString, "-C", source.toString, "."] }
  if packed.exitCode != 0 then throw <| IO.userError s!"native dev tar failed: {packed.stderr}"
  let hash ← Ffi.sha256File archive.toString
  let incoming := session.remoteRoot ++ s!"/incoming-{serial}.tar"
  let destination := if relative.isEmpty then session.remoteRoot else session.remoteRoot ++ "/" ++ relative
  let initial ← IO.Process.spawn {
    cmd := "ssh"
    args := #["-o", "BatchMode=yes", "--", session.remoteHost, "cat > " ++ shellQuote incoming]
    stdin := .piped
  }
  let child ← do
    let (input, child) ← initial.takeStdin
    input.write (← IO.FS.readBinFile archive)
    input.flush
    pure child
  let exit ← child.wait
  if exit != 0 then throw <| IO.userError "native dev binary transfer failed"
  let _ ← ssh session ("test $(sha256sum " ++ shellQuote incoming ++ " | cut -d' ' -f1) = " ++ shellQuote hash ++
    " && mkdir -p " ++ shellQuote destination ++ " && tar -C " ++ shellQuote destination ++ " -xf " ++ shellQuote incoming)
  pure ()

def create (platform : String := "linux") : IO Session := do
  let parent := (← Toolchain.getTaskDir) / "native-dev"
  IO.FS.createDirAll parent
  let pid ← IO.Process.getPID
  let now ← Ffi.nowMs
  let root := parent / s!"{pid}-{now}"
  -- Exclusive directory creation, never reuse a prior session or another server.
  IO.FS.createDir root
  IO.FS.createDirAll (root / "tmp")
  let session : Session := { root := ← IO.FS.realPath root, platform }
  if platform != "windows" then return session
  let remoteHost ← required "LAKEPORT_WIN_HOST"
  let base ← required "LAKEPORT_WIN_REMOTE_BASE"
  if base.contains '\n' || (base.splitOn "/").contains ".." then throw <| IO.userError "invalid Windows dev task base"
  let remoteRoot := base ++ s!"/dev-{pid}-{now}"
  let session := { session with remoteHost, remoteRoot }
  let _ ← ssh session ("mkdir -p " ++ shellQuote base ++ " && mkdir " ++ shellQuote remoteRoot ++ " && mkdir " ++ shellQuote (remoteRoot ++ "/tmp"))
  let remoteWindowsRoot ← ssh session ("cygpath -m " ++ shellQuote remoteRoot)
  return { session with remoteWindowsRoot }

def manifestPath (session : Session) : System.FilePath := session.root / "current.json"

private def publishWindows (session : Session) (result : Build.BuildResult) (sequence : Nat) (stylesOnly : Bool) : IO Session := do
  if sequence == 0 || sequence > 4294967295 then throw <| IO.userError "native publication sequence exhausted"
  checkSourcePins session.sourcePins
  let mut sourcePins := session.sourcePins
  if !stylesOnly then
    let executable := result.windowsExePath.getD (result.distDir / (result.app.name ++ ".exe"))
    let receipt ← Toolchain.loadJson (System.FilePath.mk (executable.toString ++ ".receipt.json"))
    let .ok inputs := receipt.getObjVal? "inputs" | throw <| IO.userError "Windows receipt missing inputs"
    let .ok pins := inputs.getObjVal? "host_source_pins" | throw <| IO.userError "Windows receipt missing host source pins"
    sourcePins ← readSourcePins pins
    checkSourcePins sourcePins
  let executable := result.windowsExePath.getD (result.distDir / (result.app.name ++ ".exe"))
  let moduleFile := System.FilePath.mk (executable.toString ++ ".lpdev.dll")
  let styles := result.distDir / "bundle.lpcss"
  let stylesSha ← Ffi.sha256File styles.toString
  let moduleSha ← if stylesOnly then pure session.moduleSha else Ffi.sha256File moduleFile.toString
  let identity ← if stylesOnly then pure session.hostIdentity else do
    let receipt ← Toolchain.loadJson (System.FilePath.mk (executable.toString ++ ".receipt.json"))
    let runtime ← match receipt.getObjVal? "runtime_dlls" with
      | .ok value => pure value
      | .error error => throw <| IO.userError error
    let inputs ← match receipt.getObjVal? "inputs" with
      | .ok value => pure value
      | .error error => throw <| IO.userError error
    let sdk ← match inputs.getObjValAs? String "host_sdk_identity" with
      | .ok value => pure value
      | .error error => throw <| IO.userError s!"Windows dev host SDK identity missing: {error}"
    let mut data : Array String := #[runtime.compress, sdk]
    for directory in #["fonts", "assets"] do
      let base := result.distDir / directory
      if ← base.pathExists then
        for (relative, _) in (← Toolchain.walkTree base) do
          let path := base / relative
          if !(← path.isDir) then data := data.push (directory ++ "/" ++ relative ++ "=" ++ (← Ffi.sha256File path.toString))
    pure (Ffi.sha256Str ("\n".intercalate data.toList))
  if !session.hostIdentity.isEmpty && identity != session.hostIdentity then
    throw <| IO.userError "Windows dev host SDK/assets/fonts/runtime identity changed; initial host rebuild required"
  let key := s!"{sequence}-" ++ strTake (Ffi.sha256Str (moduleSha ++ stylesSha)) 16
  let relative := "generations/" ++ key
  let generation := session.root / relative
  IO.FS.createDirAll generation
  let name := "generation-" ++ moduleSha ++ ".dll"
  let _ ← immutableCopy styles (generation / "bundle.lpcss")
  if !stylesOnly then
    let _ ← immutableCopy moduleFile (generation / name)
    let receipt ← Toolchain.loadJson (System.FilePath.mk (executable.toString ++ ".receipt.json"))
    if let .ok (.arr libraries) := receipt.getObjVal? "runtime_dlls" then
      for library in libraries do
        let name ← match library.getObjValAs? String "file" with
          | .ok value => pure value
          | .error error => throw <| IO.userError error
        if name.contains '/' || name.contains '\\' then throw <| IO.userError "invalid native dependency name"
        let _ ← immutableCopy (result.distDir / name) (generation / name)
        pure ()
    let _ ← immutableCopy (System.FilePath.mk (executable.toString ++ ".receipt.json")) (generation / "receipt.json")
    pure ()
  sendDirectory session generation relative sequence
  let remote := session.remoteWindowsRoot ++ "/" ++ relative
  let manifest := Lean.Json.mkObj [
    ("schema", .str "lakeport.dev-native-generation/1"), ("platform", .str "windows"),
    ("kind", .str (if stylesOnly then "styles" else "module")), ("sequence", .num sequence),
    ("module", .str (remote ++ "/" ++ name)), ("moduleSha256", .str moduleSha),
    ("baseModuleSha256", .str session.moduleSha),
    ("styles", .str (remote ++ "/bundle.lpcss")), ("stylesSha256", .str stylesSha)]
  let raw := manifest.compress ++ "\n"
  IO.FS.writeFile (session.root / "current.json") raw
  let destination := session.remoteRoot ++ "/current.json"
  let temporary := destination ++ s!".{sequence}.next"
  let result ← IO.Process.output { cmd := "ssh", args := #["-o", "BatchMode=yes", "--", session.remoteHost,
    "cat > " ++ shellQuote temporary ++ " && mv " ++ shellQuote temporary ++ " " ++ shellQuote destination] } (some raw)
  if result.exitCode != 0 then throw <| IO.userError s!"native manifest publication failed: {result.stderr}"
  return { session with moduleSha, hostIdentity := identity, sourcePins }

def publish (session : Session) (result : Build.BuildResult) (sequence : Nat)
    (stylesOnly : Bool := false) : IO Session := do
  if session.platform == "windows" then return ← publishWindows session result sequence stylesOnly
  if sequence == 0 || sequence > 4294967295 then
    throw <| IO.userError "native publication sequence exhausted"
  checkSourcePins session.sourcePins
  let mut sourcePins := session.sourcePins
  if !stylesOnly then
    let executable := result.linuxBinPath.getD (result.distDir / result.app.name)
    let receipt ← Toolchain.loadJson (System.FilePath.mk (executable.toString ++ ".receipt.json"))
    let .ok pins := receipt.getObjVal? "host_source_pins" | throw <| IO.userError "Linux receipt missing host source pins"
    sourcePins ← readSourcePins pins
    checkSourcePins sourcePins
    if !session.sourcePins.isEmpty && sourcePins != session.sourcePins then
      throw <| IO.userError "Linux resident host SDK identity changed; initial host rebuild required"
  let styles := result.distDir / "bundle.lpcss"
  let stylesSha ← Ffi.sha256File styles.toString
  let moduleFile := System.FilePath.mk ((result.linuxBinPath.getD (result.distDir / result.app.name)).toString ++ ".lpdev.so")
  let moduleSha ← if stylesOnly then pure session.moduleSha else Ffi.sha256File moduleFile.toString
  let key := Ffi.sha256Str (moduleSha ++ "\n" ++ stylesSha)
  let generation := session.root / "generations" / key
  IO.FS.createDirAll generation
  let _ ← immutableCopy styles (generation / "bundle.lpcss")
  if !stylesOnly then
    let _ ← immutableCopy moduleFile (generation / "generation.so")
    pure ()
  let manifest := Lean.Json.mkObj [
    ("schema", .str "lakeport.dev-native-generation/1"), ("platform", .str "linux"),
    ("kind", .str (if stylesOnly then "styles" else "module")), ("sequence", .num sequence),
    ("module", .str (generation / "generation.so").toString), ("moduleSha256", .str moduleSha),
    ("baseModuleSha256", .str session.moduleSha),
    ("styles", .str (generation / "bundle.lpcss").toString), ("stylesSha256", .str stylesSha)
  ]
  let temporary := session.root / "current.json.next"
  IO.FS.writeFile temporary (manifest.compress ++ "\n")
  IO.FS.rename temporary (manifestPath session)
  return { session with moduleSha, sourcePins }

private def enabled (name : String) : IO Bool := do
  let value := ((← IO.getEnv name).map (fun s => (strTrim s).toLower)).getD ""
  return value == "1" || value == "true" || value == "yes"

private def startWindows (session : Session) (result : Build.BuildResult) (launch : Bool) : IO Session := do
  IO.println (Lean.Json.mkObj [
    ("schema", .str "lakeport.dev-artifacts/1"), ("platform", .str "windows"),
    ("distDir", .str result.distDir.toString), ("manifest", .str (manifestPath session).toString),
    ("remoteHost", .str session.remoteHost), ("remoteTask", .str session.remoteRoot),
    ("remoteManifest", .str (session.remoteWindowsRoot ++ "/current.json")), ("admitted", .bool false)]).compress
  if !launch || (← enabled "LAKEPORT_DEV_NO_LAUNCH") then return session
  sendDirectory session result.distDir "host" 0
  let executable := result.windowsExePath.getD (result.distDir / (result.app.name ++ ".exe"))
  let name := executable.fileName.getD (result.app.name ++ ".exe")
  let headless ← enabled "LAKEPORT_DEV_HEADLESS"
  let command := "cd " ++ shellQuote (session.remoteRoot ++ "/host") ++ " && TMPDIR=" ++ shellQuote (session.remoteRoot ++ "/tmp") ++
    " exec " ++ shellQuote ("./" ++ name) ++ " --dev-watch " ++ shellQuote (session.remoteWindowsRoot ++ "/current.json") ++
    " --dev-sequence 1 --dev-module-sha " ++ shellQuote session.moduleSha ++ (if headless then " --dev-session" else "")
  let child ← IO.Process.spawn { cmd := "ssh", args := #["-o", "BatchMode=yes", "--", session.remoteHost, command] }
  IO.println s!"lakeport dev: resident Windows host via {session.remoteHost}, transport pid={child.pid}; native PID is reported by host admission events"
  return { session with child := some child }

def start (session : Session) (result : Build.BuildResult) (launch : Bool := true) : IO Session := do
  if session.platform == "windows" then return ← startWindows session result launch
  IO.println (Lean.Json.mkObj [
    ("schema", .str "lakeport.dev-artifacts/1"), ("platform", .str "linux"),
    ("distDir", .str result.distDir.toString), ("manifest", .str (manifestPath session).toString)
  ]).compress
  if !launch || (← enabled "LAKEPORT_DEV_NO_LAUNCH") then return session
  let headless ← enabled "LAKEPORT_DEV_HEADLESS"
  if !headless && ((← IO.getEnv "DISPLAY").getD "").isEmpty &&
      ((← IO.getEnv "WAYLAND_DISPLAY").getD "").isEmpty then
    throw <| IO.userError "Linux native dev requires a display; set LAKEPORT_DEV_HEADLESS=1 for an explicit headless resident session"
  let host := session.root / "host"
  IO.FS.createDirAll host
  let copy ← IO.Process.output { cmd := "/bin/cp", args := #["-a", result.distDir.toString ++ "/.", host.toString] }
  if copy.exitCode != 0 then throw <| IO.userError ("native host copy failed: " ++ copy.stderr)
  let executable := host / result.app.name
  let source := result.linuxBinPath.getD (result.distDir / result.app.name)
  if (← Ffi.sha256File executable.toString) != (← Ffi.sha256File source.toString) then
    throw <| IO.userError "resident native executable copy hash mismatch"
  let args := #["--dev-watch", (manifestPath session).toString, "--dev-sequence", "1",
    "--dev-module-sha", session.moduleSha] ++ (if headless then #["--dev-session"] else #[])
  let child ← IO.Process.spawn {
    cmd := executable.toString
    args := args
    env := #[("TMPDIR", some (session.root / "tmp").toString)]
  }
  IO.println s!"lakeport dev: resident native host pid={child.pid}, manifest={manifestPath session}"
  return { session with child := some child }

def stop (session : Session) : IO Unit := do
  if let some child := session.child then
    match ← child.tryWait with
    | some _ => pure ()
    | none =>
      if session.platform == "windows" then
        let _ ← ssh session ("printf stop > " ++ shellQuote (session.remoteRoot ++ "/stop"))
        let _ ← child.wait
        pure ()
      else
        child.kill
        let _ ← child.wait
        pure ()

end LakeportCli.NativeDev
