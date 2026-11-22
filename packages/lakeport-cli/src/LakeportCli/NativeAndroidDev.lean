import LakeportCli.NativeDev

namespace LakeportCli.NativeAndroidDev

/-- The private signer stays outside the served build directory. Each initial
    development APK pins this session's public key; releases contain neither the
    key asset nor native loader capability. -/
structure Session where
  root : System.FilePath
  sourcePins : Array (String × String) := #[]
  moduleShas : Array (String × String) := #[]
  receipt : Option System.FilePath := none

private def run (session : Session) (command : String) (args : Array String) : IO String := do
  let result ← IO.Process.output {
    cmd := command
    args := args
    env := #[("TMPDIR", some (session.root / "tmp").toString)]
  }
  if result.exitCode != 0 then throw <| IO.userError s!"native dev {command} failed: {result.stderr}"
  return strTrim result.stdout

def publicKey (session : Session) : System.FilePath := session.root / "keys/public.der"

def create : IO Session := do
  let parent := (← Toolchain.getTaskDir) / "android-dev"
  IO.FS.createDirAll parent
  let pid ← IO.Process.getPID
  let now ← Ffi.nowMs
  let root := parent / s!"{pid}-{now}"
  IO.FS.createDir root
  IO.FS.createDirAll (root / "tmp")
  let session : Session := { root := ← IO.FS.realPath root }
  IO.FS.createDir (session.root / "keys")
  let _ ← run session "/bin/chmod" #["700", (session.root / "keys").toString]
  let _ ← run session "openssl" #["genpkey", "-algorithm", "EC", "-pkeyopt", "ec_paramgen_curve:P-256",
    "-out", (session.root / "keys/private.pem").toString]
  let _ ← run session "/bin/chmod" #["600", (session.root / "keys/private.pem").toString]
  let _ ← run session "openssl" #["pkey", "-in", (session.root / "keys/private.pem").toString,
    "-pubout", "-outform", "DER", "-out", (publicKey session).toString]
  return session

private def immutable (session : Session) (source destination : System.FilePath) : IO String := do
  let sha ← Ffi.sha256File source.toString
  if ← destination.pathExists then
    if (← Ffi.sha256File destination.toString) != sha then
      throw <| IO.userError s!"immutable Android artifact collision: {destination}"
  else
    Toolchain.copyFileVerified source destination
    let _ ← run session "/bin/chmod" #["444", destination.toString]
  return sha

private def field (json : Lean.Json) (key : String) : IO Lean.Json :=
  match json.getObjVal? key with
  | .ok value => pure value
  | .error error => throw <| IO.userError s!"Android dev receipt missing {key}: {error}"

private def string (json : Lean.Json) (key : String) : IO String :=
  match json.getObjValAs? String key with
  | .ok value => pure value
  | .error error => throw <| IO.userError s!"Android dev receipt missing string {key}: {error}"

/-- Publish only after all Lean/build/package checks succeed. Authentication is
    local compiler authority, not a sandbox or an OS-signing bypass. The client
    still stages state, epoch, commands and owning frame before adopting code. -/
def publish (session : Session) (result : Build.BuildResult) (sequence : Nat)
    (stylesOnly : Bool := false) : IO Session := do
  if sequence == 0 || sequence > 4294967295 then throw <| IO.userError "Android dev sequence exhausted"
  let receipt ← if stylesOnly then
      match session.receipt with
      | some path => pure path
      | none => throw <| IO.userError "Android CSS publication requires an initial code receipt"
    else match result.apkPath with
      | some apk => pure (System.FilePath.mk (apk.toString ++ ".receipt.json"))
      | none => throw <| IO.userError "Android dev build has no APK receipt"
  NativeDev.checkSourcePins session.sourcePins
  let parsed ← Toolchain.loadJson receipt
  let inputs ← field parsed "inputs"
  let snapshot ← field inputs "native_source_snapshot"
  let java ← field inputs "java_sources"
  let nativePins := (jsonObjToArray snapshot).map fun (relative, hash) =>
    ((Toolchain.repoDir / relative).toString, hash)
  -- Generated R.java is build-local; persistent Java SDK/plugin sources remain
  -- pinned. Native inputs use original repository paths, not staging paths.
  let javaPins := (jsonObjToArray java).filter fun (path, _) =>
    !(path.splitOn "/").contains "r-java"
  let sourcePins ← NativeDev.readSourcePins (Lean.Json.mkObj (nativePins ++ javaPins).toList)
  NativeDev.checkSourcePins sourcePins
  if !session.sourcePins.isEmpty && sourcePins != session.sourcePins then
    throw <| IO.userError "Android resident host SDK identity changed; initial APK rebuild required"
  let native ← field parsed "native"
  let styles := result.distDir / "bundle.lpcss"
  let stylesSha ← Ffi.sha256File styles.toString
  let receiptSha ← Ffi.sha256File receipt.toString
  let mut hashes : Array (String × String) := #[]
  for abi in #["x86_64", "arm64-v8a"] do
    let abiInfo ← field native abi
    let moduleInfo ← field abiInfo "devModule"
    let modulePath ← string moduleInfo "path"
    let moduleSha ← string moduleInfo "sha256"
    let oldSha := ((session.moduleShas.find? (fun pair => pair.1 == abi)).map (·.2)).getD "-"
    if stylesOnly && oldSha != moduleSha then throw <| IO.userError "Android CSS base receipt changed"
    let key := Ffi.sha256Str (moduleSha ++ "\n" ++ stylesSha ++ "\n" ++ receiptSha)
    let relative := s!"__lakeport_native/generations/{key}/{abi}"
    let generation := result.distDir / relative
    IO.FS.createDirAll generation
    let actual ← immutable session (System.FilePath.mk modulePath) (generation / "module.so")
    if actual != moduleSha then throw <| IO.userError "Android module does not match its build receipt"
    let _ ← immutable session styles (generation / "bundle.lpcss")
    let _ ← immutable session receipt (generation / "receipt.json")
    let lines := #["lakeport.native-dev/1", "platform=android", s!"abi={abi}", s!"sequence={sequence}",
      "kind=" ++ (if stylesOnly then "styles" else "module"), s!"module={relative}/module.so",
      s!"moduleSha256={moduleSha}", s!"styles={relative}/bundle.lpcss", s!"stylesSha256={stylesSha}",
      s!"baseModuleSha256={oldSha}", s!"receipt={relative}/receipt.json", s!"receiptSha256={receiptSha}"]
    let payload := session.root / s!"payload-{abi}.txt"
    let signature := session.root / s!"signature-{abi}.der"
    let raw := "\n".intercalate lines.toList ++ "\n"
    IO.FS.writeFile payload raw
    let _ ← run session "openssl" #["dgst", "-sha256", "-sign", (session.root / "keys/private.pem").toString,
      "-out", signature.toString, payload.toString]
    let signature64 ← run session "openssl" #["base64", "-A", "-in", signature.toString]
    let directory := result.distDir / "__lakeport_native" / abi
    IO.FS.createDirAll directory
    let temporary := directory / "current.lpdev.next"
    IO.FS.writeFile temporary (raw ++ s!"signature={signature64}\n")
    IO.FS.rename temporary (directory / "current.lpdev")
    hashes := hashes.push (abi, moduleSha)
  return { session with moduleShas := hashes, receipt := some receipt, sourcePins }

def report (session : Session) (result : Build.BuildResult) : IO Unit := do
  IO.println (Lean.Json.mkObj [
    ("schema", .str "lakeport.dev-artifacts/1"), ("platform", .str "android"),
    ("distDir", .str result.distDir.toString),
    ("apk", .str (result.apkPath.map (·.toString) |>.getD "")),
    ("developerPublicKeySha256", .str (← Ffi.sha256File (publicKey session).toString)),
    ("manifestPattern", .str "/__lakeport_native/<abi>/current.lpdev"),
    ("admitted", .bool false)]).compress
  IO.println "lakeport dev: install the initial development APK once and connect lakeport://hmr?url=<dev-origin>; signed code/style candidates are admitted in the resident Activity, without reinstall or relaunch"

end LakeportCli.NativeAndroidDev
