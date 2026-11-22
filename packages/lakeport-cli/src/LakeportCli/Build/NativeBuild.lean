import Std.Data.HashMap
import Lean.Data.Json
import LakeportCli.Ffi
import LakeportCli.Types
import LakeportCli.Toolchain
import LakeportCli.Project
import LakeportCli.ApkPackager
import LakeportCli.IosPackager
import LakeportCli.DesktopPackager
import LakeportCli.Config
import LakeportCli.Assets
import LakeportCli.PluginHooks
import LakeportCli.Pipeline
import LakeportCli.Build.Common
import LakeportCli.Build.LeanCompile
import LakeportCli.WasmCache

namespace LakeportCli.Build

/-- Run `lakeport prepare-native <project> --target <android|ios|macos|linux|windows>`. -/
def prepareNative (projectDir : System.FilePath) (target : String) (quiet : Bool := false)
    (command : String := "build") (release : Bool := false) :
    IO (Except CliError BuildResult) := do
  if !Project.nativeTargets.contains target then
    return .error (.projectError s!"unsupported native target '{target}' (expected android|ios|macos|linux|windows)")
  let st0 ← match ← initPipeline projectDir target true true quiet (command := command) (release := release) with
    | .ok s => pure s
    | .error e => return .error e
  let stCheck ← match ← runCheckPipeline st0 with
    | .ok s => pure s
    | .error e => return .error e
  let nat := stCheck.dotDir / "native" / target
  removeDirRecursiveIfExists nat
  IO.FS.createDirAll (nat / "c")
  let stNat ← match ← stepNatlit stCheck (nat / "c-w32") with
    | .ok s => pure s
    | .error e => return .error e

  let linkMods := computeClosure stNat rootModuleName
  let mut srcsJson : Array Lean.Json := #[]
  for name in stNat.order do
    let m := stNat.allModules.get! name
    let cSrc := stNat.cDir / (name ++ ".c")
    if !(← cSrc.pathExists) then
      srcsJson := srcsJson.push <| Lean.Json.mkObj [
        ("module", .str name),
        ("package", .str m.pkgName),
        ("runtime", .bool false),
        ("proof_only", .bool true),
        ("c_bytes", .num 0)
      ]
      continue
    Toolchain.copyFileVerified cSrc (nat / "c" / (name ++ ".c"))
    let cSha ← Ffi.sha256File cSrc.toString
    let w32Sha ← Ffi.sha256File (nat / "c-w32" / (name ++ ".w32.c")).toString
    srcsJson := srcsJson.push <| Lean.Json.mkObj [
      ("module", .str name),
      ("package", .str m.pkgName),
      ("runtime", .bool (linkMods.contains name)),
      ("c", .str s!"c/{name}.c"),
      ("c_sha256", .str cSha),
      ("c_w32", .str s!"c-w32/{name}.w32.c"),
      ("c_w32_sha256", .str w32Sha)
    ]

  let dist := stNat.app.root / stNat.app.lakeport.outDir / target
  IO.FS.createDirAll dist
  Toolchain.copyFileVerified (stNat.cssOutDir / "bundle.lpcss") (dist / "bundle.lpcss")
  Toolchain.copyFileVerified (stNat.cssOutDir / "bundle.lpcss") (nat / "bundle.lpcss")

  -- Stage assets, custom fonts, and public/ across dist/<target> and .lakeport/native/<target>
  let tStage0 ← Ffi.nowMs
  let assetsRes ← try
      Assets.stageProjectAssets stNat.app.root stNat.config.assets dist target (some nat)
    catch e =>
      return .error (.buildFailed #[{
        file := "assets", line := 1, col := 1, message := e.toString, code := "assets"
      }] "assets")

  let utcNow ← Ffi.utcIso8601
  let shimSha ← Ffi.sha256File Toolchain.shimPath.toString
  let hdrSha ← Ffi.sha256File Toolchain.lp2HeaderPath.toString
  let lpcssSha ← Ffi.sha256File (dist / "bundle.lpcss").toString
  let lk := stNat.app.lakeport
  let cmdAckId : Lean.Json := match lk.web.commandAck with
    | some ca => .num ca.messageId
    | none => .null
  let pubEnvJson := Lean.Json.mkObj (stNat.config.env.publicVars.toList.map fun (k, v) => (k, Lean.Json.str v))

  let manifest := Lean.Json.mkObj [
    ("format", .str "lakeport-native-manifest/1"),
    ("target", .str target),
    ("package", .str stNat.app.name),
    ("generated", .str utcNow),
    ("root", Lean.Json.mkObj [
      ("module", .str rootModuleName),
      ("init_symbol", .str ("initialize_" ++ rootModuleName)),
      ("exports", .arr #[.str "lakeport_create", .str "lakeport_step", .str "lakeport_checkpoint", .str "lakeport_restore"]),
      ("shim", Lean.Json.mkObj [
        ("path", .str Toolchain.shimPath.toString),
        ("sha256", .str shimSha),
        ("header", .str Toolchain.lp2HeaderPath.toString),
        ("header_sha256", .str hdrSha),
        ("define", .str ("-DLP_ROOT_INIT=initialize_" ++ rootModuleName))
      ])
    ]),
    ("link_order", .arr (linkMods.map Lean.Json.str)),
    ("sources", .arr srcsJson),
    ("c_variants", Lean.Json.mkObj [
      ("c", .str "Lean 4.35 C as emitted on the 64-bit host (arm64-v8a, arm64, x86_64)"),
      ("c-w32", .str "natlit-lowered (WasmNatLit.lowerBytes+auditBytes) for 32-bit ABIs")
    ]),
    ("cflags_required", Lean.Json.mkObj [
      ("64-bit", .arr #[]),
      ("32-bit", .arr #[.str "-DLEAN_EMSCRIPTEN"])
    ]),
    ("base_closure", Lean.Json.mkObj [
      ("archives_needed", .arr #[.str "libLakeportCoreClosure", .str "libStd", .str "libInit", .str "libleanrt", .str "libuv"]),
      ("android_prebuilt_reference", .str "Configure Android runtime archives explicitly"),
      ("olean_closure", .str Toolchain.oleanBaseSource.toString)
    ]),
    ("include", .str (Toolchain.leanTcDir / "include").toString),
    ("styles", Lean.Json.mkObj [
      ("lpcss", .str "bundle.lpcss"),
      ("lpcss_sha256", .str lpcssSha),
      ("lpcss_version", .num 1),
      ("tailwind_active", .bool stNat.tailwindActive),
      ("tailwind", stNat.tailwindMeta.getD .null),
      ("native_rules", .num stNat.nativeRulesCount),
      ("native_skipped", .num stNat.nativeSkippedCount)
    ]),
    ("fonts", .arr (assetsRes.fonts.map Assets.FontRecord.toJson)),
    ("assets", assetsRes.toManifestJson target),
    ("env", pubEnvJson),
    ("protocol", Lean.Json.mkObj [
      ("glue_abi", .num 5),
      ("wire_schema", .num 3),
      ("hostEpoch", .arr (lk.hostEpoch.map jsonNat)),
      ("named", Lean.Json.mkObj [("dragDrop", .num 2), ("commandAck", cmdAckId), ("effectResponse", .num 5)]),
      ("caps", Lean.Json.mkObj [("publicCap", .num lk.web.caps.publicCap), ("heldCap", .num lk.web.caps.heldCap)])
    ])
  ]
  Toolchain.saveJson (nat / "manifest.json") manifest
  Toolchain.saveJson (dist / "manifest.json") manifest

  -- Run Vite-style `optimizeBundle` -> `generateBundle` -> `writeBundle` hooks for native target
  let mut bundleState : PluginHooks.BundleState := {
    target := target
    distDir := dist
    artifacts := #[
      { fileName := "bundle.lpcss", kind := "lpcss", sha256 := lpcssSha, bytes := (← fileSize (dist / "bundle.lpcss")) },
      { fileName := "manifest.json", kind := "manifest", sha256 := Ffi.sha256Str manifest.compress, bytes := manifest.compress.toUTF8.size }
    ] ++ (assetsRes.assets.map fun a => {
      fileName := a.outputRel, kind := a.kind, sha256 := a.sha256, bytes := a.bytes, sourcePath := some a.sourceRel
    }) ++ (assetsRes.fonts.map fun f => {
      fileName := f.outputRel, kind := "font", sha256 := f.sha256, bytes := f.bytes, sourcePath := some f.sourceRel
    })
  }
  bundleState ← match ← stNat.pipeline.runOptimizeBundle bundleState with
    | .ok b => pure b
    | .error e => return .error e
  bundleState ← match ← stNat.pipeline.runGenerateBundle bundleState with
    | .ok b => pure b
    | .error e => return .error e
  match ← stNat.pipeline.runWriteBundle bundleState with
    | .ok () => pure ()
    | .error e => return .error e
  let tStage1 ← Ffi.nowMs
  stNat.pipeline.recordPhase "native:stage" (tStage1 - tStage0).toNat
    s!"{assetsRes.assets.size} assets, {assetsRes.fonts.size} fonts, {bundleState.extraFiles.size} plugin file(s)"

  let manSha ← Ffi.sha256File (nat / "manifest.json").toString
  let natPhase := Lean.Json.mkObj [
    ("dir", .str nat.toString),
    ("dist", .str dist.toString),
    ("sources", .num srcsJson.size),
    ("manifest_sha256", .str manSha),
    ("bundle_hooks", bundleState.toJson)
  ]
  let stFinal := setPhase stNat "native" natPhase
  let timings ← stFinal.pipeline.getTimings
  let repJson := buildReportJson stFinal timings
  Toolchain.saveJson (stFinal.buildDir / "build-manifest.json") repJson
  if !quiet then
    logLine stFinal (Pipeline.formatPhaseReport timings)
  let baseRes := finalizeResult stFinal dist timings
  return .ok { baseRes with
    nativeDir := some nat
    nativeSourcesCount := srcsJson.size
  }

private def validateCommonWorkerBudgetPreflight : IO (Except CliError Unit) := do
  match ← WasmCache.resolveCommonWorkerBudgetEnv with
  | .ok _ => pure (.ok ())
  | .error msg => pure (.error (.toolError msg))

/-- Run `lakeport build android <project>`. -/
def buildAndroid (projectDir : System.FilePath) (quiet : Bool := false) (release : Bool := false) (devModule : Bool := false)
    (distOverride : Option System.FilePath := none)
    (devPublicKey : Option System.FilePath := none) : IO (Except CliError BuildResult) := do
  match ← validateCommonWorkerBudgetPreflight with
  | .ok () => pure ()
  | .error e => return .error e
  let prep ← match ← prepareNative projectDir "android" quiet with
    | .ok r => pure r
    | .error e => return .error e
  let natDir := prep.nativeDir.getD (prep.app.root / ".lakeport/native/android")
  let dist := distOverride.getD prep.distDir
  IO.FS.createDirAll dist
  if dist != prep.distDir then
    Toolchain.copyFileVerified (prep.distDir / "bundle.lpcss") (dist / "bundle.lpcss")
  let lk := prep.app.lakeport
  let appId := lk.android.applicationId.getD lk.bundleId
  let title := lk.android.title.getD (lk.web.title.getD prep.app.name)
  let outApk := dist / s!"{prep.app.name}.apk"
  let spec : ApkPackager.ApkBuildSpec := {
    appName := prep.app.name
    applicationId := appId
    title := title
    minSdk := lk.android.minSdk
    targetSdk := lk.android.targetSdk
    versionCode := lk.android.versionCode
    versionName := lk.android.versionName
    lpcss := dist / "bundle.lpcss"
    generatedCDir := some natDir
    rootSymbol := some ("initialize_" ++ rootModuleName)
    hostEpoch := lk.hostEpoch
    nodeCapacity := lk.nodeCapacity
    appAssetsDir := some (prep.app.root / "assets")
    plugins := Project.discoverPlugins prep.app
    outApk := outApk
    release := release
    devModule := devModule
    devPublicKey := devPublicKey
  }
  try
    let _ ← ApkPackager.packageApk spec
    let apkBytes ← IO.FS.readBinFile outApk
    return .ok { prep with
      distDir := dist
      apkPath := some outApk
      apkBytes := apkBytes.size
      release := release
    }
  catch e =>
    return .error (.buildFailed #[{ file := "lakefile.toml", line := 1, col := 1, message := s!"APK packager failed: {e}", code := "android" }] "apk")

/-- Run `lakeport build ios <project> [--install-udid UDID]`. -/
def buildIos (projectDir : System.FilePath) (installUdid : Option String := none) (quiet : Bool := false)
    (release : Bool := false) :
    IO (Except CliError BuildResult) := do
  match ← validateCommonWorkerBudgetPreflight with
  | .ok () => pure ()
  | .error e => return .error e
  let prep ← match ← prepareNative projectDir "ios" quiet with
    | .ok r => pure r
    | .error e => return .error e
  let natDir := prep.nativeDir.getD (prep.app.root / ".lakeport/native/ios")
  let dist := prep.distDir
  let lk := prep.app.lakeport
  let bundleId := lk.ios.bundleId.getD lk.bundleId
  let title := lk.ios.title.getD (lk.web.title.getD prep.app.name)
  let archs := ((lk.ios.archs.splitOn ",").map strTrim).filter (fun s => !s.isEmpty) |>.toArray
  let outApp := dist / s!"{prep.app.name}.app"
  let spec : IosPackager.IosBuildSpec := {
    appName := prep.app.name
    bundleId := bundleId
    title := title
    minIos := lk.ios.minIos
    archs := if archs.isEmpty then #["arm64", "x86_64"] else archs
    lpcss := dist / "bundle.lpcss"
    generatedCDir := some natDir
    rootSymbol := some ("initialize_" ++ rootModuleName)
    hostEpoch := lk.hostEpoch
    nodeCapacity := lk.nodeCapacity
    appAssetsDir := some (prep.app.root / "assets")
    plugins := Project.discoverPlugins prep.app
    outApp := outApp
    installUdid := installUdid
    release := release
  }
  try
    let _ ← IosPackager.packageIosSimApp spec
    return .ok { prep with appBundlePath := some outApp, release := release }
  catch e =>
    return .error (.buildFailed #[{ file := "lakefile.toml", line := 1, col := 1, message := s!"iOS packager failed: {e}", code := "ios" }] "ios")

/-- Run `lakeport build macos <project>`. -/
def buildMacos (projectDir : System.FilePath) (quiet : Bool := false) (release : Bool := false) : IO (Except CliError BuildResult) := do
  match ← validateCommonWorkerBudgetPreflight with
  | .ok () => pure ()
  | .error e => return .error e
  let prep ← match ← prepareNative projectDir "macos" quiet with
    | .ok r => pure r
    | .error e => return .error e
  let natDir := prep.nativeDir.getD (prep.app.root / ".lakeport/native/macos")
  let dist := prep.distDir
  let lk := prep.app.lakeport
  let bundleId := lk.desktop.bundleId.getD lk.bundleId
  let title := lk.desktop.title.getD (lk.web.title.getD prep.app.name)
  let outApp := dist / s!"{prep.app.name}.app"
  let spec : DesktopPackager.DesktopBuildSpec := {
    appName := prep.app.name
    bundleId := bundleId
    title := title
    width := lk.desktop.width
    height := lk.desktop.height
    lpcss := dist / "bundle.lpcss"
    generatedCDir := natDir
    rootSymbol := "initialize_" ++ rootModuleName
    hostEpoch := lk.hostEpoch
    nodeCapacity := lk.nodeCapacity
    appAssetsDir := some (prep.app.root / "assets")
    plugins := Project.discoverPlugins prep.app
    outPath := outApp
    release := release
  }
  try
    let _ ← DesktopPackager.packageMacos spec
    return .ok { prep with appBundlePath := some outApp, release := release }
  catch e =>
    return .error (.buildFailed #[{ file := "lakefile.toml", line := 1, col := 1, message := s!"macOS packager failed: {e}", code := "macos" }] "macos")

/-- Run `lakeport build linux <project>`. -/
def buildLinux (projectDir : System.FilePath) (quiet : Bool := false) (release : Bool := false) (devModule : Bool := false) (distOverride : Option System.FilePath := none) : IO (Except CliError BuildResult) := do
  match ← validateCommonWorkerBudgetPreflight with
  | .ok () => pure ()
  | .error e => return .error e
  let prep ← match ← prepareNative projectDir "linux" quiet with
    | .ok r => pure r
    | .error e => return .error e
  let natDir := prep.nativeDir.getD (prep.app.root / ".lakeport/native/linux")
  let dist := distOverride.getD prep.distDir
  IO.FS.createDirAll dist
  if dist != prep.distDir then
    Toolchain.copyFileVerified (prep.distDir / "bundle.lpcss") (dist / "bundle.lpcss")
  let lk := prep.app.lakeport
  let bundleId := lk.desktop.bundleId.getD lk.bundleId
  let title := lk.desktop.title.getD (lk.web.title.getD prep.app.name)
  let outBin := dist / prep.app.name
  let spec : DesktopPackager.DesktopBuildSpec := {
    appName := prep.app.name
    bundleId := bundleId
    title := title
    width := lk.desktop.width
    height := lk.desktop.height
    lpcss := dist / "bundle.lpcss"
    generatedCDir := natDir
    rootSymbol := "initialize_" ++ rootModuleName
    hostEpoch := lk.hostEpoch
    nodeCapacity := lk.nodeCapacity
    appAssetsDir := some (prep.app.root / "assets")
    plugins := Project.discoverPlugins prep.app
    outPath := outBin
    devModule := devModule
    release := release
  }
  try
    let _ ← DesktopPackager.packageLinux spec
    return .ok { prep with distDir := dist, linuxBinPath := some outBin, release := release }
  catch e =>
    return .error (.buildFailed #[{ file := "lakefile.toml", line := 1, col := 1, message := s!"Linux desktop packager failed: {e}", code := "linux" }] "linux")

/-- Candidate Windows cross compilers probed on the build host (reported, never assumed). -/
def windowsCrossCandidates : Array String := #[
  "x86_64-w64-mingw32-gcc", "x86_64-w64-mingw32-clang", "x86_64-w64-mingw32-cc", "clang-cl", "zig"
]

/-- Probe PATH for Windows cross compilers: `(name, resolvedPath?)`. -/
def probeWindowsCross : IO (Array (String × Option String)) := do
  let mut out := #[]
  for c in windowsCrossCandidates do
    let r ← try IO.Process.output { cmd := "/usr/bin/which", args := #[c] }
      catch _ => pure { exitCode := 1, stdout := "", stderr := "" }
    out := out.push (c, if r.exitCode == 0 then some (strTrim r.stdout) else none)
  pure out

/-- Run `lakeport build windows <project> [--release]`. Success requires the packager to return AND a
    PE image (`MZ`) at `dist/windows/<app>.exe`; anything else is an explicit failed gate (no fake success). -/
def buildWindows (projectDir : System.FilePath) (quiet : Bool := false) (release : Bool := false) (devModule : Bool := false)
    (distOverride : Option System.FilePath := none) :
    IO (Except CliError BuildResult) := do
  match ← validateCommonWorkerBudgetPreflight with
  | .ok () => pure ()
  | .error e => return .error e
  let prep ← match ← prepareNative projectDir "windows" quiet with
    | .ok r => pure r
    | .error e => return .error e
  let natDir := prep.nativeDir.getD (prep.app.root / ".lakeport/native/windows")
  let dist := distOverride.getD prep.distDir
  IO.FS.createDirAll dist
  if dist != prep.distDir then
    Toolchain.copyFileVerified (prep.distDir / "bundle.lpcss") (dist / "bundle.lpcss")
  let lk := prep.app.lakeport
  let bundleId := lk.desktop.bundleId.getD lk.bundleId
  let title := lk.desktop.title.getD (lk.web.title.getD prep.app.name)
  let outExe := dist / s!"{prep.app.name}.exe"
  let probe ← probeWindowsCross
  let found := probe.filterMap (fun (n, p) => p.map (fun x => s!"{n}={x}"))
  let probeStr := if found.isEmpty then
      s!"no Windows cross toolchain on this host (probed: {", ".intercalate windowsCrossCandidates.toList})"
    else s!"cross toolchain candidates: {", ".intercalate found.toList}"
  let gateFail (msg : String) : IO (Except CliError BuildResult) :=
    pure (.error (.buildFailed #[{ file := "lakefile.toml", line := 1, col := 1, message := s!"gate windows-build FAILED: {msg}; {probeStr}. No .exe produced; runtime behaviour on Windows is UNKNOWN.", code := "windows" }] "windows"))
  let spec : DesktopPackager.DesktopBuildSpec := {
    appName := prep.app.name
    bundleId := bundleId
    title := title
    width := lk.desktop.width
    height := lk.desktop.height
    lpcss := dist / "bundle.lpcss"
    generatedCDir := natDir
    rootSymbol := "initialize_" ++ rootModuleName
    hostEpoch := lk.hostEpoch
    nodeCapacity := lk.nodeCapacity
    appAssetsDir := some (prep.app.root / "assets")
    plugins := Project.discoverPlugins prep.app
    outPath := outExe
    release := release
    devModule := devModule
  }
  let receipt ← try DesktopPackager.packageWindows spec
    catch e => return ← gateFail s!"Windows desktop packager failed: {e}"
  if !(← outExe.pathExists) then
    return ← gateFail s!"packager returned but {outExe} does not exist"
  let exeBytes ← IO.FS.readBinFile outExe
  if exeBytes.size < 2 || exeBytes.get! 0 != 0x4d || exeBytes.get! 1 != 0x5a then
    return ← gateFail s!"{outExe} is not a PE image (missing MZ header)"
  let rep := setTop (setTop prep.reportJson "windows" receipt) "release" (.bool release)
  Toolchain.saveJson (prep.app.root / ".lakeport/build/windows/build-manifest.json") rep
  return .ok { prep with
    distDir := dist
    windowsExePath := some outExe
    windowsExeBytes := exeBytes.size
    reportJson := rep
    release := release
  }

end LakeportCli.Build
