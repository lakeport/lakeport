import Std.Data.HashMap
import Lean.Data.Json
import LakeportCli.Ffi
import LakeportCli.Types
import LakeportCli.Toolchain
import LakeportCli.Project
import LakeportCli.Config
import LakeportCli.Progress
import LakeportCli.Pipeline

namespace LakeportCli.Build

def rootModuleName : String := "LakeportAppRoot"

def splitRuntimeFiles : Array String := #["split-wasm-loader.mjs", "split-startup-contract.mjs"]

def runtimeFiles : Array String := #[
  "runtime-abi.mjs", "canonical-codec.mjs", "wire2.mjs", "element.mjs", "view-mirror.mjs", "messages.mjs", "dom-renderer.mjs", "hydration-scheduler.mjs", "boot.mjs", "legacy-websockets.mjs"
] ++ splitRuntimeFiles

def containsSubstr (s sub : String) : Bool :=
  (s.splitOn sub).length > 1

def countSubstrStr (s sub : String) : Nat :=
  if sub.isEmpty then 0 else (s.splitOn sub).length - 1

def countSubBytes (hay needle : ByteArray) : Nat := Id.run do
  let n := hay.size
  let m := needle.size
  if m == 0 || m > n then return 0
  let limit := n - m
  let b0 := needle.get! 0
  let mut hits : Nat := 0
  let mut i : Nat := 0
  while i <= limit do
    if hay.get! i == b0 then
      let mut eq := true
      let mut j : Nat := 1
      while j < m do
        if hay.get! (i + j) != needle.get! j then
          eq := false
          break
        j := j + 1
      if eq then
        hits := hits + 1
        i := i + m
      else
        i := i + 1
    else
      i := i + 1
  return hits

def htmlEscape (s : String) : String :=
  (((s.replace "&" "&amp;").replace "<" "&lt;").replace ">" "&gt;").replace "\"" "&quot;"

def jsonFloat (x : Float) : Lean.Json :=
  match Lean.JsonNumber.fromFloat? x with
  | .inr n => .num n
  | .inl _ => .num 0

def jsonNat (n : Nat) : Lean.Json :=
  .num n

/-- Resolve a path for human-readable diagnostic display relative to `cwd` when inside `cwd`. -/
def relDisplay (path : System.FilePath) : IO String := do
  let cwd ← IO.currentDir
  let realCwd ← try IO.FS.realPath cwd catch _ => pure cwd
  let realPath ← try IO.FS.realPath path catch _ =>
    if path.isAbsolute then pure path else pure (realCwd / path)
  let cwdNorm := Toolchain.normSlashes realCwd.toString
  let cwdPfx := if cwdNorm.endsWith "/" then cwdNorm else cwdNorm ++ "/"
  let pStr := Toolchain.normSlashes realPath.toString
  if pStr.startsWith cwdPfx then
    pure (strDrop pStr cwdPfx.length)
  else
    pure pStr

partial def removeDirRecursiveIfExists (dir : System.FilePath) : IO Unit :=
  Toolchain.removeDirRecursiveSafe dir

partial def listFilesRelSorted (root : System.FilePath) : IO (Array String) := do
  let rootNorm := Toolchain.normSlashes root.toString
  let rootPfx := if rootNorm.endsWith "/" then rootNorm else rootNorm ++ "/"
  let rec walk (d : System.FilePath) (acc : Array String) : IO (Array String) := do
    if !(← d.pathExists) then return acc
    let mut cur := acc
    for e in (← d.readDir) do
      if ← e.path.isDir then
        cur ← walk e.path cur
      else
        let pStr := Toolchain.normSlashes e.path.toString
        let rel := if pStr.startsWith rootPfx then strDrop pStr rootPfx.length else e.fileName
        cur := cur.push rel
    return cur
  let files ← walk root #[]
  pure (Toolchain.sortByteOrder files)

structure BuildCliOptions where
  target : String
  projectDir : String
  installUdid : Option String := none
  diagJson : Option String := none
  release : Bool := false
  distribute : Bool := false
  modeOpt : Option String := none
  splitOpt : Option Bool := none
  packageFormat : Option String := none
  keystore : Option String := none
  keyAlias : Option String := none
  keystorePasswordEnv : Option String := none
  keyPasswordEnv : Option String := none
  signingIdentity : Option String := none
  provisioningProfile : Option String := none
  teamId : Option String := none
  cert : Option String := none
  certPasswordEnv : Option String := none
  /-- Web release: run a second Binaryen `-Oz` pass after Emscripten's (≈0.2–0.5% smaller, ~10 s). -/
  sizeMax : Bool := false
  /-- Web release without `-flto` (explicit opt-out; never chosen automatically). -/
  noLto : Bool := false
  progressMode : Option Progress.ProgressMode := none
  deriving Repr, Inhabited, BEq

inductive BuildCliParseResult where
  | help
  | ok (opts : BuildCliOptions)
  | err (msg : String)
  deriving Repr, Inhabited, BEq

def supportedPackageFormats : Array String := #[
  "deb", "tarball", "appdir", "dmg", "ipa", "msix", "aab"
]

def expectedTargetForPackageFormat (fmt : String) : Option String :=
  match fmt with
  | "deb" | "tarball" | "appdir" => some "linux"
  | "dmg" => some "macos"
  | "ipa" => some "ios"
  | "msix" => some "windows"
  | "aab" => some "android"
  | _ => none

/-- Parse `lakeport build` CLI arguments, enforcing `--distribute` (verified distribution intent, implies `--release`)
    separately from `--release` (local/dev-release optimization). -/
def parseBuildCliArgs (args : List String) : BuildCliParseResult := Id.run do
  let mut targetOpt : Option String := none
  let mut projectOpt : Option String := none
  let mut installUdid : Option String := none
  let mut diagJson : Option String := none
  let mut release := false
  let mut distribute := false
  let mut modeOpt : Option String := none
  let mut splitOpt : Option Bool := none
  let mut packageFormat : Option String := none
  let mut keystore : Option String := none
  let mut keyAlias : Option String := none
  let mut keystorePasswordEnv : Option String := none
  let mut keyPasswordEnv : Option String := none
  let mut signingIdentity : Option String := none
  let mut provisioningProfile : Option String := none
  let mut teamId : Option String := none
  let mut cert : Option String := none
  let mut certPasswordEnv : Option String := none
  let mut sizeMax := false
  let mut noLto := false
  let mut progressMode : Option Progress.ProgressMode := none
  let mut rest := args
  while !rest.isEmpty do
    match rest with
    | "--help" :: _ | "-h" :: _ =>
      return .help
    | "--install-udid" :: v :: tl =>
      installUdid := some v
      rest := tl
    | "--diagnostics-json" :: v :: tl =>
      diagJson := some v
      rest := tl
    | "--package" :: v :: tl =>
      packageFormat := some v.toLower
      rest := tl
    | ["--package"] =>
      return .err "lakeport build: missing value for --package (expected deb|tarball|appdir|dmg|ipa|msix|aab)"
    | "--keystore" :: v :: tl =>
      keystore := some v
      rest := tl
    | ["--keystore"] =>
      return .err "lakeport build: missing value for --keystore"
    | "--key-alias" :: v :: tl =>
      keyAlias := some v
      rest := tl
    | ["--key-alias"] =>
      return .err "lakeport build: missing value for --key-alias"
    | "--keystore-password-env" :: v :: tl =>
      keystorePasswordEnv := some v
      rest := tl
    | ["--keystore-password-env"] =>
      return .err "lakeport build: missing value for --keystore-password-env"
    | "--key-password-env" :: v :: tl =>
      keyPasswordEnv := some v
      rest := tl
    | ["--key-password-env"] =>
      return .err "lakeport build: missing value for --key-password-env"
    | "--signing-identity" :: v :: tl =>
      signingIdentity := some v
      rest := tl
    | ["--signing-identity"] =>
      return .err "lakeport build: missing value for --signing-identity"
    | "--provisioning-profile" :: v :: tl =>
      provisioningProfile := some v
      rest := tl
    | ["--provisioning-profile"] =>
      return .err "lakeport build: missing value for --provisioning-profile"
    | "--team-id" :: v :: tl =>
      teamId := some v
      rest := tl
    | ["--team-id"] =>
      return .err "lakeport build: missing value for --team-id"
    | "--cert" :: v :: tl =>
      cert := some v
      rest := tl
    | ["--cert"] =>
      return .err "lakeport build: missing value for --cert"
    | "--cert-password-env" :: v :: tl =>
      certPasswordEnv := some v
      rest := tl
    | ["--cert-password-env"] =>
      return .err "lakeport build: missing value for --cert-password-env"
    | "--progress" :: v :: tl =>
      match Progress.parseProgressMode? v with
      | some m => progressMode := some m; rest := tl
      | none => return .err s!"lakeport build: invalid --progress '{v}' (expected text|json)"
    | ["--progress"] =>
      return .err "lakeport build: missing value for --progress (expected text|json)"
    | "--release" :: tl =>
      release := true
      rest := tl
    | "--distribute" :: tl =>
      distribute := true
      release := true
      rest := tl
    | "--size-max" :: tl =>
      sizeMax := true
      release := true
      rest := tl
    | "--no-lto" :: tl =>
      noLto := true
      rest := tl
    | "--split" :: tl | "--no-split" :: tl =>
      let want := rest.head? == some "--split"
      if let some prev := splitOpt then
        if prev != want then
          return .err "lakeport build: --split and --no-split are mutually exclusive"
      splitOpt := some want
      rest := tl
    | "--ssg" :: tl | "--spa" :: tl =>
      let m := if rest.head? == some "--ssg" then "ssg" else "spa"
      if let some prev := modeOpt then
        if prev != m then
          return .err "lakeport build: --ssg and --spa are mutually exclusive"
      modeOpt := some m
      rest := tl
    | hd :: tl =>
      if hd.startsWith "--install-udid=" then
        installUdid := some (strDrop hd 15)
        rest := tl
      else if hd.startsWith "--diagnostics-json=" then
        diagJson := some (strDrop hd 19)
        rest := tl
      else if hd.startsWith "--package=" then
        packageFormat := some (strDrop hd 10).toLower
        rest := tl
      else if hd.startsWith "--keystore=" then
        keystore := some (strDrop hd 11)
        rest := tl
      else if hd.startsWith "--key-alias=" then
        keyAlias := some (strDrop hd 12)
        rest := tl
      else if hd.startsWith "--keystore-password-env=" then
        keystorePasswordEnv := some (strDrop hd 24)
        rest := tl
      else if hd.startsWith "--key-password-env=" then
        keyPasswordEnv := some (strDrop hd 19)
        rest := tl
      else if hd.startsWith "--signing-identity=" then
        signingIdentity := some (strDrop hd 19)
        rest := tl
      else if hd.startsWith "--provisioning-profile=" then
        provisioningProfile := some (strDrop hd 23)
        rest := tl
      else if hd.startsWith "--team-id=" then
        teamId := some (strDrop hd 10)
        rest := tl
      else if hd.startsWith "--cert=" then
        cert := some (strDrop hd 7)
        rest := tl
      else if hd.startsWith "--cert-password-env=" then
        certPasswordEnv := some (strDrop hd 20)
        rest := tl
      else if hd.startsWith "--progress=" then
        let raw := strDrop hd 11
        match Progress.parseProgressMode? raw with
        | some m => progressMode := some m; rest := tl
        | none => return .err s!"lakeport build: invalid --progress '{raw}' (expected text|json)"
      else if hd.startsWith "-" then
        return .err s!"lakeport build: unknown option '{hd}'"
      else if targetOpt.isNone then
        targetOpt := some hd
        rest := tl
      else if projectOpt.isNone then
        projectOpt := some hd
        rest := tl
      else
        return .err s!"lakeport build: unexpected argument '{hd}'"
    | [] => break

  let some target := targetOpt
    | return .err "lakeport build: missing target (web|android|ios|macos|linux|windows)"
  let some proj := projectOpt
    | return .err "lakeport build: missing <project-dir>"
  if !Project.allBuildTargets.contains target then
    return .err s!"lakeport build: invalid target '{target}' (expected web|android|ios|macos|linux|windows)"
  if modeOpt.isSome && target != "web" then
    return .err s!"lakeport build: --ssg/--spa apply only to the web target (got '{target}')"
  if splitOpt.isSome && target != "web" then
    return .err s!"lakeport build: --split/--no-split apply only to the web target (got '{target}')"
  if (keystore.isSome || keyAlias.isSome || keystorePasswordEnv.isSome || keyPasswordEnv.isSome) && target != "android" then
    return .err s!"lakeport build: --keystore/--key-alias/--keystore-password-env/--key-password-env apply only to the android target (got '{target}')"
  if (signingIdentity.isSome || provisioningProfile.isSome || teamId.isSome) && target != "ios" && target != "macos" then
    return .err s!"lakeport build: --signing-identity/--provisioning-profile/--team-id apply only to ios/macos targets (got '{target}')"
  if (cert.isSome || certPasswordEnv.isSome) && target != "windows" then
    return .err s!"lakeport build: --cert/--cert-password-env apply only to the windows target (got '{target}')"
  if sizeMax && target != "web" then
    return .err s!"lakeport build: --size-max applies only to the web target (got '{target}')"
  if noLto && (target != "web" || !release) then
    return .err "lakeport build: --no-lto applies only to `build web --release`"
  if let some fmt := packageFormat then
    match expectedTargetForPackageFormat fmt with
    | none =>
      return .err s!"lakeport build: unsupported --package format '{fmt}' (expected deb|tarball|appdir|dmg|ipa|msix|aab)"
    | some wantTarget =>
      if wantTarget != target then
        return .err s!"lakeport build: --package {fmt} applies only to target '{wantTarget}' (got '{target}')"
  return .ok {
    target
    projectDir := proj
    installUdid
    diagJson
    release
    distribute
    modeOpt
    splitOpt
    packageFormat
    keystore
    keyAlias
    keystorePasswordEnv
    keyPasswordEnv
    signingIdentity
    provisioningProfile
    teamId
    cert
    certPasswordEnv
    sizeMax
    noLto
    progressMode
  }

structure BuildResult where
  app : Package
  packages : Array Package
  target : String
  order : Array String
  linkModules : Array String
  diags : Array Diag
  cssOutDir : System.FilePath
  bundleCssSha256 : String
  bundleLpcssSha256 : String
  distDir : System.FilePath
  wasmPath : Option System.FilePath := none
  wasmBytes : Nat := 0
  wasmSha256 : String := ""
  wasmGzipBytes : Nat := 0
  /-- Web release: whether the shipped module was built with LTO (false for `--no-lto`). -/
  ltoEnabled : Bool := false
  release : Bool := false
  distribute : Bool := false
  signingStatus : String := "unsigned"
  distributionVerified : Bool := false
  objCacheHits : Nat := 0
  objCacheMisses : Nat := 0
  ssgRoutes : Nat := 0
  apkPath : Option System.FilePath := none
  apkBytes : Nat := 0
  appBundlePath : Option System.FilePath := none
  linuxBinPath : Option System.FilePath := none
  windowsExePath : Option System.FilePath := none
  windowsExeBytes : Nat := 0
  packageFormat : Option String := none
  packageArtifactPath : Option System.FilePath := none
  packageArtifactBytes : Nat := 0
  nativeDir : Option System.FilePath := none
  nativeSourcesCount : Nat := 0
  tailwindActive : Bool := false
  phaseTimings : Array Pipeline.PhaseTiming := #[]
  config : Option Config.ResolvedConfig := none
  reportJson : Lean.Json
  deriving Inhabited

structure PipelineState where
  app : Package
  packages : Array Package
  target : String
  precheck : Bool
  requireEntry : Bool
  quiet : Bool
  command : String := "build"
  release : Bool := false
  distribute : Bool := false
  emitC : Bool := true
  config : Config.ResolvedConfig
  pipeline : Pipeline.PipelineInstance
  dotDir : System.FilePath
  genDir : System.FilePath
  buildDir : System.FilePath
  oleanDir : System.FilePath
  cDir : System.FilePath
  diags : Array Diag := #[]
  base : Array String := #[]
  modules : Std.HashMap String Module := {}
  moduleNames : Array String := #[]
  globalSheets : Array Sheet := #[]
  globalSet : Array String := #[]
  themeColors : Array String := #[]
  tailwindActive : Bool := false
  tailwindMeta : Option Lean.Json := none
  cssDependencies : Array System.FilePath := #[]
  discoveredFonts : Array Assets.FontRecord := #[]
  cssCache : Std.HashMap String (Option Sheet) := {}
  localSheets : Array Sheet := #[]
  lpResults : Std.HashMap String LpResult := {}
  cssOutDir : System.FilePath := ""
  bundleCssSha256 : String := ""
  bundleLpcssSha256 : String := ""
  nativeRulesCount : Nat := 0
  nativeKeyframesCount : Nat := 0
  nativeSkippedCount : Nat := 0
  cssReportJson : Lean.Json := Lean.Json.mkObj []
  rootMod : Option Module := none
  allModules : Std.HashMap String Module := {}
  deps : Std.HashMap String (Array String) := {}
  order : Array String := #[]
  phases : Array (String × Lean.Json) := #[]

def logLine (st : PipelineState) (msg : String) : IO Unit := do
  if !st.quiet then
    Progress.printlnFlushed msg

def pushErr (st : PipelineState) (file : String) (line col : Nat) (msg : String) (code : String := "lakeport") : PipelineState :=
  { st with diags := st.diags.push { file, line, col, message := msg, code, severity := "error" } }

def failIfErrors (st : PipelineState) (phase : String) : Except CliError Unit :=
  if st.diags.any (·.severity == "error") then
    .error (.buildFailed st.diags phase)
  else
    .ok ()

def setPhase (st : PipelineState) (k : String) (v : Lean.Json) : PipelineState :=
  let filtered := st.phases.filter (fun (ek, _) => ek != k)
  { st with phases := filtered.push (k, v) }

def findPackageOf (packages : Array Package) (realFile : System.FilePath) : Option (Nat × Package × String) := Id.run do
  let fStr := Toolchain.normSlashes realFile.toString
  let fCmp := Toolchain.normPathForCompare realFile.toString
  let mut best : Option (Nat × Package × String) := none
  for i in [0:packages.size] do
    let pkg := packages[i]!
    let srcNorm := Toolchain.normSlashes pkg.srcDir.toString
    let srcPfx := if srcNorm.endsWith "/" then srcNorm else srcNorm ++ "/"
    let srcCmp := Toolchain.normPathForCompare srcPfx
    if fCmp.startsWith srcCmp then
      let rel := strDrop fStr srcPfx.length
      match best with
      | none => best := some (i, pkg, rel)
      | some (_, prevPkg, _) =>
        if pkg.srcDir.toString.length > prevPkg.srcDir.toString.length then
          best := some (i, pkg, rel)
  return best

def initPipeline (projectDir : System.FilePath) (target : String) (precheck : Bool) (requireEntry : Bool)
    (quiet : Bool := false) (command : String := "build") (release : Bool := false)
    (extraPlugins : Array PluginHooks.BuildPlugin := #[]) (distribute : Bool := false)
    (emitC : Bool := true) :
    IO (Except CliError PipelineState) := do
  let effRelease := release || distribute
  Progress.configureInactiveQuiet quiet
  match ← Project.loadPackage projectDir with
  | .error e => return .error e
  | .ok app =>
    let baseCfg ← match ← Config.loadResolvedConfig app command target effRelease none distribute with
      | .ok c => pure c
      | .error e => return .error e
    let pipeInst ← match ← Pipeline.PipelineInstance.create baseCfg extraPlugins with
      | .ok p => pure p
      | .error e => return .error e
    let packages := Project.allPackages app
    let dot := app.root / ".lakeport"
    let genDir := dot / (if target == "web" then "gen" else s!"gen-{target}")
    let buildDir := dot / "build" / target
    return .ok {
      app
      packages
      target
      precheck
      requireEntry
      quiet
      command
      release := effRelease
      distribute
      emitC
      config := pipeInst.config
      pipeline := pipeInst
      dotDir := dot
      genDir
      buildDir
      oleanDir := buildDir / "olean"
      cDir := buildDir / "c"
    }


def tailStr (s : String) (n : Nat) : String :=
  if s.length > n then strDrop s (s.length - n) else s

def headStr (s : String) (n : Nat) : String :=
  if s.length > n then strTake s n else s

/-- Keep leading `error:` diagnostics before long linker command echoes. -/
def summarizeStderr (s : String) (maxChars : Nat) : String :=
  let errLines := (s.splitOn "\n").filter fun l =>
    (l.splitOn "error:").length > 1 || (l.splitOn "Error:").length > 1
  if errLines.isEmpty then headStr (strTrim s) maxChars
  else headStr ("\n".intercalate errLines) maxChars

/-- Binaryen `-Oz` (`merge-similar-functions`) prefixes merged helper symbols in `--emit-symbol-map`
    with `byn$<pass>$<origSymbol>` (e.g. `byn$mgfn-shared$_init_l_Lean_Parser_...`). Strip only that
    `byn$<pass>$` wrapper when preparing the symbol-audit input so `VerifyStage3b.auditBundleSymbols`
    attributes merged functions to their true `llvm-nm` definer in `.a`/`.o` without masking any
    forbidden symbol name. -/
def normalizeBinaryenSymbolMap (symText : String) : String :=
  let lines := (symText.splitOn "\n").map fun line =>
    let parts := line.splitOn ":"
    if parts.length < 2 then line
    else
      let idx := parts[0]!
      let name := ":".intercalate (parts.drop 1)
      let norm :=
        if name.startsWith "byn$" then
          let ds := (strDrop name 4).splitOn "$"
          if ds.length >= 2 && !ds[0]!.isEmpty then "$".intercalate (ds.drop 1) else name
        else name
      idx ++ ":" ++ norm
  "\n".intercalate lines

def setTop (j : Lean.Json) (k : String) (v : Lean.Json) : Lean.Json :=
  match j with
  | .obj _ => j.setObjVal! k v
  | _ => Lean.Json.mkObj [(k, v)]


def fileSize (p : System.FilePath) : IO Nat := do
  return (← p.metadata).byteSize.toNat

/-- Deterministic level-9 gzip compression (`mtime=0`, no filename) via linked zlib; returns `(rawBytes, gzBytes)`. -/
def gzipKeep (p : System.FilePath) : IO (Except String (Nat × Nat)) := do
  let gz : System.FilePath := p.toString ++ ".gz"
  try
    Ffi.gzipFile p.toString gz.toString
    return .ok ((← fileSize p), (← fileSize gz))
  catch e =>
    return .error s!"gzip {p} -> {gz} failed: {e}"


def isSafeRelFile (f : String) : Bool :=
  !f.isEmpty && !f.startsWith "/" && (f.splitOn "..").length == 1 && (f.splitOn "\\").length == 1


end LakeportCli.Build
