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
import LakeportCli.Progress
import LakeportCli.Pipeline
import LakeportCli.Build.Common
import LakeportCli.Build.LeanCompile
import LakeportCli.WasmCache

namespace LakeportCli.Build

/-- Run `lakeport prepare-native <project> --target <android|ios|macos|linux|windows>`. -/
def prepareNative (projectDir : System.FilePath) (target : String) (quiet : Bool := false)
    (command : String := "build") (release : Bool := false) (distribute : Bool := false) :
    IO (Except CliError BuildResult) := do
  if !Project.nativeTargets.contains target then
    return .error (.projectError s!"unsupported native target '{target}' (expected android|ios|macos|linux|windows)")
  let effRelease := release || distribute
  let st0 ← match ← initPipeline projectDir target true true quiet (command := command) (release := effRelease) (distribute := distribute) with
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
  Progress.phaseStart "native:stage" target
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

private def nonEmptyEnvTrimmed (varName : String) : IO (Option String) := do
  match ← IO.getEnv varName with
  | some v =>
    let t := strTrim v
    pure (if t.isEmpty then none else some t)
  | none => pure none

private def nonEmptyEnvRaw (varName : String) : IO (Option String) := do
  match ← IO.getEnv varName with
  | some v => pure (if v.isEmpty then none else some v)
  | none => pure none

private def resolveProjectRelPath (root : System.FilePath) (raw : String) : System.FilePath :=
  let p := System.FilePath.mk raw
  if p.isAbsolute then p else root / p

private def loadProjectDistributionConfig (projectDir : System.FilePath) (target : String)
    (release distribute : Bool) :
    IO (Except CliError (System.FilePath × Config.DistributionConfig × AndroidSigningToml × AppleSigningToml × AppleSigningToml × WindowsSigningToml)) := do
  match ← Project.loadPackage projectDir with
  | .error e => return .error e
  | .ok app =>
    match ← Config.loadResolvedConfig app "build" target (release || distribute) none distribute with
    | .error e => return .error e
    | .ok cfg =>
      return .ok (app.root, cfg.distribution, app.lakeport.android.signing, app.lakeport.ios.signing, app.lakeport.desktop.signing, app.lakeport.desktop.windowsSigning)

private def resolveAndroidSigning (appRoot : System.FilePath) (cfg : Config.AndroidSigningConfig)
    (tomlSigning : AndroidSigningToml := {})
    (cliKeystore : Option String := none)
    (cliKeyAlias : Option String := none)
    (cliStorePassEnv : Option String := none)
    (cliKeyPassEnv : Option String := none) :
    IO (Option System.FilePath × Option String × Option String × Option String) := do
  let trimOpt (o : Option String) : Option String := o.map strTrim |>.filter (!·.isEmpty)
  let ksRaw ← match trimOpt cliKeystore with
    | some p => pure (some p)
    | none =>
      match ← nonEmptyEnvTrimmed "LAKEPORT_ANDROID_KEYSTORE" with
      | some p => pure (some p)
      | none => pure ((trimOpt tomlSigning.keystore).orElse fun _ => trimOpt cfg.keystorePath)
  let ksPath := ksRaw.map (resolveProjectRelPath appRoot)
  let aliasOpt ← match trimOpt cliKeyAlias with
    | some a => pure (some a)
    | none =>
      match ← nonEmptyEnvTrimmed "LAKEPORT_ANDROID_KEY_ALIAS" with
      | some a => pure (some a)
      | none => pure ((trimOpt tomlSigning.keyAlias).orElse fun _ => trimOpt cfg.keyAlias)
  let storePassOpt ← match trimOpt cliStorePassEnv with
    | some envName => nonEmptyEnvRaw envName
    | none =>
      match ← nonEmptyEnvRaw "LAKEPORT_ANDROID_STORE_PASSWORD" with
      | some p => pure (some p)
      | none =>
        match (trimOpt tomlSigning.keystorePasswordEnv).orElse (fun _ => trimOpt cfg.storePasswordEnv) with
        | some envName => nonEmptyEnvRaw envName
        | none => pure none
  let keyPassOpt ← match trimOpt cliKeyPassEnv with
    | some envName => nonEmptyEnvRaw envName
    | none =>
      match ← nonEmptyEnvRaw "LAKEPORT_ANDROID_KEY_PASSWORD" with
      | some p => pure (some p)
      | none =>
        match (trimOpt tomlSigning.keyPasswordEnv).orElse (fun _ => trimOpt cfg.keyPasswordEnv) with
        | some envName => nonEmptyEnvRaw envName
        | none => pure none
  pure (ksPath, aliasOpt, storePassOpt, keyPassOpt)

private def resolveIosSigning (appRoot : System.FilePath) (cfg : Config.AppleSigningConfig)
    (tomlSigning : AppleSigningToml := {})
    (cliIdentity : Option String := none)
    (cliProfile : Option String := none)
    (cliTeamId : Option String := none) :
    IO (Option String × Option System.FilePath × Option String) := do
  let trimOpt (o : Option String) : Option String := o.map strTrim |>.filter (!·.isEmpty)
  let idOpt ← match trimOpt cliIdentity with
    | some v => pure (some v)
    | none =>
      match ← nonEmptyEnvTrimmed "LAKEPORT_IOS_SIGNING_IDENTITY" with
      | some v => pure (some v)
      | none => pure ((trimOpt tomlSigning.signingIdentity).orElse fun _ => trimOpt cfg.signingIdentity)
  let profRaw ← match trimOpt cliProfile with
    | some v => pure (some v)
    | none =>
      match ← nonEmptyEnvTrimmed "LAKEPORT_IOS_PROVISIONING_PROFILE" with
      | some v => pure (some v)
      | none => pure ((trimOpt tomlSigning.provisioningProfile).orElse fun _ => trimOpt cfg.provisioningProfile)
  let teamOpt ← match trimOpt cliTeamId with
    | some v => pure (some v)
    | none =>
      match ← nonEmptyEnvTrimmed "LAKEPORT_IOS_TEAM_ID" with
      | some v => pure (some v)
      | none => pure ((trimOpt tomlSigning.teamId).orElse fun _ => trimOpt cfg.teamId)
  pure (idOpt, profRaw.map (resolveProjectRelPath appRoot), teamOpt)

private def resolveMacosSigning (appRoot : System.FilePath) (cfg : Config.AppleSigningConfig)
    (tomlSigning : AppleSigningToml := {})
    (cliIdentity : Option String := none)
    (cliProfile : Option String := none)
    (cliTeamId : Option String := none) :
    IO (Option String × Option System.FilePath × Option String) := do
  let trimOpt (o : Option String) : Option String := o.map strTrim |>.filter (!·.isEmpty)
  let idOpt ← match trimOpt cliIdentity with
    | some v => pure (some v)
    | none =>
      match ← nonEmptyEnvTrimmed "LAKEPORT_MACOS_SIGNING_IDENTITY" with
      | some v => pure (some v)
      | none => pure ((trimOpt tomlSigning.signingIdentity).orElse fun _ => trimOpt cfg.signingIdentity)
  let profRaw ← match trimOpt cliProfile with
    | some v => pure (some v)
    | none =>
      match ← nonEmptyEnvTrimmed "LAKEPORT_MACOS_PROVISIONING_PROFILE" with
      | some v => pure (some v)
      | none => pure ((trimOpt tomlSigning.provisioningProfile).orElse fun _ => trimOpt cfg.provisioningProfile)
  let teamOpt ← match trimOpt cliTeamId with
    | some v => pure (some v)
    | none =>
      match ← nonEmptyEnvTrimmed "LAKEPORT_MACOS_TEAM_ID" with
      | some v => pure (some v)
      | none => pure ((trimOpt tomlSigning.teamId).orElse fun _ => trimOpt cfg.teamId)
  pure (idOpt, profRaw.map (resolveProjectRelPath appRoot), teamOpt)

private def resolveLinuxSigner (cfg : Config.DesktopSigningConfig) : IO (Option String) := do
  match ← nonEmptyEnvTrimmed "LAKEPORT_LINUX_SIGNER" with
  | some v => pure (some v)
  | none => pure (cfg.linuxSigner.map strTrim |>.filter (fun s => !s.isEmpty))

private def resolveWindowsSigning (appRoot : System.FilePath) (cfg : Config.DesktopSigningConfig)
    (tomlSigning : WindowsSigningToml := {})
    (cliCert : Option String := none)
    (cliCertPassEnv : Option String := none) :
    IO (Option String × Option String) := do
  let trimOpt (o : Option String) : Option String := o.map strTrim |>.filter (!·.isEmpty)
  let certRaw ← match trimOpt cliCert with
    | some v => pure (some v)
    | none =>
      match ← nonEmptyEnvTrimmed "LAKEPORT_WINDOWS_CERT" with
      | some v => pure (some v)
      | none => pure ((trimOpt tomlSigning.cert).orElse fun _ => trimOpt cfg.windowsCertificate)
  let certOpt := certRaw.map fun raw => (resolveProjectRelPath appRoot raw).toString
  let passOpt ← match trimOpt cliCertPassEnv with
    | some envName => nonEmptyEnvRaw envName
    | none =>
      match ← nonEmptyEnvRaw "LAKEPORT_WINDOWS_CERT_PASSWORD" with
      | some p => pure (some p)
      | none =>
        match (trimOpt tomlSigning.certPasswordEnv).orElse (fun _ => trimOpt cfg.windowsCertPasswordEnv) with
        | some envName => nonEmptyEnvRaw envName
        | none => pure none
  pure (certOpt, passOpt)

private def receiptSigningInfo (receipt : Lean.Json) (defaultStatus : String) : (String × Bool) :=
  let status := (receipt.getObjValAs? String "signingStatus").toOption.getD defaultStatus
  let verified := (receipt.getObjValAs? Bool "distributionVerified").toOption.getD false
  (status, verified)

/-- Run `lakeport build android <project>`. -/
def buildAndroid (projectDir : System.FilePath) (quiet : Bool := false) (release : Bool := false) (devModule : Bool := false)
    (distOverride : Option System.FilePath := none)
    (devPublicKey : Option System.FilePath := none)
    (distribute : Bool := false)
    (packageFormat : Option String := none)
    (keystoreOpt : Option String := none)
    (keyAliasOpt : Option String := none)
    (keystorePasswordEnvOpt : Option String := none)
    (keyPasswordEnvOpt : Option String := none) : IO (Except CliError BuildResult) := do
  let effRelease := release || distribute
  match ← validateCommonWorkerBudgetPreflight with
  | .ok () => pure ()
  | .error e => return .error e
  if effRelease || distribute || packageFormat.isSome then
    let (appRoot, distCfg, tomlSigning, _, _, _) ← match ← loadProjectDistributionConfig projectDir "android" effRelease distribute with
      | .ok r => pure r
      | .error e => return .error e
    let (ksPath, keyAlias, storePass, keyPass) ←
      resolveAndroidSigning appRoot distCfg.android tomlSigning keystoreOpt keyAliasOpt keystorePasswordEnvOpt keyPasswordEnvOpt
    let preflightSpec : ApkPackager.ApkBuildSpec := {
      appName := "preflight", applicationId := "com.lakeport.preflight", title := "preflight",
      lpcss := "", outApk := "", release := effRelease, distribute := distribute,
      releaseKeystore := ksPath, releaseKeyAlias := keyAlias,
      releaseStorePassword := storePass, releaseKeyPassword := keyPass,
      devModule := devModule, projectRoot := some appRoot, packageFormat := packageFormat
    }
    try
      ApkPackager.validateAndroidPackageFormat preflightSpec
      if effRelease || distribute then
        let _ ← ApkPackager.validateDistribution preflightSpec
    catch e =>
      let phase := if packageFormat.isSome && !distribute && !effRelease then "package" else if distribute then "distribute" else "signing"
      return .error (.buildFailed #[{ file := "lakeport.json", line := 1, col := 1, message := s!"{e}", code := phase }] phase)
  let prep ← match ← prepareNative projectDir "android" quiet (release := effRelease) (distribute := distribute) with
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
  let androidDistCfg := (prep.config.map (·.distribution.android)).getD {}
  let (ksPath, keyAlias, storePass, keyPass) ←
    resolveAndroidSigning prep.app.root androidDistCfg lk.android.signing keystoreOpt keyAliasOpt keystorePasswordEnvOpt keyPasswordEnvOpt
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
    release := effRelease
    distribute := distribute
    releaseKeystore := ksPath
    releaseKeyAlias := keyAlias
    releaseStorePassword := storePass
    releaseKeyPassword := keyPass
    devModule := devModule
    devPublicKey := devPublicKey
    projectRoot := some prep.app.root
    packageFormat := packageFormat
  }
  let tPkg0 ← Ffi.nowMs
  let pkgProfile := if distribute then "distribute" else if effRelease then "release" else "debug"
  Progress.phaseStart "apk" pkgProfile
  try
    let receipt ← Progress.withWorkHeartbeat "apk" "apk-packager" "" (ApkPackager.packageApk spec)
    let apkBytes ← IO.FS.readBinFile outApk
    let pkgMs := ((← Ffi.nowMs) - tPkg0).toNat
    let pkgDetail := s!"{apkBytes.size} B"
    Progress.phaseEnd "apk" true pkgMs pkgDetail
    let pkgTiming : Pipeline.PhaseTiming := { phase := "apk", durationMs := pkgMs, detail := pkgDetail }
    if !quiet then
      Progress.printlnFlushed (Pipeline.formatPhaseLine pkgTiming)
    let (sigStatus, distVerified) := receiptSigningInfo receipt (if distribute then "verified-release" else "debug-key")
    return .ok { prep with
      distDir := dist
      apkPath := some outApk
      apkBytes := apkBytes.size
      release := effRelease
      distribute := distribute
      signingStatus := sigStatus
      distributionVerified := distVerified
      phaseTimings := prep.phaseTimings.push pkgTiming
    }
  catch e =>
    Progress.phaseFailIfOpen "apk"
    return .error (.buildFailed #[{ file := "lakefile.toml", line := 1, col := 1, message := s!"APK packager failed: {e}", code := "android" }] "apk")

/-- Run `lakeport build ios <project> [--install-udid UDID]`. -/
def buildIos (projectDir : System.FilePath) (installUdid : Option String := none) (quiet : Bool := false)
    (release : Bool := false) (distribute : Bool := false)
    (packageFormat : Option String := none)
    (signingIdentityOpt : Option String := none)
    (provisioningProfileOpt : Option String := none)
    (teamIdOpt : Option String := none) :
    IO (Except CliError BuildResult) := do
  let effRelease := release || distribute
  match ← validateCommonWorkerBudgetPreflight with
  | .ok () => pure ()
  | .error e => return .error e
  if effRelease || distribute || packageFormat.isSome then
    let (appRoot, distCfg, _, iosTomlSigning, _, _) ← match ← loadProjectDistributionConfig projectDir "ios" effRelease distribute with
      | .ok r => pure r
      | .error e => return .error e
    let (sigId, profPath, teamId) ← resolveIosSigning appRoot distCfg.ios iosTomlSigning signingIdentityOpt provisioningProfileOpt teamIdOpt
    let preflightSpec : IosPackager.IosBuildSpec := {
      appName := "preflight", bundleId := "com.lakeport.preflight", title := "preflight",
      lpcss := "", outApp := "", release := effRelease, distribute := distribute,
      signingIdentity := sigId, provisioningProfile := profPath, teamId := teamId,
      packageFormat := packageFormat
    }
    try
      IosPackager.validateIosPackageFormat preflightSpec
      if effRelease || distribute then
        let _ ← IosPackager.validateDistribution preflightSpec
    catch e =>
      let phase := if packageFormat.isSome && !distribute && !effRelease then "package" else if distribute then "distribute" else "signing"
      return .error (.buildFailed #[{ file := "lakeport.json", line := 1, col := 1, message := s!"{e}", code := phase }] phase)
  let prep ← match ← prepareNative projectDir "ios" quiet (release := effRelease) (distribute := distribute) with
    | .ok r => pure r
    | .error e => return .error e
  let natDir := prep.nativeDir.getD (prep.app.root / ".lakeport/native/ios")
  let dist := prep.distDir
  let lk := prep.app.lakeport
  let bundleId := lk.ios.bundleId.getD lk.bundleId
  let title := lk.ios.title.getD (lk.web.title.getD prep.app.name)
  let archs := ((lk.ios.archs.splitOn ",").map strTrim).filter (fun s => !s.isEmpty) |>.toArray
  let outApp := dist / s!"{prep.app.name}.app"
  let iosDistCfg := (prep.config.map (·.distribution.ios)).getD {}
  let (sigId, profPath, teamId) ← resolveIosSigning prep.app.root iosDistCfg lk.ios.signing signingIdentityOpt provisioningProfileOpt teamIdOpt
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
    release := effRelease
    distribute := distribute
    signingIdentity := sigId
    provisioningProfile := profPath
    teamId := teamId
    projectRoot := some prep.app.root
    packageFormat := packageFormat
  }
  let tPkg0 ← Ffi.nowMs
  let pkgProfile := if distribute then "distribute" else if effRelease then "release" else "debug"
  Progress.phaseStart "ios" pkgProfile
  try
    let receipt ← Progress.withWorkHeartbeat "ios" "ios-packager" "" (IosPackager.packageIosSimApp spec)
    let pkgMs := ((← Ffi.nowMs) - tPkg0).toNat
    Progress.phaseEnd "ios" true pkgMs pkgProfile
    let pkgTiming : Pipeline.PhaseTiming := { phase := "ios", durationMs := pkgMs, detail := pkgProfile }
    if !quiet then
      Progress.printlnFlushed (Pipeline.formatPhaseLine pkgTiming)
    let (sigStatus, distVerified) := receiptSigningInfo receipt (if effRelease || distribute then "verified-codesign" else "ad-hoc")
    return .ok { prep with
      appBundlePath := some outApp
      release := effRelease
      distribute := distribute
      signingStatus := sigStatus
      distributionVerified := distVerified
      phaseTimings := prep.phaseTimings.push pkgTiming
    }
  catch e =>
    Progress.phaseFailIfOpen "ios"
    return .error (.buildFailed #[{ file := "lakefile.toml", line := 1, col := 1, message := s!"iOS packager failed: {e}", code := "ios" }] "ios")

/-- Run `lakeport build macos <project>`. -/
def buildMacos (projectDir : System.FilePath) (quiet : Bool := false) (release : Bool := false)
    (distribute : Bool := false) (packageFormat : Option String := none)
    (signingIdentityOpt : Option String := none)
    (provisioningProfileOpt : Option String := none)
    (teamIdOpt : Option String := none) : IO (Except CliError BuildResult) := do
  let effRelease := release || distribute
  match ← validateCommonWorkerBudgetPreflight with
  | .ok () => pure ()
  | .error e => return .error e
  if effRelease || distribute || packageFormat.isSome then
    let (appRoot, distCfg, _, _, macTomlSigning, _) ← match ← loadProjectDistributionConfig projectDir "macos" effRelease distribute with
      | .ok r => pure r
      | .error e => return .error e
    let (sigId, profPath, teamId) ← resolveMacosSigning appRoot distCfg.macos macTomlSigning signingIdentityOpt provisioningProfileOpt teamIdOpt
    let preflightSpec : DesktopPackager.DesktopBuildSpec := {
      appName := "preflight", bundleId := "com.lakeport.preflight", title := "preflight",
      lpcss := "", generatedCDir := "", rootSymbol := "", outPath := "",
      release := effRelease, distribute := distribute, signingIdentity := sigId,
      provisioningProfile := profPath, teamId := teamId,
      packageFormat := packageFormat
    }
    try
      DesktopPackager.validateMacosPackageFormat preflightSpec
      if effRelease || distribute then
        let _ ← DesktopPackager.validateMacosDistribution preflightSpec
    catch e =>
      let phase := if packageFormat.isSome && !distribute && !effRelease then "package" else if distribute then "distribute" else "signing"
      return .error (.buildFailed #[{ file := "lakeport.json", line := 1, col := 1, message := s!"{e}", code := phase }] phase)
  let prep ← match ← prepareNative projectDir "macos" quiet (release := effRelease) (distribute := distribute) with
    | .ok r => pure r
    | .error e => return .error e
  let natDir := prep.nativeDir.getD (prep.app.root / ".lakeport/native/macos")
  let dist := prep.distDir
  let lk := prep.app.lakeport
  let bundleId := lk.desktop.bundleId.getD lk.bundleId
  let title := lk.desktop.title.getD (lk.web.title.getD prep.app.name)
  let outApp := dist / s!"{prep.app.name}.app"
  let macDistCfg := (prep.config.map (·.distribution.macos)).getD {}
  let (sigId, profPath, teamId) ← resolveMacosSigning prep.app.root macDistCfg lk.desktop.signing signingIdentityOpt provisioningProfileOpt teamIdOpt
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
    release := effRelease
    distribute := distribute
    signingIdentity := sigId
    provisioningProfile := profPath
    teamId := teamId
    projectRoot := some prep.app.root
    packageFormat := packageFormat
  }
  let tPkg0 ← Ffi.nowMs
  let pkgProfile := if distribute then "distribute" else if effRelease then "release" else "debug"
  Progress.phaseStart "macos" pkgProfile
  try
    let receipt ← Progress.withWorkHeartbeat "macos" "macos-packager" "" (DesktopPackager.packageMacos spec)
    let pkgMs := ((← Ffi.nowMs) - tPkg0).toNat
    Progress.phaseEnd "macos" true pkgMs pkgProfile
    let pkgTiming : Pipeline.PhaseTiming := { phase := "macos", durationMs := pkgMs, detail := pkgProfile }
    if !quiet then
      Progress.printlnFlushed (Pipeline.formatPhaseLine pkgTiming)
    let (sigStatus, distVerified) := receiptSigningInfo receipt (if effRelease || distribute then "verified-codesign" else "ad-hoc")
    return .ok { prep with
      appBundlePath := some outApp
      release := effRelease
      distribute := distribute
      signingStatus := sigStatus
      distributionVerified := distVerified
      phaseTimings := prep.phaseTimings.push pkgTiming
    }
  catch e =>
    Progress.phaseFailIfOpen "macos"
    return .error (.buildFailed #[{ file := "lakefile.toml", line := 1, col := 1, message := s!"macOS packager failed: {e}", code := "macos" }] "macos")

/-- Run `lakeport build linux <project>`. -/
def buildLinux (projectDir : System.FilePath) (quiet : Bool := false) (release : Bool := false) (devModule : Bool := false)
    (distOverride : Option System.FilePath := none) (distribute : Bool := false)
    (packageFormat : Option String := none) : IO (Except CliError BuildResult) := do
  let effRelease := release || distribute
  match ← validateCommonWorkerBudgetPreflight with
  | .ok () => pure ()
  | .error e => return .error e
  if distribute || packageFormat.isSome then
    let app ← match ← Project.loadPackage projectDir with
      | .ok a => pure a
      | .error e => return .error e
    let cfg ← match ← Config.loadResolvedConfig app "build" "linux" effRelease none distribute with
      | .ok c => pure c
      | .error e => return .error e
    let signer ← resolveLinuxSigner cfg.distribution.desktop
    if let some fmt := packageFormat then
      let lk := app.lakeport
      let bundleId := lk.desktop.bundleId.getD lk.bundleId
      let title := lk.desktop.title.getD (lk.web.title.getD app.name)
      let verOpt := lk.desktop.version.orElse (fun _ => app.version)
      let descOpt := lk.desktop.description.orElse (fun _ => lk.web.description)
      let iconOpt := lk.desktop.icon.map (resolveProjectRelPath app.root)
      try
        DesktopPackager.validateLinuxProjectPackagePreflight fmt bundleId title verOpt descOpt lk.desktop.maintainer iconOpt distribute signer
      catch e =>
        let phase := if distribute then "distribute" else "package"
        return .error (.buildFailed #[{ file := "lakefile.toml", line := 1, col := 1, message := s!"{e}", code := phase }] phase)
    else if distribute then
      let preflightSpec : DesktopPackager.DesktopBuildSpec := {
        appName := "preflight", bundleId := "com.lakeport.preflight", title := "preflight",
        lpcss := "", generatedCDir := "", rootSymbol := "", outPath := "",
        release := effRelease, distribute := true, linuxSigner := signer, devModule := devModule
      }
      try
        DesktopPackager.validateLinuxDistribution preflightSpec
      catch e =>
        return .error (.buildFailed #[{ file := "lakeport.json", line := 1, col := 1, message := s!"{e}", code := "distribute" }] "distribute")
  let prep ← match ← prepareNative projectDir "linux" quiet (release := effRelease) (distribute := distribute) with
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
  let desktopDistCfg := (prep.config.map (·.distribution.desktop)).getD {}
  let signer ← resolveLinuxSigner desktopDistCfg
  let verOpt := lk.desktop.version.orElse (fun _ => prep.app.version)
  let descOpt := lk.desktop.description.orElse (fun _ => lk.web.description)
  let iconOpt := lk.desktop.icon.map (resolveProjectRelPath prep.app.root)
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
    release := effRelease
    distribute := distribute
    linuxSigner := signer
    version := verOpt
    description := descOpt
    maintainer := lk.desktop.maintainer
    iconPath := iconOpt
    categories := lk.desktop.categories
    packageFormat := packageFormat
  }
  let tPkg0 ← Ffi.nowMs
  let pkgProfile := if distribute then "distribute" else if effRelease then "release" else "debug"
  Progress.phaseStart "linux" pkgProfile
  try
    let receipt ← Progress.withWorkHeartbeat "linux" "linux-packager" "" (DesktopPackager.packageLinux spec)
    let pkgMs := ((← Ffi.nowMs) - tPkg0).toNat
    Progress.phaseEnd "linux" true pkgMs pkgProfile
    let pkgTiming : Pipeline.PhaseTiming := { phase := "linux", durationMs := pkgMs, detail := pkgProfile }
    if !quiet then
      Progress.printlnFlushed (Pipeline.formatPhaseLine pkgTiming)
    let (sigStatus, distVerified) := receiptSigningInfo receipt "unsigned"
    let pkgInfo : (Option System.FilePath × Nat) :=
      match receipt.getObjVal? "package" with
      | .ok pkgObj =>
        let pStr := (pkgObj.getObjValAs? String "deb_path").toOption.orElse
          (fun _ => (pkgObj.getObjValAs? String "out_path").toOption)
        let pBytes := (pkgObj.getObjValAs? Nat "deb_bytes").toOption.orElse
          (fun _ => (pkgObj.getObjValAs? Nat "out_bytes").toOption) |>.getD 0
        (pStr.map System.FilePath.mk, pBytes)
      | .error _ => (none, 0)
    return .ok { prep with
      distDir := dist
      linuxBinPath := some outBin
      packageFormat := packageFormat
      packageArtifactPath := pkgInfo.1
      packageArtifactBytes := pkgInfo.2
      release := effRelease
      distribute := distribute
      signingStatus := sigStatus
      distributionVerified := distVerified
      phaseTimings := prep.phaseTimings.push pkgTiming
    }
  catch e =>
    Progress.phaseFailIfOpen "linux"
    return .error (.buildFailed #[{ file := "lakefile.toml", line := 1, col := 1, message := s!"Linux desktop packager failed: {e}", code := "linux" }] "linux")

/-- Candidate Windows cross compilers probed on the build host (reported, never assumed). -/
def windowsCrossCandidates : Array String := #[
  "x86_64-w64-mingw32-gcc", "x86_64-w64-mingw32-clang", "x86_64-w64-mingw32-cc", "clang-cl", "zig"
]

/-- Probe PATH for Windows cross compilers: `(name, resolvedPath?)`. -/
def probeWindowsCross : IO (Array (String × Option String)) := do
  if (← Toolchain.detectHostOsKey) == "win32" then
    return #[]
  let pathVal := (← IO.getEnv "PATH").getD ""
  let dirs := (pathVal.splitOn Toolchain.pathSep).filter (!·.isEmpty)
  let mut out := #[]
  for c in windowsCrossCandidates do
    let mut found : Option String := none
    for d in dirs do
      if found.isNone then
        let p := System.FilePath.mk d / c
        if (← p.pathExists) && !(← p.isDir) then
          found := some p.toString
    out := out.push (c, found)
  pure out

/-- Run `lakeport build windows <project> [--release] [--distribute]`. Success requires the packager to return AND a
    PE image (`MZ`) at `dist/windows/<app>.exe`; anything else is an explicit failed gate (no fake success). -/
def buildWindows (projectDir : System.FilePath) (quiet : Bool := false) (release : Bool := false) (devModule : Bool := false)
    (distOverride : Option System.FilePath := none) (distribute : Bool := false)
    (packageFormat : Option String := none)
    (certOpt : Option String := none)
    (certPasswordEnvOpt : Option String := none) :
    IO (Except CliError BuildResult) := do
  let effRelease := release || distribute
  match ← validateCommonWorkerBudgetPreflight with
  | .ok () => pure ()
  | .error e => return .error e
  if effRelease || distribute || packageFormat.isSome then
    let (appRoot, distCfg, _, _, _, winTomlSigning) ← match ← loadProjectDistributionConfig projectDir "windows" effRelease distribute with
      | .ok r => pure r
      | .error e => return .error e
    let (cert, certPass) ← resolveWindowsSigning appRoot distCfg.desktop winTomlSigning certOpt certPasswordEnvOpt
    let preflightSpec : DesktopPackager.DesktopBuildSpec := {
      appName := "preflight", bundleId := "com.lakeport.preflight", title := "preflight",
      lpcss := "", generatedCDir := "", rootSymbol := "", outPath := "",
      release := effRelease, distribute := distribute,
      windowsCertificate := cert, windowsCertPassword := certPass,
      devModule := devModule, packageFormat := packageFormat
    }
    try
      DesktopPackager.validateWindowsPackageFormat preflightSpec
      if effRelease || distribute then
        DesktopPackager.validateWindowsDistribution preflightSpec
    catch e =>
      let phase := if packageFormat.isSome && !distribute && !effRelease then "package" else if distribute then "distribute" else "signing"
      return .error (.buildFailed #[{ file := "lakeport.json", line := 1, col := 1, message := s!"{e}", code := phase }] phase)
  let prep ← match ← prepareNative projectDir "windows" quiet (release := effRelease) (distribute := distribute) with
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
  let probeStr ← if (← Toolchain.detectHostOsKey) == "win32" then
    pure "local Windows host toolchain"
  else do
    let probe ← probeWindowsCross
    let found := probe.filterMap (fun (n, p) => p.map (fun x => s!"{n}={x}"))
    pure (if found.isEmpty then
        s!"no Windows cross toolchain on this host (probed: {", ".intercalate windowsCrossCandidates.toList})"
      else s!"cross toolchain candidates: {", ".intercalate found.toList}")
  let gateFail (msg : String) : IO (Except CliError BuildResult) :=
    pure (.error (.buildFailed #[{ file := "lakefile.toml", line := 1, col := 1, message := s!"gate windows-build FAILED: {msg}; {probeStr}. No .exe produced; runtime behaviour on Windows is UNKNOWN.", code := "windows" }] "windows"))
  let desktopDistCfg := (prep.config.map (·.distribution.desktop)).getD {}
  let (cert, certPass) ← resolveWindowsSigning prep.app.root desktopDistCfg lk.desktop.windowsSigning certOpt certPasswordEnvOpt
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
    release := effRelease
    distribute := distribute
    windowsCertificate := cert
    windowsCertPassword := certPass
    devModule := devModule
    projectRoot := some prep.app.root
    packageFormat := packageFormat
  }
  let tPkg0 ← Ffi.nowMs
  let pkgProfile := if distribute then "distribute" else if effRelease then "release" else "debug"
  Progress.phaseStart "windows" pkgProfile
  let receipt ← try Progress.withWorkHeartbeat "windows" "windows-packager" "" (DesktopPackager.packageWindows spec)
    catch e =>
      Progress.phaseFailIfOpen "windows"
      return ← gateFail s!"Windows desktop packager failed: {e}"
  if !(← outExe.pathExists) then
    Progress.phaseFailIfOpen "windows"
    return ← gateFail s!"packager returned but {outExe} does not exist"
  let exeBytes ← IO.FS.readBinFile outExe
  if exeBytes.size < 2 || exeBytes.get! 0 != 0x4d || exeBytes.get! 1 != 0x5a then
    Progress.phaseFailIfOpen "windows"
    return ← gateFail s!"{outExe} is not a PE image (missing MZ header)"
  let pkgMs := ((← Ffi.nowMs) - tPkg0).toNat
  let pkgDetail := s!"{exeBytes.size} B"
  Progress.phaseEnd "windows" true pkgMs pkgDetail
  let pkgTiming : Pipeline.PhaseTiming := { phase := "windows", durationMs := pkgMs, detail := pkgDetail }
  if !quiet then
    Progress.printlnFlushed (Pipeline.formatPhaseLine pkgTiming)
  let (sigStatus, distVerified) := receiptSigningInfo receipt "unsigned"
  let rep := setTop (setTop (setTop (setTop (setTop prep.reportJson "windows" receipt)
    "release" (.bool effRelease))
    "distribute" (.bool distribute))
    "signingStatus" (.str sigStatus))
    "distributionVerified" (.bool distVerified)
  Toolchain.saveJson (prep.app.root / ".lakeport/build/windows/build-manifest.json") rep
  return .ok { prep with
    distDir := dist
    windowsExePath := some outExe
    windowsExeBytes := exeBytes.size
    reportJson := rep
    release := effRelease
    distribute := distribute
    signingStatus := sigStatus
    distributionVerified := distVerified
    phaseTimings := prep.phaseTimings.push pkgTiming
  }

end LakeportCli.Build
